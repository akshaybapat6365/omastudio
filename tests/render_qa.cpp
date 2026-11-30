// Offscreen visual QA screenshot & performance benchmark harness for omastudio v2.0.0.
// Renders qrc:/Main.qml strictly under QT_QPA_PLATFORM=offscreen (with Mesa llvmpipe RHI
// OpenGL under isolated Xvfb) without ever opening a host window, playing audio, or
// capturing from any microphone.

#include <QCommandLineParser>
#include <QCoreApplication>
#include <QDir>
#include <QElapsedTimer>
#include <QEventLoop>
#include <QFile>
#include <QFileInfo>
#include <QGuiApplication>
#include <QImage>
#include <QMetaObject>
#include <QQmlApplicationEngine>
#include <QQmlContext>
#include <QQuick3D>
#include <QQuickStyle>
#include <QQuickWindow>
#include <QSurfaceFormat>
#include <QTemporaryDir>
#include <QTextStream>
#include <QTimer>
#include <QUrl>
#include <QtQml>

#include <algorithm>
#include <functional>

#include "audio_analyzer.h"
#include "backend.h"
#include "fir_curve.h"
#include "gpu_visualizer.h"
#include "sonic_mesh_geometry.h"
#include "theme.h"
#include "theme_catalog.h"
#include "translator.h"

