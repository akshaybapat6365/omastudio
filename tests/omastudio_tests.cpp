#include <QDir>
#include <QElapsedTimer>
#include <QFile>
#include <QFileInfo>
#include <QImage>
#include <QJsonDocument>
#include <QJsonObject>
#include <QPainter>
#include <QTemporaryDir>
#include <QtTest>
#include <cmath>
#include <cstring>

#include "audio_analyzer.h"
#include "backend.h"
#include "cli.h"
#include "fir_curve.h"
#include "gpu_visualizer.h"
#include "sonic_mesh_geometry.h"
#include "theme.h"
#include "theme_catalog.h"
#include "translator.h"

class OmaStudioTests : public QObject {
    Q_OBJECT

private slots:
    void themeFallsBack();
    void themeReadsSystemColorsToml();
    void themeFollowsHyprlandRounding();
    void translatorFollowsLanguageAndPlurals();
    void firCurveSyntheticRadix2Fft();
    void firCurveLoadsReal32768TapKernelAndModulates();
    void backendLivePortsClampingUndoPresetsMixerAndTelemetry();
    void backendAsyncNonBlockingGuiRefresh();
    void cliStatusProfileAndSetJson();
    void analyzerZeroCopySensitivityEcoAndGpuItems();
    void themeCatalogPalettesHarmonyGradingWcagBlueprintsAndUndo();
    void firCurveZeroRepaintsDuringLiveAudioFrames();
    void danishI18nCompletenessAndUndoCap();
};

namespace {

void writeBytes(const QString &path, const QByteArray &data) {
    QDir().mkpath(QFileInfo(path).absolutePath());
    QFile f(path);
    QVERIFY(f.open(QIODevice::WriteOnly));
    QCOMPARE(f.write(data), data.size());
}

// Writes a valid stereo IEEE float32 WAV for deterministic radix-2 FFT testing.
void writeStereoFloatWav(const QString &path, const QVector<float> &left,
                         const QVector<float> &right, quint32 sampleRate = 48000) {
    QCOMPARE(left.size(), right.size());
    const quint32 frames = static_cast<quint32>(left.size());
    const quint32 dataSize = frames * 2 * 4;
    const quint32 riffSize = 4 + (8 + 16) + (8 + dataSize);

    QByteArray wav;
    wav.reserve(static_cast<int>(riffSize + 8));
    auto appendU16 = [&](quint16 v) {
        const char b[2] = {static_cast<char>(v & 0xFF), static_cast<char>((v >> 8) & 0xFF)};
        wav.append(b, 2);
    };
    auto appendU32 = [&](quint32 v) {
        const char b[4] = {static_cast<char>(v & 0xFF), static_cast<char>((v >> 8) & 0xFF),
                           static_cast<char>((v >> 16) & 0xFF),
                           static_cast<char>((v >> 24) & 0xFF)};
        wav.append(b, 4);
    };

    wav.append("RIFF", 4);
    appendU32(riffSize);
    wav.append("WAVE", 4);
    wav.append("fmt ", 4);
    appendU32(16);
    appendU16(3); // IEEE float
    appendU16(2); // stereo
    appendU32(sampleRate);
    appendU32(sampleRate * 8);
    appendU16(8);
    appendU16(32);
    wav.append("data", 4);
    appendU32(dataSize);
    for (int i = 0; i < left.size(); ++i) {
        char buf[8];
        std::memcpy(buf, &left[i], 4);
        std::memcpy(buf + 4, &right[i], 4);
        wav.append(buf, 8);
    }
    writeBytes(path, wav);
}

struct MockCommandLog {
    QStringList calls;
    QString currentProfile = QStringLiteral("studio-deep");
    QString stateFilePath;
    int speakerVol = 55;
    bool speakerMuted = false;

    Backend::SyncRunner makeRunner() {
        return [this](const QString &prog, const QStringList &args) -> Backend::CommandResult {
            calls.append(prog + QLatin1Char(' ') + args.join(QLatin1Char(' ')));

            if (prog == QLatin1String("speaker-profile")) {
                if (args.size() == 1 && args[0] == QLatin1String("current"))
                    return {0, currentProfile + QLatin1Char('\n'), {}, true};
                if (args.size() == 1 && Backend::isValidProfileId(args[0])) {
                    currentProfile = args[0];
                    if (!stateFilePath.isEmpty()) {
                        QFile f(stateFilePath);
                        if (f.open(QIODevice::WriteOnly | QIODevice::Truncate))
                            f.write(currentProfile.toUtf8());
                    }
                    return {0, QStringLiteral("loaded: %1\n").arg(args[0]), {}, true};
                }
                return {1, {}, QStringLiteral("unknown profile"), true};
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
                                "Volume: front-left: 36045 /  %1% / -15.60 dB,   front-right: 36045 /  %1% / -15.60 dB\n")
                                .arg(speakerVol),
                            {},
                            true};
                }
                if (args.value(0) == QLatin1String("get-sink-mute")) {
                    return {0, QStringLiteral("Mute: %1\n").arg(speakerMuted ? "yes" : "no"), {},
                            true};
                }
                if (args.value(0) == QLatin1String("set-sink-volume")) {
                    QString pctStr = args.value(2);
                    pctStr.remove(QLatin1Char('%'));
                    speakerVol = pctStr.toInt();
                    return {0, {}, {}, true};
                }
                if (args.value(0) == QLatin1String("set-sink-mute")) {
                    speakerMuted = (args.value(2) == QLatin1String("1"));
                    return {0, {}, {}, true};
                }
                if (args.contains(QStringLiteral("sink-inputs"))) {
                    const QString json = QString::fromUtf8(R"json([
                      {
                        "index": 41,
                        "mute": false,
                        "volume": { "front-left": { "value": 85197, "value_percent": "130%" } },
                        "properties": {
                          "application.name": "Firefox",
                          "media.name": "Studio Track",
                          "application.process.binary": "firefox",
                          "node.name": "Firefox"
                        }
                      },
                      {
                        "index": 42,
                        "mute": false,
                        "volume": { "front-left": { "value": 65536, "value_percent": "100%" } },
                        "properties": {
                          "application.name": "PipeWire",
                          "node.name": "omarchy_speaker_studio_output",
                          "node.dont-move": "true"
                        }
                      },
                      {
                        "index": 43,
                        "mute": false,
                        "volume": { "front-left": { "value": 65536, "value_percent": "100%" } },
                        "properties": {
                          "application.name": "EasyEffects",
                          "node.name": "easyeffects_out"
                        }
                      }
                    ])json");
                    return {0, json, {}, true};
                }
                return {0, {}, {}, true};
            }

            if (prog == QLatin1String("pw-dump")) {
                const QString sinkNode = args.value(0);
                const QString json = QString::fromUtf8(R"json([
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
                              "studio:Bass Depth", 1.05,
                              "studio:Physical Bass Hz", 84.0,
                              "studio:Warmth Body", 0.95,
                              "studio:Stage Depth", 0.80,
                              "studio:Spatial XTC", 0.30,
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
                                         .arg(sinkNode);
                return {0, json, {}, true};
            }

            if (prog == QLatin1String("pw-cli"))
                return {0, {}, {}, true};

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
};

} // namespace

