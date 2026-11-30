#include "theme_catalog.h"

#include "theme.h"

#include <QDateTime>
#include <QDir>
#include <QFile>
#include <QFileInfo>
#include <QJsonArray>
#include <QJsonDocument>
#include <QJsonObject>
#include <QRandomGenerator>
#include <QRegularExpression>
#include <QSaveFile>
#include <QUuid>

#include <algorithm>
#include <array>
#include <cmath>

namespace {

constexpr int kMaxUndoHistory = 50;
constexpr qint64 kUndoCoalesceMs = 450;

struct Hsl {
    double h = 0.0; // 0..360
    double s = 0.0; // 0..1
    double l = 0.0; // 0..1
};

inline double clamp01(double v) {
    return std::clamp(v, 0.0, 1.0);
}

inline double finiteOr(double v, double fallback) {
    return std::isfinite(v) ? v : fallback;
}

inline double wrapHue(double deg) {
    double h = std::fmod(deg, 360.0);
    if (h < 0.0)
        h += 360.0;
    return h;
}

inline double hueDistance(double a, double b) {
    const double d = std::abs(wrapHue(a) - wrapHue(b));
    return std::min(d, 360.0 - d);
}

Hsl colorToHsl(const QColor &c) {
    const double r = c.redF();
    const double g = c.greenF();
    const double b = c.blueF();
    const double mx = std::max({r, g, b});
    const double mn = std::min({r, g, b});
    const double l = 0.5 * (mx + mn);
    const double d = mx - mn;
    if (d < 1e-5)
        return {0.0, 0.0, l};
    const double s = (l > 0.5) ? (d / (2.0 - mx - mn)) : (d / (mx + mn));
    double h = 0.0;
    if (mx == r)
        h = (g - b) / d + (g < b ? 6.0 : 0.0);
    else if (mx == g)
        h = (b - r) / d + 2.0;
    else
        h = (r - g) / d + 4.0;
    return {wrapHue(h * 60.0), clamp01(s), clamp01(l)};
}

QColor hslToColor(double hDeg, double s, double l) {
    const double h = wrapHue(hDeg) / 360.0;
    const double sc = clamp01(s);
    const double lc = clamp01(l);
    if (sc < 1e-5) {
        const int v = std::clamp(static_cast<int>(std::lround(lc * 255.0)), 0, 255);
        return QColor(v, v, v);
    }
    const auto hue2rgb = [](double p, double q, double t) {
        if (t < 0.0) t += 1.0;
        if (t > 1.0) t -= 1.0;
        if (t < 1.0 / 6.0) return p + (q - p) * 6.0 * t;
        if (t < 0.5) return q;
        if (t < 2.0 / 3.0) return p + (q - p) * (2.0 / 3.0 - t) * 6.0;
        return p;
    };
    const double q = (lc < 0.5) ? (lc * (1.0 + sc)) : (lc + sc - lc * sc);
    const double p = 2.0 * lc - q;
    const int r = std::clamp(static_cast<int>(std::lround(hue2rgb(p, q, h + 1.0 / 3.0) * 255.0)), 0, 255);
    const int g = std::clamp(static_cast<int>(std::lround(hue2rgb(p, q, h) * 255.0)), 0, 255);
    const int b = std::clamp(static_cast<int>(std::lround(hue2rgb(p, q, h - 1.0 / 3.0) * 255.0)), 0, 255);
    return QColor(r, g, b);
}

QColor mixColors(const QColor &a, const QColor &b, double t) {
    const double tc = clamp01(t);
    const double u = 1.0 - tc;
    return QColor(
        std::clamp(static_cast<int>(std::lround(a.red() * u + b.red() * tc)), 0, 255),
        std::clamp(static_cast<int>(std::lround(a.green() * u + b.green() * tc)), 0, 255),
        std::clamp(static_cast<int>(std::lround(a.blue() * u + b.blue() * tc)), 0, 255));
}

QString normalizeHexColor(const QString &raw) {
    const QString trimmed = raw.trimmed();
    if (trimmed.isEmpty())
        return {};
    const QColor c(trimmed);
    return c.isValid() ? c.name(QColor::HexRgb).toUpper() : QString();
}

QColor ensureContrast(const QColor &fg, const QColor &bg, double minRatio, bool isDarkBg) {
    if (ThemeCatalog::contrastRatio(fg, bg) >= minRatio)
        return fg;
    const QColor target = isDarkBg ? QColor(246, 248, 252) : QColor(15, 18, 26);
    double lo = 0.0;
    double hi = 0.94;
    QColor best = mixColors(fg, target, hi);
    for (int step = 0; step < 9; ++step) {
        const double mid = 0.5 * (lo + hi);
        const QColor cand = mixColors(fg, target, mid);
        if (ThemeCatalog::contrastRatio(cand, bg) >= minRatio) {
            best = cand;
            hi = mid;
        } else {
            lo = mid;
        }
    }
    return best;
}

QColor deriveSecondary(const QColor &primary, bool isDark) {
    const Hsl hsl = colorToHsl(primary);
    if (hsl.s < 0.08)
        return isDark ? QColor(QStringLiteral("#94A3B8")) : QColor(QStringLiteral("#3B82F6"));
    const double shift = (hsl.h < 32.0) ? 26.0 : ((hsl.h > 120.0) ? 38.0 : 48.0);
    double secH = wrapHue(hsl.h + shift);
    if (secH >= 58.0 && secH <= 112.0)
        secH = wrapHue(hsl.h - 34.0);
    const double secS = std::clamp(hsl.s * 1.08, 0.56, 0.90);
    const double secL = isDark ? std::clamp(hsl.l + 0.10, 0.60, 0.76)
                               : std::clamp(hsl.l - 0.04, 0.34, 0.50);
    return hslToColor(secH, secS, secL);
}

QColor deriveHighlight(const QColor &primary, bool isDark) {
    const Hsl hsl = colorToHsl(primary);
    if (hsl.s < 0.08)
        return isDark ? QColor(QStringLiteral("#F8FAFC")) : QColor(QStringLiteral("#0F766E"));
    double hiH = wrapHue(hsl.h + 162.0);
    if (hiH >= 62.0 && hiH <= 108.0)
        hiH = (hsl.h > 240.0) ? 44.0 : 172.0;
    const double hiS = std::clamp(hsl.s * 1.08, 0.62, 0.92);
    const double hiL = isDark ? std::clamp(hsl.l + 0.16, 0.70, 0.84)
                              : std::clamp(hsl.l - 0.08, 0.28, 0.46);
    return hslToColor(hiH, hiS, hiL);
}

QString readTomlString(const QString &content, const QString &key) {
    const QRegularExpression re(
        QStringLiteral(R"re(^\s*%1\s*=\s*["']([^"']+)["'])re").arg(QRegularExpression::escape(key)),
        QRegularExpression::MultilineOption);
    const auto m = re.match(content);
    return m.hasMatch() ? m.captured(1).trimmed() : QString();
}

QColor readTomlColor(const QString &content, const QString &key, const QColor &fallback = {}) {
    const QString hex = Theme::readColorKey(content, key);
    if (!hex.isEmpty()) {
        const QColor c(hex);
        if (c.isValid())
            return c;
    }
    return fallback;
}

QVariantMap makePaletteMap(const QString &id, const QString &name, const QString &category,
                           bool isDark, bool isLive, const QColor &bg, const QColor &surface,
                           const QColor &surfaceElevated, const QColor &border, const QColor &fg,
                           const QColor &muted, const QColor &primary, const QColor &secondary,
                           const QColor &highlight, const QColor &ok, const QColor &warn,
                           const QColor &danger) {
    QVariantMap m;
    m.insert(QStringLiteral("id"), id);
    m.insert(QStringLiteral("name"), name);
    m.insert(QStringLiteral("category"), category);
    m.insert(QStringLiteral("isDark"), isDark);
    m.insert(QStringLiteral("isLive"), isLive);
    m.insert(QStringLiteral("bg"), bg.name(QColor::HexRgb).toUpper());
    m.insert(QStringLiteral("surface"), surface.name(QColor::HexRgb).toUpper());
    m.insert(QStringLiteral("surfaceElevated"), surfaceElevated.name(QColor::HexRgb).toUpper());
    m.insert(QStringLiteral("border"), border.name(QColor::HexRgb).toUpper());
    m.insert(QStringLiteral("fg"), fg.name(QColor::HexRgb).toUpper());
    m.insert(QStringLiteral("muted"), muted.name(QColor::HexRgb).toUpper());
    m.insert(QStringLiteral("primary"), primary.name(QColor::HexRgb).toUpper());
    m.insert(QStringLiteral("secondary"), secondary.name(QColor::HexRgb).toUpper());
    m.insert(QStringLiteral("highlight"), highlight.name(QColor::HexRgb).toUpper());
    m.insert(QStringLiteral("ok"), ok.name(QColor::HexRgb).toUpper());
    m.insert(QStringLiteral("warn"), warn.name(QColor::HexRgb).toUpper());
    m.insert(QStringLiteral("danger"), danger.name(QColor::HexRgb).toUpper());
    return m;
}

// Applies the 6 real-time non-destructive color grading controls to any color token.
// `hueScale` lets surfaces receive gentler hue rotation than accents so neutrals stay tasteful.
QColor applyColorGrading(const QColor &input, const ThemeCatalog::StyleState &st,
                         double hueScale, double vibranceScale, bool affectLuminance) {
    const bool noGrade = std::abs(st.gradeHueShift) < 0.05 && std::abs(st.gradeVibrance) < 0.05 &&
                         std::abs(st.gradeContrast) < 0.05 && std::abs(st.gradeTemperature) < 0.05 &&
                         std::abs(st.gradeShadows) < 0.05 && std::abs(st.gradeHighlights) < 0.05;
    if (noGrade)
        return input;

    Hsl hsl = colorToHsl(input);

    // 1. Hue shift
    if (std::abs(st.gradeHueShift) >= 0.05 && hsl.s > 0.03) {
        hsl.h = wrapHue(hsl.h + st.gradeHueShift * hueScale);
    }

    // 2. Vibrance (perceptual saturation curve: boosts subtle hues gently without harsh clipping)
    if (std::abs(st.gradeVibrance) >= 0.05) {
        const double v = (st.gradeVibrance / 50.0) * vibranceScale; // -1..+1
        if (v > 0.0)
            hsl.s = clamp01(hsl.s + v * 0.42 * (1.0 - hsl.s) * (0.25 + 0.75 * std::min(1.0, hsl.s * 3.0)));
        else
            hsl.s = clamp01(hsl.s * (1.0 + v * 0.78));
    }

    // 3. Contrast, Shadows & Highlights in perceptual lightness
    if (affectLuminance) {
        if (std::abs(st.gradeContrast) >= 0.05) {
            const double factor = 1.0 + (st.gradeContrast / 100.0) * 1.15;
            hsl.l = clamp01(0.5 + (hsl.l - 0.5) * factor);
        }
        if (std::abs(st.gradeShadows) >= 0.05 && hsl.l < 0.55) {
            const double weight = std::pow(clamp01((0.55 - hsl.l) / 0.55), 1.35);
            hsl.l = clamp01(hsl.l + (st.gradeShadows / 100.0) * 0.60 * weight);
        }
        if (std::abs(st.gradeHighlights) >= 0.05 && hsl.l > 0.45) {
            const double weight = std::pow(clamp01((hsl.l - 0.45) / 0.55), 1.35);
            hsl.l = clamp01(hsl.l + (st.gradeHighlights / 100.0) * 0.60 * weight);
        }
    }

    QColor out = hslToColor(hsl.h, hsl.s, hsl.l);

    // 4. Color temperature (warm amber vs cool arctic shift)
    if (std::abs(st.gradeTemperature) >= 0.05) {
        const double t = st.gradeTemperature / 40.0; // -1..+1
        const double r = clamp01(out.redF() + t * 0.065);
        const double g = clamp01(out.greenF() + t * 0.014);
        const double b = clamp01(out.blueF() - t * 0.070);
        out = QColor(std::clamp(static_cast<int>(std::lround(r * 255.0)), 0, 255),
                     std::clamp(static_cast<int>(std::lround(g * 255.0)), 0, 255),
                     std::clamp(static_cast<int>(std::lround(b * 255.0)), 0, 255));
    }
    return out;
}

