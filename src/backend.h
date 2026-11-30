#pragma once

#include <QElapsedTimer>
#include <QHash>
#include <QObject>
#include <QPointer>
#include <QProcess>
#include <QString>
#include <QStringList>
#include <QThreadPool>
#include <QTimer>
#include <QVariantList>
#include <QVariantMap>
#include <QVector>
#include <functional>

// 100% Non-Blocking Async PipeWire, speaker-profile, ALSA hardware telemetry,
// per-app mixer, undo/redo history, and atomic preset storage backend for OmaStudio v2.0.0.
class Backend : public QObject {
    Q_OBJECT

    // Profile & A/B Bypass
    Q_PROPERTY(QString activeProfile READ activeProfile NOTIFY profileChanged)
    Q_PROPERTY(QString activeProfileLabel READ activeProfileLabel NOTIFY profileChanged)
    Q_PROPERTY(QString activeSinkName READ activeSinkName NOTIFY profileChanged)
    Q_PROPERTY(bool isStudioProfile READ isStudioProfile NOTIFY profileChanged)
    Q_PROPERTY(bool bypassed READ bypassed NOTIFY profileChanged)
    Q_PROPERTY(QString lastStudioProfile READ lastStudioProfile NOTIFY profileChanged)
    Q_PROPERTY(int activeNodeId READ activeNodeId NOTIFY profileChanged)
    Q_PROPERTY(bool busy READ busy NOTIFY busyChanged)

    // Master Speaker Volume & Mute
    Q_PROPERTY(int speakerVolume READ speakerVolume NOTIFY volumeChanged)
    Q_PROPERTY(double speakerVolumeDb READ speakerVolumeDb NOTIFY volumeChanged)
    Q_PROPERTY(bool speakerMuted READ speakerMuted NOTIFY volumeChanged)

    // Live Studio Ultra v2.0 Knobs (exact LADSPA bounds from ladspa.rs)
    Q_PROPERTY(double bassDepth READ bassDepth WRITE setBassDepth NOTIFY dspChanged)
    Q_PROPERTY(double physicalBassHz READ physicalBassHz WRITE setPhysicalBassHz NOTIFY dspChanged)
    Q_PROPERTY(double warmthBody READ warmthBody WRITE setWarmthBody NOTIFY dspChanged)
    Q_PROPERTY(double stageDepth READ stageDepth WRITE setStageDepth NOTIFY dspChanged)
    Q_PROPERTY(double spatialXtc READ spatialXtc WRITE setSpatialXtc NOTIFY dspChanged)
    Q_PROPERTY(double driveDb READ driveDb WRITE setDriveDb NOTIFY dspChanged)
    Q_PROPERTY(double ceilingDbfs READ ceilingDbfs WRITE setCeilingDbfs NOTIFY dspChanged)
    Q_PROPERTY(bool excursionGuard READ excursionGuard WRITE setExcursionGuard NOTIFY dspChanged)

    // Undo / Redo & Custom Presets
    Q_PROPERTY(bool canUndo READ canUndo NOTIFY historyChanged)
    Q_PROPERTY(bool canRedo READ canRedo NOTIFY historyChanged)
    Q_PROPERTY(QVariantList userPresets READ userPresets NOTIFY presetsChanged)

    // Per-App Playback Mixer & Output Levels
    Q_PROPERTY(QVariantList appStreams READ appStreams NOTIFY appStreamsChanged)
    Q_PROPERTY(double levelLeft READ levelLeft NOTIFY levelsChanged)
    Q_PROPERTY(double levelRight READ levelRight NOTIFY levelsChanged)

    // Real Hardware & Pipeline Telemetry
    Q_PROPERTY(QString engineVersion READ engineVersion CONSTANT)
    Q_PROPERTY(QString firSummary READ firSummary CONSTANT)
    Q_PROPERTY(double latencyMs READ latencyMs NOTIFY telemetryChanged)
    Q_PROPERTY(QString sampleFormat READ sampleFormat NOTIFY telemetryChanged)
    Q_PROPERTY(int resampleQuality READ resampleQuality NOTIFY telemetryChanged)
    Q_PROPERTY(QString rtIsolation READ rtIsolation NOTIFY telemetryChanged)
    Q_PROPERTY(int xrunCount READ xrunCount NOTIFY telemetryChanged)
    Q_PROPERTY(QString driverVersion READ driverVersion NOTIFY telemetryChanged)
    Q_PROPERTY(QString crossoverStatus READ crossoverStatus NOTIFY telemetryChanged)
    Q_PROPERTY(QString ipc4Status READ ipc4Status NOTIFY telemetryChanged)
    Q_PROPERTY(QString coilTempText READ coilTempText NOTIFY telemetryChanged)

