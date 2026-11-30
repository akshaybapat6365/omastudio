#include "audio_analyzer.h"

#include <QGuiApplication>
#include <QStandardPaths>

#include <algorithm>
#include <cmath>
#include <cstring>

namespace {

constexpr double kPi = 3.14159265358979323846;
constexpr double kTwoPi = 2.0 * kPi;
constexpr double kInvSqrt2 = 0.70710678118654752440;
constexpr double kFloorDb = -66.0;
constexpr double kCeilDb = -2.0;
constexpr double kMeterFloorDb = -60.0;
constexpr qint64 kSilenceTimeoutMs = 130;

inline double clamp01(double v) {
    return std::clamp(v, 0.0, 1.0);
}

inline double dbToMeterNorm(double db) {
    return clamp01((db - kMeterFloorDb) / (-kMeterFloorDb));
}

inline double spectrumDbToNorm(double db) {
    const double linear = clamp01((db - kFloorDb) / (kCeilDb - kFloorDb));
    return std::pow(linear, 0.90);
}

inline double applySensitivity(double v, double sensitivity) {
    if (std::abs(sensitivity - 1.0) < 1e-4)
        return clamp01(v);
    const double scaled = std::max(0.0, v) * sensitivity;
    if (scaled <= 0.82)
        return clamp01(scaled);
    return std::clamp(0.82 + 0.16 * std::tanh((scaled - 0.82) / 0.25), 0.0, 0.98);
}

inline double gaussian(double x, double center, double width) {
    const double d = (x - center) / width;
    return std::exp(-0.5 * d * d);
}

} // namespace

AudioAnalyzer::AudioAnalyzer(QObject *parent, bool forceOffscreen)
    : QObject(parent),
      m_offscreen(forceOffscreen || isOffscreenPlatform()),
      m_pwCatPath(QStandardPaths::findExecutable(QStringLiteral("pw-cat"))) {
    initDspTables();

    m_frameTimer.setInterval(16);
    m_frameTimer.setTimerType(Qt::PreciseTimer);
    connect(&m_frameTimer, &QTimer::timeout, this, &AudioAnalyzer::onTick);

    m_restartTimer.setSingleShot(true);
    m_restartTimer.setInterval(1500);
    connect(&m_restartTimer, &QTimer::timeout, this, [this] {
        if (m_windowVisible && m_monitoringEnabled && !m_demoMode && !m_offscreen)
            startCapture();
    });
}

AudioAnalyzer::~AudioAnalyzer() {
    m_frameTimer.stop();
    m_restartTimer.stop();
    stopCapture(/*blockingCleanup=*/true);
}

void AudioAnalyzer::initDspTables() {
    // 2048-point Hann window with coherent-gain amplitude normalization.
    double windowSum = 0.0;
    for (int i = 0; i < kFftSize; ++i) {
        const double w = 0.5 * (1.0 - std::cos(kTwoPi * static_cast<double>(i) / static_cast<double>(kFftSize - 1)));
        m_hannWindow[i] = w;
        windowSum += w;
    }
    m_windowNorm = (windowSum > 0.0) ? (2.0 / windowSum) : (2.0 / kFftSize);

    // Bit-reversal lookup table for radix-2 Cooley-Tukey FFT.
    int bits = 0;
    while ((1 << bits) < kFftSize)
        ++bits;
    for (int i = 0; i < kFftSize; ++i) {
        int rev = 0;
        int x = i;
        for (int b = 0; b < bits; ++b) {
            rev = (rev << 1) | (x & 1);
            x >>= 1;
        }
        m_bitRev[i] = rev;
    }

    // Flat twiddle factor cache for all radix-2 stages (total kFftSize - 1 entries).
    m_twiddleCos.resize(kFftSize - 1);
    m_twiddleSin.resize(kFftSize - 1);
    for (int half = 1; half < kFftSize; half <<= 1) {
        const int len = half << 1;
        const int base = half - 1;
        for (int k = 0; k < half; ++k) {
            const double angle = -kTwoPi * static_cast<double>(k) / static_cast<double>(len);
            m_twiddleCos[base + k] = std::cos(angle);
            m_twiddleSin[base + k] = std::sin(angle);
        }
    }

    // 64 logarithmically spaced analyzer bands from 24 Hz to 20 kHz.
    const double binHz = kSampleRate / static_cast<double>(kFftSize);
    const double freqRatio = kMaxFreqHz / kMinFreqHz;
    const int maxBin = kFftSize / 2;

    for (int i = 0; i < kBandCount; ++i) {
        const double centerHz = bandCenterHz(i);
        const double fLo = kMinFreqHz * std::pow(freqRatio, (static_cast<double>(i) - 0.5) / static_cast<double>(kBandCount - 1));
        const double fHi = kMinFreqHz * std::pow(freqRatio, (static_cast<double>(i) + 0.5) / static_cast<double>(kBandCount - 1));

        BandBinRange range;
        range.centerHz = centerHz;
        range.exactBin = std::clamp(centerHz / binHz, 1.0, static_cast<double>(maxBin));
        range.binLo = std::clamp(static_cast<int>(std::floor(fLo / binHz)), 1, maxBin);
        range.binHi = std::clamp(static_cast<int>(std::ceil(fHi / binHz)), range.binLo, maxBin);
        // Gentle pink-tilt perceptual balance (+1.8 dB/oct around 300 Hz).
        range.tiltGainDb = std::clamp(1.8 * std::log2(centerHz / 300.0), -2.5, 8.5);
        m_bandRanges[i] = range;
    }

    // ITU-R BS.1770-4 exact 48 kHz K-weighting biquad coefficients.
    const auto configureKWeighting = [](BiquadState &shelf, BiquadState &hpf) {
        shelf.b0 = 1.53512485958697;
        shelf.b1 = -2.69169618940638;
        shelf.b2 = 1.19839281085285;
        shelf.a1 = -1.69065929318241;
        shelf.a2 = 0.73248077421585;
        shelf.reset();

        hpf.b0 = 1.0;
        hpf.b1 = -2.0;
        hpf.b2 = 1.0;
        hpf.a1 = -1.99004745483398;
        hpf.a2 = 0.99007225036621;
        hpf.reset();
    };
    configureKWeighting(m_kShelfL, m_kHpfL);
    configureKWeighting(m_kShelfR, m_kHpfR);

    m_bands.fill(0.0f);
    m_leftBands.fill(0.0f);
    m_rightBands.fill(0.0f);
    m_peakCaps.fill(0.0f);
    m_peakHoldFrames.fill(0);
    m_peakFallVel.fill(0.0f);
    m_lissajous.fill(QPointF(0.0, 0.0));
    m_lufsBlocks.fill(0.0);
}