QString sanitizeSlug(const QString &name) {
    QString s = name.trimmed().toLower();
    s.replace(QRegularExpression(QStringLiteral("[^a-z0-9]+")), QStringLiteral("-"));
    s.remove(QRegularExpression(QStringLiteral("(^-+|-+$)")));
    if (s.isEmpty())
        s = QStringLiteral("blueprint");
    return s.left(32);
}

} // namespace

bool ThemeCatalog::StyleState::operator==(const StyleState &o) const {
    return selectedThemeId == o.selectedThemeId && seedColor == o.seedColor &&
           harmonyMode == o.harmonyMode && darkModeOverride == o.darkModeOverride &&
           customBg == o.customBg && customSurface == o.customSurface &&
           customSurfaceElevated == o.customSurfaceElevated && customBorder == o.customBorder &&
           customFg == o.customFg && customMuted == o.customMuted &&
           customPrimary == o.customPrimary && customSecondary == o.customSecondary &&
           customHighlight == o.customHighlight && vizPaletteMode == o.vizPaletteMode &&
           vizLowColor == o.vizLowColor && vizMidColor == o.vizMidColor &&
           vizHighColor == o.vizHighColor &&
           std::abs(gradeHueShift - o.gradeHueShift) < 1e-4 &&
           std::abs(gradeVibrance - o.gradeVibrance) < 1e-4 &&
           std::abs(gradeContrast - o.gradeContrast) < 1e-4 &&
           std::abs(gradeTemperature - o.gradeTemperature) < 1e-4 &&
           std::abs(gradeShadows - o.gradeShadows) < 1e-4 &&
           std::abs(gradeHighlights - o.gradeHighlights) < 1e-4 &&
           materialPreset == o.materialPreset &&
           std::abs(glassOpacity - o.glassOpacity) < 1e-4 &&
           std::abs(borderStrength - o.borderStrength) < 1e-4 &&
           cornerRadius == o.cornerRadius &&
           std::abs(glowIntensity - o.glowIntensity) < 1e-4 &&
           backdropMode == o.backdropMode &&
           std::abs(ambientSpeed - o.ambientSpeed) < 1e-4 &&
           std::abs(backdropIntensity - o.backdropIntensity) < 1e-4 && ecoMode == o.ecoMode &&
           std::abs(vizSensitivity - o.vizSensitivity) < 1e-4 && viz3dStyle == o.viz3dStyle &&
           viz3dAutoOrbit == o.viz3dAutoOrbit &&
           std::abs(viz3dBloom - o.viz3dBloom) < 1e-4 &&
           std::abs(viz3dElevation - o.viz3dElevation) < 1e-4 &&
           vizBarDensity == o.vizBarDensity && uiDensity == o.uiDensity &&
           std::abs(fontScale - o.fontScale) < 1e-4 && panelPosition == o.panelPosition &&
           showFpsPill == o.showFpsPill && showGridLines == o.showGridLines &&
           showMeterReadouts == o.showMeterReadouts && compactHeader == o.compactHeader;
}

ThemeCatalog::ThemeCatalog(Theme *liveTheme, QObject *parent)
    : QObject(parent), m_liveTheme(liveTheme) {
    init();
}

ThemeCatalog::ThemeCatalog(const Options &options, Theme *liveTheme, QObject *parent)
    : QObject(parent), m_opt(options), m_liveTheme(liveTheme) {
    init();
}

ThemeCatalog::~ThemeCatalog() {
    if (m_saveDirty) {
        m_saveDebounce.stop();
        writeStyleToDisk();
    }
}

void ThemeCatalog::init() {
    const QString home = QDir::homePath();
    if (m_opt.configDir.isEmpty())
        m_opt.configDir = home + QStringLiteral("/.config/omastudio");
    if (m_opt.omarchyCurrentDir.isEmpty())
        m_opt.omarchyCurrentDir = home + QStringLiteral("/.local/state/omarchy/current");

    m_saveDebounce.setSingleShot(true);
    m_saveDebounce.setInterval(150);
    connect(&m_saveDebounce, &QTimer::timeout, this, [this] {
        if (m_saveDirty)
            writeStyleToDisk();
    });

    if (m_liveTheme) {
        connect(m_liveTheme, &Theme::changed, this, &ThemeCatalog::refreshLiveThemeEntry);
    }

    buildThemeList();
    loadStyleFromDisk();
    loadBlueprintsFromDisk();
    rebuildActiveTheme();
}

double ThemeCatalog::relativeLuminance(const QColor &color) {
    auto lin = [](double v) {
        return v <= 0.04045 ? v / 12.92 : std::pow((v + 0.055) / 1.055, 2.4);
    };
    return 0.2126 * lin(color.redF()) + 0.7152 * lin(color.greenF()) + 0.0722 * lin(color.blueF());
}

double ThemeCatalog::contrastRatio(const QColor &a, const QColor &b) {
    const double l1 = relativeLuminance(a);
    const double l2 = relativeLuminance(b);
    return (std::max(l1, l2) + 0.05) / (std::min(l1, l2) + 0.05);
}

QString ThemeCatalog::contrastGrade(double ratio) {
    if (ratio >= 7.0)
        return QStringLiteral("AAA");
    if (ratio >= 4.5)
        return QStringLiteral("AA");
    return QStringLiteral("LOW");
}

QVariantMap ThemeCatalog::parseOmarchySystemColors(const QString &content) {
    const QColor rawBg =
        readTomlColor(content, QStringLiteral("background"),
                      readTomlColor(content, QStringLiteral("dark_background"), QColor(QStringLiteral("#0d0b0a"))));
    const QString modeStr = readTomlString(content, QStringLiteral("mode")).toLower();
    const bool isDark = (modeStr == QLatin1String("light"))
                            ? false
                            : (modeStr == QLatin1String("dark") ? true : (relativeLuminance(rawBg) < 0.35));

    const QColor rawLighter =
        readTomlColor(content, QStringLiteral("surface_elevated"),
                      readTomlColor(content, QStringLiteral("lighter_background"),
                                    readTomlColor(content, QStringLiteral("selection"))));
    const QColor rawDarker =
        readTomlColor(content, QStringLiteral("darker_background"),
                      readTomlColor(content, QStringLiteral("dark_background")));

    QColor surface;
    QColor surfaceElevated;
    if (isDark) {
        surfaceElevated = rawLighter.isValid() ? rawLighter : mixColors(rawBg, QColor(255, 255, 255), 0.14);
        const QColor explicitSurf = readTomlColor(content, QStringLiteral("surface"));
        surface = explicitSurf.isValid() ? explicitSurf : mixColors(rawBg, surfaceElevated, 0.50);
    } else {
        const bool nearPureWhite = relativeLuminance(rawBg) > 0.92;
        if (nearPureWhite) {
            surface = rawDarker.isValid() ? mixColors(rawBg, rawDarker, 0.25) : QColor(QStringLiteral("#F3F4F6"));
            surfaceElevated = rawDarker.isValid() ? mixColors(rawBg, rawDarker, 0.45) : QColor(QStringLiteral("#E8EBF0"));
        } else {
            surface = mixColors(rawBg, QColor(255, 255, 255), 0.55);
            surfaceElevated = mixColors(rawBg, QColor(255, 255, 255), 0.82);
        }
    }

    const QColor rawFg =
        readTomlColor(content, QStringLiteral("foreground"),
                      readTomlColor(content, QStringLiteral("light_foreground"),
                                    isDark ? QColor(QStringLiteral("#e9ebd7")) : QColor(QStringLiteral("#1f2430"))));
    const QColor fg = ensureContrast(rawFg, surface, 7.5, isDark);
    const QColor rawMuted =
        readTomlColor(content, QStringLiteral("muted"),
                      readTomlColor(content, QStringLiteral("dark_foreground"), mixColors(fg, rawBg, 0.42)));
    const QColor muted = ensureContrast(rawMuted, surface, 4.6, isDark);

    QColor border = readTomlColor(content, QStringLiteral("border"));
    if (!border.isValid()) {
        border = isDark ? mixColors(surfaceElevated, muted, 0.30)
                        : mixColors(rawDarker.isValid() ? rawDarker : rawBg, fg, 0.24);
    }

    const QColor rawPrimary =
        readTomlColor(content, QStringLiteral("accent"),
                      readTomlColor(content, QStringLiteral("blue"), QColor(QStringLiteral("#38BDF8"))));
    const QColor primary = ensureContrast(rawPrimary, surface, 4.5, isDark);
    const QColor secondary = ensureContrast(deriveSecondary(primary, isDark), surface, 4.5, isDark);
    const QColor highlight = ensureContrast(deriveHighlight(primary, isDark), surface, 4.5, isDark);

    const QColor ok = ensureContrast(readTomlColor(content, QStringLiteral("green"), QColor(QStringLiteral("#34D399"))),
                                     surface, 4.2, isDark);
    const QColor warn = ensureContrast(readTomlColor(content, QStringLiteral("yellow"), QColor(QStringLiteral("#FBBF24"))),
                                       surface, 4.2, isDark);
    const QColor danger = ensureContrast(readTomlColor(content, QStringLiteral("red"), QColor(QStringLiteral("#FB7185"))),
                                         surface, 4.2, isDark);

    return makePaletteMap(QStringLiteral("omarchy-live"), QStringLiteral("Follow Omarchy System"),
                          QStringLiteral("system"), isDark, true, rawBg, surface, surfaceElevated,
                          border, fg, muted, primary, secondary, highlight, ok, warn, danger);
}