    // Status, Errors & Persistent UI Preferences
    Q_PROPERTY(QString statusMessage READ statusMessage NOTIFY statusChanged)
    Q_PROPERTY(QString errorBanner READ errorBanner NOTIFY errorBannerChanged)
    Q_PROPERTY(int preferredPalette READ preferredPalette WRITE setPreferredPalette NOTIFY preferencesChanged)
    Q_PROPERTY(int preferredVizMode READ preferredVizMode WRITE setPreferredVizMode NOTIFY preferencesChanged)

public:
    struct CommandResult {
        int exitCode = -1;
        QString stdoutText;
        QString stderrText;
        bool started = false;
    };

    using SyncRunner = std::function<CommandResult(const QString &program, const QStringList &args)>;

    struct Options {
        QString configDir;
        QString stateDir;
        QString runtimeDir;
        QString sysfsModuleDir;
        QString sofIpcTypePath;
        QString ipc4ModprobePath;
        bool enableLivePolling = true;
        bool enableAutoMonitor = false;
        SyncRunner runner; // Used ONLY by headless CLI (`cli.cpp`) and unit-test mocks.
    };

    struct DspState {
        double bassDepth = 1.0;
        double physicalBassHz = 82.0;
        double warmthBody = 1.0;
        double stageDepth = 0.85;
        double spatialXtc = 0.28;
        double driveDb = 7.0;
        double ceilingDbfs = -0.8;
        bool excursionGuard = true;

        bool operator==(const DspState &o) const;
        bool operator!=(const DspState &o) const { return !(*this == o); }
    };

    explicit Backend(QObject *parent = nullptr);
    explicit Backend(const Options &options, QObject *parent = nullptr);
    ~Backend() override;

    // Profile & Bypass
    QString activeProfile() const { return m_activeProfile; }
    QString activeProfileLabel() const;
    QString activeSinkName() const;
    bool isStudioProfile() const;
    bool bypassed() const { return m_activeProfile == QLatin1String("off"); }
    QString lastStudioProfile() const { return m_lastStudioProfile; }
    int activeNodeId() const { return m_activeNodeId; }
    bool busy() const { return m_busy; }

    Q_INVOKABLE void switchProfile(const QString &id);
    Q_INVOKABLE bool switchProfileSync(const QString &id, QString *errorOut = nullptr);
    Q_INVOKABLE void toggleBypass();

    // Volume
    int speakerVolume() const { return m_speakerVolume; }
    double speakerVolumeDb() const;
    bool speakerMuted() const { return m_speakerMuted; }
    Q_INVOKABLE void setSpeakerVolume(int pct);
    Q_INVOKABLE bool setSpeakerVolumeSync(int pct, QString *errorOut = nullptr);
    Q_INVOKABLE void toggleSpeakerMute();
    Q_INVOKABLE bool setSpeakerMuteSync(bool muted, QString *errorOut = nullptr);

    // 8 Studio DSP Knobs
    double bassDepth() const { return m_dsp.bassDepth; }
    void setBassDepth(double v);
    double physicalBassHz() const { return m_dsp.physicalBassHz; }
    void setPhysicalBassHz(double v);
    double warmthBody() const { return m_dsp.warmthBody; }
    void setWarmthBody(double v);
    double stageDepth() const { return m_dsp.stageDepth; }
    void setStageDepth(double v);
    double spatialXtc() const { return m_dsp.spatialXtc; }
    void setSpatialXtc(double v);
    double driveDb() const { return m_dsp.driveDb; }
    void setDriveDb(double v);
    double ceilingDbfs() const { return m_dsp.ceilingDbfs; }
    void setCeilingDbfs(double v);
    bool excursionGuard() const { return m_dsp.excursionGuard; }
    void setExcursionGuard(bool v);

