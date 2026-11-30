#pragma once

#include <QColor>
#include <QObject>
#include <QPointF>
#include <QPointer>
#include <QQuickPaintedItem>

#include <array>
#include <deque>

class AudioAnalyzer;

// Cinema-grade 60 fps real-time audio visualization item registered under
// `OmaStudio 1.0` as `SpectrumItem`.
//
// Modes:
//   0 = Aurora Spectrum   (Multi-layer volumetric silk aurora + glass reflection + peak orbs)
//   1 = Spectrum Bars     (64 segmented OLED jewel-gradient pill bars + mirrored reflection)
//   2 = Phase Vectorscope (Smoked-glass OLED goniometer + phosphor Lissajous cloud + arc gauges)
class SpectrumItem : public QQuickPaintedItem {
    Q_OBJECT

    Q_PROPERTY(QObject *analyzer READ analyzer WRITE setAnalyzer NOTIFY analyzerChanged)
    Q_PROPERTY(QObject *source READ analyzer WRITE setAnalyzer NOTIFY analyzerChanged)
    Q_PROPERTY(int mode READ mode WRITE setMode NOTIFY modeChanged)

    Q_PROPERTY(QColor primaryColor READ primaryColor WRITE setPrimaryColor NOTIFY appearanceChanged)
    Q_PROPERTY(QColor secondaryColor READ secondaryColor WRITE setSecondaryColor NOTIFY appearanceChanged)
    Q_PROPERTY(QColor highlightColor READ highlightColor WRITE setHighlightColor NOTIFY appearanceChanged)
    Q_PROPERTY(QColor gridColor READ gridColor WRITE setGridColor NOTIFY appearanceChanged)
    Q_PROPERTY(QColor textColor READ textColor WRITE setTextColor NOTIFY appearanceChanged)
    Q_PROPERTY(QColor surfaceColor READ surfaceColor WRITE setSurfaceColor NOTIFY appearanceChanged)
    Q_PROPERTY(int radius READ radius WRITE setRadius NOTIFY appearanceChanged)

    Q_PROPERTY(double bassDepth READ bassDepth WRITE setBassDepth NOTIFY dspChanged)
    Q_PROPERTY(double spatialXtc READ spatialXtc WRITE setSpatialXtc NOTIFY dspChanged)
    Q_PROPERTY(bool bypassed READ bypassed WRITE setBypassed NOTIFY dspChanged)

public:
    enum VisualMode {
        AuroraMode = 0,
        MirrorBarsMode = 1,
        VectorscopeMode = 2
    };
    Q_ENUM(VisualMode)

    explicit SpectrumItem(QQuickItem *parent = nullptr);

    QObject *analyzer() const;
    void setAnalyzer(QObject *analyzerObj);

    int mode() const { return m_mode; }
    void setMode(int mode);

    QColor primaryColor() const { return m_primaryColor; }
    void setPrimaryColor(const QColor &c);

    QColor secondaryColor() const { return m_secondaryColor; }
    void setSecondaryColor(const QColor &c);

    QColor highlightColor() const { return m_highlightColor; }
    void setHighlightColor(const QColor &c);

    QColor gridColor() const { return m_gridColor; }
    void setGridColor(const QColor &c);

    QColor textColor() const { return m_textColor; }
    void setTextColor(const QColor &c);

    QColor surfaceColor() const { return m_surfaceColor; }
    void setSurfaceColor(const QColor &c);

    int radius() const { return m_radius; }
    void setRadius(int r);

    double bassDepth() const { return m_bassDepth; }
    void setBassDepth(double v);

    double spatialXtc() const { return m_spatialXtc; }
    void setSpatialXtc(double v);

    bool bypassed() const { return m_bypassed; }
    void setBypassed(bool v);

    void paint(QPainter *painter) override;
    void componentComplete() override;

signals:
    void analyzerChanged();
    void modeChanged();
    void appearanceChanged();
    void dspChanged();

private:
    void onAnalyzerFrame();
    void paintAurora(QPainter *p, const QRectF &bounds);
    void paintMirrorBars(QPainter *p, const QRectF &bounds);
    void paintVectorscope(QPainter *p, const QRectF &bounds);

    double shapeBandValue(int bandIndex, double rawValue) const;
    QColor effectiveColor(const QColor &c, double bypassDesat = 0.60) const;

    QPointer<AudioAnalyzer> m_analyzer;
    int m_mode = AuroraMode;

    QColor m_primaryColor = QColor(QStringLiteral("#D97736"));
    QColor m_secondaryColor = QColor(QStringLiteral("#38BDF8"));
    QColor m_highlightColor = QColor(QStringLiteral("#FDE68A"));
    QColor m_gridColor = QColor(QStringLiteral("#2F2824"));
    QColor m_textColor = QColor(QStringLiteral("#9E958E"));
    QColor m_surfaceColor = QColor(QStringLiteral("#14110F"));
    int m_radius = 0;

    double m_bassDepth = 1.0;
    double m_spatialXtc = 0.28;
    bool m_bypassed = false;

    std::deque<std::array<QPointF, 128>> m_vectorTrail;
};
