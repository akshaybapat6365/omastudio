#pragma once

#include <QColor>
#include <QQuickPaintedItem>
#include <QString>

// Paints an interactive 2.5D top-down architectural acoustic field for the
// Dell XPS 17 9720 quad-speaker array (34 cm baseline, 151.8 us ITD, 55 cm
// sweet spot), visualizing live 3D XTC wavefronts, Haas room depth halos,
// coherent dual-woofer sub-bass energy, and cone-excursion protection.
class SoundstageItem : public QQuickPaintedItem {
    Q_OBJECT

    Q_PROPERTY(double spatialXtc READ spatialXtc WRITE setSpatialXtc NOTIFY spatialXtcChanged)
    Q_PROPERTY(double stageDepth READ stageDepth WRITE setStageDepth NOTIFY stageDepthChanged)
    Q_PROPERTY(double bassDepth READ bassDepth WRITE setBassDepth NOTIFY bassDepthChanged)
    Q_PROPERTY(double warmthBody READ warmthBody WRITE setWarmthBody NOTIFY warmthBodyChanged)
    Q_PROPERTY(bool excursionGuard READ excursionGuard WRITE setExcursionGuard NOTIFY excursionGuardChanged)
    Q_PROPERTY(bool bypassed READ bypassed WRITE setBypassed NOTIFY bypassedChanged)
    Q_PROPERTY(double bassEnergy READ bassEnergy WRITE setBassEnergy NOTIFY bassEnergyChanged)
    Q_PROPERTY(double midEnergy READ midEnergy WRITE setMidEnergy NOTIFY midEnergyChanged)
    Q_PROPERTY(double stereoWidth READ stereoWidth WRITE setStereoWidth NOTIFY stereoWidthChanged)

    Q_PROPERTY(QColor primaryColor READ primaryColor WRITE setPrimaryColor NOTIFY primaryColorChanged)
    Q_PROPERTY(QColor secondaryColor READ secondaryColor WRITE setSecondaryColor NOTIFY secondaryColorChanged)
    Q_PROPERTY(QColor highlightColor READ highlightColor WRITE setHighlightColor NOTIFY highlightColorChanged)
    Q_PROPERTY(QColor gridColor READ gridColor WRITE setGridColor NOTIFY gridColorChanged)
    Q_PROPERTY(QColor textColor READ textColor WRITE setTextColor NOTIFY textColorChanged)
    Q_PROPERTY(QColor surfaceColor READ surfaceColor WRITE setSurfaceColor NOTIFY surfaceColorChanged)
    Q_PROPERTY(QColor guardColor READ guardColor WRITE setGuardColor NOTIFY guardColorChanged)

    Q_PROPERTY(double animationPhase READ animationPhase WRITE setAnimationPhase NOTIFY animationPhaseChanged)
    Q_PROPERTY(QString profileLabel READ profileLabel WRITE setProfileLabel NOTIFY profileLabelChanged)
    Q_PROPERTY(bool dragging READ dragging WRITE setDragging NOTIFY draggingChanged)
    Q_PROPERTY(bool hovered READ hovered WRITE setHovered NOTIFY hoveredChanged)
    Q_PROPERTY(int radius READ radius WRITE setRadius NOTIFY radiusChanged)

    Q_PROPERTY(double virtualHalfAngleDeg READ virtualHalfAngleDeg NOTIFY acousticMetricsChanged)
    Q_PROPERTY(QString acousticModeLabel READ acousticModeLabel NOTIFY acousticMetricsChanged)

public:
    explicit SoundstageItem(QQuickItem *parent = nullptr);

    void paint(QPainter *painter) override;

    double spatialXtc() const { return m_spatialXtc; }
    void setSpatialXtc(double value);

    double stageDepth() const { return m_stageDepth; }
    void setStageDepth(double value);

    double bassDepth() const { return m_bassDepth; }
    void setBassDepth(double value);

    double warmthBody() const { return m_warmthBody; }
    void setWarmthBody(double value);

    bool excursionGuard() const { return m_excursionGuard; }
    void setExcursionGuard(bool value);

    bool bypassed() const { return m_bypassed; }
    void setBypassed(bool value);

    double bassEnergy() const { return m_bassEnergy; }
    void setBassEnergy(double value);

    double midEnergy() const { return m_midEnergy; }
    void setMidEnergy(double value);

    double stereoWidth() const { return m_stereoWidth; }
    void setStereoWidth(double value);

    QColor primaryColor() const { return m_primaryColor; }
    void setPrimaryColor(const QColor &color);

    QColor secondaryColor() const { return m_secondaryColor; }
    void setSecondaryColor(const QColor &color);

    QColor highlightColor() const { return m_highlightColor; }
    void setHighlightColor(const QColor &color);

    QColor gridColor() const { return m_gridColor; }
    void setGridColor(const QColor &color);

    QColor textColor() const { return m_textColor; }
    void setTextColor(const QColor &color);

    QColor surfaceColor() const { return m_surfaceColor; }
    void setSurfaceColor(const QColor &color);

    QColor guardColor() const { return m_guardColor; }
    void setGuardColor(const QColor &color);

    double animationPhase() const { return m_animationPhase; }
    void setAnimationPhase(double phase);

    QString profileLabel() const { return m_profileLabel; }
    void setProfileLabel(const QString &label);

    bool dragging() const { return m_dragging; }
    void setDragging(bool active);

    bool hovered() const { return m_hovered; }
    void setHovered(bool active);

    int radius() const { return m_radius; }
    void setRadius(int value);

    double virtualHalfAngleDeg() const;
    QString acousticModeLabel() const;

signals:
    void spatialXtcChanged();
    void stageDepthChanged();
    void bassDepthChanged();
    void warmthBodyChanged();
    void excursionGuardChanged();
    void bypassedChanged();
    void bassEnergyChanged();
    void midEnergyChanged();
    void stereoWidthChanged();

    void primaryColorChanged();
    void secondaryColorChanged();
    void highlightColorChanged();
    void gridColorChanged();
    void textColorChanged();
    void surfaceColorChanged();
    void guardColorChanged();

    void animationPhaseChanged();
    void profileLabelChanged();
    void draggingChanged();
    void hoveredChanged();
    void radiusChanged();
    void acousticMetricsChanged();

private:
    double m_spatialXtc = 0.28;
    double m_stageDepth = 0.45;
    double m_bassDepth = 1.0;
    double m_warmthBody = 1.0;
    bool m_excursionGuard = true;
    bool m_bypassed = false;
    double m_bassEnergy = 0.0;
    double m_midEnergy = 0.0;
    double m_stereoWidth = 0.0;

    QColor m_primaryColor = QColor("#F59E0B");
    QColor m_secondaryColor = QColor("#38BDF8");
    QColor m_highlightColor = QColor("#FDE68A");
    QColor m_gridColor = QColor("#2D2724");
    QColor m_textColor = QColor("#ECE8E1");
    QColor m_surfaceColor = QColor("#151210");
    QColor m_guardColor = QColor("#F59E0B");

    double m_animationPhase = 0.0;
    QString m_profileLabel;
    bool m_dragging = false;
    bool m_hovered = false;
    int m_radius = 14;
};