bool AudioAnalyzer::isOffscreenPlatform() {
    const QString envPlatform = qEnvironmentVariable("QT_QPA_PLATFORM").trimmed().toLower();
    if (envPlatform == QLatin1String("offscreen") || envPlatform == QLatin1String("minimal"))
        return true;
    const QString appPlatform = QGuiApplication::platformName().trimmed().toLower();
    return appPlatform == QLatin1String("offscreen") || appPlatform == QLatin1String("minimal");
}

bool AudioAnalyzer::isSafeSinkTarget(const QString &sinkName, QString *normalizedSink) {
    QString trimmed = sinkName.trimmed();
    if (trimmed.isEmpty())
        return false;

    const bool hadMonitorSuffix = trimmed.endsWith(QLatin1String(".monitor"), Qt::CaseInsensitive);
    if (hadMonitorSuffix)
        trimmed.chop(8);
    if (trimmed.isEmpty())
        return false;

    const QString lower = trimmed.toLower();
    // Strictly refuse anything that resembles a microphone, capture source, or auto-routing wildcard.
    if (lower == QLatin1String("auto") || lower == QLatin1String("0") || lower == QLatin1String("default"))
        return false;
    if (lower.startsWith(QLatin1String("alsa_input.")) || lower.contains(QLatin1String("input"))
        || lower.contains(QLatin1String("mic")) || lower.contains(QLatin1String("dmic"))
        || lower.contains(QLatin1String("capture")) || lower.contains(QLatin1String("__source"))) {
        return false;
    }

    // Reject control characters or whitespace that shouldn't appear in PipeWire node names.
    for (const QChar ch : trimmed) {
        if (ch.isSpace() || ch.unicode() < 0x20)
            return false;
    }

    if (normalizedSink)
        *normalizedSink = trimmed;
    return true;
}

double AudioAnalyzer::bandCenterHz(int bandIndex) {
    const int idx = std::clamp(bandIndex, 0, kBandCount - 1);
    const double ratio = kMaxFreqHz / kMinFreqHz;
    return kMinFreqHz * std::pow(ratio, static_cast<double>(idx) / static_cast<double>(kBandCount - 1));
}

QVariantList AudioAnalyzer::bandsVariant() const {
    if (m_bandsDirty) {
        m_bandsCache.clear();
        m_bandsCache.reserve(kBandCount);
        for (float v : m_bands)
            m_bandsCache.append(static_cast<double>(v));
        m_bandsDirty = false;
    }
    return m_bandsCache;
}

QVariantList AudioAnalyzer::leftBandsVariant() const {
    if (m_leftBandsDirty) {
        m_leftBandsCache.clear();
        m_leftBandsCache.reserve(kBandCount);
        for (float v : m_leftBands)
            m_leftBandsCache.append(static_cast<double>(v));
        m_leftBandsDirty = false;
    }
    return m_leftBandsCache;
}

QVariantList AudioAnalyzer::rightBandsVariant() const {
    if (m_rightBandsDirty) {
        m_rightBandsCache.clear();
        m_rightBandsCache.reserve(kBandCount);
        for (float v : m_rightBands)
            m_rightBandsCache.append(static_cast<double>(v));
        m_rightBandsDirty = false;
    }
    return m_rightBandsCache;
}

QVariantList AudioAnalyzer::peakCapsVariant() const {
    if (m_peakCapsDirty) {
        m_peakCapsCache.clear();
        m_peakCapsCache.reserve(kBandCount);
        for (float v : m_peakCaps)
            m_peakCapsCache.append(static_cast<double>(v));
        m_peakCapsDirty = false;
    }
    return m_peakCapsCache;
}

QVariantList AudioAnalyzer::lissajousPointsVariant() const {
    if (m_lissajousDirty) {
        m_lissajousCache.clear();
        m_lissajousCache.reserve(kLissajousCount);
        for (const QPointF &pt : m_lissajous)
            m_lissajousCache.append(pt);
        m_lissajousDirty = false;
    }
    return m_lissajousCache;
}

void AudioAnalyzer::invalidateVariantCaches() {
    m_bandsDirty = true;
    m_leftBandsDirty = true;
    m_rightBandsDirty = true;
    m_peakCapsDirty = true;
    m_lissajousDirty = true;
}

void AudioAnalyzer::emitFrame() {
    ++m_frameSerial;
    invalidateVariantCaches();
    emit frameUpdated();
}

void AudioAnalyzer::recordTickForFps() {
    if (!m_fpsWindowTimer.isValid()) {
        m_fpsWindowTimer.start();
        m_fpsFrameCount = 1;
        return;
    }
    ++m_fpsFrameCount;
    const qint64 elapsedMs = m_fpsWindowTimer.elapsed();
    if (elapsedMs >= 500) {
        const double fps =
            std::round((static_cast<double>(m_fpsFrameCount) * 1000.0 /
                        static_cast<double>(elapsedMs)) * 10.0) / 10.0;
        m_fpsFrameCount = 0;
        m_fpsWindowTimer.restart();
        if (std::abs(fps - m_measuredFps) >= 0.2) {
            m_measuredFps = fps;
            emit statsChanged();
        }
    }
}

