#include "backend.h"

#include <QClipboard>
#include <QCoreApplication>
#include <QDateTime>
#include <QDir>
#include <QFile>
#include <QFileInfo>
#include <QFutureWatcher>
#include <QGuiApplication>
#include <QJsonArray>
#include <QJsonDocument>
#include <QJsonObject>
#include <QRegularExpression>
#include <QSaveFile>
#include <QStandardPaths>
#include <QtConcurrent/QtConcurrentRun>

#include <algorithm>
#include <cmath>
#include <cstring>
#include <limits>
#include <memory>

namespace {

constexpr int kMaxUndoHistory = 64;
constexpr qint64 kUndoCoalesceMs = 500;
constexpr int kLivePollIntervalMs = 4000;
constexpr const char *kLegacyRt1316SrcVersion = "6B1D5DCE07931F20A0763FD";
constexpr const char *kDefaultPhysicalSink =
    "alsa_output.pci-0000_00_1f.3-platform-sof_sdw.HiFi__Speaker__sink";

QString readTrimmedFile(const QString &path) {
    QFile f(path);
    if (!f.open(QIODevice::ReadOnly))
        return {};
    return QString::fromUtf8(f.readAll()).trimmed();
}

double clampVal(double v, double lo, double hi) {
    if (!std::isfinite(v))
        return lo;
    return std::clamp(v, lo, hi);
}

QString normalizeParamKey(const QString &raw) {
    QString k = raw.trimmed().toLower();
    k.remove(QLatin1Char('-'));
    k.remove(QLatin1Char('_'));
    k.remove(QLatin1Char(' '));
    return k;
}

QHash<QString, double> diffDspToPorts(const Backend::DspState &a, const Backend::DspState &b,
                                      bool forceAll) {
    QHash<QString, double> ports;
    if (forceAll || !qFuzzyCompare(a.bassDepth, b.bassDepth))
        ports.insert(QStringLiteral("Bass Depth"), b.bassDepth);
    if (forceAll || !qFuzzyCompare(a.physicalBassHz, b.physicalBassHz))
        ports.insert(QStringLiteral("Physical Bass Hz"), b.physicalBassHz);
    if (forceAll || !qFuzzyCompare(a.warmthBody, b.warmthBody))
        ports.insert(QStringLiteral("Warmth Body"), b.warmthBody);
    if (forceAll || !qFuzzyCompare(a.stageDepth, b.stageDepth))
        ports.insert(QStringLiteral("Stage Depth"), b.stageDepth);
    if (forceAll || !qFuzzyCompare(a.spatialXtc, b.spatialXtc))
        ports.insert(QStringLiteral("Spatial XTC"), b.spatialXtc);
    if (forceAll || !qFuzzyCompare(a.driveDb, b.driveDb))
        ports.insert(QStringLiteral("Drive (dB)"), b.driveDb);
    if (forceAll || !qFuzzyCompare(a.ceilingDbfs, b.ceilingDbfs))
        ports.insert(QStringLiteral("Ceiling (dBFS)"), b.ceilingDbfs);
    if (forceAll || a.excursionGuard != b.excursionGuard)
        ports.insert(QStringLiteral("Excursion Guard"), b.excursionGuard ? 1.0 : 0.0);
    return ports;
}

bool isInternalStreamNode(const QString &nodeName) {
    return nodeName.startsWith(QLatin1String("omarchy_speaker_")) ||
           nodeName == QLatin1String("easyeffects_sink") ||
           nodeName == QLatin1String("omastudio-monitor");
}

} // namespace

bool Backend::DspState::operator==(const DspState &o) const {
    return std::abs(bassDepth - o.bassDepth) < 1e-4 &&
           std::abs(physicalBassHz - o.physicalBassHz) < 1e-3 &&
           std::abs(warmthBody - o.warmthBody) < 1e-4 &&
           std::abs(stageDepth - o.stageDepth) < 1e-4 &&
           std::abs(spatialXtc - o.spatialXtc) < 1e-4 &&
           std::abs(driveDb - o.driveDb) < 1e-3 &&
           std::abs(ceilingDbfs - o.ceilingDbfs) < 1e-3 &&
           excursionGuard == o.excursionGuard;
}

Backend::Backend(QObject *parent) : QObject(parent) { init(); }

Backend::Backend(const Options &options, QObject *parent) : QObject(parent), m_opt(options) {
    init();
}

Backend::~Backend() {
    m_pollTimer.stop();
    m_portDebounce.stop();
    m_volumeDebounce.stop();
    m_appVolDebounce.stop();
    stopMonitorProcess(/*blockingCleanup=*/true);

    // Destructor-only bounded <=150 ms total cleanup of any in-flight child processes.
    QElapsedTimer budget;
    budget.start();
    auto killBounded = [&budget](QProcess *proc) {
        if (!proc || proc->state() == QProcess::NotRunning)
            return;
        proc->disconnect();
        proc->kill();
        const int rem = std::max(10, static_cast<int>(150 - budget.elapsed()));
        proc->waitForFinished(rem);
    };

    killBounded(m_profileSwitchProc);
    killBounded(m_pwCliProc);
    killBounded(m_volSetProc);
    killBounded(m_appVolProc);
    for (const QPointer<QProcess> &p : m_activeProcs)
        killBounded(p.data());
    m_activeProcs.clear();

    m_parsePool.waitForDone(150);
}

void Backend::init() {
    m_parsePool.setMaxThreadCount(2);

    if (m_opt.configDir.isEmpty())
        m_opt.configDir = QDir::homePath() + QStringLiteral("/.config/omastudio");
    if (m_opt.stateDir.isEmpty()) {
        const QString xdgState = qEnvironmentVariable("XDG_STATE_HOME");
        const QString base =
            xdgState.isEmpty() ? QDir::homePath() + QStringLiteral("/.local/state") : xdgState;
        m_opt.stateDir = base + QStringLiteral("/omarchy");
    }
    if (m_opt.runtimeDir.isEmpty()) {
        const QString xdgRun = qEnvironmentVariable("XDG_RUNTIME_DIR");
        m_opt.runtimeDir = xdgRun.isEmpty() ? QStringLiteral("/tmp") : xdgRun;
    }
    if (m_opt.sysfsModuleDir.isEmpty())
        m_opt.sysfsModuleDir = QStringLiteral("/sys/module/snd_soc_rt1316_sdw");
    if (m_opt.sofIpcTypePath.isEmpty())
        m_opt.sofIpcTypePath = QStringLiteral("/sys/module/snd_sof/parameters/ipc_type");
    if (m_opt.ipc4ModprobePath.isEmpty())
        m_opt.ipc4ModprobePath = QStringLiteral("/etc/modprobe.d/90-sof-ipc4-xps17.conf");

    m_portDebounce.setSingleShot(true);
    m_portDebounce.setInterval(16);
    connect(&m_portDebounce, &QTimer::timeout, this, &Backend::flushPendingPorts);

    m_volumeDebounce.setSingleShot(true);
    m_volumeDebounce.setInterval(25);
    connect(&m_volumeDebounce, &QTimer::timeout, this, &Backend::flushPendingVolume);

    m_appVolDebounce.setSingleShot(true);
    m_appVolDebounce.setInterval(25);
    connect(&m_appVolDebounce, &QTimer::timeout, this, &Backend::flushPendingAppVolumes);

    m_meterDecayTimer.setInterval(33);
    connect(&m_meterDecayTimer, &QTimer::timeout, this, [this] {
        if (m_levelLeft <= 0.001 && m_levelRight <= 0.001) {
            m_meterDecayTimer.stop();
            return;
        }
        m_levelLeft = std::max(0.0, m_levelLeft * 0.88 - 0.004);
        m_levelRight = std::max(0.0, m_levelRight * 0.88 - 0.004);
        emit levelsChanged();
    });

    loadPresetsFromDisk();
    loadUiPreferences();
    refreshAll();
    m_lastPollTimer.start();

    if (m_opt.enableLivePolling) {
        m_pollTimer.setInterval(kLivePollIntervalMs);
        connect(&m_pollTimer, &QTimer::timeout, this, [this] {
            if (!m_windowActive)
                return;
            if (!m_busy && m_pendingPorts.isEmpty() && m_pendingVolume < 0 &&
                m_pendingAppVolumes.isEmpty()) {
                m_lastPollTimer.restart();
                refreshVolume();
                refreshAppStreams();
            }
        });
        m_pollTimer.start();
    }

    if (m_opt.enableAutoMonitor)
        setMonitoringEnabled(true);
}

QString Backend::findExecutable(const QString &name) {
    if (name.startsWith(QLatin1Char('/')))
        return QFileInfo::exists(name) ? name : QString();
    const QString localBin = QDir::homePath() + QStringLiteral("/.local/bin/") + name;
    if (QFileInfo(localBin).isExecutable())
        return localBin;
    const QString found = QStandardPaths::findExecutable(name);
    if (!found.isEmpty())
        return found;
    const QString usrBin = QStringLiteral("/usr/bin/") + name;
    if (QFileInfo(usrBin).isExecutable())
        return usrBin;
    return {};
}

bool Backend::isValidProfileId(const QString &id) {
    static const QStringList kAllowed = {
        QStringLiteral("studio-deep"),      QStringLiteral("studio-spatial"),
        QStringLiteral("studio-ref"),       QStringLiteral("studio-voice"),
        QStringLiteral("warm"),             QStringLiteral("warm-rich"),
        QStringLiteral("warm-deep"),        QStringLiteral("warm-deep-subtle"),
        QStringLiteral("warm-clear"),       QStringLiteral("warm-classic"),
        QStringLiteral("balanced"),         QStringLiteral("voice"),
        QStringLiteral("flat"),             QStringLiteral("baseline"),
        QStringLiteral("off"),
    };
    return kAllowed.contains(id);
}

bool Backend::isStudioProfileId(const QString &id) {
    return id == QLatin1String("studio-deep") || id == QLatin1String("studio-spatial") ||
           id == QLatin1String("studio-ref") || id == QLatin1String("studio-voice");
}

QString Backend::sinkNodeForProfile(const QString &id) {
    if (id == QLatin1String("studio-deep"))
        return QStringLiteral("omarchy_speaker_studio");
    if (id == QLatin1String("studio-spatial"))
        return QStringLiteral("omarchy_speaker_studio_spatial");
    if (id == QLatin1String("studio-ref"))
        return QStringLiteral("omarchy_speaker_studio_ref");
    if (id == QLatin1String("studio-voice"))
        return QStringLiteral("omarchy_speaker_studio_voice");
    if (id == QLatin1String("warm-deep") || id == QLatin1String("warm-deep-subtle"))
        return QStringLiteral("omarchy_speaker_engine");
    return QString::fromLatin1(kDefaultPhysicalSink);
}

