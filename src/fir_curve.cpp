#include "fir_curve.h"
#include "audio_analyzer.h"

#include <QDir>
#include <QFile>
#include <QFileInfo>
#include <QFont>
#include <QFontMetricsF>
#include <QHash>
#include <QHoverEvent>
#include <QLinearGradient>
#include <QLocale>
#include <QMutex>
#include <QMutexLocker>
#include <QPainter>
#include <QPainterPath>
#include <QQmlContext>
#include <QQmlEngine>
#include <QRadialGradient>
#include <QtMath>
#include <algorithm>
#include <cmath>
#include <complex>
#include <cstring>
#include <vector>

namespace {

constexpr double kMinFreqHz = 20.0;
constexpr double kMaxFreqHz = 20000.0;
constexpr double kMinDb = -18.0;
constexpr double kMaxDb = 12.0;
constexpr double kCrossoverHz = 2300.0;
constexpr double kWarmthAnchorHz = 250.0;
constexpr int kPlotBins = 240;

struct ProfileRefDefaults {
    double bassDepth = 1.0;
    double physicalBassHz = 82.0;
    double warmthBody = 1.0;
    double stageDepth = 0.85;
    double spatialXtc = 0.28;
    double driveDb = 7.0;
};

ProfileRefDefaults defaultsFor(const QString &profileId) {
    if (profileId == QLatin1String("studio-spatial"))
        return {1.0, 82.0, 1.0, 0.85, 0.78, 7.0};
    if (profileId == QLatin1String("studio-ref"))
        return {0.75, 82.0, 0.65, 0.35, 0.0, 6.0};
    if (profileId == QLatin1String("studio-voice"))
        return {0.55, 95.0, 0.70, 0.25, 0.0, 7.5};
    return {1.0, 82.0, 1.0, 0.85, 0.28, 7.0};
}

inline QColor withAlpha(const QColor &c, int alpha) {
    QColor out = c;
    out.setAlpha(std::clamp(alpha, 0, 255));
    return out;
}

inline QColor lerpColor(const QColor &a, const QColor &b, double t) {
    const double u = std::clamp(t, 0.0, 1.0);
    return QColor::fromRgbF(
        static_cast<float>(a.redF() + (b.redF() - a.redF()) * u),
        static_cast<float>(a.greenF() + (b.greenF() - a.greenF()) * u),
        static_cast<float>(a.blueF() + (b.blueF() - a.blueF()) * u),
        static_cast<float>(a.alphaF() + (b.alphaF() - a.alphaF()) * u));
}

QFont makeMonoFont(double px, QFont::Weight weight = QFont::Medium) {
    QFont f;
    f.setFamilies({QStringLiteral("JetBrainsMono Nerd Font"),
                   QStringLiteral("JetBrains Mono"),
                   QStringLiteral("DejaVu Sans Mono")});
    f.setStyleHint(QFont::Monospace);
    f.setPixelSize(std::max(8, static_cast<int>(std::round(px))));
    f.setWeight(weight);
    return f;
}

QPainterPath buildCatmullRomPath(const std::vector<QPointF> &pts,
                                 double minY,
                                 double maxY,
                                 bool closeToBaseline,
                                 double baselineY) {
    QPainterPath path;
    if (pts.empty())
        return path;

    if (closeToBaseline) {
        path.moveTo(pts.front().x(), baselineY);
        path.lineTo(pts.front());
    } else {
        path.moveTo(pts.front());
    }

    const int n = static_cast<int>(pts.size());
    for (int i = 0; i < n - 1; ++i) {
        const QPointF &p0 = pts[std::max(0, i - 1)];
        const QPointF &p1 = pts[i];
        const QPointF &p2 = pts[i + 1];
        const QPointF &p3 = pts[std::min(n - 1, i + 2)];

        const QPointF c1(
            std::clamp(p1.x() + (p2.x() - p0.x()) / 6.0, p1.x(), p2.x()),
            std::clamp(p1.y() + (p2.y() - p0.y()) / 6.0, minY, maxY));
        const QPointF c2(
            std::clamp(p2.x() - (p3.x() - p1.x()) / 6.0, p1.x(), p2.x()),
            std::clamp(p2.y() - (p3.y() - p1.y()) / 6.0, minY, maxY));
        path.cubicTo(c1, c2, p2);
    }

    if (closeToBaseline) {
        path.lineTo(pts.back().x(), baselineY);
        path.closeSubpath();
    }
    return path;
}

quint16 readU16Le(const char *p) {
    const auto *b = reinterpret_cast<const unsigned char *>(p);
    return static_cast<quint16>(b[0] | (static_cast<quint16>(b[1]) << 8));
}

quint32 readU32Le(const char *p) {
    const auto *b = reinterpret_cast<const unsigned char *>(p);
    return static_cast<quint32>(b[0]) | (static_cast<quint32>(b[1]) << 8) |
           (static_cast<quint32>(b[2]) << 16) | (static_cast<quint32>(b[3]) << 24);
}

// In-place iterative Cooley-Tukey radix-2 FFT; size must be a power of two.
void fftRadix2(std::vector<std::complex<double>> &buf) {
    const std::size_t n = buf.size();
    if (n <= 1)
        return;

    for (std::size_t i = 1, j = 0; i < n; ++i) {
        std::size_t bit = n >> 1;
        for (; j & bit; bit >>= 1)
            j ^= bit;
        j ^= bit;
        if (i < j)
            std::swap(buf[i], buf[j]);
    }

    for (std::size_t len = 2; len <= n; len <<= 1) {
        const double angle = -2.0 * M_PI / static_cast<double>(len);
        const std::complex<double> wlen(std::cos(angle), std::sin(angle));
        const std::size_t half = len >> 1;
        for (std::size_t i = 0; i < n; i += len) {
            std::complex<double> w(1.0, 0.0);
            for (std::size_t j = 0; j < half; ++j) {
                const auto u = buf[i + j];
                const auto v = buf[i + j + half] * w;
                buf[i + j] = u + v;
                buf[i + j + half] = u - v;
                w *= wlen;
            }
        }
    }
}

QVector<double> computeLogSmoothedDb(const std::vector<double> &timeDomain, int sampleRate,
                                     const QVector<double> &freqsHz) {
    std::size_t nfft = 1024;
    while (nfft < timeDomain.size())
        nfft <<= 1;

    std::vector<std::complex<double>> fftBuf(nfft, {0.0, 0.0});
    for (std::size_t i = 0; i < timeDomain.size(); ++i)
        fftBuf[i] = {timeDomain[i], 0.0};

    fftRadix2(fftBuf);

    const std::size_t nyquistBin = nfft / 2;
    const double binHz = static_cast<double>(sampleRate) / static_cast<double>(nfft);
    std::vector<double> power(nyquistBin + 1, 0.0);
    for (std::size_t k = 0; k <= nyquistBin; ++k)
        power[k] = std::norm(fftBuf[k]);

    // 1/18-octave fractional-octave power smoothing gives clean acoustic curves
    // while preserving real L/R calibration structure down to 20 Hz.
    const double halfBandRatio = std::pow(2.0, 1.0 / 36.0);
    QVector<double> out;
    out.reserve(freqsHz.size());
    for (double f : freqsHz) {
        const double fLo = f / halfBandRatio;
        const double fHi = f * halfBandRatio;
        std::size_t kLo = static_cast<std::size_t>(std::floor(fLo / binHz));
        std::size_t kHi = static_cast<std::size_t>(std::ceil(fHi / binHz));
        kLo = std::clamp<std::size_t>(kLo, 1, nyquistBin);
        kHi = std::clamp<std::size_t>(kHi, kLo, nyquistBin);

        double sum = 0.0;
        for (std::size_t k = kLo; k <= kHi; ++k)
            sum += power[k];
        const double avg = sum / static_cast<double>(kHi - kLo + 1);
        const double db = 10.0 * std::log10(std::max(avg, 1e-12));
        out.append(db);
    }
    return out;
}

QVector<double> makeLogFreqGrid() {
    QVector<double> freqs;
    freqs.reserve(kPlotBins);
    const double logMin = std::log10(kMinFreqHz);
    const double logMax = std::log10(kMaxFreqHz);
    for (int i = 0; i < kPlotBins; ++i) {
        const double t = static_cast<double>(i) / static_cast<double>(kPlotBins - 1);
        freqs.append(std::pow(10.0, logMin + t * (logMax - logMin)));
    }
    return freqs;
}

FirCurveItem::KernelSpectrum makeFlatSpectrum() {
    FirCurveItem::KernelSpectrum s;
    s.valid = false;
    s.taps = 0;
    s.sampleRate = 48000;
    s.freqsHz = makeLogFreqGrid();
    s.leftDb.fill(0.0, s.freqsHz.size());
    s.rightDb.fill(0.0, s.freqsHz.size());
    return s;
}

QString formatFrequency(double hz) {
    const QLocale loc;
    if (hz >= 1000.0) {
        const double khz = hz / 1000.0;
        return QStringLiteral("%1 kHz").arg(loc.toString(khz, 'f', khz >= 10.0 ? 1 : 2));
    }
    return QStringLiteral("%1 Hz").arg(loc.toString(static_cast<int>(std::lround(hz))));
}

QString formatSignedDb(double db) {
    const QLocale loc;
    const QString sign = db >= 0.05 ? QStringLiteral("+") : QString();
    return QStringLiteral("%1%2 dB").arg(sign, loc.toString(db, 'f', 1));
}

QMutex &cacheMutex() {
    static QMutex m;
    return m;
}

QHash<QString, FirCurveItem::KernelSpectrum> &spectrumCache() {
    static QHash<QString, FirCurveItem::KernelSpectrum> cache;
    return cache;
}

void drawFrostedPill(QPainter *p,
                     const QRectF &rect,
                     const QColor &surfaceCol,
                     const QColor &borderCol,
                     int bgAlpha = 218) {
    const double r = rect.height() * 0.5;
    p->setPen(QPen(borderCol, 1.0));
    p->setBrush(withAlpha(surfaceCol.darker(132), bgAlpha));
    p->drawRoundedRect(rect, r, r);

    // Subtle glass specular top rim inside pill.
    p->setPen(QPen(withAlpha(Qt::white, 28), 0.8));
    p->drawLine(QPointF(rect.left() + r * 0.85, rect.top() + 0.85),
                QPointF(rect.right() - r * 0.85, rect.top() + 0.85));
}

void drawCurveAnchorNode(QPainter *p,
                         const QPointF &pos,
                         const QColor &accentCol,
                         const QColor &surfaceCol) {
    // Soft outer FabFilter-grade radial aura.
    QRadialGradient aura(pos, 13.5);
    aura.setColorAt(0.0, withAlpha(accentCol, 92));
    aura.setColorAt(0.42, withAlpha(accentCol, 34));
    aura.setColorAt(1.0, withAlpha(accentCol, 0));
    p->setPen(Qt::NoPen);
    p->setBrush(aura);
    p->drawEllipse(pos, 13.5, 13.5);

    // Sculpted smoked-glass collar ring.
    p->setPen(QPen(withAlpha(accentCol.lighter(118), 225), 1.45));
    p->setBrush(withAlpha(surfaceCol.darker(145), 222));
    p->drawEllipse(pos, 6.2, 6.2);

    // Luminous glowing jewel core + tiny white specular pinpoint.
    p->setPen(Qt::NoPen);
    p->setBrush(accentCol.lighter(115));
    p->drawEllipse(pos, 3.1, 3.1);
    p->setBrush(withAlpha(Qt::white, 215));
    p->drawEllipse(pos - QPointF(0.7, 0.7), 1.05, 1.05);
}

} // namespace