    Q_INVOKABLE double defaultValueFor(const QString &key) const;
    Q_INVOKABLE void resetParam(const QString &key);
    Q_INVOKABLE bool setParameter(const QString &key, double value, bool syncApply = false,
                                  QString *errorOut = nullptr);

    // Undo / Redo & Presets
    bool canUndo() const { return !m_undoStack.isEmpty(); }
    bool canRedo() const { return !m_redoStack.isEmpty(); }
    Q_INVOKABLE void undo();
    Q_INVOKABLE void redo();
    Q_INVOKABLE void resetToProfileDefaults();

    QVariantList userPresets() const { return m_userPresets; }
    Q_INVOKABLE bool saveUserPreset(const QString &name);
    Q_INVOKABLE bool loadUserPreset(const QString &name);
    Q_INVOKABLE bool deleteUserPreset(const QString &name);

    // Per-App Mixer & Meters
    QVariantList appStreams() const { return m_appStreams; }
    Q_INVOKABLE void setAppVolume(int index, int pct);
    Q_INVOKABLE void toggleAppMute(int index);
    Q_INVOKABLE void refreshAppStreams();

    double levelLeft() const { return m_levelLeft; }
    double levelRight() const { return m_levelRight; }
    Q_INVOKABLE void setPreviewLevels(double left, double right);
    Q_INVOKABLE void setMonitoringEnabled(bool enabled);
    Q_INVOKABLE void setWindowActive(bool active);

    // Hardware & Pipeline Telemetry
    QString engineVersion() const { return QStringLiteral("Studio Ultra v2.0 · 64-bit AVX2"); }
    QString firSummary() const { return QStringLiteral("32,768-tap L/R Mixed-Phase"); }
    double latencyMs() const { return m_latencyMs; }
    QString sampleFormat() const { return m_sampleFormat; }
    int resampleQuality() const { return m_resampleQuality; }
    QString rtIsolation() const { return m_rtIsolation; }
    int xrunCount() const { return m_xrunCount; }
    QString driverVersion() const { return m_driverVersion; }
    QString crossoverStatus() const { return m_crossoverStatus; }
    QString ipc4Status() const { return m_ipc4Status; }
    QString coilTempText() const { return m_coilTempText; }

    QString statusMessage() const { return m_statusMessage; }
    QString errorBanner() const { return m_errorBanner; }
    Q_INVOKABLE void clearErrorBanner();

    int preferredPalette() const { return m_preferredPalette; }
    void setPreferredPalette(int index);
    int preferredVizMode() const { return m_preferredVizMode; }
    void setPreferredVizMode(int mode);

    Q_INVOKABLE void refreshAll();
    Q_INVOKABLE void retranslate();
    Q_INVOKABLE QString diagnosticsText() const;
    Q_INVOKABLE void copyDiagnostics();
    Q_INVOKABLE QVariantMap statusSnapshot() const;

    // Static helpers exposed for unit tests and CLI validation.
    static QString findExecutable(const QString &name);
    static bool isValidProfileId(const QString &id);
    static bool isStudioProfileId(const QString &id);
    static QString sinkNodeForProfile(const QString &id);
    static QString labelForProfile(const QString &id);
    static DspState defaultsForProfile(const QString &id);
    static double volumePercentToDb(int pct);
    static QString formatPwCliProps(const QHash<QString, double> &portValues);

signals:
    void profileChanged();
    void busyChanged();
    void volumeChanged();
    void dspChanged();
    void historyChanged();
    void presetsChanged();
    void appStreamsChanged();
    void levelsChanged();
    void telemetryChanged();
    void statusChanged();
    void errorBannerChanged();
    void preferencesChanged();

private:
    struct ParsedPwDump {
        int nodeId = -1;
        int resampleQuality = -1;
        double latencyMs = -1.0;
        DspState dsp;
        bool hasDsp = false;
    };

    void init();
    CommandResult runCommandSync(const QString &program, const QStringList &args) const;
    void runAsyncCommand(const QString &program, const QStringList &args, int timeoutMs,
                         std::function<void(CommandResult)> onDone);
    void trackAsyncProc(QProcess *proc);
    void pruneAsyncProcs();
    QString resolveExecutable(const QString &name) const;
    void setError(const QString &msg);
    void setStatus(const QString &msg);