void OmaStudioTests::themeFallsBack() {
    QTemporaryDir dir;
    Theme theme(dir.path());
    QCOMPARE(theme.accent(), QStringLiteral("#FFD60A"));
    QCOMPARE(theme.accentForeground(), QStringLiteral("black"));
    QCOMPARE(theme.background(), QStringLiteral("#0d0b0a"));
    QCOMPARE(theme.surface(), QStringLiteral("#171412"));
    QCOMPARE(theme.surfaceElevated(), QStringLiteral("#221d1a"));
    QCOMPARE(theme.border(), QStringLiteral("#322a26"));
    QCOMPARE(theme.foreground(), QStringLiteral("#e9ebd7"));
    QCOMPARE(theme.muted(), QStringLiteral("#8b837e"));
    QCOMPARE(theme.green(), QStringLiteral("#7ea84c"));
    QCOMPARE(theme.yellow(), QStringLiteral("#c9a638"));
    QCOMPARE(theme.red(), QStringLiteral("#c95a3c"));
    QCOMPARE(theme.radius(), 0);
}

void OmaStudioTests::themeReadsSystemColorsToml() {
    QTemporaryDir dir;
    writeBytes(dir.filePath(QStringLiteral("theme/colors.toml")),
               "accent = \"#c96734\"\n"
               "background = \"#080201\"\n"
               "lighter_background = \"#211b1a\"\n"
               "foreground = \"#e5e7d0\"\n"
               "muted = \"#69625f\"\n"
               "green = \"#a69a00\"\n"
               "yellow = \"#a9aa00\"\n"
               "red = \"#c2612e\"\n");

    Theme theme(dir.path());
    QCOMPARE(theme.accent(), QStringLiteral("#c96734"));
    QCOMPARE(theme.accentForeground(), QStringLiteral("black"));
    QCOMPARE(theme.background(), QStringLiteral("#080201"));
    QCOMPARE(theme.surfaceElevated(), QStringLiteral("#211b1a"));
    QVERIFY(theme.surface() != theme.background());
    QVERIFY(theme.border() != theme.surfaceElevated());
    QCOMPARE(theme.foreground(), QStringLiteral("#e5e7d0"));
    QCOMPARE(theme.muted(), QStringLiteral("#69625f"));
    QCOMPARE(theme.green(), QStringLiteral("#a69a00"));
    QCOMPARE(theme.yellow(), QStringLiteral("#a9aa00"));
    QCOMPARE(theme.red(), QStringLiteral("#c2612e"));
}

void OmaStudioTests::themeFollowsHyprlandRounding() {
    QTemporaryDir dir;
    const QString response = dir.filePath(QStringLiteral("response.json"));
    const QString command = dir.filePath(QStringLiteral("hyprctl"));
    writeBytes(command, "#!/bin/sh\ncat '" + response.toUtf8() + "'\n");
    QVERIFY(QFile::setPermissions(command,
                                  QFile::ReadOwner | QFile::WriteOwner | QFile::ExeOwner));
    writeBytes(response, "{\"int\":0}");

    Theme theme(dir.path(), nullptr, command);
    QCOMPARE(theme.radius(), 0);
    writeBytes(response, "{\"int\":8}");
    QTRY_COMPARE(theme.radius(), 8);

    // Pausing window activity must never crash or block.
    theme.setWindowActive(false);
    theme.setWindowActive(true);
}

void OmaStudioTests::translatorFollowsLanguageAndPlurals() {
    QTemporaryDir dir;
    writeBytes(dir.filePath(QStringLiteral("language")), "pt-BR\n");
    writeBytes(dir.filePath(QStringLiteral("en.json")),
               R"({"%n apps": {"one": "%n app", "other": "%n apps"}})");
    writeBytes(dir.filePath(QStringLiteral("pt.json")),
               R"({"Save": "Guardar", "Reset": "Repor"})");
    writeBytes(dir.filePath(QStringLiteral("pt-BR.json")), R"({"Save": "Salvar"})");
    writeBytes(dir.filePath(QStringLiteral("da.json")),
               R"({"Save": "Gem", "%n apps": {"one": "%n app", "other": "%n apps"}})");

    Translator translator(dir.filePath(QStringLiteral("language")), dir.path());
    QCOMPARE(translator.language(), QStringLiteral("pt-BR"));
    QCOMPARE(translator.translate("Main", "Save"), QStringLiteral("Salvar"));
    QCOMPARE(translator.translate("Main", "Reset"), QStringLiteral("Repor"));
    QVERIFY(translator.translate("Main", "Untranslated").isNull());

    translator.setLanguageOverride(QStringLiteral("da"));
    QCOMPARE(translator.language(), QStringLiteral("da"));
    QCOMPARE(translator.translate("Main", "Save"), QStringLiteral("Gem"));
    QCOMPARE(translator.translate("Main", "%n apps", nullptr, 1), QStringLiteral("%n app"));
    QCOMPARE(translator.translate("Main", "%n apps", nullptr, 3), QStringLiteral("%n apps"));
    QCOMPARE(Translator::pluralCategory(QStringLiteral("ar"), 11), QStringLiteral("many"));
    QCOMPARE(Translator::pluralCategory(QStringLiteral("ja"), 1), QStringLiteral("other"));
}