QString Backend::labelForProfile(const QString &id) {
    if (id == QLatin1String("studio-deep"))
        return QStringLiteral("Studio Deep");
    if (id == QLatin1String("studio-spatial"))
        return QStringLiteral("Studio Spatial");
    if (id == QLatin1String("studio-ref"))
        return QStringLiteral("Studio Reference");
    if (id == QLatin1String("studio-voice"))
        return QStringLiteral("Studio Voice");
    if (id == QLatin1String("warm"))
        return QStringLiteral("Warm");
    if (id == QLatin1String("warm-rich"))
        return QStringLiteral("Warm · Rich");
    if (id == QLatin1String("warm-deep"))
        return QStringLiteral("Warm · Deep");
    if (id == QLatin1String("warm-deep-subtle"))
        return QStringLiteral("Warm · Deep · Subtle");
    if (id == QLatin1String("warm-clear"))
        return QStringLiteral("Warm · Clear");
    if (id == QLatin1String("warm-classic"))
        return QStringLiteral("Warm · Classic");
    if (id == QLatin1String("balanced"))
        return QStringLiteral("Balanced");
    if (id == QLatin1String("voice"))
        return QStringLiteral("Voice");
    if (id == QLatin1String("flat"))
        return QStringLiteral("Flat");
    if (id == QLatin1String("baseline"))
        return tr("Previous Tuning");
    if (id == QLatin1String("off"))
        return tr("Off (Bypassed)");
    return id;
}

Backend::DspState Backend::defaultsForProfile(const QString &id) {
    if (id == QLatin1String("studio-spatial"))
        return {1.0, 82.0, 1.0, 0.85, 0.78, 7.0, -0.8, true};
    if (id == QLatin1String("studio-ref"))
        return {0.75, 82.0, 0.65, 0.35, 0.0, 6.0, -0.8, true};
    if (id == QLatin1String("studio-voice"))
        return {0.55, 95.0, 0.70, 0.25, 0.0, 7.5, -0.8, true};
    return {1.0, 82.0, 1.0, 0.85, 0.28, 7.0, -0.8, true};
}

double Backend::volumePercentToDb(int pct) {
    if (pct <= 0)
        return -45.0;
    const double db = 60.0 * std::log10(static_cast<double>(std::clamp(pct, 1, 100)) / 100.0);
    return std::round(std::clamp(db, -45.0, 0.0) * 10.0) / 10.0;
}

QString Backend::formatPwCliProps(const QHash<QString, double> &portValues) {
    QStringList keys = portValues.keys();
    keys.sort();
    QStringList parts;
    parts.reserve(keys.size());
    for (const QString &k : keys) {
        parts.append(QStringLiteral("\"studio:%1\" %2")
                         .arg(k, QString::number(portValues.value(k), 'g', 6)));
    }
    return QStringLiteral("{ params = [ %1 ] }").arg(parts.join(QLatin1Char(' ')));
}

QString Backend::activeProfileLabel() const { return labelForProfile(m_activeProfile); }

QString Backend::activeSinkName() const {
    if (m_activeProfile == QLatin1String("off"))
        return m_physicalSink.isEmpty() ? QString::fromLatin1(kDefaultPhysicalSink) : m_physicalSink;
    return sinkNodeForProfile(m_activeProfile);
}

bool Backend::isStudioProfile() const { return isStudioProfileId(m_activeProfile); }

double Backend::speakerVolumeDb() const { return volumePercentToDb(m_speakerVolume); }

QString Backend::resolveExecutable(const QString &name) const {
    if (m_opt.runner)
        return name;
    return findExecutable(name);
}

// Synchronous execution is ONLY available when an explicit SyncRunner is injected
// (headless `cli.cpp` or unit-test mocks). Live GUI paths ALWAYS use runAsyncCommand().
Backend::CommandResult Backend::runCommandSync(const QString &program,
                                               const QStringList &args) const {
    if (m_opt.runner)
        return m_opt.runner(program, args);
    return {-1, {}, QStringLiteral("Synchronous runner not configured for %1").arg(program), false};
}

void Backend::trackAsyncProc(QProcess *proc) {
    pruneAsyncProcs();
    m_activeProcs.append(proc);
}

void Backend::pruneAsyncProcs() {
    m_activeProcs.erase(
        std::remove_if(m_activeProcs.begin(), m_activeProcs.end(),
                       [](const QPointer<QProcess> &p) { return p.isNull(); }),
        m_activeProcs.end());
}

void Backend::runAsyncCommand(const QString &program, const QStringList &args, int timeoutMs,
                              std::function<void(CommandResult)> onDone) {
    if (m_opt.runner) {
        CommandResult res = m_opt.runner(program, args);
        if (onDone)
            onDone(std::move(res));
        return;
    }

    const QString exe = resolveExecutable(program);
    if (exe.isEmpty()) {
        if (onDone)
            onDone({-1, {}, QStringLiteral("Executable not found: %1").arg(program), false});
        return;
    }

    auto *proc = new QProcess(this);
    auto *timer = new QTimer(proc);
    timer->setSingleShot(true);
    timer->setInterval(std::max(500, timeoutMs));
    trackAsyncProc(proc);

    auto delivered = std::make_shared<bool>(false);
    auto cb = std::make_shared<std::function<void(CommandResult)>>(std::move(onDone));
    QPointer<Backend> self(this);

    auto finish = [self, proc, timer, delivered, cb](CommandResult res) {
        if (*delivered)
            return;
        *delivered = true;
        timer->stop();
        proc->deleteLater();
        if (self && *cb)
            (*cb)(std::move(res));
    };

    connect(timer, &QTimer::timeout, proc, [proc, program, finish] {
        if (proc->state() != QProcess::NotRunning)
            proc->kill();
        finish({-1, {}, QStringLiteral("Timed out running %1").arg(program), true});
    });

    connect(proc, &QProcess::errorOccurred, proc, [proc, program, finish](QProcess::ProcessError err) {
        if (err == QProcess::FailedToStart) {
            finish({-1, {}, QStringLiteral("Failed to start %1: %2").arg(program, proc->errorString()),
                    false});
        }
    });

    connect(proc, &QProcess::finished, proc,
            [proc, finish](int exitCode, QProcess::ExitStatus status) {
                const int code = (status == QProcess::NormalExit) ? exitCode : -1;
                finish({code, QString::fromUtf8(proc->readAllStandardOutput()),
                        QString::fromUtf8(proc->readAllStandardError()), true});
            });

    timer->start();
    proc->start(exe, args, QIODevice::ReadOnly);
}

void Backend::setError(const QString &msg) {
    if (m_errorBanner == msg)
        return;
    m_errorBanner = msg;
    emit errorBannerChanged();
}

void Backend::clearErrorBanner() { setError({}); }

void Backend::setStatus(const QString &msg) {
    if (m_statusMessage == msg)
        return;
    m_statusMessage = msg;
    emit statusChanged();
}

void Backend::setWindowActive(bool active) {
    if (m_windowActive == active)
        return;
    m_windowActive = active;
    if (!m_opt.enableLivePolling)
        return;
    if (m_windowActive) {
        if (!m_pollTimer.isActive())
            m_pollTimer.start();
        if (!m_lastPollTimer.isValid() || m_lastPollTimer.elapsed() >= kLivePollIntervalMs) {
            m_lastPollTimer.restart();
            refreshVolume();
            refreshAppStreams();
        }
    } else {
        m_pollTimer.stop();
    }
}

void Backend::refreshAll() {
    refreshProfileAndPipeWire();
    refreshVolume();
    refreshAppStreams();
    refreshHardwareTelemetry();
}

void Backend::retranslate() {
    refreshHardwareTelemetry();
    emit profileChanged();
    emit telemetryChanged();
}

Backend::ParsedPwDump Backend::parsePwDumpJson(const QByteArray &rawJson, const QString &sinkNode,
                                               const DspState &fallbackDsp) {
    ParsedPwDump out;
    out.dsp = fallbackDsp;

    const QJsonDocument doc = QJsonDocument::fromJson(rawJson);
    if (!doc.isArray())
        return out;

    for (const QJsonValue &val : doc.array()) {
        const QJsonObject obj = val.toObject();
        const QJsonObject info = obj.value(QStringLiteral("info")).toObject();
        const QJsonObject props = info.value(QStringLiteral("props")).toObject();
        if (props.value(QStringLiteral("node.name")).toString() != sinkNode)
            continue;

        out.nodeId = obj.value(QStringLiteral("id")).toInt(-1);
        if (props.contains(QStringLiteral("resample.quality"))) {
            const int q = props.value(QStringLiteral("resample.quality")).toInt(-1);
            if (q > 0)
                out.resampleQuality = q;
        }

        const QJsonArray propList =
            info.value(QStringLiteral("params")).toObject().value(QStringLiteral("Props")).toArray();
        for (const QJsonValue &pv : propList) {
            const QJsonArray params = pv.toObject().value(QStringLiteral("params")).toArray();
            for (int i = 0; i + 1 < params.size(); i += 2) {
                const QString key = params.at(i).toString();
                const double num =
                    params.at(i + 1).toDouble(std::numeric_limits<double>::quiet_NaN());
                if (!std::isfinite(num))
                    continue;
                if (key == QLatin1String("studio:Bass Depth")) {
                    out.dsp.bassDepth = clampVal(num, 0.0, 1.5);
                    out.hasDsp = true;
                } else if (key == QLatin1String("studio:Physical Bass Hz")) {
                    out.dsp.physicalBassHz = clampVal(num, 65.0, 180.0);
                    out.hasDsp = true;
                } else if (key == QLatin1String("studio:Warmth Body")) {
                    out.dsp.warmthBody = clampVal(num, 0.0, 1.5);
                    out.hasDsp = true;
                } else if (key == QLatin1String("studio:Stage Depth")) {
                    out.dsp.stageDepth = clampVal(num, 0.0, 1.5);
                    out.hasDsp = true;
                } else if (key == QLatin1String("studio:Spatial XTC")) {
                    out.dsp.spatialXtc = clampVal(num, 0.0, 1.0);
                    out.hasDsp = true;
                } else if (key == QLatin1String("studio:Drive (dB)")) {
                    out.dsp.driveDb = clampVal(num, 0.0, 12.0);
                    out.hasDsp = true;
                } else if (key == QLatin1String("studio:Ceiling (dBFS)")) {
                    out.dsp.ceilingDbfs = clampVal(num, -9.0, -0.3);
                    out.hasDsp = true;
                } else if (key == QLatin1String("studio:Excursion Guard")) {
                    out.dsp.excursionGuard = (num >= 0.5);
                    out.hasDsp = true;
                } else if (key == QLatin1String("studio:latency") && num > 0.0) {
                    out.latencyMs = std::round((num / 48.0) * 10.0) / 10.0;
                }
            }
        }
        break;
    }
    return out;
}

