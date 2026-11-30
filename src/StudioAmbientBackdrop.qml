import QtQuick
import QtQuick.Shapes

// Ultra-smooth GPU-accelerated atmospheric dual-bloom studio lighting field for `omastudio`.
// Renders deeply feathered Gaussian-falloff radial jewel pools (`primary`, `secondary`, and
// subtle `highlight` crest) behind the hero visualizer, active profile strip, and mastering
// console so smoked liquid-glass panels catch rich luminous depth while preserving razor-sharp
// WCAG AA+ typography legibility. Gently breathes with live `bassEnergy` & `midEnergy`.
// Zero per-frame Canvas work; never intercepts pointer or keyboard input.
Item {
    id: root

    // Pass a StudioPalette instance via `studioPalette`, or override individual colors directly.
    // (Named `studioPalette` rather than `palette` to avoid shadowing Qt 6's built-in Item.palette.)
    property var studioPalette: null
    property color bgColor: studioPalette ? studioPalette.bg : "#0d0b0a"
    property color primaryColor: studioPalette ? studioPalette.primary : "#c96734"
    property color secondaryColor: studioPalette ? studioPalette.secondary : "#F2C166"
    property color highlightColor: studioPalette ? studioPalette.highlight : "#7CEAEF"
    property color gridColor: studioPalette ? studioPalette.fg : "#E9EBD7"

    // Live audio energy inputs (0.0..1.0), typically bound to `analyzer.bassEnergy` / `midEnergy`.
    property real bassEnergy: 0.0
    property real midEnergy: 0.0
    property real trebleEnergy: midEnergy * 0.75

    // Toggle ambient studio lighting; `bypassed` dims the luminous field gracefully on A/B bypass.
    property bool effectsEnabled: true
    property bool bypassed: false

    // Optional deterministic phase (0.0..1.0) for gentle spatial drift or reproducible QA renders.
    property real phase: 0.0

    enabled: false
    clip: true

    readonly property real _bass: Math.max(0.0, Math.min(1.0, bassEnergy))
    readonly property real _mid: Math.max(0.0, Math.min(1.0, midEnergy))
    readonly property real _treble: Math.max(0.0, Math.min(1.0, trebleEnergy))

    // Tuned specifically for translucent smoked-glass (`panelFill` ~72% alpha) so pools glow
    // with lush museum depth behind panels while keeping foreground contrast > 10:1.
    readonly property real _primaryOpacity: !effectsEnabled ? 0.0
        : (bypassed ? 0.08 : Math.min(0.38, Math.max(0.22, 0.24 + _bass * 0.14)))
    readonly property real _secondaryOpacity: !effectsEnabled ? 0.0
        : (bypassed ? 0.06 : Math.min(0.34, Math.max(0.18, 0.20 + _mid * 0.13)))
    readonly property real _crestOpacity: !effectsEnabled ? 0.0
        : (bypassed ? 0.03 : Math.min(0.19, 0.11 + _treble * 0.08))
    readonly property real _floorOpacity: !effectsEnabled ? 0.0
        : (bypassed ? 0.02 : Math.min(0.15, 0.08 + (_bass * 0.5 + _mid * 0.5) * 0.07))

    readonly property real _driftX: Math.sin(phase * Math.PI * 2.0) * 22.0
    readonly property real _driftY: Math.cos(phase * Math.PI * 2.0) * 14.0

    // Layer 0: Deep atmospheric obsidian studio canvas with delicate tonal zenith lift.
    Rectangle {
        anchors.fill: parent
        gradient: Gradient {
            GradientStop {
                position: 0.00
                color: Qt.rgba(
                    Math.min(1.0, root.bgColor.r * 1.24 + root.primaryColor.r * 0.022),
                    Math.min(1.0, root.bgColor.g * 1.24 + root.primaryColor.g * 0.022),
                    Math.min(1.0, root.bgColor.b * 1.24 + root.primaryColor.b * 0.022),
                    1.0
                )
            }
            GradientStop { position: 0.38; color: root.bgColor }
            GradientStop { position: 0.78; color: Qt.darker(root.bgColor, 1.12) }
            GradientStop { position: 1.00; color: Qt.darker(root.bgColor, 1.28) }
        }
    }

    // Layer 1: Primary Hero Radial Light Pool (primary jewel tone, deeply feathered behind
    // the hero visualizer chamber & active profile strip, breathing with live bassEnergy).
    Shape {
        id: primaryBloom
        readonly property real diameter: Math.max(root.width, root.height) * 0.98
        width: diameter
        height: diameter
        x: root.width * 0.27 - width * 0.5 + root._driftX
        y: root.height * 0.35 - height * 0.5 + root._driftY
        opacity: root._primaryOpacity
        visible: opacity > 0.002

        transform: Scale {
            origin.x: primaryBloom.width * 0.5
            origin.y: primaryBloom.height * 0.5
            xScale: 1.22 * (0.96 + root._bass * 0.14)
            yScale: 0.86 * (0.96 + root._bass * 0.12)

            Behavior on xScale { NumberAnimation { duration: 160; easing.type: Easing.OutCubic } }
            Behavior on yScale { NumberAnimation { duration: 160; easing.type: Easing.OutCubic } }
        }

        Behavior on opacity { NumberAnimation { duration: 190; easing.type: Easing.OutCubic } }

        ShapePath {
            strokeColor: "transparent"
            strokeWidth: 0
            fillGradient: RadialGradient {
                centerX: primaryBloom.width * 0.5
                centerY: primaryBloom.height * 0.5
                centerRadius: primaryBloom.width * 0.5
                focalX: primaryBloom.width * 0.5
                focalY: primaryBloom.height * 0.5

                GradientStop { position: 0.00; color: Qt.rgba(root.primaryColor.r, root.primaryColor.g, root.primaryColor.b, 1.00) }
                GradientStop { position: 0.16; color: Qt.rgba(root.primaryColor.r, root.primaryColor.g, root.primaryColor.b, 0.78) }
                GradientStop { position: 0.34; color: Qt.rgba(root.primaryColor.r, root.primaryColor.g, root.primaryColor.b, 0.48) }
                GradientStop { position: 0.52; color: Qt.rgba(root.primaryColor.r, root.primaryColor.g, root.primaryColor.b, 0.24) }
                GradientStop { position: 0.70; color: Qt.rgba(root.primaryColor.r, root.primaryColor.g, root.primaryColor.b, 0.09) }
                GradientStop { position: 0.86; color: Qt.rgba(root.primaryColor.r, root.primaryColor.g, root.primaryColor.b, 0.025) }
                GradientStop { position: 1.00; color: Qt.rgba(root.primaryColor.r, root.primaryColor.g, root.primaryColor.b, 0.00) }
            }

            startX: 0; startY: 0
            PathLine { x: primaryBloom.width; y: 0 }
            PathLine { x: primaryBloom.width; y: primaryBloom.height }
            PathLine { x: 0; y: primaryBloom.height }
            PathLine { x: 0; y: 0 }
        }
    }

    // Layer 2: Secondary Mastering Radial Light Pool (secondary jewel partner, balanced across
    // the right mastering rack & soundstage controls, breathing with live midEnergy).
    Shape {
        id: secondaryBloom
        readonly property real diameter: Math.max(root.width, root.height) * 0.90
        width: diameter
        height: diameter
        x: root.width * 0.78 - width * 0.5 - root._driftX * 0.82
        y: root.height * 0.62 - height * 0.5 - root._driftY * 0.82
        opacity: root._secondaryOpacity
        visible: opacity > 0.002

        transform: Scale {
            origin.x: secondaryBloom.width * 0.5
            origin.y: secondaryBloom.height * 0.5
            xScale: 1.15 * (0.96 + root._mid * 0.13)
            yScale: 0.90 * (0.96 + root._mid * 0.11)

            Behavior on xScale { NumberAnimation { duration: 170; easing.type: Easing.OutCubic } }
            Behavior on yScale { NumberAnimation { duration: 170; easing.type: Easing.OutCubic } }
        }

        Behavior on opacity { NumberAnimation { duration: 190; easing.type: Easing.OutCubic } }

        ShapePath {
            strokeColor: "transparent"
            strokeWidth: 0
            fillGradient: RadialGradient {
                centerX: secondaryBloom.width * 0.5
                centerY: secondaryBloom.height * 0.5
                centerRadius: secondaryBloom.width * 0.5
                focalX: secondaryBloom.width * 0.5
                focalY: secondaryBloom.height * 0.5

                GradientStop { position: 0.00; color: Qt.rgba(root.secondaryColor.r, root.secondaryColor.g, root.secondaryColor.b, 1.00) }
                GradientStop { position: 0.18; color: Qt.rgba(root.secondaryColor.r, root.secondaryColor.g, root.secondaryColor.b, 0.74) }
                GradientStop { position: 0.36; color: Qt.rgba(root.secondaryColor.r, root.secondaryColor.g, root.secondaryColor.b, 0.44) }
                GradientStop { position: 0.54; color: Qt.rgba(root.secondaryColor.r, root.secondaryColor.g, root.secondaryColor.b, 0.21) }
                GradientStop { position: 0.72; color: Qt.rgba(root.secondaryColor.r, root.secondaryColor.g, root.secondaryColor.b, 0.08) }
                GradientStop { position: 0.88; color: Qt.rgba(root.secondaryColor.r, root.secondaryColor.g, root.secondaryColor.b, 0.02) }
                GradientStop { position: 1.00; color: Qt.rgba(root.secondaryColor.r, root.secondaryColor.g, root.secondaryColor.b, 0.00) }
            }

            startX: 0; startY: 0
            PathLine { x: secondaryBloom.width; y: 0 }
            PathLine { x: secondaryBloom.width; y: secondaryBloom.height }
            PathLine { x: 0; y: secondaryBloom.height }
            PathLine { x: 0; y: 0 }
        }
    }

    // Layer 3: Upper Specular Jewel Horizon Wash (`highlightColor`, tucked gently behind the
    // command bar & flagship profile strip for backlit smoked-glass depth).
    Shape {
        id: crestBloom
        readonly property real diameter: Math.max(root.width, root.height) * 0.66
        width: diameter
        height: diameter
        x: root.width * 0.46 - width * 0.5 + root._driftX * 0.45
        y: -height * 0.34
        opacity: root._crestOpacity
        visible: opacity > 0.002

        transform: Scale {
            origin.x: crestBloom.width * 0.5
            origin.y: crestBloom.height * 0.5
            xScale: 1.62
            yScale: 0.54
        }

        Behavior on opacity { NumberAnimation { duration: 190; easing.type: Easing.OutCubic } }

        ShapePath {
            strokeColor: "transparent"
            strokeWidth: 0
            fillGradient: RadialGradient {
                centerX: crestBloom.width * 0.5
                centerY: crestBloom.height * 0.5
                centerRadius: crestBloom.width * 0.5
                focalX: crestBloom.width * 0.5
                focalY: crestBloom.height * 0.5

                GradientStop { position: 0.00; color: Qt.rgba(root.highlightColor.r, root.highlightColor.g, root.highlightColor.b, 0.95) }
                GradientStop { position: 0.26; color: Qt.rgba(root.highlightColor.r, root.highlightColor.g, root.highlightColor.b, 0.55) }
                GradientStop { position: 0.55; color: Qt.rgba(root.highlightColor.r, root.highlightColor.g, root.highlightColor.b, 0.18) }
                GradientStop { position: 0.82; color: Qt.rgba(root.highlightColor.r, root.highlightColor.g, root.highlightColor.b, 0.04) }
                GradientStop { position: 1.00; color: Qt.rgba(root.highlightColor.r, root.highlightColor.g, root.highlightColor.b, 0.00) }
            }

            startX: 0; startY: 0
            PathLine { x: crestBloom.width; y: 0 }
            PathLine { x: crestBloom.width; y: crestBloom.height }
            PathLine { x: 0; y: crestBloom.height }
            PathLine { x: 0; y: 0 }
        }
    }

    // Layer 4: Subtle Lower Stage-Floor Reflection Glow (grounds the bottom hardware capsule
    // in soft harmonic light rather than stark void).
    Shape {
        id: floorBloom
        readonly property real diameter: Math.max(root.width, root.height) * 0.62
        width: diameter
        height: diameter
        x: root.width * 0.36 - width * 0.5 - root._driftX * 0.35
        y: root.height * 0.98 - height * 0.5
        opacity: root._floorOpacity
        visible: opacity > 0.002

        transform: Scale {
            origin.x: floorBloom.width * 0.5
            origin.y: floorBloom.height * 0.5
            xScale: 1.55
            yScale: 0.44
        }

        Behavior on opacity { NumberAnimation { duration: 200; easing.type: Easing.OutCubic } }

        ShapePath {
            strokeColor: "transparent"
            strokeWidth: 0
            fillGradient: RadialGradient {
                centerX: floorBloom.width * 0.5
                centerY: floorBloom.height * 0.5
                centerRadius: floorBloom.width * 0.5
                focalX: floorBloom.width * 0.5
                focalY: floorBloom.height * 0.5

                GradientStop { position: 0.00; color: Qt.rgba(root.primaryColor.r, root.primaryColor.g, root.primaryColor.b, 0.85) }
                GradientStop { position: 0.42; color: Qt.rgba(root.secondaryColor.r, root.secondaryColor.g, root.secondaryColor.b, 0.30) }
                GradientStop { position: 0.78; color: Qt.rgba(root.secondaryColor.r, root.secondaryColor.g, root.secondaryColor.b, 0.05) }
                GradientStop { position: 1.00; color: Qt.rgba(root.secondaryColor.r, root.secondaryColor.g, root.secondaryColor.b, 0.00) }
            }

            startX: 0; startY: 0
            PathLine { x: floorBloom.width; y: 0 }
            PathLine { x: floorBloom.width; y: floorBloom.height }
            PathLine { x: 0; y: floorBloom.height }
            PathLine { x: 0; y: 0 }
        }
    }

    // Layer 5: Whisper-fine static acoustic precision micro-dots (repaints ONLY on resize or
    // palette switch — zero per-frame CPU cost during 60 fps audio playback).
    Canvas {
        id: microLattice
        anchors.fill: parent
        visible: root.effectsEnabled
        opacity: root.bypassed ? 0.25 : 0.60
        renderStrategy: Canvas.Cooperative

        Behavior on opacity {
            NumberAnimation { duration: 220; easing.type: Easing.OutCubic }
        }

        onWidthChanged: requestPaint()
        onHeightChanged: requestPaint()
        onVisibleChanged: if (visible) requestPaint()

        Connections {
            target: root
            function onGridColorChanged() { microLattice.requestPaint() }
        }

        onPaint: {
            var ctx = getContext("2d")
            ctx.reset()
            if (width <= 2 || height <= 2)
                return

            var pitch = 36
            var cx = width * 0.5
            var cy = height * 0.46
            var maxDist = Math.hypot(cx, cy)

            var cols = Math.floor(width / pitch)
            var rows = Math.floor(height / pitch)
            var startX = Math.floor((width - cols * pitch) * 0.5)
            var startY = Math.floor((height - rows * pitch) * 0.5)

            for (var r = 0; r <= rows; ++r) {
                var y = startY + r * pitch + 0.5
                for (var c = 0; c <= cols; ++c) {
                    var x = startX + c * pitch + 0.5
                    var distNorm = Math.hypot(x - cx, y - cy) / Math.max(1.0, maxDist)
                    var edgeFade = Math.max(0.0, 1.0 - distNorm * distNorm * 0.96)
                    if (edgeFade < 0.08)
                        continue

                    ctx.fillStyle = Qt.rgba(root.gridColor.r, root.gridColor.g, root.gridColor.b, 0.075 * edgeFade)
                    ctx.fillRect(x - 0.5, y - 0.5, 1.0, 1.0)
                }
            }
        }
    }

    // Layer 6: Ultra-fine optical cinema vignette depth for luminous figure-ground focus.
    Shape {
        id: vignette
        anchors.fill: parent
        visible: root.effectsEnabled

        ShapePath {
            strokeColor: "transparent"
            strokeWidth: 0
            fillGradient: RadialGradient {
                centerX: vignette.width * 0.5
                centerY: vignette.height * 0.45
                centerRadius: Math.hypot(vignette.width, vignette.height) * 0.58
                focalX: vignette.width * 0.5
                focalY: vignette.height * 0.45

                GradientStop { position: 0.00; color: Qt.rgba(0, 0, 0, 0.00) }
                GradientStop { position: 0.48; color: Qt.rgba(0, 0, 0, 0.02) }
                GradientStop { position: 0.74; color: Qt.rgba(0, 0, 0, 0.16) }
                GradientStop { position: 0.90; color: Qt.rgba(0, 0, 0, 0.34) }
                GradientStop { position: 1.00; color: Qt.rgba(0, 0, 0, 0.52) }
            }

            startX: 0; startY: 0
            PathLine { x: vignette.width; y: 0 }
            PathLine { x: vignette.width; y: vignette.height }
            PathLine { x: 0; y: vignette.height }
            PathLine { x: 0; y: 0 }
        }
    }

    // Layer 7: Precision anodized top specular hairline bevel (1px luminous studio rim).
    Rectangle {
        anchors.top: parent.top
        anchors.left: parent.left
        anchors.right: parent.right
        height: 1
        opacity: root.effectsEnabled ? (root.bypassed ? 0.18 : 0.52) : 0.0
        Behavior on opacity { NumberAnimation { duration: 200; easing.type: Easing.OutCubic } }
        gradient: Gradient {
            orientation: Gradient.Horizontal
            GradientStop { position: 0.00; color: "transparent" }
            GradientStop { position: 0.18; color: Qt.rgba(root.primaryColor.r, root.primaryColor.g, root.primaryColor.b, 0.58) }
            GradientStop { position: 0.48; color: Qt.rgba(root.highlightColor.r, root.highlightColor.g, root.highlightColor.b, 0.80) }
            GradientStop { position: 0.80; color: Qt.rgba(root.secondaryColor.r, root.secondaryColor.g, root.secondaryColor.b, 0.58) }
            GradientStop { position: 1.00; color: "transparent" }
        }
    }
}