void OmaStudioTests::firCurveSyntheticRadix2Fft() {
    QTemporaryDir dir;
    QVector<float> left(4096, 0.0f);
    QVector<float> right(4096, 0.0f);
    left[16] = 1.0f;  // 0.00 dB flat magnitude
    right[16] = 0.5f; // -6.02 dB flat magnitude
    const QString wavPath = dir.filePath(QStringLiteral("xps17-studio-deep.wav"));
    writeStereoFloatWav(wavPath, left, right, 48000);

    const auto spec = FirCurveItem::loadWavSpectrum(wavPath);
    QVERIFY(spec.valid);
    QCOMPARE(spec.taps, 4096);
    QCOMPARE(spec.sampleRate, 48000);
    QVERIFY(spec.freqsHz.size() >= 200);

    for (int i = 0; i < spec.leftDb.size(); ++i) {
        QVERIFY2(std::abs(spec.leftDb[i] - 0.0) < 0.05,
                 qPrintable(QStringLiteral("leftDb[%1]=%2").arg(i).arg(spec.leftDb[i])));
        QVERIFY2(std::abs(spec.rightDb[i] - (-6.0206)) < 0.05,
                 qPrintable(QStringLiteral("rightDb[%1]=%2").arg(i).arg(spec.rightDb[i])));
    }
}

void OmaStudioTests::firCurveLoadsReal32768TapKernelAndModulates() {
    const QString realKernelDir =
        QDir::homePath() + QStringLiteral("/.local/share/xps17-studio-audio/kernels");
    const QString deepWav = realKernelDir + QStringLiteral("/xps17-studio-deep.wav");
    QVERIFY2(QFileInfo::exists(deepWav), "Deployed 32,768-tap kernel must exist");

    FirCurveItem item;
    item.setWidth(640);
    item.setHeight(260);
    item.setKernelsDir(realKernelDir);
    item.setProfileId(QStringLiteral("studio-deep"));

    QVERIFY(item.kernelLoaded());
    QCOMPARE(item.kernelTaps(), 32768);

    const QVariantMap base80 = item.sampleAtFrequency(80.0);
    const QVariantMap base415 = item.sampleAtFrequency(415.0);
    QVERIFY(std::isfinite(base80.value(QStringLiteral("leftDb")).toDouble()));
    QVERIFY(std::isfinite(base415.value(QStringLiteral("rightDb")).toDouble()));

    // Increasing bassDepth must raise 80 Hz magnitude visibly.
    item.setBassDepth(1.5);
    const QVariantMap boosted80 = item.sampleAtFrequency(80.0);
    QVERIFY(boosted80.value(QStringLiteral("leftDb")).toDouble() >
            base80.value(QStringLiteral("leftDb")).toDouble() + 1.5);

    // Raising physicalBassHz cutoff must attenuate 60 Hz relative to 82 Hz default.
    const double before60 = item.sampleAtFrequency(60.0).value(QStringLiteral("leftDb")).toDouble();
    item.setPhysicalBassHz(160.0);
    const double after60 = item.sampleAtFrequency(60.0).value(QStringLiteral("leftDb")).toDouble();
    QVERIFY(after60 < before60 - 6.0);

    // Bypass flattens active response to 0 dB.
    item.setBypassed(true);
    QCOMPARE(item.sampleAtFrequency(415.0).value(QStringLiteral("leftDb")).toDouble(), 0.0);
    item.setBypassed(false);

    // Hover computes frequency & dB strings and paint executes cleanly.
    item.setHoverActive(true);
    item.setHoverX(320.0);
    QVERIFY(!item.hoverFreqText().isEmpty());
    QVERIFY(!item.hoverDbText().isEmpty());

    QImage img(640, 260, QImage::Format_ARGB32_Premultiplied);
    img.fill(Qt::black);
    QPainter painter(&img);
    item.paint(&painter);
    painter.end();
    QVERIFY(!img.isNull());
}