void AudioAnalyzer::setTargetSink(const QString &sinkName) {
    QString normalized;
    const QString cleaned = isSafeSinkTarget(sinkName, &normalized) ? normalized : QString();
    if (m_targetSink == cleaned)
        return;

    m_targetSink = cleaned;
    emit targetSinkChanged();

    // Re-bind live monitor stream to the newly selected speaker sink.
    if (m_monitoring)
        stopCapture();
    updateProcessState();
}

void AudioAnalyzer::setMonitoringEnabled(bool enabled) {
    if (m_monitoringEnabled == enabled)
        return;

    m_monitoringEnabled = enabled;
    emit monitoringEnabledChanged();
    updateProcessState();
    updateTimerState();
}

void AudioAnalyzer::setDemoMode(bool enabled) {
    if (m_demoMode == enabled)
        return;

    m_demoMode = enabled;
    emit demoModeChanged();

    if (m_demoMode) {
        stopCapture();
        synthesizeDemoState(m_demoPhase, m_offscreen);
        emitFrame();
    } else {
        m_receivedAudio = false;
        m_pcmResidual.clear();
        updateProcessState();
    }
    updateTimerState();
}

void AudioAnalyzer::toggleDemoMode() {
    setDemoMode(!m_demoMode);
}

void AudioAnalyzer::setDemoFrame(double phase) {
    m_demoPhase = phase;
    synthesizeDemoState(phase, true);
    emitFrame();
}

void AudioAnalyzer::setSensitivity(double value) {
    const double clamped = std::clamp(std::isfinite(value) ? value : 1.0, 0.5, 2.0);
    if (std::abs(clamped - m_sensitivity) < 1e-4)
        return;
    m_sensitivity = clamped;
    emit sensitivityChanged();
    if (m_demoMode && m_offscreen) {
        synthesizeDemoState(m_demoPhase, true);
        emitFrame();
    }
}

void AudioAnalyzer::setEcoMode(bool enabled) {
    if (m_ecoMode == enabled)
        return;
    m_ecoMode = enabled;
    m_frameTimer.setInterval(m_ecoMode ? 33 : 16);
    m_fpsWindowTimer.invalidate();
    m_fpsFrameCount = 0;
    emit ecoModeChanged();
}

void AudioAnalyzer::setWindowVisible(bool visible) {
    if (m_windowVisible == visible)
        return;
    m_windowVisible = visible;
    emit windowVisibleChanged();

    updateProcessState();
    updateTimerState();

    if (!m_windowVisible) {
        m_fpsWindowTimer.invalidate();
        m_fpsFrameCount = 0;
        if (m_measuredFps != 0.0) {
            m_measuredFps = 0.0;
            emit statsChanged();
        }
    }
}

void AudioAnalyzer::updateProcessState() {
    m_restartTimer.stop();
    const bool shouldMonitor = m_windowVisible && m_monitoringEnabled && !m_demoMode && !m_offscreen
                               && !m_targetSink.isEmpty() && !m_pwCatPath.isEmpty();
    if (shouldMonitor) {
        if (!m_process)
            startCapture();
    } else {
        stopCapture();
    }
}

void AudioAnalyzer::updateTimerState() {
    const bool needTick = m_windowVisible && ((m_demoMode && !m_offscreen) || m_monitoring || m_hasSignal);
    if (needTick) {
        if (!m_frameTimer.isActive()) {
            m_frameTimer.setInterval(m_ecoMode ? 33 : 16);
            m_frameTimer.start();
        }
    } else {
        if (m_frameTimer.isActive())
            m_frameTimer.stop();
        m_fpsWindowTimer.invalidate();
        m_fpsFrameCount = 0;
        if (m_measuredFps != 0.0) {
            m_measuredFps = 0.0;
            emit statsChanged();
        }
    }
}

void AudioAnalyzer::startCapture() {
    if (!m_windowVisible || m_offscreen || !m_monitoringEnabled || m_demoMode || m_pwCatPath.isEmpty())
        return;

    QString safeSink;
    if (!isSafeSinkTarget(m_targetSink, &safeSink))
        return;

    stopCapture();

    m_pcmResidual.clear();
    m_receivedAudio = false;

    auto *proc = new QProcess(this);
    proc->setProcessChannelMode(QProcess::SeparateChannels);
    connect(proc, &QProcess::readyReadStandardOutput, this, &AudioAnalyzer::onProcessOutput);
    connect(proc, &QProcess::finished, this, &AudioAnalyzer::onProcessFinished);
    connect(proc, &QProcess::errorOccurred, this, [this](QProcess::ProcessError) {
        stopCapture();
        if (m_windowVisible && m_monitoringEnabled && !m_demoMode && !m_offscreen && !m_targetSink.isEmpty())
            m_restartTimer.start();
    });

    // Passively tap ONLY the explicit speaker sink's monitor ports as raw native f32 stereo.
    // `node.passive=true` ensures idle sinks are never forced awake; `node.dont-reconnect=true`
    // prevents WirePlumber from ever rerouting this stream onto a microphone.
    const QStringList args = {
        QStringLiteral("--record"),
        QStringLiteral("--raw"),
        QStringLiteral("--target"), safeSink,
        QStringLiteral("-P"),
        QStringLiteral(R"({"stream.capture.sink":true,"node.passive":true,"node.dont-reconnect":true,"media.name":"Studio Audio Analyzer","application.name":"Studio Audio"})"),
        QStringLiteral("--format"), QStringLiteral("f32"),
        QStringLiteral("--rate"), QStringLiteral("48000"),
        QStringLiteral("--channels"), QStringLiteral("2"),
        QStringLiteral("--latency"), QStringLiteral("20ms"),
        QStringLiteral("-")
    };

    m_process = proc;
    proc->start(m_pwCatPath, args, QIODevice::ReadOnly);

    if (!m_monitoring) {
        m_monitoring = true;
        emit monitoringChanged();
    }
    updateTimerState();
}