QVariantMap ThemeCatalog::generateHarmonyPalette(const QColor &seed, int harmonyMode, bool isDark) {
    const QColor validSeed = seed.isValid() ? seed : QColor(QStringLiteral("#38BDF8"));
    const Hsl sh = colorToHsl(validSeed);
    const double baseH = sh.h;
    const int mode = std::clamp(harmonyMode, 1, 7);

    // 1. Construct harmonious surface ladder tinted subtly by the seed hue.
    const double bgSat = (mode == 6) ? std::clamp(sh.s * 0.24, 0.08, 0.22)
                                     : (mode == 7 ? std::clamp(sh.s * 0.40, 0.16, 0.36)
                                                  : std::clamp(sh.s * 0.32, 0.10, 0.30));
    QColor bg, surface, surfaceElevated, border, fg, muted;
    if (isDark) {
        const double bgL = (mode == 7) ? 0.036 : (mode == 6 ? 0.075 : 0.048);
        bg = hslToColor(baseH, bgSat, bgL);
        surface = hslToColor(baseH, bgSat * 0.95, bgL + 0.052);
        surfaceElevated = hslToColor(baseH, bgSat * 0.88, bgL + 0.108);
        border = hslToColor(baseH, bgSat * 0.82, bgL + 0.220);
        fg = ensureContrast(hslToColor(baseH, 0.14, 0.94), surface, 11.0, true);
        muted = ensureContrast(hslToColor(baseH, 0.18, 0.62), surface, 5.2, true);
    } else {
        const double bgL = (mode == 6) ? 0.965 : 0.952;
        bg = hslToColor(baseH, std::min(bgSat, 0.26), bgL);
        surface = hslToColor(baseH, std::min(bgSat * 0.60, 0.16), 0.992);
        surfaceElevated = hslToColor(baseH, std::min(bgSat * 0.80, 0.22), 0.922);
        border = hslToColor(baseH, std::min(bgSat * 0.75, 0.24), 0.805);
        fg = ensureContrast(hslToColor(baseH, 0.22, 0.13), surface, 11.0, false);
        muted = ensureContrast(hslToColor(baseH, 0.16, 0.38), surface, 5.2, false);
    }

    // 2. Compute primary, secondary, and highlight from the selected color-theory geometry.
    double pH = baseH, sH = baseH, hiH = baseH;
    double pS = std::clamp(sh.s, 0.58, 0.92);
    double sS = pS, hiS = pS;
    double pL = isDark ? 0.62 : 0.42;
    double sL = isDark ? 0.68 : 0.44;
    double hiL = isDark ? 0.76 : 0.38;

    switch (mode) {
    case 1: // Monochromatic
        pH = baseH;
        sH = wrapHue(baseH + 8.0);
        hiH = wrapHue(baseH - 8.0);
        sS = std::clamp(pS * 0.76, 0.36, 0.78);
        hiS = std::clamp(pS * 0.90, 0.48, 0.88);
        sL = isDark ? 0.74 : 0.50;
        hiL = isDark ? 0.84 : 0.30;
        break;
    case 2: // Analogous
        sH = wrapHue(baseH + 32.0);
        hiH = wrapHue(baseH - 30.0);
        break;
    case 3: // Complementary
        sH = wrapHue(baseH + 180.0);
        hiH = wrapHue(baseH + 148.0);
        break;
    case 4: // Triadic
        sH = wrapHue(baseH + 120.0);
        hiH = wrapHue(baseH + 240.0);
        break;
    case 5: // Split-Complementary
        sH = wrapHue(baseH + 150.0);
        hiH = wrapHue(baseH + 210.0);
        break;
    case 6: // Pastel
        sH = wrapHue(baseH + 42.0);
        hiH = wrapHue(baseH + 165.0);
        pS = std::clamp(sh.s * 0.72, 0.44, 0.66);
        sS = std::clamp(pS * 0.94, 0.40, 0.64);
        hiS = std::clamp(pS * 0.98, 0.44, 0.68);
        pL = isDark ? 0.74 : 0.44;
        sL = isDark ? 0.78 : 0.46;
        hiL = isDark ? 0.84 : 0.40;
        break;
    case 7: // Neon Vibrant
        sH = wrapHue(baseH + 64.0);
        hiH = wrapHue(baseH + 188.0);
        pS = 0.96;
        sS = 0.94;
        hiS = 0.96;
        pL = isDark ? 0.60 : 0.42;
        sL = isDark ? 0.64 : 0.40;
        hiL = isDark ? 0.72 : 0.38;
        break;
    default:
        break;
    }

    const QColor primary = ensureContrast(hslToColor(pH, pS, pL), surface, 4.8, isDark);
    const QColor secondary = ensureContrast(hslToColor(sH, sS, sL), surface, 4.6, isDark);
    const QColor highlight = ensureContrast(hslToColor(hiH, hiS, hiL), surface, 4.8, isDark);

    const QColor ok = ensureContrast(isDark ? QColor(QStringLiteral("#34D399")) : QColor(QStringLiteral("#059669")),
                                     surface, 4.5, isDark);
    const QColor warn = ensureContrast(isDark ? QColor(QStringLiteral("#FBBF24")) : QColor(QStringLiteral("#B45309")),
                                       surface, 4.5, isDark);
    const QColor danger = ensureContrast(isDark ? QColor(QStringLiteral("#FB7185")) : QColor(QStringLiteral("#DC2626")),
                                         surface, 4.5, isDark);

    static const QStringList kHarmonyNames = {
        QStringLiteral("Preset"),      QStringLiteral("Monochromatic"), QStringLiteral("Analogous"),
        QStringLiteral("Complementary"), QStringLiteral("Triadic"),     QStringLiteral("Split-Comp"),
        QStringLiteral("Pastel"),      QStringLiteral("Neon Vibrant")};

    QVariantMap out = makePaletteMap(
        QStringLiteral("harmony-generated"),
        QStringLiteral("%1 · %2").arg(kHarmonyNames.value(mode), validSeed.name().toUpper()),
        QStringLiteral("harmony"), isDark, false, bg, surface, surfaceElevated, border, fg, muted,
        primary, secondary, highlight, ok, warn, danger);
    out.insert(QStringLiteral("vizLow"), primary.name(QColor::HexRgb).toUpper());
    out.insert(QStringLiteral("vizMid"), secondary.name(QColor::HexRgb).toUpper());
    out.insert(QStringLiteral("vizHigh"), highlight.name(QColor::HexRgb).toUpper());
    return out;
}

QVariantList ThemeCatalog::buildCuratedPalettes() {
    QVariantList list;

    // ── Studio Originals (10 built-in palettes, category: "studio") ──────────────────────────
    list.append(makePaletteMap(
        QStringLiteral("obsidian-aurora"), QStringLiteral("Obsidian Aurora"), QStringLiteral("studio"),
        true, false,
        QColor(QStringLiteral("#060914")), QColor(QStringLiteral("#0F162B")),
        QColor(QStringLiteral("#172240")), QColor(QStringLiteral("#2B3B66")),
        QColor(QStringLiteral("#F0F6FF")), QColor(QStringLiteral("#8496BD")),
        QColor(QStringLiteral("#38BDF8")), QColor(QStringLiteral("#A78BFA")),
        QColor(QStringLiteral("#5EEAD4")), QColor(QStringLiteral("#34D399")),
        QColor(QStringLiteral("#FBBF24")), QColor(QStringLiteral("#FB7185"))));

    list.append(makePaletteMap(
        QStringLiteral("amber-studio"), QStringLiteral("Amber Studio"), QStringLiteral("studio"),
        true, false,
        QColor(QStringLiteral("#0B0705")), QColor(QStringLiteral("#18110D")),
        QColor(QStringLiteral("#261B15")), QColor(QStringLiteral("#443227")),
        QColor(QStringLiteral("#FCF5EA")), QColor(QStringLiteral("#A48E7D")),
        QColor(QStringLiteral("#F59E0B")), QColor(QStringLiteral("#FDE08D")),
        QColor(QStringLiteral("#FB7185")), QColor(QStringLiteral("#4ADE80")),
        QColor(QStringLiteral("#FCD34D")), QColor(QStringLiteral("#FB7185"))));

    list.append(makePaletteMap(
        QStringLiteral("emerald-prism"), QStringLiteral("Emerald Prism"), QStringLiteral("studio"),
        true, false,
        QColor(QStringLiteral("#050C0A")), QColor(QStringLiteral("#0D1C17")),
        QColor(QStringLiteral("#152C24")), QColor(QStringLiteral("#244B3F")),
        QColor(QStringLiteral("#ECFDF6")), QColor(QStringLiteral("#7EA898")),
        QColor(QStringLiteral("#10B981")), QColor(QStringLiteral("#38F2AF")),
        QColor(QStringLiteral("#FCD34D")), QColor(QStringLiteral("#34D399")),
        QColor(QStringLiteral("#FBBF24")), QColor(QStringLiteral("#FB7185"))));

    list.append(makePaletteMap(
        QStringLiteral("solar-velvet"), QStringLiteral("Solar Velvet"), QStringLiteral("studio"),
        true, false,
        QColor(QStringLiteral("#0C060B")), QColor(QStringLiteral("#1B1019")),
        QColor(QStringLiteral("#2A1926")), QColor(QStringLiteral("#4C2E45")),
        QColor(QStringLiteral("#FEF2F7")), QColor(QStringLiteral("#AD899E")),
        QColor(QStringLiteral("#F43F5E")), QColor(QStringLiteral("#FB923C")),
        QColor(QStringLiteral("#FDE2E7")), QColor(QStringLiteral("#34D399")),
        QColor(QStringLiteral("#FBBF24")), QColor(QStringLiteral("#FF6B81"))));

    list.append(makePaletteMap(
        QStringLiteral("cobalt-master"), QStringLiteral("Cobalt Master"), QStringLiteral("studio"),
        true, false,
        QColor(QStringLiteral("#050A18")), QColor(QStringLiteral("#0C1630")),
        QColor(QStringLiteral("#132347")), QColor(QStringLiteral("#263F73")),
        QColor(QStringLiteral("#EFF6FF")), QColor(QStringLiteral("#8AA4D6")),
        QColor(QStringLiteral("#60A5FA")), QColor(QStringLiteral("#22D3EE")),
        QColor(QStringLiteral("#C7D2FE")), QColor(QStringLiteral("#34D399")),
        QColor(QStringLiteral("#FBBF24")), QColor(QStringLiteral("#FB7185"))));

    list.append(makePaletteMap(
        QStringLiteral("crimson-tube"), QStringLiteral("Crimson Tube"), QStringLiteral("studio"),
        true, false,
        QColor(QStringLiteral("#100608")), QColor(QStringLiteral("#1F0E12")),
        QColor(QStringLiteral("#2E161B")), QColor(QStringLiteral("#522A33")),
        QColor(QStringLiteral("#FFF1F2")), QColor(QStringLiteral("#C4949E")),
        QColor(QStringLiteral("#FB7185")), QColor(QStringLiteral("#F59E0B")),
        QColor(QStringLiteral("#FDE68A")), QColor(QStringLiteral("#4ADE80")),
        QColor(QStringLiteral("#FBBF24")), QColor(QStringLiteral("#F43F5E"))));

    list.append(makePaletteMap(
        QStringLiteral("ultraviolet-synth"), QStringLiteral("Ultraviolet Synth"), QStringLiteral("studio"),
        true, false,
        QColor(QStringLiteral("#090616")), QColor(QStringLiteral("#150F2E")),
        QColor(QStringLiteral("#211845")), QColor(QStringLiteral("#3D2E73")),
        QColor(QStringLiteral("#F5F3FF")), QColor(QStringLiteral("#A596D4")),
        QColor(QStringLiteral("#A78BFA")), QColor(QStringLiteral("#F472B6")),
        QColor(QStringLiteral("#2DD4BF")), QColor(QStringLiteral("#34D399")),
        QColor(QStringLiteral("#FBBF24")), QColor(QStringLiteral("#FB7185"))));

    list.append(makePaletteMap(
        QStringLiteral("monochrome-oled"), QStringLiteral("Monochrome OLED"), QStringLiteral("studio"),
        true, false,
        QColor(QStringLiteral("#000000")), QColor(QStringLiteral("#0B0C0F")),
        QColor(QStringLiteral("#16181D")), QColor(QStringLiteral("#323640")),
        QColor(QStringLiteral("#F8FAFC")), QColor(QStringLiteral("#9CA3AF")),
        QColor(QStringLiteral("#E2E8F0")), QColor(QStringLiteral("#94A3B8")),
        QColor(QStringLiteral("#FFFFFF")), QColor(QStringLiteral("#4ADE80")),
        QColor(QStringLiteral("#FACC15")), QColor(QStringLiteral("#F87171"))));

    list.append(makePaletteMap(
        QStringLiteral("arctic-studio"), QStringLiteral("Arctic Studio"), QStringLiteral("studio"),
        false, false,
        QColor(QStringLiteral("#EEF3F9")), QColor(QStringLiteral("#FFFFFF")),
        QColor(QStringLiteral("#E4ECF6")), QColor(QStringLiteral("#CBD5E1")),
        QColor(QStringLiteral("#0F172A")), QColor(QStringLiteral("#475569")),
        QColor(QStringLiteral("#0369A1")), QColor(QStringLiteral("#4F46E5")),
        QColor(QStringLiteral("#0F766E")), QColor(QStringLiteral("#047857")),
        QColor(QStringLiteral("#B45309")), QColor(QStringLiteral("#BE123C"))));

    list.append(makePaletteMap(
        QStringLiteral("warm-paper"), QStringLiteral("Warm Paper"), QStringLiteral("studio"),
        false, false,
        QColor(QStringLiteral("#F5EFE6")), QColor(QStringLiteral("#FFFDF9")),
        QColor(QStringLiteral("#ECE3D5")), QColor(QStringLiteral("#D6C7B2")),
        QColor(QStringLiteral("#1C1917")), QColor(QStringLiteral("#57534E")),
        QColor(QStringLiteral("#C2410C")), QColor(QStringLiteral("#B45309")),
        QColor(QStringLiteral("#15803D")), QColor(QStringLiteral("#15803D")),
        QColor(QStringLiteral("#A16207")), QColor(QStringLiteral("#B91C1C"))));

    // ── Classic Presets (11 built-in palettes, category: "classic") ──────────────────────────
    list.append(makePaletteMap(
        QStringLiteral("tokyo-night"), QStringLiteral("Tokyo Night"), QStringLiteral("classic"),
        true, false,
        QColor(QStringLiteral("#14151F")), QColor(QStringLiteral("#1A1B26")),
        QColor(QStringLiteral("#24283B")), QColor(QStringLiteral("#414868")),
        QColor(QStringLiteral("#C0CAF5")), QColor(QStringLiteral("#8894BE")),
        QColor(QStringLiteral("#7AA2F7")), QColor(QStringLiteral("#BB9AF7")),
        QColor(QStringLiteral("#7DCFFF")), QColor(QStringLiteral("#9ECE6A")),
        QColor(QStringLiteral("#E0AF68")), QColor(QStringLiteral("#F7768E"))));

    list.append(makePaletteMap(
        QStringLiteral("catppuccin-mocha"), QStringLiteral("Catppuccin Mocha"), QStringLiteral("classic"),
        true, false,
        QColor(QStringLiteral("#11111B")), QColor(QStringLiteral("#1E1E2E")),
        QColor(QStringLiteral("#313244")), QColor(QStringLiteral("#45475A")),
        QColor(QStringLiteral("#CDD6F4")), QColor(QStringLiteral("#9399B2")),
        QColor(QStringLiteral("#89B4FA")), QColor(QStringLiteral("#CBA6F7")),
        QColor(QStringLiteral("#94E2D5")), QColor(QStringLiteral("#A6E3A1")),
        QColor(QStringLiteral("#F9E2AF")), QColor(QStringLiteral("#F38BA8"))));

    list.append(makePaletteMap(
        QStringLiteral("catppuccin-latte"), QStringLiteral("Catppuccin Latte"), QStringLiteral("classic"),
        false, false,
        QColor(QStringLiteral("#EFF1F5")), QColor(QStringLiteral("#FFFFFF")),
        QColor(QStringLiteral("#E6E9EF")), QColor(QStringLiteral("#CCD0DA")),
        QColor(QStringLiteral("#4C4F69")), QColor(QStringLiteral("#5C5F77")),
        QColor(QStringLiteral("#1E66F5")), QColor(QStringLiteral("#8839EF")),
        QColor(QStringLiteral("#179299")), QColor(QStringLiteral("#40A02B")),
        QColor(QStringLiteral("#DF8E1D")), QColor(QStringLiteral("#D20F39"))));

    list.append(makePaletteMap(
        QStringLiteral("nord"), QStringLiteral("Nord"), QStringLiteral("classic"),
        true, false,
        QColor(QStringLiteral("#1E222B")), QColor(QStringLiteral("#2E3440")),
        QColor(QStringLiteral("#3B4252")), QColor(QStringLiteral("#4C566A")),
        QColor(QStringLiteral("#ECEFF4")), QColor(QStringLiteral("#9AA7BE")),
        QColor(QStringLiteral("#88C0D0")), QColor(QStringLiteral("#81A1C1")),
        QColor(QStringLiteral("#8FBCBB")), QColor(QStringLiteral("#A3BE8C")),
        QColor(QStringLiteral("#EBCB8B")), QColor(QStringLiteral("#BF616A"))));

    list.append(makePaletteMap(
        QStringLiteral("gruvbox-dark"), QStringLiteral("Gruvbox Dark"), QStringLiteral("classic"),
        true, false,
        QColor(QStringLiteral("#1D2021")), QColor(QStringLiteral("#282828")),
        QColor(QStringLiteral("#3C3836")), QColor(QStringLiteral("#504945")),
        QColor(QStringLiteral("#FBF1C7")), QColor(QStringLiteral("#BDAE93")),
        QColor(QStringLiteral("#FABD2F")), QColor(QStringLiteral("#FE8019")),
        QColor(QStringLiteral("#8EC07C")), QColor(QStringLiteral("#B8BB26")),
        QColor(QStringLiteral("#FABD2F")), QColor(QStringLiteral("#FB4934"))));

    list.append(makePaletteMap(
        QStringLiteral("rose-pine"), QStringLiteral("Rosé Pine"), QStringLiteral("classic"),
        true, false,
        QColor(QStringLiteral("#13111E")), QColor(QStringLiteral("#191724")),
        QColor(QStringLiteral("#26233A")), QColor(QStringLiteral("#403D52")),
        QColor(QStringLiteral("#E0DEF4")), QColor(QStringLiteral("#908CAA")),
        QColor(QStringLiteral("#EBBCBA")), QColor(QStringLiteral("#C4A7E7")),
        QColor(QStringLiteral("#9CCFD8")), QColor(QStringLiteral("#9CCFD8")),
        QColor(QStringLiteral("#F6C177")), QColor(QStringLiteral("#EB6F92"))));

    list.append(makePaletteMap(
        QStringLiteral("dracula"), QStringLiteral("Dracula"), QStringLiteral("classic"),
        true, false,
        QColor(QStringLiteral("#191A24")), QColor(QStringLiteral("#282A36")),
        QColor(QStringLiteral("#343746")), QColor(QStringLiteral("#4D526B")),
        QColor(QStringLiteral("#F8F8F2")), QColor(QStringLiteral("#9CA4C9")),
        QColor(QStringLiteral("#BD93F9")), QColor(QStringLiteral("#FF79C6")),
        QColor(QStringLiteral("#8BE9FD")), QColor(QStringLiteral("#50FA7B")),
        QColor(QStringLiteral("#F1FA8C")), QColor(QStringLiteral("#FF5555"))));

    list.append(makePaletteMap(
        QStringLiteral("kanagawa"), QStringLiteral("Kanagawa"), QStringLiteral("classic"),
        true, false,
        QColor(QStringLiteral("#16161D")), QColor(QStringLiteral("#1F1F28")),
        QColor(QStringLiteral("#2A2A37")), QColor(QStringLiteral("#54546D")),
        QColor(QStringLiteral("#DCD7BA")), QColor(QStringLiteral("#A6A69C")),
        QColor(QStringLiteral("#7E9CD8")), QColor(QStringLiteral("#957FB8")),
        QColor(QStringLiteral("#7AA89F")), QColor(QStringLiteral("#98BB6C")),
        QColor(QStringLiteral("#E6C384")), QColor(QStringLiteral("#E46876"))));

    list.append(makePaletteMap(
        QStringLiteral("everforest"), QStringLiteral("Everforest"), QStringLiteral("classic"),
        true, false,
        QColor(QStringLiteral("#1E2326")), QColor(QStringLiteral("#272E33")),
        QColor(QStringLiteral("#374145")), QColor(QStringLiteral("#4F5B58")),
        QColor(QStringLiteral("#D3C6AA")), QColor(QStringLiteral("#9DA9A0")),
        QColor(QStringLiteral("#A7C080")), QColor(QStringLiteral("#7FBBB3")),
        QColor(QStringLiteral("#DBBC7F")), QColor(QStringLiteral("#A7C080")),
        QColor(QStringLiteral("#DBBC7F")), QColor(QStringLiteral("#E67E80"))));

    list.append(makePaletteMap(
        QStringLiteral("synthwave-84"), QStringLiteral("Synthwave '84"), QStringLiteral("classic"),
        true, false,
        QColor(QStringLiteral("#181326")), QColor(QStringLiteral("#241B35")),
        QColor(QStringLiteral("#34294F")), QColor(QStringLiteral("#54437A")),
        QColor(QStringLiteral("#F8F1FF")), QColor(QStringLiteral("#B5A2D6")),
        QColor(QStringLiteral("#FF7EDB")), QColor(QStringLiteral("#36F9F6")),
        QColor(QStringLiteral("#FEDE5D")), QColor(QStringLiteral("#72F1B8")),
        QColor(QStringLiteral("#FEDE5D")), QColor(QStringLiteral("#FE4450"))));

    list.append(makePaletteMap(
        QStringLiteral("sakura-light"), QStringLiteral("Sakura Light"), QStringLiteral("classic"),
        false, false,
        QColor(QStringLiteral("#FCF3F6")), QColor(QStringLiteral("#FFFFFF")),
        QColor(QStringLiteral("#F6E4EA")), QColor(QStringLiteral("#E5C4D0")),
        QColor(QStringLiteral("#2B1922")), QColor(QStringLiteral("#6E4E5D")),
        QColor(QStringLiteral("#BE185D")), QColor(QStringLiteral("#9333EA")),
        QColor(QStringLiteral("#0D9488")), QColor(QStringLiteral("#047857")),
        QColor(QStringLiteral("#B45309")), QColor(QStringLiteral("#DC2626"))));

    return list;
}