void OmaStudioTests::backendLivePortsClampingUndoPresetsMixerAndTelemetry() {
    QTemporaryDir dir;
    writeBytes(dir.filePath(QStringLiteral("state/speaker-profile")), "studio-deep\n");
    writeBytes(dir.filePath(QStringLiteral("sysfs/srcversion")), "6B1D5DCE07931F20A0763FD\n");
    writeBytes(dir.filePath(QStringLiteral("sof_ipc_type")), "-1\n");
    writeBytes(dir.filePath(QStringLiteral("ipc4.conf")), "options snd_sof ipc_type=1\n");
    writeBytes(dir.filePath(QStringLiteral("runtime/xps17-amp-telemetry.json")),
               R"({"max_coil_temp_c": 37.6, "xrun_count": 0})");

    MockCommandLog mock;
    mock.stateFilePath = dir.filePath(QStringLiteral("state/speaker-profile"));
    Backend::Options opts;
    opts.configDir = dir.filePath(QStringLiteral("config"));
    opts.stateDir = dir.filePath(QStringLiteral("state"));
    opts.runtimeDir = dir.filePath(QStringLiteral("runtime"));
    opts.sysfsModuleDir = dir.filePath(QStringLiteral("sysfs"));
    opts.sofIpcTypePath = dir.filePath(QStringLiteral("sof_ipc_type"));
    opts.ipc4ModprobePath = dir.filePath(QStringLiteral("ipc4.conf"));
    opts.enableLivePolling = false;
    opts.enableAutoMonitor = false;
    opts.runner = mock.makeRunner();

    Backend backend(opts);

    // Live PipeWire node & latency parsed.
    QCOMPARE(backend.activeProfile(), QStringLiteral("studio-deep"));
    QCOMPARE(backend.activeNodeId(), 142);
    QCOMPARE(backend.latencyMs(), 14.3);
    QCOMPARE(backend.resampleQuality(), 14);
    QCOMPARE(backend.bassDepth(), 1.05);
    QCOMPARE(backend.physicalBassHz(), 84.0);
    QCOMPARE(backend.speakerVolume(), 55);
    QCOMPARE(backend.speakerMuted(), false);

    // 6-mode preferredVizMode persistence (0..5).
    backend.setPreferredVizMode(5);
    QCOMPARE(backend.preferredVizMode(), 5);
    backend.setPreferredVizMode(99);
    QCOMPARE(backend.preferredVizMode(), 5);

    // Hardware telemetry parsed cleanly.
    QVERIFY(backend.driverVersion().contains(QStringLiteral("7.2.15.2")));
    QVERIFY(backend.driverVersion().contains(QStringLiteral("7.2.15.3")));
    QCOMPARE(backend.crossoverStatus(), QStringLiteral("On · Precision 48kHz LR4"));
    QCOMPARE(backend.ipc4Status(), QStringLiteral("Staged for next reboot"));
    QCOMPARE(backend.coilTempText(), QStringLiteral("37.6 °C · Safe"));

    // Exact LADSPA clamping + pw-cli set-param format.
    mock.calls.clear();
    backend.setBassDepth(9.9);
    QCOMPARE(backend.bassDepth(), 1.5);
    backend.setPhysicalBassHz(20.0);
    QCOMPARE(backend.physicalBassHz(), 65.0);
    backend.setWarmthBody(-1.0);
    QCOMPARE(backend.warmthBody(), 0.0);
    backend.setStageDepth(5.0);
    QCOMPARE(backend.stageDepth(), 1.5);
    backend.setSpatialXtc(2.0);
    QCOMPARE(backend.spatialXtc(), 1.0);
    backend.setDriveDb(25.0);
    QCOMPARE(backend.driveDb(), 12.0);
    backend.setCeilingDbfs(0.0);
    QCOMPARE(backend.ceilingDbfs(), -0.3);
    backend.setExcursionGuard(false);
    QCOMPARE(backend.excursionGuard(), false);

    QVERIFY(mock.calls.contains(
        QStringLiteral("pw-cli set-param 142 Props { params = [ \"studio:Bass Depth\" 1.5 ] }")));
    QVERIFY(mock.calls.contains(
        QStringLiteral("pw-cli set-param 142 Props { params = [ \"studio:Ceiling (dBFS)\" -0.3 ] }")));
    QVERIFY(mock.calls.contains(
        QStringLiteral("pw-cli set-param 142 Props { params = [ \"studio:Excursion Guard\" 0 ] }")));

    // Undo / Redo / Reset.
    QVERIFY(backend.canUndo());
    backend.undo();
    QCOMPARE(backend.excursionGuard(), true);
    QVERIFY(backend.canRedo());
    backend.redo();
    QCOMPARE(backend.excursionGuard(), false);

    backend.resetToProfileDefaults();
    QCOMPARE(backend.bassDepth(), 1.0);
    QCOMPARE(backend.physicalBassHz(), 82.0);
    QCOMPARE(backend.excursionGuard(), true);

    // Atomic presets save / reload / delete.
    backend.setBassDepth(1.35);
    backend.setSpatialXtc(0.65);
    QVERIFY(backend.saveUserPreset(QStringLiteral("Late Night Cinema")));
    QCOMPARE(backend.userPresets().size(), 1);
    QVERIFY(QFileInfo::exists(opts.configDir + QStringLiteral("/presets.json")));

    backend.resetToProfileDefaults();
    QCOMPARE(backend.bassDepth(), 1.0);
    QVERIFY(backend.loadUserPreset(QStringLiteral("Late Night Cinema")));
    QCOMPARE(backend.bassDepth(), 1.35);
    QCOMPARE(backend.spatialXtc(), 0.65);

    Backend reloaded(opts);
    QCOMPARE(reloaded.userPresets().size(), 1);
    QCOMPARE(reloaded.preferredVizMode(), 5);
    QVERIFY(backend.deleteUserPreset(QStringLiteral("Late Night Cinema")));
    QCOMPARE(backend.userPresets().size(), 0);

    // Per-app mixer filters internal streams & strictly caps at 100%.
    QCOMPARE(backend.appStreams().size(), 1);
    const QVariantMap ff = backend.appStreams().first().toMap();
    QCOMPARE(ff.value(QStringLiteral("appName")).toString(), QStringLiteral("Firefox"));
    QCOMPARE(ff.value(QStringLiteral("volumePct")).toInt(), 100);
    mock.calls.clear();
    backend.setAppVolume(41, 140);
    QVERIFY(mock.calls.contains(QStringLiteral("pactl set-sink-input-volume 41 100%")));

    // Profile switch + A/B bypass toggle.
    backend.switchProfile(QStringLiteral("studio-spatial"));
    QCOMPARE(backend.activeProfile(), QStringLiteral("studio-spatial"));
    backend.toggleBypass();
    QCOMPARE(backend.activeProfile(), QStringLiteral("off"));
    QVERIFY(backend.bypassed());
    backend.toggleBypass();
    QCOMPARE(backend.activeProfile(), QStringLiteral("studio-spatial"));
    QVERIFY(!backend.bypassed());
}

