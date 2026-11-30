import QtQuick

// Hardware-accelerated Qt 6 RHI GLSL atmospheric studio backdrop for `omastudio v2.0.0`.
// Zero `Canvas`, zero `QtQuick.Shapes` — single full-window GPU `ShaderEffect` running in
// <0.05 ms with 4 distinct studio backdrops driven live by the In-App Appearance Engine:
//   0 = Aurora Shader    (Volumetric Gaussian jewel pools + micro-dot acoustic lattice)
//   1 = Studio Spotlight (Architectural mastering-room overhead key beams)
//   2 = Tech Grid        (Precision engineering coordinate matrix + subtle acoustic radar pulse)
//   3 = Pure Solid       (Ultra-clean OLED / matte minimalist canvas)
Item {
    id: root

    // Pass a StudioPalette instance via `studioPalette`, or override individual tokens directly.
    // (Named `studioPalette` intentionally to avoid shadowing Qt 6's built-in Item.palette.)
    property var studioPalette: null
    readonly property var _cat: (typeof themeCatalog !== "undefined" && themeCatalog) ? themeCatalog : null

    property color bgColor: studioPalette ? studioPalette.bg : "#0d0b0a"
    property color primaryColor: studioPalette ? studioPalette.primary : "#c96734"
    property color secondaryColor: studioPalette ? studioPalette.secondary : "#F2C166"
    property color highlightColor: studioPalette ? studioPalette.highlight : "#7CEAEF"
    property color gridColor: studioPalette ? studioPalette.fg : "#E9EBD7"

    // Live audio energy inputs (0.0..1.0).
    property real bassEnergy: 0.0
    property real midEnergy: 0.0
    property real trebleEnergy: midEnergy * 0.75

    // Appearance Engine controls (auto-bind to studioPalette / themeCatalog with clean defaults).
    property int backdropMode: (studioPalette && studioPalette.backdropMode !== undefined)
        ? studioPalette.backdropMode
        : (_cat && _cat.backdropMode !== undefined ? _cat.backdropMode : 0)
    property real ambientSpeed: (studioPalette && studioPalette.ambientSpeed !== undefined)
        ? studioPalette.ambientSpeed
        : (_cat && _cat.ambientSpeed !== undefined ? _cat.ambientSpeed : 1.0)
    property real backdropIntensity: (studioPalette && studioPalette.backdropIntensity !== undefined)
        ? studioPalette.backdropIntensity
        : (_cat && _cat.backdropIntensity !== undefined ? _cat.backdropIntensity : 1.0)
    property real glowIntensity: (studioPalette && studioPalette.glowIntensity !== undefined)
        ? studioPalette.glowIntensity
        : (_cat && _cat.glowIntensity !== undefined ? _cat.glowIntensity : 1.0)

    property bool effectsEnabled: true
    property bool bypassed: false

    // Deterministic phase (0..1) for QA renders; set `animate: false` to freeze motion cleanly.
    property real phase: 0.0
    property bool animate: true

    enabled: false
    clip: true

    property real _autoPhase: 0.0
    NumberAnimation on _autoPhase {
        from: 0.0
        to: 1.0
        duration: Math.round(18000 / Math.max(0.25, Math.min(2.0, root.ambientSpeed)))
        loops: Animation.Infinite
        running: root.animate
                 && root.visible
                 && root.effectsEnabled
                 && root.ambientSpeed > 0.01
                 && root.backdropMode < 3
                 && Qt.application.state === Qt.ApplicationActive
    }

    readonly property real _effectivePhase: root.animate ? ((root.phase + root._autoPhase) % 1.0) : root.phase

    // Single-pass <0.05 ms GPU fragment shader backdrop.
    ShaderEffect {
        id: backdropShader
        anchors.fill: parent
        visible: status !== ShaderEffect.Error

        property color bgColor: root.bgColor
        property color primaryColor: root.primaryColor
        property color secondaryColor: root.secondaryColor
        property color highlightColor: root.highlightColor
        property color gridColor: root.gridColor
        property real bassEnergy: Math.max(0.0, Math.min(1.0, root.bassEnergy))
        property real midEnergy: Math.max(0.0, Math.min(1.0, root.midEnergy))
        property real trebleEnergy: Math.max(0.0, Math.min(1.0, root.trebleEnergy))
        property real glowIntensity: Math.max(0.0, Math.min(1.5, root.glowIntensity))
        property real backdropIntensity: Math.max(0.0, Math.min(1.5, root.backdropIntensity))
        property real ambientSpeed: Math.max(0.0, Math.min(2.0, root.ambientSpeed))
        property real phase: root._effectivePhase
        property real effectsEnabled: root.effectsEnabled ? 1.0 : 0.0
        property real bypassed: root.bypassed ? 1.0 : 0.0
        property real backdropMode: Math.max(0, Math.min(3, root.backdropMode))
        property real viewWidth: Math.max(1.0, width)
        property real viewHeight: Math.max(1.0, height)

        fragmentShader: "qrc:/shaders/ambient_backdrop.frag.qsb"
    }

    // Pure-QML zero-Canvas fallback if a driver ever fails to compile ShaderEffect.
    Rectangle {
        anchors.fill: parent
        visible: backdropShader.status === ShaderEffect.Error
        gradient: Gradient {
            GradientStop { position: 0.00; color: Qt.lighter(root.bgColor, 1.15) }
            GradientStop { position: 0.45; color: root.bgColor }
            GradientStop { position: 1.00; color: Qt.darker(root.bgColor, 1.22) }
        }
    }
}