namespace {

void pumpFrames(int ms = 140) {
    QEventLoop loop;
    QTimer::singleShot(ms, &loop, &QEventLoop::quit);
    loop.exec();
    QCoreApplication::processEvents(QEventLoop::AllEvents, 50);
}

void setWindowPropertyIfPresent(QQuickWindow *win, const QString &name, const QVariant &val) {
    if (win->metaObject()->indexOfProperty(name.toLatin1().constData()) >= 0 ||
        win->property(name.toLatin1().constData()).isValid()) {
        win->setProperty(name.toLatin1().constData(), val);
    }
}

qint64 readSelfStatusKb(const QByteArray &key) {
    QFile f(QStringLiteral("/proc/self/status"));
    if (!f.open(QIODevice::ReadOnly))
        return -1;
    const QList<QByteArray> lines = f.readAll().split('\n');
    for (const QByteArray &line : lines) {
        if (line.startsWith(key)) {
            const QList<QByteArray> parts = line.simplified().split(' ');
            if (parts.size() >= 2)
                return parts[1].toLongLong();
        }
    }
    return -1;
}

bool captureWindow(QQuickWindow *win, const QString &outPath, QSize *capturedSize = nullptr,
                   double *captureMsOut = nullptr) {
    // Warm-up render pass so RHI shaders, QQuick3D geometries, and MSAA resolve cleanly.
    win->requestUpdate();
    pumpFrames(160);
    (void)win->grabWindow();
    win->requestUpdate();
    pumpFrames(120);

    QElapsedTimer t;
    t.start();
    const QImage img = win->grabWindow();
    if (captureMsOut)
        *captureMsOut = static_cast<double>(t.nsecsElapsed()) / 1e6;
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
    const double stageVal = isSpatial ? 0.92 : 0.85;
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

struct Scenario {
    QString filename;
    QString themeId;
    QString lang = QStringLiteral("en");
    QString profile = QStringLiteral("studio-deep");
    int vizMode = 0;
    int activeTab = 0;
    bool appearanceVisible = false;
    int appearanceTab = 0;
    bool helpOverlay = false;
    bool samplePresets = true;
    double demoPhase = 0.62;
    std::function<void(ThemeCatalog &)> configureCatalog;
    bool runBenchmark = false;
};

struct BenchStats {
    int frames = 0;
    double minMs = 0.0;
    double avgMs = 0.0;
    double maxMs = 0.0;
    double cppAudioAndMeshUs = 0.0;
    qint64 rssKb = -1;
    qint64 hwmKb = -1;
};

bool renderScenario(const QString &outFile, const Scenario &sc, int width, int height,
                    QSize *capturedSize = nullptr, BenchStats *benchOut = nullptr) {
    QTemporaryDir tempDir;
    QDir(tempDir.path()).mkpath(QStringLiteral("state"));
    QDir(tempDir.path()).mkpath(QStringLiteral("config"));
    QDir(tempDir.path()).mkpath(QStringLiteral("theme_dir"));

    {
        QFile f(tempDir.filePath(QStringLiteral("state/speaker-profile")));
        if (f.open(QIODevice::WriteOnly))
            f.write((sc.profile + QLatin1Char('\n')).toUtf8());
    }

    const QString langFile = tempDir.filePath(QStringLiteral("language"));
    {
        QFile f(langFile);
        if (f.open(QIODevice::WriteOnly))
            f.write((sc.lang + QLatin1Char('\n')).toUtf8());
    }

    if (sc.samplePresets) {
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

    Translator translator(langFile, QStringLiteral(":/i18n"));
    QGuiApplication::installTranslator(&translator);

    Theme theme(tempDir.filePath(QStringLiteral("theme_dir")));

    ThemeCatalog::Options catOpts;
    catOpts.configDir = tempDir.filePath(QStringLiteral("config"));
    catOpts.omarchyCurrentDir = tempDir.filePath(QStringLiteral("theme_dir"));
    catOpts.debounceSave = false;
    ThemeCatalog themeCatalog(catOpts, &theme);

    if (!sc.themeId.isEmpty())
        themeCatalog.selectTheme(sc.themeId);
    if (sc.configureCatalog)
        sc.configureCatalog(themeCatalog);

    Backend::Options opts;
    opts.configDir = tempDir.filePath(QStringLiteral("config"));
    opts.stateDir = tempDir.filePath(QStringLiteral("state"));
    opts.runtimeDir = tempDir.filePath(QStringLiteral("runtime"));
    opts.enableLivePolling = false;
    opts.enableAutoMonitor = false;
    opts.runner = makeQaRunner(sc.profile, /*includeSampleApps=*/true);

    Backend backend(opts);
    backend.setPreferredVizMode(sc.vizMode);

    AudioAnalyzer analyzer(nullptr, /*forceOffscreen=*/true);
    analyzer.setSensitivity(themeCatalog.vizSensitivity());
    analyzer.setEcoMode(themeCatalog.ecoMode());
    analyzer.setDemoMode(true);
    analyzer.setDemoFrame(sc.demoPhase);
    backend.setPreviewLevels(analyzer.levelLeft(), analyzer.levelRight());

    QObject::connect(&themeCatalog, &ThemeCatalog::styleChanged, &analyzer,
                     [&themeCatalog, &analyzer] {
                         analyzer.setSensitivity(themeCatalog.vizSensitivity());
                         analyzer.setEcoMode(themeCatalog.ecoMode());
                     });

    QQmlApplicationEngine engine;
    QObject::connect(&translator, &Translator::changed, &engine, &QQmlEngine::retranslate);
    QObject::connect(&translator, &Translator::changed, &backend, &Backend::retranslate);
    engine.rootContext()->setContextProperty(QStringLiteral("translator"), &translator);
    engine.rootContext()->setContextProperty(QStringLiteral("theme"), &theme);
    engine.rootContext()->setContextProperty(QStringLiteral("themeCatalog"), &themeCatalog);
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

    if (width > 0)
        win->setWidth(width);
    if (height > 0)
        win->setHeight(height);
    win->show();
    pumpFrames(200);

    setWindowPropertyIfPresent(win, QStringLiteral("qaStaticRender"), true);
    setWindowPropertyIfPresent(win, QStringLiteral("qaStagePhase"), sc.demoPhase);
    setWindowPropertyIfPresent(win, QStringLiteral("vizMode"), sc.vizMode);
    setWindowPropertyIfPresent(win, QStringLiteral("activeTab"), sc.activeTab);
    setWindowPropertyIfPresent(win, QStringLiteral("appearanceTab"), sc.appearanceTab);
    setWindowPropertyIfPresent(win, QStringLiteral("appearanceVisible"), sc.appearanceVisible);
    setWindowPropertyIfPresent(win, QStringLiteral("helpVisible"), sc.helpOverlay);

    pumpFrames(200);
    if (sc.vizMode == 0) {
        QMetaObject::invokeMethod(win, "seed3dDemo");
        pumpFrames(140);
    }

    // Re-freeze exact deterministic analyzer frame before grab.
    analyzer.setDemoFrame(sc.demoPhase);
    backend.setPreviewLevels(analyzer.levelLeft(), analyzer.levelRight());

    const bool ok = captureWindow(win, outFile, capturedSize);

    if (ok && sc.runBenchmark && benchOut) {
        // 1. Measure pure C++ frame update cost (AudioAnalyzer + SonicMeshGeometry + GpuVisualizer).
        SonicMeshGeometry benchMesh;
        benchMesh.setAnalyzer(&analyzer);
        benchMesh.seedDemoHistory();
        GpuVisualizerItem benchGpu;
        benchGpu.setAnalyzer(&analyzer);

        QElapsedTimer cppTimer;
        cppTimer.start();
        constexpr int kCppIters = 100;
        for (int i = 0; i < kCppIters; ++i) {
            analyzer.setDemoFrame(sc.demoPhase + i * 0.016);
            benchMesh.pushFrame();
            (void)benchGpu.debugTextureSnapshot();
        }
        benchOut->cppAudioAndMeshUs =
            (static_cast<double>(cppTimer.nsecsElapsed()) / 1e3) / kCppIters;

        // 2. Measure 10 consecutive full-window offscreen RHI render frames.
        constexpr int kFrames = 10;
        QVector<double> times;
        times.reserve(kFrames);
        for (int i = 0; i < kFrames; ++i) {
            analyzer.setDemoFrame(sc.demoPhase + (i + 1) * 0.03);
            backend.setPreviewLevels(analyzer.levelLeft(), analyzer.levelRight());
            win->requestUpdate();
            QElapsedTimer ft;
            ft.start();
            const QImage frameImg = win->grabWindow();
            const double ms = static_cast<double>(ft.nsecsElapsed()) / 1e6;
            if (!frameImg.isNull())
                times.append(ms);
        }
        if (!times.isEmpty()) {
            double sum = 0.0;
            for (double v : times)
                sum += v;
            benchOut->frames = times.size();
            benchOut->minMs = *std::min_element(times.begin(), times.end());
            benchOut->maxMs = *std::max_element(times.begin(), times.end());
            benchOut->avgMs = sum / times.size();
        }
        benchOut->rssKb = readSelfStatusKb("VmRSS:");
        benchOut->hwmKb = readSelfStatusKb("VmHWM:");
    }

    win->close();
    pumpFrames(60);
    QGuiApplication::removeTranslator(&translator);
    return ok;
}

} // namespace

int main(int argc, char *argv[]) {
    qputenv("QT_QPA_PLATFORM", "offscreen");
    qunsetenv("QT_QPA_PLATFORMTHEME");

    QGuiApplication app(argc, argv);
    app.setApplicationName(QStringLiteral("omastudio-render-qa"));
    app.setApplicationVersion(QStringLiteral("2.0.0"));

    // CRITICAL for QtQuick3D ExtendedSceneEnvironment on OpenGL Core >=3.3 / Mesa llvmpipe.
    QSurfaceFormat::setDefaultFormat(QQuick3D::idealSurfaceFormat(4));
    QQuickStyle::setStyle(QStringLiteral("Material"));

    qmlRegisterType<FirCurveItem>("OmaStudio", 1, 0, "FirCurveItem");
    qmlRegisterType<GpuVisualizerItem>("OmaStudio", 1, 0, "GpuVisualizerItem");
    qmlRegisterType<SonicMeshGeometry>("OmaStudio", 1, 0, "SonicMeshGeometry");

    QCommandLineParser parser;
    parser.addHelpOption();
    QCommandLineOption outDirOpt(QStringLiteral("out-dir"),
                                 QStringLiteral("Directory for QA PNG renders"),
                                 QStringLiteral("dir"), QStringLiteral("qa-renders"));
    QCommandLineOption readmeOpt(QStringLiteral("readme-shot"),
                                 QStringLiteral("Output path for clean README 3D Terrain hero"),
                                 QStringLiteral("file"));
    QCommandLineOption readmeStageOpt(
        QStringLiteral("readme-stage-shot"),
        QStringLiteral("Output path for clean README 3D Stage hero"), QStringLiteral("file"));
    QCommandLineOption readmeStyleOpt(
        QStringLiteral("readme-style-shot"),
        QStringLiteral("Output path for clean README Appearance Studio hero"), QStringLiteral("file"));
    QCommandLineOption widthOpt(QStringLiteral("width"),
                                QStringLiteral("Override window width (0 = Main.qml default)"),
                                QStringLiteral("px"), QStringLiteral("0"));
    QCommandLineOption heightOpt(QStringLiteral("height"),
                                 QStringLiteral("Override window height (0 = Main.qml default)"),
                                 QStringLiteral("px"), QStringLiteral("0"));
    QCommandLineOption bonusOpt(QStringLiteral("include-bonus"),
                                QStringLiteral("Also render extra sub-tab verification PNGs"));
    parser.addOption(outDirOpt);
    parser.addOption(readmeOpt);
    parser.addOption(readmeStageOpt);
    parser.addOption(readmeStyleOpt);
    parser.addOption(widthOpt);
    parser.addOption(heightOpt);
    parser.addOption(bonusOpt);
    parser.process(app);

    const QString outDir = parser.value(outDirOpt);
    const int width = parser.value(widthOpt).toInt();
    const int height = parser.value(heightOpt).toInt();

    QVector<Scenario> shots;

    // 1. 3D Terrain Obsidian Aurora + Tuning pure-GPU knobs (+ 10-frame perf benchmark)
    {
        Scenario s;
        s.filename = QStringLiteral("01-3d-terrain-obsidian.png");
        s.themeId = QStringLiteral("obsidian-aurora");
        s.profile = QStringLiteral("studio-deep");
        s.vizMode = 0;
        s.activeTab = 0;
        s.demoPhase = 0.62;
        s.runBenchmark = true;
        shots.append(s);
    }

    // 2. 3D Stage Cobalt Mastering (Studio Spatial active)
    {
        Scenario s;
        s.filename = QStringLiteral("02-3d-stage-cobalt.png");
        s.themeId = QStringLiteral("cobalt-master");
        s.profile = QStringLiteral("studio-spatial");
        s.vizMode = 1;
        s.activeTab = 0;
        s.demoPhase = 0.36;
        shots.append(s);
    }

    // 3. Full Appearance Studio open on Palette & Harmony + live WCAG meter + GPU Aurora shader
    {
        Scenario s;
        s.filename = QStringLiteral("03-appearance-palette-harmony.png");
        s.themeId = QStringLiteral("obsidian-aurora");
        s.profile = QStringLiteral("studio-deep");
        s.vizMode = 2; // GPU Aurora shader
        s.activeTab = 3;
        s.appearanceVisible = true;
        s.appearanceTab = 0; // Palette & Harmony
        s.demoPhase = 0.58;
        shots.append(s);
    }

    // 4. Appearance Studio on Color Grading + GPU OLED Bars shader
    {
        Scenario s;
        s.filename = QStringLiteral("04-appearance-grading-surfaces.png");
        s.themeId = QStringLiteral("emerald-prism");
        s.profile = QStringLiteral("studio-deep");
        s.vizMode = 3; // GPU OLED Bars shader
        s.activeTab = 3;
        s.appearanceVisible = true;
        s.appearanceTab = 1; // Color Grading
        s.demoPhase = 0.54;
        s.configureCatalog = [](ThemeCatalog &cat) {
            cat.setGradeVibrance(18.0);
            cat.setGradeContrast(8.0);
            cat.setGradeTemperature(-8.0);
            cat.setVizBarDensity(48);
        };
        shots.append(s);
    }

    // 5. Crisp Light Mode (Arctic Studio) + Style console tab + GPU Aurora shader
    {
        Scenario s;
        s.filename = QStringLiteral("05-light-mode-arctic.png");
        s.themeId = QStringLiteral("arctic-studio");
        s.profile = QStringLiteral("studio-ref");
        s.vizMode = 2; // GPU Aurora shader in Light Mode
        s.activeTab = 3; // Style quick-access tab
        s.demoPhase = 0.48;
        shots.append(s);
    }

    // 6. 3D Holo Wireframe + Thermal Heat custom 3-stop viz gradient + Left-side panel layout
    {
        Scenario s;
        s.filename = QStringLiteral("06-3d-wireframe-thermal-left.png");
        s.themeId = QStringLiteral("obsidian-aurora");
        s.profile = QStringLiteral("studio-deep");
        s.vizMode = 0; // 3D Terrain
        s.activeTab = 0;
        s.demoPhase = 0.72;
        s.configureCatalog = [](ThemeCatalog &cat) {
            cat.setViz3dStyle(1);      // Holo Wireframe
            cat.setVizPaletteMode(2);  // Thermal Heat 3-stop gradient
            cat.setPanelPosition(1);   // Left-side inspector panel!
            cat.setBackdropMode(2);    // Tech Grid GPU backdrop
            cat.setViz3dElevation(32.0);
        };
        shots.append(s);
    }

    // 7. 32k L/R FIR + GPU Live RTA + Appearance Studio Blueprints tab
    {
        Scenario s;
        s.filename = QStringLiteral("07-fir-rta-blueprints.png");
        s.themeId = QStringLiteral("solar-velvet");
        s.profile = QStringLiteral("studio-deep");
        s.vizMode = 4; // 32k FIR + GPU Live RTA behind it
        s.activeTab = 2;
        s.appearanceVisible = true;
        s.appearanceTab = 4; // Blueprints
        s.demoPhase = 0.50;
        s.configureCatalog = [](ThemeCatalog &cat) {
            cat.selectTheme(QStringLiteral("obsidian-aurora"));
            cat.saveBlueprint(QStringLiteral("Mastering Obsidian"));
            cat.selectTheme(QStringLiteral("arctic-studio"));
            cat.saveBlueprint(QStringLiteral("Daylight Reference"));
            cat.selectTheme(QStringLiteral("solar-velvet"));
            cat.setVizPaletteMode(4); // Cyber Neon
            cat.saveBlueprint(QStringLiteral("Velvet Cyber"));
            cat.setVizPaletteMode(0);
        };
        shots.append(s);
    }

    // 8. Full Danish (da) i18n check + GPU Phosphor Vectorscope + Amber Studio
    {
        Scenario s;
        s.filename = QStringLiteral("08-danish-i18n-v2.png");
        s.themeId = QStringLiteral("amber-studio");
        s.lang = QStringLiteral("da");
        s.profile = QStringLiteral("studio-deep");
        s.vizMode = 5; // GPU Phosphor Vectorscope
        s.activeTab = 0; // Tuning knobs in Danish
        s.demoPhase = 0.78;
        shots.append(s);
    }

    if (parser.isSet(bonusOpt)) {
        // Bonus A: Surfaces & Layout sub-tab + Spotlight backdrop
        {
            Scenario s;
            s.filename = QStringLiteral("bonus-09-surfaces-layout.png");
            s.themeId = QStringLiteral("tokyo-night");
            s.vizMode = 3;
            s.appearanceVisible = true;
            s.appearanceTab = 2; // Surfaces & Layout
            s.demoPhase = 0.54;
            s.configureCatalog = [](ThemeCatalog &cat) { cat.setBackdropMode(1); };
            shots.append(s);
        }
        // Bonus B: 3D & Visuals sub-tab
        {
            Scenario s;
            s.filename = QStringLiteral("bonus-10-3d-visuals-tab.png");
            s.themeId = QStringLiteral("catppuccin-mocha");
            s.vizMode = 0;
            s.appearanceVisible = true;
            s.appearanceTab = 3; // 3D & Visuals
            s.demoPhase = 0.60;
            s.configureCatalog = [](ThemeCatalog &cat) { cat.setViz3dStyle(2); };
            shots.append(s);
        }
        // Bonus C: Danish Appearance Studio check + Apps tab
        {
            Scenario s;
            s.filename = QStringLiteral("bonus-11-danish-appearance.png");
            s.themeId = QStringLiteral("obsidian-aurora");
            s.lang = QStringLiteral("da");
            s.vizMode = 5;
            s.activeTab = 1; // Apps
            s.appearanceVisible = true;
            s.appearanceTab = 0;
            s.demoPhase = 0.78;
            shots.append(s);
        }
    }

    QTextStream out(stdout);
    QTextStream err(stderr);
    BenchStats bench;
    for (const auto &s : shots) {
        const QString path = outDir + QLatin1Char('/') + s.filename;
        QSize sz;
        if (!renderScenario(path, s, width, height, &sz, s.runBenchmark ? &bench : nullptr)) {
            err << "FAILED to render " << path << '\n';
            return 1;
        }
        out << "Rendered " << path << " (" << sz.width() << 'x' << sz.height() << ")\n";
    }

    if (bench.frames > 0) {
        out << QStringLiteral(
                   "BENCHMARK: frames=%1 min_ms=%2 avg_ms=%3 max_ms=%4 cpp_update_us=%5 rss_mb=%6 hwm_mb=%7\n")
                   .arg(bench.frames)
                   .arg(bench.minMs, 0, 'f', 2)
                   .arg(bench.avgMs, 0, 'f', 2)
                   .arg(bench.maxMs, 0, 'f', 2)
                   .arg(bench.cppAudioAndMeshUs, 0, 'f', 1)
                   .arg(bench.rssKb / 1024.0, 0, 'f', 1)
                   .arg(bench.hwmKb / 1024.0, 0, 'f', 1);
    }

    if (parser.isSet(readmeOpt)) {
        const QString p = parser.value(readmeOpt);
        QSize sz;
        if (!renderScenario(p, shots[0], width, height, &sz)) {
            err << "FAILED to render README hero " << p << '\n';
            return 1;
        }
        out << "Rendered " << p << " (" << sz.width() << 'x' << sz.height() << ")\n";
    }

    if (parser.isSet(readmeStageOpt)) {
        const QString p = parser.value(readmeStageOpt);
        QSize sz;
        if (!renderScenario(p, shots[1], width, height, &sz)) {
            err << "FAILED to render README stage " << p << '\n';
            return 1;
        }
        out << "Rendered " << p << " (" << sz.width() << 'x' << sz.height() << ")\n";
    }

    if (parser.isSet(readmeStyleOpt)) {
        const QString p = parser.value(readmeStyleOpt);
        QSize sz;
        if (!renderScenario(p, shots[2], width, height, &sz)) {
            err << "FAILED to render README style " << p << '\n';
            return 1;
        }
        out << "Rendered " << p << " (" << sz.width() << 'x' << sz.height() << ")\n";
    }

    return 0;
}
