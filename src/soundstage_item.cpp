#include "soundstage_item.h"

#include <QFont>
#include <QFontDatabase>
#include <QFontMetricsF>
#include <QLinearGradient>
#include <QPainter>
#include <QPainterPath>
#include <QRadialGradient>
#include <QtMath>

#include <algorithm>
#include <cmath>

namespace {

constexpr double kPi = 3.14159265358979323846;
constexpr double kDegToRad = kPi / 180.0;
// Physical Dell XPS 17 9720 stereo half-angle at 55 cm listening distance:
// atan(17 cm / 55 cm) = 17.17 degrees.
constexpr double kPhysicalHalfAngleDeg = 17.2;

QColor withAlpha(const QColor &color, double alpha) {
    QColor c = color.isValid() ? color : QColor("#FFFFFF");
    c.setAlphaF(static_cast<float>(std::clamp(alpha, 0.0, 1.0)));
    return c;
}

QColor blendColor(const QColor &a, const QColor &b, double t) {
    const double u = std::clamp(t, 0.0, 1.0);
    const QColor ca = a.isValid() ? a : QColor("#FFFFFF");
    const QColor cb = b.isValid() ? b : QColor("#FFFFFF");
    return QColor::fromRgbF(
        static_cast<float>(ca.redF() + (cb.redF() - ca.redF()) * u),
        static_cast<float>(ca.greenF() + (cb.greenF() - ca.greenF()) * u),
        static_cast<float>(ca.blueF() + (cb.blueF() - ca.blueF()) * u),
        static_cast<float>(ca.alphaF() + (cb.alphaF() - ca.alphaF()) * u));
}

QFont makeMonoFont(double pixelSize, QFont::Weight weight = QFont::Medium) {
    static const QString family = []() {
        const QString preferred = QStringLiteral("JetBrainsMono Nerd Font");
        if (QFontDatabase::families().contains(preferred))
            return preferred;
        return QFontDatabase::systemFont(QFontDatabase::FixedFont).family();
    }();
    QFont f(family);
    f.setPixelSize(std::max(8, static_cast<int>(std::lround(pixelSize))));
    f.setWeight(weight);
    f.setStyleHint(QFont::Monospace);
    return f;
}

QFont makeSansFont(double pixelSize, QFont::Weight weight = QFont::DemiBold) {
    static const QString family = []() {
        const QString preferred = QStringLiteral("Inter");
        if (QFontDatabase::families().contains(preferred))
            return preferred;
        return QFontDatabase::systemFont(QFontDatabase::GeneralFont).family();
    }();
    QFont f(family);
    f.setPixelSize(std::max(9, static_cast<int>(std::lround(pixelSize))));
    f.setWeight(weight);
    return f;
}

QPainterPath buildArcPath(const QPointF &center, double rx, double ry,
                          double startAzimuthDeg, double endAzimuthDeg, int steps = 56) {
    QPainterPath path;
    if (steps < 2 || rx <= 0.0 || ry <= 0.0)
        return path;
    for (int i = 0; i <= steps; ++i) {
        const double u = static_cast<double>(i) / static_cast<double>(steps);
        const double az = (startAzimuthDeg + (endAzimuthDeg - startAzimuthDeg) * u) * kDegToRad;
        const QPointF pt(center.x() + std::sin(az) * rx,
                         center.y() - std::cos(az) * ry);
        if (i == 0)
            path.moveTo(pt);
        else
            path.lineTo(pt);
    }
    return path;
}

QPainterPath buildSectorPath(const QPointF &origin, double rx, double ry,
                             double startAzDeg, double endAzDeg, int steps = 32) {
    QPainterPath path;
    path.moveTo(origin);
    for (int i = 0; i <= steps; ++i) {
        const double u = static_cast<double>(i) / static_cast<double>(steps);
        const double az = (startAzDeg + (endAzDeg - startAzDeg) * u) * kDegToRad;
        path.lineTo(origin.x() + std::sin(az) * rx,
                    origin.y() - std::cos(az) * ry);
    }
    path.closeSubpath();
    return path;
}

void drawFeatheredBeam(QPainter *p, const QPointF &origin, double rx, double ry,
                       double azMinDeg, double azMaxDeg,
                       const QColor &innerCol, const QColor &outerCol, double intensity) {
    if (intensity <= 0.002 || rx <= 2.0 || ry <= 2.0)
        return;
    const double midAz = 0.5 * (azMinDeg + azMaxDeg);
    const double halfSpread = 0.5 * (azMaxDeg - azMinDeg);

    // Nine cosine-feathered nested angular lobes produce a seamless Gaussian volumetric
    // light beam with zero visible polygon step lines along its edges.
    constexpr int kLobeCount = 9;
    p->setPen(Qt::NoPen);
    for (int k = 0; k < kLobeCount; ++k) {
        const double u = static_cast<double>(k) / static_cast<double>(kLobeCount - 1);
        const double spreadScale = 1.12 - 0.84 * u;
        const double reachScale = 1.04 - 0.16 * u;
        const double weight = 0.075 + 0.115 * std::sin(u * kPi * 0.5);

        const double lRx = rx * reachScale;
        const double lRy = ry * reachScale;
        const double a0 = midAz - halfSpread * spreadScale;
        const double a1 = midAz + halfSpread * spreadScale;
        const QPainterPath sector = buildSectorPath(origin, lRx, lRy, a0, a1, 36);

        QRadialGradient grad(origin, std::max(lRx, lRy));
        const double a = intensity * weight;
        grad.setColorAt(0.00, withAlpha(innerCol, a * 1.15));
        grad.setColorAt(0.32, withAlpha(blendColor(innerCol, outerCol, 0.42), a * 0.78));
        grad.setColorAt(0.68, withAlpha(outerCol, a * 0.28));
        grad.setColorAt(1.00, Qt::transparent);

        p->setBrush(grad);
        p->drawPath(sector);
    }
}

bool nearlyEqual(double a, double b) {
    return std::abs(a - b) < 1e-6;
}

} // namespace

SoundstageItem::SoundstageItem(QQuickItem *parent)
    : QQuickPaintedItem(parent) {
    setAntialiasing(true);
    setMipmap(true);
    setOpaquePainting(false);
}

void SoundstageItem::setSpatialXtc(double value) {
    const double clamped = std::clamp(value, 0.0, 1.0);
    if (nearlyEqual(m_spatialXtc, clamped))
        return;
    m_spatialXtc = clamped;
    emit spatialXtcChanged();
    emit acousticMetricsChanged();
    update();
}

void SoundstageItem::setStageDepth(double value) {
    const double clamped = std::clamp(value, 0.0, 1.5);
    if (nearlyEqual(m_stageDepth, clamped))
        return;
    m_stageDepth = clamped;
    emit stageDepthChanged();
    emit acousticMetricsChanged();
    update();
}

void SoundstageItem::setBassDepth(double value) {
    const double clamped = std::clamp(value, 0.0, 1.5);
    if (nearlyEqual(m_bassDepth, clamped))
        return;
    m_bassDepth = clamped;
    emit bassDepthChanged();
    update();
}

void SoundstageItem::setWarmthBody(double value) {
    const double clamped = std::clamp(value, 0.0, 1.5);
    if (nearlyEqual(m_warmthBody, clamped))
        return;
    m_warmthBody = clamped;
    emit warmthBodyChanged();
    update();
}

void SoundstageItem::setExcursionGuard(bool value) {
    if (m_excursionGuard == value)
        return;
    m_excursionGuard = value;
    emit excursionGuardChanged();
    update();
}

void SoundstageItem::setBypassed(bool value) {
    if (m_bypassed == value)
        return;
    m_bypassed = value;
    emit bypassedChanged();
    emit acousticMetricsChanged();
    update();
}

void SoundstageItem::setBassEnergy(double value) {
    const double clamped = std::clamp(value, 0.0, 1.0);
    if (nearlyEqual(m_bassEnergy, clamped))
        return;
    m_bassEnergy = clamped;
    emit bassEnergyChanged();
    update();
}

void SoundstageItem::setMidEnergy(double value) {
    const double clamped = std::clamp(value, 0.0, 1.0);
    if (nearlyEqual(m_midEnergy, clamped))
        return;
    m_midEnergy = clamped;
    emit midEnergyChanged();
    update();
}

void SoundstageItem::setStereoWidth(double value) {
    const double clamped = std::clamp(value, 0.0, 1.0);
    if (nearlyEqual(m_stereoWidth, clamped))
        return;
    m_stereoWidth = clamped;
    emit stereoWidthChanged();
    emit acousticMetricsChanged();
    update();
}

void SoundstageItem::setPrimaryColor(const QColor &color) {
    if (!color.isValid() || m_primaryColor == color)
        return;
    m_primaryColor = color;
    emit primaryColorChanged();
    update();
}

