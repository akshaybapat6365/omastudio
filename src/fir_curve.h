#pragma once

#include <QColor>
#include <QObject>
#include <QPointer>
#include <QQuickPaintedItem>
#include <QString>
#include <QVariantMap>
#include <QVector>

class AudioAnalyzer;

// Renders the real 32,768-tap Left/Right IEEE float32 FIR impulse response
// transformed via pure C++ radix-2 FFT, modulated live by the active Studio Ultra
// DSP controls with glowing interactive curve anchors and hover glass readout.
//
// Static-cached via QQuickPaintedItem::Image: repaints ONLY when profile, DSP
// knobs, hover position, palette, or geometry changes (ZERO 60 fps CPU repaints
// during playback; live translucent RTA renders behind it on the GPU via
// `aurora_spectrum.frag.qsb` with `rtaMode: 1.0`).
class FirCurveItem : public QQuickPaintedItem {
    Q_OBJECT
    Q_PROPERTY(QObject *analyzer READ analyzer WRITE setAnalyzer NOTIFY analyzerChanged)
    Q_PROPERTY(QObject *source READ analyzer WRITE setAnalyzer NOTIFY analyzerChanged)
    Q_PROPERTY(QString profileId READ profileId WRITE setProfileId NOTIFY profileIdChanged)
    Q_PROPERTY(QString kernelsDir READ kernelsDir WRITE setKernelsDir NOTIFY kernelsDirChanged)
    Q_PROPERTY(double bassDepth READ bassDepth WRITE setBassDepth NOTIFY curveChanged)
    Q_PROPERTY(double physicalBassHz READ physicalBassHz WRITE setPhysicalBassHz NOTIFY curveChanged)
    Q_PROPERTY(double warmthBody READ warmthBody WRITE setWarmthBody NOTIFY curveChanged)
    Q_PROPERTY(double spatialXtc READ spatialXtc WRITE setSpatialXtc NOTIFY curveChanged)
    Q_PROPERTY(double stageDepth READ stageDepth WRITE setStageDepth NOTIFY curveChanged)
    Q_PROPERTY(double driveDb READ driveDb WRITE setDriveDb NOTIFY curveChanged)
    Q_PROPERTY(double ceilingDbfs READ ceilingDbfs WRITE setCeilingDbfs NOTIFY curveChanged)
    Q_PROPERTY(bool bypassed READ bypassed WRITE setBypassed NOTIFY curveChanged)
    Q_PROPERTY(bool showCrossover READ showCrossover WRITE setShowCrossover NOTIFY appearanceChanged)
    Q_PROPERTY(bool showRightChannel READ showRightChannel WRITE setShowRightChannel NOTIFY appearanceChanged)
    Q_PROPERTY(bool showGridLines READ showGridLines WRITE setShowGridLines NOTIFY appearanceChanged)
    Q_PROPERTY(bool transparentBackground READ transparentBackground WRITE setTransparentBackground NOTIFY appearanceChanged)
    Q_PROPERTY(bool rtaActive READ rtaActive NOTIFY rtaActiveChanged)
    Q_PROPERTY(QColor accentColor READ accentColor WRITE setAccentColor NOTIFY appearanceChanged)
    Q_PROPERTY(QColor secondaryColor READ secondaryColor WRITE setSecondaryColor NOTIFY appearanceChanged)
    Q_PROPERTY(QColor gridColor READ gridColor WRITE setGridColor NOTIFY appearanceChanged)
    Q_PROPERTY(QColor textColor READ textColor WRITE setTextColor NOTIFY appearanceChanged)
    Q_PROPERTY(QColor surfaceColor READ surfaceColor WRITE setSurfaceColor NOTIFY appearanceChanged)
    Q_PROPERTY(int radius READ radius WRITE setRadius NOTIFY appearanceChanged)
    Q_PROPERTY(double hoverX READ hoverX WRITE setHoverX NOTIFY hoverChanged)
    Q_PROPERTY(bool hoverActive READ hoverActive WRITE setHoverActive NOTIFY hoverChanged)
    Q_PROPERTY(QString hoverFreqText READ hoverFreqText NOTIFY hoverChanged)
    Q_PROPERTY(QString hoverDbText READ hoverDbText NOTIFY hoverChanged)
    Q_PROPERTY(bool kernelLoaded READ kernelLoaded NOTIFY kernelChanged)
    Q_PROPERTY(int kernelTaps READ kernelTaps NOTIFY kernelChanged)

public:
    explicit FirCurveItem(QQuickItem *parent = nullptr);

    QObject *analyzer() const;
    void setAnalyzer(QObject *analyzerObj);

    QString profileId() const { return m_profileId; }
    void setProfileId(const QString &id);

    QString kernelsDir() const { return m_kernelsDir; }
    void setKernelsDir(const QString &dir);

    double bassDepth() const { return m_bassDepth; }
    void setBassDepth(double v);

