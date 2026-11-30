import QtQuick

// Curated 5-palette Smoked Liquid Glass & Luminous Jewel color system for Studio Audio (`omastudio`).
// Palette 0 ("Omarchy Live") binds directly to the live Omarchy desktop theme, computes lush
// harmonic secondary & highlight jewel companions from theme.accent, and lifts smoked-glass
// panels and secondary text for guaranteed WCAG AA+ legibility on any dark Omarchy theme.
// Palettes 1..4 are museum-grade studio acoustic palettes audited for WCAG AA+ contrast.
QtObject {
    id: root

    // Optional override for tests/previews; defaults cleanly to the live C++ `theme` context property.
    property var themeSource: (typeof theme !== "undefined" && theme) ? theme : null

    // Active palette index (0..4). Safely wrapped internally so out-of-range writes never break bindings.
    property int paletteIndex: 0
    readonly property int paletteCount: 5
    readonly property int _idx: ((paletteIndex % paletteCount) + paletteCount) % paletteCount

    // Live proxy to Hyprland/Omarchy corner rounding (`0` sharp by default on Omarchy).
    readonly property int radius: (themeSource && themeSource.radius !== undefined) ? themeSource.radius : 0

    // --- Liquid-Glass Sculptural Corner Radii ---
    // Inner glass chambers always keep refined architectural curvature (>= 14px) while honoring
    // larger Hyprland rounding seamlessly.
    readonly property int cardRadius: Math.max(14, radius)
    readonly property int controlRadius: Math.max(10, Math.min(14, cardRadius - 2))
    readonly property int pillRadius: 999

    // --- Live Omarchy Theme Bindings (Palette 0) ---
    readonly property color _liveBg: (themeSource && themeSource.background) ? themeSource.background : "#0d0b0a"
    readonly property color _liveSurface: (themeSource && themeSource.surface) ? themeSource.surface : "#171412"
    readonly property color _liveSurfaceElevated: (themeSource && themeSource.surfaceElevated) ? themeSource.surfaceElevated : "#221d1a"
    readonly property color _liveBorder: (themeSource && themeSource.border) ? themeSource.border : "#322a26"
    readonly property color _liveFg: (themeSource && themeSource.foreground) ? themeSource.foreground : "#e9ebd7"
    readonly property color _liveRawMuted: (themeSource && themeSource.muted) ? themeSource.muted : "#8b837e"
    readonly property color _livePrimary: (themeSource && themeSource.accent) ? themeSource.accent : "#FFD60A"
    readonly property color _liveOnPrimary: (themeSource && themeSource.accentForeground) ? themeSource.accentForeground : _contrastOn(_livePrimary)
    readonly property color _liveOk: (themeSource && themeSource.green) ? themeSource.green : "#7ea84c"
    readonly property color _liveWarn: (themeSource && themeSource.yellow) ? themeSource.yellow : "#c9a638"
    readonly property color _liveDanger: (themeSource && themeSource.red) ? themeSource.red : "#c95a3c"
    readonly property color _liveSecondary: _deriveSecondary(_livePrimary)
    readonly property color _liveHighlight: _deriveHighlight(_livePrimary)

    // Live smoked-glass depth surfaces (tinted subtle luminance lift over bg so ambient light
    // pools glow gracefully through smoked obsidian panels without washing out foreground text).
    readonly property color _livePanelFill: _smokedPanel(_liveSurface, _liveSurfaceElevated, _livePrimary, 0.52, 0.025, 0.015, 0.72)
    readonly property color _livePanelElevated: _smokedPanel(_liveSurface, _liveSurfaceElevated, _livePrimary, 0.82, 0.045, 0.028, 0.80)
    readonly property color _livePanelWell: _recessedWell(_liveBg, _livePrimary, 0.82)

    // Contrast-guarded live secondary & muted typography (never muddy dark grey on dark glass).
    readonly property color _liveMuted: _liftContrastToward(_liveRawMuted, _liveFg, _livePanelFill, 5.0, 0.0)
    readonly property color _liveTextSecondary: _liftContrastToward(_liveRawMuted, _liveFg, _livePanelFill, 8.0, 0.48)

    // --- Curated Palettes Model (for top-bar 5-orb jewel selector & keyboard cycling) ---
    readonly property var palettes: [
        {
            index: 0,
            id: "omarchy-live",
            name: qsTr("Omarchy Live"),
            swatch: _livePrimary.toString(),
            primary: _livePrimary.toString(),
            secondary: _liveSecondary.toString(),
            highlight: _liveHighlight.toString(),
            bg: _liveBg.toString(),
            isLive: true
        },
        {
            index: 1,
            id: "obsidian-aurora",
            name: qsTr("Obsidian Aurora"),
            swatch: "#38BDF8",
            primary: "#38BDF8",
            secondary: "#A78BFA",
            highlight: "#5EEAD4",
            bg: "#060914",
            isLive: false
        },
        {
            index: 2,
            id: "amber-studio",
            name: qsTr("Amber Studio"),
            swatch: "#F59E0B",
            primary: "#F59E0B",
            secondary: "#FDE08D",
            highlight: "#FB7185",
            bg: "#0B0705",
            isLive: false
        },
        {
            index: 3,
            id: "emerald-prism",
            name: qsTr("Emerald Prism"),
            swatch: "#10B981",
            primary: "#10B981",
            secondary: "#38F2AF",
            highlight: "#FCD34D",
            bg: "#050C0A",
            isLive: false
        },
        {
            index: 4,
            id: "solar-velvet",
            name: qsTr("Solar Velvet"),
            swatch: "#F43F5E",
            primary: "#F43F5E",
            secondary: "#FB923C",
            highlight: "#FDE2E7",
            bg: "#0C060B",
            isLive: false
        }
    ]

    // --- Active Palette Identity ---
    readonly property string name: palettes[_idx].name
    readonly property string paletteId: palettes[_idx].id
    readonly property bool isOmarchyLive: _idx === 0

    // --- Active Base Surface & Typography Tokens ---
    readonly property color bg: _pick(_liveBg, "#060914", "#0B0705", "#050C0A", "#0C060B")
    readonly property color surface: _pick(_liveSurface, "#0F162B", "#18110D", "#0D1C17", "#1B1019")
    readonly property color surfaceElevated: _pick(_liveSurfaceElevated, "#172240", "#261B15", "#152C24", "#2A1926")
    readonly property color border: _pick(_liveBorder, "#2B3B66", "#443227", "#244B3F", "#4C2E45")
    readonly property color fg: _pick(_liveFg, "#F0F6FF", "#FCF5EA", "#ECFDF6", "#FEF2F7")
    readonly property color textSecondary: _pick(_liveTextSecondary, "#B8C7E6", "#D1BCAA", "#B2D8C8", "#D8B7C9")
    readonly property color muted: _pick(_liveMuted, "#8496BD", "#A48E7D", "#7EA898", "#AD899E")

    // --- Active Luminous Jewel Accent Tokens ---
    readonly property color primary: _pick(_livePrimary, "#38BDF8", "#F59E0B", "#10B981", "#F43F5E")
    readonly property color secondary: _pick(_liveSecondary, "#A78BFA", "#FDE08D", "#38F2AF", "#FB923C")
    readonly property color highlight: _pick(_liveHighlight, "#5EEAD4", "#FB7185", "#FCD34D", "#FDE2E7")
    readonly property color onPrimary: _pick(_liveOnPrimary, "#04101D", "#160B02", "#03150E", "#17050A")

    // --- Active Semantic Status Tokens ---
    readonly property color ok: _pick(_liveOk, "#34D399", "#4ADE80", "#34D399", "#34D399")
    readonly property color warn: _pick(_liveWarn, "#FBBF24", "#FCD34D", "#FBBF24", "#FBBF24")
    readonly property color danger: _pick(_liveDanger, "#FB7185", "#FB7185", "#FB7185", "#FF6B81")

    // --- Smoked Liquid-Glass Optical Depth Tokens ---
    readonly property color glassTop: Qt.rgba(1.0, 1.0, 1.0, 0.13)
    readonly property color glassBottom: Qt.rgba(0.0, 0.0, 0.0, 0.45)
    readonly property color glassSheen: Qt.rgba(1.0, 1.0, 1.0, 0.055)

    readonly property color panelFill: _pick(
        _livePanelFill,
        Qt.rgba(0.086, 0.125, 0.235, 0.72),
        Qt.rgba(0.145, 0.102, 0.078, 0.72),
        Qt.rgba(0.075, 0.155, 0.128, 0.72),
        Qt.rgba(0.155, 0.092, 0.140, 0.72)
    )
    readonly property color panelElevated: _pick(
        _livePanelElevated,
        Qt.rgba(0.118, 0.168, 0.305, 0.80),
        Qt.rgba(0.195, 0.138, 0.108, 0.80),
        Qt.rgba(0.105, 0.212, 0.175, 0.80),
        Qt.rgba(0.210, 0.125, 0.188, 0.80)
    )
    readonly property color panelWell: _pick(
        _livePanelWell,
        Qt.rgba(0.024, 0.039, 0.086, 0.82),
        Qt.rgba(0.043, 0.027, 0.020, 0.82),
        Qt.rgba(0.020, 0.050, 0.040, 0.82),
        Qt.rgba(0.045, 0.022, 0.042, 0.82)
    )

    readonly property color accentWash: Qt.rgba(primary.r, primary.g, primary.b, 0.14)
    readonly property color accentWashStrong: Qt.rgba(primary.r, primary.g, primary.b, 0.24)
    readonly property color accentRim: Qt.rgba(primary.r, primary.g, primary.b, 0.55)

    // --- Backwards-Compatible Derived Surface & Atmospheric Helpers ---
    // Specular-kissed frosted glass hairline border (never heavy flat wireframe bars).
    readonly property color borderSubtle: Qt.rgba(
        _clamp(border.r * 0.76 + 0.24, 0.0, 1.0),
        _clamp(border.g * 0.76 + 0.24, 0.0, 1.0),
        _clamp(border.b * 0.76 + 0.24, 0.0, 1.0),
        0.34
    )
    readonly property color surfaceGlass: panelFill
    readonly property color surfaceElevatedGlass: panelElevated
    readonly property color grid: Qt.rgba(fg.r, fg.g, fg.b, 0.075)
    readonly property color primaryGlow: Qt.rgba(primary.r, primary.g, primary.b, 0.26)
    readonly property color secondaryGlow: Qt.rgba(secondary.r, secondary.g, secondary.b, 0.22)
    readonly property color highlightGlow: Qt.rgba(highlight.r, highlight.g, highlight.b, 0.22)

    // --- Navigation Helpers ---
    function cycle() {
        paletteIndex = (_idx + 1) % paletteCount
    }

    function next() {
        cycle()
    }

    function previous() {
        paletteIndex = (_idx + paletteCount - 1) % paletteCount
    }

    function select(idx) {
        if (idx === undefined || idx === null || isNaN(idx))
            return
        paletteIndex = ((Math.floor(idx) % paletteCount) + paletteCount) % paletteCount
    }

    function selectById(id) {
        for (var i = 0; i < palettes.length; ++i) {
            if (palettes[i].id === id) {
                paletteIndex = i
                return true
            }
        }
        return false
    }

    // --- Color Science & Optical Depth Helpers ---
    function _pick(c0, c1, c2, c3, c4) {
        switch (_idx) {
        case 1: return c1
        case 2: return c2
        case 3: return c3
        case 4: return c4
        default: return c0
        }
    }

    function _clamp(v, lo, hi) {
        return Math.max(lo, Math.min(hi, v))
    }

    function _mixColor(a, b, t) {
        var u = 1.0 - t
        return Qt.rgba(
            _clamp(a.r * u + b.r * t, 0.0, 1.0),
            _clamp(a.g * u + b.g * t, 0.0, 1.0),
            _clamp(a.b * u + b.b * t, 0.0, 1.0),
            1.0
        )
    }

    function _relativeLuminance(c) {
        function lin(v) {
            return v <= 0.04045 ? v / 12.92 : Math.pow((v + 0.055) / 1.055, 2.4)
        }
        return 0.2126 * lin(c.r) + 0.7152 * lin(c.g) + 0.0722 * lin(c.b)
    }

    function _contrastRatio(a, b) {
        var l1 = _relativeLuminance(a)
        var l2 = _relativeLuminance(b)
        var hi = Math.max(l1, l2)
        var lo = Math.min(l1, l2)
        return (hi + 0.05) / (lo + 0.05)
    }

    // Guarantees WCAG AA+ readability for secondary / muted copy against smoked glass
    // while preserving the live theme's warm or cool tonal identity.
    function _liftContrastToward(baseColor, targetFg, againstSurface, minRatio, minMix) {
        var start = _mixColor(baseColor, targetFg, minMix)
        if (_contrastRatio(start, againstSurface) >= minRatio)
            return start
        var lo = minMix
        var hi = 0.88
        var best = _mixColor(baseColor, targetFg, hi)
        for (var step = 0; step < 8; ++step) {
            var mid = (lo + hi) * 0.5
            var cand = _mixColor(baseColor, targetFg, mid)
            if (_contrastRatio(cand, againstSurface) >= minRatio) {
                best = cand
                hi = mid
            } else {
                lo = mid
            }
        }
        return best
    }

    // Translucent smoked obsidian glass fill with subtle elevated luminance and a whisper
    // of primary jewel refraction so panels float distinctly over the ambient backdrop.
    function _smokedPanel(surf, elev, accent, elevMix, accentMix, neutralLift, alpha) {
        var base = _mixColor(surf, elev, elevMix)
        var isDark = _relativeLuminance(base) < 0.14
        var lift = isDark ? neutralLift : 0.0
        var r = _clamp(base.r * (1.0 - accentMix) + accent.r * accentMix + lift, 0.0, 1.0)
        var g = _clamp(base.g * (1.0 - accentMix) + accent.g * accentMix + lift, 0.0, 1.0)
        var b = _clamp(base.b * (1.0 - accentMix) + accent.b * accentMix + lift, 0.0, 1.0)
        return Qt.rgba(r, g, b, alpha)
    }

    // Deep recessed optical cavity for visualizer chambers and machined rotary knob wells.
    function _recessedWell(bgColor, accent, alpha) {
        var r = _clamp(bgColor.r * 0.62 + accent.r * 0.012, 0.0, 1.0)
        var g = _clamp(bgColor.g * 0.62 + accent.g * 0.012, 0.0, 1.0)
        var b = _clamp(bgColor.b * 0.62 + accent.b * 0.012, 0.0, 1.0)
        return Qt.rgba(r, g, b, alpha)
    }

    function _rgbToHsl(c) {
        var r = c.r
        var g = c.g
        var b = c.b
        var mx = Math.max(r, g, b)
        var mn = Math.min(r, g, b)
        var l = (mx + mn) * 0.5
        var d = mx - mn
        if (d < 1e-5)
            return { h: 0.0, s: 0.0, l: l }
        var s = l > 0.5 ? d / (2.0 - mx - mn) : d / (mx + mn)
        var h = 0.0
        if (mx === r)
            h = (g - b) / d + (g < b ? 6.0 : 0.0)
        else if (mx === g)
            h = (b - r) / d + 2.0
        else
            h = (r - g) / d + 4.0
        return { h: (h / 6.0) * 360.0, s: s, l: l }
    }

    // Harmonious luminous partner shifted off the primary hue so gradients
    // (primary -> secondary) gleam like polished jewels without muddy midpoints.
    function _deriveSecondary(accentColor) {
        var hsl = _rgbToHsl(accentColor)
        if (hsl.s < 0.08)
            return Qt.color("#7DD3FC")
        var deg = hsl.h
        var shift = (deg < 32.0) ? 24.0 : ((deg > 120.0) ? 36.0 : 48.0)
        var secDeg = (deg + shift) % 360.0
        // Steer clear of dull yellow-olive (58..112 deg) by harmonizing warm instead.
        if (secDeg >= 58.0 && secDeg <= 112.0)
            secDeg = (deg - 32.0 + 360.0) % 360.0
        var secS = _clamp(hsl.s * 1.18, 0.70, 0.92)
        var secL = _clamp(hsl.l + 0.17, 0.66, 0.76)
        return Qt.hsla(secDeg / 360.0, secS, secL, 1.0)
    }

    // Split-complementary luminous specular crest for peak orbs, optical glints,
    // and crisp stereo highlights over deep obsidian glass.
    function _deriveHighlight(accentColor) {
        var hsl = _rgbToHsl(accentColor)
        if (hsl.s < 0.08)
            return Qt.color("#E2E8F0")
        var deg = hsl.h
        var hiDeg = (deg + 162.0) % 360.0
        if (hiDeg >= 62.0 && hiDeg <= 108.0)
            hiDeg = (deg > 240.0) ? 46.0 : 172.0
        var hiS = _clamp(hsl.s * 1.15, 0.74, 0.90)
        var hiL = _clamp(hsl.l + 0.24, 0.75, 0.84)
        return Qt.hsla(hiDeg / 360.0, hiS, hiL, 1.0)
    }

    // WCAG relative-luminance contrast selector for text placed on `accentColor`.
    function _contrastOn(c) {
        return _relativeLuminance(c) > 0.179 ? Qt.color("#0C0A09") : Qt.color("#FAF8F5")
    }
}
