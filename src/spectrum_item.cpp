#include "spectrum_item.h"
#include "audio_analyzer.h"

#include <QFont>
#include <QFontMetricsF>
#include <QLinearGradient>
#include <QPainter>
#include <QPainterPath>
#include <QPen>
#include <QQmlContext>
#include <QQmlEngine>
#include <QRadialGradient>

#include <algorithm>
#include <array>
#include <cmath>
#include <vector>

namespace {

constexpr double kPi = 3.14159265358979323846;
constexpr double kMinFreqHz = AudioAnalyzer::kMinFreqHz;
constexpr double kMaxFreqHz = AudioAnalyzer::kMaxFreqHz;
constexpr int kBandCount = AudioAnalyzer::kBandCount;

struct FreqTick {
    double hz;
    const char *label;
};

constexpr std::array<FreqTick, 10> kFreqTicks = {{
    {30.0, "30"},
    {60.0, "60"},
    {125.0, "125"},
    {250.0, "250"},
    {500.0, "500"},
    {1000.0, "1k"},
    {2000.0, "2k"},
    {4000.0, "4k"},
    {8000.0, "8k"},
    {16000.0, "16k"},
}};

inline QColor withAlpha(const QColor &c, int alpha) {
    QColor out = c;
    out.setAlpha(std::clamp(alpha, 0, 255));
    return out;
}

inline QColor withAlphaF(const QColor &c, double alpha) {
    QColor out = c;
    out.setAlphaF(static_cast<float>(std::clamp(alpha, 0.0, 1.0)));
    return out;
}

inline QColor lerpColor(const QColor &a, const QColor &b, double t) {
    const double u = std::clamp(t, 0.0, 1.0);
    return QColor::fromRgbF(
        static_cast<float>(a.redF() + (b.redF() - a.redF()) * u),
        static_cast<float>(a.greenF() + (b.greenF() - a.greenF()) * u),
        static_cast<float>(a.blueF() + (b.blueF() - a.blueF()) * u),
        static_cast<float>(a.alphaF() + (b.alphaF() - a.alphaF()) * u)
    );
}

inline double freqToNormX(double hz) {
    const double clamped = std::clamp(hz, kMinFreqHz, kMaxFreqHz);
    return std::log(clamped / kMinFreqHz) / std::log(kMaxFreqHz / kMinFreqHz);
}

QPainterPath buildCatmullRomPath(const std::vector<QPointF> &pts,
                                 double minY,
                                 double maxY,
                                 bool closeToBaseline,
                                 double baselineY) {
    QPainterPath path;
    if (pts.empty())
        return path;

    if (closeToBaseline) {
        path.moveTo(pts.front().x(), baselineY);
        path.lineTo(pts.front());
    } else {
        path.moveTo(pts.front());
    }

    const int n = static_cast<int>(pts.size());
    for (int i = 0; i < n - 1; ++i) {
        const QPointF &p0 = pts[std::max(0, i - 1)];
        const QPointF &p1 = pts[i];
        const QPointF &p2 = pts[i + 1];
        const QPointF &p3 = pts[std::min(n - 1, i + 2)];

        const QPointF c1(
            std::clamp(p1.x() + (p2.x() - p0.x()) / 6.0, p1.x(), p2.x()),
            std::clamp(p1.y() + (p2.y() - p0.y()) / 6.0, minY, maxY)
        );
        const QPointF c2(
            std::clamp(p2.x() - (p3.x() - p1.x()) / 6.0, p1.x(), p2.x()),
            std::clamp(p2.y() - (p3.y() - p1.y()) / 6.0, minY, maxY)
        );
        path.cubicTo(c1, c2, p2);
    }

    if (closeToBaseline) {
        path.lineTo(pts.back().x(), baselineY);
        path.closeSubpath();
    }
    return path;
}

QFont makeMonoFont(double px, QFont::Weight weight = QFont::Medium) {
    QFont f;
    f.setFamilies({QStringLiteral("JetBrainsMono Nerd Font"),
                   QStringLiteral("JetBrains Mono"),
                   QStringLiteral("DejaVu Sans Mono")});
    f.setStyleHint(QFont::Monospace);
    f.setPixelSize(std::max(8, static_cast<int>(std::round(px))));
    f.setWeight(weight);
    return f;
}

// Luminous floating peak orb with layered soft radial glow halos (no harsh flat diamonds).
void drawGlowingOrb(QPainter *p,
                    const QPointF &center,
                    double coreRadius,
                    const QColor &coreColor,
                    const QColor &glowColor,
                    double glowScale) {
    p->setPen(Qt::NoPen);

    // Wide atmospheric radial aura.
    const double outerR = coreRadius * 5.2;
    QRadialGradient outerGlow(center, outerR);
    outerGlow.setColorAt(0.0, withAlphaF(glowColor, 0.34 * glowScale));
    outerGlow.setColorAt(0.38, withAlphaF(glowColor, 0.12 * glowScale));
    outerGlow.setColorAt(1.0, withAlpha(glowColor, 0));
    p->setBrush(outerGlow);
    p->drawEllipse(center, outerR, outerR);

    // Tight radiant inner halo.
    const double midR = coreRadius * 2.4;
    QRadialGradient midGlow(center, midR);
    midGlow.setColorAt(0.0, withAlphaF(coreColor, 0.78 * glowScale));
    midGlow.setColorAt(0.55, withAlphaF(glowColor, 0.28 * glowScale));
    midGlow.setColorAt(1.0, withAlpha(glowColor, 0));
    p->setBrush(midGlow);
    p->drawEllipse(center, midR, midR);

    // Hot luminous orb core with subtle specular pinhole.
    QRadialGradient coreGrad(center - QPointF(coreRadius * 0.22, coreRadius * 0.22), coreRadius * 1.25);
    coreGrad.setColorAt(0.0, withAlpha(Qt::white, static_cast<int>(235 * std::max(0.55, glowScale))));
    coreGrad.setColorAt(0.55, withAlpha(coreColor, static_cast<int>(245 * std::max(0.65, glowScale))));
    coreGrad.setColorAt(1.0, withAlpha(glowColor, static_cast<int>(180 * std::max(0.55, glowScale))));
    p->setBrush(coreGrad);
    p->drawEllipse(center, coreRadius, coreRadius);
}

void drawEdgeFadedHorizontalHairline(QPainter *p, double x1, double x2, double y, const QColor &col, int peakAlpha) {
    QLinearGradient grad(QPointF(x1, y), QPointF(x2, y));
    grad.setColorAt(0.0, withAlpha(col, 0));
    grad.setColorAt(0.10, withAlpha(col, peakAlpha));
    grad.setColorAt(0.90, withAlpha(col, peakAlpha));
    grad.setColorAt(1.0, withAlpha(col, 0));
    p->setPen(QPen(grad, 0.9));
    p->drawLine(QPointF(x1, y), QPointF(x2, y));
}

void drawEmbeddedFreqAxis(QPainter *p,
                          double plotLeft,
                          double plotWidth,
                          double horizonY,
                          double textBaselineY,
                          const QColor &textColor,
                          const QColor &tickColor,
                          bool drawVerticalHairlines,
                          double topY) {
    const QFont axisFont = makeMonoFont(9.2, QFont::Medium);
    p->setFont(axisFont);
    const QFontMetricsF fm(axisFont);
    double lastLabelRight = -1e9;

    for (const FreqTick &tick : kFreqTicks) {
        const double x = plotLeft + freqToNormX(tick.hz) * plotWidth;

        if (drawVerticalHairlines) {
            QLinearGradient vGrad(QPointF(x, topY), QPointF(x, horizonY + 14.0));
            vGrad.setColorAt(0.0, withAlpha(tickColor, 0));
            vGrad.setColorAt(0.35, withAlpha(tickColor, 26));
            vGrad.setColorAt(0.86, withAlpha(tickColor, 52));
            vGrad.setColorAt(1.0, withAlpha(tickColor, 0));
            p->setPen(QPen(vGrad, 0.85));
            p->drawLine(QPointF(x, topY), QPointF(x, horizonY + 14.0));
        }

        // Subtle laser-etched notch on the horizon line.
        p->setPen(QPen(withAlpha(textColor, 78), 1.0));
        p->drawLine(QPointF(x, horizonY - 2.0), QPointF(x, horizonY + 2.5));

        const QString text = QString::fromLatin1(tick.label);
        const double tw = fm.horizontalAdvance(text);
        const double tx = std::clamp(x - tw * 0.5, plotLeft, plotLeft + plotWidth - tw);
        if (tx > lastLabelRight + 7.0) {
            p->setPen(withAlpha(textColor, 168));
            p->drawText(QPointF(tx, textBaselineY), text);
            lastLabelRight = tx + tw;
        }
    }
}

QPainterPath buildPillBarPath(const QRectF &r, double topR, double botR) {
    QPainterPath path;
    const double tr = std::min({topR, r.width() * 0.5, r.height() * 0.5});
    const double br = std::min({botR, r.width() * 0.5, std::max(0.0, r.height() - tr)});
    path.moveTo(r.left() + br, r.bottom());
    if (br > 0.2)
        path.quadTo(r.left(), r.bottom(), r.left(), r.bottom() - br);
    else
        path.lineTo(r.left(), r.bottom());
    path.lineTo(r.left(), r.top() + tr);
    path.quadTo(r.left(), r.top(), r.left() + tr, r.top());
    path.lineTo(r.right() - tr, r.top());
    path.quadTo(r.right(), r.top(), r.right(), r.top() + tr);
    path.lineTo(r.right(), r.bottom() - br);
    if (br > 0.2)
        path.quadTo(r.right(), r.bottom(), r.right() - br, r.bottom());
    else
        path.lineTo(r.right(), r.bottom());
    path.closeSubpath();
    return path;
}

} // namespace

