#include <QDir>
#include <QFile>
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
#include "soundstage_item.h"
#include "spectrum_item.h"
#include "theme.h"
#include "translator.h"

class OmaStudioTests : public QObject {
    Q_OBJECT

private slots:
    void themeFallsBack();
    void themeReadsAetherPalette();
    void themeFollowsHyprlandRounding();
    void translatorFollowsLanguageAndPlurals();
    void firCurveSyntheticRadix2Fft();
    void firCurveLoadsReal32768TapKernelAndModulates();
    void backendLivePortsClampingUndoPresetsMixerAndTelemetry();
    void cliStatusProfileAndSetJson();
    void analyzerAndVisualItemsOffscreenSafety();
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

void OmaStudioTests::themeReadsAetherPalette() {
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

        // Fresh backend instance reloads saved preset from disk.
        Backend reloaded(opts);
        QCOMPARE(reloaded.userPresets().size(), 1);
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

void OmaStudioTests::analyzerAndVisualItemsOffscreenSafety() {
        QVERIFY(AudioAnalyzer::isSafeSinkTarget(QStringLiteral("omarchy_speaker_studio")));
        QVERIFY(!AudioAnalyzer::isSafeSinkTarget(
            QStringLiteral("alsa_input.pci-0000_00_1f.3-platform-sof_sdw.HiFi__Mic1__source")));
        QVERIFY(!AudioAnalyzer::isSafeSinkTarget(QStringLiteral("")));

        AudioAnalyzer analyzer(nullptr, /*forceOffscreen=*/true);
        analyzer.setTargetSink(QStringLiteral("omarchy_speaker_studio"));
        analyzer.setMonitoringEnabled(true);
        QVERIFY(!analyzer.monitoring()); // Strictly disabled in offscreen mode!

        analyzer.setDemoFrame(0.42);
        QCOMPARE(analyzer.bands().size(), AudioAnalyzer::kBandCount);
        QCOMPARE(analyzer.lissajousPoints().size(), AudioAnalyzer::kLissajousCount);
        QVERIFY(analyzer.bassEnergy() > 0.0);

        SpectrumItem spec;
        spec.setWidth(560);
        spec.setHeight(240);
        spec.setAnalyzer(&analyzer);
        for (int mode = 0; mode <= 2; ++mode) {
            spec.setMode(mode);
            QImage img(560, 240, QImage::Format_ARGB32_Premultiplied);
            img.fill(Qt::black);
            QPainter p(&img);
            spec.paint(&p);
            p.end();
        }

        SoundstageItem stage;
        stage.setWidth(560);
        stage.setHeight(260);
        stage.setSpatialXtc(0.1);
        const double narrowAngle = stage.virtualHalfAngleDeg();
        stage.setSpatialXtc(0.95);
        const double wideAngle = stage.virtualHalfAngleDeg();
        QVERIFY(wideAngle > narrowAngle + 10.0);

        QImage stageImg(560, 260, QImage::Format_ARGB32_Premultiplied);
        stageImg.fill(Qt::black);
        QPainter sp(&stageImg);
        stage.paint(&sp);
    sp.end();
}

QTEST_MAIN(OmaStudioTests)
#include "omastudio_tests.moc"
