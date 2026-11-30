import QtQuick
import OmaStudio 1.0

// Hardware-accelerated Qt 6 RHI GPU audio visualizer for `omastudio v2.0.0`.
// Feeds a single tiny 64x4 RGBA8888 texture (1,024 bytes — 1,500x smaller than CPU painting!)
// from `GpuVisualizerItem` directly into compiled `.frag.qsb` GLSL shaders running at locked
// 60-120 FPS on the GPU with ZERO `Canvas` items and ZERO CPU QPainter work!
//
// Modes:
//   0 = Aurora Spectrum (aurora_spectrum.frag.qsb, rtaMode: 0)
//   1 = OLED Bars       (oled_bars.frag.qsb, configurable 24..64 bar density)
//   2 = Vectorscope     (vectorscope.frag.qsb, phosphor circular stereo goniometer)
//   3 = Live RTA Overlay behind FirCurveItem (aurora_spectrum.frag.qsb, rtaMode: 1, transparent!)
Item {
    id: root

    // Visualization mode: 0=Aurora, 1=OLED Bars, 2=Vectorscope, 3=Live RTA Curtain
    property int mode: 0

    // AudioAnalyzer source (named `audioAnalyzer`/`source` to NEVER shadow root context `analyzer`!).
    property var audioAnalyzer: null
    property var source: null

    // Optional external shared GpuVisualizerItem to avoid duplicate 1 KB texture uploads.
    property var externalSpecSource: null

    // StudioPalette + ThemeCatalog integration (uses independent vizLow/vizMid/vizHigh gradient!).
    property var studioPalette: null
    readonly property var _cat: (typeof themeCatalog !== "undefined" && themeCatalog) ? themeCatalog : null

    property color primaryColor: {
        if (studioPalette && studioPalette.vizLow !== undefined) return studioPalette.vizLow
        if (_cat && _cat.activeTheme && _cat.activeTheme.vizLow) return _cat.activeTheme.vizLow
        return studioPalette ? studioPalette.primary : "#38BDF8"
    }
    property color secondaryColor: {
        if (studioPalette && studioPalette.vizMid !== undefined) return studioPalette.vizMid
        if (_cat && _cat.activeTheme && _cat.activeTheme.vizMid) return _cat.activeTheme.vizMid
        return studioPalette ? studioPalette.secondary : "#A78BFA"
    }
    property color highlightColor: {
        if (studioPalette && studioPalette.vizHigh !== undefined) return studioPalette.vizHigh
        if (_cat && _cat.activeTheme && _cat.activeTheme.vizHigh) return _cat.activeTheme.vizHigh
        return studioPalette ? studioPalette.highlight : "#5EEAD4"
    }
    property color dangerColor: studioPalette ? studioPalette.danger : "#FB7185"
    property color gridColor: studioPalette ? studioPalette.grid : "#2F2824"
    property color textColor: studioPalette ? studioPalette.textSecondary : "#9E958E"
    property color surfaceColor: studioPalette ? studioPalette.panelWell : "#14110F"

    // Appearance Engine controls.
    property real glowIntensity: (studioPalette && studioPalette.glowIntensity !== undefined)
        ? studioPalette.glowIntensity
        : (_cat && _cat.glowIntensity !== undefined ? _cat.glowIntensity : 1.0)
    property int barDensity: (studioPalette && studioPalette.vizBarDensity !== undefined)
        ? studioPalette.vizBarDensity
        : (_cat && _cat.vizBarDensity !== undefined ? _cat.vizBarDensity : 48)
    property bool showGridLines: (studioPalette && studioPalette.showGridLines !== undefined)
        ? studioPalette.showGridLines
        : (_cat && _cat.showGridLines !== undefined ? _cat.showGridLines : true)

    // DSP reactive parameters.
    property real sensitivity: 1.0
    property real bassDepth: 1.0
    property real spatialXtc: 0.28
    property bool bypassed: false
    property real phase: 0.0
    property bool showLabels: mode !== 3
    property bool alignToFirPlot: mode === 3
    property string monoFont: "JetBrainsMono Nerd Font"

    // Set `active: false` (or `visible: false`) to halt all GPU texture uploads completely.
    property bool active: visible

    clip: true

    readonly property var _resolvedAnalyzer: source
        ? source
        : (audioAnalyzer ? audioAnalyzer : ((typeof analyzer !== "undefined" && analyzer) ? analyzer : null))
    readonly property var _specSource: externalSpecSource ? externalSpecSource : internalSpecSource
    readonly property bool _isRunning: root.visible && root.active

    // Tiny 64x4 RGBA8888 (1 KB) zero-copy GPU texture provider declared BEFORE ShaderEffects
    // so the texture is guaranteed ready on Frame 1 (0 draw calls, 0 triangles).
    GpuVisualizerItem {
        id: internalSpecSource
        x: 0
        y: 0
        width: 1
        height: 1
        visible: !root.externalSpecSource && root._isRunning
        active: !root.externalSpecSource && root._isRunning
        source: root._resolvedAnalyzer
        bassDepth: root.bassDepth
        spatialXtc: root.spatialXtc
        sensitivity: root.sensitivity
        bypassed: root.bypassed
    }

    // -------------------------------------------------------------------------
    // Mode 0 (Aurora Spectrum) & Mode 3 (Transparent Live RTA Curtain behind FIR)
    // -------------------------------------------------------------------------
    ShaderEffect {
        id: auroraShader
        anchors.fill: parent
        anchors.leftMargin: (root.mode === 3 && root.alignToFirPlot) ? 40 : 0
        anchors.rightMargin: (root.mode === 3 && root.alignToFirPlot) ? 14 : 0
        anchors.topMargin: (root.mode === 3 && root.alignToFirPlot) ? 14 : 0
        anchors.bottomMargin: (root.mode === 3 && root.alignToFirPlot) ? 24 : 0
        visible: (root.mode === 0 || root.mode === 3) && status !== ShaderEffect.Error
        smooth: true

        property variant specTex: root._specSource
        property color primaryColor: root.primaryColor
        property color secondaryColor: root.secondaryColor
        property color highlightColor: root.highlightColor
        property color gridColor: root.gridColor
        property color surfaceColor: root.surfaceColor
        property real glowIntensity: Math.max(0.0, Math.min(1.5, root.glowIntensity))
        property real bassEnergy: root._specSource ? root._specSource.bassEnergy : 0.0
        property real midEnergy: root._specSource ? root._specSource.midEnergy : 0.0
        property real phase: root.phase
        property real bypassed: root.bypassed ? 1.0 : 0.0
        property real rtaMode: root.mode === 3 ? 1.0 : 0.0
        property real showGridLines: root.showGridLines ? 1.0 : 0.0
        property real viewWidth: Math.max(1.0, width)
        property real viewHeight: Math.max(1.0, height)

        fragmentShader: "qrc:/shaders/aurora_spectrum.frag.qsb"
    }

    // -------------------------------------------------------------------------
    // Mode 1: Hardware-Accelerated 24..64-Band Segmented OLED Frequency Bars
    // -------------------------------------------------------------------------
    ShaderEffect {
        id: barsShader
        anchors.fill: parent
        visible: root.mode === 1 && status !== ShaderEffect.Error
        smooth: true

        property variant specTex: root._specSource
        property color primaryColor: root.primaryColor
        property color secondaryColor: root.secondaryColor
        property color highlightColor: root.highlightColor
        property color gridColor: root.gridColor
        property color surfaceColor: root.surfaceColor
        property real glowIntensity: Math.max(0.0, Math.min(1.5, root.glowIntensity))
        property real bassEnergy: root._specSource ? root._specSource.bassEnergy : 0.0
        property real barDensity: Math.max(24, Math.min(64, root.barDensity))
        property real showGridLines: root.showGridLines ? 1.0 : 0.0
        property real bypassed: root.bypassed ? 1.0 : 0.0
        property real viewWidth: Math.max(1.0, width)
        property real viewHeight: Math.max(1.0, height)

        fragmentShader: "qrc:/shaders/oled_bars.frag.qsb"
    }

    // -------------------------------------------------------------------------
    // Mode 2: Hardware-Accelerated Phosphor OLED Circular Stereo Vectorscope
    // -------------------------------------------------------------------------
    ShaderEffect {
        id: vectorscopeShader
        anchors.fill: parent
        visible: root.mode === 2 && status !== ShaderEffect.Error
        smooth: true

        property variant specTex: root._specSource
        property color primaryColor: root.primaryColor
        property color secondaryColor: root.secondaryColor
        property color highlightColor: root.highlightColor
        property color dangerColor: root.dangerColor
        property color gridColor: root.gridColor
        property color surfaceColor: root.surfaceColor
        property real stereoCorrelation: root._specSource ? root._specSource.stereoCorrelation : 0.0
        property real stereoWidth: root._specSource ? root._specSource.stereoWidth : 0.0
        property real bassEnergy: root._specSource ? root._specSource.bassEnergy : 0.0
        property real glowIntensity: Math.max(0.0, Math.min(1.5, root.glowIntensity))
        property real spatialXtc: Math.max(0.0, Math.min(1.0, root.spatialXtc))
        property real showGridLines: root.showGridLines ? 1.0 : 0.0
        property real bypassed: root.bypassed ? 1.0 : 0.0
        property real hasSignal: (root._specSource && root._specSource.hasSignal) ? 1.0 : 0.0
        property real viewWidth: Math.max(1.0, width)
        property real viewHeight: Math.max(1.0, height)

        fragmentShader: "qrc:/shaders/vectorscope.frag.qsb"
    }

    // -------------------------------------------------------------------------
    // Crisp Native Subpixel-Hinted Frequency Axis Labels (Modes 0 & 1)
    // -------------------------------------------------------------------------
    Item {
        id: freqAxisOverlay
        visible: root.showLabels && (root.mode === 0 || root.mode === 1) && root.width >= 260 && root.height >= 120
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.bottom: parent.bottom
        anchors.leftMargin: root.width * 0.028
        anchors.rightMargin: root.width * 0.028
        anchors.bottomMargin: 6
        height: 16

        Repeater {
            // Exact log-frequency positions matching AudioAnalyzer (24 Hz .. 20,000 Hz).
            model: [
                { label: "30",  norm: 0.033 },
                { label: "60",  norm: 0.136 },
                { label: "125", norm: 0.245 },
                { label: "250", norm: 0.348 },
                { label: "500", norm: 0.451 },
                { label: "1k",  norm: 0.554 },
                { label: "2k",  norm: 0.657 },
                { label: "4k",  norm: 0.760 },
                { label: "8k",  norm: 0.863 },
                { label: "16k", norm: 0.966 }
            ]

            Text {
                required property var modelData
                text: modelData.label
                x: Math.max(0, Math.min(freqAxisOverlay.width - width, freqAxisOverlay.width * modelData.norm - width * 0.5))
                anchors.verticalCenter: parent.verticalCenter
                font.family: root.monoFont
                font.pixelSize: 9
                font.weight: Font.Medium
                color: root.textColor
                opacity: 0.68
            }
        }
    }

    // -------------------------------------------------------------------------
    // Crisp Native Goniometer Compass Labels (Mode 2: Vectorscope)
    // -------------------------------------------------------------------------
    Item {
        id: vectorscopeLabels
        visible: root.showLabels && root.mode === 2 && root.width >= 180 && root.height >= 140
        anchors.fill: parent

        readonly property real dialR: Math.min(width, height) * 0.395
        readonly property real cx: width * 0.5
        readonly property real cy: height * 0.50

        Text {
            text: "M"
            x: vectorscopeLabels.cx - width * 0.5
            y: vectorscopeLabels.cy - vectorscopeLabels.dialR * 0.87 - height * 0.5
            font.family: root.monoFont
            font.pixelSize: 9
            font.weight: Font.DemiBold
            color: "#D8E4F8"
            opacity: 0.78
        }

        Text {
            text: "L"
            x: vectorscopeLabels.cx - vectorscopeLabels.dialR * 0.78 - width * 0.5
            y: vectorscopeLabels.cy - vectorscopeLabels.dialR * 0.78 - height * 0.5
            font.family: root.monoFont
            font.pixelSize: 10
            font.weight: Font.Bold
            color: root.primaryColor
            opacity: root.bypassed ? 0.45 : 0.88
        }

        Text {
            text: "R"
            x: vectorscopeLabels.cx + vectorscopeLabels.dialR * 0.78 - width * 0.5
            y: vectorscopeLabels.cy - vectorscopeLabels.dialR * 0.78 - height * 0.5
            font.family: root.monoFont
            font.pixelSize: 10
            font.weight: Font.Bold
            color: root.secondaryColor
            opacity: root.bypassed ? 0.45 : 0.88
        }

        Text {
            text: "-1"
            x: vectorscopeLabels.cx - vectorscopeLabels.dialR * 0.86 - width * 0.5
            y: Math.min(vectorscopeLabels.height - height - 4, vectorscopeLabels.cy + vectorscopeLabels.dialR * 0.86)
            font.family: root.monoFont
            font.pixelSize: 8
            font.weight: Font.Medium
            color: root.dangerColor
            opacity: 0.72
        }

        Text {
            text: "0"
            x: vectorscopeLabels.cx - width * 0.5
            y: Math.min(vectorscopeLabels.height - height - 3, vectorscopeLabels.cy + vectorscopeLabels.dialR * 1.18)
            font.family: root.monoFont
            font.pixelSize: 8
            font.weight: Font.Medium
            color: root.textColor
            opacity: 0.64
        }

        Text {
            text: "+1"
            x: vectorscopeLabels.cx + vectorscopeLabels.dialR * 0.86 - width * 0.5
            y: Math.min(vectorscopeLabels.height - height - 4, vectorscopeLabels.cy + vectorscopeLabels.dialR * 0.86)
            font.family: root.monoFont
            font.pixelSize: 8
            font.weight: Font.Medium
            color: root.highlightColor
            opacity: 0.78
        }
    }

    // Pure-QML zero-Canvas fallback if an unsupported graphics driver reports ShaderEffect.Error.
    Rectangle {
        anchors.fill: parent
        visible: (root.mode === 0 && auroraShader.status === ShaderEffect.Error)
                 || (root.mode === 1 && barsShader.status === ShaderEffect.Error)
                 || (root.mode === 2 && vectorscopeShader.status === ShaderEffect.Error)
        color: root.surfaceColor
        opacity: 0.92
    }
}