SpectrumItem::SpectrumItem(QQuickItem *parent)
    : QQuickPaintedItem(parent) {
    setAntialiasing(true);
    setOpaquePainting(false);
}

void SpectrumItem::componentComplete() {
    QQuickPaintedItem::componentComplete();
    // Auto-bind to the root QML context `analyzer` when neither `analyzer` nor `source`
    // was explicitly assigned (protects against QML `analyzer: analyzer` self-shadowing).
    if (!m_analyzer) {
        if (QQmlContext *ctx = QQmlEngine::contextForObject(this)) {
            QObject *ctxObj = ctx->contextProperty(QStringLiteral("analyzer")).value<QObject *>();
            if (ctxObj)
                setAnalyzer(ctxObj);
        }
    }
}

QObject *SpectrumItem::analyzer() const {
    return m_analyzer.data();
}

void SpectrumItem::setAnalyzer(QObject *analyzerObj) {
    auto *typed = qobject_cast<AudioAnalyzer *>(analyzerObj);
    if (m_analyzer == typed)
        return;

    if (m_analyzer)
        disconnect(m_analyzer, nullptr, this, nullptr);

    m_analyzer = typed;
    m_vectorTrail.clear();

    if (m_analyzer) {
        connect(m_analyzer, &AudioAnalyzer::frameUpdated, this, &SpectrumItem::onAnalyzerFrame);
        connect(m_analyzer, &AudioAnalyzer::demoModeChanged, this, [this] {
            m_vectorTrail.clear();
            update();
        });
    }

    emit analyzerChanged();
    update();
}

void SpectrumItem::setMode(int mode) {
    const int clamped = std::clamp(mode, 0, 2);
    if (m_mode == clamped)
        return;
    m_mode = clamped;
    m_vectorTrail.clear();
    emit modeChanged();
    update();
}

void SpectrumItem::setPrimaryColor(const QColor &c) {
    if (m_primaryColor == c)
        return;
    m_primaryColor = c;
    emit appearanceChanged();
    update();
}

void SpectrumItem::setSecondaryColor(const QColor &c) {
    if (m_secondaryColor == c)
        return;
    m_secondaryColor = c;
    emit appearanceChanged();
    update();
}

void SpectrumItem::setHighlightColor(const QColor &c) {
    if (m_highlightColor == c)
        return;
    m_highlightColor = c;
    emit appearanceChanged();
    update();
}

void SpectrumItem::setGridColor(const QColor &c) {
    if (m_gridColor == c)
        return;
    m_gridColor = c;
    emit appearanceChanged();
    update();
}

void SpectrumItem::setTextColor(const QColor &c) {
    if (m_textColor == c)
        return;
    m_textColor = c;
    emit appearanceChanged();
    update();
}

void SpectrumItem::setSurfaceColor(const QColor &c) {
    if (m_surfaceColor == c)
        return;
    m_surfaceColor = c;
    emit appearanceChanged();
    update();
}

void SpectrumItem::setRadius(int r) {
    const int clamped = std::max(0, r);
    if (m_radius == clamped)
        return;
    m_radius = clamped;
    emit appearanceChanged();
    update();
}

void SpectrumItem::setBassDepth(double v) {
    const double clamped = std::clamp(v, 0.0, 1.5);
    if (std::abs(m_bassDepth - clamped) < 1e-4)
        return;
    m_bassDepth = clamped;
    emit dspChanged();
    update();
}

void SpectrumItem::setSpatialXtc(double v) {
    const double clamped = std::clamp(v, 0.0, 1.0);
    if (std::abs(m_spatialXtc - clamped) < 1e-4)
        return;
    m_spatialXtc = clamped;
    emit dspChanged();
    update();
}

void SpectrumItem::setBypassed(bool v) {
    if (m_bypassed == v)
        return;
    m_bypassed = v;
    emit dspChanged();
    update();
}

void SpectrumItem::onAnalyzerFrame() {
    if (m_analyzer && m_mode == VectorscopeMode) {
        m_vectorTrail.push_back(m_analyzer->lissajousData());
        while (m_vectorTrail.size() > 4)
            m_vectorTrail.pop_front();
    }
    update();
}

double SpectrumItem::shapeBandValue(int bandIndex, double rawValue) const {
    if (m_bypassed || rawValue <= 0.0)
        return std::clamp(rawValue, 0.0, 1.0);

    // Subtle acoustic feedback reflecting live Bass Depth on low-end bands (24-200 Hz).
    const double u = static_cast<double>(bandIndex) / static_cast<double>(kBandCount - 1);
    const double bassMask = std::max(0.0, 1.0 - u / 0.34);
    const double shaped = rawValue * (1.0 + (m_bassDepth - 1.0) * 0.24 * bassMask * bassMask);
    return std::clamp(shaped, 0.0, 1.0);
}

QColor SpectrumItem::effectiveColor(const QColor &c, double bypassDesat) const {
    if (!m_bypassed)
        return c;
    const QColor mutedSteel(QStringLiteral("#8E9299"));
    return lerpColor(c, mutedSteel, bypassDesat);
}

void SpectrumItem::paint(QPainter *p) {
    const QRectF bounds = boundingRect();
    if (bounds.width() < 8.0 || bounds.height() < 8.0)
        return;

    p->save();
    p->setRenderHints(QPainter::Antialiasing | QPainter::TextAntialiasing | QPainter::SmoothPixmapTransform, true);

    const double clipRadius = std::min({static_cast<double>(m_radius), bounds.width() * 0.25, bounds.height() * 0.25});
    QPainterPath clipPath;
    if (clipRadius > 0.5)
        clipPath.addRoundedRect(bounds, clipRadius, clipRadius);
    else
        clipPath.addRect(bounds);
    p->setClipPath(clipPath);

    // Recessed smoked-obsidian glass instrument chamber with subtle radial vignette depth.
    QLinearGradient bgGrad(bounds.topLeft(), bounds.bottomLeft());
    bgGrad.setColorAt(0.0, m_surfaceColor.lighter(110));
    bgGrad.setColorAt(0.55, m_surfaceColor);
    bgGrad.setColorAt(1.0, m_surfaceColor.darker(132));
    p->fillRect(bounds, bgGrad);

    QRadialGradient vignette(bounds.center(), std::max(bounds.width(), bounds.height()) * 0.72);
    vignette.setColorAt(0.0, QColor(0, 0, 0, 0));
    vignette.setColorAt(0.70, QColor(0, 0, 0, 18));
    vignette.setColorAt(1.0, QColor(0, 0, 0, 82));
    p->fillRect(bounds, vignette);

    switch (m_mode) {
    case AuroraMode:
        paintAurora(p, bounds);
        break;
    case MirrorBarsMode:
        paintMirrorBars(p, bounds);
        break;
    case VectorscopeMode:
        paintVectorscope(p, bounds);
        break;
    default:
        paintAurora(p, bounds);
        break;
    }

    // Crisp micro-specular top glass hairline inside the recessed chamber.
    QLinearGradient rimGrad(bounds.topLeft(), bounds.topRight());
    rimGrad.setColorAt(0.0, withAlpha(Qt::white, 0));
    rimGrad.setColorAt(0.22, withAlpha(Qt::white, 24));
    rimGrad.setColorAt(0.78, withAlpha(Qt::white, 24));
    rimGrad.setColorAt(1.0, withAlpha(Qt::white, 0));
    p->setPen(QPen(rimGrad, 1.0));
    p->drawLine(QPointF(bounds.left() + clipRadius, bounds.top() + 0.5),
                QPointF(bounds.right() - clipRadius, bounds.top() + 0.5));

    p->restore();
}