void Backend::refreshProfileAndPipeWire() {
    if (m_pipeWireInFlight && !m_opt.runner)
        return;

    QString profile = readTrimmedFile(m_opt.stateDir + QStringLiteral("/speaker-profile"));
    if (profile == QLatin1String("warm-full"))
        profile = QStringLiteral("warm");

    if (profile.isEmpty()) {
        if (m_opt.runner) {
            const CommandResult r =
                runCommandSync(QStringLiteral("speaker-profile"), {QStringLiteral("current")});
            if (r.started && r.exitCode == 0)
                profile = r.stdoutText.trimmed();
            applyResolvedProfileAndQueryPipeWire(profile);
            return;
        }
        m_pipeWireInFlight = true;
        runAsyncCommand(QStringLiteral("speaker-profile"), {QStringLiteral("current")}, 2500,
                        [this](CommandResult r) {
                            QString resolved;
                            if (r.started && r.exitCode == 0)
                                resolved = r.stdoutText.trimmed();
                            applyResolvedProfileAndQueryPipeWire(resolved);
                        });
        return;
    }

    if (!m_opt.runner)
        m_pipeWireInFlight = true;
    applyResolvedProfileAndQueryPipeWire(profile);
}

void Backend::applyResolvedProfileAndQueryPipeWire(const QString &rawProfile) {
    QString profile = rawProfile;
    if (profile == QLatin1String("warm-full"))
        profile = QStringLiteral("warm");
    if (!isValidProfileId(profile))
        profile = QStringLiteral("studio-deep");

    const bool profileUpdated = (profile != m_activeProfile);
    m_activeProfile = profile;
    if (isStudioProfileId(profile))
        m_lastStudioProfile = profile;
    if (profile != QLatin1String("off"))
        m_preBypassProfile = profile;
    if (profileUpdated)
        m_dsp = defaultsForProfile(profile);

    if (!isStudioProfileId(m_activeProfile)) {
        m_pipeWireInFlight = false;
        ParsedPwDump empty;
        empty.nodeId = -1;
        applyParsedPipeWireNode(empty, profileUpdated);
        return;
    }

    const QString sinkNode = sinkNodeForProfile(m_activeProfile);
    const DspState fallbackDsp = m_dsp;

    if (m_opt.runner) {
        const CommandResult r = runCommandSync(QStringLiteral("pw-dump"), {sinkNode});
        if (!r.started) {
            setError(tr("PipeWire tool missing: %1").arg(r.stderrText));
            ParsedPwDump empty;
            applyParsedPipeWireNode(empty, profileUpdated);
        } else if (r.exitCode == 0) {
            applyParsedPipeWireNode(parsePwDumpJson(r.stdoutText.toUtf8(), sinkNode, fallbackDsp),
                                    profileUpdated);
        } else {
            ParsedPwDump empty;
            applyParsedPipeWireNode(empty, profileUpdated);
        }
        return;
    }

    runAsyncCommand(
        QStringLiteral("pw-dump"), {sinkNode}, 4000,
        [this, sinkNode, fallbackDsp, profileUpdated](CommandResult r) {
            if (!r.started) {
                m_pipeWireInFlight = false;
                setError(tr("PipeWire tool missing: %1").arg(r.stderrText));
                ParsedPwDump empty;
                applyParsedPipeWireNode(empty, profileUpdated);
                return;
            }
            if (r.exitCode != 0) {
                m_pipeWireInFlight = false;
                ParsedPwDump empty;
                applyParsedPipeWireNode(empty, profileUpdated);
                return;
            }

            // Parse pw-dump JSON (can be >150 KB on large graphs) completely off the GUI thread!
            QByteArray rawBytes = r.stdoutText.toUtf8();
            auto *watcher = new QFutureWatcher<ParsedPwDump>(this);
            QPointer<Backend> self(this);
            connect(watcher, &QFutureWatcher<ParsedPwDump>::finished, this,
                    [self, watcher, profileUpdated] {
                        const ParsedPwDump parsed = watcher->result();
                        watcher->deleteLater();
                        if (!self)
                            return;
                        self->m_pipeWireInFlight = false;
                        self->applyParsedPipeWireNode(parsed, profileUpdated);
                        if (!self->m_pendingPorts.isEmpty() && self->m_activeNodeId >= 0)
                            self->m_portDebounce.start();
                    });
            watcher->setFuture(QtConcurrent::run(&m_parsePool, [raw = std::move(rawBytes), sinkNode,
                                                                fallbackDsp] {
                return parsePwDumpJson(raw, sinkNode, fallbackDsp);
            }));
        });
}

void Backend::applyParsedPipeWireNode(const ParsedPwDump &parsed, bool profileUpdated) {
    bool telChanged = false;
    if (parsed.resampleQuality > 0 && parsed.resampleQuality != m_resampleQuality) {
        m_resampleQuality = parsed.resampleQuality;
        telChanged = true;
    }
    if (parsed.latencyMs > 0.0 && !qFuzzyCompare(parsed.latencyMs, m_latencyMs)) {
        m_latencyMs = parsed.latencyMs;
        telChanged = true;
    }
    if (telChanged)
        emit telemetryChanged();

    bool dspEmitted = false;
    if (parsed.hasDsp && m_pendingPorts.isEmpty() && parsed.dsp != m_dsp) {
        m_dsp = parsed.dsp;
        emit dspChanged();
        dspEmitted = true;
    }

    const bool nodeUpdated = (parsed.nodeId != m_activeNodeId);
    m_activeNodeId = parsed.nodeId;
    if (profileUpdated || nodeUpdated) {
        emit profileChanged();
        if (m_monitorEnabled)
            startMonitorProcess();
    }
    if (profileUpdated && !dspEmitted)
        emit dspChanged();
}

void Backend::refreshVolume() {
    if (m_volumeInFlight && !m_opt.runner)
        return;

    if (m_opt.runner) {
        QString sink = m_physicalSink;
        const CommandResult sinkRes = runCommandSync(QStringLiteral("omarchy-audio-output-sink"), {});
        if (sinkRes.started && sinkRes.exitCode == 0 && !sinkRes.stdoutText.trimmed().isEmpty())
            sink = sinkRes.stdoutText.trimmed();
        if (sink.isEmpty())
            sink = QString::fromLatin1(kDefaultPhysicalSink);
        m_physicalSink = sink;
        refreshVolumeForSink(sink);
        return;
    }

    m_volumeInFlight = true;
    runAsyncCommand(QStringLiteral("omarchy-audio-output-sink"), {}, 2000, [this](CommandResult sinkRes) {
        QString sink = m_physicalSink;
        if (sinkRes.started && sinkRes.exitCode == 0 && !sinkRes.stdoutText.trimmed().isEmpty())
            sink = sinkRes.stdoutText.trimmed();
        if (sink.isEmpty())
            sink = QString::fromLatin1(kDefaultPhysicalSink);
        m_physicalSink = sink;
        refreshVolumeForSink(sink);
    });
}

void Backend::refreshVolumeForSink(const QString &sink) {
    if (m_opt.runner) {
        int nextVol = m_speakerVolume;
        bool nextMuted = m_speakerMuted;
        bool updated = false;

        const CommandResult volRes =
            runCommandSync(QStringLiteral("pactl"), {QStringLiteral("get-sink-volume"), sink});
        if (volRes.started && volRes.exitCode == 0) {
            static const QRegularExpression pctRe(QStringLiteral(R"(/\s*(\d{1,3})%\s*/)"));
            const auto m = pctRe.match(volRes.stdoutText);
            if (m.hasMatch()) {
                nextVol = std::clamp(m.captured(1).toInt(), 0, 100);
                updated = true;
            }
        }
        const CommandResult muteRes =
            runCommandSync(QStringLiteral("pactl"), {QStringLiteral("get-sink-mute"), sink});
        if (muteRes.started && muteRes.exitCode == 0) {
            nextMuted = muteRes.stdoutText.contains(QLatin1String("yes"), Qt::CaseInsensitive);
            updated = true;
        }
        if (updated && (nextVol != m_speakerVolume || nextMuted != m_speakerMuted)) {
            m_speakerVolume = nextVol;
            m_speakerMuted = nextMuted;
            emit volumeChanged();
        }
        return;
    }

    struct VolBatch {
        int remaining = 2;
        int nextVol = 0;
        bool nextMuted = false;
        bool gotVol = false;
        bool gotMute = false;
    };
    auto batch = std::make_shared<VolBatch>();
    batch->nextVol = m_speakerVolume;
    batch->nextMuted = m_speakerMuted;

    auto finishOne = [this, batch]() {
        if (--batch->remaining > 0)
            return;
        m_volumeInFlight = false;
        if (m_pendingVolume >= 0)
            return; // User actively dragging volume slider — do not snap back!
        const bool volChanged = batch->gotVol && (batch->nextVol != m_speakerVolume);
        const bool muteChanged = batch->gotMute && (batch->nextMuted != m_speakerMuted);
        if (volChanged || muteChanged) {
            if (batch->gotVol)
                m_speakerVolume = batch->nextVol;
            if (batch->gotMute)
                m_speakerMuted = batch->nextMuted;
            emit volumeChanged();
        }
    };

    runAsyncCommand(QStringLiteral("pactl"), {QStringLiteral("get-sink-volume"), sink}, 2500,
                    [batch, finishOne](CommandResult volRes) {
                        if (volRes.started && volRes.exitCode == 0) {
                            static const QRegularExpression pctRe(
                                QStringLiteral(R"(/\s*(\d{1,3})%\s*/)"));
                            const auto m = pctRe.match(volRes.stdoutText);
                            if (m.hasMatch()) {
                                batch->nextVol = std::clamp(m.captured(1).toInt(), 0, 100);
                                batch->gotVol = true;
                            }
                        }
                        finishOne();
                    });

    runAsyncCommand(QStringLiteral("pactl"), {QStringLiteral("get-sink-mute"), sink}, 2500,
                    [batch, finishOne](CommandResult muteRes) {
                        if (muteRes.started && muteRes.exitCode == 0) {
                            batch->nextMuted =
                                muteRes.stdoutText.contains(QLatin1String("yes"), Qt::CaseInsensitive);
                            batch->gotMute = true;
                        }
                        finishOne();
                    });
}