    void refreshProfileAndPipeWire();
    void applyResolvedProfileAndQueryPipeWire(const QString &rawProfile);
    void applyParsedPipeWireNode(const ParsedPwDump &parsed, bool profileUpdated);
    void refreshVolume();
    void refreshVolumeForSink(const QString &sink);
    void refreshHardwareTelemetry();
    void applyHardwareTelemetryResults(const QString &liveSrcVer, const QString &dkmsOut,
                                       bool dkmsOk, const QString &modOut, bool modOk,
                                       const QString &swOut, bool swOk, const QString &prOut,
                                       bool prOk);

    static ParsedPwDump parsePwDumpJson(const QByteArray &rawJson, const QString &sinkNode,
                                        const DspState &fallbackDsp);
    static QVariantList parseSinkInputsJson(const QByteArray &rawJson);

    void loadPresetsFromDisk();
    bool savePresetsToDisk();
    void loadUiPreferences();
    void saveUiPreferences();

    void pushUndoSnapshot(const QString &coalesceKey);
    void applyDspState(const DspState &next, bool recordUndo, const QString &coalesceKey);
    void queuePortUpdate(const QString &portName, double value);
    void flushPendingPorts();
    bool applyPortsSync(const QHash<QString, double> &ports, QString *errorOut = nullptr);
    void flushPendingVolume();
    void flushPendingAppVolumes();

    void startMonitorProcess();
    void stopMonitorProcess(bool blockingCleanup = false);
    void handleMonitorStdout();

    Options m_opt;
    QThreadPool m_parsePool;
    QVector<QPointer<QProcess>> m_activeProcs;

    QString m_activeProfile = QStringLiteral("studio-deep");
    QString m_lastStudioProfile = QStringLiteral("studio-deep");
    QString m_preBypassProfile = QStringLiteral("studio-deep");
    QString m_physicalSink;
    int m_activeNodeId = -1;
    bool m_busy = false;
    bool m_windowActive = true;

    // Async lane guards (prevent overlapping process storms)
    bool m_pipeWireInFlight = false;
    bool m_volumeInFlight = false;
    bool m_appStreamsInFlight = false;
    bool m_telemetryInFlight = false;
    QElapsedTimer m_lastPollTimer;

    int m_speakerVolume = 55;
    bool m_speakerMuted = false;
    int m_pendingVolume = -1;

    DspState m_dsp;
    QVector<DspState> m_undoStack;
    QVector<DspState> m_redoStack;
    QString m_lastUndoKey;
    QElapsedTimer m_lastUndoTimer;

    QHash<QString, double> m_pendingPorts;
    QHash<int, int> m_pendingAppVolumes;
    QTimer m_portDebounce;
    QTimer m_volumeDebounce;
    QTimer m_appVolDebounce;
    QTimer m_pollTimer;
    QTimer m_meterDecayTimer;

    QProcess *m_profileSwitchProc = nullptr;
    QProcess *m_pwCliProc = nullptr;
    QProcess *m_volSetProc = nullptr;
    QProcess *m_appVolProc = nullptr;
    QProcess *m_monitorProc = nullptr;
    bool m_monitorEnabled = false;

    QVariantList m_userPresets;
    QVariantList m_appStreams;

    double m_levelLeft = 0.0;
    double m_levelRight = 0.0;

    double m_latencyMs = 14.3;
    QString m_sampleFormat = QStringLiteral("48 kHz · S24_32LE + TPDF");
    int m_resampleQuality = 14;
    QString m_rtIsolation = QStringLiteral("P-Core 0–11");
    int m_xrunCount = 0;
    QString m_driverVersion = QStringLiteral("RT1316");
    QString m_crossoverStatus = QStringLiteral("Unknown");
    QString m_ipc4Status = QStringLiteral("Stock IPC3");
    QString m_coilTempText = QStringLiteral("Thermal model active");

    QString m_statusMessage;
    QString m_errorBanner;
    int m_preferredPalette = 0;
    int m_preferredVizMode = 0;
};