void AudioAnalyzer::stopCapture(bool blockingCleanup) {
    m_restartTimer.stop();
    if (m_process) {
        QProcess *proc = m_process;
        m_process = nullptr;
        proc->disconnect(this);
        if (proc->state() != QProcess::NotRunning) {
            if (blockingCleanup) {
                // Destructor-only bounded cleanup.
                proc->kill();
                proc->waitForFinished(100);
                proc->deleteLater();
            } else {
                // Non-blocking async termination on live GUI thread.
                connect(proc, &QProcess::finished, proc, &QObject::deleteLater);
                proc->terminate();
                QTimer::singleShot(150, proc, [proc] {
                    if (proc->state() != QProcess::NotRunning)
                        proc->kill();
                });
            }
        } else {
            proc->deleteLater();
        }
    }
    m_pcmResidual.clear();
    if (m_monitoring) {
        m_monitoring = false;
        emit monitoringChanged();
    }
}

void AudioAnalyzer::onProcessFinished(int /*exitCode*/, QProcess::ExitStatus /*exitStatus*/) {
    if (m_process) {
        m_process->deleteLater();
        m_process = nullptr;
    }
    m_pcmResidual.clear();
    if (m_monitoring) {
        m_monitoring = false;
        emit monitoringChanged();
    }
    if (m_windowVisible && m_monitoringEnabled && !m_demoMode && !m_offscreen && !m_targetSink.isEmpty()) {
        m_restartTimer.start();
    }
    updateTimerState();
}

void AudioAnalyzer::onProcessOutput() {
    if (!m_process)
        return;

    QByteArray chunk = m_process->readAllStandardOutput();
    if (chunk.isEmpty())
        return;

    if (!m_pcmResidual.isEmpty()) {
        m_pcmResidual.append(chunk);
        chunk.swap(m_pcmResidual);
        m_pcmResidual.clear();
    }

    constexpr int kFrameBytes = 2 * static_cast<int>(sizeof(float));
    const int frameCount = chunk.size() / kFrameBytes;
    const int consumedBytes = frameCount * kFrameBytes;
    if (consumedBytes < chunk.size()) {
        m_pcmResidual = chunk.mid(consumedBytes);
    }
    if (frameCount <= 0)
        return;

    // If PipeWire flushed a large burst, keep only the freshest kRingSize frames.
    const int skipFrames = (frameCount > kRingSize) ? (frameCount - kRingSize) : 0;
    const auto *samples = reinterpret_cast<const float *>(chunk.constData()) + skipFrames * 2;
    pushInterleavedStereo(samples, frameCount - skipFrames);
}

void AudioAnalyzer::pushInterleavedStereo(const float *interleaved, int frameCount) {
    if (!interleaved || frameCount <= 0)
        return;

    for (int i = 0; i < frameCount; ++i) {
        float l = interleaved[i * 2];
        float r = interleaved[i * 2 + 1];
        l = std::isfinite(l) ? std::clamp(l, -4.0f, 4.0f) : 0.0f;
        r = std::isfinite(r) ? std::clamp(r, -4.0f, 4.0f) : 0.0f;

        m_ringL[m_ringWritePos] = l;
        m_ringR[m_ringWritePos] = r;
        m_ringWritePos = (m_ringWritePos + 1) & (kRingSize - 1);

        // BS.1770-4 K-weighted squared power accumulation in 16.67 ms (800-frame) blocks
        // feeding the 400 ms (24-block) momentary loudness ring.
        const double kL = m_kHpfL.process(m_kShelfL.process(static_cast<double>(l)));
        const double kR = m_kHpfR.process(m_kShelfR.process(static_cast<double>(r)));
        m_lufsAccumSum += kL * kL + kR * kR;
        ++m_lufsAccumCount;
        if (m_lufsAccumCount >= 800) {
            m_lufsBlocks[m_lufsBlockPos] = m_lufsAccumSum / static_cast<double>(m_lufsAccumCount);
            m_lufsBlockPos = (m_lufsBlockPos + 1) % static_cast<int>(m_lufsBlocks.size());
            m_lufsFilledBlocks = std::min(m_lufsFilledBlocks + 1, static_cast<int>(m_lufsBlocks.size()));
            m_lufsAccumSum = 0.0;
            m_lufsAccumCount = 0;
        }
    }

    m_receivedAudio = true;
    m_lastAudioTimer.restart();
}

void AudioAnalyzer::onTick() {
    if (!m_windowVisible) {
        m_frameTimer.stop();
        return;
    }

    recordTickForFps();

    if (m_demoMode) {
        m_demoPhase += m_ecoMode ? 0.036 : 0.018;
        synthesizeDemoState(m_demoPhase, false);
        emitFrame();
        return;
    }

    const bool audioFresh = m_receivedAudio && m_lastAudioTimer.isValid()
                            && m_lastAudioTimer.elapsed() <= kSilenceTimeoutMs;
    if (audioFresh) {
        analyzeCurrentBuffer();
    } else {
        decayToSilence();
        if (!m_hasSignal && !m_monitoring)
            updateTimerState();
    }
}

