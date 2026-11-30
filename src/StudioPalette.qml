import QtQuick

// Self-contained In-App Appearance & Color System for Studio Audio (`omastudio v2.0.0`).
// Drives all UI colors, independent 3-stop visualizer gradient (`vizLow`/`vizMid`/`vizHigh`),
// 5 surface materials, glass opacity, border strength, corner roundness, glow intensity,
// 3D & layout tokens, and Dark/Light specular rim polarity directly from C++ `themeCatalog`,
// while preserving 100% backwards-compatible properties for standalone QML previews & tests.
QtObject {
    id: root

    // Optional overrides for tests/previews; default cleanly to live C++ context properties.
    property var themeSource: (typeof theme !== "undefined" && theme) ? theme : null
    property var catalogSource: (typeof themeCatalog !== "undefined" && themeCatalog) ? themeCatalog : null

    readonly property string _lang: (typeof translator !== "undefined" && translator) ? translator.language : "en"

    // Legacy 0..4 featured palette index preserved for backwards compatibility & keyboard cycling.
    property int paletteIndex: 0
    readonly property int paletteCount: 5
    readonly property int _idx: ((paletteIndex % paletteCount) + paletteCount) % paletteCount
    readonly property var _featuredIds: [
        "obsidian-aurora",
        "amber-studio",
        "emerald-prism",
        "solar-velvet",
        "omarchy-live"
    ]

    // Active resolved theme map from ThemeCatalog (null only in isolated standalone QML previews).
    readonly property var _activeMap: (catalogSource && catalogSource.activeTheme) ? catalogSource.activeTheme : null

    // --- Surface, Material, Backdrop, 3D & Layout Parameters (Driven by ThemeCatalog) ---
    readonly property int materialPreset: (catalogSource && catalogSource.materialPreset !== undefined)
                                          ? Math.max(0, Math.min(4, Math.floor(Number(catalogSource.materialPreset))))
                                          : 0
    readonly property real glassOpacity: (catalogSource && catalogSource.glassOpacity !== undefined)
                                         ? _clamp(Number(catalogSource.glassOpacity), 0.35, 0.98)
                                         : 0.78
    readonly property real borderStrength: (catalogSource && catalogSource.borderStrength !== undefined)
                                           ? _clamp(Number(catalogSource.borderStrength), 0.0, 2.0)
                                           : 1.0
    readonly property real glowIntensity: (catalogSource && catalogSource.glowIntensity !== undefined)
                                          ? _clamp(Number(catalogSource.glowIntensity), 0.0, 1.5)
                                          : 1.0
    readonly property int cornerRadiusSetting: (catalogSource && catalogSource.cornerRadius !== undefined)
                                               ? Math.floor(Number(catalogSource.cornerRadius))
                                               : 14

    readonly property int backdropMode: (catalogSource && catalogSource.backdropMode !== undefined)
                                        ? Math.max(0, Math.min(3, Math.floor(Number(catalogSource.backdropMode))))
                                        : 0
    readonly property real ambientSpeed: (catalogSource && catalogSource.ambientSpeed !== undefined)
                                         ? _clamp(Number(catalogSource.ambientSpeed), 0.0, 2.0)
                                         : 1.0
    readonly property real backdropIntensity: (catalogSource && catalogSource.backdropIntensity !== undefined)
                                              ? _clamp(Number(catalogSource.backdropIntensity), 0.0, 1.5)
                                              : 1.0
    readonly property bool ecoMode: (catalogSource && catalogSource.ecoMode !== undefined)
                                    ? Boolean(catalogSource.ecoMode)
                                    : false

    readonly property real vizSensitivity: (catalogSource && catalogSource.vizSensitivity !== undefined)
                                           ? _clamp(Number(catalogSource.vizSensitivity), 0.5, 2.0)
                                           : 1.0
    readonly property int vizPaletteMode: (catalogSource && catalogSource.vizPaletteMode !== undefined)
                                          ? Math.max(0, Math.min(5, Math.floor(Number(catalogSource.vizPaletteMode))))
                                          : 0
    readonly property int viz3dStyle: (catalogSource && catalogSource.viz3dStyle !== undefined)
                                      ? Math.max(0, Math.min(2, Math.floor(Number(catalogSource.viz3dStyle))))
                                      : 0
    readonly property bool viz3dAutoOrbit: (catalogSource && catalogSource.viz3dAutoOrbit !== undefined)
                                           ? Boolean(catalogSource.viz3dAutoOrbit)
                                           : true
    readonly property real viz3dBloom: (catalogSource && catalogSource.viz3dBloom !== undefined)
                                       ? _clamp(Number(catalogSource.viz3dBloom), 0.0, 1.5)
                                       : 1.0
    readonly property real viz3dElevation: (catalogSource && catalogSource.viz3dElevation !== undefined)
                                           ? _clamp(Number(catalogSource.viz3dElevation), 10.0, 65.0)
                                           : 28.0
    readonly property int vizBarDensity: (catalogSource && catalogSource.vizBarDensity !== undefined)
                                         ? Math.max(24, Math.min(64, Math.floor(Number(catalogSource.vizBarDensity))))
                                         : 48

    readonly property int uiDensity: (catalogSource && catalogSource.uiDensity !== undefined)
                                     ? Math.max(0, Math.min(2, Math.floor(Number(catalogSource.uiDensity))))
                                     : 1
    readonly property real fontScale: (catalogSource && catalogSource.fontScale !== undefined)
                                      ? _clamp(Number(catalogSource.fontScale), 0.88, 1.16)
                                      : 1.0
    readonly property int panelPosition: (catalogSource && catalogSource.panelPosition !== undefined)
                                         ? (Math.floor(Number(catalogSource.panelPosition)) === 1 ? 1 : 0)
                                         : 0
    readonly property bool showFpsPill: (catalogSource && catalogSource.showFpsPill !== undefined)
                                        ? Boolean(catalogSource.showFpsPill)
                                        : true
    readonly property bool showGridLines: (catalogSource && catalogSource.showGridLines !== undefined)
                                          ? Boolean(catalogSource.showGridLines)
                                          : true
    readonly property bool showMeterReadouts: (catalogSource && catalogSource.showMeterReadouts !== undefined)
                                              ? Boolean(catalogSource.showMeterReadouts)
                                              : true
    readonly property bool compactHeader: (catalogSource && catalogSource.compactHeader !== undefined)
                                          ? Boolean(catalogSource.compactHeader)
                                          : false

    // Live WCAG 2.1 contrast scores from ThemeCatalog
    readonly property real textContrastRatio: (catalogSource && catalogSource.textContrastRatio !== undefined)
                                              ? Number(catalogSource.textContrastRatio)
                                              : _contrastRatio(fg, _panelComposite)
    readonly property string textContrastGrade: (catalogSource && catalogSource.textContrastGrade)
                                                ? String(catalogSource.textContrastGrade)
                                                : (textContrastRatio >= 7.0 ? "AAA" : (textContrastRatio >= 4.5 ? "AA" : "LOW"))
    readonly property real accentContrastRatio: (catalogSource && catalogSource.accentContrastRatio !== undefined)
                                                ? Number(catalogSource.accentContrastRatio)
                                                : _contrastRatio(primary, _panelComposite)
    readonly property string accentContrastGrade: (catalogSource && catalogSource.accentContrastGrade)
                                                  ? String(catalogSource.accentContrastGrade)
                                                  : (accentContrastRatio >= 7.0 ? "AAA" : (accentContrastRatio >= 4.5 ? "AA" : "LOW"))

    // Live proxy to Hyprland/Omarchy corner rounding (`0` sharp by default on Omarchy).
    readonly property int radius: (themeSource && themeSource.radius !== undefined) ? themeSource.radius : 0

    // --- Liquid-Glass Sculptural Corner Radii ---
    readonly property int cardRadius: cornerRadiusSetting >= 0
                                      ? Math.max(0, Math.min(24, cornerRadiusSetting))
                                      : Math.max(14, radius)
    readonly property int controlRadius: cornerRadiusSetting >= 0
                                         ? Math.max(0, Math.min(cardRadius, Math.round(cardRadius * 0.78)))
                                         : Math.max(10, Math.min(14, cardRadius - 2))
    readonly property int pillRadius: 999

    // --- Fallback Live Omarchy Theme Bindings (used only when ThemeCatalog is absent) ---
    readonly property color _liveBg: (themeSource && themeSource.background) ? themeSource.background : "#0d0b0a"
    readonly property color _liveSurface: (themeSource && themeSource.surface) ? themeSource.surface : "#171412"
    readonly property color _liveSurfaceElevated: (themeSource && themeSource.surfaceElevated) ? themeSource.surfaceElevated : "#221d1a"
    readonly property color _liveBorder: (themeSource && themeSource.border) ? themeSource.border : "#322a26"
    readonly property color _liveFg: (themeSource && themeSource.foreground) ? themeSource.foreground : "#e9ebd7"
    readonly property color _liveRawMuted: (themeSource && themeSource.muted) ? themeSource.muted : "#8b837e"
    readonly property color _livePrimary: (themeSource && themeSource.accent) ? themeSource.accent : "#FFD60A"
    readonly property color _liveOk: (themeSource && themeSource.green) ? themeSource.green : "#7ea84c"
    readonly property color _liveWarn: (themeSource && themeSource.yellow) ? themeSource.yellow : "#c9a638"
    readonly property color _liveDanger: (themeSource && themeSource.red) ? themeSource.red : "#c95a3c"
    readonly property color _liveSecondary: _deriveSecondary(_livePrimary)
    readonly property color _liveHighlight: _deriveHighlight(_livePrimary)

    // --- Backwards-Compatible Featured 5-Palette Model ---
    readonly property var palettes: [
        {
            index: 0,
            id: "obsidian-aurora",
            name: _localizedThemeName("obsidian-aurora", "Obsidian Aurora"),
            swatch: "#38BDF8",
            primary: "#38BDF8",
            secondary: "#A78BFA",
            highlight: "#5EEAD4",
            bg: "#060914",
            isLive: false
        },
        {
            index: 1,
            id: "amber-studio",
            name: _localizedThemeName("amber-studio", "Amber Studio"),
            swatch: "#F59E0B",
            primary: "#F59E0B",
            secondary: "#FDE08D",
            highlight: "#FB7185",
            bg: "#0B0705",
            isLive: false
        },
        {
            index: 2,
            id: "emerald-prism",
            name: _localizedThemeName("emerald-prism", "Emerald Prism"),
            swatch: "#10B981",
            primary: "#10B981",
            secondary: "#38F2AF",
            highlight: "#FCD34D",
            bg: "#050C0A",
            isLive: false
        },
        {
            index: 3,
            id: "solar-velvet",
            name: _localizedThemeName("solar-velvet", "Solar Velvet"),
            swatch: "#F43F5E",
            primary: "#F43F5E",
            secondary: "#FB923C",
            highlight: "#FDE2E7",
            bg: "#0C060B",
            isLive: false
        },
        {
            index: 4,
            id: "omarchy-live",
            name: _localizedThemeName("omarchy-live", "Follow Omarchy System"),
            swatch: _livePrimary.toString(),
            primary: _livePrimary.toString(),
            secondary: _liveSecondary.toString(),
            highlight: _liveHighlight.toString(),
            bg: _liveBg.toString(),
            isLive: true
        }
    ]

    // --- Active Theme Identity ---
    readonly property string paletteId: (_activeMap && _activeMap.id)
                                        ? String(_activeMap.id)
                                        : palettes[_idx].id
    readonly property string themeId: paletteId
    readonly property string name: {
        var _langDep = root._lang
        if (_activeMap && _activeMap.id)
            return _localizedThemeName(String(_activeMap.id), _activeMap.name ? String(_activeMap.name) : String(_activeMap.id))
        return palettes[_idx].name
    }
    readonly property bool isOmarchyLive: paletteId === "omarchy-live"

    // --- Active Base Surface & Typography Tokens ---
    readonly property color bg: _mapColor("bg", _pick("#060914", "#0B0705", "#050C0A", "#0C060B", _liveBg))
    readonly property color surface: _mapColor("surface", _pick("#0F162B", "#18110D", "#0D1C17", "#1B1019", _liveSurface))
    readonly property color surfaceElevated: _mapColor("surfaceElevated", _pick("#172240", "#261B15", "#152C24", "#2A1926", _liveSurfaceElevated))
    readonly property color border: _mapColor("border", _pick("#2B3B66", "#443227", "#244B3F", "#4C2E45", _liveBorder))
    readonly property color fg: _mapColor("fg", _pick("#F0F6FF", "#FCF5EA", "#ECFDF6", "#FEF2F7", _liveFg))
    readonly property color _rawMuted: _mapColor("muted", _pick("#8496BD", "#A48E7D", "#7EA898", "#AD899E", _liveRawMuted))

    readonly property bool isDark: {
        if (_activeMap && _activeMap.isDark !== undefined)
            return Boolean(_activeMap.isDark)
        return _relativeLuminance(bg) < 0.24
    }

    // --- Active Luminous Jewel Accent Tokens ---
    readonly property color primary: _mapColor("primary", _pick("#38BDF8", "#F59E0B", "#10B981", "#F43F5E", _livePrimary))
    readonly property color secondary: _mapColor("secondary", _pick("#A78BFA", "#FDE08D", "#38F2AF", "#FB923C", _liveSecondary))
    readonly property color highlight: _mapColor("highlight", _pick("#5EEAD4", "#FB7185", "#FCD34D", "#FDE2E7", _liveHighlight))
    readonly property color primaryFg: _mapColor("onPrimary", _contrastOn(primary))

    // --- Independent 3-Stop Visualizer Gradient Tokens (read by all GPU shaders & 3D stage!) ---
    readonly property color vizLow: _mapColor("vizLow", primary)
    readonly property color vizMid: _mapColor("vizMid", secondary)
    readonly property color vizHigh: _mapColor("vizHigh", highlight)

    // --- Active Semantic Status Tokens ---
    readonly property color ok: _mapColor("ok", _pick("#34D399", "#4ADE80", "#34D399", "#34D399", _liveOk))
    readonly property color warn: _mapColor("warn", _pick("#FBBF24", "#FCD34D", "#FBBF24", "#FBBF24", _liveWarn))
    readonly property color danger: _mapColor("danger", _pick("#FB7185", "#FB7185", "#FB7185", "#FF6B81", _liveDanger))

    // --- Material-Aware Optical Depth Tokens (5 Surface Materials × Dark/Light Polarity) ---
    readonly property real _sheenScale: materialPreset === 1 ? 0.22
                                      : materialPreset === 2 ? 0.45
                                      : materialPreset === 3 ? 1.35
                                      : materialPreset === 4 ? 0.55
                                      : 1.0

    readonly property real _effectiveGlassAlpha: {
        if (materialPreset === 1) return _clamp(glassOpacity + 0.14, 0.80, 0.98) // Obsidian Matte
        if (materialPreset === 2) return _clamp(glassOpacity + 0.16, 0.86, 0.99) // OLED Pure Black
        if (materialPreset === 4) return _clamp(glassOpacity + 0.10, 0.72, 0.96) // Soft Studio
        return glassOpacity
    }

    readonly property color glassTop: isDark
                                      ? Qt.rgba(1.0, 1.0, 1.0, _clamp(0.13 * _sheenScale, 0.02, 0.28))
                                      : Qt.rgba(1.0, 1.0, 1.0, _clamp(0.72 * _sheenScale, 0.20, 0.92))
    readonly property color glassBottom: isDark
                                         ? Qt.rgba(0.0, 0.0, 0.0, 0.45)
                                         : Qt.rgba(0.0, 0.0, 0.0, 0.10)
    readonly property color glassSheen: isDark
                                        ? Qt.rgba(1.0, 1.0, 1.0, _clamp(0.055 * _sheenScale, 0.0, 0.12))
                                        : Qt.rgba(1.0, 1.0, 1.0, _clamp(0.36 * _sheenScale, 0.08, 0.55))

    readonly property color panelFill: {
        if (isDark) {
            var accentMix = materialPreset === 2 ? 0.008 : (materialPreset === 3 ? 0.036 : 0.024)
            var lift = materialPreset === 2 ? 0.0 : (materialPreset === 3 ? 0.028 : 0.014)
            return _smokedPanel(surface, surfaceElevated, primary,
                                materialPreset === 4 ? 0.68 : 0.48, accentMix, lift, _effectiveGlassAlpha)
        }
        return _frostedLightPanel(surface, surfaceElevated, primary, 0.42, 0.022,
                                  _clamp(_effectiveGlassAlpha + 0.08, 0.62, 0.98))
    }

    readonly property color panelElevated: {
        if (isDark) {
            var lift = materialPreset === 2 ? 0.015 : (materialPreset === 3 ? 0.042 : 0.026)
            return _smokedPanel(surface, surfaceElevated, primary, 0.84, 0.042, lift,
                                _clamp(_effectiveGlassAlpha + 0.08, 0.48, 0.98))
        }
        return _frostedLightPanel(surfaceElevated, Qt.color("#FFFFFF"), primary, 0.34, 0.026,
                                  _clamp(_effectiveGlassAlpha + 0.14, 0.72, 0.99))
    }

    readonly property color panelWell: {
        if (isDark) {
            if (materialPreset === 2)
                return Qt.rgba(0.0, 0.0, 0.0, _clamp(_effectiveGlassAlpha + 0.06, 0.82, 0.99))
            return _recessedDarkWell(bg, primary, _clamp(_effectiveGlassAlpha + 0.10, 0.54, 0.96))
        }
        return _recessedLightWell(bg, border, primary, _clamp(_effectiveGlassAlpha + 0.10, 0.68, 0.97))
    }

    // Dedicated deep acoustic chamber backing for GPU visualizers (keeps dark jewel radiance crisp
    // on Dark themes and tasteful rich frosted depth on Light themes without washing out shaders).
    readonly property color vizWell: isDark
                                     ? panelWell
                                     : _recessedLightWell(bg, border, primary, 0.94)

    readonly property color _panelComposite: _compositeOver(panelFill, bg)

    // Contrast-guarded typography tokens (WCAG AA+ on BOTH dark & light themes).
    readonly property color muted: _liftContrastToward(_rawMuted, fg, _panelComposite, isDark ? 4.8 : 4.6, 0.0)
    readonly property color textSecondary: _liftContrastToward(_rawMuted, fg, _panelComposite, isDark ? 7.4 : 6.8, 0.42)

    readonly property color accentWash: Qt.rgba(primary.r, primary.g, primary.b, isDark ? 0.14 : 0.13)
    readonly property color accentWashStrong: Qt.rgba(primary.r, primary.g, primary.b, isDark ? 0.24 : 0.20)
    readonly property color accentRim: Qt.rgba(primary.r, primary.g, primary.b,
                                               _clamp((isDark ? 0.55 : 0.62) * (0.35 + 0.65 * borderStrength), 0.12, 0.96))

    // --- Backwards-Compatible Derived Surface & Atmospheric Helpers ---
    readonly property color borderSubtle: isDark
                                          ? Qt.rgba(
                                                _clamp(border.r * 0.76 + 0.24, 0.0, 1.0),
                                                _clamp(border.g * 0.76 + 0.24, 0.0, 1.0),
                                                _clamp(border.b * 0.76 + 0.24, 0.0, 1.0),
                                                _clamp(0.36 * borderStrength, 0.0, 0.90))
                                          : Qt.rgba(
                                                _clamp(border.r * 0.70, 0.0, 1.0),
                                                _clamp(border.g * 0.70, 0.0, 1.0),
                                                _clamp(border.b * 0.70, 0.0, 1.0),
                                                _clamp(0.46 * borderStrength, 0.0, 0.92))

    readonly property color surfaceGlass: panelFill
    readonly property color surfaceElevatedGlass: panelElevated
    readonly property color grid: Qt.rgba(fg.r, fg.g, fg.b, isDark ? 0.075 : 0.11)

    readonly property color primaryGlow: Qt.rgba(primary.r, primary.g, primary.b, _clamp(0.26 * glowIntensity, 0.0, 0.48))
    readonly property color secondaryGlow: Qt.rgba(secondary.r, secondary.g, secondary.b, _clamp(0.22 * glowIntensity, 0.0, 0.44))
    readonly property color highlightGlow: Qt.rgba(highlight.r, highlight.g, highlight.b, _clamp(0.22 * glowIntensity, 0.0, 0.44))

    // --- Sync legacy paletteIndex smoothly when ThemeCatalog changes ---
    property Connections _catalogConn: Connections {
        target: root.catalogSource
        function onStyleChanged() { root._syncPaletteIndexFromCatalog() }
        function onActiveThemeChanged() { root._syncPaletteIndexFromCatalog() }
    }

    Component.onCompleted: _syncPaletteIndexFromCatalog()

    function _syncPaletteIndexFromCatalog() {
        if (!catalogSource)
            return
        var id = String(catalogSource.selectedThemeId)
        for (var i = 0; i < _featuredIds.length; ++i) {
            if (_featuredIds[i] === id) {
                if (paletteIndex !== i)
                    paletteIndex = i
                return
            }
        }
    }

    // --- Navigation Helpers ---
    function cycle() {
        if (catalogSource && typeof catalogSource.cycleFeaturedTheme === "function") {
            catalogSource.cycleFeaturedTheme()
            return
        }
        paletteIndex = (_idx + 1) % paletteCount
    }

    function next() { cycle() }

    function previous() {
        select((_idx + paletteCount - 1) % paletteCount)
    }

    function select(idx) {
        if (idx === undefined || idx === null || isNaN(idx))
            return
        var clamped = ((Math.floor(idx) % paletteCount) + paletteCount) % paletteCount
        paletteIndex = clamped
        if (catalogSource && typeof catalogSource.selectTheme === "function")
            catalogSource.selectTheme(_featuredIds[clamped])
    }

    function selectById(id) {
        if (!id)
            return false
        var key = String(id)
        if (catalogSource && typeof catalogSource.selectTheme === "function") {
            if (catalogSource.selectTheme(key))
                return true
        }
        for (var i = 0; i < palettes.length; ++i) {
            if (palettes[i].id === key) {
                paletteIndex = i
                return true
            }
        }
        return false
    }

    // --- Localized Display Names for Featured Studio Themes ---
    function _localizedThemeName(id, fallbackName) {
        switch (id) {
        case "omarchy-live": return qsTr("Follow Omarchy System")
        case "obsidian-aurora": return qsTr("Obsidian Aurora")
        case "amber-studio": return qsTr("Amber Studio")
        case "emerald-prism": return qsTr("Emerald Prism")
        case "solar-velvet": return qsTr("Solar Velvet")
        case "cobalt-master": return qsTr("Cobalt Master")
        case "crimson-tube": return qsTr("Crimson Tube")
        case "ultraviolet-synth": return qsTr("Ultraviolet Synth")
        case "monochrome-oled": return qsTr("Monochrome OLED")
        case "arctic-studio": return qsTr("Arctic Studio")
        case "warm-paper": return qsTr("Warm Paper")
        default: return fallbackName
        }
    }

    // --- Color Science & Optical Depth Helpers ---
    function _mapColor(key, fallbackColor) {
        if (_activeMap && _activeMap[key] !== undefined && String(_activeMap[key]).length > 0)
            return Qt.color(String(_activeMap[key]))
        return Qt.color(fallbackColor)
    }

    function _pick(c0, c1, c2, c3, c4) {
        switch (_idx) {
        case 1: return c1
        case 2: return c2
        case 3: return c3
        case 4: return c4
        default: return c0
        }
    }

    function _clamp(v, lo, hi) { return Math.max(lo, Math.min(hi, v)) }

    function _mixColor(a, b, t) {
        var u = 1.0 - t
        return Qt.rgba(
            _clamp(a.r * u + b.r * t, 0.0, 1.0),
            _clamp(a.g * u + b.g * t, 0.0, 1.0),
            _clamp(a.b * u + b.b * t, 0.0, 1.0),
            1.0
        )
    }

    function _compositeOver(top, bottom) {
        var a = _clamp(top.a, 0.0, 1.0)
        var inv = 1.0 - a
        return Qt.rgba(
            _clamp(top.r * a + bottom.r * inv, 0.0, 1.0),
            _clamp(top.g * a + bottom.g * inv, 0.0, 1.0),
            _clamp(top.b * a + bottom.b * inv, 0.0, 1.0),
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
        return (Math.max(l1, l2) + 0.05) / (Math.min(l1, l2) + 0.05)
    }

    function _liftContrastToward(baseColor, targetFg, againstSurface, minRatio, minMix) {
        var start = _mixColor(baseColor, targetFg, minMix)
        if (_contrastRatio(start, againstSurface) >= minRatio)
            return start
        var lo = minMix
        var hi = 0.90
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

    function _smokedPanel(surf, elev, accent, elevMix, accentMix, neutralLift, alpha) {
        var base = _mixColor(surf, elev, elevMix)
        var darkSurface = _relativeLuminance(base) < 0.14
        var lift = darkSurface ? neutralLift : 0.0
        return Qt.rgba(
            _clamp(base.r * (1.0 - accentMix) + accent.r * accentMix + lift, 0.0, 1.0),
            _clamp(base.g * (1.0 - accentMix) + accent.g * accentMix + lift, 0.0, 1.0),
            _clamp(base.b * (1.0 - accentMix) + accent.b * accentMix + lift, 0.0, 1.0),
            alpha
        )
    }

    function _frostedLightPanel(surf, elev, accent, elevMix, accentMix, alpha) {
        var base = _mixColor(surf, elev, elevMix)
        return Qt.rgba(
            _clamp(base.r * (1.0 - accentMix) + accent.r * accentMix, 0.0, 1.0),
            _clamp(base.g * (1.0 - accentMix) + accent.g * accentMix, 0.0, 1.0),
            _clamp(base.b * (1.0 - accentMix) + accent.b * accentMix, 0.0, 1.0),
            alpha
        )
    }

    function _recessedDarkWell(bgColor, accent, alpha) {
        return Qt.rgba(
            _clamp(bgColor.r * 0.62 + accent.r * 0.014, 0.0, 1.0),
            _clamp(bgColor.g * 0.62 + accent.g * 0.014, 0.0, 1.0),
            _clamp(bgColor.b * 0.62 + accent.b * 0.014, 0.0, 1.0),
            alpha
        )
    }

    function _recessedLightWell(bgColor, borderColor, accent, alpha) {
        var base = _mixColor(bgColor, borderColor, 0.20)
        return Qt.rgba(
            _clamp(base.r * 0.98 + accent.r * 0.02, 0.0, 1.0),
            _clamp(base.g * 0.98 + accent.g * 0.02, 0.0, 1.0),
            _clamp(base.b * 0.98 + accent.b * 0.02, 0.0, 1.0),
            alpha
        )
    }

    function _rgbToHsl(c) {
        var r = c.r, g = c.g, b = c.b
        var mx = Math.max(r, g, b), mn = Math.min(r, g, b)
        var l = (mx + mn) * 0.5, d = mx - mn
        if (d < 1e-5)
            return { h: 0.0, s: 0.0, l: l }
        var s = l > 0.5 ? d / (2.0 - mx - mn) : d / (mx + mn)
        var h = 0.0
        if (mx === r) h = (g - b) / d + (g < b ? 6.0 : 0.0)
        else if (mx === g) h = (b - r) / d + 2.0
        else h = (r - g) / d + 4.0
        return { h: (h / 6.0) * 360.0, s: s, l: l }
    }

    function _deriveSecondary(accentColor) {
        var hsl = _rgbToHsl(accentColor)
        if (hsl.s < 0.08) return Qt.color("#7DD3FC")
        var deg = hsl.h
        var shift = (deg < 32.0) ? 24.0 : ((deg > 120.0) ? 36.0 : 48.0)
        var secDeg = (deg + shift) % 360.0
        if (secDeg >= 58.0 && secDeg <= 112.0)
            secDeg = (deg - 32.0 + 360.0) % 360.0
        return Qt.hsla(secDeg / 360.0, _clamp(hsl.s * 1.18, 0.70, 0.92), _clamp(hsl.l + 0.17, 0.66, 0.76), 1.0)
    }

    function _deriveHighlight(accentColor) {
        var hsl = _rgbToHsl(accentColor)
        if (hsl.s < 0.08) return Qt.color("#E2E8F0")
        var deg = hsl.h
        var hiDeg = (deg + 162.0) % 360.0
        if (hiDeg >= 62.0 && hiDeg <= 108.0)
            hiDeg = (deg > 240.0) ? 46.0 : 172.0
        return Qt.hsla(hiDeg / 360.0, _clamp(hsl.s * 1.15, 0.74, 0.90), _clamp(hsl.l + 0.24, 0.75, 0.84), 1.0)
    }

    function _contrastOn(c) {
        return _relativeLuminance(c) > 0.179 ? Qt.color("#0C0A09") : Qt.color("#FAF8F5")
    }
}