QVariantList Backend::parseSinkInputsJson(const QByteArray &rawJson) {
    QVariantList nextList;
    const QJsonDocument doc = QJsonDocument::fromJson(rawJson);
    if (!doc.isArray())
        return nextList;

    for (const QJsonValue &v : doc.array()) {
        const QJsonObject item = v.toObject();
        const QJsonObject props = item.value(QStringLiteral("properties")).toObject();
        const QString appName = props.value(QStringLiteral("application.name")).toString().trimmed();
        const QString nodeName = props.value(QStringLiteral("node.name")).toString().trimmed();

        // Exclude internal DSP/filter-chain nodes just like omarchy_audio/runtime.py.
        if (appName.isEmpty() || appName == QLatin1String("EasyEffects"))
            continue;
        if (props.contains(QStringLiteral("node.link-group")))
            continue;
        if (props.value(QStringLiteral("node.dont-move")).toString().compare(
                QLatin1String("true"), Qt::CaseInsensitive) == 0)
            continue;
        if (isInternalStreamNode(nodeName))
            continue;

        const int index = item.value(QStringLiteral("index")).toInt(-1);
        if (index < 0)
            continue;

        const QString mediaName = props.value(QStringLiteral("media.name")).toString().trimmed();
        const QString binary =
            props.value(QStringLiteral("application.process.binary")).toString().trimmed();
        const bool muted = item.value(QStringLiteral("mute")).toBool(false);

        int pct = 100;
        const QJsonObject volObj = item.value(QStringLiteral("volume")).toObject();
        for (auto it = volObj.begin(); it != volObj.end(); ++it) {
            const QJsonObject ch = it.value().toObject();
            if (ch.contains(QStringLiteral("value"))) {
                const double raw = ch.value(QStringLiteral("value")).toDouble(65536.0);
                pct = std::clamp(static_cast<int>(std::lround(raw * 100.0 / 65536.0)), 0, 100);
                break;
            }
            const QString vp = ch.value(QStringLiteral("value_percent")).toString();
            if (vp.endsWith(QLatin1Char('%'))) {
                bool ok = false;
                const int parsed = vp.chopped(1).trimmed().toInt(&ok);
                if (ok) {
                    pct = std::clamp(parsed, 0, 100);
                    break;
                }
            }
        }

        QVariantMap row;
        row.insert(QStringLiteral("index"), index);
        row.insert(QStringLiteral("appName"), appName);
        row.insert(QStringLiteral("name"), mediaName.isEmpty() ? appName : mediaName);
        row.insert(QStringLiteral("binary"), binary);
        row.insert(QStringLiteral("volumePct"), pct);
        row.insert(QStringLiteral("muted"), muted);
        nextList.append(row);
    }
    return nextList;
}

void Backend::refreshAppStreams() {
    if (m_appStreamsInFlight && !m_opt.runner)
        return;

    const QStringList args = {QStringLiteral("--format=json"), QStringLiteral("list"),
                              QStringLiteral("sink-inputs")};
    if (m_opt.runner) {
        const CommandResult res = runCommandSync(QStringLiteral("pactl"), args);
        if (!res.started || res.exitCode != 0)
            return;
        const QVariantList nextList = parseSinkInputsJson(res.stdoutText.toUtf8());
        if (nextList != m_appStreams) {
            m_appStreams = nextList;
            emit appStreamsChanged();
        }
        return;
    }

    m_appStreamsInFlight = true;
    runAsyncCommand(QStringLiteral("pactl"), args, 3000, [this](CommandResult res) {
        if (!res.started || res.exitCode != 0) {
            m_appStreamsInFlight = false;
            return;
        }
        QByteArray rawBytes = res.stdoutText.toUtf8();
        auto *watcher = new QFutureWatcher<QVariantList>(this);
        QPointer<Backend> self(this);
        connect(watcher, &QFutureWatcher<QVariantList>::finished, this, [self, watcher] {
            const QVariantList nextList = watcher->result();
            watcher->deleteLater();
            if (!self)
                return;
            self->m_appStreamsInFlight = false;
            if (self->m_pendingAppVolumes.isEmpty() && nextList != self->m_appStreams) {
                self->m_appStreams = nextList;
                emit self->appStreamsChanged();
            }
        });
        watcher->setFuture(
            QtConcurrent::run(&m_parsePool, [raw = std::move(rawBytes)] { return parseSinkInputsJson(raw); }));
    });
}

void Backend::refreshHardwareTelemetry() {
    if (m_telemetryInFlight && !m_opt.runner)
        return;

    const QString liveSrcVer = readTrimmedFile(m_opt.sysfsModuleDir + QStringLiteral("/srcversion"));

    if (m_opt.runner) {
        const CommandResult dkmsRes = runCommandSync(QStringLiteral("dkms"), {QStringLiteral("status")});
        const CommandResult modRes =
            runCommandSync(QStringLiteral("modinfo"),
                           {QStringLiteral("-F"), QStringLiteral("srcversion"),
                            QStringLiteral("snd-soc-rt1316-sdw")});
        const CommandResult swRes = runCommandSync(
            QStringLiteral("amixer"),
            {QStringLiteral("-c"), QStringLiteral("sofsoundwire"), QStringLiteral("cget"),
             QStringLiteral("name=rt1316-1 BQ Crossover Switch")});
        const CommandResult prRes = runCommandSync(
            QStringLiteral("amixer"),
            {QStringLiteral("-c"), QStringLiteral("sofsoundwire"), QStringLiteral("cget"),
             QStringLiteral("name=rt1316-1 BQ Crossover Profile")});
        applyHardwareTelemetryResults(liveSrcVer, dkmsRes.stdoutText,
                                      dkmsRes.started && dkmsRes.exitCode == 0, modRes.stdoutText,
                                      modRes.started && modRes.exitCode == 0, swRes.stdoutText,
                                      swRes.started && swRes.exitCode == 0, prRes.stdoutText,
                                      prRes.started && prRes.exitCode == 0);
        return;
    }

    // Update fast file-based telemetry immediately while slow subprocesses run in parallel!
    applyHardwareTelemetryResults(liveSrcVer, {}, false, {}, false, {}, false, {}, false);

    m_telemetryInFlight = true;
    struct HwBatch {
        int remaining = 4;
        QString dkmsOut, modOut, swOut, prOut;
        bool dkmsOk = false, modOk = false, swOk = false, prOk = false;
    };
    auto batch = std::make_shared<HwBatch>();

    auto doneOne = [this, batch, liveSrcVer]() {
        if (--batch->remaining > 0)
            return;
        m_telemetryInFlight = false;
        applyHardwareTelemetryResults(liveSrcVer, batch->dkmsOut, batch->dkmsOk, batch->modOut,
                                      batch->modOk, batch->swOut, batch->swOk, batch->prOut,
                                      batch->prOk);
    };

    runAsyncCommand(QStringLiteral("dkms"), {QStringLiteral("status")}, 4000,
                    [batch, doneOne](CommandResult r) {
                        batch->dkmsOk = r.started && r.exitCode == 0;
                        batch->dkmsOut = r.stdoutText;
                        doneOne();
                    });

    runAsyncCommand(QStringLiteral("modinfo"),
                    {QStringLiteral("-F"), QStringLiteral("srcversion"),
                     QStringLiteral("snd-soc-rt1316-sdw")},
                    2500, [batch, doneOne](CommandResult r) {
                        batch->modOk = r.started && r.exitCode == 0;
                        batch->modOut = r.stdoutText;
                        doneOne();
                    });

    runAsyncCommand(QStringLiteral("amixer"),
                    {QStringLiteral("-c"), QStringLiteral("sofsoundwire"), QStringLiteral("cget"),
                     QStringLiteral("name=rt1316-1 BQ Crossover Switch")},
                    2500, [batch, doneOne](CommandResult r) {
                        batch->swOk = r.started && r.exitCode == 0;
                        batch->swOut = r.stdoutText;
                        doneOne();
                    });

    runAsyncCommand(QStringLiteral("amixer"),
                    {QStringLiteral("-c"), QStringLiteral("sofsoundwire"), QStringLiteral("cget"),
                     QStringLiteral("name=rt1316-1 BQ Crossover Profile")},
                    2500, [batch, doneOne](CommandResult r) {
                        batch->prOk = r.started && r.exitCode == 0;
                        batch->prOut = r.stdoutText;
                        doneOne();
                    });
}