void SpectrumItem::paintAurora(QPainter *p, const QRectF &bounds) {
    const double padLeft = 14.0;
    const double padRight = 14.0;
    const double padTop = 14.0;

    const double plotLeft = bounds.left() + padLeft;
    const double plotRight = bounds.right() - padRight;
    const double plotW = std::max(10.0, plotRight - plotLeft);
    const double plotTop = bounds.top() + padTop;

    // Clean glowing horizon at ~79.5% height; bottom ~20.5% is dark studio glass reflection deck.
    const double horizonY = bounds.top() + std::max(padTop + 20.0, bounds.height() * 0.795);
    const double upperH = std::max(12.0, horizonY - plotTop);
    const double reflectionH = std::max(10.0, bounds.bottom() - horizonY);
    const QRectF upperPlot(plotLeft, plotTop, plotW, upperH);

    const QColor primary = effectiveColor(m_primaryColor);
    const QColor secondary = effectiveColor(m_secondaryColor);
    const QColor highlight = effectiveColor(m_highlightColor, 0.45);
    const double glowScale = m_bypassed ? 0.34 : 1.0;

    const double bassEnergy = m_analyzer ? m_analyzer->bassEnergy() : 0.0;
    const double midEnergy = m_analyzer ? m_analyzer->midEnergy() : 0.0;
    const double trebleEnergy = m_analyzer ? m_analyzer->trebleEnergy() : 0.0;

    // 1. Dual volumetric ambient studio light pools rising from the horizon.
    {
        const double bassGlow = glowScale * (0.18 + 0.48 * bassEnergy) * (0.76 + 0.24 * m_bassDepth);
        const QPointF bassOrigin(plotLeft + plotW * 0.23, horizonY);
        const double bassRad = std::max(plotW * 0.48, upperH * 1.25);
        QRadialGradient bassBloom(bassOrigin, bassRad);
        bassBloom.setColorAt(0.0, withAlpha(primary, static_cast<int>(138 * bassGlow)));
        bassBloom.setColorAt(0.38, withAlpha(primary, static_cast<int>(54 * bassGlow)));
        bassBloom.setColorAt(1.0, withAlpha(primary, 0));
        p->fillRect(QRectF(bounds.left(), bounds.top(), bounds.width(), horizonY - bounds.top() + 10.0), bassBloom);
    }
    {
        const double airGlow = glowScale * (0.14 + 0.40 * (0.62 * midEnergy + 0.38 * trebleEnergy));
        const QPointF airOrigin(plotLeft + plotW * 0.74, horizonY - upperH * 0.14);
        const double airRad = std::max(plotW * 0.44, upperH * 1.15);
        QRadialGradient airBloom(airOrigin, airRad);
        airBloom.setColorAt(0.0, withAlpha(secondary, static_cast<int>(120 * airGlow)));
        airBloom.setColorAt(0.42, withAlpha(secondary, static_cast<int>(42 * airGlow)));
        airBloom.setColorAt(1.0, withAlpha(secondary, 0));
        p->fillRect(QRectF(bounds.left(), bounds.top(), bounds.width(), horizonY - bounds.top() + 10.0), airBloom);
    }

    // 2. Whisper-minimal architectural hairlines (edge-faded, zero heavy wireframe cage).
    drawEdgeFadedHorizontalHairline(p, plotLeft, plotRight, plotTop + upperH * 0.33, m_gridColor, 46);
    drawEdgeFadedHorizontalHairline(p, plotLeft, plotRight, plotTop + upperH * 0.66, m_gridColor, 54);
    for (const FreqTick &tick : kFreqTicks) {
        const double x = plotLeft + freqToNormX(tick.hz) * plotW;
        QLinearGradient vGrad(QPointF(x, plotTop), QPointF(x, horizonY));
        vGrad.setColorAt(0.0, withAlpha(m_gridColor, 0));
        vGrad.setColorAt(0.38, withAlpha(m_gridColor, 34));
        vGrad.setColorAt(1.0, withAlpha(m_gridColor, 62));
        p->setPen(QPen(vGrad, 0.85));
        p->drawLine(QPointF(x, plotTop), QPointF(x, horizonY));
    }

    // 3. Build Left, Right, Peak Cap, and smoothed Silk Veil control points.
    std::vector<QPointF> leftPts;
    std::vector<QPointF> rightPts;
    std::vector<QPointF> capPts;
    std::vector<double> envVals(kBandCount, 0.0);
    leftPts.reserve(kBandCount);
    rightPts.reserve(kBandCount);
    capPts.reserve(kBandCount);

    const std::array<float, kBandCount> zeroArr{};
    const auto &leftBands = m_analyzer ? m_analyzer->leftBandsData() : zeroArr;
    const auto &rightBands = m_analyzer ? m_analyzer->rightBandsData() : zeroArr;
    const auto &peakCaps = m_analyzer ? m_analyzer->peakCapsData() : zeroArr;

    const double usableH = std::max(8.0, upperH - 10.0);
    const double xtcOffsetScale = m_bypassed ? 0.0 : (m_spatialXtc * 0.036);

    for (int i = 0; i < kBandCount; ++i) {
        const double u = static_cast<double>(i) / static_cast<double>(kBandCount - 1);
        const double x = plotLeft + u * plotW;

        double lVal = shapeBandValue(i, leftBands[i]);
        double rVal = shapeBandValue(i, rightBands[i]);
        if (xtcOffsetScale > 0.0 && (lVal > 0.02 || rVal > 0.02)) {
            const double wave = std::sin(u * 10.0) * xtcOffsetScale * std::min(1.0, u * 2.5);
            lVal = std::clamp(lVal + wave, 0.0, 1.0);
            rVal = std::clamp(rVal - wave, 0.0, 1.0);
        }
        const double capVal = std::max({shapeBandValue(i, peakCaps[i]), lVal, rVal});
        envVals[i] = std::max(lVal, rVal);

        leftPts.emplace_back(x, horizonY - lVal * usableH);
        rightPts.emplace_back(x, horizonY - rVal * usableH);
        capPts.emplace_back(x, horizonY - capVal * usableH);
    }

    // Gentle 3-tap binomial smoothing for the luminous volumetric back-curtain veil.
    std::vector<QPointF> veilPts;
    veilPts.reserve(kBandCount);
    for (int i = 0; i < kBandCount; ++i) {
        const double u = static_cast<double>(i) / static_cast<double>(kBandCount - 1);
        const double prev = envVals[std::max(0, i - 1)];
        const double curr = envVals[i];
        const double next = envVals[std::min(kBandCount - 1, i + 1)];
        const double smooth = std::clamp(0.22 * prev + 0.56 * curr + 0.22 * next, 0.0, 1.0);
        veilPts.emplace_back(plotLeft + u * plotW, horizonY - std::min(1.0, smooth * 1.04) * usableH);
    }

    // 4. Layer 0: Volumetric northern-lights vertical silk light-curtain veil.
    {
        const QPainterPath veilFill = buildCatmullRomPath(veilPts, plotTop, horizonY, true, horizonY);
        p->save();
        p->setClipPath(veilFill, Qt::IntersectClip);

        // Sweeping horizontal jewel base wash + vertical fade.
        QLinearGradient veilGrad(QPointF(plotLeft, plotTop), QPointF(plotLeft, horizonY));
        veilGrad.setColorAt(0.0, withAlpha(lerpColor(primary, secondary, 0.40), static_cast<int>(54 * glowScale)));
        veilGrad.setColorAt(0.50, withAlpha(lerpColor(primary, secondary, 0.50), static_cast<int>(22 * glowScale)));
        veilGrad.setColorAt(1.0, withAlpha(primary, 0));
        p->fillRect(upperPlot, veilGrad);

        // Softly feathered northern-lights silk shimmer pools clipped gracefully inside the wave silhouette.
        constexpr int kCurtainRibbons = 9;
        for (int k = 0; k < kCurtainRibbons; ++k) {
            const double u = (static_cast<double>(k) + 0.5) / static_cast<double>(kCurtainRibbons);
            const double cx = plotLeft + u * plotW;
            const double rx = plotW / static_cast<double>(kCurtainRibbons) * 0.95;
            const double ry = upperH * (k % 2 == 0 ? 0.92 : 0.76);
            const QColor tint = (k % 3 == 0) ? lerpColor(primary, highlight, 0.30)
                                             : lerpColor(primary, secondary, u);
            const double peakAlpha = (k % 2 == 0 ? 28.0 : 18.0) * glowScale;
            QRadialGradient silkPool(QPointF(cx, plotTop + upperH * 0.32), std::max(rx, ry));
            silkPool.setColorAt(0.0, withAlpha(tint, static_cast<int>(peakAlpha)));
            silkPool.setColorAt(0.55, withAlpha(tint, static_cast<int>(peakAlpha * 0.35)));
            silkPool.setColorAt(1.0, withAlpha(tint, 0));
            p->setPen(Qt::NoPen);
            p->setBrush(silkPool);
            p->drawEllipse(QPointF(cx, plotTop + upperH * 0.32), rx, ry);
        }
        p->restore();
    }

    // 5. Layer 1: Right-channel volumetric silk aurora wave (`secondaryColor` -> `highlightColor` crest).
    const QPainterPath rightFill = buildCatmullRomPath(rightPts, plotTop, horizonY, true, horizonY);
    const QPainterPath rightStroke = buildCatmullRomPath(rightPts, plotTop, horizonY, false, horizonY);
    {
        QLinearGradient rFillGrad(QPointF(plotLeft, plotTop), QPointF(plotLeft, horizonY));
        rFillGrad.setColorAt(0.0, withAlpha(lerpColor(secondary, highlight, 0.25), static_cast<int>(126 * glowScale)));
        rFillGrad.setColorAt(0.40, withAlpha(secondary, static_cast<int>(58 * glowScale)));
        rFillGrad.setColorAt(0.80, withAlpha(lerpColor(secondary, primary, 0.25), static_cast<int>(18 * glowScale)));
        rFillGrad.setColorAt(1.0, withAlpha(secondary, 0));
        p->setPen(Qt::NoPen);
        p->setBrush(rFillGrad);
        p->drawPath(rightFill);

        // Luminous inner crest sheen hugging just below the Right ribbon curve.
        p->save();
        p->setClipPath(rightFill, Qt::IntersectClip);
        p->setBrush(Qt::NoBrush);
        p->setPen(QPen(withAlpha(lerpColor(secondary, highlight, 0.35), static_cast<int>(44 * glowScale)),
                       9.0, Qt::SolidLine, Qt::RoundCap, Qt::RoundJoin));
        p->drawPath(rightStroke);
        p->restore();

        // True 3-pass soft outer bloom for Right ribbon.
        p->setBrush(Qt::NoBrush);
        p->setPen(QPen(withAlphaF(secondary, 0.11 * glowScale), 10.0, Qt::SolidLine, Qt::RoundCap, Qt::RoundJoin));
        p->drawPath(rightStroke);
        p->setPen(QPen(withAlphaF(lerpColor(secondary, highlight, 0.22), 0.25 * glowScale), 4.5, Qt::SolidLine, Qt::RoundCap, Qt::RoundJoin));
        p->drawPath(rightStroke);

        QLinearGradient rCoreGrad(QPointF(plotLeft, plotTop), QPointF(plotRight, plotTop));
        rCoreGrad.setColorAt(0.0, withAlphaF(secondary, m_bypassed ? 0.58 : 0.94));
        rCoreGrad.setColorAt(0.55, withAlphaF(lerpColor(secondary, highlight, 0.42), m_bypassed ? 0.62 : 0.96));
        rCoreGrad.setColorAt(1.0, withAlphaF(secondary.lighter(115), m_bypassed ? 0.58 : 0.94));
        p->setPen(QPen(rCoreGrad, 1.75, Qt::SolidLine, Qt::RoundCap, Qt::RoundJoin));
        p->drawPath(rightStroke);
    }

    // 6. Layer 2: Left-channel hero volumetric silk aurora wave (`primary` -> `secondary` -> `highlight` crest).
    const QPainterPath leftFill = buildCatmullRomPath(leftPts, plotTop, horizonY, true, horizonY);
    const QPainterPath leftStroke = buildCatmullRomPath(leftPts, plotTop, horizonY, false, horizonY);
    {
        // Primary glowing vertical silk light-curtain fill.
        QLinearGradient lFillGrad(QPointF(plotLeft, plotTop), QPointF(plotLeft, horizonY));
        lFillGrad.setColorAt(0.0, withAlpha(lerpColor(primary, highlight, 0.26), static_cast<int>(158 * glowScale)));
        lFillGrad.setColorAt(0.36, withAlpha(primary, static_cast<int>(84 * glowScale)));
        lFillGrad.setColorAt(0.74, withAlpha(lerpColor(primary, secondary, 0.45), static_cast<int>(28 * glowScale)));
        lFillGrad.setColorAt(1.0, withAlpha(primary, 0));
        p->setPen(Qt::NoPen);
        p->setBrush(lFillGrad);
        p->drawPath(leftFill);

        // Horizontal jewel sheen + luminous crest ribbon tucked inside the Left aurora curtain.
        p->save();
        p->setClipPath(leftFill, Qt::IntersectClip);
        QLinearGradient horizSweep(QPointF(plotLeft, horizonY), QPointF(plotRight, plotTop));
        horizSweep.setColorAt(0.0, withAlpha(primary, static_cast<int>(38 * glowScale)));
        horizSweep.setColorAt(0.52, withAlpha(secondary, static_cast<int>(42 * glowScale)));
        horizSweep.setColorAt(1.0, withAlpha(highlight, static_cast<int>(34 * glowScale)));
        p->fillRect(upperPlot, horizSweep);

        p->setBrush(Qt::NoBrush);
        p->setPen(QPen(withAlpha(lerpColor(primary, highlight, 0.45), static_cast<int>(54 * glowScale)),
                       10.5, Qt::SolidLine, Qt::RoundCap, Qt::RoundJoin));
        p->drawPath(leftStroke);
        p->restore();

        // True 3-pass soft outer bloom (wide 10px 0.12, medium 4.5px 0.28, razor-crisp 1.9px 0.98).
        p->setBrush(Qt::NoBrush);

        QLinearGradient outerGrad(QPointF(plotLeft, plotTop), QPointF(plotRight, plotTop));
        outerGrad.setColorAt(0.0, withAlphaF(primary, 0.12 * glowScale));
        outerGrad.setColorAt(0.55, withAlphaF(lerpColor(primary, secondary, 0.45), 0.12 * glowScale));
        outerGrad.setColorAt(1.0, withAlphaF(secondary, 0.12 * glowScale));
        p->setPen(QPen(outerGrad, 10.0, Qt::SolidLine, Qt::RoundCap, Qt::RoundJoin));
        p->drawPath(leftStroke);

        QLinearGradient haloGrad(QPointF(plotLeft, plotTop), QPointF(plotRight, plotTop));
        haloGrad.setColorAt(0.0, withAlphaF(primary, 0.28 * glowScale));
        haloGrad.setColorAt(0.50, withAlphaF(lerpColor(primary, highlight, 0.34), 0.28 * glowScale));
        haloGrad.setColorAt(1.0, withAlphaF(secondary, 0.28 * glowScale));
        p->setPen(QPen(haloGrad, 4.5, Qt::SolidLine, Qt::RoundCap, Qt::RoundJoin));
        p->drawPath(leftStroke);

        QLinearGradient coreGrad(QPointF(plotLeft, plotTop), QPointF(plotRight, plotTop));
        const double coreAlpha = m_bypassed ? 0.72 : 0.98;
        coreGrad.setColorAt(0.0, withAlphaF(primary.lighter(118), coreAlpha));
        coreGrad.setColorAt(0.46, withAlphaF(lerpColor(primary, highlight, 0.48), coreAlpha));
        coreGrad.setColorAt(1.0, withAlphaF(lerpColor(secondary, highlight, 0.56), coreAlpha));
        p->setPen(QPen(coreGrad, 1.9, Qt::SolidLine, Qt::RoundCap, Qt::RoundJoin));
        p->drawPath(leftStroke);
    }

    // 7. Layer 3: Subtle mirrored reflection on dark studio glass below the horizon (bottom ~20%).
    {
        p->save();
        const QRectF refDeck(bounds.left(), horizonY, bounds.width(), reflectionH);
        p->setClipRect(refDeck, Qt::IntersectClip);

        // Smoked dark glass floor beneath the horizon.
        QLinearGradient deckBg(QPointF(plotLeft, horizonY), QPointF(plotLeft, bounds.bottom()));
        deckBg.setColorAt(0.0, withAlpha(m_surfaceColor.darker(142), 115));
        deckBg.setColorAt(0.60, withAlpha(m_surfaceColor.darker(165), 165));
        deckBg.setColorAt(1.0, withAlpha(m_surfaceColor.darker(185), 215));
        p->fillRect(refDeck, deckBg);

        const double refScale = std::min(0.30, std::max(0.14, (reflectionH - 14.0) / std::max(1.0, upperH)));
        std::vector<QPointF> leftRefPts;
        std::vector<QPointF> rightRefPts;
        leftRefPts.reserve(kBandCount);
        rightRefPts.reserve(kBandCount);
        for (int i = 0; i < kBandCount; ++i) {
            leftRefPts.emplace_back(leftPts[i].x(), horizonY + (horizonY - leftPts[i].y()) * refScale);
            rightRefPts.emplace_back(rightPts[i].x(), horizonY + (horizonY - rightPts[i].y()) * refScale);
        }

        const QPainterPath rightRefFill = buildCatmullRomPath(rightRefPts, horizonY, bounds.bottom(), true, horizonY);
        const QPainterPath leftRefFill = buildCatmullRomPath(leftRefPts, horizonY, bounds.bottom(), true, horizonY);
        const QPainterPath rightRefStroke = buildCatmullRomPath(rightRefPts, horizonY, bounds.bottom(), false, horizonY);
        const QPainterPath leftRefStroke = buildCatmullRomPath(leftRefPts, horizonY, bounds.bottom(), false, horizonY);

        QLinearGradient rRefGrad(QPointF(plotLeft, horizonY), QPointF(plotLeft, bounds.bottom() - 4.0));
        rRefGrad.setColorAt(0.0, withAlpha(secondary, static_cast<int>(44 * glowScale)));
        rRefGrad.setColorAt(0.45, withAlpha(secondary, static_cast<int>(15 * glowScale)));
        rRefGrad.setColorAt(1.0, withAlpha(secondary, 0));
        p->setPen(Qt::NoPen);
        p->setBrush(rRefGrad);
        p->drawPath(rightRefFill);

        QLinearGradient lRefGrad(QPointF(plotLeft, horizonY), QPointF(plotLeft, bounds.bottom() - 4.0));
        lRefGrad.setColorAt(0.0, withAlpha(primary, static_cast<int>(58 * glowScale)));
        lRefGrad.setColorAt(0.42, withAlpha(lerpColor(primary, secondary, 0.35), static_cast<int>(20 * glowScale)));
        lRefGrad.setColorAt(1.0, withAlpha(primary, 0));
        p->setBrush(lRefGrad);
        p->drawPath(leftRefFill);

        // Soft diffused reflected crest shimmer lines fading gracefully into the dark glass.
        QLinearGradient refBlurPen(QPointF(plotLeft, horizonY), QPointF(plotLeft, bounds.bottom() - 6.0));
        refBlurPen.setColorAt(0.0, withAlpha(lerpColor(primary, highlight, 0.25), static_cast<int>(38 * glowScale)));
        refBlurPen.setColorAt(0.55, withAlpha(primary, static_cast<int>(12 * glowScale)));
        refBlurPen.setColorAt(1.0, withAlpha(primary, 0));
        p->setBrush(Qt::NoBrush);
        p->setPen(QPen(refBlurPen, 5.0, Qt::SolidLine, Qt::RoundCap, Qt::RoundJoin));
        p->drawPath(leftRefStroke);

        QLinearGradient refLinePen(QPointF(plotLeft, horizonY), QPointF(plotLeft, bounds.bottom() - 8.0));
        refLinePen.setColorAt(0.0, withAlpha(lerpColor(secondary, highlight, 0.30), static_cast<int>(42 * glowScale)));
        refLinePen.setColorAt(0.60, withAlpha(secondary, static_cast<int>(10 * glowScale)));
        refLinePen.setColorAt(1.0, withAlpha(secondary, 0));
        p->setPen(QPen(refLinePen, 1.25, Qt::SolidLine, Qt::RoundCap, Qt::RoundJoin));
        p->drawPath(rightRefStroke);

        QLinearGradient refCorePen(QPointF(plotLeft, horizonY), QPointF(plotLeft, bounds.bottom() - 8.0));
        refCorePen.setColorAt(0.0, withAlpha(lerpColor(primary, highlight, 0.45), static_cast<int>(64 * glowScale)));
        refCorePen.setColorAt(0.55, withAlpha(primary, static_cast<int>(16 * glowScale)));
        refCorePen.setColorAt(1.0, withAlpha(primary, 0));
        p->setPen(QPen(refCorePen, 1.35, Qt::SolidLine, Qt::RoundCap, Qt::RoundJoin));
        p->drawPath(leftRefStroke);

        // Soft dark bottom vignette so embedded frequency labels stay razor-legible.
        QLinearGradient labelMask(QPointF(plotLeft, bounds.bottom() - 22.0), QPointF(plotLeft, bounds.bottom()));
        labelMask.setColorAt(0.0, withAlpha(m_surfaceColor.darker(170), 0));
        labelMask.setColorAt(1.0, withAlpha(m_surfaceColor.darker(185), 185));
        p->fillRect(QRectF(bounds.left(), bounds.bottom() - 22.0, bounds.width(), 22.0), labelMask);

        p->restore();
    }

    // 8. Clean glowing horizon optical glass line.
    {
        QLinearGradient horizonMist(QPointF(plotLeft, horizonY - 8.0), QPointF(plotLeft, horizonY + 8.0));
        horizonMist.setColorAt(0.0, withAlpha(primary, 0));
        horizonMist.setColorAt(0.5, withAlpha(lerpColor(primary, highlight, 0.35), static_cast<int>(30 * glowScale)));
        horizonMist.setColorAt(1.0, withAlpha(secondary, 0));
        p->fillRect(QRectF(plotLeft, horizonY - 8.0, plotW, 16.0), horizonMist);

        QLinearGradient horizonGrad(QPointF(plotLeft, horizonY), QPointF(plotRight, horizonY));
        horizonGrad.setColorAt(0.0, withAlpha(primary, 28));
        horizonGrad.setColorAt(0.25, withAlpha(primary, m_bypassed ? 88 : 178));
        horizonGrad.setColorAt(0.50, withAlpha(highlight, m_bypassed ? 98 : 215));
        horizonGrad.setColorAt(0.75, withAlpha(secondary, m_bypassed ? 88 : 178));
        horizonGrad.setColorAt(1.0, withAlpha(secondary, 28));
        p->setPen(QPen(horizonGrad, 1.25));
        p->drawLine(QPointF(plotLeft, horizonY), QPointF(plotRight, horizonY));
    }

    // 9. Delicate gossamer peak-hold ridge + luminous floating peak orbs on prominent formants.
    {
        const QPainterPath capStroke = buildCatmullRomPath(capPts, plotTop, horizonY, false, horizonY);
        QLinearGradient capGrad(QPointF(plotLeft, plotTop), QPointF(plotRight, plotTop));
        const int capAlpha = m_bypassed ? 30 : 62;
        capGrad.setColorAt(0.0, withAlpha(primary, capAlpha));
        capGrad.setColorAt(0.5, withAlpha(highlight, capAlpha + 16));
        capGrad.setColorAt(1.0, withAlpha(secondary, capAlpha));
        p->setBrush(Qt::NoBrush);
        p->setPen(QPen(capGrad, 0.95, Qt::SolidLine, Qt::RoundCap, Qt::RoundJoin));
        p->drawPath(capStroke);

        int lastOrbIdx = -5;
        for (int i = 2; i < kBandCount - 2; ++i) {
            const double v = shapeBandValue(i, peakCaps[i]);
            if (v < 0.21 || (i - lastOrbIdx) < 4)
                continue;
            const double prev = shapeBandValue(i - 1, peakCaps[i - 1]);
            const double next = shapeBandValue(i + 1, peakCaps[i + 1]);
            if (v >= prev && v >= next) {
                const double u = static_cast<double>(i) / static_cast<double>(kBandCount - 1);
                const QColor glowTint = lerpColor(primary, secondary, u);
                const QColor orbCore = lerpColor(highlight, glowTint, 0.28);
                const double orbR = 2.0 + 1.15 * v;
                drawGlowingOrb(p, capPts[i], orbR, orbCore, glowTint, glowScale);
                lastOrbIdx = i;
            }
        }
    }

    // 10. Sleek minimal embedded frequency labels (`30 · 60 · 125 · 250 · 500 · 1k · 2k · 4k · 8k · 16k`).
    drawEmbeddedFreqAxis(p, plotLeft, plotW, horizonY, bounds.bottom() - 6.0, m_textColor, m_gridColor, false, plotTop);

    // 11. Subtle frosted-glass L / R stereo pill legend in top-right corner.
    {
        const QFont legendFont = makeMonoFont(9.5, QFont::DemiBold);
        p->setFont(legendFont);
        const double pillW = 62.0;
        const double pillH = 20.0;
        const QRectF pillRect(plotRight - pillW - 2.0, plotTop - 2.0, pillW, pillH);

        p->setPen(QPen(withAlpha(Qt::white, 24), 0.9));
        p->setBrush(withAlpha(m_surfaceColor.darker(125), 165));
        p->drawRoundedRect(pillRect, pillH * 0.5, pillH * 0.5);

        const double cy = pillRect.center().y();
        const double textY = cy + 3.4;

        drawGlowingOrb(p, QPointF(pillRect.left() + 12.0, cy), 2.3, primary.lighter(120), primary, glowScale * 0.85);
        p->setPen(withAlpha(m_textColor, 215));
        p->drawText(QPointF(pillRect.left() + 18.5, textY), QStringLiteral("L"));

        drawGlowingOrb(p, QPointF(pillRect.left() + 39.0, cy), 2.3, secondary.lighter(120), secondary, glowScale * 0.85);
        p->setPen(withAlpha(m_textColor, 215));
        p->drawText(QPointF(pillRect.left() + 45.5, textY), QStringLiteral("R"));
    }
}

