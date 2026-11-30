// Offscreen visual QA screenshot harness for omastudio ("Studio Audio").
// Renders qrc:/Main.qml strictly under QT_QPA_PLATFORM=offscreen without ever
// opening a host window, playing audio, or capturing from any microphone.

#include <QCommandLineParser>
#include <QCoreApplication>
#include <QDir>
#include <QEventLoop>
#include <QFile>
#include <QFileInfo>
#include <QGuiApplication>
#include <QImage>
#include <QKeyEvent>
#include <QQmlApplicationEngine>
#include <QQmlContext>
#include <QQuickStyle>
#include <QQuickWindow>
#include <QTemporaryDir>
#include <QTextStream>
#include <QTimer>
#include <QUrl>
#include <QtQml>

#include "audio_analyzer.h"
#include "backend.h"
#include "fir_curve.h"
#include "soundstage_item.h"
#include "spectrum_item.h"
#include "theme.h"
#include "translator.h"

namespace {

void pumpFrames(int ms = 140) {
    QEventLoop loop;
    QTimer::singleShot(ms, &loop, &QEventLoop::quit);
    loop.exec();
    QCoreApplication::processEvents(QEventLoop::AllEvents, 50);
}

void setWindowPropertyIfPresent(QQuickWindow *win, const QStringList &names, const QVariant &val) {
    for (const QString &name : names) {
        if (win->metaObject()->indexOfProperty(name.toLatin1().constData()) >= 0 ||
            win->property(name.toLatin1().constData()).isValid()) {
            win->setProperty(name.toLatin1().constData(), val);
            return;
        }
    }
}

void sendKey(QQuickWindow *win, Qt::Key key, const QString &text = {},
             Qt::KeyboardModifiers mods = Qt::NoModifier) {
    QKeyEvent press(QEvent::KeyPress, key, mods, text);
    QKeyEvent release(QEvent::KeyRelease, key, mods, text);
    QCoreApplication::sendEvent(win, &press);
    QCoreApplication::sendEvent(win, &release);
    pumpFrames(90);
}

bool captureWindow(QQuickWindow *win, const QString &outPath, QSize *capturedSize = nullptr) {
    win->requestUpdate();
    pumpFrames(180);
    const QImage img = win->grabWindow();
    if (img.isNull())
        return false;
    if (capturedSize)
        *capturedSize = img.size();
    QDir().mkpath(QFileInfo(outPath).absolutePath());
    return img.save(outPath, "PNG");
}

Backend::SyncRunner makeQaRunner(const QString &profile, bool includeSampleApps) {
    const bool isSpatial = (profile == QLatin1String("studio-spatial"));
    const double xtcVal = isSpatial ? 0.78 : 0.28;
    const double stageVal = isSpatial ? 0.85 : 0.85;
    return [profile, includeSampleApps, xtcVal, stageVal](const QString &prog,
                                                          const QStringList &args) -> Backend::CommandResult {
        if (prog == QLatin1String("speaker-profile")) {
            if (args.value(0) == QLatin1String("current"))
                return {0, profile + QLatin1Char('\n'), {}, true};
            return {0, QStringLiteral("loaded: %1\n").arg(args.value(0)), {}, true};
        }
        if (prog == QLatin1String("omarchy-audio-output-sink")) {
            return {0,
                    QStringLiteral(
                        "alsa_output.pci-0000_00_1f.3-platform-sof_sdw.HiFi__Speaker__sink\n"),
                    {},
                    true};
        }
        if (prog == QLatin1String("pactl")) {
            if (args.value(0) == QLatin1String("get-sink-volume")) {
                return {0,
                        QStringLiteral(
                            "Volume: front-left: 36045 /  58% / -14.20 dB,   front-right: 36045 /  58% / -14.20 dB\n"),
                        {},
                        true};
            }
            if (args.value(0) == QLatin1String("get-sink-mute"))
                return {0, QStringLiteral("Mute: no\n"), {}, true};
            if (args.contains(QStringLiteral("sink-inputs"))) {
                if (!includeSampleApps)
                    return {0, QStringLiteral("[]"), {}, true};
                return {0,
                        QString::fromUtf8(R"json([
                          {
                            "index": 101,
                            "mute": false,
                            "volume": { "front-left": { "value": 58982, "value_percent": "90%" } },
                            "properties": {
                              "application.name": "Music Player",
                              "media.name": "Reference Master (48 kHz)",
                              "application.process.binary": "music-player",
                              "node.name": "music-player"
                            }
                          },
                          {
                            "index": 102,
                            "mute": false,
                            "volume": { "front-left": { "value": 52428, "value_percent": "80%" } },
                            "properties": {
                              "application.name": "Browser",
                              "media.name": "Acoustic Session",
                              "application.process.binary": "browser",
                              "node.name": "browser"
                            }
                          }
                        ])json"),
                        {},
                        true};
            }
            return {0, {}, {}, true};
        }
        if (prog == QLatin1String("pw-dump")) {
            const QString sinkNode = args.value(0);
            return {0,
                    QString::fromUtf8(R"json([
                      {
                        "id": 142,
                        "info": {
                          "props": {
                            "node.name": "%1",
                            "resample.quality": 14
                          },
                          "params": {
                            "Props": [
                              {
                                "params": [
                                  "studio:Bass Depth", 1.0,
                                  "studio:Physical Bass Hz", 82.0,
                                  "studio:Warmth Body", 1.0,
                                  "studio:Stage Depth", %2,
                                  "studio:Spatial XTC", %3,
                                  "studio:Drive (dB)", 7.0,
                                  "studio:Ceiling (dBFS)", -0.8,
                                  "studio:Excursion Guard", 1.0,
                                  "studio:latency", 688.0
                                ]
                              }
                            ]
                          }
                        }
                      }
                    ])json")
                        .arg(sinkNode)
                        .arg(stageVal, 0, 'f', 2)
                        .arg(xtcVal, 0, 'f', 2),
                    {},
                    true};
        }
        if (prog == QLatin1String("dkms")) {
            return {0,
                    QStringLiteral(
                        "snd-soc-rt1316-sdw/7.2.15.3, 7.2.15-4-omarchy, x86_64: installed\n"),
                    {},
                    true};
        }
        if (prog == QLatin1String("modinfo"))
            return {0, QStringLiteral("9CF148F403509A262941F79\n"), {}, true};
        if (prog == QLatin1String("amixer")) {
            if (args.join(QLatin1Char(' ')).contains(QLatin1String("Switch")))
                return {0, QStringLiteral("  : values=on\n"), {}, true};
            return {0,
                    QStringLiteral(
                        "  ; Item #0 'Stock Dell'\n"
                        "  ; Item #1 'Precision 48kHz LR4'\n"
                        "  : values=1\n"),
                    {},
                    true};
        }
        return {0, {}, {}, true};
    };
}