void Backend::applyHardwareTelemetryResults(const QString &liveSrcVer, const QString &dkmsOut,
                                            bool dkmsOk, const QString &modOut, bool modOk,
                                            const QString &swOut, bool swOk, const QString &prOut,
                                            bool prOk) {
    QString dkmsVer;
    if (dkmsOk) {
        static const QRegularExpression dkmsRe(
            QStringLiteral(R"(snd-soc-rt1316-sdw[/,\s]+([0-9]+\.[0-9]+\.[0-9]+(?:\.[0-9]+)?))"));
        const auto m = dkmsRe.match(dkmsOut);
        if (m.hasMatch())
            dkmsVer = m.captured(1);
    }
    const QString modinfoSrcVer = modOk ? modOut.trimmed() : QString();

    QString nextDriver = QStringLiteral("RT1316");
    if (!liveSrcVer.isEmpty()) {
        const bool isLegacy = (liveSrcVer == QLatin1String(kLegacyRt1316SrcVersion));
        if (isLegacy && !dkmsVer.isEmpty() && dkmsVer != QLatin1String("7.2.15.2")) {
            nextDriver = tr("RT1316 7.2.15.2 · %1 on reboot").arg(dkmsVer);
        } else if (!isLegacy && !dkmsVer.isEmpty() &&
                   (modinfoSrcVer.isEmpty() || liveSrcVer == modinfoSrcVer)) {
            nextDriver = QStringLiteral("RT1316 %1 · LR4").arg(dkmsVer);
        } else if (!dkmsVer.isEmpty()) {
            nextDriver = QStringLiteral("RT1316 %1").arg(dkmsVer);
        } else if (isLegacy) {
            nextDriver = QStringLiteral("RT1316 7.2.15.2");
        }
    } else if (!dkmsVer.isEmpty()) {
        nextDriver = tr("RT1316 %1 (staged)").arg(dkmsVer);
    }

    QString nextCrossover = QStringLiteral("LR4 2.3 kHz");
    bool xoverOn = false;
    bool haveSwitch = false;
    if (swOk) {
        static const QRegularExpression valRe(QStringLiteral(R"(:\s*values=([^\r\n]+))"));
        const auto m = valRe.match(swOut);
        if (m.hasMatch()) {
            haveSwitch = true;
            xoverOn = m.captured(1).trimmed().compare(QLatin1String("on"), Qt::CaseInsensitive) == 0;
        }
    }

    QString profileLabel;
    if (prOk) {
        QHash<int, QString> items;
        static const QRegularExpression itemRe(QStringLiteral(R"(Item #(\d+)\s+'([^']+)')"));
        auto it = itemRe.globalMatch(prOut);
        while (it.hasNext()) {
            const auto m = it.next();
            items.insert(m.captured(1).toInt(), m.captured(2));
        }
        static const QRegularExpression valRe(QStringLiteral(R"(:\s*values=(\d+))"));
        const auto vm = valRe.match(prOut);
        if (vm.hasMatch())
            profileLabel = items.value(vm.captured(1).toInt());
    }

    if (haveSwitch) {
        if (!xoverOn)
            nextCrossover = tr("Bypassed");
        else if (!profileLabel.isEmpty())
            nextCrossover = tr("On · %1").arg(profileLabel);
        else
            nextCrossover = tr("On");
    }

    const QString ipcLive = readTrimmedFile(m_opt.sofIpcTypePath);
    const QString ipcConf = readTrimmedFile(m_opt.ipc4ModprobePath);
    QString nextIpc4 = QStringLiteral("IPC3");
    if (ipcLive == QLatin1String("1"))
        nextIpc4 = tr("Active · 20 Hz Fence");
    else if (ipcConf.contains(QLatin1String("ipc_type=1")))
        nextIpc4 = tr("Staged for next reboot");

    QString nextCoil = (ipcLive == QLatin1String("1")) ? tr("IPC4 V/I Ready")
                                                       : tr("Klippel Model · IPC4 staged");
    int nextXruns = m_xrunCount;
    const QString telPath = m_opt.runtimeDir + QStringLiteral("/xps17-amp-telemetry.json");
    QFile telFile(telPath);
    if (telFile.open(QIODevice::ReadOnly)) {
        const QJsonObject obj = QJsonDocument::fromJson(telFile.readAll()).object();
        if (obj.contains(QStringLiteral("max_coil_temp_c"))) {
            const double tc = obj.value(QStringLiteral("max_coil_temp_c")).toDouble();
            nextCoil = QStringLiteral("%1 °C · %2")
                           .arg(QString::number(tc, 'f', 1), tc < 65.0 ? tr("Safe") : tr("Warm"));
        } else if (obj.value(QStringLiteral("t_vc")).isArray()) {
            double maxT = 0.0;
            for (const QJsonValue &tv : obj.value(QStringLiteral("t_vc")).toArray())
                maxT = std::max(maxT, tv.toDouble());
            if (maxT > 1.0) {
                nextCoil = QStringLiteral("%1 °C · %2")
                               .arg(QString::number(maxT, 'f', 1),
                                    maxT < 65.0 ? tr("Safe") : tr("Warm"));
            }
        }
        if (obj.contains(QStringLiteral("xrun_count")))
            nextXruns = std::max(0, obj.value(QStringLiteral("xrun_count")).toInt(0));
    }

    if (nextDriver != m_driverVersion || nextCrossover != m_crossoverStatus ||
        nextIpc4 != m_ipc4Status || nextCoil != m_coilTempText || nextXruns != m_xrunCount) {
        m_driverVersion = nextDriver;
        m_crossoverStatus = nextCrossover;
        m_ipc4Status = nextIpc4;
        m_coilTempText = nextCoil;
        m_xrunCount = nextXruns;
        emit telemetryChanged();
    }
}

void Backend::switchProfile(const QString &id) {
    if (!isValidProfileId(id)) {
        setError(tr("Unknown audio profile: %1").arg(id));
        return;
    }

    clearErrorBanner();

    if (m_opt.runner) {
        QString err;
        if (!switchProfileSync(id, &err) && !err.isEmpty())
            setError(err);
        return;
    }

    const QString exe = resolveExecutable(QStringLiteral("speaker-profile"));
    if (exe.isEmpty()) {
        setError(tr("speaker-profile command not found in ~/.local/bin or PATH"));
        return;
    }

    // Non-blocking cancellation of any previous in-flight profile switch (zero waitForFinished!).
    if (m_profileSwitchProc) {
        QProcess *old = m_profileSwitchProc;
        m_profileSwitchProc = nullptr;
        old->disconnect(this);
        if (old->state() != QProcess::NotRunning) {
            connect(old, &QProcess::finished, old, &QObject::deleteLater);
            old->kill();
        } else {
            old->deleteLater();
        }
    }

    auto *proc = new QProcess(this);
    m_profileSwitchProc = proc;
    proc->setProperty("targetProfile", id);
    connect(proc, &QProcess::finished, this,
            [this, proc](int exitCode, QProcess::ExitStatus status) {
                const QString target = proc->property("targetProfile").toString();
                if (m_profileSwitchProc == proc)
                    m_profileSwitchProc = nullptr;
                const QString err = QString::fromUtf8(proc->readAllStandardError()).trimmed();
                proc->deleteLater();

                m_busy = false;
                emit busyChanged();
                if (status != QProcess::NormalExit || exitCode != 0) {
                    setError(err.isEmpty() ? tr("Failed to switch profile to %1").arg(target) : err);
                } else {
                    clearErrorBanner();
                    m_activeProfile = target;
                    if (isStudioProfileId(target))
                        m_lastStudioProfile = target;
                    if (target != QLatin1String("off"))
                        m_preBypassProfile = target;
                    m_dsp = defaultsForProfile(target);
                    emit profileChanged();
                    emit dspChanged();
                    setStatus(tr("Active: %1").arg(labelForProfile(target)));
                    refreshProfileAndPipeWire();
                }
            });

    m_busy = true;
    emit busyChanged();
    proc->start(exe, {id});
}

bool Backend::switchProfileSync(const QString &id, QString *errorOut) {
    if (!isValidProfileId(id)) {
        if (errorOut)
            *errorOut = QStringLiteral("Unknown profile: %1").arg(id);
        return false;
    }
    const CommandResult res = runCommandSync(QStringLiteral("speaker-profile"), {id});
    if (!res.started || res.exitCode != 0) {
        const QString err =
            res.stderrText.trimmed().isEmpty()
                ? QStringLiteral("speaker-profile %1 failed (exit %2)").arg(id).arg(res.exitCode)
                : res.stderrText.trimmed();
        if (errorOut)
            *errorOut = err;
        return false;
    }

    m_activeProfile = id;
    if (isStudioProfileId(id))
        m_lastStudioProfile = id;
    if (id != QLatin1String("off"))
        m_preBypassProfile = id;
    m_dsp = defaultsForProfile(id);
    emit profileChanged();
    emit dspChanged();
    setStatus(tr("Active: %1").arg(labelForProfile(id)));
    refreshProfileAndPipeWire();
    return true;
}

void Backend::toggleBypass() {
    if (bypassed()) {
        const QString restore =
            isValidProfileId(m_preBypassProfile) && m_preBypassProfile != QLatin1String("off")
                ? m_preBypassProfile
                : m_lastStudioProfile;
        switchProfile(restore);
    } else {
        m_preBypassProfile = m_activeProfile;
        switchProfile(QStringLiteral("off"));
    }
}

void Backend::setSpeakerVolume(int pct) {
    const int clamped = std::clamp(pct, 0, 100);
    if (clamped == m_speakerVolume)
        return;
    m_speakerVolume = clamped;
    m_pendingVolume = clamped;
    emit volumeChanged();

    if (m_opt.runner)
        flushPendingVolume();
    else
        m_volumeDebounce.start();
}

bool Backend::setSpeakerVolumeSync(int pct, QString *errorOut) {
    const int clamped = std::clamp(pct, 0, 100);
    const QString sink =
        m_physicalSink.isEmpty() ? QString::fromLatin1(kDefaultPhysicalSink) : m_physicalSink;
    const CommandResult res = runCommandSync(
        QStringLiteral("pactl"),
        {QStringLiteral("set-sink-volume"), sink, QStringLiteral("%1%").arg(clamped)});
    if (!res.started || res.exitCode != 0) {
        if (errorOut)
            *errorOut = res.stderrText.trimmed().isEmpty()
                            ? QStringLiteral("Failed to set speaker volume")
                            : res.stderrText.trimmed();
        return false;
    }
    if (clamped != m_speakerVolume) {
        m_speakerVolume = clamped;
        emit volumeChanged();
    }
    return true;
}

void Backend::flushPendingVolume() {
    if (m_pendingVolume < 0)
        return;
    const int target = m_pendingVolume;
    const QString sink =
        m_physicalSink.isEmpty() ? QString::fromLatin1(kDefaultPhysicalSink) : m_physicalSink;

    if (m_opt.runner) {
        m_pendingVolume = -1;
        runCommandSync(QStringLiteral("pactl"),
                       {QStringLiteral("set-sink-volume"), sink, QStringLiteral("%1%").arg(target)});
        return;
    }

    const QString exe = resolveExecutable(QStringLiteral("pactl"));
    if (exe.isEmpty()) {
        m_pendingVolume = -1;
        setError(tr("pactl command not found"));
        return;
    }

    if (!m_volSetProc) {
        m_volSetProc = new QProcess(this);
        connect(m_volSetProc, &QProcess::finished, this, [this](int, QProcess::ExitStatus) {
            if (m_pendingVolume >= 0)
                m_volumeDebounce.start();
        });
    }
    if (m_volSetProc->state() != QProcess::NotRunning)
        return; // Coalesced: latest m_pendingVolume flushes automatically on finish!

    m_pendingVolume = -1;
    m_volSetProc->start(exe,
                        {QStringLiteral("set-sink-volume"), sink, QStringLiteral("%1%").arg(target)});
}