void SpectrumItem::paintMirrorBars(QPainter *p, const QRectF &bounds) {
    const double padLeft = 14.0;
    const double padRight = 14.0;
    const double padTop = 14.0;

    const double plotLeft = bounds.left() + padLeft;
    const double plotRight = bounds.right() - padRight;
    const double plotW = std::max(10.0, plotRight - plotLeft);
    const double plotTop = bounds.top() + padTop;

    const double horizonY = bounds.top() + std::max(padTop + 20.0, bounds.height() * 0.77);
    const double upperH = std::max(10.0, horizonY - plotTop - 4.0);
    const double reflectionH = std::max(10.0, bounds.bottom() - horizonY);
    const double mirrorMaxH = std::max(6.0, reflectionH - 18.0);

    const QColor primary = effectiveColor(m_primaryColor);
    const QColor secondary = effectiveColor(m_secondaryColor);
    const QColor highlight = effectiveColor(m_highlightColor, 0.48);
    const double glowScale = m_bypassed ? 0.36 : 1.0;

    const double bassEnergy = m_analyzer ? m_analyzer->bassEnergy() : 0.0;
    const double midEnergy = m_analyzer ? m_analyzer->midEnergy() : 0.0;

    // 1. Soft atmospheric horizon glow mist reactive to bass & midrange energy.
    {
        QLinearGradient mist(QPointF(plotLeft, horizonY - 32.0), QPointF(plotLeft, horizonY + 28.0));
        const int peakAlpha = static_cast<int>((28.0 + 48.0 * std::max(bassEnergy, midEnergy * 0.85)) * glowScale);
        mist.setColorAt(0.0, withAlpha(primary, 0));
        mist.setColorAt(0.48, withAlpha(lerpColor(primary, secondary, 0.38), peakAlpha));
        mist.setColorAt(1.0, withAlpha(secondary, 0));
        p->fillRect(QRectF(plotLeft, horizonY - 32.0, plotW, 60.0), mist);
    }

    // 2. Whisper-subtle edge-faded horizontal hairlines (zero dark cage).
    for (int row = 1; row <= 3; ++row) {
        const double y = plotTop + upperH * (static_cast<double>(row) / 4.0);
        drawEdgeFadedHorizontalHairline(p, plotLeft, plotRight, y, m_gridColor, 44);
    }

    const std::array<float, kBandCount> zeroArr{};
    const auto &bands = m_analyzer ? m_analyzer->bandsData() : zeroArr;
    const auto &caps = m_analyzer ? m_analyzer->peakCapsData() : zeroArr;

    const double slotW = plotW / static_cast<double>(kBandCount);
    const double barW = std::max(2.0, slotW * 0.70);
    const double barOffset = (slotW - barW) * 0.5;
    const double pillTopR = std::min(barW * 0.5, 3.8);
    const double pillBotR = std::min(barW * 0.24, 1.4);

    // Smoked dark glass floor beneath the horizon.
    {
        QLinearGradient deckBg(QPointF(plotLeft, horizonY), QPointF(plotLeft, bounds.bottom()));
        deckBg.setColorAt(0.0, withAlpha(m_surfaceColor.darker(142), 110));
        deckBg.setColorAt(1.0, withAlpha(m_surfaceColor.darker(185), 210));
        p->fillRect(QRectF(bounds.left(), horizonY, bounds.width(), reflectionH), deckBg);
    }

    QPainterPath allActiveBarsPath;
    QPainterPath allReflectionBarsPath;

    // 3. Draw 64 pill-rounded vertical jewel-gradient OLED bars + mirrored reflections.
    for (int i = 0; i < kBandCount; ++i) {
        const double u = static_cast<double>(i) / static_cast<double>(kBandCount - 1);
        const double val = shapeBandValue(i, bands[i]);
        const double capVal = std::max(val, shapeBandValue(i, caps[i]));

        // Vibrant 3-stop jewel sweep across frequency (primary -> secondary -> highlight).
        QColor barMidHue;
        if (u < 0.52)
            barMidHue = lerpColor(primary, secondary, u / 0.52);
        else
            barMidHue = lerpColor(secondary, highlight, (u - 0.52) / 0.48 * 0.65);

        const QColor barBaseHue = lerpColor(primary, barMidHue, 0.58).darker(128);
        const QColor barCrestHue = lerpColor(barMidHue, highlight, 0.52);

        const double x = plotLeft + i * slotW + barOffset;
        const double h = std::max(val > 0.004 ? 2.5 : 0.0, val * upperH);

        if (h > 0.5) {
            const QRectF barRect(x, horizonY - h, barW, h);

            // Soft outer bloom behind energetic bars.
            if (val > 0.28 && !m_bypassed) {
                const double intensity = std::clamp((val - 0.25) / 0.75, 0.0, 1.0);
                p->setPen(Qt::NoPen);
                p->setBrush(withAlpha(barMidHue, static_cast<int>(26.0 * intensity)));
                p->drawRoundedRect(barRect.adjusted(-2.6, -3.0, 2.6, 0.5), pillTopR + 2.0, pillTopR + 2.0);
                p->setBrush(withAlpha(barCrestHue, static_cast<int>(36.0 * intensity)));
                p->drawRoundedRect(barRect.adjusted(-1.2, -1.4, 1.2, 0.0), pillTopR + 0.8, pillTopR + 0.8);
            }

            // Pill-rounded bar with vibrant 3-stop vertical jewel gradient.
            const QPainterPath barPath = buildPillBarPath(barRect, pillTopR, pillBotR);
            allActiveBarsPath.addPath(barPath);

            QLinearGradient barGrad(barRect.bottomLeft(), barRect.topLeft());
            barGrad.setColorAt(0.0, withAlpha(barBaseHue, 195));
            barGrad.setColorAt(0.54, withAlpha(barMidHue, 242));
            barGrad.setColorAt(1.0, withAlpha(barCrestHue, 255));

            p->setPen(Qt::NoPen);
            p->setBrush(barGrad);
            p->drawPath(barPath);

            // Subtle specular highlight cap right at the rounded crown of tall bars.
            if (h > 6.0 && !m_bypassed) {
                const QRectF capSheen(x + 0.6, barRect.top() + 0.6, std::max(1.0, barW - 1.2), std::min(3.0, h * 0.22));
                p->setBrush(withAlpha(Qt::white, 72));
                p->drawRoundedRect(capSheen, capSheen.height() * 0.5, capSheen.height() * 0.5);
            }

            // Sleek mirrored reflection on dark glass below the horizon.
            const double refH = std::min(mirrorMaxH, h * 0.34);
            if (refH > 1.2) {
                const QRectF refRect(x, horizonY + 1.8, barW, refH);
                const QPainterPath refPath = buildPillBarPath(refRect, pillBotR, pillTopR);
                allReflectionBarsPath.addPath(refPath);

                QLinearGradient refGrad(refRect.topLeft(), refRect.bottomLeft());
                refGrad.setColorAt(0.0, withAlpha(barMidHue, static_cast<int>(84 * glowScale)));
                refGrad.setColorAt(0.50, withAlpha(barBaseHue, static_cast<int>(26 * glowScale)));
                refGrad.setColorAt(1.0, withAlpha(barBaseHue, 0));
                p->setPen(Qt::NoPen);
                p->setBrush(refGrad);
                p->drawPath(refPath);
            }
        }

        // Glowing soft-bloom floating peak capsule.
        if (capVal > 0.015) {
            const double capH = 2.6;
            const double capY = std::clamp(horizonY - capVal * upperH - 4.4, plotTop, horizonY - 3.5);
            const QRectF capRect(x, capY, barW, capH);
            const double capR = capH * 0.5;

            if (!m_bypassed) {
                p->setPen(Qt::NoPen);
                p->setBrush(withAlpha(barMidHue, 44));
                p->drawRoundedRect(capRect.adjusted(-2.2, -2.2, 2.2, 2.2), capR + 2.0, capR + 2.0);
                p->setBrush(withAlpha(highlight, 88));
                p->drawRoundedRect(capRect.adjusted(-0.9, -0.9, 0.9, 0.9), capR + 0.8, capR + 0.8);
            }
            p->setPen(Qt::NoPen);
            p->setBrush(withAlpha(lerpColor(barCrestHue, Qt::white, 0.32), m_bypassed ? 155 : 250));
            p->drawRoundedRect(capRect, capR, capR);
        }
    }

    // 4. Precision fine OLED micro-segments clipped cleanly ONLY inside the active bars & reflections.
    constexpr double kSegmentPitch = 4.0;
    if (!allActiveBarsPath.isEmpty()) {
        p->save();
        p->setClipPath(allActiveBarsPath, Qt::IntersectClip);
        p->setPen(QPen(withAlpha(m_surfaceColor.darker(185), 175), 1.05));
        for (double y = horizonY - kSegmentPitch; y > plotTop; y -= kSegmentPitch)
            p->drawLine(QPointF(plotLeft, y), QPointF(plotRight, y));
        p->restore();
    }
    if (!allReflectionBarsPath.isEmpty()) {
        p->save();
        p->setClipPath(allReflectionBarsPath, Qt::IntersectClip);
        p->setPen(QPen(withAlpha(m_surfaceColor.darker(190), 125), 1.0));
        for (double y = horizonY + 1.8 + kSegmentPitch; y < bounds.bottom() - 12.0; y += kSegmentPitch)
            p->drawLine(QPointF(plotLeft, y), QPointF(plotRight, y));
        p->restore();
    }

    // 5. Razor-sharp luminous horizon glass line separating OLED bars and dark reflection.
    QLinearGradient horizonLineGrad(QPointF(plotLeft, horizonY), QPointF(plotRight, horizonY));
    horizonLineGrad.setColorAt(0.0, withAlpha(primary, 42));
    horizonLineGrad.setColorAt(0.28, withAlpha(primary, m_bypassed ? 92 : 185));
    horizonLineGrad.setColorAt(0.55, withAlpha(highlight, m_bypassed ? 98 : 215));
    horizonLineGrad.setColorAt(0.82, withAlpha(secondary, m_bypassed ? 92 : 185));
    horizonLineGrad.setColorAt(1.0, withAlpha(secondary, 42));
    p->setPen(QPen(horizonLineGrad, 1.25));
    p->drawLine(QPointF(plotLeft, horizonY + 0.5), QPointF(plotRight, horizonY + 0.5));

    // 6. Embedded minimal frequency labels (`30 · 60 · 125 · 250 · 500 · 1k · 2k · 4k · 8k · 16k`).
    drawEmbeddedFreqAxis(p, plotLeft, plotW, horizonY, bounds.bottom() - 6.0, m_textColor, m_gridColor, false, plotTop);
}