    double physicalBassHz() const { return m_physicalBassHz; }
    void setPhysicalBassHz(double v);

    double warmthBody() const { return m_warmthBody; }
    void setWarmthBody(double v);

    double spatialXtc() const { return m_spatialXtc; }
    void setSpatialXtc(double v);

    double stageDepth() const { return m_stageDepth; }
    void setStageDepth(double v);

    double driveDb() const { return m_driveDb; }
    void setDriveDb(double v);

    double ceilingDbfs() const { return m_ceilingDbfs; }
    void setCeilingDbfs(double v);

    bool bypassed() const { return m_bypassed; }
    void setBypassed(bool v);

    bool showCrossover() const { return m_showCrossover; }
    void setShowCrossover(bool v);

    bool showRightChannel() const { return m_showRightChannel; }
    void setShowRightChannel(bool v);

    bool showGridLines() const { return m_showGridLines; }
    void setShowGridLines(bool v);

    bool transparentBackground() const { return m_transparentBackground; }
    void setTransparentBackground(bool v);

    bool rtaActive() const { return m_rtaActive; }
    int paintCount() const { return m_paintCount; }

    QColor accentColor() const { return m_accentColor; }
    void setAccentColor(const QColor &c);

    QColor secondaryColor() const { return m_secondaryColor; }
    void setSecondaryColor(const QColor &c);

    QColor gridColor() const { return m_gridColor; }
    void setGridColor(const QColor &c);

    QColor textColor() const { return m_textColor; }
    void setTextColor(const QColor &c);

    QColor surfaceColor() const { return m_surfaceColor; }
    void setSurfaceColor(const QColor &c);

    int radius() const { return m_radius; }
    void setRadius(int r);

    double hoverX() const { return m_hoverX; }
    void setHoverX(double x);

    bool hoverActive() const { return m_hoverActive; }
    void setHoverActive(bool active);

    QString hoverFreqText() const { return m_hoverFreqText; }
    QString hoverDbText() const { return m_hoverDbText; }

    bool kernelLoaded() const { return m_kernelLoaded; }
    int kernelTaps() const { return m_kernelTaps; }

    Q_INVOKABLE QVariantMap sampleAtFrequency(double hz) const;

    void paint(QPainter *painter) override;
    void componentComplete() override;

    // Pure C++ radix-2 FFT utility exposed for unit tests.
    struct KernelSpectrum {
        bool valid = false;
        int taps = 0;
        int sampleRate = 48000;
        QVector<double> freqsHz;
        QVector<double> leftDb;
        QVector<double> rightDb;
    };
    static KernelSpectrum loadWavSpectrum(const QString &wavPath);

signals:
    void analyzerChanged();
    void profileIdChanged();
    void kernelsDirChanged();
    void curveChanged();
    void appearanceChanged();
    void hoverChanged();
    void kernelChanged();
    void rtaActiveChanged();

protected:
    void hoverMoveEvent(QHoverEvent *event) override;
    void hoverLeaveEvent(QHoverEvent *event) override;
    void geometryChange(const QRectF &newGeometry, const QRectF &oldGeometry) override;

private:
    void onAnalyzerFrame();
    void reloadKernel();
    void recomputeHoverReadout();
    double modulatedDbAt(int binIndex, bool rightChannel) const;
    double freqToX(double hz, const QRectF &plot) const;
    double xToFreq(double x, const QRectF &plot) const;
    double dbToY(double db, const QRectF &plot) const;
    QRectF plotRect() const;
    QString resolveKernelPath() const;

    QPointer<AudioAnalyzer> m_analyzer;
    QString m_profileId = QStringLiteral("studio-deep");
    QString m_kernelsDir;
    double m_bassDepth = 1.0;
    double m_physicalBassHz = 82.0;
    double m_warmthBody = 1.0;
    double m_spatialXtc = 0.28;
    double m_stageDepth = 0.85;
    double m_driveDb = 7.0;
    double m_ceilingDbfs = -0.8;
    bool m_bypassed = false;
    bool m_showCrossover = true;
    bool m_showRightChannel = true;
    bool m_showGridLines = true;
    bool m_transparentBackground = true;
    bool m_rtaActive = false;
    int m_paintCount = 0;

    QColor m_accentColor = QColor(QStringLiteral("#c96734"));
    QColor m_secondaryColor = QColor(QStringLiteral("#5eead4"));
    QColor m_gridColor = QColor(QStringLiteral("#322a26"));
    QColor m_textColor = QColor(QStringLiteral("#e9ebd7"));
    QColor m_surfaceColor = QColor(QStringLiteral("#171412"));
    int m_radius = 0;

    double m_hoverX = -1.0;
    bool m_hoverActive = false;
    QString m_hoverFreqText;
    QString m_hoverDbText;

    KernelSpectrum m_spectrum;
    bool m_kernelLoaded = false;
    int m_kernelTaps = 0;
};