void Backend::toggleSpeakerMute() {
    const bool nextMuted = !m_speakerMuted;
    m_speakerMuted = nextMuted;
    emit volumeChanged();

    const QString sink =
        m_physicalSink.isEmpty() ? QString::fromLatin1(kDefaultPhysicalSink) : m_physicalSink;
    const QString val = nextMuted ? QStringLiteral("1") : QStringLiteral("0");
    if (m_opt.runner) {
        runCommandSync(QStringLiteral("pactl"), {QStringLiteral("set-sink-mute"), sink, val});
        return;
    }
    runAsyncCommand(QStringLiteral("pactl"), {QStringLiteral("set-sink-mute"), sink, val}, 2000, {});
}

bool Backend::setSpeakerMuteSync(bool muted, QString *errorOut) {
    const QString sink =
        m_physicalSink.isEmpty() ? QString::fromLatin1(kDefaultPhysicalSink) : m_physicalSink;
    const QString val = muted ? QStringLiteral("1") : QStringLiteral("0");
    const CommandResult res =
        runCommandSync(QStringLiteral("pactl"), {QStringLiteral("set-sink-mute"), sink, val});
    if (!res.started || res.exitCode != 0) {
        if (errorOut)
            *errorOut = res.stderrText.trimmed().isEmpty()
                            ? QStringLiteral("Failed to set speaker mute")
                            : res.stderrText.trimmed();
        return false;
    }
    if (muted != m_speakerMuted) {
        m_speakerMuted = muted;
        emit volumeChanged();
    }
    return true;
}

void Backend::pushUndoSnapshot(const QString &coalesceKey) {
    const bool canCoalesce = !coalesceKey.isEmpty() && coalesceKey == m_lastUndoKey &&
                             m_lastUndoTimer.isValid() &&
                             m_lastUndoTimer.elapsed() < kUndoCoalesceMs && !m_undoStack.isEmpty();
    if (!canCoalesce) {
        m_undoStack.append(m_dsp);
        if (m_undoStack.size() > kMaxUndoHistory)
            m_undoStack.removeFirst();
    }
    m_lastUndoKey = coalesceKey;
    m_lastUndoTimer.restart();
    if (!m_redoStack.isEmpty())
        m_redoStack.clear();
    emit historyChanged();
}

void Backend::applyDspState(const DspState &next, bool recordUndo, const QString &coalesceKey) {
    if (next == m_dsp)
        return;
    if (recordUndo)
        pushUndoSnapshot(coalesceKey);
    const QHash<QString, double> diff = diffDspToPorts(m_dsp, next, false);
    m_dsp = next;
    emit dspChanged();
    for (auto it = diff.constBegin(); it != diff.constEnd(); ++it)
        queuePortUpdate(it.key(), it.value());
}

void Backend::setBassDepth(double v) {
    DspState next = m_dsp;
    next.bassDepth = std::round(clampVal(v, 0.0, 1.5) * 100.0) / 100.0;
    applyDspState(next, true, QStringLiteral("bassDepth"));
}

void Backend::setPhysicalBassHz(double v) {
    DspState next = m_dsp;
    next.physicalBassHz = std::round(clampVal(v, 65.0, 180.0));
    applyDspState(next, true, QStringLiteral("physicalBassHz"));
}

void Backend::setWarmthBody(double v) {
    DspState next = m_dsp;
    next.warmthBody = std::round(clampVal(v, 0.0, 1.5) * 100.0) / 100.0;
    applyDspState(next, true, QStringLiteral("warmthBody"));
}

void Backend::setStageDepth(double v) {
    DspState next = m_dsp;
    next.stageDepth = std::round(clampVal(v, 0.0, 1.5) * 100.0) / 100.0;
    applyDspState(next, true, QStringLiteral("stageDepth"));
}

void Backend::setSpatialXtc(double v) {
    DspState next = m_dsp;
    next.spatialXtc = std::round(clampVal(v, 0.0, 1.0) * 100.0) / 100.0;
    applyDspState(next, true, QStringLiteral("spatialXtc"));
}

void Backend::setDriveDb(double v) {
    DspState next = m_dsp;
    next.driveDb = std::round(clampVal(v, 0.0, 12.0) * 10.0) / 10.0;
    applyDspState(next, true, QStringLiteral("driveDb"));
}

void Backend::setCeilingDbfs(double v) {
    DspState next = m_dsp;
    next.ceilingDbfs = std::round(clampVal(v, -9.0, -0.3) * 10.0) / 10.0;
    applyDspState(next, true, QStringLiteral("ceilingDbfs"));
}

void Backend::setExcursionGuard(bool v) {
    DspState next = m_dsp;
    next.excursionGuard = v;
    applyDspState(next, true, QString());
}

double Backend::defaultValueFor(const QString &key) const {
    const DspState d = defaultsForProfile(m_activeProfile);
    const QString k = normalizeParamKey(key);
    if (k == QLatin1String("bassdepth"))
        return d.bassDepth;
    if (k == QLatin1String("physicalbasshz"))
        return d.physicalBassHz;
    if (k == QLatin1String("warmthbody"))
        return d.warmthBody;
    if (k == QLatin1String("stagedepth"))
        return d.stageDepth;
    if (k == QLatin1String("spatialxtc"))
        return d.spatialXtc;
    if (k == QLatin1String("drivedb") || k == QLatin1String("drive"))
        return d.driveDb;
    if (k == QLatin1String("ceilingdbfs") || k == QLatin1String("ceiling"))
        return d.ceilingDbfs;
    if (k == QLatin1String("excursionguard"))
        return d.excursionGuard ? 1.0 : 0.0;
    return 0.0;
}

void Backend::resetParam(const QString &key) { setParameter(key, defaultValueFor(key), false); }

bool Backend::setParameter(const QString &key, double value, bool syncApply, QString *errorOut) {
    const QString k = normalizeParamKey(key);
    DspState next = m_dsp;
    QString portName;
    double appliedVal = 0.0;

    if (k == QLatin1String("bassdepth")) {
        next.bassDepth = std::round(clampVal(value, 0.0, 1.5) * 100.0) / 100.0;
        portName = QStringLiteral("Bass Depth");
        appliedVal = next.bassDepth;
    } else if (k == QLatin1String("physicalbasshz")) {
        next.physicalBassHz = std::round(clampVal(value, 65.0, 180.0));
        portName = QStringLiteral("Physical Bass Hz");
        appliedVal = next.physicalBassHz;
    } else if (k == QLatin1String("warmthbody")) {
        next.warmthBody = std::round(clampVal(value, 0.0, 1.5) * 100.0) / 100.0;
        portName = QStringLiteral("Warmth Body");
        appliedVal = next.warmthBody;
    } else if (k == QLatin1String("stagedepth")) {
        next.stageDepth = std::round(clampVal(value, 0.0, 1.5) * 100.0) / 100.0;
        portName = QStringLiteral("Stage Depth");
        appliedVal = next.stageDepth;
    } else if (k == QLatin1String("spatialxtc")) {
        next.spatialXtc = std::round(clampVal(value, 0.0, 1.0) * 100.0) / 100.0;
        portName = QStringLiteral("Spatial XTC");
        appliedVal = next.spatialXtc;
    } else if (k == QLatin1String("drivedb") || k == QLatin1String("drive")) {
        next.driveDb = std::round(clampVal(value, 0.0, 12.0) * 10.0) / 10.0;
        portName = QStringLiteral("Drive (dB)");
        appliedVal = next.driveDb;
    } else if (k == QLatin1String("ceilingdbfs") || k == QLatin1String("ceiling")) {
        next.ceilingDbfs = std::round(clampVal(value, -9.0, -0.3) * 10.0) / 10.0;
        portName = QStringLiteral("Ceiling (dBFS)");
        appliedVal = next.ceilingDbfs;
    } else if (k == QLatin1String("excursionguard")) {
        next.excursionGuard = (value >= 0.5);
        portName = QStringLiteral("Excursion Guard");
        appliedVal = next.excursionGuard ? 1.0 : 0.0;
    } else {
        if (errorOut)
            *errorOut = QStringLiteral("Unknown DSP parameter: %1").arg(key);
        return false;
    }

    if (syncApply) {
        QHash<QString, double> ports;
        ports.insert(portName, appliedVal);
        if (!applyPortsSync(ports, errorOut))
            return false;
        m_dsp = next;
        emit dspChanged();
        return true;
    }

    applyDspState(next, true, k);
    return true;
}

void Backend::queuePortUpdate(const QString &portName, double value) {
    m_pendingPorts.insert(portName, value);
    if (m_opt.runner)
        flushPendingPorts();
    else
        m_portDebounce.start();
}

void Backend::flushPendingPorts() {
    if (m_pendingPorts.isEmpty())
        return;

    if (!isStudioProfile()) {
        m_pendingPorts.clear();
        return;
    }

    if (m_activeNodeId < 0) {
        // Trigger non-blocking async PipeWire node discovery; completion re-triggers flush!
        refreshProfileAndPipeWire();
        if (m_activeNodeId < 0) {
            if (m_opt.runner) {
                m_pendingPorts.clear();
                setError(tr("Studio DSP PipeWire node is not running"));
            }
            return;
        }
    }

    if (m_opt.runner) {
        const QHash<QString, double> batch = m_pendingPorts;
        m_pendingPorts.clear();
        const QString payload = formatPwCliProps(batch);
        const CommandResult res =
            runCommandSync(QStringLiteral("pw-cli"),
                           {QStringLiteral("set-param"), QString::number(m_activeNodeId),
                            QStringLiteral("Props"), payload});
        if (!res.started || res.exitCode != 0)
            setError(res.stderrText.trimmed().isEmpty() ? tr("Failed to update PipeWire DSP parameter")
                                                        : res.stderrText.trimmed());
        return;
    }

    const QString exe = resolveExecutable(QStringLiteral("pw-cli"));
    if (exe.isEmpty()) {
        m_pendingPorts.clear();
        setError(tr("pw-cli command not found"));
        return;
    }

    if (!m_pwCliProc) {
        m_pwCliProc = new QProcess(this);
        connect(m_pwCliProc, &QProcess::finished, this,
                [this](int code, QProcess::ExitStatus status) {
                    if (status != QProcess::NormalExit || code != 0) {
                        const QString err =
                            QString::fromUtf8(m_pwCliProc->readAllStandardError()).trimmed();
                        if (!err.isEmpty())
                            setError(err);
                    }
                    if (!m_pendingPorts.isEmpty())
                        m_portDebounce.start();
                });
    }

    // Coalesce while previous async pw-cli is still in flight (zero spawn storms!).
    if (m_pwCliProc->state() != QProcess::NotRunning)
        return;

    const QHash<QString, double> batch = m_pendingPorts;
    m_pendingPorts.clear();
    const QString payload = formatPwCliProps(batch);
    m_pwCliProc->start(exe, {QStringLiteral("set-param"), QString::number(m_activeNodeId),
                             QStringLiteral("Props"), payload});
}