void SoundstageItem::setSecondaryColor(const QColor &color) {
    if (!color.isValid() || m_secondaryColor == color)
        return;
    m_secondaryColor = color;
    emit secondaryColorChanged();
    update();
}

void SoundstageItem::setHighlightColor(const QColor &color) {
    if (!color.isValid() || m_highlightColor == color)
        return;
    m_highlightColor = color;
    emit highlightColorChanged();
    update();
}

void SoundstageItem::setGridColor(const QColor &color) {
    if (!color.isValid() || m_gridColor == color)
        return;
    m_gridColor = color;
    emit gridColorChanged();
    update();
}

void SoundstageItem::setTextColor(const QColor &color) {
    if (!color.isValid() || m_textColor == color)
        return;
    m_textColor = color;
    emit textColorChanged();
    update();
}

void SoundstageItem::setSurfaceColor(const QColor &color) {
    if (!color.isValid() || m_surfaceColor == color)
        return;
    m_surfaceColor = color;
    emit surfaceColorChanged();
    update();
}

void SoundstageItem::setGuardColor(const QColor &color) {
    if (!color.isValid() || m_guardColor == color)
        return;
    m_guardColor = color;
    emit guardColorChanged();
    update();
}

void SoundstageItem::setAnimationPhase(double phase) {
    double wrapped = std::fmod(phase, 1.0);
    if (wrapped < 0.0)
        wrapped += 1.0;
    if (nearlyEqual(m_animationPhase, wrapped))
        return;
    m_animationPhase = wrapped;
    emit animationPhaseChanged();
    update();
}

void SoundstageItem::setProfileLabel(const QString &label) {
    if (m_profileLabel == label)
        return;
    m_profileLabel = label;
    emit profileLabelChanged();
    emit acousticMetricsChanged();
    update();
}

void SoundstageItem::setDragging(bool active) {
    if (m_dragging == active)
        return;
    m_dragging = active;
    emit draggingChanged();
    update();
}

void SoundstageItem::setHovered(bool active) {
    if (m_hovered == active)
        return;
    m_hovered = active;
    emit hoveredChanged();
    update();
}

void SoundstageItem::setRadius(int value) {
    const int clamped = std::max(0, value);
    if (m_radius == clamped)
        return;
    m_radius = clamped;
    emit radiusChanged();
    update();
}

double SoundstageItem::virtualHalfAngleDeg() const {
    if (m_bypassed)
        return kPhysicalHalfAngleDeg;
    return kPhysicalHalfAngleDeg + m_spatialXtc * 47.8 + m_stereoWidth * 8.0;
}

QString SoundstageItem::acousticModeLabel() const {
    if (m_bypassed)
        return QStringLiteral("RAW SPEAKERS · BYPASS");
    if (!m_profileLabel.trimmed().isEmpty())
        return m_profileLabel.trimmed().toUpper();
    if (m_spatialXtc >= 0.72)
        return QStringLiteral("HOLOGRAPHIC · CINEMA");
    if (m_spatialXtc >= 0.42)
        return QStringLiteral("SPATIAL · WIDE STAGE");
    if (m_spatialXtc >= 0.14)
        return QStringLiteral("STUDIO · DEEP");
    return QStringLiteral("REFERENCE · NEARFIELD");
}