FirCurveItem::FirCurveItem(QQuickItem *parent)
    : QQuickPaintedItem(parent),
      m_kernelsDir(QDir::homePath() + QStringLiteral("/.local/share/xps17-studio-audio/kernels")) {
    setAntialiasing(true);
    setOpaquePainting(false);
    setAcceptHoverEvents(true);
    reloadKernel();
}

void FirCurveItem::componentComplete() {
    QQuickPaintedItem::componentComplete();
    // Auto-bind to root QML context `analyzer` when neither `analyzer` nor `source`
    // was explicitly bound (protects against QML `analyzer: analyzer` self-shadowing).
    if (!m_analyzer) {
        if (QQmlContext *ctx = QQmlEngine::contextForObject(this)) {
            QObject *ctxObj = ctx->contextProperty(QStringLiteral("analyzer")).value<QObject *>();
            if (ctxObj)
                setAnalyzer(ctxObj);
        }
    }
}

QObject *FirCurveItem::analyzer() const {
    return m_analyzer.data();
}

void FirCurveItem::setAnalyzer(QObject *analyzerObj) {
    auto *typed = qobject_cast<AudioAnalyzer *>(analyzerObj);
    if (m_analyzer == typed)
        return;

    if (m_analyzer)
        disconnect(m_analyzer, nullptr, this, nullptr);

    m_analyzer = typed;
    if (m_analyzer) {
        connect(m_analyzer, &AudioAnalyzer::frameUpdated, this, &FirCurveItem::onAnalyzerFrame);
        connect(m_analyzer, &AudioAnalyzer::demoModeChanged, this, &FirCurveItem::onAnalyzerFrame);
    }

    emit analyzerChanged();
    update();
}

void FirCurveItem::onAnalyzerFrame() {
    update();
}