void AudioAnalyzer::runFftChannel(const std::array<float, kRingSize> &ring,
                                  int writePos,
                                  std::array<float, kFftSize / 2 + 1> &magnitudesOut) {
    const int start = (writePos - kFftSize + kRingSize) & (kRingSize - 1);

    for (int i = 0; i < kFftSize; ++i) {
        const float sample = ring[(start + i) & (kRingSize - 1)];
        const int rev = m_bitRev[i];
        m_fftReal[rev] = static_cast<double>(sample) * m_hannWindow[i];
        m_fftImag[rev] = 0.0;
    }

    // Iterative in-place radix-2 Cooley-Tukey FFT.
    for (int half = 1; half < kFftSize; half <<= 1) {
        const int len = half << 1;
        const int twBase = half - 1;
        for (int i = 0; i < kFftSize; i += len) {
            for (int k = 0; k < half; ++k) {
                const double wr = m_twiddleCos[twBase + k];
                const double wi = m_twiddleSin[twBase + k];
                const int uIdx = i + k;
                const int vIdx = uIdx + half;
                const double vr = m_fftReal[vIdx];
                const double vi = m_fftImag[vIdx];
                const double tr = wr * vr - wi * vi;
                const double ti = wr * vi + wi * vr;
                m_fftReal[vIdx] = m_fftReal[uIdx] - tr;
                m_fftImag[vIdx] = m_fftImag[uIdx] - ti;
                m_fftReal[uIdx] += tr;
                m_fftImag[uIdx] += ti;
            }
        }
    }

    const int nyquist = kFftSize / 2;
    for (int k = 0; k <= nyquist; ++k) {
        double scale = m_windowNorm;
        if (k == 0 || k == nyquist)
            scale *= 0.5;
        magnitudesOut[k] = static_cast<float>(std::hypot(m_fftReal[k], m_fftImag[k]) * scale);
    }
}

void AudioAnalyzer::computeBandsFromSpectrum(const std::array<float, kFftSize / 2 + 1> &magL,
                                             const std::array<float, kFftSize / 2 + 1> &magR) {
    const double sens = m_sensitivity;
    const auto extractChannelBand = [sens](const std::array<float, kFftSize / 2 + 1> &mag,
                                           const BandBinRange &r) -> float {
        double amp = 0.0;
        if (r.binHi <= r.binLo) {
            const int b0 = std::clamp(static_cast<int>(std::floor(r.exactBin)), 1, kFftSize / 2 - 1);
            const double frac = std::clamp(r.exactBin - static_cast<double>(b0), 0.0, 1.0);
            amp = static_cast<double>(mag[b0]) * (1.0 - frac) + static_cast<double>(mag[b0 + 1]) * frac;
        } else {
            double peak = 0.0;
            double sumSq = 0.0;
            const int count = r.binHi - r.binLo + 1;
            for (int b = r.binLo; b <= r.binHi; ++b) {
                const double v = static_cast<double>(mag[b]);
                peak = std::max(peak, v);
                sumSq += v * v;
            }
            const double rms = std::sqrt(sumSq / static_cast<double>(count));
            amp = 0.55 * peak + 0.45 * rms;
        }

        const double db = 20.0 * std::log10(amp + 1e-9) + r.tiltGainDb;
        return static_cast<float>(applySensitivity(spectrumDbToNorm(db), sens));
    };

    double bassSum = 0.0;
    double midSum = 0.0;
    double trebleSum = 0.0;
    int bassCount = 0;
    int midCount = 0;
    int trebleCount = 0;

    const float attackAlpha = m_ecoMode ? 0.78f : 0.62f;
    const float decayAlpha = m_ecoMode ? 0.30f : 0.17f;

    for (int i = 0; i < kBandCount; ++i) {
        const float rawL = extractChannelBand(magL, m_bandRanges[i]);
        const float rawR = extractChannelBand(magR, m_bandRanges[i]);
        const float rawMono = std::max(rawL, rawR) * 0.65f + 0.35f * 0.5f * (rawL + rawR);

        const auto smooth = [attackAlpha, decayAlpha](float current, float target) -> float {
            const float alpha = (target > current) ? attackAlpha : decayAlpha;
            const float next = current + alpha * (target - current);
            return (next < 0.0008f) ? 0.0f : std::clamp(next, 0.0f, 1.0f);
        };

        m_leftBands[i] = smooth(m_leftBands[i], rawL);
        m_rightBands[i] = smooth(m_rightBands[i], rawR);
        m_bands[i] = smooth(m_bands[i], rawMono);

        const double f = m_bandRanges[i].centerHz;
        if (f < 210.0) {
            bassSum += m_bands[i];
            ++bassCount;
        } else if (f < 3200.0) {
            midSum += m_bands[i];
            ++midCount;
        } else {
            trebleSum += m_bands[i];
            ++trebleCount;
        }
    }

    const double targetBass = (bassCount > 0) ? clamp01(bassSum / bassCount * 1.18) : 0.0;
    const double targetMid = (midCount > 0) ? clamp01(midSum / midCount * 1.22) : 0.0;
    const double targetTreble = (trebleCount > 0) ? clamp01(trebleSum / trebleCount * 1.28) : 0.0;

    const auto smoothEnergy = [](double cur, double target) {
        const double alpha = (target > cur) ? 0.36 : 0.12;
        return clamp01(cur + alpha * (target - cur));
    };
    m_bassEnergy = smoothEnergy(m_bassEnergy, targetBass);
    m_midEnergy = smoothEnergy(m_midEnergy, targetMid);
    m_trebleEnergy = smoothEnergy(m_trebleEnergy, targetTreble);

    updatePeakCaps();
}

void AudioAnalyzer::updatePeakCaps() {
    const int holdFrames = m_ecoMode ? 9 : 18;
    const float gravity = m_ecoMode ? 0.0036f : 0.0018f;
    const float maxFall = m_ecoMode ? 0.060f : 0.032f;

    for (int i = 0; i < kBandCount; ++i) {
        const float b = m_bands[i];
        if (b >= m_peakCaps[i]) {
            m_peakCaps[i] = b;
            m_peakHoldFrames[i] = holdFrames;
            m_peakFallVel[i] = 0.0f;
        } else if (m_peakHoldFrames[i] > 0) {
            --m_peakHoldFrames[i];
        } else {
            m_peakFallVel[i] = std::min(m_peakFallVel[i] + gravity, maxFall);
            m_peakCaps[i] = std::max(b, m_peakCaps[i] - m_peakFallVel[i]);
            if (m_peakCaps[i] < 0.001f)
                m_peakCaps[i] = 0.0f;
        }
    }
}