void OmaStudioTests::backendAsyncNonBlockingGuiRefresh() {
    QTemporaryDir dir;
    writeBytes(dir.filePath(QStringLiteral("state/speaker-profile")), "studio-deep\n");
    writeBytes(dir.filePath(QStringLiteral("sof_ipc_type")), "1\n");
    writeBytes(dir.filePath(QStringLiteral("runtime/xps17-amp-telemetry.json")),
               R"({"max_coil_temp_c": 34.2, "xrun_count": 0})");

    Backend::Options opts;
    opts.configDir = dir.filePath(QStringLiteral("config"));
    opts.stateDir = dir.filePath(QStringLiteral("state"));
    opts.runtimeDir = dir.filePath(QStringLiteral("runtime"));
    opts.sysfsModuleDir = dir.filePath(QStringLiteral("sysfs"));
    opts.sofIpcTypePath = dir.filePath(QStringLiteral("sof_ipc_type"));
    opts.ipc4ModprobePath = dir.filePath(QStringLiteral("ipc4.conf"));
    opts.enableLivePolling = true;
    opts.enableAutoMonitor = false;
    // No mock runner -> exercises real live non-blocking async GUI paths!

    QElapsedTimer t;
    t.start();
    Backend backend(opts);
    const qint64 initMs = t.elapsed();
    QVERIFY2(initMs < 150, qPrintable(QStringLiteral("Async GUI Backend init stalled for %1 ms").arg(initMs)));

    QCOMPARE(backend.activeProfile(), QStringLiteral("studio-deep"));
    QCOMPARE(backend.ipc4Status(), QStringLiteral("Active · 20 Hz Fence"));
    QCOMPARE(backend.coilTempText(), QStringLiteral("34.2 °C · Safe"));

    // Pausing & resuming window activity never stalls.
    backend.setWindowActive(false);
    backend.setWindowActive(true);
    QCoreApplication::processEvents(QEventLoop::AllEvents, 40);
}

void OmaStudioTests::cliStatusProfileAndSetJson() {
    QTemporaryDir dir;
    writeBytes(dir.filePath(QStringLiteral("state/speaker-profile")), "studio-deep\n");

    MockCommandLog mock;
    mock.stateFilePath = dir.filePath(QStringLiteral("state/speaker-profile"));
    Backend::Options opts;
    opts.configDir = dir.filePath(QStringLiteral("config"));
    opts.stateDir = dir.filePath(QStringLiteral("state"));
    opts.runtimeDir = dir.filePath(QStringLiteral("runtime"));
    opts.enableLivePolling = false;
    opts.enableAutoMonitor = false;
    opts.runner = mock.makeRunner();
    Backend backend(opts);

    QString out, err;
    const int rcVer = Cli::run({QStringLiteral("omastudio"), QStringLiteral("--version")},
                               &backend, &out, &err);
    QCOMPARE(rcVer, 0);
    QCOMPARE(out.trimmed(), QStringLiteral("omastudio 2.0.0"));

    out.clear();
    err.clear();
    const int rcStatus =
        Cli::run({QStringLiteral("omastudio"), QStringLiteral("status"), QStringLiteral("--json")},
                 &backend, &out, &err);
    QCOMPARE(rcStatus, 0);
    QVERIFY(err.isEmpty());
    const QJsonObject obj = QJsonDocument::fromJson(out.toUtf8()).object();
    QCOMPARE(obj.value(QStringLiteral("profile")).toString(), QStringLiteral("studio-deep"));
    QCOMPARE(obj.value(QStringLiteral("hardware")).toObject().value(QStringLiteral("latencyMs")).toDouble(),
             14.3);

    out.clear();
    err.clear();
    const int rcProfile = Cli::run({QStringLiteral("omastudio"), QStringLiteral("profile"),
                                    QStringLiteral("studio-ref"), QStringLiteral("--json")},
                                   &backend, &out, &err);
    QCOMPARE(rcProfile, 0);
    QCOMPARE(backend.activeProfile(), QStringLiteral("studio-ref"));

    out.clear();
    err.clear();
    const int rcSet = Cli::run({QStringLiteral("omastudio"), QStringLiteral("set"),
                                QStringLiteral("bass-depth"), QStringLiteral("1.25"),
                                QStringLiteral("--json")},
                               &backend, &out, &err);
    QCOMPARE(rcSet, 0);
    QCOMPARE(backend.bassDepth(), 1.25);

    out.clear();
    err.clear();
    const int rcBad = Cli::run({QStringLiteral("omastudio"), QStringLiteral("set"),
                                QStringLiteral("nonexistent-knob"), QStringLiteral("1.0")},
                               &backend, &out, &err);
    QCOMPARE(rcBad, 1);
    QVERIFY(!err.isEmpty());
}