FirCurveItem::KernelSpectrum FirCurveItem::loadWavSpectrum(const QString &wavPath) {
    QFileInfo info(wavPath);
    if (!info.exists() || !info.isFile())
        return makeFlatSpectrum();

    const QString cacheKey =
        wavPath + QStringLiteral("|") + QString::number(info.lastModified().toMSecsSinceEpoch()) +
        QStringLiteral("|") + QString::number(info.size());
    {
        QMutexLocker lock(&cacheMutex());
        const auto it = spectrumCache().constFind(cacheKey);
        if (it != spectrumCache().constEnd())
            return it.value();
    }

    QFile file(wavPath);
    if (!file.open(QIODevice::ReadOnly))
        return makeFlatSpectrum();
    const QByteArray bytes = file.readAll();
    const int byteCount = static_cast<int>(bytes.size());
    if (byteCount < 44 || !bytes.startsWith("RIFF") ||
        bytes.sliced(8, 4) != QByteArrayView("WAVE")) {
        return makeFlatSpectrum();
    }

    // Copy to std::vector so GCC's static analyzer doesn't confuse QByteArray::_empty with live data.
    const std::vector<char> raw(bytes.cbegin(), bytes.cend());
    const char *base = raw.data();

    quint16 audioFormat = 0;
    quint16 channels = 0;
    quint32 sampleRate = 48000;
    quint16 bitsPerSample = 0;
    const char *dataPtr = nullptr;
    quint32 dataSize = 0;

    int offset = 12;
    while (offset + 8 <= byteCount) {
        const char *cid = base + offset;
        const quint32 csz = readU32Le(base + offset + 4);
        const int payloadOffset = offset + 8;
        if (payloadOffset + static_cast<qint64>(csz) > byteCount)
            break;

        if (std::memcmp(cid, "fmt ", 4) == 0 && csz >= 16) {
            audioFormat = readU16Le(base + payloadOffset);
            channels = readU16Le(base + payloadOffset + 2);
            sampleRate = readU32Le(base + payloadOffset + 4);
            bitsPerSample = readU16Le(base + payloadOffset + 14);
            if (audioFormat == 0xFFFE && csz >= 40) {
                audioFormat = readU16Le(base + payloadOffset + 24);
            }
        } else if (std::memcmp(cid, "data", 4) == 0) {
            dataPtr = base + payloadOffset;
            dataSize = csz;
        }
        offset = payloadOffset + static_cast<int>(csz) + static_cast<int>(csz & 1u);
    }

    if (!dataPtr || channels == 0 || sampleRate == 0)
        return makeFlatSpectrum();

    const bool isFloat32 = (audioFormat == 3 && bitsPerSample == 32);
    const bool isPcm16 = (audioFormat == 1 && bitsPerSample == 16);
    if (!isFloat32 && !isPcm16)
        return makeFlatSpectrum();

    const std::size_t bytesPerSample = bitsPerSample / 8;
    const std::size_t frameSize = static_cast<std::size_t>(channels) * bytesPerSample;
    if (frameSize == 0)
        return makeFlatSpectrum();
    const std::size_t frames = dataSize / frameSize;
    if (frames == 0)
        return makeFlatSpectrum();

    std::vector<double> left(frames, 0.0);
    std::vector<double> right(frames, 0.0);

    for (std::size_t i = 0; i < frames; ++i) {
        const char *frame = dataPtr + i * frameSize;
        if (isFloat32) {
            float fl = 0.0f;
            std::memcpy(&fl, frame, sizeof(float));
            left[i] = static_cast<double>(fl);
            if (channels >= 2) {
                float fr = 0.0f;
                std::memcpy(&fr, frame + sizeof(float), sizeof(float));
                right[i] = static_cast<double>(fr);
            } else {
                right[i] = left[i];
            }
        } else {
            const qint16 sl = static_cast<qint16>(readU16Le(frame));
            left[i] = static_cast<double>(sl) / 32768.0;
            if (channels >= 2) {
                const qint16 sr = static_cast<qint16>(readU16Le(frame + 2));
                right[i] = static_cast<double>(sr) / 32768.0;
            } else {
                right[i] = left[i];
            }
        }
    }

    KernelSpectrum spec;
    spec.valid = true;
    spec.taps = static_cast<int>(frames);
    spec.sampleRate = static_cast<int>(sampleRate);
    spec.freqsHz = makeLogFreqGrid();
    spec.leftDb = computeLogSmoothedDb(left, spec.sampleRate, spec.freqsHz);
    spec.rightDb = computeLogSmoothedDb(right, spec.sampleRate, spec.freqsHz);

    {
        QMutexLocker lock(&cacheMutex());
        spectrumCache().insert(cacheKey, spec);
    }
    return spec;
}

QString FirCurveItem::resolveKernelPath() const {
    QString filename;
    if (m_profileId == QLatin1String("studio-deep"))
        filename = QStringLiteral("xps17-studio-deep.wav");
    else if (m_profileId == QLatin1String("studio-spatial"))
        filename = QStringLiteral("xps17-studio-spatial.wav");
    else if (m_profileId == QLatin1String("studio-ref"))
        filename = QStringLiteral("xps17-studio-reference.wav");
    else if (m_profileId == QLatin1String("studio-voice"))
        filename = QStringLiteral("xps17-studio-voice.wav");
    else
        return {};
    return m_kernelsDir + QStringLiteral("/") + filename;
}

void FirCurveItem::reloadKernel() {
    const QString path = resolveKernelPath();
    m_spectrum = path.isEmpty() ? makeFlatSpectrum() : loadWavSpectrum(path);
    const bool loaded = m_spectrum.valid;
    const int taps = m_spectrum.taps;
    if (loaded != m_kernelLoaded || taps != m_kernelTaps) {
        m_kernelLoaded = loaded;
        m_kernelTaps = taps;
        emit kernelChanged();
    }
    recomputeHoverReadout();
    update();
}

void FirCurveItem::setProfileId(const QString &id) {
    if (m_profileId == id)
        return;
    m_profileId = id;
    emit profileIdChanged();
    reloadKernel();
}

void FirCurveItem::setKernelsDir(const QString &dir) {
    if (m_kernelsDir == dir)
        return;
    m_kernelsDir = dir;
    emit kernelsDirChanged();
    reloadKernel();
}

void FirCurveItem::setBassDepth(double v) {
    if (qFuzzyCompare(m_bassDepth, v))
        return;
    m_bassDepth = v;
    emit curveChanged();
    recomputeHoverReadout();
    update();
}

void FirCurveItem::setPhysicalBassHz(double v) {
    if (qFuzzyCompare(m_physicalBassHz, v))
        return;
    m_physicalBassHz = v;
    emit curveChanged();
    recomputeHoverReadout();
    update();
}

void FirCurveItem::setWarmthBody(double v) {
    if (qFuzzyCompare(m_warmthBody, v))
        return;
    m_warmthBody = v;
    emit curveChanged();
    recomputeHoverReadout();
    update();
}

void FirCurveItem::setSpatialXtc(double v) {
    if (qFuzzyCompare(m_spatialXtc, v))
        return;
    m_spatialXtc = v;
    emit curveChanged();
    recomputeHoverReadout();
    update();
}

void FirCurveItem::setStageDepth(double v) {
    if (qFuzzyCompare(m_stageDepth, v))
        return;
    m_stageDepth = v;
    emit curveChanged();
    recomputeHoverReadout();
    update();
}

void FirCurveItem::setDriveDb(double v) {
    if (qFuzzyCompare(m_driveDb, v))
        return;
    m_driveDb = v;
    emit curveChanged();
    recomputeHoverReadout();
    update();
}

void FirCurveItem::setCeilingDbfs(double v) {
    if (qFuzzyCompare(m_ceilingDbfs, v))
        return;
    m_ceilingDbfs = v;
    emit curveChanged();
    update();
}

void FirCurveItem::setBypassed(bool v) {
    if (m_bypassed == v)
        return;
    m_bypassed = v;
    emit curveChanged();
    recomputeHoverReadout();
    update();
}

void FirCurveItem::setShowCrossover(bool v) {
    if (m_showCrossover == v)
        return;
    m_showCrossover = v;
    emit appearanceChanged();
    update();
}