QVariantMap ThemeCatalog::buildLiveThemeEntry() const {
    const QString tomlPath = m_opt.omarchyCurrentDir + QStringLiteral("/theme/colors.toml");
    QFile f(tomlPath);
    if (f.open(QIODevice::ReadOnly))
        return parseOmarchySystemColors(QString::fromUtf8(f.readAll()));

    const QColor bg(m_liveTheme ? m_liveTheme->background() : QStringLiteral("#0d0b0a"));
    const QColor surf(m_liveTheme ? m_liveTheme->surface() : QStringLiteral("#171412"));
    const QColor elev(m_liveTheme ? m_liveTheme->surfaceElevated() : QStringLiteral("#221d1a"));
    const QColor border(m_liveTheme ? m_liveTheme->border() : QStringLiteral("#322a26"));
    const QColor fg(m_liveTheme ? m_liveTheme->foreground() : QStringLiteral("#e9ebd7"));
    const QColor muted(m_liveTheme ? m_liveTheme->muted() : QStringLiteral("#8b837e"));
    const QColor primary(m_liveTheme ? m_liveTheme->accent() : QStringLiteral("#FFD60A"));
    const bool isDark = relativeLuminance(bg) < 0.35;
    const QColor ok(m_liveTheme ? m_liveTheme->green() : QStringLiteral("#7ea84c"));
    const QColor warn(m_liveTheme ? m_liveTheme->yellow() : QStringLiteral("#c9a638"));
    const QColor danger(m_liveTheme ? m_liveTheme->red() : QStringLiteral("#c95a3c"));
    return makePaletteMap(QStringLiteral("omarchy-live"), QStringLiteral("Follow Omarchy System"),
                          QStringLiteral("system"), isDark, true, bg, surf, elev, border,
                          ensureContrast(fg, surf, 7.5, isDark),
                          ensureContrast(muted, surf, 4.6, isDark),
                          ensureContrast(primary, surf, 4.5, isDark),
                          ensureContrast(deriveSecondary(primary, isDark), surf, 4.5, isDark),
                          ensureContrast(deriveHighlight(primary, isDark), surf, 4.5, isDark),
                          ok, warn, danger);
}

void ThemeCatalog::buildThemeList() {
    QVariantList next = buildCuratedPalettes();
    next.append(buildLiveThemeEntry());
    m_themes = next;
    emit themesChanged();
}

void ThemeCatalog::refreshLiveThemeEntry() {
    const QVariantMap live = buildLiveThemeEntry();
    bool updated = false;
    for (int i = 0; i < m_themes.size(); ++i) {
        if (m_themes[i].toMap().value(QStringLiteral("id")).toString() ==
            QLatin1String("omarchy-live")) {
            m_themes[i] = live;
            updated = true;
            break;
        }
    }
    if (!updated)
        m_themes.append(live);
    emit themesChanged();
    if (m_state.selectedThemeId == QLatin1String("omarchy-live") && m_state.harmonyMode == 0)
        rebuildActiveTheme();
}

QVariantMap ThemeCatalog::findThemeEntry(const QString &id) const {
    for (const QVariant &v : m_themes) {
        const QVariantMap map = v.toMap();
        if (map.value(QStringLiteral("id")).toString() == id)
            return map;
    }
    return m_themes.isEmpty() ? buildLiveThemeEntry() : m_themes.first().toMap();
}

