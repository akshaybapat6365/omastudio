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
#include <cstdint>
#include <vector>

// Real-time 60 fps (or 30 fps eco) stereo FFT spectrum analyzer, ballistic level/LUFS
// meter, and Mid/Side Lissajous vectorscope feed for Studio Audio (`omastudio v2.0.0`).
//
// Exposes zero-copy const std::array getters + frameSerial() for direct C++ GPU texture
// and QtQuick3D vertex-buffer consumption (zero per-frame QVariantList boxing).
// Strictly passive output-sink monitor only: captures exclusively from an explicit
// speaker sink's `.monitor` via `pw-cat` when monitoring is enabled, window is visible,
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

    Q_PROPERTY(double sensitivity READ sensitivity WRITE setSensitivity NOTIFY sensitivityChanged)
    Q_PROPERTY(bool ecoMode READ ecoMode WRITE setEcoMode NOTIFY ecoModeChanged)
    Q_PROPERTY(double measuredFps READ measuredFps NOTIFY statsChanged)
    Q_PROPERTY(bool windowVisible READ windowVisible WRITE setWindowVisible NOTIFY windowVisibleChanged)
    Q_PROPERTY(quint64 frameSerial READ frameSerial NOTIFY frameUpdated)

    // Backwards-compatible lazy-cached QVariantList properties (never boxed unless read by QML).
    Q_PROPERTY(QVariantList bands READ bandsVariant NOTIFY frameUpdated)
    Q_PROPERTY(QVariantList leftBands READ leftBandsVariant NOTIFY frameUpdated)
    Q_PROPERTY(QVariantList rightBands READ rightBandsVariant NOTIFY frameUpdated)
    Q_PROPERTY(QVariantList peakCaps READ peakCapsVariant NOTIFY frameUpdated)
    Q_PROPERTY(QVariantList lissajousPoints READ lissajousPointsVariant NOTIFY frameUpdated)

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

    double sensitivity() const { return m_sensitivity; }
    bool ecoMode() const { return m_ecoMode; }
    double measuredFps() const { return m_measuredFps; }
    bool windowVisible() const { return m_windowVisible; }
    uint64_t frameSerial() const { return m_frameSerial; }

    // Zero-copy C++ direct array accessors for GpuVisualizerItem, SonicMeshGeometry & FirCurveItem.
    const std::array<float, kBandCount> &bands() const { return m_bands; }
    const std::array<float, kBandCount> &leftBands() const { return m_leftBands; }
    const std::array<float, kBandCount> &rightBands() const { return m_rightBands; }
    const std::array<float, kBandCount> &peakCaps() const { return m_peakCaps; }
    const std::array<QPointF, kLissajousCount> &lissajousPoints() const { return m_lissajous; }

    // Backwards-compatible C++ *Data() aliases.
    const std::array<float, kBandCount> &bandsData() const { return m_bands; }
    const std::array<float, kBandCount> &leftBandsData() const { return m_leftBands; }
    const std::array<float, kBandCount> &rightBandsData() const { return m_rightBands; }
    const std::array<float, kBandCount> &peakCapsData() const { return m_peakCaps; }
    const std::array<QPointF, kLissajousCount> &lissajousData() const { return m_lissajous; }

    // Lazy QVariantList accessors for QML compatibility (zero cost when unused).
    QVariantList bandsVariant() const;
    QVariantList leftBandsVariant() const;
    QVariantList rightBandsVariant() const;
    QVariantList peakCapsVariant() const;
    QVariantList lissajousPointsVariant() const;

    Q_INVOKABLE void setTargetSink(const QString &sinkName);
    Q_INVOKABLE void setMonitoringEnabled(bool enabled);
    Q_INVOKABLE void setDemoMode(bool enabled);
    Q_INVOKABLE void toggleDemoMode();
    Q_INVOKABLE void setDemoFrame(double phase);
    Q_INVOKABLE void setSensitivity(double value);
    Q_INVOKABLE void setEcoMode(bool enabled);
    Q_INVOKABLE void setWindowVisible(bool visible);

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
    void sensitivityChanged();
    void ecoModeChanged();
    void statsChanged();
    void windowVisibleChanged();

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
    void stopCapture(bool blockingCleanup = false);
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
    void emitFrame();
    void recordTickForFps();

    bool m_offscreen = false;
    bool m_monitoringEnabled = false;
    bool m_monitoring = false;
    bool m_demoMode = false;
    bool m_hasSignal = false;
    bool m_windowVisible = true;
    bool m_ecoMode = false;
    double m_sensitivity = 1.0;
    double m_measuredFps = 0.0;
    uint64_t m_frameSerial = 0;

    QString m_targetSink;
    QString m_pwCatPath;

    QProcess *m_process = nullptr;
    QTimer m_frameTimer;
    QTimer m_restartTimer;
    QElapsedTimer m_lastAudioTimer;
    QElapsedTimer m_fpsWindowTimer;
    int m_fpsFrameCount = 0;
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

    // Lazy QVariantList caches so QML compatibility never churns per frame.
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