bool renderScenario(const QString &outFile, const QString &themeDir, const QString &languageCode,
                    const QString &profileId, int paletteIdx, int vizMode, int tabIdx,
                    bool helpOverlay, bool samplePresets, double demoPhase, int width, int height,
                    QSize *capturedSize = nullptr) {
    QTemporaryDir tempDir;
    QDir(tempDir.path()).mkpath(QStringLiteral("state"));
    {
        QFile f(tempDir.filePath(QStringLiteral("state/speaker-profile")));
        if (f.open(QIODevice::WriteOnly))
            f.write((profileId + QLatin1Char('\n')).toUtf8());
    }

    // Write clean temp language file for Translator.
    const QString langFile = tempDir.filePath(QStringLiteral("language"));
    {
        QFile f(langFile);
        if (f.open(QIODevice::WriteOnly))
            f.write((languageCode + QLatin1Char('\n')).toUtf8());
    }

    Translator translator(langFile, QStringLiteral(":/i18n"));
    QGuiApplication::installTranslator(&translator);

    Theme theme(themeDir);

    Backend::Options opts;
    opts.configDir = tempDir.filePath(QStringLiteral("config"));
    opts.stateDir = tempDir.filePath(QStringLiteral("state"));
    opts.runtimeDir = tempDir.filePath(QStringLiteral("runtime"));
    opts.enableLivePolling = false;
    opts.enableAutoMonitor = false;
    opts.runner = makeQaRunner(profileId, /*includeSampleApps=*/true);

    if (samplePresets) {
        QDir(tempDir.path()).mkpath(QStringLiteral("config"));
        QFile pf(tempDir.filePath(QStringLiteral("config/presets.json")));
        if (pf.open(QIODevice::WriteOnly)) {
            pf.write(R"json([
  {
    "name": "Late Night Studio",
    "profile": "studio-deep",
    "bassDepth": 0.90,
    "physicalBassHz": 88.0,
    "warmthBody": 0.95,
    "stageDepth": 0.65,
    "spatialXtc": 0.20,
    "driveDb": 5.5,
    "ceilingDbfs": -1.2,
    "excursionGuard": true
  },
  {
    "name": "Cinema Wide",
    "profile": "studio-spatial",
    "bassDepth": 1.20,
    "physicalBassHz": 78.0,
    "warmthBody": 1.05,
    "stageDepth": 1.05,
    "spatialXtc": 0.78,
    "driveDb": 7.5,
    "ceilingDbfs": -0.8,
    "excursionGuard": true
  }
])json");
        }
    }

    Backend backend(opts);
    backend.setPreferredPalette(paletteIdx);
    backend.setPreferredVizMode(vizMode);

    AudioAnalyzer analyzer(nullptr, /*forceOffscreen=*/true);
    analyzer.setDemoMode(true);
    analyzer.setDemoFrame(demoPhase);
    backend.setPreviewLevels(analyzer.levelLeft(), analyzer.levelRight());

    QQmlApplicationEngine engine;
    QObject::connect(&translator, &Translator::changed, &engine, &QQmlEngine::retranslate);
    QObject::connect(&translator, &Translator::changed, &backend, &Backend::retranslate);
    engine.rootContext()->setContextProperty(QStringLiteral("translator"), &translator);
    engine.rootContext()->setContextProperty(QStringLiteral("theme"), &theme);
    engine.rootContext()->setContextProperty(QStringLiteral("backend"), &backend);
    engine.rootContext()->setContextProperty(QStringLiteral("analyzer"), &analyzer);

    engine.load(QUrl(QStringLiteral("qrc:/Main.qml")));
    if (engine.rootObjects().isEmpty()) {
        QGuiApplication::removeTranslator(&translator);
        return false;
    }

    auto *win = qobject_cast<QQuickWindow *>(engine.rootObjects().first());
    if (!win) {
        QGuiApplication::removeTranslator(&translator);
        return false;
    }

    // Honor Main.qml's native default size (1200x800) unless explicitly overridden.
    if (width > 0)
        win->setWidth(width);
    if (height > 0)
        win->setHeight(height);
    win->show();
    pumpFrames(180);

    // Sync QML view state cleanly via supported root properties if present.
    setWindowPropertyIfPresent(win, {QStringLiteral("qaStaticRender")}, true);
    setWindowPropertyIfPresent(win, {QStringLiteral("qaStagePhase")}, demoPhase);
    setWindowPropertyIfPresent(win, {QStringLiteral("vizMode"), QStringLiteral("activeView"),
                                     QStringLiteral("activeVizMode")},
                               vizMode);
    setWindowPropertyIfPresent(win, {QStringLiteral("paletteIndex")}, paletteIdx);
    setWindowPropertyIfPresent(win, {QStringLiteral("activeTab"), QStringLiteral("currentTab"),
                                     QStringLiteral("rightTabIndex"), QStringLiteral("tabIndex")},
                               tabIdx);
    if (helpOverlay) {
        if (win->property("helpVisible").isValid()) {
            win->setProperty("helpVisible", true);
            pumpFrames(140);
        } else {
            sendKey(win, Qt::Key_Question, QStringLiteral("?"));
        }
    }

    // Re-freeze exact deterministic analyzer frame before grab.
    analyzer.setDemoFrame(demoPhase);
    backend.setPreviewLevels(analyzer.levelLeft(), analyzer.levelRight());

    const bool ok = captureWindow(win, outFile, capturedSize);
    win->close();
    QGuiApplication::removeTranslator(&translator);
    return ok;
}

} // namespace