void OmaStudioTests::analyzerZeroCopySensitivityEcoAndGpuItems() {
    QVERIFY(AudioAnalyzer::isSafeSinkTarget(QStringLiteral("omarchy_speaker_studio")));
    QVERIFY(!AudioAnalyzer::isSafeSinkTarget(
        QStringLiteral("alsa_input.pci-0000_00_1f.3-platform-sof_sdw.HiFi__Mic1__source")));
    QVERIFY(!AudioAnalyzer::isSafeSinkTarget(QStringLiteral("")));

    AudioAnalyzer analyzer(nullptr, /*forceOffscreen=*/true);
    analyzer.setTargetSink(QStringLiteral("omarchy_speaker_studio"));
    analyzer.setMonitoringEnabled(true);
    QVERIFY(!analyzer.monitoring()); // Strictly disabled in offscreen mode!

    const uint64_t serial0 = analyzer.frameSerial();
    analyzer.setDemoFrame(0.42);
    QVERIFY(analyzer.frameSerial() > serial0);

    // Direct zero-copy std::array getters AND lazy QVariantList getters agree.
    QCOMPARE(static_cast<int>(analyzer.bands().size()), AudioAnalyzer::kBandCount);
    QCOMPARE(static_cast<int>(analyzer.leftBands().size()), AudioAnalyzer::kBandCount);
    QCOMPARE(static_cast<int>(analyzer.rightBands().size()), AudioAnalyzer::kBandCount);
    QCOMPARE(static_cast<int>(analyzer.peakCaps().size()), AudioAnalyzer::kBandCount);
    QCOMPARE(static_cast<int>(analyzer.lissajousPoints().size()), AudioAnalyzer::kLissajousCount);
    QCOMPARE(analyzer.bandsVariant().size(), AudioAnalyzer::kBandCount);
    QCOMPARE(analyzer.lissajousPointsVariant().size(), AudioAnalyzer::kLissajousCount);
    QVERIFY(analyzer.bassEnergy() > 0.0);

    // Sensitivity clamping & live scaling.
    const float baseBand10 = analyzer.leftBands()[10];
    analyzer.setSensitivity(1.8);
    QCOMPARE(analyzer.sensitivity(), 1.8);
    analyzer.setDemoFrame(0.42);
    QVERIFY(analyzer.leftBands()[10] >= baseBand10);
    analyzer.setSensitivity(9.9);
    QCOMPARE(analyzer.sensitivity(), 2.0);
    analyzer.setSensitivity(0.1);
    QCOMPARE(analyzer.sensitivity(), 0.5);
    analyzer.setSensitivity(1.0);

    // Eco mode & window visibility pause cleanly.
    analyzer.setEcoMode(true);
    QCOMPARE(analyzer.ecoMode(), true);
    analyzer.setWindowVisible(false);
    QCOMPARE(analyzer.windowVisible(), false);
    QCOMPARE(analyzer.measuredFps(), 0.0);
    analyzer.setWindowVisible(true);
    QCOMPARE(analyzer.windowVisible(), true);

    // GpuVisualizerItem packs tiny 64x4 RGBA8888 texture directly from AudioAnalyzer.
    analyzer.setDemoFrame(0.75);
    GpuVisualizerItem gpuViz;
    gpuViz.setAnalyzer(&analyzer);
    const QImage tex = gpuViz.debugTextureSnapshot();
    QCOMPARE(tex.width(), GpuVisualizerItem::kTexWidth);
    QCOMPARE(tex.height(), GpuVisualizerItem::kTexHeight);
    QVERIFY(gpuViz.hasSignal());

    // SonicMeshGeometry builds real 3D terrain & ripple meshes with zero crashes.
    SonicMeshGeometry mesh;
    QCOMPARE(mesh.columns(), 64);
    QCOMPARE(mesh.rows(), 36);
    QCOMPARE(mesh.vertexCount(), 64 * 36);
    QCOMPARE(mesh.triangleCount(), 63 * 35 * 2);
    mesh.setAnalyzer(&analyzer);
    mesh.seedDemoHistory();
    mesh.pushFrame();
    mesh.setMeshStyle(SonicMeshGeometry::RadialRippleBasin);
    mesh.setWireframe(true);
    mesh.pushFrame();
    QCOMPARE(mesh.wireframe(), true);
}