void ThemeCatalog::rebuildActiveTheme() {
    // Step 1: Resolve base palette from either Harmony Generator or Built-in/System Preset.
    QVariantMap base;
    bool isDark = true;
    if (m_state.harmonyMode > 0) {
        const QColor seed(m_state.seedColor);
        isDark = (m_state.darkModeOverride == 0) ? false : true;
        base = generateHarmonyPalette(seed, m_state.harmonyMode, isDark);
    } else {
        base = findThemeEntry(m_state.selectedThemeId);
        const bool presetDark = base.value(QStringLiteral("isDark"), true).toBool();
        isDark = (m_state.darkModeOverride < 0) ? presetDark : (m_state.darkModeOverride == 1);

        // If user forced Light on a Dark preset or Dark on a Light preset, adapt cleanly
        // while preserving the preset's signature primary/secondary/highlight hue identity!
        if (isDark != presetDark) {
            const QColor pSeed(base.value(QStringLiteral("primary")).toString());
            const Hsl ph = colorToHsl(pSeed);
            const double tintSat = std::clamp(ph.s * 0.28, 0.08, 0.26);
            QColor newBg, newSurf, newElev, newBorder, newFg, newMuted;
            if (isDark) {
                newBg = hslToColor(ph.h, tintSat, 0.048);
                newSurf = hslToColor(ph.h, tintSat * 0.92, 0.098);
                newElev = hslToColor(ph.h, tintSat * 0.85, 0.158);
                newBorder = hslToColor(ph.h, tintSat * 0.80, 0.270);
                newFg = ensureContrast(hslToColor(ph.h, 0.14, 0.94), newSurf, 11.0, true);
                newMuted = ensureContrast(hslToColor(ph.h, 0.16, 0.62), newSurf, 5.2, true);
            } else {
                newBg = hslToColor(ph.h, std::min(tintSat, 0.22), 0.952);
                newSurf = hslToColor(ph.h, std::min(tintSat * 0.55, 0.14), 0.992);
                newElev = hslToColor(ph.h, std::min(tintSat * 0.78, 0.20), 0.920);
                newBorder = hslToColor(ph.h, std::min(tintSat * 0.72, 0.22), 0.805);
                newFg = ensureContrast(hslToColor(ph.h, 0.22, 0.13), newSurf, 11.0, false);
                newMuted = ensureContrast(hslToColor(ph.h, 0.16, 0.38), newSurf, 5.2, false);
            }
            const QColor adaptPrimary =
                ensureContrast(QColor(base.value(QStringLiteral("primary")).toString()), newSurf, 4.6, isDark);
            const QColor adaptSecondary =
                ensureContrast(QColor(base.value(QStringLiteral("secondary")).toString()), newSurf, 4.5, isDark);
            const QColor adaptHighlight =
                ensureContrast(QColor(base.value(QStringLiteral("highlight")).toString()), newSurf, 4.5, isDark);

            base.insert(QStringLiteral("isDark"), isDark);
            base.insert(QStringLiteral("bg"), newBg.name(QColor::HexRgb).toUpper());
            base.insert(QStringLiteral("surface"), newSurf.name(QColor::HexRgb).toUpper());
            base.insert(QStringLiteral("surfaceElevated"), newElev.name(QColor::HexRgb).toUpper());
            base.insert(QStringLiteral("border"), newBorder.name(QColor::HexRgb).toUpper());
            base.insert(QStringLiteral("fg"), newFg.name(QColor::HexRgb).toUpper());
            base.insert(QStringLiteral("muted"), newMuted.name(QColor::HexRgb).toUpper());
            base.insert(QStringLiteral("primary"), adaptPrimary.name(QColor::HexRgb).toUpper());
            base.insert(QStringLiteral("secondary"), adaptSecondary.name(QColor::HexRgb).toUpper());
            base.insert(QStringLiteral("highlight"), adaptHighlight.name(QColor::HexRgb).toUpper());
        }
    }

    QColor bg(base.value(QStringLiteral("bg")).toString());
    QColor surface(base.value(QStringLiteral("surface")).toString());
    QColor surfaceElevated(base.value(QStringLiteral("surfaceElevated")).toString());
    QColor border(base.value(QStringLiteral("border")).toString());
    QColor fg(base.value(QStringLiteral("fg")).toString());
    QColor muted(base.value(QStringLiteral("muted")).toString());
    QColor primary(base.value(QStringLiteral("primary")).toString());
    QColor secondary(base.value(QStringLiteral("secondary")).toString());
    QColor highlight(base.value(QStringLiteral("highlight")).toString());
    QColor ok(base.value(QStringLiteral("ok")).toString());
    QColor warn(base.value(QStringLiteral("warn")).toString());
    QColor danger(base.value(QStringLiteral("danger")).toString());

    // Step 2: Apply Material Preset surface tuning (0=Frosted Glass, 1=Obsidian Matte,
    //         2=OLED Pure Black, 3=Brushed Slate, 4=Soft Studio).
    if (isDark) {
        switch (m_state.materialPreset) {
        case 1: // Obsidian Matte
            bg = mixColors(bg, QColor(4, 5, 8), 0.35);
            surface = mixColors(surface, bg, 0.25);
            border = mixColors(border, fg, 0.08);
            break;
        case 2: // OLED Pure Black
            bg = QColor(0, 0, 0);
            surface = mixColors(QColor(8, 9, 12), surface, 0.35);
            surfaceElevated = mixColors(QColor(18, 20, 26), surfaceElevated, 0.45);
            border = mixColors(border, QColor(72, 78, 94), 0.30);
            break;
        case 3: // Brushed Slate
            bg = mixColors(bg, QColor(18, 23, 34), 0.45);
            surface = mixColors(surface, QColor(30, 38, 54), 0.40);
            surfaceElevated = mixColors(surfaceElevated, QColor(44, 54, 74), 0.40);
            border = mixColors(border, QColor(115, 130, 158), 0.28);
            break;
        case 4: // Soft Studio
            bg = mixColors(bg, QColor(22, 22, 28), 0.38);
            surface = mixColors(surface, QColor(34, 34, 42), 0.34);
            surfaceElevated = mixColors(surfaceElevated, QColor(48, 48, 58), 0.32);
            break;
        default: // 0 = Frosted Glass
            break;
        }
    } else {
        switch (m_state.materialPreset) {
        case 1: // Matte Paper
            surface = mixColors(surface, bg, 0.22);
            break;
        case 2: // High Contrast Pure White
            bg = QColor(255, 255, 255);
            surface = QColor(248, 250, 252);
            surfaceElevated = QColor(238, 242, 247);
            break;
        case 3: // Brushed Slate Light
            bg = mixColors(bg, QColor(226, 232, 240), 0.45);
            surface = mixColors(surface, QColor(241, 245, 249), 0.40);
            break;
        case 4: // Soft Studio Light
            bg = mixColors(bg, QColor(246, 244, 240), 0.40);
            surface = mixColors(surface, QColor(253, 252, 250), 0.45);
            break;
        default:
            break;
        }
    }

    // Step 3: Apply per-token explicit user color overrides (exact hex wins before grading).
    auto applyOverride = [](QColor &dst, const QString &hex) {
        if (!hex.isEmpty()) {
            const QColor c(hex);
            if (c.isValid())
                dst = c;
        }
    };
    applyOverride(bg, m_state.customBg);
    applyOverride(surface, m_state.customSurface);
    applyOverride(surfaceElevated, m_state.customSurfaceElevated);
    applyOverride(border, m_state.customBorder);
    applyOverride(fg, m_state.customFg);
    applyOverride(muted, m_state.customMuted);
    applyOverride(primary, m_state.customPrimary);
    applyOverride(secondary, m_state.customSecondary);
    applyOverride(highlight, m_state.customHighlight);

    // Step 4: Apply 6 non-destructive real-time Color Grading sliders across all tokens!
    bg = applyColorGrading(bg, m_state, 0.45, 0.55, true);
    surface = applyColorGrading(surface, m_state, 0.45, 0.55, true);
    surfaceElevated = applyColorGrading(surfaceElevated, m_state, 0.45, 0.55, true);
    border = applyColorGrading(border, m_state, 0.60, 0.70, true);
    fg = applyColorGrading(fg, m_state, 0.25, 0.45, true);
    muted = applyColorGrading(muted, m_state, 0.40, 0.60, true);
    primary = applyColorGrading(primary, m_state, 1.00, 1.00, true);
    secondary = applyColorGrading(secondary, m_state, 1.00, 1.00, true);
    highlight = applyColorGrading(highlight, m_state, 1.00, 1.00, true);
    ok = applyColorGrading(ok, m_state, 0.30, 0.85, true);
    warn = applyColorGrading(warn, m_state, 0.30, 0.85, true);
    danger = applyColorGrading(danger, m_state, 0.30, 0.85, true);

    // Recompute effective dark polarity from the final graded background.
    const bool finalIsDark = relativeLuminance(bg) < 0.35;

    // Step 5: Resolve Independent 3-Stop Visualizer Gradient (vizLow, vizMid, vizHigh).
    QColor vizLow = primary;
    QColor vizMid = secondary;
    QColor vizHigh = highlight;
    switch (m_state.vizPaletteMode) {
    case 1: // Custom 3-Stop
        vizLow = QColor(m_state.vizLowColor).isValid() ? QColor(m_state.vizLowColor) : primary;
        vizMid = QColor(m_state.vizMidColor).isValid() ? QColor(m_state.vizMidColor) : secondary;
        vizHigh = QColor(m_state.vizHighColor).isValid() ? QColor(m_state.vizHighColor) : highlight;
        break;
    case 2: // Thermal Heat
        vizLow = QColor(QStringLiteral("#7C3AED"));
        vizMid = QColor(QStringLiteral("#F97316"));
        vizHigh = QColor(QStringLiteral("#FEF08A"));
        break;
    case 3: // Prism Rainbow
        vizLow = QColor(QStringLiteral("#06B6D4"));
        vizMid = QColor(QStringLiteral("#A855F7"));
        vizHigh = QColor(QStringLiteral("#FB7185"));
        break;
    case 4: // Cyber Neon
        vizLow = QColor(QStringLiteral("#00F5D4"));
        vizMid = QColor(QStringLiteral("#00BBF9"));
        vizHigh = QColor(QStringLiteral("#F15BB5"));
        break;
    case 5: // Mono OLED
        vizLow = finalIsDark ? QColor(QStringLiteral("#64748B")) : QColor(QStringLiteral("#64748B"));
        vizMid = finalIsDark ? QColor(QStringLiteral("#CBD5E1")) : QColor(QStringLiteral("#334155"));
        vizHigh = finalIsDark ? QColor(QStringLiteral("#FFFFFF")) : QColor(QStringLiteral("#0F172A"));
        break;
    default: // 0 = Follow Theme
        break;
    }

    // Step 6: Compute live WCAG 2.1 contrast ratios and grades.
    const double textCr = std::round(contrastRatio(fg, surface) * 100.0) / 100.0;
    const double accentCr = std::round(contrastRatio(primary, surface) * 100.0) / 100.0;
    m_textContrastRatio = textCr;
    m_textContrastGrade = contrastGrade(textCr);
    m_accentContrastRatio = accentCr;
    m_accentContrastGrade = contrastGrade(accentCr);

    const QString onPrimary =
        (relativeLuminance(primary) > 0.179) ? QStringLiteral("#0C0A09") : QStringLiteral("#FAF8F5");

    base.insert(QStringLiteral("isDark"), finalIsDark);
    base.insert(QStringLiteral("bg"), bg.name(QColor::HexRgb).toUpper());
    base.insert(QStringLiteral("surface"), surface.name(QColor::HexRgb).toUpper());
    base.insert(QStringLiteral("surfaceElevated"), surfaceElevated.name(QColor::HexRgb).toUpper());
    base.insert(QStringLiteral("border"), border.name(QColor::HexRgb).toUpper());
    base.insert(QStringLiteral("fg"), fg.name(QColor::HexRgb).toUpper());
    base.insert(QStringLiteral("muted"), muted.name(QColor::HexRgb).toUpper());
    base.insert(QStringLiteral("primary"), primary.name(QColor::HexRgb).toUpper());
    base.insert(QStringLiteral("secondary"), secondary.name(QColor::HexRgb).toUpper());
    base.insert(QStringLiteral("highlight"), highlight.name(QColor::HexRgb).toUpper());
    base.insert(QStringLiteral("onPrimary"), onPrimary);
    base.insert(QStringLiteral("ok"), ok.name(QColor::HexRgb).toUpper());
    base.insert(QStringLiteral("warn"), warn.name(QColor::HexRgb).toUpper());
    base.insert(QStringLiteral("danger"), danger.name(QColor::HexRgb).toUpper());
    base.insert(QStringLiteral("vizLow"), vizLow.name(QColor::HexRgb).toUpper());
    base.insert(QStringLiteral("vizMid"), vizMid.name(QColor::HexRgb).toUpper());
    base.insert(QStringLiteral("vizHigh"), vizHigh.name(QColor::HexRgb).toUpper());

    m_activeTheme = base;
    emit activeThemeChanged();
}

void ThemeCatalog::pushUndoSnapshot(const QString &coalesceKey) {
    const bool canCoalesce = !coalesceKey.isEmpty() && coalesceKey == m_lastUndoKey &&
                             m_lastUndoTimer.isValid() &&
                             m_lastUndoTimer.elapsed() < kUndoCoalesceMs && !m_undoStack.isEmpty();
    if (!canCoalesce) {
        m_undoStack.append(m_state);
        if (m_undoStack.size() > kMaxUndoHistory)
            m_undoStack.removeFirst();
    }
    m_lastUndoKey = coalesceKey;
    m_lastUndoTimer.restart();
    if (!m_redoStack.isEmpty())
        m_redoStack.clear();
    emit historyChanged();
}