void AudioAnalyzer::analyzeCurrentBuffer() {
    runFftChannel(m_ringL, m_ringWritePos, m_magL);
    runFftChannel(m_ringR, m_ringWritePos, m_magR);
    computeBandsFromSpectrum(m_magL, m_magR);

    // Time-domain stereo levels, phase correlation, Mid/Side width, and Lissajous points.
    constexpr int kMetricFrames = 1024;
    const int start = (m_ringWritePos - kMetricFrames + kRingSize) & (kRingSize - 1);

    double sumSqL = 0.0;
    double sumSqR = 0.0;
    double sumLR = 0.0;
    double sumMidSq = 0.0;
    double sumSideSq = 0.0;
    double peakAbsL = 0.0;
    double peakAbsR = 0.0;

    for (int i = 0; i < kMetricFrames; ++i) {
        const double l = m_ringL[(start + i) & (kRingSize - 1)];
        const double r = m_ringR[(start + i) & (kRingSize - 1)];
        sumSqL += l * l;
        sumSqR += r * r;
        sumLR += l * r;
        const double m = (l + r) * kInvSqrt2;
        const double s = (r - l) * kInvSqrt2;
        sumMidSq += m * m;
        sumSideSq += s * s;
        peakAbsL = std::max(peakAbsL, std::abs(l));
        peakAbsR = std::max(peakAbsR, std::abs(r));
    }

    const double rmsL = std::sqrt(sumSqL / kMetricFrames);
    const double rmsR = std::sqrt(sumSqR / kMetricFrames);
    const double meterAmpL = 0.65 * rmsL + 0.35 * peakAbsL;
    const double meterAmpR = 0.65 * rmsR + 0.35 * peakAbsR;

    const double targetLvlL = dbToMeterNorm(20.0 * std::log10(meterAmpL + 1e-9));
    const double targetLvlR = dbToMeterNorm(20.0 * std::log10(meterAmpR + 1e-9));

    const auto smoothLevel = [](double cur, double target) {
        const double alpha = (target > cur) ? 0.68 : 0.14;
        const double next = cur + alpha * (target - cur);
        return (next < 0.001) ? 0.0 : clamp01(next);
    };
    m_levelLeft = smoothLevel(m_levelLeft, targetLvlL);
    m_levelRight = smoothLevel(m_levelRight, targetLvlR);

    const int holdTicks = m_ecoMode ? 21 : 42;
    const double peakDrop = m_ecoMode ? 0.020 : 0.010;
    const auto updatePeakHold = [holdTicks, peakDrop](double &peak, int &hold, double level) {
        if (level >= peak) {
            peak = level;
            hold = holdTicks;
        } else if (hold > 0) {
            --hold;
        } else {
            peak = std::max(level, peak - peakDrop);
        }
    };
    updatePeakHold(m_peakLeft, m_peakLeftHold, m_levelLeft);
    updatePeakHold(m_peakRight, m_peakRightHold, m_levelRight);

    // Phase correlation [-1, +1] and stereo width [0, 1].
    const double denom = std::sqrt(sumSqL * sumSqR);
    const bool signalPresent = (rmsL + rmsR) > 1e-4;
    if (signalPresent && denom > 1e-12) {
        const double rawCorr = std::clamp(sumLR / denom, -1.0, 1.0);
        m_stereoCorrelation += 0.24 * (rawCorr - m_stereoCorrelation);

        const double rmsMid = std::sqrt(sumMidSq / kMetricFrames);
        const double rmsSide = std::sqrt(sumSideSq / kMetricFrames);
        const double rawWidth = clamp01((rmsSide / (rmsMid + rmsSide + 1e-9)) * 1.65);
        m_stereoWidth += 0.22 * (rawWidth - m_stereoWidth);
    } else {
        m_stereoCorrelation *= 0.90;
        m_stereoWidth *= 0.88;
    }

    // Momentary LUFS (400 ms sliding window across up to 24 16.67 ms blocks).
    if (m_lufsAccumCount > 0 && m_lufsFilledBlocks == 0) {
        m_lufsBlocks[m_lufsBlockPos] = m_lufsAccumSum / static_cast<double>(m_lufsAccumCount);
        m_lufsBlockPos = (m_lufsBlockPos + 1) % static_cast<int>(m_lufsBlocks.size());
        m_lufsFilledBlocks = 1;
        m_lufsAccumSum = 0.0;
        m_lufsAccumCount = 0;
    }
    double meanLufsEnergy = 0.0;
    if (m_lufsFilledBlocks > 0) {
        for (int b = 0; b < m_lufsFilledBlocks; ++b)
            meanLufsEnergy += m_lufsBlocks[b];
        meanLufsEnergy /= static_cast<double>(m_lufsFilledBlocks);
    }
    const double targetLufs = (meanLufsEnergy > 1e-10)
                                  ? std::clamp(-0.691 + 10.0 * std::log10(meanLufsEnergy), -60.0, 0.0)
                                  : -60.0;
    m_momentaryLufs += 0.32 * (targetLufs - m_momentaryLufs);

    // 128 Mid/Side 45-degree rotated Lissajous vectorscope points from the newest 512 frames.
    constexpr int kVecStride = 4;
    constexpr int kVecSpan = kLissajousCount * kVecStride;
    const int vecStart = (m_ringWritePos - kVecSpan + kRingSize) & (kRingSize - 1);
    const double peakRef = std::max({rmsL * 2.2, rmsR * 2.2, peakAbsL, peakAbsR, 0.08});
    const double autoGain = std::clamp(0.84 / peakRef, 0.72, 3.2) * std::sqrt(m_sensitivity);

    for (int i = 0; i < kLissajousCount; ++i) {
        const int idx = (vecStart + i * kVecStride) & (kRingSize - 1);
        const double l = m_ringL[idx] * autoGain;
        const double r = m_ringR[idx] * autoGain;
        const double x = std::tanh((r - l) * kInvSqrt2);
        const double y = std::tanh((l + r) * kInvSqrt2);
        m_lissajous[i] = QPointF(x, y);
    }

    m_hasSignal = signalPresent || m_levelLeft > 0.015 || m_levelRight > 0.015;
    emitFrame();
}