void OmaStudioTests::themeCatalogPalettesHarmonyGradingWcagBlueprintsAndUndo() {
    QTemporaryDir dir;
    writeBytes(dir.filePath(QStringLiteral("current/theme/colors.toml")),
               "mode = \"dark\"\n"
               "accent = \"#c96734\"\n"
               "background = \"#080201\"\n"
               "lighter_background = \"#211b1a\"\n"
               "foreground = \"#e5e7d0\"\n"
               "muted = \"#69625f\"\n"
               "green = \"#a69a00\"\n"
               "yellow = \"#a9aa00\"\n"
               "red = \"#c2612e\"\n");

    Theme liveTheme(dir.filePath(QStringLiteral("current")));
    ThemeCatalog::Options opts;
    opts.configDir = dir.filePath(QStringLiteral("config"));
    opts.omarchyCurrentDir = dir.filePath(QStringLiteral("current"));
    opts.debounceSave = false;

    ThemeCatalog cat(opts, &liveTheme);

    // 1. 22 built-in curated palettes (10 studio + 11 classic + 1 optional system sync).
    QCOMPARE(cat.themeCount(), 22);
    QCOMPARE(cat.selectedThemeId(), QStringLiteral("obsidian-aurora"));
    QCOMPARE(cat.activeTheme().value(QStringLiteral("isDark")).toBool(), true);
    QVERIFY(cat.textContrastRatio() >= 7.0);
    QCOMPARE(cat.textContrastGrade(), QStringLiteral("AAA"));
    QVERIFY(cat.accentContrastRatio() >= 4.5);

    // Select a crisp light built-in preset & verify Light polarity + WCAG.
    QVERIFY(cat.selectTheme(QStringLiteral("arctic-studio")));
    QCOMPARE(cat.activeTheme().value(QStringLiteral("isDark")).toBool(), false);
    QVERIFY(cat.textContrastRatio() >= 7.0);

    // Force Dark override on a Light preset -> adapts cleanly to dark surfaces!
    cat.setDarkModeOverride(1);
    QCOMPARE(cat.activeTheme().value(QStringLiteral("isDark")).toBool(), true);
    QVERIFY(cat.textContrastRatio() >= 7.0);

    // Force Light override on a Dark preset -> adapts cleanly to light surfaces!
    QVERIFY(cat.selectTheme(QStringLiteral("obsidian-aurora")));
    cat.setDarkModeOverride(0);
    QCOMPARE(cat.activeTheme().value(QStringLiteral("isDark")).toBool(), false);
    QVERIFY(cat.textContrastRatio() >= 7.0);
    cat.setDarkModeOverride(-1);

    // 2. Color Harmony Generator (all 7 active modes + randomizeHarmony).
    for (int mode = 1; mode <= 7; ++mode) {
        cat.generateFromSeed(QStringLiteral("#38BDF8"), mode, 1);
        QCOMPARE(cat.harmonyMode(), mode);
        QVERIFY(QColor(cat.activeTheme().value(QStringLiteral("primary")).toString()).isValid());
        QVERIFY(QColor(cat.activeTheme().value(QStringLiteral("secondary")).toString()).isValid());
        QVERIFY(QColor(cat.activeTheme().value(QStringLiteral("highlight")).toString()).isValid());
        QVERIFY(QColor(cat.activeTheme().value(QStringLiteral("vizLow")).toString()).isValid());
        QVERIFY(cat.textContrastRatio() >= 7.0);
    }
    cat.randomizeHarmony();
    QVERIFY(cat.harmonyMode() >= 1 && cat.harmonyMode() <= 7);

    // 3. Per-token color overrides + low-contrast WCAG detection + resetCustomColors.
    QVERIFY(cat.selectTheme(QStringLiteral("obsidian-aurora")));
    cat.setTokenColor(QStringLiteral("surface"), QStringLiteral("#222222"));
    cat.setTokenColor(QStringLiteral("fg"), QStringLiteral("#333333"));
    QCOMPARE(cat.textContrastGrade(), QStringLiteral("LOW"));
    QVERIFY(cat.textContrastRatio() < 4.5);
    cat.resetCustomColors();
    QCOMPARE(cat.textContrastGrade(), QStringLiteral("AAA"));

    // 4. Independent Visualizer Gradient Engine (all 6 modes 0..5).
    cat.setVizPaletteMode(2); // Thermal Heat
    QCOMPARE(cat.activeTheme().value(QStringLiteral("vizMid")).toString(), QStringLiteral("#F97316"));
    cat.setVizPaletteMode(4); // Cyber Neon
    QCOMPARE(cat.activeTheme().value(QStringLiteral("vizLow")).toString(), QStringLiteral("#00F5D4"));
    cat.setVizLowColor(QStringLiteral("#FF0055"));
    QCOMPARE(cat.vizPaletteMode(), 1); // Auto-switches to Custom 3-Stop
    QCOMPARE(cat.activeTheme().value(QStringLiteral("vizLow")).toString(), QStringLiteral("#FF0055"));
    cat.setVizPaletteMode(0);

    // 5. 6 Real-Time Color Grading Sliders + resetColorGrading.
    const QString primaryBefore = cat.activeTheme().value(QStringLiteral("primary")).toString();
    cat.setGradeHueShift(120.0);
    cat.setGradeVibrance(25.0);
    cat.setGradeContrast(15.0);
    cat.setGradeTemperature(20.0);
    cat.setGradeShadows(10.0);
    cat.setGradeHighlights(-10.0);
    QVERIFY(cat.activeTheme().value(QStringLiteral("primary")).toString() != primaryBefore);
    cat.resetColorGrading();
    QCOMPARE(cat.gradeHueShift(), 0.0);
    QCOMPARE(cat.activeTheme().value(QStringLiteral("primary")).toString(), primaryBefore);

    // 6. Surface, Material, Backdrop, 3D & Layout controls + disk persistence roundtrip.
    cat.setMaterialPreset(2); // OLED Pure Black
    QCOMPARE(cat.activeTheme().value(QStringLiteral("bg")).toString(), QStringLiteral("#000000"));
    cat.setGlassOpacity(0.88);
    cat.setBorderStrength(1.4);
    cat.setCornerRadius(18);
    cat.setGlowIntensity(1.25);
    cat.setBackdropMode(2);
    cat.setAmbientSpeed(0.6);
    cat.setBackdropIntensity(1.2);
    cat.setEcoMode(true);
    cat.setVizSensitivity(1.45);
    cat.setViz3dStyle(1);
    cat.setViz3dAutoOrbit(false);
    cat.setViz3dBloom(1.3);
    cat.setViz3dElevation(42.0);
    cat.setVizBarDensity(64);
    cat.setUiDensity(0);
    cat.setFontScale(1.10);
    cat.setPanelPosition(1);
    cat.setShowFpsPill(false);
    cat.setShowGridLines(false);
    cat.setShowMeterReadouts(false);
    cat.setCompactHeader(true);
    cat.saveNow();

    QVERIFY(QFileInfo::exists(opts.configDir + QStringLiteral("/style.json")));
    ThemeCatalog reloaded(opts, &liveTheme);
    QCOMPARE(reloaded.materialPreset(), 2);
    QCOMPARE(reloaded.glassOpacity(), 0.88);
    QCOMPARE(reloaded.borderStrength(), 1.4);
    QCOMPARE(reloaded.cornerRadius(), 18);
    QCOMPARE(reloaded.backdropMode(), 2);
    QCOMPARE(reloaded.ecoMode(), true);
    QCOMPARE(reloaded.vizSensitivity(), 1.45);
    QCOMPARE(reloaded.viz3dStyle(), 1);
    QCOMPARE(reloaded.viz3dElevation(), 42.0);
    QCOMPARE(reloaded.vizBarDensity(), 64);
    QCOMPARE(reloaded.panelPosition(), 1);
    QCOMPARE(reloaded.compactHeader(), true);

    // 7. Blueprints (save, duplicate, load, delete) & JSON import/export.
    const QString bpId = cat.saveBlueprint(QStringLiteral("Midnight Holo"));
    QVERIFY(!bpId.isEmpty());
    QCOMPARE(cat.blueprints().size(), 1);
    const QString dupId = cat.duplicateBlueprint(bpId);
    QVERIFY(!dupId.isEmpty());
    QCOMPARE(cat.blueprints().size(), 2);

    const QString exported = cat.exportStyleJson();
    QVERIFY(exported.contains(QStringLiteral("\"schemaVersion\": 2")));
    QVERIFY(!cat.importStyleJson(QStringLiteral("{ invalid json")));

    cat.resetVisualStyle();
    QCOMPARE(cat.materialPreset(), 0);
    QCOMPARE(cat.panelPosition(), 0);
    QCOMPARE(cat.compactHeader(), false);

    QVERIFY(cat.loadBlueprint(bpId));
    QCOMPARE(cat.materialPreset(), 2);
    QCOMPARE(cat.panelPosition(), 1);

    QVERIFY(cat.deleteBlueprint(bpId));
    QVERIFY(cat.deleteBlueprint(dupId));
    QCOMPARE(cat.blueprints().size(), 0);

    // 8. 50-step Undo / Redo.
    QVERIFY(cat.canUndo());
    const int beforeUndoCount = cat.undoCount();
    cat.undo();
    QCOMPARE(cat.undoCount(), beforeUndoCount - 1);
    QVERIFY(cat.canRedo());
    QCOMPARE(cat.materialPreset(), 0);
    cat.redo();
    QCOMPARE(cat.materialPreset(), 2);

    // Re-import JSON cleanly restores snapshot.
    cat.resetVisualStyle();
    QVERIFY(cat.importStyleJson(exported));
    QCOMPARE(cat.viz3dStyle(), 1);
    QCOMPARE(cat.panelPosition(), 1);
}