void ThemeCatalog::applyState(const StyleState &next, bool recordUndo, const QString &coalesceKey) {
    if (next == m_state)
        return;
    if (recordUndo)
        pushUndoSnapshot(coalesceKey);
    m_state = next;
    rebuildActiveTheme();
    emit styleChanged();
    scheduleSave();
}

// ── Theme Selection & Harmony Generator Actions ─────────────────────────────────────────────

bool ThemeCatalog::selectTheme(const QString &id) {
    const QString trimmed = id.trimmed();
    if (trimmed.isEmpty())
        return false;

    QVariantMap found;
    for (const QVariant &v : m_themes) {
        const QVariantMap m = v.toMap();
        if (m.value(QStringLiteral("id")).toString() == trimmed) {
            found = m;
            break;
        }
    }
    if (found.isEmpty())
        return false;

    StyleState next = m_state;
    next.selectedThemeId = trimmed;
    next.harmonyMode = 0;
    next.darkModeOverride = -1;
    const QString presetPrimary = found.value(QStringLiteral("primary")).toString();
    if (QColor(presetPrimary).isValid())
        next.seedColor = presetPrimary.toUpper();
    next.customBg.clear();
    next.customSurface.clear();
    next.customSurfaceElevated.clear();
    next.customBorder.clear();
    next.customFg.clear();
    next.customMuted.clear();
    next.customPrimary.clear();
    next.customSecondary.clear();
    next.customHighlight.clear();
    applyState(next, true, {});
    return true;
}

void ThemeCatalog::cycleFeaturedTheme() {
    static const QStringList kFeatured = {
        QStringLiteral("obsidian-aurora"), QStringLiteral("amber-studio"),
        QStringLiteral("emerald-prism"),   QStringLiteral("solar-velvet"),
        QStringLiteral("cobalt-master"),   QStringLiteral("arctic-studio"),
        QStringLiteral("omarchy-live")};
    const int idx = kFeatured.indexOf(m_state.selectedThemeId);
    selectTheme(kFeatured.at((idx + 1) % kFeatured.size()));
}

void ThemeCatalog::generateFromSeed(const QString &hex, int harmonyMode, int darkModeOverride) {
    const QString norm = normalizeHexColor(hex);
    StyleState next = m_state;
    if (!norm.isEmpty())
        next.seedColor = norm;
    next.harmonyMode = std::clamp(harmonyMode, 0, 7);
    if (next.harmonyMode == 0)
        next.harmonyMode = 2; // Analogous default when explicitly generating from seed
    next.darkModeOverride = std::clamp(darkModeOverride, -1, 1);
    next.customBg.clear();
    next.customSurface.clear();
    next.customSurfaceElevated.clear();
    next.customBorder.clear();
    next.customFg.clear();
    next.customMuted.clear();
    next.customPrimary.clear();
    next.customSecondary.clear();
    next.customHighlight.clear();
    applyState(next, true, QStringLiteral("harmonySeed"));
}

void ThemeCatalog::randomizeHarmony() {
    auto *rng = QRandomGenerator::global();
    const double hue = rng->bounded(360);
    const double sat = 0.65 + (rng->bounded(28) / 100.0);
    const double lit = 0.52 + (rng->bounded(14) / 100.0);
    const QColor seed = hslToColor(hue, sat, lit);
    const int mode = 1 + static_cast<int>(rng->bounded(7)); // 1..7
    generateFromSeed(seed.name(QColor::HexRgb).toUpper(), mode, m_state.darkModeOverride);
}

void ThemeCatalog::setTokenColor(const QString &role, const QString &hex) {
    QString k = role.trimmed().toLower();
    if (k.startsWith(QLatin1String("custom")))
        k = k.mid(6);
    const QString norm = normalizeHexColor(hex);
    StyleState next = m_state;
    if (k == QLatin1String("bg") || k == QLatin1String("background"))
        next.customBg = norm;
    else if (k == QLatin1String("surface"))
        next.customSurface = norm;
    else if (k == QLatin1String("surfaceelevated") || k == QLatin1String("elevated"))
        next.customSurfaceElevated = norm;
    else if (k == QLatin1String("border"))
        next.customBorder = norm;
    else if (k == QLatin1String("fg") || k == QLatin1String("foreground"))
        next.customFg = norm;
    else if (k == QLatin1String("muted"))
        next.customMuted = norm;
    else if (k == QLatin1String("primary") || k == QLatin1String("accent"))
        next.customPrimary = norm;
    else if (k == QLatin1String("secondary"))
        next.customSecondary = norm;
    else if (k == QLatin1String("highlight"))
        next.customHighlight = norm;
    else
        return;
    applyState(next, true, QStringLiteral("token:") + k);
}

void ThemeCatalog::resetCustomColors() {
    StyleState next = m_state;
    next.customBg.clear();
    next.customSurface.clear();
    next.customSurfaceElevated.clear();
    next.customBorder.clear();
    next.customFg.clear();
    next.customMuted.clear();
    next.customPrimary.clear();
    next.customSecondary.clear();
    next.customHighlight.clear();
    applyState(next, true, {});
}

void ThemeCatalog::resetColorGrading() {
    StyleState next = m_state;
    next.gradeHueShift = 0.0;
    next.gradeVibrance = 0.0;
    next.gradeContrast = 0.0;
    next.gradeTemperature = 0.0;
    next.gradeShadows = 0.0;
    next.gradeHighlights = 0.0;
    applyState(next, true, {});
}

void ThemeCatalog::resetVisualStyle() {
    StyleState defaults;
    applyState(defaults, true, {});
}

// ── Writable Property Setters ───────────────────────────────────────────────────────────────

void ThemeCatalog::setSelectedThemeId(const QString &id) { selectTheme(id); }

void ThemeCatalog::setSeedColor(const QString &hex) {
    const QString norm = normalizeHexColor(hex);
    if (norm.isEmpty())
        return;
    StyleState next = m_state;
    next.seedColor = norm;
    if (next.harmonyMode == 0)
        next.harmonyMode = 2; // Switching seed activates Analogous harmony live
    applyState(next, true, QStringLiteral("seedColor"));
}

void ThemeCatalog::setHarmonyMode(int mode) {
    StyleState next = m_state;
    next.harmonyMode = std::clamp(mode, 0, 7);
    applyState(next, true, {});
}

void ThemeCatalog::setDarkModeOverride(int overrideMode) {
    StyleState next = m_state;
    next.darkModeOverride = std::clamp(overrideMode, -1, 1);
    applyState(next, true, {});
}

void ThemeCatalog::setCustomBg(const QString &hex) { setTokenColor(QStringLiteral("bg"), hex); }
void ThemeCatalog::setCustomSurface(const QString &hex) { setTokenColor(QStringLiteral("surface"), hex); }
void ThemeCatalog::setCustomSurfaceElevated(const QString &hex) { setTokenColor(QStringLiteral("surfaceElevated"), hex); }
void ThemeCatalog::setCustomBorder(const QString &hex) { setTokenColor(QStringLiteral("border"), hex); }
void ThemeCatalog::setCustomFg(const QString &hex) { setTokenColor(QStringLiteral("fg"), hex); }
void ThemeCatalog::setCustomMuted(const QString &hex) { setTokenColor(QStringLiteral("muted"), hex); }
void ThemeCatalog::setCustomPrimary(const QString &hex) { setTokenColor(QStringLiteral("primary"), hex); }
void ThemeCatalog::setCustomSecondary(const QString &hex) { setTokenColor(QStringLiteral("secondary"), hex); }
void ThemeCatalog::setCustomHighlight(const QString &hex) { setTokenColor(QStringLiteral("highlight"), hex); }

void ThemeCatalog::setVizPaletteMode(int mode) {
    StyleState next = m_state;
    next.vizPaletteMode = std::clamp(mode, 0, 5);
    applyState(next, true, {});
}

void ThemeCatalog::setVizLowColor(const QString &hex) {
    const QString norm = normalizeHexColor(hex);
    if (norm.isEmpty())
        return;
    StyleState next = m_state;
    next.vizLowColor = norm;
    if (next.vizPaletteMode != 1)
        next.vizPaletteMode = 1;
    applyState(next, true, QStringLiteral("vizLow"));
}

void ThemeCatalog::setVizMidColor(const QString &hex) {
    const QString norm = normalizeHexColor(hex);
    if (norm.isEmpty())
        return;
    StyleState next = m_state;
    next.vizMidColor = norm;
    if (next.vizPaletteMode != 1)
        next.vizPaletteMode = 1;
    applyState(next, true, QStringLiteral("vizMid"));
}

void ThemeCatalog::setVizHighColor(const QString &hex) {
    const QString norm = normalizeHexColor(hex);
    if (norm.isEmpty())
        return;
    StyleState next = m_state;
    next.vizHighColor = norm;
    if (next.vizPaletteMode != 1)
        next.vizPaletteMode = 1;
    applyState(next, true, QStringLiteral("vizHigh"));
}

void ThemeCatalog::setGradeHueShift(double degrees) {
    StyleState next = m_state;
    next.gradeHueShift = std::round(std::clamp(finiteOr(degrees, 0.0), -180.0, 180.0) * 2.0) / 2.0;
    applyState(next, true, QStringLiteral("gradeHue"));
}

void ThemeCatalog::setGradeVibrance(double amount) {
    StyleState next = m_state;
    next.gradeVibrance = std::round(std::clamp(finiteOr(amount, 0.0), -50.0, 50.0) * 2.0) / 2.0;
    applyState(next, true, QStringLiteral("gradeVibrance"));
}

void ThemeCatalog::setGradeContrast(double amount) {
    StyleState next = m_state;
    next.gradeContrast = std::round(std::clamp(finiteOr(amount, 0.0), -30.0, 40.0) * 2.0) / 2.0;
    applyState(next, true, QStringLiteral("gradeContrast"));
}

void ThemeCatalog::setGradeTemperature(double amount) {
    StyleState next = m_state;
    next.gradeTemperature = std::round(std::clamp(finiteOr(amount, 0.0), -40.0, 40.0) * 2.0) / 2.0;
    applyState(next, true, QStringLiteral("gradeTemp"));
}

void ThemeCatalog::setGradeShadows(double amount) {
    StyleState next = m_state;
    next.gradeShadows = std::round(std::clamp(finiteOr(amount, 0.0), -25.0, 25.0) * 2.0) / 2.0;
    applyState(next, true, QStringLiteral("gradeShadows"));
}

void ThemeCatalog::setGradeHighlights(double amount) {
    StyleState next = m_state;
    next.gradeHighlights = std::round(std::clamp(finiteOr(amount, 0.0), -25.0, 25.0) * 2.0) / 2.0;
    applyState(next, true, QStringLiteral("gradeHighlights"));
}

void ThemeCatalog::setMaterialPreset(int preset) {
    StyleState next = m_state;
    next.materialPreset = std::clamp(preset, 0, 4);
    applyState(next, true, {});
}

void ThemeCatalog::setGlassOpacity(double opacity) {
    StyleState next = m_state;
    next.glassOpacity = std::round(std::clamp(finiteOr(opacity, 0.78), 0.35, 0.98) * 100.0) / 100.0;
    applyState(next, true, QStringLiteral("glassOpacity"));
}

void ThemeCatalog::setBorderStrength(double strength) {
    StyleState next = m_state;
    next.borderStrength = std::round(std::clamp(finiteOr(strength, 1.0), 0.0, 2.0) * 100.0) / 100.0;
    applyState(next, true, QStringLiteral("borderStrength"));
}

void ThemeCatalog::setCornerRadius(int radius) {
    StyleState next = m_state;
    next.cornerRadius = (radius < 0) ? -1 : std::clamp(radius, 0, 24);
    applyState(next, true, QStringLiteral("cornerRadius"));
}

void ThemeCatalog::setGlowIntensity(double intensity) {
    StyleState next = m_state;
    next.glowIntensity = std::round(std::clamp(finiteOr(intensity, 1.0), 0.0, 1.5) * 100.0) / 100.0;
    applyState(next, true, QStringLiteral("glowIntensity"));
}