void SoundstageItem::paint(QPainter *p) {
    const double W = width();
    const double H = height();
    if (!p || W < 24.0 || H < 24.0)
        return;

    p->save();
    p->setRenderHints(QPainter::Antialiasing | QPainter::TextAntialiasing | QPainter::SmoothPixmapTransform, true);

    const double clipRadius = std::clamp(static_cast<double>(m_radius), 0.0, 24.0);
    QPainterPath clipPath;
    clipPath.addRoundedRect(QRectF(0.0, 0.0, W, H), clipRadius, clipRadius);
    p->setClipPath(clipPath);

    const double xtc = m_bypassed ? 0.0 : m_spatialXtc;
    const double depthNorm = m_bypassed ? 0.0 : std::clamp(m_stageDepth / 1.5, 0.0, 1.0);
    const double bassNorm = m_bypassed ? 0.0 : std::clamp(m_bassDepth / 1.5, 0.0, 1.0);
    const double warmthNorm = m_bypassed ? 0.0 : std::clamp(m_warmthBody / 1.5, 0.0, 1.0);
    const double bassLive = m_bypassed ? 0.0 : m_bassEnergy;
    const double midLive = m_bypassed ? 0.0 : m_midEnergy;
    const double stereoLive = m_bypassed ? 0.0 : m_stereoWidth;
    const double hoverLift = (m_hovered && !m_bypassed) ? 1.0 : 0.0;
    const double dragLift = (m_dragging && !m_bypassed) ? 1.0 : 0.0;
    const double halfAngleDeg = virtualHalfAngleDeg();
    const double phaseRad = m_animationPhase * 2.0 * kPi;

    const QColor activePrimary = m_bypassed ? blendColor(m_gridColor, m_textColor, 0.35) : m_primaryColor;
    const QColor activeSecondary = m_bypassed ? blendColor(m_gridColor, m_textColor, 0.25) : m_secondaryColor;
    const QColor activeHighlight = m_bypassed ? blendColor(m_gridColor, m_textColor, 0.45) : m_highlightColor;
    // Harmonious protective champagne-gold/accent tint for Excursion Guard (never harsh neon yellow).
    const QColor guardHaloTint = blendColor(
        m_guardColor.isValid() ? m_guardColor : QColor("#EAB308"),
        blendColor(activeHighlight, QColor("#E2E8F0"), 0.32),
        0.48);

    // -------------------------------------------------------------------------
    // Core architectural geometry (responsive & collision-free across all sizes).
    // -------------------------------------------------------------------------
    const double cx = W * 0.5;
    const bool hasHintLane = (H >= 325.0 && W >= 400.0);
    const double hintReserve = hasHintLane ? 34.0 : 4.0;
    const double specLineH = 16.0;
    const double specY = H - hintReserve - specLineH;
    const double bracketGap = 11.0;

    const double chassisW = std::clamp(W * 0.365, 144.0, std::min(W * 0.46, 278.0));
    const double chassisH = std::clamp(H * 0.132, 30.0, 52.0);
    const double chassisBottomY = specY - bracketGap;
    const double chassisTopY = chassisBottomY - chassisH;
    const QRectF chassisRect(cx - chassisW * 0.5, chassisTopY, chassisW, chassisH);

    // Speaker acoustic bar plane along the upper speaker deck of the XPS 17 9720.
    const QPointF stageOrigin(cx, chassisTopY + chassisH * 0.24);
    const double sweetSpotY = std::clamp(H * 0.22, 46.0, chassisTopY - 74.0);
    const QPointF sweetSpot(cx, sweetSpotY);
    const double fieldSpanY = std::max(52.0, stageOrigin.y() - sweetSpot.y());
    const double maxFieldRx = std::min(W * 0.455, fieldSpanY * 1.42);

    // Left / Right quad-speaker transducer coordinates inside the machined side grilles.
    const double grilleInset = chassisW * 0.036;
    const double grilleW = chassisW * 0.132;
    const QRectF leftGrille(chassisRect.left() + grilleInset, chassisTopY + chassisH * 0.13,
                            grilleW, chassisH * 0.74);
    const QRectF rightGrille(chassisRect.right() - grilleInset - grilleW, chassisTopY + chassisH * 0.13,
                             grilleW, chassisH * 0.74);

    const QPointF leftTweeter(leftGrille.center().x() - grilleW * 0.08, leftGrille.top() + leftGrille.height() * 0.27);
    const QPointF rightTweeter(rightGrille.center().x() + grilleW * 0.08, rightGrille.top() + rightGrille.height() * 0.27);
    const QPointF leftWoofer(leftGrille.center().x() + grilleW * 0.08, leftGrille.top() + leftGrille.height() * 0.72);
    const QPointF rightWoofer(rightGrille.center().x() - grilleW * 0.08, rightGrille.top() + rightGrille.height() * 0.72);
    const QPointF leftEmitter(leftGrille.center().x(), leftGrille.top() + leftGrille.height() * 0.38);
    const QPointF rightEmitter(rightGrille.center().x(), rightGrille.top() + rightGrille.height() * 0.38);

    // Phantom L' / R' soundstage orb coordinates (glide clearly outside the physical bezel).
    const double xtcEase = std::pow(xtc, 0.70);
    const double minWideX = chassisW * 0.50 + 24.0;
    const double maxWideX = std::min(W * 0.415, maxFieldRx * 0.94);
    const double orbOffsetX = (xtc > 0.03 && !m_bypassed)
        ? std::min(maxWideX, minWideX + std::max(0.0, maxWideX - minWideX) * xtcEase + stereoLive * 9.0)
        : (chassisW * 0.42);
    const double orbY = sweetSpot.y() + fieldSpanY * (0.31 - 0.10 * xtcEase);
    const QPointF leftPhantomPt(cx - orbOffsetX, orbY);
    const QPointF rightPhantomPt(cx + orbOffsetX, orbY);

    // -------------------------------------------------------------------------
    // 1. Deep Smoked Obsidian Acoustic Chamber & Ambient Atmosphere.
    // -------------------------------------------------------------------------
    {
        QLinearGradient bgGrad(0.0, 0.0, 0.0, H);
        bgGrad.setColorAt(0.00, withAlpha(m_surfaceColor.darker(138), 0.88));
        bgGrad.setColorAt(0.48, withAlpha(m_surfaceColor.darker(116), 0.82));
        bgGrad.setColorAt(1.00, withAlpha(m_surfaceColor.darker(152), 0.92));
        p->fillRect(QRectF(0.0, 0.0, W, H), bgGrad);

        // Soft upper-center volumetric atmosphere pool.
        const QPointF atmosCenter(cx, stageOrigin.y() - fieldSpanY * 0.44);
        QRadialGradient chamberGlow(atmosCenter, std::max(W, H) * 0.64);
        const double glowBoost = m_bypassed
            ? 0.025
            : (0.10 + 0.065 * xtc + 0.055 * midLive + 0.03 * hoverLift + 0.04 * dragLift);
        chamberGlow.setColorAt(0.00, withAlpha(blendColor(activePrimary, activeSecondary, 0.48), glowBoost));
        chamberGlow.setColorAt(0.45, withAlpha(activeSecondary, glowBoost * 0.40));
        chamberGlow.setColorAt(1.00, Qt::transparent);
        p->fillRect(QRectF(0.0, 0.0, W, H), chamberGlow);

        // Subtle optical corner vignette for deep studio-chamber immersion.
        QRadialGradient vignette(cx, H * 0.48, std::hypot(W * 0.56, H * 0.58));
        vignette.setColorAt(0.55, Qt::transparent);
        vignette.setColorAt(1.00, QColor(0, 0, 0, 92));
        p->fillRect(QRectF(0.0, 0.0, W, H), vignette);
    }

    // -------------------------------------------------------------------------
    // 2. Whisper-Quiet Polar Architectural Reference Field.
    // -------------------------------------------------------------------------
    {
        const double rangeFractions[3] = {0.38, 0.70, 1.00};
        for (int i = 0; i < 3; ++i) {
            const double ry = fieldSpanY * rangeFractions[i];
            const double rx = std::min(maxFieldRx * 1.02, ry * 1.16);
            const QPainterPath ring = buildArcPath(stageOrigin, rx, ry, -74.0, 74.0, 64);

            QLinearGradient ringGrad(cx - rx, stageOrigin.y() - ry, cx + rx, stageOrigin.y() - ry);
            const double a = (i == 2) ? 0.24 : 0.14;
            ringGrad.setColorAt(0.00, Qt::transparent);
            ringGrad.setColorAt(0.18, withAlpha(m_textColor, a * 0.7));
            ringGrad.setColorAt(0.50, withAlpha(m_textColor, a));
            ringGrad.setColorAt(0.82, withAlpha(m_textColor, a * 0.7));
            ringGrad.setColorAt(1.00, Qt::transparent);

            QPen ringPen(QBrush(ringGrad), i == 2 ? 0.95 : 0.75);
            if (i == 2)
                ringPen.setDashPattern({3.0, 5.0});
            p->setPen(ringPen);
            p->setBrush(Qt::NoBrush);
            p->drawPath(ring);
        }

        // Delicate radial azimuth guides (-60, -30, 0, +30, +60 deg).
        const double spokeAngles[5] = {-60.0, -30.0, 0.0, 30.0, 60.0};
        const QFont tickFont = makeMonoFont(std::clamp(W * 0.016, 8.5, 10.0), QFont::Normal);
        p->setFont(tickFont);
        const double spokeRx = std::min(maxFieldRx * 1.02, fieldSpanY * 1.16);
        for (double deg : spokeAngles) {
            const double rad = deg * kDegToRad;
            const QPointF pStart(stageOrigin.x() + std::sin(rad) * (fieldSpanY * 0.16),
                                 stageOrigin.y() - std::cos(rad) * (fieldSpanY * 0.16));
            const QPointF pEnd(stageOrigin.x() + std::sin(rad) * spokeRx,
                               stageOrigin.y() - std::cos(rad) * fieldSpanY);
            QLinearGradient spGrad(pStart, pEnd);
            const double spAlpha = (deg == 0.0) ? 0.24 : 0.13;
            spGrad.setColorAt(0.0, Qt::transparent);
            spGrad.setColorAt(0.25, withAlpha(m_textColor, spAlpha));
            spGrad.setColorAt(0.85, withAlpha(m_textColor, spAlpha * 0.8));
            spGrad.setColorAt(1.0, Qt::transparent);

            QPen spokePen(QBrush(spGrad), deg == 0.0 ? 0.95 : 0.75);
            if (deg == 0.0)
                spokePen.setDashPattern({3.5, 4.5});
            p->setPen(spokePen);
            p->drawLine(pStart, pEnd);

            if (deg != 0.0 && W >= 320.0 && H >= 195.0) {
                const double outX = (std::abs(deg) < 45.0) ? 35.0 : 25.0;
                const double outY = (std::abs(deg) < 45.0) ? 35.0 : 24.0;
                const QPointF lblPt(stageOrigin.x() + std::sin(rad) * (spokeRx + outX),
                                    stageOrigin.y() - std::cos(rad) * (fieldSpanY + outY));
                if (lblPt.x() > 24.0 && lblPt.x() < W - 24.0 && lblPt.y() > 46.0) {
                    const QString txt = (deg > 0.0 ? QStringLiteral("+") : QString()) +
                                        QString::number(static_cast<int>(deg)) + QStringLiteral("°");
                    p->setPen(withAlpha(m_textColor, 0.44));
                    p->drawText(QRectF(lblPt.x() - 18.0, lblPt.y() - 7.0, 36.0, 14.0), Qt::AlignCenter, txt);
                }
            }
        }
    }

    // -------------------------------------------------------------------------
    // 3. Layered Haas Room Depth Atmosphere & Feathered Horizon Ripples.
    // -------------------------------------------------------------------------
    if (!m_bypassed && depthNorm > 0.01) {
        const double horizonCenterY = stageOrigin.y() - fieldSpanY * 0.04;
        const double volRx = std::min(W * 0.49, (chassisW * 0.56 + fieldSpanY * 0.74 * (0.42 + 0.72 * depthNorm)) * (0.88 + 0.22 * xtc));
        const double volRy = fieldSpanY * (0.62 + 0.54 * depthNorm);
        const QPointF volCenter(cx, horizonCenterY - volRy * 0.24);
        QRadialGradient volGrad(volCenter, std::max(volRx, volRy));
        const double volAlpha = 0.065 + 0.115 * depthNorm + 0.045 * midLive;
        volGrad.setColorAt(0.00, withAlpha(blendColor(activeSecondary, activePrimary, 0.32), volAlpha));
        volGrad.setColorAt(0.55, withAlpha(activeSecondary, volAlpha * 0.42));
        volGrad.setColorAt(1.00, Qt::transparent);
        p->setPen(Qt::NoPen);
        p->setBrush(volGrad);
        p->drawEllipse(volCenter, volRx, volRy * 0.86);

        const int haloLayers = 4;
        for (int i = haloLayers; i >= 1; --i) {
            const double layerFrac = static_cast<double>(i) / static_cast<double>(haloLayers);
            const double breathe = 1.0 + 0.014 * std::sin(phaseRad - layerFrac * 1.4) + midLive * 0.03;
            const double expand = (0.38 + 0.76 * depthNorm) * (0.48 + 0.52 * layerFrac) * breathe;

            const double rx = std::min(W * 0.485, (chassisW * 0.54 + fieldSpanY * 0.64 * expand) * (0.86 + 0.24 * xtc));
            const double ryUp = fieldSpanY * (0.52 + 0.62 * depthNorm * layerFrac) * breathe;
            const QPainterPath upperHalo = buildArcPath(QPointF(cx, horizonCenterY), rx, ryUp, -78.0, 78.0, 64);

            const double strokeAlpha = (0.09 + 0.22 * depthNorm) * (1.14 - 0.58 * layerFrac) * (1.0 + 0.22 * dragLift);
            const QColor haloTint = blendColor(activeSecondary, activeHighlight, 0.28 * (1.0 - layerFrac));
            QLinearGradient upperStrokeGrad(cx - rx, horizonCenterY, cx + rx, horizonCenterY);
            upperStrokeGrad.setColorAt(0.00, Qt::transparent);
            upperStrokeGrad.setColorAt(0.18, withAlpha(haloTint, strokeAlpha * 0.65));
            upperStrokeGrad.setColorAt(0.50, withAlpha(haloTint, strokeAlpha));
            upperStrokeGrad.setColorAt(0.82, withAlpha(haloTint, strokeAlpha * 0.65));
            upperStrokeGrad.setColorAt(1.00, Qt::transparent);

            QPen haloPen(QBrush(upperStrokeGrad), i == haloLayers ? 1.15 : 0.85);
            if (i == haloLayers)
                haloPen.setDashPattern({4.0, 5.0});
            p->setPen(haloPen);
            p->setBrush(Qt::NoBrush);
            p->drawPath(upperHalo);
        }
    }

    // -------------------------------------------------------------------------
    // 4. Lush Feathered Volumetric Acoustic Projection Beams (L & R Drivers)
    //    + Translucent Concentric Wavefront Ripples.
    // -------------------------------------------------------------------------
    {
        const double beamRy = fieldSpanY * (1.06 + 0.14 * depthNorm);
        const double beamRx = std::min(maxFieldRx * 1.06, beamRy * (1.00 + 0.34 * xtc));
        const double beamPower = m_bypassed
            ? 0.07
            : (0.20 + 0.12 * xtc + 0.09 * midLive + 0.05 * hoverLift + 0.08 * dragLift);

        // Dual L & R volumetric driver cones radiating cleanly from each speaker grille.
        const double outerBeamAz = std::clamp(halfAngleDeg * 1.05, 22.0, 72.0);
        const double crossCenterAz = m_bypassed ? 12.0 : (18.0 + 10.0 * xtc);
        drawFeatheredBeam(p, leftEmitter, beamRx * 0.96, beamRy * 1.04,
                          -outerBeamAz, crossCenterAz,
                          activePrimary, activeSecondary, beamPower);
        drawFeatheredBeam(p, rightEmitter, beamRx * 0.96, beamRy * 1.04,
                          -crossCenterAz, outerBeamAz,
                          activeSecondary, activePrimary, beamPower);

        // Warmth & Body mid-band acoustic bloom in the heart of the soundstage.
        if (!m_bypassed && warmthNorm > 0.02) {
            const QPointF warmthCenter(cx, stageOrigin.y() - fieldSpanY * 0.38);
            const double warmthR = fieldSpanY * (0.30 + 0.22 * warmthNorm) * (1.0 + 0.10 * midLive);
            QRadialGradient warmthGrad(warmthCenter, warmthR);
            const double wAlpha = 0.065 + 0.105 * warmthNorm + 0.06 * midLive;
            warmthGrad.setColorAt(0.00, withAlpha(blendColor(activePrimary, activeHighlight, 0.38), wAlpha));
            warmthGrad.setColorAt(0.55, withAlpha(activePrimary, wAlpha * 0.32));
            warmthGrad.setColorAt(1.00, Qt::transparent);
            p->setPen(Qt::NoPen);
            p->setBrush(warmthGrad);
            p->drawEllipse(warmthCenter, warmthR * 1.24, warmthR * 0.72);
        }

        // Translucent expanding concentric wavefront ripples (silky feathered ends, zero blunt caps).
        const int waveCount = 6;
        const double innerWaveRy = fieldSpanY * 0.15;
        const double outerWaveRy = fieldSpanY * (1.05 + 0.10 * depthNorm);
        for (int i = 0; i < waveCount; ++i) {
            const double t = m_bypassed
                ? (static_cast<double>(i) + 0.5) / static_cast<double>(waveCount)
                : std::fmod(static_cast<double>(i) / static_cast<double>(waveCount) + m_animationPhase, 1.0);
            const double ry = innerWaveRy + t * (outerWaveRy - innerWaveRy);
            const double rx = std::min(maxFieldRx * 1.05, ry * (0.98 + 0.36 * xtc + 0.08 * stereoLive));
            const double arcHalfDeg = kPhysicalHalfAngleDeg * 0.95
                                    + (halfAngleDeg - kPhysicalHalfAngleDeg * 0.95) * std::pow(t, 0.62);

            const double env = std::sin(std::clamp(t, 0.0, 1.0) * kPi);
            const double baseAlpha = m_bypassed
                ? (0.10 + 0.14 * env)
                : (0.16 + 0.56 * env + 0.16 * midLive + 0.08 * hoverLift + 0.12 * dragLift);

            const QPainterPath waveArc = buildArcPath(stageOrigin, rx, ry, -arcHalfDeg, arcHalfDeg, 64);
            const double xSpan = std::max(8.0, std::sin(arcHalfDeg * kDegToRad) * rx);

            QLinearGradient arcGrad(cx - xSpan, stageOrigin.y() - ry, cx + xSpan, stageOrigin.y() - ry);
            const QColor sideCol = blendColor(activeSecondary, activePrimary, 0.30);
            const QColor crestCol = blendColor(activePrimary, activeHighlight, 0.42 + 0.25 * (1.0 - t));
            arcGrad.setColorAt(0.00, Qt::transparent);
            arcGrad.setColorAt(0.16, withAlpha(sideCol, baseAlpha * 0.72));
            arcGrad.setColorAt(0.50, withAlpha(crestCol, std::min(1.0, baseAlpha * 1.05)));
            arcGrad.setColorAt(0.84, withAlpha(sideCol, baseAlpha * 0.72));
            arcGrad.setColorAt(1.00, Qt::transparent);

            p->setBrush(Qt::NoBrush);
            if (!m_bypassed) {
                // Wide ultra-soft volumetric ripple bloom.
                p->setPen(QPen(QBrush(arcGrad), 7.5 + 2.0 * midLive, Qt::SolidLine, Qt::RoundCap));
                p->setOpacity(0.11);
                p->drawPath(waveArc);

                // Inner luminous aura.
                p->setPen(QPen(QBrush(arcGrad), 3.6 + 1.1 * midLive, Qt::SolidLine, Qt::RoundCap));
                p->setOpacity(0.24);
                p->drawPath(waveArc);
                p->setOpacity(1.0);
            }

            // Crisp translucent wavefront crest.
            p->setPen(QPen(QBrush(arcGrad), m_bypassed ? 0.95 : (1.35 + 0.40 * env), Qt::SolidLine, Qt::RoundCap));
            p->drawPath(waveArc);
        }

        // Delicate dual-tweeter micro-ripples radiating near each physical driver grille.
        if (!m_bypassed) {
            for (int side = 0; side < 2; ++side) {
                const QPointF src = (side == 0) ? leftTweeter : rightTweeter;
                const double dirBias = (side == 0) ? -18.0 : 18.0;
                for (int r = 0; r < 2; ++r) {
                    const double t = std::fmod(m_animationPhase + r * 0.5 + 0.18, 1.0);
                    const double rad = 11.0 + t * (fieldSpanY * 0.34);
                    const double alpha = std::sin(t * kPi) * (0.22 + 0.18 * midLive);
                    const QPainterPath subWave = buildArcPath(src, rad, rad, dirBias - 34.0, dirBias + 34.0, 24);
                    p->setPen(QPen(withAlpha(activeSecondary, alpha), 0.95, Qt::SolidLine, Qt::RoundCap));
                    p->setBrush(Qt::NoBrush);
                    p->drawPath(subWave);
                }
            }
        }
    }

    // -------------------------------------------------------------------------
    // 5. Pulsing Sub-Bass Floor Glow & Refined Protective Woofer Halo.
    //    Clipped cleanly above the footer spec text so floor waves never cut text.
    // -------------------------------------------------------------------------
    const QPointF wooferCore(cx, chassisTopY + chassisH * 0.48);
    if (!m_bypassed && (bassNorm > 0.01 || bassLive > 0.01)) {
        p->save();
        p->setClipRect(QRectF(0.0, 0.0, W, specY - 2.0), Qt::IntersectClip);

        const double pulse = 1.0 + bassLive * 0.24 + 0.03 * std::sin(phaseRad);
        const double bassRx = (chassisW * 0.48 + fieldSpanY * 0.24 * bassNorm) * pulse;
        const double bassRy = std::min((chassisH * 0.62 + fieldSpanY * 0.14 * bassNorm) * pulse,
                                       chassisH * 1.15);

        QRadialGradient bassGrad(wooferCore, std::max(bassRx, bassRy));
        const double baseAlpha = std::clamp(0.14 + 0.20 * bassNorm + 0.22 * bassLive, 0.0, 0.48);
        bassGrad.setColorAt(0.00, withAlpha(activeHighlight, baseAlpha * 0.88));
        bassGrad.setColorAt(0.32, withAlpha(activePrimary, baseAlpha * 0.76));
        bassGrad.setColorAt(0.68, withAlpha(activePrimary, baseAlpha * 0.22));
        bassGrad.setColorAt(1.00, Qt::transparent);

        p->setPen(Qt::NoPen);
        p->setBrush(bassGrad);
        p->drawEllipse(wooferCore, bassRx, bassRy);

        // Two silky concentric dual-woofer sub-bass pressure ripples hugging the deck.
        for (int rIdx = 0; rIdx < 2; ++rIdx) {
            const double t = std::fmod(m_animationPhase + rIdx * 0.5, 1.0);
            const double ringScale = 0.48 + 0.44 * t;
            const double ringAlpha = std::sin(t * kPi) * (0.13 + 0.16 * bassNorm + 0.20 * bassLive);
            p->setPen(QPen(withAlpha(activePrimary, ringAlpha), 1.0));
            p->setBrush(Qt::NoBrush);
            p->drawEllipse(wooferCore, bassRx * ringScale, bassRy * ringScale * 0.82);
        }
        p->restore();
    }

    // Refined translucent Excursion Guard protective halo contour around the woofer floor.
    if (m_excursionGuard && !m_bypassed) {
        const double guardPulse = 1.0 + 0.016 * std::sin(phaseRad * 2.0) + bassLive * 0.035;
        const double guardRx = (chassisW * 0.55 + 11.0) * guardPulse;
        const double guardRy = (chassisH * 0.59 + 8.5) * guardPulse;

        // Soft feathered protective glow contour (refined, zero harsh yellow oval).
        p->setBrush(Qt::NoBrush);
        p->setPen(QPen(withAlpha(guardHaloTint, 0.09 + 0.10 * bassLive), 5.0));
        p->drawEllipse(wooferCore, guardRx, guardRy);

        p->setPen(QPen(withAlpha(guardHaloTint, 0.34 + 0.16 * bassLive), 1.0));
        p->drawEllipse(wooferCore, guardRx, guardRy);

        // Subtle left/right precision excursion caliper ticks.
        p->setPen(QPen(withAlpha(guardHaloTint, 0.58 + 0.22 * bassLive), 1.3, Qt::SolidLine, Qt::RoundCap));
        p->drawLine(QPointF(wooferCore.x() - guardRx - 3.5, wooferCore.y()),
                    QPointF(wooferCore.x() - guardRx + 2.5, wooferCore.y()));
        p->drawLine(QPointF(wooferCore.x() + guardRx - 2.5, wooferCore.y()),
                    QPointF(wooferCore.x() + guardRx + 3.5, wooferCore.y()));
    }

    // -------------------------------------------------------------------------
    // 6. Sculpted Luminous L' / R' Phantom Soundstage Orbs & Sleek Connecting
    //    Arc Sweeping Through the Centered 55 cm Sweet Spot Beacon.
    // -------------------------------------------------------------------------
    if (!m_bypassed && xtc > 0.03) {
        const double nodeAlpha = std::clamp(0.45 + 0.52 * xtcEase + 0.12 * stereoLive + 0.10 * hoverLift, 0.0, 1.0);

        // Sleek glowing soundstage arc connecting L' -> Sweet Spot -> R'.
        // Control point chosen so the quadratic curve passes symmetrically through sweetSpot at t=0.5.
        QPainterPath stageArc;
        stageArc.moveTo(leftPhantomPt);
        const QPointF arcCtrl(cx, 2.0 * sweetSpot.y() - orbY);
        stageArc.quadTo(arcCtrl, rightPhantomPt);

        QLinearGradient connGrad(leftPhantomPt.x(), sweetSpot.y(), rightPhantomPt.x(), sweetSpot.y());
        connGrad.setColorAt(0.00, withAlpha(activePrimary, nodeAlpha * 0.78));
        connGrad.setColorAt(0.25, withAlpha(activeSecondary, nodeAlpha * 0.88));
        connGrad.setColorAt(0.50, withAlpha(activeHighlight, nodeAlpha * 0.96));
        connGrad.setColorAt(0.75, withAlpha(activeSecondary, nodeAlpha * 0.88));
        connGrad.setColorAt(1.00, withAlpha(activePrimary, nodeAlpha * 0.78));

        p->setBrush(Qt::NoBrush);
        p->setPen(QPen(QBrush(connGrad), 6.5 + 1.5 * dragLift, Qt::SolidLine, Qt::RoundCap));
        p->setOpacity(0.16);
        p->drawPath(stageArc);

        p->setPen(QPen(QBrush(connGrad), 3.0, Qt::SolidLine, Qt::RoundCap));
        p->setOpacity(0.32);
        p->drawPath(stageArc);

        p->setOpacity(1.0);
        p->setPen(QPen(QBrush(connGrad), 1.45 + 0.35 * dragLift, Qt::SolidLine, Qt::RoundCap));
        p->drawPath(stageArc);

        // Delicate projection filaments arcing smoothly from physical L/R tweeters out to L'/R'.
        const QFont phantomFont = makeSansFont(10.0, QFont::Bold);
        p->setFont(phantomFont);

        for (int side = 0; side < 2; ++side) {
            const double sign = (side == 0) ? -1.0 : 1.0;
            const QPointF phantomPt = (side == 0) ? leftPhantomPt : rightPhantomPt;
            const QPointF physSrc = (side == 0) ? leftTweeter : rightTweeter;
            const QColor orbCoreTint = (side == 0)
                ? blendColor(activePrimary, activeHighlight, 0.35)
                : blendColor(activeSecondary, activeHighlight, 0.35);
            const QColor orbHaloTint = (side == 0) ? activePrimary : activeSecondary;

            // Curved projection light filament from physical speaker to virtual phantom speaker.
            QPainterPath proj;
            proj.moveTo(physSrc);
            const QPointF ctrl((physSrc.x() + phantomPt.x()) * 0.5 + sign * (14.0 + 22.0 * xtc),
                               (physSrc.y() + phantomPt.y()) * 0.5 + 8.0);
            proj.quadTo(ctrl, phantomPt);

            QLinearGradient projGrad(physSrc, phantomPt);
            projGrad.setColorAt(0.00, withAlpha(orbHaloTint, 0.10));
            projGrad.setColorAt(0.55, withAlpha(orbHaloTint, 0.28 + 0.16 * xtc));
            projGrad.setColorAt(1.00, withAlpha(activeHighlight, 0.44 + 0.16 * xtc));
            QPen projPen(QBrush(projGrad), 1.05);
            projPen.setDashPattern({2.5, 4.5});
            p->setPen(projPen);
            p->setBrush(Qt::NoBrush);
            p->drawPath(proj);

            // Multi-layer volumetric outer orb bloom.
            const double bloomR = 23.0 + 5.0 * stereoLive + 4.0 * dragLift;
            QRadialGradient pGlow(phantomPt, bloomR);
            pGlow.setColorAt(0.00, withAlpha(activeHighlight, nodeAlpha * 0.65));
            pGlow.setColorAt(0.35, withAlpha(orbHaloTint, nodeAlpha * 0.36));
            pGlow.setColorAt(0.72, withAlpha(orbHaloTint, nodeAlpha * 0.10));
            pGlow.setColorAt(1.00, Qt::transparent);
            p->setPen(Qt::NoPen);
            p->setBrush(pGlow);
            p->drawEllipse(phantomPt, bloomR, bloomR);

            // Delicate orbiting acoustic phase ring.
            const double ringR = 11.0 + 1.2 * std::sin(phaseRad + side * kPi);
            p->setPen(QPen(withAlpha(orbCoreTint, nodeAlpha * 0.45), 0.9));
            p->setBrush(Qt::NoBrush);
            p->drawEllipse(phantomPt, ringR, ringR);

            // Sculpted 3D luminous glass orb body.
            const double orbR = 7.2 + 0.8 * dragLift;
            QRadialGradient orbGrad(phantomPt.x() - orbR * 0.30, phantomPt.y() - orbR * 0.30, orbR * 1.35);
            orbGrad.setColorAt(0.00, withAlpha(QColor("#FFFFFF"), nodeAlpha * 0.92));
            orbGrad.setColorAt(0.32, withAlpha(orbCoreTint, nodeAlpha * 0.94));
            orbGrad.setColorAt(0.78, withAlpha(orbHaloTint, nodeAlpha * 0.72));
            orbGrad.setColorAt(1.00, withAlpha(m_surfaceColor.darker(140), nodeAlpha * 0.85));
            p->setPen(QPen(withAlpha(QColor("#FFFFFF"), nodeAlpha * 0.45), 1.0));
            p->setBrush(orbGrad);
            p->drawEllipse(phantomPt, orbR, orbR);

            // Radiant inner specular core dot.
            p->setPen(Qt::NoPen);
            p->setBrush(withAlpha(QColor("#FFFFFF"), nodeAlpha * 0.95));
            p->drawEllipse(QPointF(phantomPt.x() - 1.4, phantomPt.y() - 1.4), 1.9, 1.9);

            // Crisp outboard L' / R' badge pill for effortless clarity.
            const QString lbl = (side == 0) ? QStringLiteral("L′") : QStringLiteral("R′");
            const double lblW = 20.0;
            const double lblH = 16.0;
            const double lblX = (side == 0) ? (phantomPt.x() - orbR - lblW - 5.0) : (phantomPt.x() + orbR + 5.0);
            if (lblX > 6.0 && lblX + lblW < W - 6.0) {
                const QRectF lblRect(lblX, phantomPt.y() - lblH * 0.5, lblW, lblH);
                p->setPen(QPen(withAlpha(orbHaloTint, 0.36), 0.85));
                p->setBrush(withAlpha(m_surfaceColor.darker(150), 0.78));
                p->drawRoundedRect(lblRect, lblH * 0.5, lblH * 0.5);
                p->setPen(withAlpha(activeHighlight, nodeAlpha * 0.96));
                p->drawText(lblRect, Qt::AlignCenter, lbl);
            }
        }
    }

    // -------------------------------------------------------------------------
    // 7. Centered 55 cm Sweet Spot Listener Beacon (Apple Spatial Style).
    // -------------------------------------------------------------------------
    {
        // Volumetric halo bloom behind listener sweet spot.
        const double sweetGlowR = 28.0 + 10.0 * midLive + 5.0 * hoverLift + 8.0 * dragLift;
        QRadialGradient sweetGlow(sweetSpot, sweetGlowR);
        sweetGlow.setColorAt(0.00, withAlpha(activeHighlight, m_bypassed ? 0.12 : (0.34 + 0.22 * midLive)));
        sweetGlow.setColorAt(0.48, withAlpha(activeSecondary, m_bypassed ? 0.05 : 0.14));
        sweetGlow.setColorAt(1.00, Qt::transparent);
        p->setPen(Qt::NoPen);
        p->setBrush(sweetGlow);
        p->drawEllipse(sweetSpot, sweetGlowR, sweetGlowR);

        // Live expanding acoustic lock ripple ring.
        if (!m_bypassed) {
            const double rippleT = std::fmod(m_animationPhase + 0.35, 1.0);
            const double rippleR = 13.0 + rippleT * (16.0 + 9.0 * stereoLive);
            p->setPen(QPen(withAlpha(activeHighlight, std::sin(rippleT * kPi) * (0.30 + 0.24 * midLive)), 1.0));
            p->setBrush(Qt::NoBrush);
            p->drawEllipse(sweetSpot, rippleR, rippleR);
        }

        // Sculpted dark smoked-glass circular beacon crest with top Fresnel catch-light.
        const double headR = 11.0;
        QRadialGradient crestGrad(sweetSpot.x() - 3.0, sweetSpot.y() - 3.5, headR * 1.45);
        crestGrad.setColorAt(0.00, withAlpha(blendColor(m_surfaceColor, QColor("#FFFFFF"), 0.16), 0.92));
        crestGrad.setColorAt(0.65, withAlpha(m_surfaceColor.darker(120), 0.90));
        crestGrad.setColorAt(1.00, withAlpha(m_surfaceColor.darker(155), 0.95));

        QLinearGradient crestRim(sweetSpot.x(), sweetSpot.y() - headR, sweetSpot.x(), sweetSpot.y() + headR);
        crestRim.setColorAt(0.0, withAlpha(QColor("#FFFFFF"), m_bypassed ? 0.22 : 0.45));
        crestRim.setColorAt(0.5, withAlpha(activeHighlight, m_bypassed ? 0.20 : 0.65));
        crestRim.setColorAt(1.0, withAlpha(activePrimary, m_bypassed ? 0.16 : 0.45));

        p->setPen(QPen(QBrush(crestRim), 1.35));
        p->setBrush(crestGrad);
        p->drawEllipse(sweetSpot, headR, headR * 0.94);

        // Minimalist binaural ear-axis arcs flanking the listener crest.
        p->setPen(QPen(withAlpha(activeHighlight, m_bypassed ? 0.35 : 0.88), 1.65, Qt::SolidLine, Qt::RoundCap));
        p->setBrush(Qt::NoBrush);
        p->drawArc(QRectF(sweetSpot.x() - headR - 4.5, sweetSpot.y() - 6.0, 6.5, 12.0), 112 * 16, 136 * 16);
        p->drawArc(QRectF(sweetSpot.x() + headR - 2.0, sweetSpot.y() - 6.0, 6.5, 12.0), -68 * 16, 136 * 16);

        // Downward acoustic orientation chevron facing the XPS 17 speakers.
        QPainterPath facing;
        facing.moveTo(sweetSpot.x() - 3.4, sweetSpot.y() + headR - 0.5);
        facing.lineTo(sweetSpot.x(), sweetSpot.y() + headR + 3.6);
        facing.lineTo(sweetSpot.x() + 3.4, sweetSpot.y() + headR - 0.5);
        p->setPen(QPen(withAlpha(activePrimary, m_bypassed ? 0.40 : 0.92), 1.4, Qt::SolidLine, Qt::RoundCap, Qt::RoundJoin));
        p->drawPath(facing);

        // Radiant sweet-spot focus core.
        p->setPen(Qt::NoPen);
        p->setBrush(withAlpha(activeHighlight, m_bypassed ? 0.50 : 0.98));
        p->drawEllipse(sweetSpot, 2.7, 2.7);
        p->setBrush(withAlpha(QColor("#FFFFFF"), m_bypassed ? 0.45 : 0.90));
        p->drawEllipse(QPointF(sweetSpot.x() - 0.6, sweetSpot.y() - 0.6), 1.1, 1.1);

        // Unobstructed frosted "55 cm" micro-pill tucked cleanly below the beacon.
        if (fieldSpanY >= 74.0) {
            const QRectF distPill(cx - 24.0, sweetSpot.y() + headR + 8.0, 48.0, 16.0);
            p->setPen(QPen(withAlpha(QColor("#FFFFFF"), 0.12), 0.85));
            p->setBrush(withAlpha(m_surfaceColor.darker(155), 0.82));
            p->drawRoundedRect(distPill, 8.0, 8.0);

            p->setFont(makeMonoFont(9.0, QFont::DemiBold));
            p->setPen(withAlpha(m_textColor, 0.74));
            p->drawText(distPill, Qt::AlignCenter, QStringLiteral("55 cm"));
        }
    }

    // -------------------------------------------------------------------------
    // 8. Interactive Drag Guides (visible when dragging directly on the stage).
    // -------------------------------------------------------------------------
    if (m_dragging && !m_bypassed) {
        const double guideY = orbY;
        const double xSpan = orbOffsetX - 14.0;
        if (xSpan > 24.0) {
            QPen dragPen(withAlpha(activeHighlight, 0.48), 1.0, Qt::DashLine);
            p->setPen(dragPen);
            p->drawLine(QPointF(cx - xSpan, guideY), QPointF(cx + xSpan, guideY));

            p->setPen(QPen(withAlpha(activeHighlight, 0.88), 1.4, Qt::SolidLine, Qt::RoundCap, Qt::RoundJoin));
            p->drawLine(QPointF(cx - xSpan + 5.0, guideY - 3.5), QPointF(cx - xSpan, guideY));
            p->drawLine(QPointF(cx - xSpan + 5.0, guideY + 3.5), QPointF(cx - xSpan, guideY));
            p->drawLine(QPointF(cx + xSpan - 5.0, guideY - 3.5), QPointF(cx + xSpan, guideY));
            p->drawLine(QPointF(cx + xSpan - 5.0, guideY + 3.5), QPointF(cx + xSpan, guideY));
        }
    }

    // -------------------------------------------------------------------------
    // 9. Sculpted Dark-Anodized CNC Aluminum Dell XPS 17 9720 Deck (Bottom).
    // -------------------------------------------------------------------------
    {
        // Multi-layered soft ambient occlusion grounding shadow beneath chassis.
        p->setPen(Qt::NoPen);
        p->setBrush(QColor(0, 0, 0, 72));
        p->drawRoundedRect(chassisRect.adjusted(-4.0, 3.0, 4.0, 7.0), 10.0, 10.0);
        p->setBrush(QColor(0, 0, 0, 130));
        p->drawRoundedRect(chassisRect.adjusted(-1.5, 1.5, 1.5, 3.5), 7.5, 7.5);

        // Brushed dark-anodized carbon-aluminum deck gradient with subtle directional sheen.
        QLinearGradient deckGrad(chassisRect.topLeft(), chassisRect.bottomRight());
        deckGrad.setColorAt(0.00, blendColor(m_surfaceColor, QColor("#363338"), 0.52));
        deckGrad.setColorAt(0.38, blendColor(m_surfaceColor, QColor("#212025"), 0.65));
        deckGrad.setColorAt(0.75, blendColor(m_surfaceColor, QColor("#151418"), 0.78));
        deckGrad.setColorAt(1.00, blendColor(m_surfaceColor, QColor("#0E0D11"), 0.86));

        // Diamond-cut chamfer aluminum edge catch-light (crisp top rim, shaded base).
        QLinearGradient rimGrad(chassisRect.topLeft(), chassisRect.bottomLeft());
        rimGrad.setColorAt(0.00, withAlpha(QColor("#FFFFFF"), 0.36));
        rimGrad.setColorAt(0.28, withAlpha(m_textColor, 0.22));
        rimGrad.setColorAt(0.75, withAlpha(m_gridColor, 0.75));
        rimGrad.setColorAt(1.00, withAlpha(QColor("#FFFFFF"), 0.09));

        p->setPen(QPen(QBrush(rimGrad), 1.35));
        p->setBrush(deckGrad);
        p->drawRoundedRect(chassisRect, 7.0, 7.0);

        // Fine top bevel specular catch-light hairline just inside the front edge.
        p->setPen(QPen(withAlpha(QColor("#FFFFFF"), 0.14), 0.75));
        p->drawLine(QPointF(chassisRect.left() + 8.0, chassisRect.top() + 1.2),
                    QPointF(chassisRect.right() - 8.0, chassisRect.top() + 1.2));

        // Brushed aluminum horizontal micro-sheen bands across the anodized deck.
        {
            QLinearGradient sheenGrad(chassisRect.left(), chassisRect.center().y(),
                                      chassisRect.right(), chassisRect.center().y());
            sheenGrad.setColorAt(0.00, Qt::transparent);
            sheenGrad.setColorAt(0.25, withAlpha(QColor("#FFFFFF"), 0.045));
            sheenGrad.setColorAt(0.50, withAlpha(QColor("#FFFFFF"), 0.075));
            sheenGrad.setColorAt(0.75, withAlpha(QColor("#FFFFFF"), 0.045));
            sheenGrad.setColorAt(1.00, Qt::transparent);
            p->setPen(QPen(QBrush(sheenGrad), 0.75));
            p->drawLine(QPointF(chassisRect.left() + 6.0, chassisTopY + chassisH * 0.34),
                        QPointF(chassisRect.right() - 6.0, chassisTopY + chassisH * 0.34));
        }

        // Precision machined display-hinge accent along the rear (bottom) deck edge.
        const QRectF hingeBar(cx - chassisW * 0.35, chassisRect.bottom() - 3.2, chassisW * 0.70, 2.2);
        QLinearGradient hingeGrad(hingeBar.left(), hingeBar.top(), hingeBar.right(), hingeBar.top());
        hingeGrad.setColorAt(0.00, withAlpha(QColor("#FFFFFF"), 0.05));
        hingeGrad.setColorAt(0.50, withAlpha(QColor("#FFFFFF"), 0.24));
        hingeGrad.setColorAt(1.00, withAlpha(QColor("#FFFFFF"), 0.05));
        p->setPen(Qt::NoPen);
        p->setBrush(hingeGrad);
        p->drawRoundedRect(hingeBar, 1.1, 1.1);

        // Centered recessed precision chiclet keyboard bay + subtle key grid micro-contours.
        const double kbLeft = leftGrille.right() + chassisW * 0.032;
        const double kbRight = rightGrille.left() - chassisW * 0.032;
        const QRectF kbRect(kbLeft, chassisTopY + chassisH * 0.41,
                            std::max(12.0, kbRight - kbLeft), chassisH * 0.45);
        p->setPen(QPen(withAlpha(QColor("#FFFFFF"), 0.11), 0.75));
        p->setBrush(withAlpha(QColor("#070709"), 0.68));
        p->drawRoundedRect(kbRect, 2.5, 2.5);

        // Crisp subtle key rows & columns micro-contours.
        p->setPen(QPen(withAlpha(QColor("#FFFFFF"), 0.085), 0.65));
        for (int row = 1; row <= 3; ++row) {
            const double ry = kbRect.top() + kbRect.height() * (static_cast<double>(row) / 4.0);
            p->drawLine(QPointF(kbRect.left() + 2.5, ry), QPointF(kbRect.right() - 2.5, ry));
        }
        p->setPen(QPen(withAlpha(QColor("#FFFFFF"), 0.055), 0.6));
        const int keyCols = 11;
        for (int col = 1; col < keyCols; ++col) {
            const double kx = kbRect.left() + kbRect.width() * (static_cast<double>(col) / static_cast<double>(keyCols));
            p->drawLine(QPointF(kx, kbRect.top() + 2.0), QPointF(kx, kbRect.bottom() - 2.0));
        }

        // Precision machined glass trackpad on the front palm-rest edge.
        const double padW = kbRect.width() * 0.38;
        const double padH = chassisH * 0.24;
        const QRectF padRect(cx - padW * 0.5, chassisTopY + chassisH * 0.11, padW, padH);
        QLinearGradient padGrad(padRect.topLeft(), padRect.bottomRight());
        padGrad.setColorAt(0.0, withAlpha(QColor("#FFFFFF"), 0.08));
        padGrad.setColorAt(1.0, withAlpha(QColor("#000000"), 0.24));
        p->setPen(QPen(withAlpha(QColor("#FFFFFF"), 0.16), 0.75));
        p->setBrush(padGrad);
        p->drawRoundedRect(padRect, 2.2, 2.2);

        // Machined Left & Right Top-Firing CNC Speaker Grille Bays.
        for (const QRectF &grille : {leftGrille, rightGrille}) {
            p->setPen(QPen(withAlpha(QColor("#FFFFFF"), 0.16), 0.8));
            p->setBrush(withAlpha(QColor("#07080B"), 0.82));
            p->drawRoundedRect(grille, 3.0, 3.0);

            // Fine CNC acoustic grille micro-perforations.
            p->setPen(QPen(withAlpha(QColor("#FFFFFF"), 0.11), 0.6));
            const int slits = 7;
            for (int s = 1; s < slits; ++s) {
                const double sy = grille.top() + grille.height() * (static_cast<double>(s) / static_cast<double>(slits));
                p->drawLine(QPointF(grille.left() + 2.2, sy), QPointF(grille.right() - 2.2, sy));
            }
        }

        // Glowing Dual Tweeter Silk-Dome Drivers (upper-outer, mid-reactive).
        for (const QPointF &tw : {leftTweeter, rightTweeter}) {
            const double twGlowR = 9.5 + 4.5 * midLive;
            QRadialGradient twGrad(tw, twGlowR);
            twGrad.setColorAt(0.00, withAlpha(activeHighlight, m_bypassed ? 0.30 : (0.88 + 0.12 * midLive)));
            twGrad.setColorAt(0.42, withAlpha(activeSecondary, m_bypassed ? 0.10 : 0.48));
            twGrad.setColorAt(1.00, Qt::transparent);
            p->setPen(Qt::NoPen);
            p->setBrush(twGrad);
            p->drawEllipse(tw, twGlowR, twGlowR);

            // Machined concentric tweeter dome ring.
            p->setPen(QPen(withAlpha(activeSecondary, m_bypassed ? 0.40 : 0.92), 1.0));
            p->setBrush(withAlpha(activeHighlight, m_bypassed ? 0.35 : 0.92));
            p->drawEllipse(tw, 2.7, 2.7);
            p->setPen(Qt::NoPen);
            p->setBrush(withAlpha(QColor("#FFFFFF"), m_bypassed ? 0.35 : 0.90));
            p->drawEllipse(tw, 1.0, 1.0);
        }

        // Glowing Dual Woofer Coherent Cones (lower-inner, live bass-reactive glow).
        for (const QPointF &wf : {leftWoofer, rightWoofer}) {
            const double wfScale = 1.0 + 0.24 * bassLive + 0.10 * bassNorm;
            const double wfGlowR = 13.0 * wfScale;
            QRadialGradient wfGrad(wf, wfGlowR);
            wfGrad.setColorAt(0.00, withAlpha(activeHighlight, m_bypassed ? 0.28 : (0.85 + 0.15 * bassLive)));
            wfGrad.setColorAt(0.38, withAlpha(activePrimary, m_bypassed ? 0.12 : (0.58 + 0.26 * bassLive)));
            wfGrad.setColorAt(0.75, withAlpha(activePrimary, m_bypassed ? 0.03 : 0.16));
            wfGrad.setColorAt(1.00, Qt::transparent);
            p->setPen(Qt::NoPen);
            p->setBrush(wfGrad);
            p->drawEllipse(wf, wfGlowR, wfGlowR);

            // Sculpted woofer surround ring + bright central phase plug.
            const double coneR = 4.1 * std::min(1.18, wfScale);
            p->setPen(QPen(withAlpha(activePrimary, m_bypassed ? 0.42 : 0.95), 1.25));
            p->setBrush(withAlpha(blendColor(activePrimary, activeHighlight, 0.35), m_bypassed ? 0.25 : 0.68));
            p->drawEllipse(wf, coneR, coneR);

            p->setPen(Qt::NoPen);
            p->setBrush(withAlpha(activeHighlight, m_bypassed ? 0.40 : 0.95));
            p->drawEllipse(wf, 1.5, 1.5);
        }

        // Clean L / R chassis flank indicators.
        p->setFont(makeMonoFont(9.0, QFont::DemiBold));
        p->setPen(withAlpha(m_textColor, 0.56));
        p->drawText(QRectF(chassisRect.left() - 17.0, chassisRect.center().y() - 7.0, 14.0, 14.0),
                    Qt::AlignCenter, QStringLiteral("L"));
        p->drawText(QRectF(chassisRect.right() + 3.0, chassisRect.center().y() - 7.0, 14.0, 14.0),
                    Qt::AlignCenter, QStringLiteral("R"));

        // Precision CAD "34 cm" span hairline directly beneath the speaker array.
        const double bracketY = chassisRect.bottom() + 6.0;
        p->setPen(QPen(withAlpha(m_textColor, 0.24), 0.85));
        p->drawLine(QPointF(leftGrille.center().x(), bracketY), QPointF(rightGrille.center().x(), bracketY));
        p->drawLine(QPointF(leftGrille.center().x(), bracketY - 2.2), QPointF(leftGrille.center().x(), bracketY + 2.2));
        p->drawLine(QPointF(rightGrille.center().x(), bracketY - 2.2), QPointF(rightGrille.center().x(), bracketY + 2.2));
    }

    // -------------------------------------------------------------------------
    // 10. Refined Frosted Liquid-Glass HUD Capsule Pills & Spec Callout.
    // -------------------------------------------------------------------------
    {
        const double hudPadX = 14.0;
        const double hudPadY = 12.0;
        const double pillH = 24.0;
        const double pillR = pillH * 0.5;

        // Top-Left: Active Profile Mode smoked-glass capsule pill + aperture readout.
        const QString modeText = acousticModeLabel();
        const QFont badgeFont = makeMonoFont(9.5, QFont::DemiBold);
        p->setFont(badgeFont);
        const QFontMetricsF badgeFm(badgeFont);
        const double badgeW = badgeFm.horizontalAdvance(modeText) + 28.0;
        const QRectF badgeRect(hudPadX, hudPadY, badgeW, pillH);

        // Soft ambient glow behind active mode pill.
        if (!m_bypassed) {
            p->setPen(Qt::NoPen);
            p->setBrush(withAlpha(activePrimary, 0.09));
            p->drawRoundedRect(badgeRect.adjusted(-2.5, -2.0, 2.5, 2.5), pillR + 2.0, pillR + 2.0);
        }

        // Smoked liquid-glass capsule fill + subtle Fresnel rim.
        QLinearGradient badgeFill(badgeRect.topLeft(), badgeRect.bottomLeft());
        badgeFill.setColorAt(0.0, withAlpha(blendColor(m_surfaceColor, QColor("#FFFFFF"), 0.08), 0.78));
        badgeFill.setColorAt(1.0, withAlpha(m_surfaceColor.darker(145), 0.84));
        p->setPen(QPen(withAlpha(m_bypassed ? m_gridColor : blendColor(activePrimary, QColor("#FFFFFF"), 0.25),
                                 m_bypassed ? 0.55 : 0.34), 1.0));
        p->setBrush(badgeFill);
        p->drawRoundedRect(badgeRect, pillR, pillR);

        // Glowing LED dot inside the mode capsule.
        const QPointF dotCenter(badgeRect.left() + 11.5, badgeRect.center().y());
        if (!m_bypassed) {
            QRadialGradient dotGlow(dotCenter, 6.5);
            dotGlow.setColorAt(0.0, withAlpha(activePrimary, 0.65));
            dotGlow.setColorAt(1.0, Qt::transparent);
            p->setPen(Qt::NoPen);
            p->setBrush(dotGlow);
            p->drawEllipse(dotCenter, 6.5, 6.5);
        }
        p->setPen(Qt::NoPen);
        p->setBrush(withAlpha(m_bypassed ? m_textColor : activePrimary, m_bypassed ? 0.42 : 0.98));
        p->drawEllipse(dotCenter, 2.8, 2.8);

        p->setPen(withAlpha(m_textColor, m_bypassed ? 0.58 : 0.94));
        p->drawText(badgeRect.adjusted(20.0, 0.0, -8.0, 0.0), Qt::AlignVCenter | Qt::AlignLeft, modeText);

        // Subtle live aperture & depth micro-telemetry below mode capsule.
        if (W >= 300.0) {
            const QFont subFont = makeMonoFont(9.0, QFont::Normal);
            p->setFont(subFont);
            const QString metricStr = m_bypassed
                ? QStringLiteral("±17° Physical · Bypass")
                : QStringLiteral("±%1°  ·  XTC %2%  ·  Depth %3%")
                      .arg(static_cast<int>(std::lround(halfAngleDeg)))
                      .arg(static_cast<int>(std::lround(m_spatialXtc * 100.0)))
                      .arg(static_cast<int>(std::lround(m_stageDepth * 100.0)));
            p->setPen(withAlpha(m_textColor, 0.52));
            p->drawText(QRectF(hudPadX + 4.0, badgeRect.bottom() + 5.0, W * 0.55, 14.0),
                        Qt::AlignLeft | Qt::AlignVCenter, metricStr);
        }

        // Top-Right: Refined Translucent Excursion Guard Halo Pill (NO harsh yellow box!).
        if (W >= 290.0) {
            const bool guardActive = m_excursionGuard && !m_bypassed;
            const QString rightText = m_bypassed
                ? QStringLiteral("DSP Bypassed")
                : (guardActive ? QStringLiteral("Excursion Guard") : QStringLiteral("Guard Off"));
            const QFont rightFont = makeSansFont(10.0, QFont::Medium);
            p->setFont(rightFont);
            const QFontMetricsF rFm(rightFont);
            const double rW = rFm.horizontalAdvance(rightText) + 30.0;
            const QRectF rightRect(W - hudPadX - rW, hudPadY, rW, pillH);

            // Soft translucent protective halo behind the pill when active.
            if (guardActive) {
                p->setPen(Qt::NoPen);
                p->setBrush(withAlpha(guardHaloTint, 0.11 + 0.06 * bassLive));
                p->drawRoundedRect(rightRect.adjusted(-3.0, -2.5, 3.0, 2.5), pillR + 2.5, pillR + 2.5);
            }

            // Frosted smoked-glass capsule body.
            QLinearGradient rFill(rightRect.topLeft(), rightRect.bottomLeft());
            rFill.setColorAt(0.0, withAlpha(blendColor(m_surfaceColor, guardActive ? guardHaloTint : QColor("#FFFFFF"),
                                                       guardActive ? 0.11 : 0.05), 0.74));
            rFill.setColorAt(1.0, withAlpha(m_surfaceColor.darker(145), 0.80));
            p->setPen(QPen(withAlpha(guardActive ? guardHaloTint : m_textColor,
                                     guardActive ? 0.34 : 0.14), 1.0));
            p->setBrush(rFill);
            p->drawRoundedRect(rightRect, pillR, pillR);

            // Protective luminous ring-dot emblem inside the halo pill.
            const QPointF gDot(rightRect.left() + 12.0, rightRect.center().y());
            if (guardActive) {
                QRadialGradient gGlow(gDot, 7.0);
                gGlow.setColorAt(0.0, withAlpha(guardHaloTint, 0.65));
                gGlow.setColorAt(1.0, Qt::transparent);
                p->setPen(Qt::NoPen);
                p->setBrush(gGlow);
                p->drawEllipse(gDot, 7.0, 7.0);

                p->setPen(QPen(withAlpha(guardHaloTint, 0.88), 1.1));
                p->setBrush(Qt::NoBrush);
                p->drawEllipse(gDot, 4.2, 4.2);
                p->setPen(Qt::NoPen);
                p->setBrush(withAlpha(blendColor(guardHaloTint, QColor("#FFFFFF"), 0.55), 0.96));
                p->drawEllipse(gDot, 1.9, 1.9);
            } else {
                p->setPen(Qt::NoPen);
                p->setBrush(withAlpha(m_textColor, 0.34));
                p->drawEllipse(gDot, 2.5, 2.5);
            }

            p->setPen(withAlpha(guardActive ? blendColor(m_textColor, guardHaloTint, 0.24) : m_textColor,
                                guardActive ? 0.90 : 0.52));
            p->drawText(rightRect.adjusted(21.0, 0.0, -9.0, 0.0), Qt::AlignVCenter | Qt::AlignLeft, rightText);
        }

        // Architectural Hardware Spec Callout cleanly positioned beneath the 34 cm bracket.
        const QFont specFont = makeMonoFont(std::clamp(W * 0.017, 9.0, 10.2), QFont::Medium);
        p->setFont(specFont);
        p->setPen(withAlpha(m_textColor, 0.52));
        const QString specLine = QStringLiteral("34 cm  ·  151.8 µs ITD  ·  55 cm Sweet Spot");
        p->drawText(QRectF(12.0, specY, W - 24.0, specLineH),
                    Qt::AlignHCenter | Qt::AlignVCenter, specLine);
    }

    p->restore();
}