void OmaStudioTests::firCurveZeroRepaintsDuringLiveAudioFrames() {
    AudioAnalyzer analyzer(nullptr, /*forceOffscreen=*/true);
    analyzer.setDemoMode(true);
    analyzer.setDemoFrame(0.25);

    FirCurveItem item;
    item.setWidth(640);
    item.setHeight(260);
    item.setAnalyzer(&analyzer);

    QImage img(640, 260, QImage::Format_ARGB32_Premultiplied);
    img.fill(Qt::transparent);
    QPainter p(&img);
    item.paint(&p);
    p.end();
    const int initialPaints = item.paintCount();
    QCOMPARE(initialPaints, 1);

    // 60 simulated live audio frames must NEVER trigger CPU FirCurveItem repaints.
    for (int i = 0; i < 60; ++i) {
        analyzer.setDemoFrame(0.25 + i * 0.016);
        QCoreApplication::processEvents(QEventLoop::AllEvents, 5);
    }
    QCOMPARE(item.paintCount(), initialPaints);
}

void OmaStudioTests::danishI18nCompletenessAndUndoCap() {
    const QDir srcDir(QFileInfo(QStringLiteral(__FILE__)).dir().filePath(QStringLiteral("../src")));
    QFile daFile(srcDir.filePath(QStringLiteral("i18n/da.json")));
    QVERIFY2(daFile.open(QIODevice::ReadOnly), "src/i18n/da.json must exist");
    QJsonParseError parseErr;
    const QJsonDocument doc = QJsonDocument::fromJson(daFile.readAll(), &parseErr);
    QCOMPARE(parseErr.error, QJsonParseError::NoError);
    QVERIFY(doc.isObject());
    const QJsonObject daObj = doc.object();
    QVERIFY(daObj.size() >= 250);

    // Every qsTr("...") string in src/*.qml must exist in src/i18n/da.json with non-empty value.
    const QRegularExpression qsTrRe(QStringLiteral(R"re(\bqsTr\(\s*"((?:\\.|[^"\\])*)"\s*[),])re"));
    const QStringList qmlFiles = srcDir.entryList({QStringLiteral("*.qml")}, QDir::Files);
    QVERIFY(qmlFiles.size() >= 15);
    QStringList missing;
    for (const QString &qmlName : qmlFiles) {
        QFile f(srcDir.filePath(qmlName));
        QVERIFY(f.open(QIODevice::ReadOnly));
        const QString content = QString::fromUtf8(f.readAll());
        auto it = qsTrRe.globalMatch(content);
        while (it.hasNext()) {
            const auto m = it.next();
            QString key = m.captured(1);
            key.replace(QStringLiteral("\\\""), QStringLiteral("\""));
            key.replace(QStringLiteral("\\n"), QStringLiteral("\n"));
            if (!daObj.contains(key))
                missing.append(qmlName + QStringLiteral(": ") + key);
        }
    }
    QVERIFY2(missing.isEmpty(),
             qPrintable(QStringLiteral("Missing da.json translations:\n") + missing.join(QLatin1Char('\n'))));

    // Verify 50-step Undo/Redo cap never grows unbounded and steps cleanly back & forward.
    QTemporaryDir dir;
    Theme theme(dir.path());
    ThemeCatalog::Options opts;
    opts.configDir = dir.filePath(QStringLiteral("config"));
    opts.omarchyCurrentDir = dir.path();
    opts.debounceSave = false;
    ThemeCatalog cat(opts, &theme);

    // Rapid consecutive slider drags coalesce into 1 undo entry.
    cat.setCornerRadius(10);
    cat.setCornerRadius(12);
    cat.setCornerRadius(16);
    QCOMPARE(cat.undoCount(), 1);

    // 60 distinct interleaved edits cap cleanly at 50-step Undo history.
    for (int i = 0; i < 60; ++i) {
        if (i % 2 == 0)
            cat.setCornerRadius(i % 24);
        else
            cat.setBackdropMode(i % 4);
    }
    QVERIFY(cat.canUndo());
    QCOMPARE(cat.undoCount(), 50);
    for (int i = 0; i < 10; ++i)
        cat.undo();
    QCOMPARE(cat.undoCount(), 40);
    QCOMPARE(cat.redoCount(), 10);
    for (int i = 0; i < 10; ++i)
        cat.redo();
    QCOMPARE(cat.undoCount(), 50);
    QCOMPARE(cat.redoCount(), 0);
}

QTEST_MAIN(OmaStudioTests)
#include "omastudio_tests.moc"