void AudioAnalyzer::decayToSilence() {
    bool anyActive = false;

    const float bandDecay = m_ecoMode ? 0.72f : 0.84f;
    for (int i = 0; i < kBandCount; ++i) {
        m_bands[i] *= bandDecay;
        m_leftBands[i] *= bandDecay;
        m_rightBands[i] *= bandDecay;
        if (m_bands[i] < 0.001f)
            m_bands[i] = 0.0f;
        if (m_leftBands[i] < 0.001f)
            m_leftBands[i] = 0.0f;
        if (m_rightBands[i] < 0.001f)
            m_rightBands[i] = 0.0f;
        if (m_bands[i] > 0.0f)
            anyActive = true;
    }

    updatePeakCaps();
    for (float cap : m_peakCaps) {
        if (cap > 0.001f)
            anyActive = true;
    }

    m_levelLeft = (m_levelLeft < 0.001) ? 0.0 : m_levelLeft * 0.85;
    m_levelRight = (m_levelRight < 0.001) ? 0.0 : m_levelRight * 0.85;
    m_peakLeft = std::max(m_levelLeft, m_peakLeft - 0.014);
    m_peakRight = std::max(m_levelRight, m_peakRight - 0.014);

    m_bassEnergy = (m_bassEnergy < 0.001) ? 0.0 : m_bassEnergy * 0.86;
    m_midEnergy = (m_midEnergy < 0.001) ? 0.0 : m_midEnergy * 0.86;
    m_trebleEnergy = (m_trebleEnergy < 0.001) ? 0.0 : m_trebleEnergy * 0.86;
    m_stereoCorrelation = (std::abs(m_stereoCorrelation) < 0.002) ? 0.0 : m_stereoCorrelation * 0.88;
    m_stereoWidth = (m_stereoWidth < 0.002) ? 0.0 : m_stereoWidth * 0.88;

    m_lufsBlocks[m_lufsBlockPos] = 0.0;
    m_lufsBlockPos = (m_lufsBlockPos + 1) % static_cast<int>(m_lufsBlocks.size());
    m_momentaryLufs += 0.18 * (-60.0 - m_momentaryLufs);
    if (m_momentaryLufs < -59.8) {
        m_momentaryLufs = -60.0;
        m_lufsFilledBlocks = 0;
        m_lufsBlocks.fill(0.0);
    }

    for (QPointF &pt : m_lissajous) {
        pt *= 0.80;
        if (std::abs(pt.x()) < 0.002 && std::abs(pt.y()) < 0.002)
            pt = QPointF(0.0, 0.0);
        else
            anyActive = true;
    }

    if (m_levelLeft > 0.0 || m_levelRight > 0.0 || m_peakLeft > 0.0 || m_peakRight > 0.0
        || m_bassEnergy > 0.0 || m_midEnergy > 0.0 || m_trebleEnergy > 0.0) {
        anyActive = true;
    }

    m_hasSignal = anyActive;
    emitFrame();
}