void FirCurveItem::setShowRightChannel(bool v) {
    if (m_showRightChannel == v)
        return;
    m_showRightChannel = v;
    emit appearanceChanged();
    recomputeHoverReadout();
    update();
}

void FirCurveItem::setAccentColor(const QColor &c) {
    if (m_accentColor == c)
        return;
    m_accentColor = c;
    emit appearanceChanged();
    update();
}

void FirCurveItem::setSecondaryColor(const QColor &c) {
    if (m_secondaryColor == c)
        return;
    m_secondaryColor = c;
    emit appearanceChanged();
    update();
}

void FirCurveItem::setGridColor(const QColor &c) {
    if (m_gridColor == c)
        return;
    m_gridColor = c;
    emit appearanceChanged();
    update();
}

void FirCurveItem::setTextColor(const QColor &c) {
    if (m_textColor == c)
        return;
    m_textColor = c;
    emit appearanceChanged();
    update();
}

void FirCurveItem::setSurfaceColor(const QColor &c) {
    if (m_surfaceColor == c)
        return;
    m_surfaceColor = c;
    emit appearanceChanged();
    update();
}

void FirCurveItem::setRadius(int r) {
    const int clamped = std::max(0, r);
    if (m_radius == clamped)
        return;
    m_radius = clamped;
    emit appearanceChanged();
    update();
}

void FirCurveItem::setHoverX(double x) {
    if (qFuzzyCompare(m_hoverX, x))
        return;
    m_hoverX = x;
    recomputeHoverReadout();
    update();
}

void FirCurveItem::setHoverActive(bool active) {
    if (m_hoverActive == active)
        return;
    m_hoverActive = active;
    recomputeHoverReadout();
    update();
}

void FirCurveItem::hoverMoveEvent(QHoverEvent *event) {
    const QRectF p = plotRect();
    const double x = event->position().x();
    const bool inside = p.width() > 4.0 && x >= p.left() && x <= p.right() &&
                        event->position().y() >= p.top() && event->position().y() <= p.bottom();
    m_hoverActive = inside;
    m_hoverX = inside ? x : -1.0;
    recomputeHoverReadout();
    update();
}

void FirCurveItem::hoverLeaveEvent(QHoverEvent *) {
    if (m_hoverActive) {
        m_hoverActive = false;
        m_hoverX = -1.0;
        recomputeHoverReadout();
        update();
    }
}

void FirCurveItem::geometryChange(const QRectF &newGeometry, const QRectF &oldGeometry) {
    QQuickPaintedItem::geometryChange(newGeometry, oldGeometry);
    if (m_hoverActive)
        recomputeHoverReadout();
    update();
}

QRectF FirCurveItem::plotRect() const {
    const double left = 40.0;
    const double right = 14.0;
    const double top = 14.0;
    const double bottom = 24.0;
    return QRectF(left, top, std::max(10.0, width() - left - right),
                  std::max(10.0, height() - top - bottom));
}

double FirCurveItem::freqToX(double hz, const QRectF &plot) const {
    const double clamped = std::clamp(hz, kMinFreqHz, kMaxFreqHz);
    const double t =
        (std::log10(clamped) - std::log10(kMinFreqHz)) / (std::log10(kMaxFreqHz) - std::log10(kMinFreqHz));
    return plot.left() + t * plot.width();
}

double FirCurveItem::xToFreq(double x, const QRectF &plot) const {
    const double t = std::clamp((x - plot.left()) / std::max(1.0, plot.width()), 0.0, 1.0);
    return std::pow(10.0, std::log10(kMinFreqHz) + t * (std::log10(kMaxFreqHz) - std::log10(kMinFreqHz)));
}

double FirCurveItem::dbToY(double db, const QRectF &plot) const {
    const double clamped = std::clamp(db, kMinDb, kMaxDb);
    const double t = (clamped - kMinDb) / (kMaxDb - kMinDb);
    return plot.bottom() - t * plot.height();
}

double FirCurveItem::modulatedDbAt(int binIndex, bool rightChannel) const {
    if (binIndex < 0 || binIndex >= m_spectrum.freqsHz.size())
        return 0.0;
    const double f = m_spectrum.freqsHz[binIndex];
    double db = rightChannel ? m_spectrum.rightDb[binIndex] : m_spectrum.leftDb[binIndex];

    const ProfileRefDefaults def = defaultsFor(m_profileId);

    // 1. 4th-order Butterworth high-pass shift relative to the profile's default cutoff.
    const double fc = std::clamp(m_physicalBassHz, 65.0, 180.0);
    const double hpNew = -10.0 * std::log10(1.0 + std::pow(fc / f, 8.0));
    const double hpDef = -10.0 * std::log10(1.0 + std::pow(def.physicalBassHz / f, 8.0));
    db += (hpNew - hpDef);

    // 2. Bass Depth harmonic low-end weight (centered across 50..160 Hz).
    const double bassOct = std::log2(f / 88.0);
    const double bassShape = std::exp(-0.5 * (bassOct / 0.78) * (bassOct / 0.78));
    db += (m_bassDepth - def.bassDepth) * 4.5 * bassShape;

    // 3. Warmth & Body lower-midrange contour (centered around 210 Hz).
    const double warmthOct = std::log2(f / 210.0);
    const double warmthShape = std::exp(-0.5 * (warmthOct / 0.68) * (warmthOct / 0.68));
    db += (m_warmthBody - def.warmthBody) * 3.8 * warmthShape;

    // 4. Stage Depth subtle presence/ambience lift around 1.6 kHz.
    const double stageOct = std::log2(f / 1600.0);
    const double stageShape = std::exp(-0.5 * (stageOct / 0.95) * (stageOct / 0.95));
    db += (m_stageDepth - def.stageDepth) * 1.4 * stageShape;

    // 5. Spatial XTC mid-high clarity & subtle L/R stereo divergence cue.
    const double xtcOct = std::log2(f / 2800.0);
    const double xtcShape = std::exp(-0.5 * (xtcOct / 1.05) * (xtcOct / 1.05));
    const double xtcDelta = m_spatialXtc - def.spatialXtc;
    db += xtcDelta * (1.2 + (rightChannel ? 0.45 : -0.45)) * xtcShape;

    // 6. Mastering Drive gentle density lift so loudness authority is visible without pegging the plot.
    db += (m_driveDb - def.driveDb) * 0.16;

    return db;
}

QVariantMap FirCurveItem::sampleAtFrequency(double hz) const {
    QVariantMap result;
    if (m_spectrum.freqsHz.isEmpty())
        return result;

    const double clampedHz = std::clamp(hz, kMinFreqHz, kMaxFreqHz);
    const double logMin = std::log10(kMinFreqHz);
    const double logMax = std::log10(kMaxFreqHz);
    const double frac =
        (std::log10(clampedHz) - logMin) / (logMax - logMin) * (m_spectrum.freqsHz.size() - 1);
    const int idx = std::clamp(static_cast<int>(std::lround(frac)), 0,
                               static_cast<int>(m_spectrum.freqsHz.size()) - 1);

    const double lDb = m_bypassed ? 0.0 : modulatedDbAt(idx, false);
    const double rDb = m_bypassed ? 0.0 : modulatedDbAt(idx, true);
    result.insert(QStringLiteral("hz"), clampedHz);
    result.insert(QStringLiteral("leftDb"), lDb);
    result.insert(QStringLiteral("rightDb"), rDb);
    result.insert(QStringLiteral("rawLeftDb"), m_spectrum.leftDb[idx]);
    result.insert(QStringLiteral("rawRightDb"), m_spectrum.rightDb[idx]);
    return result;
}