void SpectrumItem::paintVectorscope(QPainter *p, const QRectF &bounds) {
    const QColor primary = effectiveColor(m_primaryColor);
    const QColor secondary = effectiveColor(m_secondaryColor);
    const QColor highlight = effectiveColor(m_highlightColor, 0.45);
    const double glowScale = m_bypassed ? 0.36 : 1.0;

    const double bassEnergy = m_analyzer ? m_analyzer->bassEnergy() : 0.0;
    const double corr = m_analyzer ? std::clamp(m_analyzer->stereoCorrelation(), -1.0, 1.0) : 0.0;
    const double widthVal = m_analyzer ? std::clamp(m_analyzer->stereoWidth(), 0.0, 1.0) : 0.0;

    const double availH = std::max(44.0, bounds.height() - 36.0);
    const double availW = std::max(44.0, bounds.width() - 40.0);
    const double radius = std::max(28.0, std::min(availH * 0.44, availW * 0.255));
    const QPointF center(bounds.center().x(), bounds.center().y() + 4.0);

    // 1. Rich circular smoked-glass instrument bezel & recessed optical lens interior.
    {
        // Soft ambient halo radiating gently behind the glass bezel.
        QRadialGradient backHalo(center, radius * 1.38);
        backHalo.setColorAt(0.0, withAlpha(primary, static_cast<int>((36.0 + 52.0 * bassEnergy) * glowScale)));
        backHalo.setColorAt(0.58, withAlpha(secondary, static_cast<int>((16.0 + 26.0 * m_spatialXtc) * glowScale)));
        backHalo.setColorAt(1.0, withAlpha(m_surfaceColor, 0));
        p->setPen(Qt::NoPen);
        p->setBrush(backHalo);
        p->drawEllipse(center, radius * 1.38, radius * 1.38);

        // Outer subtle machined bevel shadow.
        p->setPen(QPen(QColor(0, 0, 0, 128), 3.6));
        p->setBrush(Qt::NoBrush);
        p->drawEllipse(center, radius + 1.6, radius + 1.6);

        // Deep smoked-glass circular lens interior.
        QRadialGradient lensFill(center - QPointF(0.0, radius * 0.16), radius * 1.08);
        lensFill.setColorAt(0.0, withAlpha(m_surfaceColor.lighter(118), 232));
        lensFill.setColorAt(0.62, withAlpha(m_surfaceColor.darker(118), 242));
        lensFill.setColorAt(1.0, withAlpha(m_surfaceColor.darker(160), 252));
        p->setPen(Qt::NoPen);
        p->setBrush(lensFill);
        p->drawEllipse(center, radius, radius);

        // Reactive warm phosphor glow pool inside the lens center.
        QRadialGradient innerGlow(center, radius * 0.92);
        innerGlow.setColorAt(0.0, withAlpha(primary, static_cast<int>((46.0 + 56.0 * bassEnergy) * glowScale)));
        innerGlow.setColorAt(0.55, withAlpha(secondary, static_cast<int>((18.0 + 24.0 * m_spatialXtc) * glowScale)));
        innerGlow.setColorAt(1.0, withAlpha(primary, 0));
        p->setBrush(innerGlow);
        p->drawEllipse(center, radius - 1.0, radius - 1.0);

        // Subtle curved top-glass Fresnel specular reflection crescent.
        QLinearGradient bezelRim(QPointF(center.x(), center.y() - radius), QPointF(center.x(), center.y() + radius));
        bezelRim.setColorAt(0.0, withAlpha(Qt::white, 86));
        bezelRim.setColorAt(0.30, withAlpha(m_gridColor.lighter(145), 175));
        bezelRim.setColorAt(0.75, withAlpha(m_gridColor, 145));
        bezelRim.setColorAt(1.0, withAlpha(Qt::black, 140));
        p->setBrush(Qt::NoBrush);
        p->setPen(QPen(bezelRim, 1.5));
        p->drawEllipse(center, radius, radius);

        QLinearGradient innerSpec(QPointF(center.x(), center.y() - radius), QPointF(center.x(), center.y()));
        innerSpec.setColorAt(0.0, withAlpha(Qt::white, 34));
        innerSpec.setColorAt(1.0, withAlpha(Qt::white, 0));
        p->setPen(QPen(innerSpec, 1.0));
        p->drawEllipse(center, radius - 1.6, radius - 1.6);
    }

    // 2. Radial concentric depth rings (25%, 50%, 75%) and graduated degree reticle ticks.
    p->setBrush(Qt::NoBrush);
    p->setPen(QPen(withAlpha(m_gridColor.lighter(120), 68), 0.9));
    p->drawEllipse(center, radius * 0.25, radius * 0.25);
    p->setPen(QPen(withAlpha(m_gridColor.lighter(120), 92), 0.95));
    p->drawEllipse(center, radius * 0.50, radius * 0.50);
    p->setPen(QPen(withAlpha(m_gridColor.lighter(120), 115), 1.0));
    p->drawEllipse(center, radius * 0.75, radius * 0.75);

    for (int deg = 0; deg < 360; deg += 5) {
        const double rad = static_cast<double>(deg) * kPi / 180.0;
        const bool major = (deg % 45 == 0);
        const bool medium = (deg % 15 == 0);
        const double tickLen = major ? 7.0 : (medium ? 4.2 : 2.2);
        const double innerR = radius - 1.5 - tickLen;
        const double outerR = radius - 1.5;
        const QColor tickCol = major ? withAlpha(m_textColor, 155)
                                     : (medium ? withAlpha(m_gridColor.lighter(135), 135)
                                               : withAlpha(m_gridColor.lighter(120), 62));
        p->setPen(QPen(tickCol, major ? 1.15 : 0.85));
        p->drawLine(QPointF(center.x() + innerR * std::cos(rad), center.y() - innerR * std::sin(rad)),
                    QPointF(center.x() + outerR * std::cos(rad), center.y() - outerR * std::sin(rad)));
    }

    // 3. Graduated `-S / M / +S` and `L / R` luminous hairlines.
    {
        QPen msPen(withAlpha(m_textColor, 76), 0.95, Qt::DashLine);
        msPen.setDashPattern({3.0, 4.0});
        p->setPen(msPen);
        p->drawLine(QPointF(center.x(), center.y() - radius + 8.0), QPointF(center.x(), center.y() + radius - 8.0));
        p->drawLine(QPointF(center.x() - radius + 8.0, center.y()), QPointF(center.x() + radius - 8.0, center.y()));

        const double diag = (radius - 6.0) * 0.70710678;
        QLinearGradient lAxisGrad(QPointF(center.x() - diag, center.y() - diag),
                                  QPointF(center.x() + diag, center.y() + diag));
        lAxisGrad.setColorAt(0.0, withAlpha(primary, 135));
        lAxisGrad.setColorAt(0.5, withAlpha(primary, 52));
        lAxisGrad.setColorAt(1.0, withAlpha(primary, 110));
        p->setPen(QPen(lAxisGrad, 1.05));
        p->drawLine(QPointF(center.x() - diag, center.y() - diag), QPointF(center.x() + diag, center.y() + diag));

        QLinearGradient rAxisGrad(QPointF(center.x() + diag, center.y() - diag),
                                  QPointF(center.x() - diag, center.y() + diag));
        rAxisGrad.setColorAt(0.0, withAlpha(secondary, 135));
        rAxisGrad.setColorAt(0.5, withAlpha(secondary, 52));
        rAxisGrad.setColorAt(1.0, withAlpha(secondary, 110));
        p->setPen(QPen(rAxisGrad, 1.05));
        p->drawLine(QPointF(center.x() + diag, center.y() - diag), QPointF(center.x() - diag, center.y() + diag));
    }

    // Subtle spatial XTC outer luminous shimmer arcs hugging the bezel when XTC > 0.
    if (m_spatialXtc > 0.04 && !m_bypassed) {
        const double xtcR = radius + 6.5;
        const QRectF xtcRect(center.x() - xtcR, center.y() - xtcR, xtcR * 2.0, xtcR * 2.0);
        const int spanDeg = static_cast<int>(std::round(18.0 + 44.0 * m_spatialXtc));
        p->setPen(QPen(withAlpha(secondary, static_cast<int>(45.0 + 85.0 * m_spatialXtc)), 2.2, Qt::SolidLine, Qt::RoundCap));
        p->drawArc(xtcRect, -(spanDeg / 2) * 16, spanDeg * 16);
        p->drawArc(xtcRect, (180 - spanDeg / 2) * 16, spanDeg * 16);
    }

    // Cleanly placed reticle labels (`M`, `L`, `R`, `-S`, `+S`).
    const QFont reticleFont = makeMonoFont(9.5, QFont::DemiBold);
    p->setFont(reticleFont);
    const QFontMetricsF rfm(reticleFont);
    const auto drawCenteredLabel = [&](const QPointF &pos, const QString &txt, const QColor &col) {
        const double w = rfm.horizontalAdvance(txt);
        const double h = rfm.ascent();
        p->setPen(col);
        p->drawText(QPointF(pos.x() - w * 0.5, pos.y() + h * 0.35), txt);
    };
    const double lblR = radius + 12.0;
    const double innerDiag = (radius - 20.0) * 0.70710678;
    const QPointF lLabelPos(center.x() - innerDiag, center.y() - innerDiag);
    const QPointF rLabelPos(center.x() + innerDiag, center.y() - innerDiag);
    // Subtle dark lens backing breaks the 45-degree hairline cleanly behind L / R glyphs.
    p->setPen(Qt::NoPen);
    p->setBrush(withAlpha(m_surfaceColor.darker(145), 215));
    p->drawEllipse(lLabelPos, 8.0, 8.0);
    p->drawEllipse(rLabelPos, 8.0, 8.0);

    drawCenteredLabel(QPointF(center.x(), center.y() - lblR), QStringLiteral("M"), withAlpha(m_textColor, 215));
    drawCenteredLabel(lLabelPos, QStringLiteral("L"), withAlpha(primary.lighter(118), 248));
    drawCenteredLabel(rLabelPos, QStringLiteral("R"), withAlpha(secondary.lighter(118), 248));
    drawCenteredLabel(QPointF(center.x() - radius + 19.0, center.y() - 9.0), QStringLiteral("-S"), withAlpha(m_textColor, 165));
    drawCenteredLabel(QPointF(center.x() + radius - 19.0, center.y() - 9.0), QStringLiteral("+S"), withAlpha(m_textColor, 165));

    // 4. Multi-pass glowing phosphor Lissajous stereo cloud (smooth curves + soft wide bloom + hot filament core).
    if (m_analyzer) {
        p->save();
        QPainterPath circleClip;
        circleClip.addEllipse(center, radius - 2.0, radius - 2.0);
        p->setClipPath(circleClip, Qt::IntersectClip);

        const double scale = radius * 0.89;
        const auto drawCloudFrame = [&](const std::array<QPointF, 128> &pts, double opacityMul, bool liveFrame) {
            constexpr int kCount = AudioAnalyzer::kLissajousCount;
            std::array<QPointF, kCount> screenPts;
            for (int i = 0; i < kCount; ++i)
                screenPts[i] = QPointF(center.x() + pts[i].x() * scale, center.y() - pts[i].y() * scale);

            p->setBrush(Qt::NoBrush);
            for (int i = 0; i < kCount - 1; ++i) {
                const QPointF &p0 = screenPts[std::max(0, i - 1)];
                const QPointF &p1 = screenPts[i];
                const QPointF &p2 = screenPts[i + 1];
                const QPointF &p3 = screenPts[std::min(kCount - 1, i + 2)];

                QPainterPath seg;
                seg.moveTo(p1);
                seg.cubicTo(p1 + (p2 - p0) / 6.0, p2 - (p3 - p1) / 6.0, p2);

                const double sideAmt = std::clamp(std::abs(pts[i].x()) * 1.45, 0.0, 1.0);
                const double mag = std::clamp(std::hypot(pts[i].x(), pts[i].y()), 0.0, 1.0);
                const QColor segColor = lerpColor(primary, secondary, sideAmt);

                if (liveFrame) {
                    // Pass 1: Wide soft phosphor bloom.
                    p->setPen(QPen(withAlphaF(segColor, 0.12 * opacityMul * glowScale), 9.8, Qt::SolidLine, Qt::RoundCap));
                    p->drawPath(seg);
                    // Pass 2: Medium luminous phosphor halo.
                    p->setPen(QPen(withAlphaF(lerpColor(segColor, highlight, 0.22), 0.28 * opacityMul * glowScale), 4.3, Qt::SolidLine, Qt::RoundCap));
                    p->drawPath(seg);
                    // Pass 3: Crisp incandescent hot filament core.
                    const QColor hotCore = lerpColor(lerpColor(segColor, highlight, 0.45), Qt::white, 0.28 * mag);
                    p->setPen(QPen(withAlphaF(hotCore, (m_bypassed ? 0.68 : 0.96) * opacityMul), 1.65, Qt::SolidLine, Qt::RoundCap));
                    p->drawPath(seg);
                } else {
                    // Fading persistence vapor trail.
                    p->setPen(QPen(withAlphaF(segColor, 0.14 * opacityMul * glowScale), 4.8, Qt::SolidLine, Qt::RoundCap));
                    p->drawPath(seg);
                    p->setPen(QPen(withAlphaF(lerpColor(segColor, highlight, 0.20), 0.40 * opacityMul), 1.25, Qt::SolidLine, Qt::RoundCap));
                    p->drawPath(seg);
                }
            }

            // Selective luminous phosphor spark orbs along high-energy stereo points.
            if (liveFrame) {
                for (int i = 0; i < kCount; i += 3) {
                    const double mag = std::hypot(pts[i].x(), pts[i].y());
                    if (mag < 0.12)
                        continue;
                    const double sideAmt = std::clamp(std::abs(pts[i].x()) * 1.5, 0.0, 1.0);
                    const QColor ptColor = lerpColor(primary, secondary, sideAmt);
                    drawGlowingOrb(p, screenPts[i], 1.45 + 0.55 * std::min(1.0, mag),
                                   lerpColor(ptColor, highlight, 0.55), ptColor, glowScale * 0.72);
                }
            }
        };

        if (m_vectorTrail.size() > 1) {
            const int trailCount = static_cast<int>(m_vectorTrail.size()) - 1;
            for (int t = 0; t < trailCount; ++t) {
                const double fade = 0.16 + 0.22 * static_cast<double>(t) / std::max(1, trailCount);
                drawCloudFrame(m_vectorTrail[t], fade, false);
            }
        }
        drawCloudFrame(m_analyzer->lissajousData(), 1.0, true);
        p->restore();
    }

    // 5. Sleek rounded outer arc gauges for Stereo Width % (left) and Phase Correlation -1..+1 (right).
    const double arcR = radius + 19.0;
    const QRectF arcRect(center.x() - arcR, center.y() - arcR, arcR * 2.0, arcR * 2.0);
    const QColor okCol = m_bypassed ? effectiveColor(QColor(QStringLiteral("#7EA84C"))) : QColor(QStringLiteral("#4ADE80"));
    const QColor warnCol = m_bypassed ? effectiveColor(QColor(QStringLiteral("#C9A638"))) : QColor(QStringLiteral("#FBBF24"));
    const QColor dangerCol = m_bypassed ? effectiveColor(QColor(QStringLiteral("#C95A3C"))) : QColor(QStringLiteral("#F87171"));

    const auto drawReadoutPill = [&](const QRectF &pillRect, const QString &text, const QColor &accentCol) {
        p->setPen(QPen(withAlpha(accentCol, 85), 1.0));
        p->setBrush(withAlpha(m_surfaceColor.darker(132), 205));
        p->drawRoundedRect(pillRect, pillRect.height() * 0.5, pillRect.height() * 0.5);

        // Subtle inner top specular rim on readout pill.
        p->setPen(QPen(withAlpha(Qt::white, 26), 0.8));
        p->drawLine(QPointF(pillRect.left() + pillRect.height() * 0.45, pillRect.top() + 0.8),
                    QPointF(pillRect.right() - pillRect.height() * 0.45, pillRect.top() + 0.8));

        const QFont valFont = makeMonoFont(11.0, QFont::DemiBold);
        p->setFont(valFont);
        p->setPen(accentCol);
        p->drawText(pillRect, Qt::AlignCenter, text);
    };

    // --- Right Phase Correlation Arc (-42° to +42°) ---
    {
        constexpr double kHalfSpan = 42.0;
        p->setBrush(Qt::NoBrush);
        // Recessed smoked-glass arc channel.
        p->setPen(QPen(withAlpha(Qt::white, 24), 6.6, Qt::SolidLine, Qt::RoundCap));
        p->drawArc(arcRect, static_cast<int>(-kHalfSpan * 16.0), static_cast<int>(kHalfSpan * 2.0 * 16.0));
        p->setPen(QPen(withAlpha(m_surfaceColor.darker(155), 220), 4.8, Qt::SolidLine, Qt::RoundCap));
        p->drawArc(arcRect, static_cast<int>(-kHalfSpan * 16.0), static_cast<int>(kHalfSpan * 2.0 * 16.0));

        const QColor corrCol = (corr >= 0.25) ? okCol : (corr >= -0.15 ? warnCol : dangerCol);
        const int corrSpan16 = static_cast<int>(std::round(corr * kHalfSpan * 16.0));
        p->setPen(QPen(withAlpha(corrCol, static_cast<int>(64 * glowScale)), 9.0, Qt::SolidLine, Qt::RoundCap));
        p->drawArc(arcRect, 0, corrSpan16);
        p->setPen(QPen(corrCol, 3.8, Qt::SolidLine, Qt::RoundCap));
        p->drawArc(arcRect, 0, corrSpan16);

        // Glowing indicator bead on correlation arc.
        const double corrRad = (corr * kHalfSpan) * kPi / 180.0;
        const QPointF dotPos(center.x() + arcR * std::cos(corrRad), center.y() - arcR * std::sin(corrRad));
        drawGlowingOrb(p, dotPos, 3.0, lerpColor(corrCol, Qt::white, 0.35), corrCol, glowScale);

        // End ticks (+1, 0, -1).
        const QFont tickFont = makeMonoFont(9.0, QFont::Medium);
        p->setFont(tickFont);
        const double tickR = arcR + 13.0;
        drawCenteredLabel(QPointF(center.x() + tickR * std::cos(kHalfSpan * kPi / 180.0),
                                  center.y() - tickR * std::sin(kHalfSpan * kPi / 180.0)),
                          QStringLiteral("+1"), withAlpha(okCol, 225));
        drawCenteredLabel(QPointF(center.x() + tickR, center.y()),
                          QStringLiteral("0"), withAlpha(m_textColor, 155));
        drawCenteredLabel(QPointF(center.x() + tickR * std::cos(-kHalfSpan * kPi / 180.0),
                                  center.y() - tickR * std::sin(-kHalfSpan * kPi / 180.0)),
                          QStringLiteral("-1"), withAlpha(dangerCol, 225));

        const QString corrStr = QStringLiteral("Ø %1%2")
                                    .arg(corr >= 0.0 ? QStringLiteral("+") : QString())
                                    .arg(corr, 0, 'f', 2);
        const QFont valFont = makeMonoFont(11.0, QFont::DemiBold);
        const QFontMetricsF vfm(valFont);
        const double pillW = vfm.horizontalAdvance(corrStr) + 18.0;
        const double pillH = 24.0;
        const double rightStart = center.x() + tickR + 14.0;
        if (bounds.right() - rightStart >= pillW + 4.0) {
            drawReadoutPill(QRectF(rightStart, center.y() - pillH * 0.5, pillW, pillH), corrStr, corrCol);
        } else {
            drawReadoutPill(QRectF(bounds.right() - pillW - 10.0, bounds.bottom() - pillH - 8.0, pillW, pillH),
                            corrStr, corrCol);
        }
    }

    // --- Left Stereo Width Arc (222° bottom -> 138° top) ---
    {
        constexpr double kStartTop = 138.0;
        constexpr double kFullSpan = 84.0;
        constexpr double kStartBottom = kStartTop + kFullSpan;
        p->setBrush(Qt::NoBrush);

        // Recessed smoked-glass arc channel.
        p->setPen(QPen(withAlpha(Qt::white, 24), 6.6, Qt::SolidLine, Qt::RoundCap));
        p->drawArc(arcRect, static_cast<int>(kStartTop * 16.0), static_cast<int>(kFullSpan * 16.0));
        p->setPen(QPen(withAlpha(m_surfaceColor.darker(155), 220), 4.8, Qt::SolidLine, Qt::RoundCap));
        p->drawArc(arcRect, static_cast<int>(kStartTop * 16.0), static_cast<int>(kFullSpan * 16.0));

        QLinearGradient widthGrad(QPointF(center.x() - arcR, center.y() + arcR * 0.72),
                                  QPointF(center.x() - arcR, center.y() - arcR * 0.72));
        widthGrad.setColorAt(0.0, primary);
        widthGrad.setColorAt(0.62, secondary);
        widthGrad.setColorAt(1.0, highlight);

        const int widthSpan16 = static_cast<int>(std::round(-widthVal * kFullSpan * 16.0));
        p->setPen(QPen(withAlpha(secondary, static_cast<int>(64 * glowScale)), 9.0, Qt::SolidLine, Qt::RoundCap));
        p->drawArc(arcRect, static_cast<int>(kStartBottom * 16.0), widthSpan16);
        p->setPen(QPen(widthGrad, 3.8, Qt::SolidLine, Qt::RoundCap));
        p->drawArc(arcRect, static_cast<int>(kStartBottom * 16.0), widthSpan16);

        // Glowing indicator bead on width arc.
        const double widthDeg = kStartBottom - widthVal * kFullSpan;
        const double widthRad = widthDeg * kPi / 180.0;
        const QPointF dotPos(center.x() + arcR * std::cos(widthRad), center.y() - arcR * std::sin(widthRad));
        const QColor beadCol = lerpColor(primary, secondary, widthVal);
        drawGlowingOrb(p, dotPos, 3.0, lerpColor(beadCol, highlight, 0.55), beadCol, glowScale);

        const QString widthStr = QStringLiteral("↔ %1%").arg(static_cast<int>(std::round(widthVal * 100.0)));
        const QFont valFont = makeMonoFont(11.0, QFont::DemiBold);
        const QFontMetricsF vfm(valFont);
        const double pillW = vfm.horizontalAdvance(widthStr) + 18.0;
        const double pillH = 24.0;
        const double leftEnd = center.x() - arcR - 18.0;
        const QColor widthAccent = lerpColor(primary, secondary, 0.52).lighter(110);
        if (leftEnd - bounds.left() >= pillW + 4.0) {
            drawReadoutPill(QRectF(leftEnd - pillW, center.y() - pillH * 0.5, pillW, pillH), widthStr, widthAccent);
        } else {
            drawReadoutPill(QRectF(bounds.left() + 10.0, bounds.bottom() - pillH - 8.0, pillW, pillH),
                            widthStr, widthAccent);
        }
    }
}