void ThemeCatalog::setBackdropMode(int mode) {
    StyleState next = m_state;
    next.backdropMode = std::clamp(mode, 0, 3);
    applyState(next, true, {});
}

void ThemeCatalog::setAmbientSpeed(double speed) {
    StyleState next = m_state;
    next.ambientSpeed = std::round(std::clamp(finiteOr(speed, 1.0), 0.0, 2.0) * 100.0) / 100.0;
    applyState(next, true, QStringLiteral("ambientSpeed"));
}

void ThemeCatalog::setBackdropIntensity(double intensity) {
    StyleState next = m_state;
    next.backdropIntensity = std::round(std::clamp(finiteOr(intensity, 1.0), 0.0, 1.5) * 100.0) / 100.0;
    applyState(next, true, QStringLiteral("backdropIntensity"));
}

void ThemeCatalog::setEcoMode(bool eco) {
    StyleState next = m_state;
    next.ecoMode = eco;
    applyState(next, true, {});
}

void ThemeCatalog::setVizSensitivity(double sensitivity) {
    StyleState next = m_state;
    next.vizSensitivity = std::round(std::clamp(finiteOr(sensitivity, 1.0), 0.5, 2.0) * 100.0) / 100.0;
    applyState(next, true, QStringLiteral("vizSensitivity"));
}

void ThemeCatalog::setViz3dStyle(int style) {
    StyleState next = m_state;
    next.viz3dStyle = std::clamp(style, 0, 2);
    applyState(next, true, {});
}

void ThemeCatalog::setViz3dAutoOrbit(bool autoOrbit) {
    StyleState next = m_state;
    next.viz3dAutoOrbit = autoOrbit;
    applyState(next, true, {});
}

void ThemeCatalog::setViz3dBloom(double bloom) {
    StyleState next = m_state;
    next.viz3dBloom = std::round(std::clamp(finiteOr(bloom, 1.0), 0.0, 1.5) * 100.0) / 100.0;
    applyState(next, true, QStringLiteral("viz3dBloom"));
}

void ThemeCatalog::setViz3dElevation(double elevation) {
    StyleState next = m_state;
    next.viz3dElevation = std::round(std::clamp(finiteOr(elevation, 28.0), 10.0, 65.0) * 2.0) / 2.0;
    applyState(next, true, QStringLiteral("viz3dElevation"));
}

void ThemeCatalog::setVizBarDensity(int density) {
    StyleState next = m_state;
    next.vizBarDensity = std::clamp(density, 24, 64);
    applyState(next, true, QStringLiteral("vizBarDensity"));
}

void ThemeCatalog::setUiDensity(int density) {
    StyleState next = m_state;
    next.uiDensity = std::clamp(density, 0, 2);
    applyState(next, true, {});
}

void ThemeCatalog::setFontScale(double scale) {
    StyleState next = m_state;
    next.fontScale = std::round(std::clamp(finiteOr(scale, 1.0), 0.88, 1.16) * 100.0) / 100.0;
    applyState(next, true, QStringLiteral("fontScale"));
}

void ThemeCatalog::setPanelPosition(int position) {
    StyleState next = m_state;
    next.panelPosition = std::clamp(position, 0, 1);
    applyState(next, true, {});
}

void ThemeCatalog::setShowFpsPill(bool show) {
    StyleState next = m_state;
    next.showFpsPill = show;
    applyState(next, true, {});
}

void ThemeCatalog::setShowGridLines(bool show) {
    StyleState next = m_state;
    next.showGridLines = show;
    applyState(next, true, {});
}

void ThemeCatalog::setShowMeterReadouts(bool show) {
    StyleState next = m_state;
    next.showMeterReadouts = show;
    applyState(next, true, {});
}

void ThemeCatalog::setCompactHeader(bool compact) {
    StyleState next = m_state;
    next.compactHeader = compact;
    applyState(next, true, {});
}

// ── Undo / Redo ─────────────────────────────────────────────────────────────────────────────

void ThemeCatalog::undo() {
    if (m_undoStack.isEmpty())
        return;
    const StyleState target = m_undoStack.takeLast();
    m_redoStack.append(m_state);
    m_lastUndoKey.clear();
    emit historyChanged();
    applyState(target, false, {});
}

void ThemeCatalog::redo() {
    if (m_redoStack.isEmpty())
        return;
    const StyleState target = m_redoStack.takeLast();
    m_undoStack.append(m_state);
    m_lastUndoKey.clear();
    emit historyChanged();
    applyState(target, false, {});
}

// ── Serialization & JSON Import/Export ──────────────────────────────────────────────────────

QJsonObject ThemeCatalog::stateToJson(const StyleState &st) {
    QJsonObject o;
    o.insert(QStringLiteral("schemaVersion"), 2);
    o.insert(QStringLiteral("selectedThemeId"), st.selectedThemeId);
    o.insert(QStringLiteral("seedColor"), st.seedColor);
    o.insert(QStringLiteral("harmonyMode"), st.harmonyMode);
    o.insert(QStringLiteral("darkModeOverride"), st.darkModeOverride);

    o.insert(QStringLiteral("customBg"), st.customBg);
    o.insert(QStringLiteral("customSurface"), st.customSurface);
    o.insert(QStringLiteral("customSurfaceElevated"), st.customSurfaceElevated);
    o.insert(QStringLiteral("customBorder"), st.customBorder);
    o.insert(QStringLiteral("customFg"), st.customFg);
    o.insert(QStringLiteral("customMuted"), st.customMuted);
    o.insert(QStringLiteral("customPrimary"), st.customPrimary);
    o.insert(QStringLiteral("customSecondary"), st.customSecondary);
    o.insert(QStringLiteral("customHighlight"), st.customHighlight);

    o.insert(QStringLiteral("vizPaletteMode"), st.vizPaletteMode);
    o.insert(QStringLiteral("vizLowColor"), st.vizLowColor);
    o.insert(QStringLiteral("vizMidColor"), st.vizMidColor);
    o.insert(QStringLiteral("vizHighColor"), st.vizHighColor);

    o.insert(QStringLiteral("gradeHueShift"), st.gradeHueShift);
    o.insert(QStringLiteral("gradeVibrance"), st.gradeVibrance);
    o.insert(QStringLiteral("gradeContrast"), st.gradeContrast);
    o.insert(QStringLiteral("gradeTemperature"), st.gradeTemperature);
    o.insert(QStringLiteral("gradeShadows"), st.gradeShadows);
    o.insert(QStringLiteral("gradeHighlights"), st.gradeHighlights);

    o.insert(QStringLiteral("materialPreset"), st.materialPreset);
    o.insert(QStringLiteral("glassOpacity"), st.glassOpacity);
    o.insert(QStringLiteral("borderStrength"), st.borderStrength);
    o.insert(QStringLiteral("cornerRadius"), st.cornerRadius);
    o.insert(QStringLiteral("glowIntensity"), st.glowIntensity);

    o.insert(QStringLiteral("backdropMode"), st.backdropMode);
    o.insert(QStringLiteral("ambientSpeed"), st.ambientSpeed);
    o.insert(QStringLiteral("backdropIntensity"), st.backdropIntensity);
    o.insert(QStringLiteral("ecoMode"), st.ecoMode);

    o.insert(QStringLiteral("vizSensitivity"), st.vizSensitivity);
    o.insert(QStringLiteral("viz3dStyle"), st.viz3dStyle);
    o.insert(QStringLiteral("viz3dAutoOrbit"), st.viz3dAutoOrbit);
    o.insert(QStringLiteral("viz3dBloom"), st.viz3dBloom);
    o.insert(QStringLiteral("viz3dElevation"), st.viz3dElevation);
    o.insert(QStringLiteral("vizBarDensity"), st.vizBarDensity);

    o.insert(QStringLiteral("uiDensity"), st.uiDensity);
    o.insert(QStringLiteral("fontScale"), st.fontScale);
    o.insert(QStringLiteral("panelPosition"), st.panelPosition);
    o.insert(QStringLiteral("showFpsPill"), st.showFpsPill);
    o.insert(QStringLiteral("showGridLines"), st.showGridLines);
    o.insert(QStringLiteral("showMeterReadouts"), st.showMeterReadouts);
    o.insert(QStringLiteral("compactHeader"), st.compactHeader);
    return o;
}

ThemeCatalog::StyleState ThemeCatalog::stateFromJson(const QJsonObject &o, const StyleState &base) {
    StyleState st = base;
    if (o.contains(QStringLiteral("selectedThemeId"))) {
        const QString id = o.value(QStringLiteral("selectedThemeId")).toString().trimmed();
        if (!id.isEmpty())
            st.selectedThemeId = id;
    }
    if (o.contains(QStringLiteral("seedColor"))) {
        const QString s = normalizeHexColor(o.value(QStringLiteral("seedColor")).toString());
        if (!s.isEmpty())
            st.seedColor = s;
    }
    if (o.contains(QStringLiteral("harmonyMode")))
        st.harmonyMode = std::clamp(o.value(QStringLiteral("harmonyMode")).toInt(0), 0, 7);
    if (o.contains(QStringLiteral("darkModeOverride")))
        st.darkModeOverride = std::clamp(o.value(QStringLiteral("darkModeOverride")).toInt(-1), -1, 1);

    auto readOptHex = [&](const QString &key, QString &dst) {
        if (o.contains(key))
            dst = normalizeHexColor(o.value(key).toString());
    };
    readOptHex(QStringLiteral("customBg"), st.customBg);
    readOptHex(QStringLiteral("customSurface"), st.customSurface);
    readOptHex(QStringLiteral("customSurfaceElevated"), st.customSurfaceElevated);
    readOptHex(QStringLiteral("customBorder"), st.customBorder);
    readOptHex(QStringLiteral("customFg"), st.customFg);
    readOptHex(QStringLiteral("customMuted"), st.customMuted);
    readOptHex(QStringLiteral("customPrimary"), st.customPrimary);
    readOptHex(QStringLiteral("customSecondary"), st.customSecondary);
    readOptHex(QStringLiteral("customHighlight"), st.customHighlight);

    if (o.contains(QStringLiteral("vizPaletteMode")))
        st.vizPaletteMode = std::clamp(o.value(QStringLiteral("vizPaletteMode")).toInt(0), 0, 5);
    auto readColorOrKeep = [&](const QString &key, QString &dst) {
        if (o.contains(key)) {
            const QString h = normalizeHexColor(o.value(key).toString());
            if (!h.isEmpty())
                dst = h;
        }
    };
    readColorOrKeep(QStringLiteral("vizLowColor"), st.vizLowColor);
    readColorOrKeep(QStringLiteral("vizMidColor"), st.vizMidColor);
    readColorOrKeep(QStringLiteral("vizHighColor"), st.vizHighColor);

    if (o.contains(QStringLiteral("gradeHueShift")))
        st.gradeHueShift = std::clamp(o.value(QStringLiteral("gradeHueShift")).toDouble(0.0), -180.0, 180.0);
    if (o.contains(QStringLiteral("gradeVibrance")))
        st.gradeVibrance = std::clamp(o.value(QStringLiteral("gradeVibrance")).toDouble(0.0), -50.0, 50.0);
    if (o.contains(QStringLiteral("gradeContrast")))
        st.gradeContrast = std::clamp(o.value(QStringLiteral("gradeContrast")).toDouble(0.0), -30.0, 40.0);
    if (o.contains(QStringLiteral("gradeTemperature")))
        st.gradeTemperature = std::clamp(o.value(QStringLiteral("gradeTemperature")).toDouble(0.0), -40.0, 40.0);
    if (o.contains(QStringLiteral("gradeShadows")))
        st.gradeShadows = std::clamp(o.value(QStringLiteral("gradeShadows")).toDouble(0.0), -25.0, 25.0);
    if (o.contains(QStringLiteral("gradeHighlights")))
        st.gradeHighlights = std::clamp(o.value(QStringLiteral("gradeHighlights")).toDouble(0.0), -25.0, 25.0);

    if (o.contains(QStringLiteral("materialPreset")))
        st.materialPreset = std::clamp(o.value(QStringLiteral("materialPreset")).toInt(0), 0, 4);
    if (o.contains(QStringLiteral("glassOpacity")))
        st.glassOpacity = std::clamp(o.value(QStringLiteral("glassOpacity")).toDouble(0.78), 0.35, 0.98);
    if (o.contains(QStringLiteral("borderStrength")))
        st.borderStrength = std::clamp(o.value(QStringLiteral("borderStrength")).toDouble(1.0), 0.0, 2.0);
    if (o.contains(QStringLiteral("cornerRadius"))) {
        const int r = o.value(QStringLiteral("cornerRadius")).toInt(14);
        st.cornerRadius = (r < 0) ? -1 : std::clamp(r, 0, 24);
    }
    if (o.contains(QStringLiteral("glowIntensity")))
        st.glowIntensity = std::clamp(o.value(QStringLiteral("glowIntensity")).toDouble(1.0), 0.0, 1.5);

    if (o.contains(QStringLiteral("backdropMode")))
        st.backdropMode = std::clamp(o.value(QStringLiteral("backdropMode")).toInt(0), 0, 3);
    if (o.contains(QStringLiteral("ambientSpeed")))
        st.ambientSpeed = std::clamp(o.value(QStringLiteral("ambientSpeed")).toDouble(1.0), 0.0, 2.0);
    if (o.contains(QStringLiteral("backdropIntensity")))
        st.backdropIntensity = std::clamp(o.value(QStringLiteral("backdropIntensity")).toDouble(1.0), 0.0, 1.5);
    if (o.contains(QStringLiteral("ecoMode")))
        st.ecoMode = o.value(QStringLiteral("ecoMode")).toBool(false);

    if (o.contains(QStringLiteral("vizSensitivity")))
        st.vizSensitivity = std::clamp(o.value(QStringLiteral("vizSensitivity")).toDouble(1.0), 0.5, 2.0);
    if (o.contains(QStringLiteral("viz3dStyle")))
        st.viz3dStyle = std::clamp(o.value(QStringLiteral("viz3dStyle")).toInt(0), 0, 2);
    if (o.contains(QStringLiteral("viz3dAutoOrbit")))
        st.viz3dAutoOrbit = o.value(QStringLiteral("viz3dAutoOrbit")).toBool(true);
    if (o.contains(QStringLiteral("viz3dBloom")))
        st.viz3dBloom = std::clamp(o.value(QStringLiteral("viz3dBloom")).toDouble(1.0), 0.0, 1.5);
    if (o.contains(QStringLiteral("viz3dElevation")))
        st.viz3dElevation = std::clamp(o.value(QStringLiteral("viz3dElevation")).toDouble(28.0), 10.0, 65.0);
    if (o.contains(QStringLiteral("vizBarDensity")))
        st.vizBarDensity = std::clamp(o.value(QStringLiteral("vizBarDensity")).toInt(48), 24, 64);

    if (o.contains(QStringLiteral("uiDensity")))
        st.uiDensity = std::clamp(o.value(QStringLiteral("uiDensity")).toInt(1), 0, 2);
    if (o.contains(QStringLiteral("fontScale")))
        st.fontScale = std::clamp(o.value(QStringLiteral("fontScale")).toDouble(1.0), 0.88, 1.16);
    if (o.contains(QStringLiteral("panelPosition")))
        st.panelPosition = std::clamp(o.value(QStringLiteral("panelPosition")).toInt(0), 0, 1);
    if (o.contains(QStringLiteral("showFpsPill")))
        st.showFpsPill = o.value(QStringLiteral("showFpsPill")).toBool(true);
    if (o.contains(QStringLiteral("showGridLines")))
        st.showGridLines = o.value(QStringLiteral("showGridLines")).toBool(true);
    if (o.contains(QStringLiteral("showMeterReadouts")))
        st.showMeterReadouts = o.value(QStringLiteral("showMeterReadouts")).toBool(true);
    if (o.contains(QStringLiteral("compactHeader")))
        st.compactHeader = o.value(QStringLiteral("compactHeader")).toBool(false);

    return st;
}