bool Backend::applyPortsSync(const QHash<QString, double> &ports, QString *errorOut) {
    if (!isStudioProfile()) {
        if (errorOut)
            *errorOut = QStringLiteral("Active profile '%1' is not a Studio DSP profile")
                            .arg(m_activeProfile);
        return false;
    }
    if (m_activeNodeId < 0)
        refreshProfileAndPipeWire();
    if (m_activeNodeId < 0) {
        if (errorOut)
            *errorOut = QStringLiteral("Studio DSP PipeWire node not found");
        return false;
    }

    const QString payload = formatPwCliProps(ports);
    const CommandResult res =
        runCommandSync(QStringLiteral("pw-cli"),
                       {QStringLiteral("set-param"), QString::number(m_activeNodeId),
                        QStringLiteral("Props"), payload});
    if (!res.started || res.exitCode != 0) {
        if (errorOut)
            *errorOut = res.stderrText.trimmed().isEmpty()
                            ? QStringLiteral("pw-cli set-param failed")
                            : res.stderrText.trimmed();
        return false;
    }
    return true;
}

void Backend::undo() {
    if (m_undoStack.isEmpty())
        return;
    const DspState target = m_undoStack.takeLast();
    m_redoStack.append(m_dsp);
    m_lastUndoKey.clear();
    emit historyChanged();
    applyDspState(target, false, {});
    setStatus(tr("Undid tuning change"));
}

void Backend::redo() {
    if (m_redoStack.isEmpty())
        return;
    const DspState target = m_redoStack.takeLast();
    m_undoStack.append(m_dsp);
    m_lastUndoKey.clear();
    emit historyChanged();
    applyDspState(target, false, {});
    setStatus(tr("Redid tuning change"));
}

void Backend::resetToProfileDefaults() {
    const DspState def = defaultsForProfile(m_activeProfile);
    if (def == m_dsp) {
        setStatus(tr("Already at %1 defaults").arg(activeProfileLabel()));
        return;
    }
    applyDspState(def, true, {});
    setStatus(tr("Reset to %1 defaults").arg(activeProfileLabel()));
}

void Backend::loadPresetsFromDisk() {
    QFile file(m_opt.configDir + QStringLiteral("/presets.json"));
    if (!file.open(QIODevice::ReadOnly))
        return;
    const QJsonDocument doc = QJsonDocument::fromJson(file.readAll());
    if (!doc.isArray())
        return;
    QVariantList loaded;
    for (const QJsonValue &v : doc.array()) {
        if (v.isObject())
            loaded.append(v.toObject().toVariantMap());
    }
    m_userPresets = loaded;
    emit presetsChanged();
}

bool Backend::savePresetsToDisk() {
    QDir().mkpath(m_opt.configDir);
    const QString path = m_opt.configDir + QStringLiteral("/presets.json");
    QSaveFile file(path);
    if (!file.open(QIODevice::WriteOnly)) {
        setError(tr("Could not save presets to %1").arg(path));
        return false;
    }
    QJsonArray arr;
    for (const QVariant &v : m_userPresets)
        arr.append(QJsonObject::fromVariantMap(v.toMap()));
    const QByteArray payload = QJsonDocument(arr).toJson(QJsonDocument::Indented);
    if (file.write(payload) != payload.size() || !file.commit()) {
        setError(tr("Atomic preset write failed"));
        return false;
    }
    return true;
}

bool Backend::saveUserPreset(const QString &name) {
    const QString trimmed = name.trimmed();
    if (trimmed.isEmpty()) {
        setError(tr("Enter a preset name before saving"));
        return false;
    }
    clearErrorBanner();

    QVariantMap entry;
    entry.insert(QStringLiteral("name"), trimmed);
    entry.insert(QStringLiteral("profile"), m_activeProfile);
    entry.insert(QStringLiteral("bassDepth"), m_dsp.bassDepth);
    entry.insert(QStringLiteral("physicalBassHz"), m_dsp.physicalBassHz);
    entry.insert(QStringLiteral("warmthBody"), m_dsp.warmthBody);
    entry.insert(QStringLiteral("stageDepth"), m_dsp.stageDepth);
    entry.insert(QStringLiteral("spatialXtc"), m_dsp.spatialXtc);
    entry.insert(QStringLiteral("driveDb"), m_dsp.driveDb);
    entry.insert(QStringLiteral("ceilingDbfs"), m_dsp.ceilingDbfs);
    entry.insert(QStringLiteral("excursionGuard"), m_dsp.excursionGuard);
    entry.insert(QStringLiteral("savedAt"),
                 QDateTime::currentDateTimeUtc().toString(Qt::ISODate));

    bool replaced = false;
    for (int i = 0; i < m_userPresets.size(); ++i) {
        if (m_userPresets[i].toMap().value(QStringLiteral("name")).toString().compare(
                trimmed, Qt::CaseInsensitive) == 0) {
            m_userPresets[i] = entry;
            replaced = true;
            break;
        }
    }
    if (!replaced)
        m_userPresets.append(entry);

    if (!savePresetsToDisk())
        return false;
    emit presetsChanged();
    setStatus(tr("Saved preset \"%1\"").arg(trimmed));
    return true;
}

bool Backend::loadUserPreset(const QString &name) {
    for (const QVariant &v : m_userPresets) {
        const QVariantMap map = v.toMap();
        if (map.value(QStringLiteral("name")).toString().compare(name.trimmed(),
                                                                 Qt::CaseInsensitive) != 0)
            continue;

        const QString prof = map.value(QStringLiteral("profile")).toString();
        if (isStudioProfileId(prof) && prof != m_activeProfile)
            switchProfile(prof);

        DspState next;
        next.bassDepth = clampVal(map.value(QStringLiteral("bassDepth"), 1.0).toDouble(), 0.0, 1.5);
        next.physicalBassHz =
            clampVal(map.value(QStringLiteral("physicalBassHz"), 82.0).toDouble(), 65.0, 180.0);
        next.warmthBody =
            clampVal(map.value(QStringLiteral("warmthBody"), 1.0).toDouble(), 0.0, 1.5);
        next.stageDepth =
            clampVal(map.value(QStringLiteral("stageDepth"), 0.85).toDouble(), 0.0, 1.5);
        next.spatialXtc =
            clampVal(map.value(QStringLiteral("spatialXtc"), 0.28).toDouble(), 0.0, 1.0);
        next.driveDb = clampVal(map.value(QStringLiteral("driveDb"), 7.0).toDouble(), 0.0, 12.0);
        next.ceilingDbfs =
            clampVal(map.value(QStringLiteral("ceilingDbfs"), -0.8).toDouble(), -9.0, -0.3);
        next.excursionGuard = map.value(QStringLiteral("excursionGuard"), true).toBool();

        applyDspState(next, true, {});
        setStatus(tr("Loaded preset \"%1\"").arg(map.value(QStringLiteral("name")).toString()));
        return true;
    }
    setError(tr("Preset not found: %1").arg(name));
    return false;
}

bool Backend::deleteUserPreset(const QString &name) {
    for (int i = 0; i < m_userPresets.size(); ++i) {
        if (m_userPresets[i].toMap().value(QStringLiteral("name")).toString().compare(
                name.trimmed(), Qt::CaseInsensitive) == 0) {
            m_userPresets.removeAt(i);
            if (!savePresetsToDisk())
                return false;
            emit presetsChanged();
            setStatus(tr("Deleted preset \"%1\"").arg(name.trimmed()));
            return true;
        }
    }
    return false;
}

void Backend::setAppVolume(int index, int pct) {
    // Strictly cap per-app volume at 100% so nothing clips into the Studio limiter.
    const int clamped = std::clamp(pct, 0, 100);
    for (int i = 0; i < m_appStreams.size(); ++i) {
        QVariantMap row = m_appStreams[i].toMap();
        if (row.value(QStringLiteral("index")).toInt() == index) {
            row.insert(QStringLiteral("volumePct"), clamped);
            m_appStreams[i] = row;
            emit appStreamsChanged();
            break;
        }
    }

    if (m_opt.runner) {
        runCommandSync(QStringLiteral("pactl"),
                       {QStringLiteral("set-sink-input-volume"), QString::number(index),
                        QStringLiteral("%1%").arg(clamped)});
        return;
    }

    m_pendingAppVolumes.insert(index, clamped);
    m_appVolDebounce.start();
}

void Backend::flushPendingAppVolumes() {
    if (m_pendingAppVolumes.isEmpty())
        return;
    const QString exe = resolveExecutable(QStringLiteral("pactl"));
    if (exe.isEmpty()) {
        m_pendingAppVolumes.clear();
        return;
    }
    if (!m_appVolProc) {
        m_appVolProc = new QProcess(this);
        connect(m_appVolProc, &QProcess::finished, this, [this](int, QProcess::ExitStatus) {
            if (!m_pendingAppVolumes.isEmpty())
                m_appVolDebounce.start();
        });
    }
    if (m_appVolProc->state() != QProcess::NotRunning)
        return;

    auto it = m_pendingAppVolumes.begin();
    const int idx = it.key();
    const int pct = it.value();
    m_pendingAppVolumes.erase(it);
    m_appVolProc->start(exe, {QStringLiteral("set-sink-input-volume"), QString::number(idx),
                              QStringLiteral("%1%").arg(pct)});
}

void Backend::toggleAppMute(int index) {
    bool nextMuted = false;
    for (int i = 0; i < m_appStreams.size(); ++i) {
        QVariantMap row = m_appStreams[i].toMap();
        if (row.value(QStringLiteral("index")).toInt() == index) {
            nextMuted = !row.value(QStringLiteral("muted")).toBool();
            row.insert(QStringLiteral("muted"), nextMuted);
            m_appStreams[i] = row;
            emit appStreamsChanged();
            break;
        }
    }

    const QStringList args = {QStringLiteral("set-sink-input-mute"), QString::number(index),
                              nextMuted ? QStringLiteral("1") : QStringLiteral("0")};
    if (m_opt.runner) {
        runCommandSync(QStringLiteral("pactl"), args);
        return;
    }
    runAsyncCommand(QStringLiteral("pactl"), args, 2000, {});
}

