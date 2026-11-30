// omastudio v2.0.0 — Zero-Lag Native GPU Studio Audio Console (QtQuick3D + Qt 6 RHI Shaders),
// real-time 32,768-tap FIR visualization, In-App Appearance Engine, and 60 fps audio spectrum.

#include <QGuiApplication>
#include <QIcon>
#include <QQmlApplicationEngine>
#include <QQmlContext>
#include <QQuick3D>
#include <QQuickStyle>
#include <QSurfaceFormat>
#include <QUrl>
#include <QtQml>

#include "audio_analyzer.h"
#include "backend.h"
#include "cli.h"
#include "fir_curve.h"
#include "gpu_visualizer.h"
#include "sonic_mesh_geometry.h"
#include "theme.h"
#include "theme_catalog.h"
#include "translator.h"

int main(int argc, char *argv[]) {
    QStringList rawArgs;
    rawArgs.reserve(argc);
    for (int i = 0; i < argc; ++i)
        rawArgs.append(QString::fromLocal8Bit(argv[i]));

    // Headless CLI subcommands run offscreen without touching the display server.
    if (Cli::isCliInvocation(rawArgs)) {
        qputenv("QT_QPA_PLATFORM", "offscreen");
        qunsetenv("QT_QPA_PLATFORMTHEME");
        QGuiApplication cliApp(argc, argv);
        cliApp.setApplicationName(QStringLiteral("omastudio"));
        cliApp.setApplicationVersion(QStringLiteral("2.0.0"));
        return Cli::run(rawArgs);
    }

    QGuiApplication app(argc, argv);
    app.setApplicationName(QStringLiteral("omastudio"));
    app.setApplicationDisplayName(QStringLiteral("Studio Audio"));
    app.setApplicationVersion(QStringLiteral("2.0.0"));

    // Request QtQuick3D's ideal OpenGL Core >=3.3 / MSAA surface format AFTER
    // QGuiApplication construction and BEFORE QQmlApplicationEngine loads View3D.
    QSurfaceFormat::setDefaultFormat(QQuick3D::idealSurfaceFormat(4));

    // Matches the window to omastudio.desktop so Wayland (app_id) and the
    // Omarchy launcher bind the installed icon cleanly.
    app.setDesktopFileName(QStringLiteral("omastudio"));
    app.setWindowIcon(QIcon::fromTheme(QStringLiteral("omastudio")));

    QQuickStyle::setStyle(QStringLiteral("Material"));

    qmlRegisterType<FirCurveItem>("OmaStudio", 1, 0, "FirCurveItem");
    qmlRegisterType<GpuVisualizerItem>("OmaStudio", 1, 0, "GpuVisualizerItem");
    qmlRegisterType<SonicMeshGeometry>("OmaStudio", 1, 0, "SonicMeshGeometry");

    // Installed before QML loads so every qsTr() binding re-evaluates live when
    // the user changes the Omarchy language.
    Translator translator;
    app.installTranslator(&translator);

    Theme theme;
    ThemeCatalog themeCatalog(&theme);
    Backend backend;
    AudioAnalyzer analyzer;

    analyzer.setTargetSink(backend.activeSinkName());
    analyzer.setSensitivity(themeCatalog.vizSensitivity());
    analyzer.setEcoMode(themeCatalog.ecoMode());
    if (!AudioAnalyzer::isOffscreenPlatform())
        analyzer.setMonitoringEnabled(true);

    QObject::connect(&themeCatalog, &ThemeCatalog::styleChanged, &analyzer,
                     [&themeCatalog, &analyzer] {
                         analyzer.setSensitivity(themeCatalog.vizSensitivity());
                         analyzer.setEcoMode(themeCatalog.ecoMode());
                     });

    QObject::connect(&app, &QGuiApplication::applicationStateChanged, &backend,
                     [&backend, &theme](Qt::ApplicationState state) {
                         const bool active = (state == Qt::ApplicationActive);
                         backend.setWindowActive(active);
                         theme.setWindowActive(active);
                     });

    QObject::connect(&backend, &Backend::profileChanged, &analyzer,
                     [&backend, &analyzer] { analyzer.setTargetSink(backend.activeSinkName()); });
    QObject::connect(&analyzer, &AudioAnalyzer::frameUpdated, &backend, [&backend, &analyzer] {
        backend.setPreviewLevels(analyzer.levelLeft(), analyzer.levelRight());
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
    if (engine.rootObjects().isEmpty())
        return 1;

    return app.exec();
}