int main(int argc, char *argv[]) {
    qputenv("QT_QPA_PLATFORM", "offscreen");
    qunsetenv("QT_QPA_PLATFORMTHEME");

    QGuiApplication app(argc, argv);
    app.setApplicationName(QStringLiteral("omastudio-render-qa"));
    QQuickStyle::setStyle(QStringLiteral("Material"));

    qmlRegisterType<FirCurveItem>("OmaStudio", 1, 0, "FirCurveItem");
    qmlRegisterType<SpectrumItem>("OmaStudio", 1, 0, "SpectrumItem");
    qmlRegisterType<SoundstageItem>("OmaStudio", 1, 0, "SoundstageItem");

    QCommandLineParser parser;
    parser.addHelpOption();
    QCommandLineOption outDirOpt(QStringLiteral("out-dir"),
                                 QStringLiteral("Directory for QA PNG renders"),
                                 QStringLiteral("dir"), QStringLiteral("qa-renders"));
    QCommandLineOption readmeOpt(QStringLiteral("readme-shot"),
                                 QStringLiteral("Optional output path for clean README hero screenshot"),
                                 QStringLiteral("file"));
    QCommandLineOption readmeStageOpt(
        QStringLiteral("readme-stage-shot"),
        QStringLiteral("Optional output path for clean README 3D Stage screenshot"),
        QStringLiteral("file"));
    QCommandLineOption widthOpt(QStringLiteral("width"),
                                QStringLiteral("Override window width (0 = Main.qml default)"),
                                QStringLiteral("px"), QStringLiteral("0"));
    QCommandLineOption heightOpt(QStringLiteral("height"),
                                 QStringLiteral("Override window height (0 = Main.qml default)"),
                                 QStringLiteral("px"), QStringLiteral("0"));
    parser.addOption(outDirOpt);
    parser.addOption(readmeOpt);
    parser.addOption(readmeStageOpt);
    parser.addOption(widthOpt);
    parser.addOption(heightOpt);
    parser.process(app);

    const QString outDir = parser.value(outDirOpt);
    const int width = parser.value(widthOpt).toInt();
    const int height = parser.value(heightOpt).toInt();
    const QString liveThemeDir = QDir::homePath() + QStringLiteral("/.local/state/omarchy/current");

    QTemporaryDir emptyThemeDir; // Triggers Omarchy default #FFD60A fallback theme.

    struct Shot {
        QString filename;
        QString themeDir;
        QString lang;
        QString profile;
        int palette;
        int vizMode;
        int tab;
        bool help;
        bool presets;
        double phase;
    };

    const QVector<Shot> shots = {
        // 1. Live Aether theme + volumetric Aurora + Tuning knobs + unified status strip
        {QStringLiteral("01-aurora-omarchy-live.png"), liveThemeDir, QStringLiteral("en"),
         QStringLiteral("studio-deep"), 0, 0, 0, false, false, 0.62},
        // 2. Real 32k L/R FIR + translucent live RTA + LR4 2.3 kHz badge + Presets & System (Solar Velvet)
        {QStringLiteral("02-fir-live-rta-presets.png"), liveThemeDir, QStringLiteral("en"),
         QStringLiteral("studio-deep"), 4, 2, 2, false, true, 0.48},
        // 3. Default #FFD60A Omarchy accent + frosted glass ? Shortcuts modal
        {QStringLiteral("03-help-overlay-default.png"), emptyThemeDir.path(), QStringLiteral("en"),
         QStringLiteral("studio-deep"), 0, 0, 0, true, false, 0.58},
        // 4. Full Danish (da) i18n verification across live UI
        {QStringLiteral("04-danish-i18n.png"), liveThemeDir, QStringLiteral("da"),
         QStringLiteral("studio-deep"), 0, 0, 0, false, false, 0.62},
        // 5. Sculptural 2.5D XPS 17 Soundstage in Obsidian Aurora (Studio Spatial active)
        {QStringLiteral("05-soundstage-obsidian-aurora.png"), liveThemeDir, QStringLiteral("en"),
         QStringLiteral("studio-spatial"), 1, 3, 0, false, false, 0.36},
        // 6. Luminous phosphor Vectorscope in Amber Studio + Apps tab
        {QStringLiteral("06-vectorscope-amber-studio.png"), liveThemeDir, QStringLiteral("en"),
         QStringLiteral("studio-deep"), 2, 4, 1, false, false, 0.78},
        // 7. 64-band segmented OLED Spectrum Bars in Emerald Prism
        {QStringLiteral("07-bars-emerald-prism.png"), liveThemeDir, QStringLiteral("en"),
         QStringLiteral("studio-deep"), 3, 1, 0, false, false, 0.54},
    };

    QTextStream out(stdout);
    QTextStream err(stderr);
    for (const auto &s : shots) {
        const QString path = outDir + QLatin1Char('/') + s.filename;
        QSize sz;
        if (!renderScenario(path, s.themeDir, s.lang, s.profile, s.palette, s.vizMode, s.tab,
                            s.help, s.presets, s.phase, width, height, &sz)) {
            err << "FAILED to render " << path << '\n';
            return 1;
        }
        out << "Rendered " << path << " (" << sz.width() << 'x' << sz.height() << ")\n";
    }

    if (parser.isSet(readmeOpt)) {
        const QString readmePath = parser.value(readmeOpt);
        QSize sz;
        if (!renderScenario(readmePath, emptyThemeDir.path(), QStringLiteral("en"),
                            QStringLiteral("studio-deep"), 1, 0, 0, false, true, 0.62, width,
                            height, &sz)) {
            err << "FAILED to render README screenshot " << readmePath << '\n';
            return 1;
        }
        out << "Rendered " << readmePath << " (" << sz.width() << 'x' << sz.height() << ")\n";
    }

    if (parser.isSet(readmeStageOpt)) {
        const QString stagePath = parser.value(readmeStageOpt);
        QSize sz;
        if (!renderScenario(stagePath, emptyThemeDir.path(), QStringLiteral("en"),
                            QStringLiteral("studio-spatial"), 1, 3, 0, false, true, 0.36, width,
                            height, &sz)) {
            err << "FAILED to render README stage screenshot " << stagePath << '\n';
            return 1;
        }
        out << "Rendered " << stagePath << " (" << sz.width() << 'x' << sz.height() << ")\n";
    }

    return 0;
}