void Backend::setPreviewLevels(double left, double right) {
    const double l = clampVal(left, 0.0, 1.0);
    const double r = clampVal(right, 0.0, 1.0);
    if (std::abs(l - m_levelLeft) < 0.002 && std::abs(r - m_levelRight) < 0.002)
        return;
    m_levelLeft = l;
    m_levelRight = r;
    emit levelsChanged();
}

void Backend::setMonitoringEnabled(bool enabled) {
    if (m_monitorEnabled == enabled)
        return;
    m_monitorEnabled = enabled;
    if (enabled)
        startMonitorProcess();
    else
        stopMonitorProcess();
}

void Backend::startMonitorProcess() {
    stopMonitorProcess();
    // Never capture audio in offscreen/test mode, and NEVER touch a microphone.
    if (m_opt.runner ||
        qEnvironmentVariable("QT_QPA_PLATFORM").compare(QLatin1String("offscreen"),
                                                        Qt::CaseInsensitive) == 0) {
        return;
    }
    const QString exe = resolveExecutable(QStringLiteral("pw-cat"));
    if (exe.isEmpty())
        return;

    const QString sink = activeSinkName();
    if (sink.isEmpty())
        return;

    m_monitorProc = new QProcess(this);
    connect(m_monitorProc, &QProcess::readyReadStandardOutput, this,
            &Backend::handleMonitorStdout);
    // Passive output sink monitor ONLY (`stream.capture.sink=true`).
    m_monitorProc->start(
        exe, {QStringLiteral("--record"), QStringLiteral("--target"), sink,
              QStringLiteral("--stream-properties"), QStringLiteral("stream.capture.sink=true"),
              QStringLiteral("--media-name"), QStringLiteral("omastudio-monitor"),
              QStringLiteral("--format"), QStringLiteral("f32"), QStringLiteral("--rate"),
              QStringLiteral("48000"), QStringLiteral("--channels"), QStringLiteral("2"),
              QStringLiteral("-")});
    m_meterDecayTimer.start();
}

void Backend::stopMonitorProcess(bool blockingCleanup) {
    m_meterDecayTimer.stop();
    if (m_monitorProc) {
        QProcess *proc = m_monitorProc;
        m_monitorProc = nullptr;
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
}

void Backend::handleMonitorStdout() {
    if (!m_monitorProc)
        return;
    const QByteArray chunk = m_monitorProc->readAllStandardOutput();
    const int frames = chunk.size() / 8;
    if (frames <= 0)
        return;

    float peakL = 0.0f;
    float peakR = 0.0f;
    const char *ptr = chunk.constData();
    for (int i = 0; i < frames; ++i) {
        float l = 0.0f;
        float r = 0.0f;
        std::memcpy(&l, ptr + i * 8, 4);
        std::memcpy(&r, ptr + i * 8 + 4, 4);
        if (std::isfinite(l))
            peakL = std::max(peakL, std::abs(l));
        if (std::isfinite(r))
            peakR = std::max(peakR, std::abs(r));
    }

    auto ampToMeter = [](double amp) {
        if (amp <= 1e-4)
            return 0.0;
        const double db = 20.0 * std::log10(amp);
        return std::clamp((db + 60.0) / 60.0, 0.0, 1.0);
    };

    const double nextL = std::max(ampToMeter(peakL), m_levelLeft * 0.84);
    const double nextR = std::max(ampToMeter(peakR), m_levelRight * 0.84);
    setPreviewLevels(nextL, nextR);
}

void Backend::loadUiPreferences() {
    QFile file(m_opt.configDir + QStringLiteral("/ui.json"));
    if (!file.open(QIODevice::ReadOnly))
        return;
    const QJsonObject obj = QJsonDocument::fromJson(file.readAll()).object();
    m_preferredPalette = std::clamp(obj.value(QStringLiteral("palette")).toInt(0), 0, 32);
    m_preferredVizMode = std::clamp(obj.value(QStringLiteral("vizMode")).toInt(0), 0, 5);
}

void Backend::saveUiPreferences() {
    QDir().mkpath(m_opt.configDir);
    QSaveFile file(m_opt.configDir + QStringLiteral("/ui.json"));
    if (!file.open(QIODevice::WriteOnly))
        return;
    QJsonObject obj;
    obj.insert(QStringLiteral("palette"), m_preferredPalette);
    obj.insert(QStringLiteral("vizMode"), m_preferredVizMode);
    file.write(QJsonDocument(obj).toJson(QJsonDocument::Compact));
    file.commit();
}

void Backend::setPreferredPalette(int index) {
    const int clamped = std::clamp(index, 0, 32);
    if (clamped == m_preferredPalette)
        return;
    m_preferredPalette = clamped;
    saveUiPreferences();
    emit preferencesChanged();
}

void Backend::setPreferredVizMode(int mode) {
    const int clamped = std::clamp(mode, 0, 5);
    if (clamped == m_preferredVizMode)
        return;
    m_preferredVizMode = clamped;
    saveUiPreferences();
    emit preferencesChanged();
}

QString Backend::diagnosticsText() const {
    QStringList lines;
    lines << QStringLiteral("Studio Audio (omastudio) Diagnostics");
    lines << QStringLiteral("Profile:      %1 (%2)").arg(activeProfileLabel(), m_activeProfile);
    lines << QStringLiteral("Active Sink:  %1 (node %2)").arg(activeSinkName()).arg(m_activeNodeId);
    lines << QStringLiteral("Volume:       %1% (%2 dB)%3")
                 .arg(m_speakerVolume)
                 .arg(QString::number(speakerVolumeDb(), 'f', 1))
                 .arg(m_speakerMuted ? QStringLiteral(" [MUTED]") : QString());
    lines << QStringLiteral("Engine:       %1").arg(engineVersion());
    lines << QStringLiteral("FIR Kernels:  %1").arg(firSummary());
    lines << QStringLiteral("Latency:      %1 ms").arg(QString::number(m_latencyMs, 'f', 1));
    lines << QStringLiteral("Pipeline:     %1 · Resample Q%2 · %3 · %4 Xruns")
                 .arg(m_sampleFormat)
                 .arg(m_resampleQuality)
                 .arg(m_rtIsolation)
                 .arg(m_xrunCount);
    lines << QStringLiteral("Amplifier:    %1").arg(m_driverVersion);
    lines << QStringLiteral("Crossover:    %1").arg(m_crossoverStatus);
    lines << QStringLiteral("SOF IPC4:     %1").arg(m_ipc4Status);
    lines << QStringLiteral("Thermal/Coil: %1").arg(m_coilTempText);
    lines << QStringLiteral("Studio DSP:   Bass %1% · Reach %2 Hz · Warmth %3% · Stage %4% · XTC %5% · Drive +%6 dB · Ceiling %7 dBFS · Guard %8")
                 .arg(static_cast<int>(std::lround(m_dsp.bassDepth * 100.0)))
                 .arg(static_cast<int>(std::lround(m_dsp.physicalBassHz)))
                 .arg(static_cast<int>(std::lround(m_dsp.warmthBody * 100.0)))
                 .arg(static_cast<int>(std::lround(m_dsp.stageDepth * 100.0)))
                 .arg(static_cast<int>(std::lround(m_dsp.spatialXtc * 100.0)))
                 .arg(QString::number(m_dsp.driveDb, 'f', 1))
                 .arg(QString::number(m_dsp.ceilingDbfs, 'f', 1))
                 .arg(m_dsp.excursionGuard ? QStringLiteral("ON") : QStringLiteral("OFF"));
    return lines.join(QLatin1Char('\n'));
}

void Backend::copyDiagnostics() {
    if (QClipboard *cb = QGuiApplication::clipboard()) {
        cb->setText(diagnosticsText());
        setStatus(tr("Copied diagnostics to clipboard"));
    }
}

QVariantMap Backend::statusSnapshot() const {
    QVariantMap dsp;
    dsp.insert(QStringLiteral("bassDepth"), m_dsp.bassDepth);
    dsp.insert(QStringLiteral("physicalBassHz"), m_dsp.physicalBassHz);
    dsp.insert(QStringLiteral("warmthBody"), m_dsp.warmthBody);
    dsp.insert(QStringLiteral("stageDepth"), m_dsp.stageDepth);
    dsp.insert(QStringLiteral("spatialXtc"), m_dsp.spatialXtc);
    dsp.insert(QStringLiteral("driveDb"), m_dsp.driveDb);
    dsp.insert(QStringLiteral("ceilingDbfs"), m_dsp.ceilingDbfs);
    dsp.insert(QStringLiteral("excursionGuard"), m_dsp.excursionGuard);

    QVariantMap hw;
    hw.insert(QStringLiteral("engineVersion"), engineVersion());
    hw.insert(QStringLiteral("firSummary"), firSummary());
    hw.insert(QStringLiteral("latencyMs"), m_latencyMs);
    hw.insert(QStringLiteral("sampleFormat"), m_sampleFormat);
    hw.insert(QStringLiteral("resampleQuality"), m_resampleQuality);
    hw.insert(QStringLiteral("rtIsolation"), m_rtIsolation);
    hw.insert(QStringLiteral("xrunCount"), m_xrunCount);
    hw.insert(QStringLiteral("driverVersion"), m_driverVersion);
    hw.insert(QStringLiteral("crossoverStatus"), m_crossoverStatus);
    hw.insert(QStringLiteral("ipc4Status"), m_ipc4Status);
    hw.insert(QStringLiteral("coilTempText"), m_coilTempText);

    QVariantMap root;
    root.insert(QStringLiteral("profile"), m_activeProfile);
    root.insert(QStringLiteral("profileLabel"), activeProfileLabel());
    root.insert(QStringLiteral("isStudioProfile"), isStudioProfile());
    root.insert(QStringLiteral("bypassed"), bypassed());
    root.insert(QStringLiteral("activeSink"), activeSinkName());
    root.insert(QStringLiteral("activeNodeId"), m_activeNodeId);
    root.insert(QStringLiteral("speakerVolume"), m_speakerVolume);
    root.insert(QStringLiteral("speakerVolumeDb"), speakerVolumeDb());
    root.insert(QStringLiteral("speakerMuted"), m_speakerMuted);
    root.insert(QStringLiteral("dsp"), dsp);
    root.insert(QStringLiteral("hardware"), hw);
    root.insert(QStringLiteral("appStreams"), m_appStreams);
    root.insert(QStringLiteral("presetsCount"), m_userPresets.size());
    return root;
}