void FirCurveItem::recomputeHoverReadout() {
    QString nextFreq;
    QString nextDb;
    if (m_hoverActive && m_hoverX >= 0.0 && !m_spectrum.freqsHz.isEmpty()) {
        const QRectF p = plotRect();
        const double hz = xToFreq(m_hoverX, p);
        const QVariantMap sample = sampleAtFrequency(hz);
        nextFreq = formatFrequency(hz);
        if (m_showRightChannel && !m_bypassed) {
            nextDb = QStringLiteral("L %1 · R %2")
                         .arg(formatSignedDb(sample.value(QStringLiteral("leftDb")).toDouble()),
                              formatSignedDb(sample.value(QStringLiteral("rightDb")).toDouble()));
        } else {
            nextDb = formatSignedDb(sample.value(QStringLiteral("leftDb")).toDouble());
        }
    }
    if (nextFreq != m_hoverFreqText || nextDb != m_hoverDbText) {
        m_hoverFreqText = nextFreq;
        m_hoverDbText = nextDb;
    }
    emit hoverChanged();
}

void FirCurveItem::paint(QPainter *painter) {
    if (!painter || width() < 20.0 || height() < 20.0)
        return;

    const QRectF bounds = boundingRect();
    painter->save();
    painter->setRenderHints(QPainter::Antialiasing | QPainter::TextAntialiasing | QPainter::SmoothPixmapTransform, true);

    const double clipRadius = std::min({static_cast<double>(m_radius), bounds.width() * 0.25, bounds.height() * 0.25});
    if (clipRadius > 0.5) {
        QPainterPath clipPath;
        clipPath.addRoundedRect(bounds, clipRadius, clipRadius);
        painter->setClipPath(clipPath);
    }

    // 0. Deep recessed smoked-obsidian studio backdrop matching SpectrumItem.
    {
        QLinearGradient bgGrad(bounds.topLeft(), bounds.bottomLeft());
        bgGrad.setColorAt(0.0, m_surfaceColor.lighter(108));
        bgGrad.setColorAt(0.55, m_surfaceColor);
        bgGrad.setColorAt(1.0, m_surfaceColor.darker(130));
        painter->fillRect(bounds, bgGrad);

        QRadialGradient vignette(bounds.center(), std::max(bounds.width(), bounds.height()) * 0.72);
        vignette.setColorAt(0.0, QColor(0, 0, 0, 0));
        vignette.setColorAt(0.75, QColor(0, 0, 0, 16));
        vignette.setColorAt(1.0, QColor(0, 0, 0, 72));
        painter->fillRect(bounds, vignette);
    }

    const QRectF plot = plotRect();
    const double zeroY = dbToY(0.0, plot);
    const QFont monoFont = makeMonoFont(9.5, QFont::Medium);
    const QFont boldMonoFont = makeMonoFont(9.5, QFont::DemiBold);
    painter->setFont(monoFont);

    // 1. Minimal edge-softened horizontal dB hairlines & crisp `0 dB` reference horizon.
    const double dbTicks[] = {-18.0, -12.0, -6.0, 0.0, 6.0, 12.0};
    for (double db : dbTicks) {
        const double y = dbToY(db, plot);
        const bool isZero = qFuzzyIsNull(db);
        if (isZero) {
            QLinearGradient zGrad(QPointF(plot.left(), y), QPointF(plot.right(), y));
            zGrad.setColorAt(0.0, withAlpha(m_textColor, 48));
            zGrad.setColorAt(0.18, withAlpha(m_textColor, 118));
            zGrad.setColorAt(0.82, withAlpha(m_textColor, 118));
            zGrad.setColorAt(1.0, withAlpha(m_textColor, 48));
            painter->setPen(QPen(zGrad, 1.1));
            painter->drawLine(QPointF(plot.left(), y), QPointF(plot.right(), y));
        } else {
            QLinearGradient hGrad(QPointF(plot.left(), y), QPointF(plot.right(), y));
            hGrad.setColorAt(0.0, withAlpha(m_gridColor, 18));
            hGrad.setColorAt(0.12, withAlpha(m_gridColor, 72));
            hGrad.setColorAt(0.88, withAlpha(m_gridColor, 72));
            hGrad.setColorAt(1.0, withAlpha(m_gridColor, 18));
            painter->setPen(QPen(hGrad, 0.8));
            painter->drawLine(QPointF(plot.left(), y), QPointF(plot.right(), y));
        }

        painter->setPen(withAlpha(m_textColor, isZero ? 205 : 132));
        const QString lbl =
            db > 0 ? QStringLiteral("+%1").arg(static_cast<int>(db)) : QString::number(static_cast<int>(db));
        painter->drawText(QRectF(2.0, y - 7.0, plot.left() - 8.0, 14.0),
                          Qt::AlignRight | Qt::AlignVCenter, lbl);
    }

    // 2. Log-spaced vertical frequency hairlines (soft top/bottom fade) & bottom labels.
    struct FreqTick {
        double hz;
        const char *label;
    };
    const FreqTick freqTicks[] = {
        {30.0, "30"},    {60.0, "60"},    {100.0, "100"},  {200.0, "200"},  {500.0, "500"},
        {1000.0, "1k"},  {2000.0, "2k"},  {5000.0, "5k"},  {10000.0, "10k"}, {20000.0, "20k"},
    };
    for (const auto &tick : freqTicks) {
        const double x = freqToX(tick.hz, plot);
        QLinearGradient vGrad(QPointF(x, plot.top()), QPointF(x, plot.bottom()));
        vGrad.setColorAt(0.0, withAlpha(m_gridColor, 12));
        vGrad.setColorAt(0.45, withAlpha(m_gridColor, 64));
        vGrad.setColorAt(1.0, withAlpha(m_gridColor, 34));
        painter->setPen(QPen(vGrad, 0.8));
        painter->drawLine(QPointF(x, plot.top()), QPointF(x, plot.bottom()));

        painter->setPen(withAlpha(m_textColor, 148));
        painter->drawText(QRectF(x - 18.0, plot.bottom() + 4.0, 36.0, 16.0),
                          Qt::AlignHCenter | Qt::AlignTop, QLatin1String(tick.label));
    }

    // Clip acoustic visualization layers cleanly inside the plot frame.
    painter->save();
    painter->setClipRect(plot.adjusted(-1.0, -2.0, 1.0, 2.0));

    // 3. Soft translucent live 64-band RTA spectrum glowing gently BEHIND the 32,768-tap FIR curves.
    const bool rtaActive = m_analyzer && (m_analyzer->hasSignal() || m_analyzer->demoMode());
    if (rtaActive) {
        const auto &bands = m_analyzer->bandsData();
        const double rtaScale = m_bypassed ? 0.48 : 1.0;
        const double rtaUsableH = plot.height() * 0.76;

        std::vector<QPointF> rtaPts;
        rtaPts.reserve(AudioAnalyzer::kBandCount + 2);
        const double firstY = plot.bottom() - std::clamp<double>(bands[0], 0.0, 1.0) * rtaUsableH * 0.85;
        rtaPts.emplace_back(plot.left(), firstY);
        for (int i = 0; i < AudioAnalyzer::kBandCount; ++i) {
            const double hz = AudioAnalyzer::bandCenterHz(i);
            const double x = freqToX(hz, plot);
            const double v = std::clamp<double>(bands[i], 0.0, 1.0);
            rtaPts.emplace_back(x, plot.bottom() - v * rtaUsableH);
        }
        const double lastY =
            plot.bottom() - std::clamp<double>(bands[AudioAnalyzer::kBandCount - 1], 0.0, 1.0) * rtaUsableH * 0.85;
        rtaPts.emplace_back(plot.right(), lastY);

        const QPainterPath rtaFill = buildCatmullRomPath(rtaPts, plot.top(), plot.bottom(), true, plot.bottom());
        const QPainterPath rtaStroke = buildCatmullRomPath(rtaPts, plot.top(), plot.bottom(), false, plot.bottom());

        // Soft FabFilter Pro-Q 4 velvet translucent vertical RTA curtain fill.
        const QColor rtaTint = lerpColor(m_secondaryColor, m_accentColor, 0.36);
        QLinearGradient rtaGrad(QPointF(plot.left(), plot.top() + plot.height() * 0.14), QPointF(plot.left(), plot.bottom()));
        rtaGrad.setColorAt(0.0, withAlpha(rtaTint, static_cast<int>(64 * rtaScale)));
        rtaGrad.setColorAt(0.48, withAlpha(m_secondaryColor, static_cast<int>(30 * rtaScale)));
        rtaGrad.setColorAt(1.0, withAlpha(m_secondaryColor, static_cast<int>(5 * rtaScale)));
        painter->setPen(Qt::NoPen);
        painter->setBrush(rtaGrad);
        painter->drawPath(rtaFill);

        // Soft feathered horizontal sheen tucked just below the live RTA crest (no harsh stripes).
        painter->save();
        painter->setClipPath(rtaFill, Qt::IntersectClip);
        painter->setBrush(Qt::NoBrush);
        painter->setPen(QPen(withAlpha(rtaTint, static_cast<int>(34 * rtaScale)),
                             10.0, Qt::SolidLine, Qt::RoundCap, Qt::RoundJoin));
        painter->drawPath(rtaStroke);
        painter->restore();

        // Delicate luminous RTA ridge line.
        QLinearGradient rtaEdge(plot.topLeft(), plot.topRight());
        rtaEdge.setColorAt(0.0, withAlpha(m_accentColor, static_cast<int>(62 * rtaScale)));
        rtaEdge.setColorAt(0.55, withAlpha(m_secondaryColor, static_cast<int>(76 * rtaScale)));
        rtaEdge.setColorAt(1.0, withAlpha(m_secondaryColor.lighter(120), static_cast<int>(58 * rtaScale)));
        painter->setBrush(Qt::NoBrush);
        painter->setPen(QPen(rtaEdge, 1.05, Qt::SolidLine, Qt::RoundCap, Qt::RoundJoin));
        painter->drawPath(rtaStroke);
    }

    // 4. Sleek luminous vertical dashed `LR4 2.3 kHz` crossover beam + rounded frosted pill badge.
    QRectF xoBadgeRect;
    if (m_showCrossover) {
        const double xoX = freqToX(kCrossoverHz, plot);

        // Soft glowing optical beam straddling the 2.3 kHz hardware crossover frequency.
        QLinearGradient beamH(QPointF(xoX - 9.0, plot.top()), QPointF(xoX + 9.0, plot.top()));
        beamH.setColorAt(0.0, withAlpha(m_accentColor, 0));
        beamH.setColorAt(0.5, withAlpha(m_accentColor, m_bypassed ? 12 : 28));
        beamH.setColorAt(1.0, withAlpha(m_accentColor, 0));
        painter->fillRect(QRectF(xoX - 9.0, plot.top(), 18.0, plot.height()), beamH);

        QPen xoPen(withAlpha(m_accentColor.lighter(112), m_bypassed ? 95 : 178), 1.2, Qt::DashLine);
        xoPen.setDashPattern({4.0, 4.0});
        painter->setPen(xoPen);
        painter->drawLine(QPointF(xoX, plot.top()), QPointF(xoX, plot.bottom()));

        const QString xoLabel = QStringLiteral("LR4 2.3 kHz");
        painter->setFont(boldMonoFont);
        const QFontMetricsF fm(boldMonoFont);
        const double badgeW = fm.horizontalAdvance(xoLabel) + 22.0;
        const double badgeH = 20.0;
        const double badgeX = std::min(plot.right() - badgeW - 4.0, xoX + 7.0);
        xoBadgeRect = QRectF(badgeX, plot.top() + 5.0, badgeW, badgeH);

        drawFrostedPill(painter, xoBadgeRect, m_surfaceColor, withAlpha(m_accentColor, 165), 228);

        // Tiny glowing dot + crisp label inside crossover pill.
        const QPointF dotCenter(xoBadgeRect.left() + 9.0, xoBadgeRect.center().y());
        painter->setPen(Qt::NoPen);
        painter->setBrush(withAlpha(m_accentColor, 85));
        painter->drawEllipse(dotCenter, 4.2, 4.2);
        painter->setBrush(m_accentColor.lighter(115));
        painter->drawEllipse(dotCenter, 2.2, 2.2);

        painter->setPen(withAlpha(m_textColor, 232));
        painter->drawText(xoBadgeRect.adjusted(14.0, 0.0, -4.0, 0.0), Qt::AlignVCenter | Qt::AlignLeft, xoLabel);
        painter->setFont(monoFont);
    }

    // 5. Build & render Left & Right 32,768-tap FIR response curves with area fill toward `0 dB` & multi-pass soft bloom.
    auto buildCurvePath = [&](bool rightChannel, bool forceFlat) -> QPainterPath {
        QPainterPath path;
        const int n = m_spectrum.freqsHz.size();
        if (n < 2)
            return path;

        QVector<QPointF> pts;
        pts.reserve(n);
        for (int i = 0; i < n; ++i) {
            const double x = freqToX(m_spectrum.freqsHz[i], plot);
            const double db = forceFlat ? 0.0 : modulatedDbAt(i, rightChannel);
            const double y = dbToY(db, plot);
            pts.append(QPointF(x, y));
        }

        path.moveTo(pts.first());
        for (int i = 1; i < pts.size() - 1; ++i) {
            const QPointF mid = (pts[i] + pts[i + 1]) * 0.5;
            path.quadTo(pts[i], mid);
        }
        path.lineTo(pts.last());
        return path;
    };

    if (m_bypassed) {
        // Ghosted active FIR reference trace behind the bypassed flat 0 dB line.
        const QPainterPath ghostPath = buildCurvePath(false, false);
        QPen ghostPen(withAlpha(m_accentColor, 76), 1.35, Qt::DashLine);
        ghostPen.setDashPattern({3.0, 4.0});
        painter->setPen(ghostPen);
        painter->setBrush(Qt::NoBrush);
        painter->drawPath(ghostPath);

        const QPainterPath flatPath = buildCurvePath(false, true);
        painter->setPen(QPen(withAlpha(m_textColor, 48), 6.0, Qt::SolidLine, Qt::RoundCap, Qt::RoundJoin));
        painter->drawPath(flatPath);
        painter->setPen(QPen(withAlpha(m_textColor, 210), 2.0, Qt::SolidLine, Qt::RoundCap, Qt::RoundJoin));
        painter->drawPath(flatPath);
    } else {
        const QPainterPath leftPath = buildCurvePath(false, false);
        const double zeroStop = std::clamp((zeroY - plot.top()) / std::max(1.0, plot.height()), 0.05, 0.95);

        // Translucent gradient area fill toward the `0 dB` reference line (boosts glow up, cuts glow down).
        QPainterPath leftZeroFill = leftPath;
        leftZeroFill.lineTo(plot.right(), zeroY);
        leftZeroFill.lineTo(plot.left(), zeroY);
        leftZeroFill.closeSubpath();

        QLinearGradient fillGrad(plot.left(), plot.top(), plot.left(), plot.bottom());
        fillGrad.setColorAt(0.0, withAlpha(m_accentColor.lighter(112), 104));
        fillGrad.setColorAt(zeroStop * 0.58, withAlpha(m_accentColor, 46));
        fillGrad.setColorAt(zeroStop, withAlpha(m_accentColor, 8));
        fillGrad.setColorAt(zeroStop + (1.0 - zeroStop) * 0.45, withAlpha(m_accentColor, 34));
        fillGrad.setColorAt(1.0, withAlpha(m_accentColor.darker(115), 62));
        painter->setPen(Qt::NoPen);
        painter->setBrush(fillGrad);
        painter->drawPath(leftZeroFill);

        // Right channel calibration curve: subtle translucent fill toward 0 dB + 3-pass soft glow.
        if (m_showRightChannel) {
            const QPainterPath rightPath = buildCurvePath(true, false);

            QPainterPath rightZeroFill = rightPath;
            rightZeroFill.lineTo(plot.right(), zeroY);
            rightZeroFill.lineTo(plot.left(), zeroY);
            rightZeroFill.closeSubpath();

            QLinearGradient rFillGrad(plot.left(), plot.top(), plot.left(), plot.bottom());
            rFillGrad.setColorAt(0.0, withAlpha(m_secondaryColor, 44));
            rFillGrad.setColorAt(zeroStop, withAlpha(m_secondaryColor, 4));
            rFillGrad.setColorAt(1.0, withAlpha(m_secondaryColor, 26));
            painter->setPen(Qt::NoPen);
            painter->setBrush(rFillGrad);
            painter->drawPath(rightZeroFill);

            painter->setBrush(Qt::NoBrush);
            painter->setPen(QPen(withAlpha(m_secondaryColor, 26), 8.0, Qt::SolidLine, Qt::RoundCap, Qt::RoundJoin));
            painter->drawPath(rightPath);
            painter->setPen(QPen(withAlpha(m_secondaryColor, 64), 3.8, Qt::SolidLine, Qt::RoundCap, Qt::RoundJoin));
            painter->drawPath(rightPath);
            painter->setPen(QPen(withAlpha(m_secondaryColor.lighter(110), 238), 1.65, Qt::SolidLine, Qt::RoundCap, Qt::RoundJoin));
            painter->drawPath(rightPath);
        }

        // Left channel primary curve: 3-pass luminous outer bloom + crisp bright core.
        painter->setBrush(Qt::NoBrush);
        painter->setPen(QPen(withAlpha(m_accentColor, 32), 9.5, Qt::SolidLine, Qt::RoundCap, Qt::RoundJoin));
        painter->drawPath(leftPath);
        painter->setPen(QPen(withAlpha(m_accentColor, 78), 4.4, Qt::SolidLine, Qt::RoundCap, Qt::RoundJoin));
        painter->drawPath(leftPath);
        painter->setPen(QPen(withAlpha(m_accentColor.lighter(115), 252), 2.15, Qt::SolidLine, Qt::RoundCap, Qt::RoundJoin));
        painter->drawPath(leftPath);

        // 6. Glowing interactive curve-anchor nodes at `physicalBassHz` (Low-End Reach) & `250 Hz` (Warmth Body).
        const double bassHz = std::clamp(m_physicalBassHz, 65.0, 180.0);
        const QVariantMap bassSample = sampleAtFrequency(bassHz);
        const QVariantMap warmSample = sampleAtFrequency(kWarmthAnchorHz);

        const QPointF bassPos(freqToX(bassHz, plot),
                              dbToY(bassSample.value(QStringLiteral("leftDb")).toDouble(), plot));
        const QPointF warmPos(freqToX(kWarmthAnchorHz, plot),
                              dbToY(warmSample.value(QStringLiteral("leftDb")).toDouble(), plot));

        // Subtle vertical frequency pin lines from anchors to `0 dB` reference horizon.
        QPen pinPen(withAlpha(m_accentColor, 72), 0.9, Qt::DotLine);
        painter->setPen(pinPen);
        painter->drawLine(bassPos, QPointF(bassPos.x(), zeroY));
        QPen warmPinPen(withAlpha(m_secondaryColor, 72), 0.9, Qt::DotLine);
        painter->setPen(warmPinPen);
        painter->drawLine(warmPos, QPointF(warmPos.x(), zeroY));

        // Draw glowing anchor nodes.
        drawCurveAnchorNode(painter, bassPos, m_accentColor, m_surfaceColor);
        drawCurveAnchorNode(painter, warmPos, m_secondaryColor, m_surfaceColor);

        // Compact frosted Hz tags right beside the moving anchor nodes (collision-safe).
        const QFont tagFont = makeMonoFont(8.8, QFont::DemiBold);
        painter->setFont(tagFont);
        const QFontMetricsF tfm(tagFont);
        const QString bassTag = QStringLiteral("%1 Hz").arg(static_cast<int>(std::lround(bassHz)));
        const QString warmTag = QStringLiteral("250 Hz");

        const double tagH = 16.0;
        const double bassTagW = tfm.horizontalAdvance(bassTag) + 12.0;
        const double warmTagW = tfm.horizontalAdvance(warmTag) + 12.0;

        // Place Low-End Reach tag to the lower-left of its dot (flips right if too close to plot left).
        double bassTagX = bassPos.x() - bassTagW - 9.0;
        if (bassTagX < plot.left() + 4.0)
            bassTagX = bassPos.x() + 10.0;
        const double bassTagY = std::clamp(bassPos.y() + 6.0, plot.top() + 26.0, plot.bottom() - tagH - 4.0);
        const QRectF bassTagRect(bassTagX, bassTagY, bassTagW, tagH);

        // Place Warmth Body 250 Hz tag above-right of its dot (clamped away from bassTagRect & legend).
        double warmTagX = warmPos.x() + 10.0;
        if (warmTagX + warmTagW > plot.right() - 4.0)
            warmTagX = warmPos.x() - warmTagW - 10.0;
        double warmTagY = std::clamp(warmPos.y() - tagH - 7.0, plot.top() + 6.0, plot.bottom() - tagH - 4.0);
        QRectF warmTagRect(warmTagX, warmTagY, warmTagW, tagH);
        if (warmTagRect.intersects(bassTagRect.adjusted(-4.0, -4.0, 4.0, 4.0))) {
            warmTagRect.moveTop(std::max(plot.top() + 6.0, bassTagRect.top() - tagH - 5.0));
        }

        drawFrostedPill(painter, bassTagRect, m_surfaceColor, withAlpha(m_accentColor, 145), 215);
        painter->setPen(withAlpha(m_textColor, 228));
        painter->drawText(bassTagRect, Qt::AlignCenter, bassTag);

        drawFrostedPill(painter, warmTagRect, m_surfaceColor, withAlpha(m_secondaryColor, 145), 215);
        painter->setPen(withAlpha(m_textColor, 228));
        painter->drawText(warmTagRect, Qt::AlignCenter, warmTag);
        painter->setFont(monoFont);
    }

    // 7. Sleek glass floating crosshair + Hz/dB readout badge on hover.
    if (m_hoverActive && m_hoverX >= plot.left() && m_hoverX <= plot.right()) {
        const double hz = xToFreq(m_hoverX, plot);
        const QVariantMap sample = sampleAtFrequency(hz);
        const double lDb = sample.value(QStringLiteral("leftDb")).toDouble();
        const double rDb = sample.value(QStringLiteral("rightDb")).toDouble();
        const double lY = dbToY(lDb, plot);
        const double rY = dbToY(rDb, plot);

        // Luminous vertical & horizontal crosshair hairlines.
        QLinearGradient crossV(QPointF(m_hoverX, plot.top()), QPointF(m_hoverX, plot.bottom()));
        crossV.setColorAt(0.0, withAlpha(m_textColor, 24));
        crossV.setColorAt(0.5, withAlpha(m_textColor, 128));
        crossV.setColorAt(1.0, withAlpha(m_textColor, 24));
        painter->setPen(QPen(crossV, 1.0, Qt::DashLine));
        painter->drawLine(QPointF(m_hoverX, plot.top()), QPointF(m_hoverX, plot.bottom()));

        painter->setPen(QPen(withAlpha(m_textColor, 54), 0.85, Qt::DotLine));
        painter->drawLine(QPointF(plot.left(), lY), QPointF(plot.right(), lY));

        if (m_showRightChannel && !m_bypassed) {
            painter->setPen(Qt::NoPen);
            painter->setBrush(withAlpha(m_secondaryColor, 78));
            painter->drawEllipse(QPointF(m_hoverX, rY), 7.2, 7.2);
            painter->setPen(QPen(m_surfaceColor, 1.4));
            painter->setBrush(m_secondaryColor.lighter(110));
            painter->drawEllipse(QPointF(m_hoverX, rY), 3.7, 3.7);
        }

        const QColor dotCol = m_bypassed ? m_textColor : m_accentColor;
        painter->setPen(Qt::NoPen);
        painter->setBrush(withAlpha(dotCol, 86));
        painter->drawEllipse(QPointF(m_hoverX, lY), 8.2, 8.2);
        painter->setPen(QPen(m_surfaceColor, 1.5));
        painter->setBrush(dotCol.lighter(115));
        painter->drawEllipse(QPointF(m_hoverX, lY), 4.2, 4.2);

        const QString pillText = QStringLiteral("%1 · %2").arg(m_hoverFreqText, m_hoverDbText);
        painter->setFont(boldMonoFont);
        const QFontMetricsF fm(boldMonoFont);
        const double pillW = fm.horizontalAdvance(pillText) + 20.0;
        const double pillH = 24.0;
        double pillX = m_hoverX + 12.0;
        if (pillX + pillW > plot.right() - 4.0)
            pillX = m_hoverX - pillW - 12.0;
        pillX = std::clamp(pillX, plot.left() + 4.0, std::max(plot.left() + 4.0, plot.right() - pillW - 4.0));
        const double pillY = std::clamp(lY - pillH - 12.0, plot.top() + 5.0, plot.bottom() - pillH - 5.0);

        const QRectF pillRect(pillX, pillY, pillW, pillH);
        drawFrostedPill(painter, pillRect, m_surfaceColor, withAlpha(m_accentColor, 185), 238);

        painter->setPen(withAlpha(m_textColor, 242));
        painter->drawText(pillRect, Qt::AlignCenter, pillText);
        painter->setFont(monoFont);
    }

    painter->restore(); // unclip plot

    // 8. Refined frosted smoked-glass channel legend pill in top-left corner of plot.
    {
        painter->setFont(boldMonoFont);
        const QFontMetricsF fm(boldMonoFont);

        struct ChipItem {
            QColor color;
            QString label;
        };
        std::vector<ChipItem> chips;
        if (m_bypassed) {
            chips.push_back({m_textColor, tr("Bypass (0 dB)")});
        } else {
            chips.push_back({m_accentColor, QStringLiteral("L")});
            if (m_showRightChannel)
                chips.push_back({m_secondaryColor, QStringLiteral("R")});
            if (rtaActive)
                chips.push_back({lerpColor(m_secondaryColor, m_accentColor, 0.36), QStringLiteral("RTA")});
        }

        double contentW = 0.0;
        for (std::size_t i = 0; i < chips.size(); ++i) {
            contentW += 11.0 + fm.horizontalAdvance(chips[i].label);
            if (i + 1 < chips.size())
                contentW += 10.0;
        }
        const double pillW = contentW + 18.0;
        const double pillH = 20.0;
        const QRectF legRect(plot.left() + 8.0, plot.top() + 5.0, pillW, pillH);
        drawFrostedPill(painter, legRect, m_surfaceColor, withAlpha(Qt::white, 28), 185);

        double cx = legRect.left() + 10.0;
        const double cy = legRect.center().y();
        for (std::size_t i = 0; i < chips.size(); ++i) {
            painter->setPen(Qt::NoPen);
            painter->setBrush(withAlpha(chips[i].color, 85));
            painter->drawEllipse(QPointF(cx + 2.5, cy), 4.2, 4.2);
            painter->setBrush(chips[i].color.lighter(112));
            painter->drawEllipse(QPointF(cx + 2.5, cy), 2.3, 2.3);
            painter->setPen(withAlpha(m_textColor, 220));
            painter->drawText(QPointF(cx + 9.0, cy + 3.4), chips[i].label);
            cx += 11.0 + fm.horizontalAdvance(chips[i].label) + 10.0;
        }
    }

    // 9. Micro-specular top glass rim inside panel.
    QLinearGradient rimGrad(bounds.topLeft(), bounds.topRight());
    rimGrad.setColorAt(0.0, withAlpha(Qt::white, 0));
    rimGrad.setColorAt(0.22, withAlpha(Qt::white, 22));
    rimGrad.setColorAt(0.78, withAlpha(Qt::white, 22));
    rimGrad.setColorAt(1.0, withAlpha(Qt::white, 0));
    painter->setPen(QPen(rimGrad, 1.0));
    painter->drawLine(QPointF(bounds.left() + clipRadius, bounds.top() + 0.5),
                      QPointF(bounds.right() - clipRadius, bounds.top() + 0.5));

    painter->restore();
}
