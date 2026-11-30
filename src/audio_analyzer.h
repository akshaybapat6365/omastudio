#pragma once

#include <QByteArray>
#include <QElapsedTimer>
#include <QObject>
#include <QPointF>
#include <QProcess>
#include <QString>
#include <QTimer>
#include <QVariantList>

#include <array>
#include <vector>

// Real-time 60 fps stereo FFT spectrum analyzer, ballistic level/LUFS meter,
// and Mid/Side Lissajous vectorscope feed for Studio Audio (`omastudio`).
//
// Strictly passive output-sink monitor only: captures exclusively from an
// explicit speaker sink's `.monitor` via `pw-cat` when monitoring is enabled
// and the Qt platform is not offscreen. Never opens or captures microphones.
class AudioAnalyzer : public QObject {
    Q_OBJECT

    Q_PROPERTY(bool monitoring READ monitoring NOTIFY monitoringChanged)
    Q_PROPERTY(bool monitoringEnabled READ monitoringEnabled WRITE setMonitoringEnabled NOTIFY monitoringEnabledChanged)
    Q_PROPERTY(QString targetSink READ targetSink WRITE setTargetSink NOTIFY targetSinkChanged)
    Q_PROPERTY(bool demoMode READ demoMode WRITE setDemoMode NOTIFY demoModeChanged)
    Q_PROPERTY(bool hasSignal READ hasSignal NOTIFY frameUpdated)

    Q_PROPERTY(double levelLeft READ levelLeft NOTIFY frameUpdated)
    Q_PROPERTY(double levelRight READ levelRight NOTIFY frameUpdated)
    Q_PROPERTY(double peakLeft READ peakLeft NOTIFY frameUpdated)
    Q_PROPERTY(double peakRight READ peakRight NOTIFY frameUpdated)

    Q_PROPERTY(double bassEnergy READ bassEnergy NOTIFY frameUpdated)
    Q_PROPERTY(double midEnergy READ midEnergy NOTIFY frameUpdated)
    Q_PROPERTY(double trebleEnergy READ trebleEnergy NOTIFY frameUpdated)

    Q_PROPERTY(double stereoCorrelation READ stereoCorrelation NOTIFY frameUpdated)
    Q_PROPERTY(double stereoWidth READ stereoWidth NOTIFY frameUpdated)
    Q_PROPERTY(double momentaryLufs READ momentaryLufs NOTIFY frameUpdated)

    Q_PROPERTY(QVariantList bands READ bands NOTIFY frameUpdated)
    Q_PROPERTY(QVariantList leftBands READ leftBands NOTIFY frameUpdated)
    Q_PROPERTY(QVariantList rightBands READ rightBands NOTIFY frameUpdated)
    Q_PROPERTY(QVariantList peakCaps READ peakCaps NOTIFY frameUpdated)
    Q_PROPERTY(QVariantList lissajousPoints READ lissajousPoints NOTIFY frameUpdated)

public:
    static constexpr int kFftSize = 2048;
    static constexpr int kRingSize = 4096;
    static constexpr int kBandCount = 64;
    static constexpr int kLissajousCount = 128;
    static constexpr double kSampleRate = 48000.0;
    static constexpr double kMinFreqHz = 24.0;
    static constexpr double kMaxFreqHz = 20000.0;

    explicit AudioAnalyzer(QObject *parent = nullptr, bool forceOffscreen = false);
    ~AudioAnalyzer() override;

    bool monitoring() const { return m_monitoring; }
    bool monitoringEnabled() const { return m_monitoringEnabled; }
    QString targetSink() const { return m_targetSink; }
    bool demoMode() const { return m_demoMode; }
    bool hasSignal() const { return m_hasSignal; }

    double levelLeft() const { return m_levelLeft; }
    double levelRight() const { return m_levelRight; }
    double peakLeft() const { return m_peakLeft; }
    double peakRight() const { return m_peakRight; }

    double bassEnergy() const { return m_bassEnergy; }
    double midEnergy() const { return m_midEnergy; }
    double trebleEnergy() const { return m_trebleEnergy; }

    double stereoCorrelation() const { return m_stereoCorrelation; }
    double stereoWidth() const { return m_stereoWidth; }
    double momentaryLufs() const { return m_momentaryLufs; }

    QVariantList bands() const;
    QVariantList leftBands() const;
    QVariantList rightBands() const;
    QVariantList peakCaps() const;
    QVariantList lissajousPoints() const;

    // Zero-allocation fast-path accessors for SpectrumItem::paint() and tests.
    const std::array<float, kBandCount> &bandsData() const { return m_bands; }
    const std::array<float, kBandCount> &leftBandsData() const { return m_leftBands; }
    const std::array<float, kBandCount> &rightBandsData() const { return m_rightBands; }
    const std::array<float, kBandCount> &peakCapsData() const { return m_peakCaps; }
    const std::array<QPointF, kLissajousCount> &lissajousData() const { return m_lissajous; }

    Q_INVOKABLE void setTargetSink(const QString &sinkName);
    Q_INVOKABLE void setMonitoringEnabled(bool enabled);
    Q_INVOKABLE void setDemoMode(bool enabled);
    Q_INVOKABLE void toggleDemoMode();
    Q_INVOKABLE void setDemoFrame(double phase);

    // Direct PCM ingestion and synchronous analysis entry points for unit tests.
    void pushInterleavedStereo(const float *interleaved, int frameCount);
    void analyzeCurrentBuffer();