QString ThemeCatalog::exportStyleJson() const {
    return QString::fromUtf8(QJsonDocument(stateToJson(m_state)).toJson(QJsonDocument::Indented));
}

bool ThemeCatalog::importStyleJson(const QString &json) {
    QJsonParseError err;
    const QJsonDocument doc = QJsonDocument::fromJson(json.toUtf8(), &err);
    if (err.error != QJsonParseError::NoError || !doc.isObject())
        return false;
    QJsonObject obj = doc.object();
    // Accept either a raw style object or a blueprint wrapper `{ "style": { ... } }`.
    if (obj.value(QStringLiteral("style")).isObject())
        obj = obj.value(QStringLiteral("style")).toObject();
    if (obj.isEmpty())
        return false;

    const StyleState parsed = stateFromJson(obj, StyleState{});
    applyState(parsed, true, {});
    return true;
}

// ── Named Blueprints (~/.config/omastudio/blueprints/*.json) ────────────────────────────────

QString ThemeCatalog::blueprintsDir() const {
    return m_opt.configDir + QStringLiteral("/blueprints");
}

void ThemeCatalog::loadBlueprintsFromDisk() {
    QVariantList next;
    QDir dir(blueprintsDir());
    if (dir.exists()) {
        const QFileInfoList files =
            dir.entryInfoList({QStringLiteral("*.json")}, QDir::Files | QDir::Readable, QDir::Time);
        for (const QFileInfo &fi : files) {
            QFile f(fi.absoluteFilePath());
            if (!f.open(QIODevice::ReadOnly))
                continue;
            const QJsonDocument doc = QJsonDocument::fromJson(f.readAll());
            if (!doc.isObject())
                continue;
            const QJsonObject obj = doc.object();
            const QString id = obj.value(QStringLiteral("id")).toString(fi.completeBaseName());
            const QString name = obj.value(QStringLiteral("name")).toString(id);
            if (id.isEmpty() || !obj.value(QStringLiteral("style")).isObject())
                continue;

            QVariantMap entry;
            entry.insert(QStringLiteral("id"), id);
            entry.insert(QStringLiteral("name"), name);
            entry.insert(QStringLiteral("createdAt"), obj.value(QStringLiteral("createdAt")).toString());
            entry.insert(QStringLiteral("isDark"), obj.value(QStringLiteral("isDark")).toBool(true));
            entry.insert(QStringLiteral("swatches"), obj.value(QStringLiteral("swatches")).toArray().toVariantList());
            entry.insert(QStringLiteral("style"), obj.value(QStringLiteral("style")).toObject().toVariantMap());
            next.append(entry);
        }
    }
    m_blueprints = next;
    emit blueprintsChanged();
}

QString ThemeCatalog::saveBlueprint(const QString &name) {
    const QString trimmed = name.trimmed();
    if (trimmed.isEmpty())
        return {};

    QDir().mkpath(blueprintsDir());
    const QString slug = sanitizeSlug(trimmed);
    const QString shortUid = QUuid::createUuid().toString(QUuid::Id128).left(6);
    const QString id = slug + QLatin1Char('-') + shortUid;

    QJsonArray swatches;
    swatches.append(m_activeTheme.value(QStringLiteral("bg")).toString());
    swatches.append(m_activeTheme.value(QStringLiteral("surface")).toString());
    swatches.append(m_activeTheme.value(QStringLiteral("primary")).toString());
    swatches.append(m_activeTheme.value(QStringLiteral("secondary")).toString());
    swatches.append(m_activeTheme.value(QStringLiteral("highlight")).toString());

    QJsonObject bp;
    bp.insert(QStringLiteral("schemaVersion"), 2);
    bp.insert(QStringLiteral("id"), id);
    bp.insert(QStringLiteral("name"), trimmed);
    bp.insert(QStringLiteral("createdAt"), QDateTime::currentDateTimeUtc().toString(Qt::ISODate));
    bp.insert(QStringLiteral("isDark"), m_activeTheme.value(QStringLiteral("isDark"), true).toBool());
    bp.insert(QStringLiteral("swatches"), swatches);
    bp.insert(QStringLiteral("style"), stateToJson(m_state));

    QSaveFile file(blueprintsDir() + QLatin1Char('/') + id + QStringLiteral(".json"));
    if (!file.open(QIODevice::WriteOnly))
        return {};
    const QByteArray payload = QJsonDocument(bp).toJson(QJsonDocument::Indented);
    if (file.write(payload) != payload.size() || !file.commit())
        return {};

    loadBlueprintsFromDisk();
    return id;
}

bool ThemeCatalog::loadBlueprint(const QString &id) {
    const QString trimmed = id.trimmed();
    for (const QVariant &v : m_blueprints) {
        const QVariantMap bp = v.toMap();
        if (bp.value(QStringLiteral("id")).toString() != trimmed)
            continue;
        const QJsonObject styleObj = QJsonObject::fromVariantMap(bp.value(QStringLiteral("style")).toMap());
        if (styleObj.isEmpty())
            return false;
        applyState(stateFromJson(styleObj, StyleState{}), true, {});
        return true;
    }
    return false;
}

bool ThemeCatalog::deleteBlueprint(const QString &id) {
    const QString trimmed = id.trimmed();
    if (trimmed.isEmpty() || trimmed.contains(QLatin1Char('/')) || trimmed.contains(QLatin1String("..")))
        return false;
    const QString path = blueprintsDir() + QLatin1Char('/') + trimmed + QStringLiteral(".json");
    if (!QFile::exists(path))
        return false;
    if (!QFile::remove(path))
        return false;
    loadBlueprintsFromDisk();
    return true;
}

QString ThemeCatalog::duplicateBlueprint(const QString &id) {
    const QString trimmed = id.trimmed();
    for (const QVariant &v : m_blueprints) {
        const QVariantMap bp = v.toMap();
        if (bp.value(QStringLiteral("id")).toString() != trimmed)
            continue;
        const QString copyName = bp.value(QStringLiteral("name")).toString() + QStringLiteral(" Copy");
        const QString slug = sanitizeSlug(copyName);
        const QString newId = slug + QLatin1Char('-') + QUuid::createUuid().toString(QUuid::Id128).left(6);

        QJsonObject copyObj;
        copyObj.insert(QStringLiteral("schemaVersion"), 2);
        copyObj.insert(QStringLiteral("id"), newId);
        copyObj.insert(QStringLiteral("name"), copyName);
        copyObj.insert(QStringLiteral("createdAt"), QDateTime::currentDateTimeUtc().toString(Qt::ISODate));
        copyObj.insert(QStringLiteral("isDark"), bp.value(QStringLiteral("isDark"), true).toBool());
        copyObj.insert(QStringLiteral("swatches"), QJsonArray::fromVariantList(bp.value(QStringLiteral("swatches")).toList()));
        copyObj.insert(QStringLiteral("style"), QJsonObject::fromVariantMap(bp.value(QStringLiteral("style")).toMap()));

        QDir().mkpath(blueprintsDir());
        QSaveFile file(blueprintsDir() + QLatin1Char('/') + newId + QStringLiteral(".json"));
        if (!file.open(QIODevice::WriteOnly))
            return {};
        const QByteArray payload = QJsonDocument(copyObj).toJson(QJsonDocument::Indented);
        if (file.write(payload) != payload.size() || !file.commit())
            return {};
        loadBlueprintsFromDisk();
        return newId;
    }
    return {};
}

// ── Atomic Style Persistence (~/.config/omastudio/style.json) ───────────────────────────────

void ThemeCatalog::saveNow() {
    m_saveDebounce.stop();
    writeStyleToDisk();
}

void ThemeCatalog::scheduleSave() {
    m_saveDirty = true;
    if (m_opt.debounceSave)
        m_saveDebounce.start();
    else
        writeStyleToDisk();
}

void ThemeCatalog::loadStyleFromDisk() {
    QFile file(m_opt.configDir + QStringLiteral("/style.json"));
    if (!file.open(QIODevice::ReadOnly))
        return;
    const QJsonDocument doc = QJsonDocument::fromJson(file.readAll());
    if (!doc.isObject())
        return;
    m_state = stateFromJson(doc.object(), StyleState{});
}

bool ThemeCatalog::writeStyleToDisk() {
    m_saveDirty = false;
    QDir().mkpath(m_opt.configDir);
    QSaveFile file(m_opt.configDir + QStringLiteral("/style.json"));
    if (!file.open(QIODevice::WriteOnly))
        return false;
    const QByteArray payload = QJsonDocument(stateToJson(m_state)).toJson(QJsonDocument::Indented);
    return file.write(payload) == payload.size() && file.commit();
}