void AudioAnalyzer::synthesizeDemoState(double phase, bool deterministic) {
    // Rich, sculpted studio mastering reference contour with distinct musical peaks,
    // valleys, and natural L/R stereo micro-variation so 3D Terrain, Aurora, and Bars gleam.
    const double groovePulse = std::pow(0.5 + 0.5 * std::sin(phase * 2.4 - 0.35), 2.0);
    const double swellA = 0.5 + 0.5 * std::sin(phase * 1.15 + 0.4);
    const double swellB = 0.5 + 0.5 * std::cos(phase * 0.90 + 1.1);
    const double airShimmer = 0.5 + 0.5 * std::sin(phase * 2.9 + 2.1);

    double bassSum = 0.0;
    double midSum = 0.0;
    double trebleSum = 0.0;
    int bassCount = 0;
    int midCount = 0;
    int trebleCount = 0;

    for (int i = 0; i < kBandCount; ++i) {
        const double u = static_cast<double>(i) / static_cast<double>(kBandCount - 1);

        const double subPeak = (0.44 + 0.22 * groovePulse) * gaussian(u, 0.11, 0.052);
        const double bassPunch = (0.34 + 0.18 * groovePulse) * gaussian(u, 0.23, 0.055);
        const double warmBody = (0.36 + 0.14 * swellA) * gaussian(u, 0.39, 0.068);
        const double vocalMid = (0.42 + 0.18 * swellB) * gaussian(u, 0.57, 0.066);
        const double stereoShimmer = (0.32 + 0.16 * swellA) * gaussian(u, 0.74, 0.062);
        const double silkAir = (0.18 + 0.13 * airShimmer) * gaussian(u, 0.88, 0.055);

        const double overtoneL = 0.055 * std::sin(u * 34.0 + phase * 2.2)
                                 + 0.036 * std::cos(u * 58.0 - phase * 1.6);
        const double overtoneR = 0.055 * std::sin(u * 34.0 + phase * 2.2 + 1.15)
                                 + 0.038 * std::cos(u * 52.0 - phase * 1.9 + 0.95);

        const double stereoWeight = clamp01((u - 0.18) * 1.30);
        const double stereoWeave = stereoWeight * (0.115 * std::sin(u * 15.5 + phase * 1.5)
                                                   + 0.058 * std::cos(u * 26.0 - phase * 2.1));

        const double floorBed = 0.14 + 0.10 * std::sin(u * kPi);
        const double formants = subPeak + bassPunch + warmBody + vocalMid + stereoShimmer + silkAir;
        const double highRoll = (u > 0.86) ? std::max(0.28, 1.0 - (u - 0.86) * 4.4) : 1.0;

        const auto shapeDynamic = [this](double raw) {
            const double pos = std::max(0.0, raw);
            const double shaped = std::clamp(0.87 * std::tanh(pos * 1.12), 0.04, 0.86);
            return applySensitivity(shaped, m_sensitivity);
        };

        const double valL = shapeDynamic((floorBed + formants + overtoneL + stereoWeave) * highRoll);
        const double valR = shapeDynamic((floorBed + formants + overtoneR - stereoWeave) * highRoll);
        const double valMono = std::clamp(std::max(valL, valR) * 0.68 + 0.32 * 0.5 * (valL + valR), 0.04, 0.96);

        if (deterministic) {
            m_leftBands[i] = static_cast<float>(valL);
            m_rightBands[i] = static_cast<float>(valR);
            m_bands[i] = static_cast<float>(valMono);
            const double capLift = 0.042 + 0.045 * (0.5 + 0.5 * std::sin(i * 0.91 + phase * 2.1));
            m_peakCaps[i] = static_cast<float>(std::clamp(std::max(valL, valR) + capLift, 0.06, 0.98));
            m_peakHoldFrames[i] = 14;
            m_peakFallVel[i] = 0.0f;
        } else {
            const float step = m_ecoMode ? 0.52f : 0.34f;
            m_leftBands[i] += step * (static_cast<float>(valL) - m_leftBands[i]);
            m_rightBands[i] += step * (static_cast<float>(valR) - m_rightBands[i]);
            m_bands[i] += step * (static_cast<float>(valMono) - m_bands[i]);
        }

        const double f = m_bandRanges[i].centerHz;
        if (f < 210.0) {
            bassSum += m_bands[i];
            ++bassCount;
        } else if (f < 3200.0) {
            midSum += m_bands[i];
            ++midCount;
        } else {
            trebleSum += m_bands[i];
            ++trebleCount;
        }
    }

    if (!deterministic)
        updatePeakCaps();

    m_bassEnergy = clamp01((bassCount > 0 ? bassSum / bassCount : 0.0) * 1.25);
    m_midEnergy = clamp01((midCount > 0 ? midSum / midCount : 0.0) * 1.25);
    m_trebleEnergy = clamp01((trebleCount > 0 ? trebleSum / trebleCount : 0.0) * 1.38);

    const double targetLvlL = clamp01(0.56 + 0.22 * groovePulse + 0.07 * std::sin(phase * 1.9));
    const double targetLvlR = clamp01(0.54 + 0.21 * groovePulse + 0.08 * std::cos(phase * 1.7 + 0.5));
    if (deterministic) {
        m_levelLeft = targetLvlL;
        m_levelRight = targetLvlR;
        m_peakLeft = clamp01(targetLvlL + 0.085);
        m_peakRight = clamp01(targetLvlR + 0.080);
    } else {
        m_levelLeft += 0.30 * (targetLvlL - m_levelLeft);
        m_levelRight += 0.30 * (targetLvlR - m_levelRight);
        m_peakLeft = std::max(m_levelLeft + 0.04, m_peakLeft - 0.004);
        m_peakRight = std::max(m_levelRight + 0.04, m_peakRight - 0.004);
    }

    // Lush, symmetric stereo chord waveform rotated 45° for classic Mid/Side vectorscope bloom.
    double sumSqL = 0.0;
    double sumSqR = 0.0;
    double sumLR = 0.0;
    double sumMidSq = 0.0;
    double sumSideSq = 0.0;

    for (int i = 0; i < kLissajousCount; ++i) {
        const double t = static_cast<double>(i) / static_cast<double>(kLissajousCount) * kTwoPi * 4.0;
        const double monoCore = 0.42 * std::sin(t + phase * 1.6)
                                + 0.18 * std::sin(t * 2.0 + phase * 2.2 + 0.35);
        const double stereoAir = 0.34 * std::sin(t * 1.5 + phase * 1.15)
                                 + 0.22 * std::cos(t * 2.5 - phase * 1.85)
                                 + 0.11 * std::sin(t * 3.5 + phase * 2.6);
        const double stereoCross = 0.28 * std::cos(t * 1.5 + phase * 1.15 + 0.45)
                                   + 0.16 * std::sin(t * 2.5 - phase * 1.85 - 0.4);

        const double env = 0.78 + 0.22 * std::sin(static_cast<double>(i) / kLissajousCount * kPi);
        const double l = (monoCore + 0.72 * stereoAir + 0.55 * stereoCross) * env;
        const double r = (monoCore + 0.72 * stereoAir - 0.55 * stereoCross) * env;

        sumSqL += l * l;
        sumSqR += r * r;
        sumLR += l * r;

        const double m = (l + r) * kInvSqrt2;
        const double s = (r - l) * kInvSqrt2;
        sumMidSq += m * m;
        sumSideSq += s * s;

        m_lissajous[i] = QPointF(std::tanh(s * 1.18), std::tanh(m * 0.86));
    }

    const double denom = std::sqrt(sumSqL * sumSqR);
    m_stereoCorrelation = (denom > 1e-9) ? std::clamp(sumLR / denom, -1.0, 1.0) : 0.72;
    const double rmsMid = std::sqrt(sumMidSq / kLissajousCount);
    const double rmsSide = std::sqrt(sumSideSq / kLissajousCount);
    m_stereoWidth = clamp01((rmsSide / (rmsMid + rmsSide + 1e-9)) * 1.65);
    m_momentaryLufs = std::clamp(-15.2 + 2.4 * groovePulse + 0.8 * swellA, -60.0, 0.0);
    m_hasSignal = true;
}