    // Validates that a PipeWire target is strictly an output sink (never a mic)
    // and strips any trailing `.monitor` suffix for `pw-cat --target` +
    // `stream.capture.sink=true`.
    static bool isSafeSinkTarget(const QString &sinkName, QString *normalizedSink = nullptr);
    static bool isOffscreenPlatform();
    static double bandCenterHz(int bandIndex);

signals:
    void monitoringChanged();
    void monitoringEnabledChanged();
    void targetSinkChanged();
    void demoModeChanged();
    void frameUpdated();

private:
    struct BiquadState {
        double b0 = 1.0, b1 = 0.0, b2 = 0.0;
        double a1 = 0.0, a2 = 0.0;
        double z1 = 0.0, z2 = 0.0;

        double process(double x) {
            const double y = b0 * x + z1;
            z1 = b1 * x - a1 * y + z2;
            z2 = b2 * x - a2 * y;
            return y;
        }
        void reset() {
            z1 = 0.0;
            z2 = 0.0;
        }
    };

    struct BandBinRange {
        double centerHz = 0.0;
        double exactBin = 0.0;
        int binLo = 1;
        int binHi = 1;
        double tiltGainDb = 0.0;
    };

    void initDspTables();
    void updateProcessState();
    void startCapture();
    void stopCapture();
    void onProcessOutput();
    void onProcessFinished(int exitCode, QProcess::ExitStatus exitStatus);
    void onTick();
    void decayToSilence();
    void synthesizeDemoState(double phase, bool deterministic);
    void runFftChannel(const std::array<float, kRingSize> &ring,
                       int writePos,
                       std::array<float, kFftSize / 2 + 1> &magnitudesOut);
    void computeBandsFromSpectrum(const std::array<float, kFftSize / 2 + 1> &magL,
                                  const std::array<float, kFftSize / 2 + 1> &magR);
    void updatePeakCaps();
    void updateTimerState();
    void invalidateVariantCaches();

    bool m_offscreen = false;
    bool m_monitoringEnabled = false;
    bool m_monitoring = false;
    bool m_demoMode = false;
    bool m_hasSignal = false;
    QString m_targetSink;
    QString m_pwCatPath;

    QProcess *m_process = nullptr;
    QTimer m_frameTimer;
    QTimer m_restartTimer;
    QElapsedTimer m_lastAudioTimer;
    bool m_receivedAudio = false;
    QByteArray m_pcmResidual;

    double m_demoPhase = 0.0;

    // Interleaved ring buffers for Left and Right channels.
    std::array<float, kRingSize> m_ringL{};
    std::array<float, kRingSize> m_ringR{};
    int m_ringWritePos = 0;

    // BS.1770-4 K-weighting filters and 400 ms momentary loudness ring (24 blocks @ 60 Hz).
    BiquadState m_kShelfL, m_kShelfR;
    BiquadState m_kHpfL, m_kHpfR;
    std::array<double, 24> m_lufsBlocks{};
    int m_lufsBlockPos = 0;
    int m_lufsFilledBlocks = 0;
    double m_lufsAccumSum = 0.0;
    int m_lufsAccumCount = 0;

    // Precomputed FFT window, bit-reversal permutation, twiddle factors, and band table.
    std::array<double, kFftSize> m_hannWindow{};
    double m_windowNorm = 1.0;
    std::array<int, kFftSize> m_bitRev{};
    std::vector<double> m_twiddleCos;
    std::vector<double> m_twiddleSin;
    std::array<BandBinRange, kBandCount> m_bandRanges{};

    // Scratch FFT buffers (allocated once to keep 60 fps ticks allocation-free).
    std::array<double, kFftSize> m_fftReal{};
    std::array<double, kFftSize> m_fftImag{};
    std::array<float, kFftSize / 2 + 1> m_magL{};
    std::array<float, kFftSize / 2 + 1> m_magR{};

    // Analyzed visual state.
    std::array<float, kBandCount> m_bands{};
    std::array<float, kBandCount> m_leftBands{};
    std::array<float, kBandCount> m_rightBands{};
    std::array<float, kBandCount> m_peakCaps{};
    std::array<int, kBandCount> m_peakHoldFrames{};
    std::array<float, kBandCount> m_peakFallVel{};
    std::array<QPointF, kLissajousCount> m_lissajous{};

    double m_levelLeft = 0.0;
    double m_levelRight = 0.0;
    double m_peakLeft = 0.0;
    double m_peakRight = 0.0;
    int m_peakLeftHold = 0;
    int m_peakRightHold = 0;

    double m_bassEnergy = 0.0;
    double m_midEnergy = 0.0;
    double m_trebleEnergy = 0.0;
    double m_stereoCorrelation = 0.0;
    double m_stereoWidth = 0.0;
    double m_momentaryLufs = -60.0;

    // Lazy QVariantList caches so QML / unit tests get exact lists without per-frame churn.
    mutable bool m_bandsDirty = true;
    mutable bool m_leftBandsDirty = true;
    mutable bool m_rightBandsDirty = true;
    mutable bool m_peakCapsDirty = true;
    mutable bool m_lissajousDirty = true;
    mutable QVariantList m_bandsCache;
    mutable QVariantList m_leftBandsCache;
    mutable QVariantList m_rightBandsCache;
    mutable QVariantList m_peakCapsCache;
    mutable QVariantList m_lissajousCache;
};
