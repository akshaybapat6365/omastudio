#include "cli.h"

#include "backend.h"

#include <QJsonDocument>
#include <QJsonObject>
#include <QProcess>
#include <QTextStream>
#include <cstdio>
#include <memory>

namespace Cli {

namespace {

void emitOut(const QString &text, QString *capture) {
    if (capture) {
        capture->append(text);
        if (!text.endsWith(QLatin1Char('\n')))
            capture->append(QLatin1Char('\n'));
        return;
    }
    QTextStream out(stdout);
    out << text;
    if (!text.endsWith(QLatin1Char('\n')))
        out << '\n';
}

void emitErr(const QString &text, QString *capture) {
    if (capture) {
        capture->append(text);
        if (!text.endsWith(QLatin1Char('\n')))
            capture->append(QLatin1Char('\n'));
        return;
    }
    QTextStream err(stderr);
    err << text;
    if (!text.endsWith(QLatin1Char('\n')))
        err << '\n';
}

// Headless CLI-only synchronous process runner (never used by the GUI event loop).
Backend::SyncRunner makeHeadlessSyncRunner() {
    return [](const QString &program, const QStringList &args) -> Backend::CommandResult {
        const QString exe = Backend::findExecutable(program);
        if (exe.isEmpty())
            return {-1, {}, QStringLiteral("Executable not found: %1").arg(program), false};

        QProcess proc;
        proc.start(exe, args);
        if (!proc.waitForStarted(2000)) {
            return {-1, {},
                    QStringLiteral("Failed to start %1: %2").arg(program, proc.errorString()),
                    false};
        }
        if (!proc.waitForFinished(8000)) {
            proc.kill();
            proc.waitForFinished(500);
            return {-1, {}, QStringLiteral("Timed out running %1").arg(program), true};
        }
        return {proc.exitCode(), QString::fromUtf8(proc.readAllStandardOutput()),
                QString::fromUtf8(proc.readAllStandardError()), true};
    };
}

QString usageText() {
    return QStringLiteral(
        "Usage:\n"
        "  omastudio [open]                       Launch the Studio Audio GUI\n"
        "  omastudio status [--json]              Print live profile, DSP, and hardware status\n"
        "  omastudio profile <id> [--json]        Switch active speaker profile\n"
        "  omastudio set <key> <value> [--json]   Update a live Studio DSP parameter or volume\n"
        "  omastudio --version | --help           Show version or usage\n\n"
        "Keys for `set`:\n"
        "  bass-depth (0.0..1.5), physical-bass-hz (65..180), warmth-body (0.0..1.5),\n"
        "  stage-depth (0.0..1.5), spatial-xtc (0.0..1.0), drive-db (0.0..12.0),\n"
        "  ceiling-dbfs (-9.0..-0.3), excursion-guard (0|1), volume (0..100), mute (0|1)");
}

QString jsonText(const QVariantMap &map) {
    return QString::fromUtf8(
        QJsonDocument(QJsonObject::fromVariantMap(map)).toJson(QJsonDocument::Indented));
}

} // namespace

bool isCliInvocation(const QStringList &args) {
    if (args.size() <= 1)
        return false;
    const QString cmd = args.at(1);
    return cmd != QLatin1String("open");
}

int run(const QStringList &args, Backend *injectedBackend, QString *stdoutCapture,
        QString *stderrCapture) {
    if (!isCliInvocation(args))
        return -1;

    bool asJson = false;
    QStringList positional;
    for (int i = 1; i < args.size(); ++i) {
        const QString &a = args.at(i);
        if (a == QLatin1String("--json"))
            asJson = true;
        else
            positional.append(a);
    }

    if (positional.isEmpty())
        return -1;

    const QString cmd = positional.at(0);
    if (cmd == QLatin1String("-h") || cmd == QLatin1String("--help") ||
        cmd == QLatin1String("help")) {
        emitOut(usageText(), stdoutCapture);
        return 0;
    }
    if (cmd == QLatin1String("-v") || cmd == QLatin1String("--version") ||
        cmd == QLatin1String("version")) {
        emitOut(QStringLiteral("omastudio 2.0.0"), stdoutCapture);
        return 0;
    }

    std::unique_ptr<Backend> owned;
    Backend *backend = injectedBackend;
    if (!backend) {
        Backend::Options opts;
        opts.enableLivePolling = false;
        opts.enableAutoMonitor = false;
        opts.runner = makeHeadlessSyncRunner();
        owned = std::make_unique<Backend>(opts);
        backend = owned.get();
    }

    if (cmd == QLatin1String("status")) {
        if (asJson) {
            emitOut(jsonText(backend->statusSnapshot()), stdoutCapture);
        } else {
            emitOut(backend->diagnosticsText(), stdoutCapture);
        }
        return 0;
    }

    if (cmd == QLatin1String("profile")) {
        if (positional.size() < 2) {
            emitErr(QStringLiteral("error: missing profile id"), stderrCapture);
            return 1;
        }
        const QString id = positional.at(1);
        QString err;
        if (!backend->switchProfileSync(id, &err)) {
            emitErr(QStringLiteral("error: %1").arg(err), stderrCapture);
            return 1;
        }
        if (asJson) {
            emitOut(jsonText(backend->statusSnapshot()), stdoutCapture);
        } else {
            emitOut(QStringLiteral("active profile: %1 (%2)")
                        .arg(backend->activeProfile(), backend->activeProfileLabel()),
                    stdoutCapture);
        }
        return 0;
    }

    if (cmd == QLatin1String("set")) {
        if (positional.size() < 3) {
            emitErr(QStringLiteral("error: usage: omastudio set <key> <value> [--json]"),
                    stderrCapture);
            return 1;
        }
        const QString key = positional.at(1);
        const QString rawVal = positional.at(2);

        bool ok = false;
        double num = 0.0;
        if (rawVal.compare(QLatin1String("true"), Qt::CaseInsensitive) == 0 ||
            rawVal.compare(QLatin1String("on"), Qt::CaseInsensitive) == 0) {
            num = 1.0;
            ok = true;
        } else if (rawVal.compare(QLatin1String("false"), Qt::CaseInsensitive) == 0 ||
                   rawVal.compare(QLatin1String("off"), Qt::CaseInsensitive) == 0) {
            num = 0.0;
            ok = true;
        } else {
            num = rawVal.toDouble(&ok);
        }
        if (!ok) {
            emitErr(QStringLiteral("error: invalid numeric/boolean value '%1'").arg(rawVal),
                    stderrCapture);
            return 1;
        }

        QString err;
        bool applied = false;
        const QString lowerKey = key.trimmed().toLower();
        if (lowerKey == QLatin1String("volume") || lowerKey == QLatin1String("speaker-volume")) {
            applied = backend->setSpeakerVolumeSync(static_cast<int>(num), &err);
        } else if (lowerKey == QLatin1String("mute") || lowerKey == QLatin1String("speaker-mute")) {
            applied = backend->setSpeakerMuteSync(num >= 0.5, &err);
        } else {
            applied = backend->setParameter(key, num, true, &err);
        }

        if (!applied) {
            emitErr(QStringLiteral("error: %1").arg(err), stderrCapture);
            return 1;
        }

        if (asJson) {
            emitOut(jsonText(backend->statusSnapshot()), stdoutCapture);
        } else {
            emitOut(QStringLiteral("set %1 = %2").arg(key, rawVal), stdoutCapture);
        }
        return 0;
    }

    emitErr(QStringLiteral("error: unknown subcommand '%1'").arg(cmd), stderrCapture);
    emitErr(usageText(), stderrCapture);
    return 1;
}

} // namespace Cli
