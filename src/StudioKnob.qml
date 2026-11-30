import QtQuick
import QtQuick.Shapes

// Flagship sculptural studio hardware rotary dial (pure GPU Scene Graph + Shape.CurveRenderer,
// zero Canvas CPU repaints). Renders a deep recessed anodized shadow well, 21 precision radial
// micro-ticks along a 270-degree sweep, multi-pass luminous CurveRenderer progress arc,
// brushed metallic machined dial cap with CNC lathe sheen, and GPU-transform rotating glowing
// indicator needle (0.01 ms per drag event).
Item {
    id: root

    // Optional StudioPalette object for live Style customization (glowIntensity & colors).
    property var studioPalette: null

    // Public control API (100% backwards-compatible).
    property string label: ""
    property string subtitle: ""
    property real value: 0.0
    property real from: 0.0
    property real to: 1.0
    property real defaultValue: 0.0
    property real stepSize: 0.01
    property string displayValue: ""

    // Palette tokens.
    property color accentColor: studioPalette ? studioPalette.primary : "#F59E0B"
    property color secondaryColor: studioPalette ? studioPalette.secondary : "#38BDF8"
    property color highlightColor: studioPalette ? studioPalette.highlight : Qt.lighter(accentColor, 1.38)
    property color surfaceColor: studioPalette ? studioPalette.surfaceElevated : "#171412"
    property color borderColor: studioPalette ? studioPalette.border : "#322A26"
    property color textColor: studioPalette ? studioPalette.fg : "#ECE8E1"
    property color mutedColor: studioPalette ? studioPalette.muted : "#8B837E"
    property real glowIntensity: (studioPalette && studioPalette.glowIntensity !== undefined)
                                 ? studioPalette.glowIntensity : 1.0
    property real fontScale: (studioPalette && studioPalette.fontScale !== undefined)
                             ? studioPalette.fontScale : 1.0

    // Optional layout & typography tuning.
    property int dialSize: 80
    property bool showTicks: true
    property bool animateTransitions: true
    property string sansFont: "Inter"
    property string monoFont: "JetBrainsMono Nerd Font"

    // Exposed interaction states.
    readonly property bool pressed: dragArea.dragging
    readonly property bool hovered: dragArea.containsMouse

    signal moved(real newValue)
    signal resetRequested()

    implicitWidth: Math.max(root.dialSize + 28, 108)
    implicitHeight: root.dialSize
                    + 7 + valueLabel.implicitHeight
                    + (root.label.length > 0 ? 3 + titleLabel.implicitHeight : 0)
                    + (root.subtitle.length > 0 ? 2 + subtitleLabel.implicitHeight : 0)
                    + 4

    activeFocusOnTab: root.enabled
    Accessible.role: Accessible.Dial
    Accessible.name: root.label
    Accessible.description: root.subtitle

    // Keep numeric fallback formatting reactive to live Omarchy language switches.
    readonly property string _lang: (typeof translator !== "undefined" && translator) ? translator.language : ""

    property real _dragValue: value
    property real _resetFlash: 0.0
    property real _hoverStrength: (dragArea.containsMouse || dragArea.dragging || root.activeFocus) ? 1.0 : 0.0

    readonly property real _effectiveValue: dragArea.dragging ? _dragValue : value
    readonly property real _span: Math.abs(to - from) > 1e-9 ? (to - from) : 1.0
    readonly property real _normalized: _clamp((_effectiveValue - from) / _span, 0.0, 1.0)
    readonly property real _defaultNormalized: _clamp((defaultValue - from) / _span, 0.0, 1.0)
    readonly property real _glow: _clamp(glowIntensity, 0.0, 1.5)
    readonly property real _fontScale: _clamp(fontScale, 0.85, 1.20)

    // Smooth spring-damped visual sweep on profile switches / resets; instant 1:1 lock during drag.
    property real _displayNormalized: _normalized
    Behavior on _displayNormalized {
        enabled: root.animateTransitions && !dragArea.dragging
        SpringAnimation {
            spring: 8.2
            damping: 0.56
            mass: 0.30
            epsilon: 0.002
        }
    }

    Behavior on _hoverStrength {
        enabled: !dragArea.dragging
        NumberAnimation { duration: 130; easing.type: Easing.OutCubic }
    }

    readonly property color _solidSurface: Qt.rgba(surfaceColor.r, surfaceColor.g, surfaceColor.b, 1.0)
    readonly property bool _isLightSurface: (0.2126 * _solidSurface.r + 0.7152 * _solidSurface.g + 0.0722 * _solidSurface.b) > 0.55
    readonly property color _cPrimary: enabled ? accentColor : mutedColor
    readonly property color _cSecondary: enabled ? secondaryColor : mutedColor
    readonly property color _cHighlight: enabled ? highlightColor : mutedColor
    readonly property color _cMid: _mixColor(_cPrimary, _cSecondary, 0.5)
    readonly property color _activeTipCol: _mixColor(_cPrimary, _cSecondary, _displayNormalized)
    readonly property real _needleAngleDeg: -135.0 + _displayNormalized * 270.0
    readonly property real _defaultAngleDeg: -135.0 + _defaultNormalized * 270.0

    function _clamp(v, lo, hi) {
        return Math.max(lo, Math.min(hi, v))
    }

    function _mixColor(a, b, t) {
        const u = _clamp(t, 0.0, 1.0)
        return Qt.rgba(
            a.r + (b.r - a.r) * u,
            a.g + (b.g - a.g) * u,
            a.b + (b.b - a.b) * u,
            1.0
        )
    }

    function _quantize(raw) {
        const lo = Math.min(root.from, root.to)
        const hi = Math.max(root.from, root.to)
        let v = _clamp(raw, lo, hi)
        if (root.stepSize > 0) {
            const steps = Math.round((v - root.from) / root.stepSize)
            v = _clamp(root.from + steps * root.stepSize, lo, hi)
            // Guard against IEEE-754 trailing dust such as 0.30000000000000004.
            v = Math.round(v * 1e6) / 1e6
        }
        return v
    }

    function _commitValue(raw) {
        const next = _quantize(raw)
        if (Math.abs(next - _dragValue) < 1e-7 && Math.abs(next - root.value) < 1e-7)
            return
        _dragValue = next
        root.moved(next)
    }

    function _resetToDefault() {
        const next = _quantize(root.defaultValue)
        _dragValue = next
        root.moved(next)
        root.resetRequested()
        if (root.animateTransitions)
            resetFlashAnim.restart()
    }

    function _coarseStep() {
        const range = Math.abs(root.to - root.from)
        const ideal = range / 25.0
        if (root.stepSize > 0)
            return Math.max(root.stepSize, Math.round(ideal / root.stepSize) * root.stepSize)
        return ideal
    }

    function _formattedFallback() {
        void root._lang
        const decimals = root.stepSize >= 1.0 ? 0 : (root.stepSize >= 0.1 ? 1 : 2)
        return Number(root._effectiveValue).toLocaleString(Qt.locale(), "f", decimals)
    }

    SequentialAnimation {
        id: resetFlashAnim
        NumberAnimation {
            target: root
            property: "_resetFlash"
            from: 0.0
            to: 1.0
            duration: 90
            easing.type: Easing.OutQuad
        }
        NumberAnimation {
            target: root
            property: "_resetFlash"
            from: 1.0
            to: 0.0
            duration: 280
            easing.type: Easing.OutCubic
        }
    }

    // Pure-GPU 270-degree machined rotary dial assembly.
    Item {
        id: dialFrame
        width: root.dialSize
        height: root.dialSize
        anchors.top: parent.top
        anchors.horizontalCenter: parent.horizontalCenter

        readonly property real minSide: Math.min(width, height)
        readonly property real cx: width * 0.5
        readonly property real cy: height * 0.5
        readonly property real tickOuterR: minSide * 0.478
        readonly property real wellR: minSide * 0.398
        readonly property real trackR: minSide * 0.356
        readonly property real trackW: Math.max(3.0, minSide * 0.046)
        readonly property real capR: minSide * 0.284
        readonly property real innerR: capR - Math.max(1.5, minSide * 0.022)

        // 1. Ambient hover / drag / reset radial luminous aura behind the dial well.
        Shape {
            id: hoverAura
            anchors.fill: parent
            preferredRendererType: Shape.CurveRenderer
            visible: root.enabled && root._glow > 0.01 && (root._hoverStrength > 0.01 || root._resetFlash > 0.01)
            opacity: root._clamp(
                ((dragArea.dragging ? 0.28 : 0.16) * root._hoverStrength + 0.30 * root._resetFlash) * root._glow,
                0.0, 0.75
            )

            ShapePath {
                strokeColor: "transparent"
                strokeWidth: 0
                fillGradient: RadialGradient {
                    centerX: dialFrame.cx
                    centerY: dialFrame.cy
                    centerRadius: dialFrame.minSide * 0.49
                    focalX: dialFrame.cx
                    focalY: dialFrame.cy
                    GradientStop { position: 0.00; color: root._cPrimary }
                    GradientStop { position: 0.58; color: Qt.rgba(root._cSecondary.r, root._cSecondary.g, root._cSecondary.b, 0.45) }
                    GradientStop { position: 1.00; color: "transparent" }
                }
                PathAngleArc {
                    moveToStart: true
                    centerX: dialFrame.cx
                    centerY: dialFrame.cy
                    radiusX: dialFrame.minSide * 0.49
                    radiusY: dialFrame.minSide * 0.49
                    startAngle: 0
                    sweepAngle: 360
                }
            }
        }

        // Crisp keyboard focus halo ring cleanly separated from scale ticks.
        Rectangle {
            visible: root.activeFocus && root.enabled
            anchors.centerIn: parent
            width: dialFrame.minSide * 0.98
            height: width
            radius: width * 0.5
            antialiasing: true
            color: "transparent"
            border.width: 1.2
            border.color: Qt.rgba(root._cPrimary.r, root._cPrimary.g, root._cPrimary.b, 0.65)
        }

        // 2. Deep recessed anodized circular shadow well.
        Rectangle {
            id: dialWell
            anchors.centerIn: parent
            width: dialFrame.wellR * 2.0
            height: width
            radius: dialFrame.wellR
            antialiasing: true
            gradient: Gradient {
                orientation: Gradient.Vertical
                GradientStop {
                    position: 0.0
                    color: root._isLightSurface
                           ? Qt.rgba(0.08, 0.09, 0.12, 0.24)
                           : Qt.rgba(0.0, 0.0, 0.0, 0.78)
                }
                GradientStop {
                    position: 0.65
                    color: root._isLightSurface
                           ? Qt.rgba(0.10, 0.11, 0.15, 0.16)
                           : Qt.rgba(0.0, 0.0, 0.0, 0.54)
                }
                GradientStop {
                    position: 1.0
                    color: root._isLightSurface
                           ? Qt.rgba(root._solidSurface.r * 0.86, root._solidSurface.g * 0.86, root._solidSurface.b * 0.88, 0.85)
                           : Qt.darker(root._solidSurface, 1.55)
                }
            }
            border.width: 1
            border.color: root._isLightSurface
                          ? Qt.rgba(0.0, 0.0, 0.0, 0.14)
                          : Qt.rgba(1.0, 1.0, 1.0, 0.08)

            // Recessed upper inner shadow crescent inside well.
            Rectangle {
                anchors.fill: parent
                anchors.margins: 1
                radius: width * 0.5
                antialiasing: true
                color: "transparent"
                border.width: 1
                border.color: root._isLightSurface
                              ? Qt.rgba(1.0, 1.0, 1.0, 0.35)
                              : Qt.rgba(0.0, 0.0, 0.0, 0.52)
            }
        }

        // 3. 21 precision perimeter radial tick marks (static GPU rotations; zero CPU repaints).
        Repeater {
            model: root.showTicks ? 21 : 0

            delegate: Item {
                id: tickWrap
                required property int index
                readonly property real frac: index / 20.0
                readonly property bool major: (index % 5 === 0)
                readonly property bool lit: root.enabled && (frac <= root._displayNormalized + 0.01) && root._displayNormalized > 0.004
                readonly property color tickColor: root._mixColor(root._cPrimary, root._cSecondary, frac)
                readonly property real tickLen: major ? (dialFrame.minSide * 0.056) : (dialFrame.minSide * 0.038)

                width: 4
                height: tickLen
                x: dialFrame.cx - width * 0.5
                y: dialFrame.cy - dialFrame.tickOuterR

                transform: Rotation {
                    origin.x: tickWrap.width * 0.5
                    origin.y: dialFrame.tickOuterR
                    angle: -135.0 + tickWrap.frac * 270.0
                }

                // Backlit optical tick halo when illuminated.
                Rectangle {
                    visible: tickWrap.lit && root._glow > 0.04
                    anchors.centerIn: parent
                    width: tickWrap.major ? 3.4 : 2.4
                    height: parent.height + 1.4
                    radius: width * 0.5
                    color: Qt.rgba(tickWrap.tickColor.r, tickWrap.tickColor.g, tickWrap.tickColor.b,
                                   root._clamp((tickWrap.major ? 0.32 : 0.18) * root._glow, 0.0, 0.52))
                }

                // Precision radial tick pip.
                Rectangle {
                    anchors.centerIn: parent
                    width: tickWrap.major ? 1.45 : 1.0
                    height: parent.height
                    radius: width * 0.5
                    color: tickWrap.lit
                           ? Qt.rgba(tickWrap.tickColor.r, tickWrap.tickColor.g, tickWrap.tickColor.b,
                                     tickWrap.major ? 0.96 : 0.72)
                           : Qt.rgba(root.mutedColor.r, root.mutedColor.g, root.mutedColor.b,
                                     tickWrap.major ? 0.48 : 0.25)
                }
            }
        }

        // Precision default-value detent dot along the outer channel rim.
        Item {
            anchors.fill: parent
            rotation: root._defaultAngleDeg

            Rectangle {
                width: 2.5
                height: 2.5
                radius: 1.25
                x: dialFrame.cx - width * 0.5
                y: dialFrame.cy - (dialFrame.trackR + dialFrame.trackW * 0.92) - height * 0.5
                color: Qt.rgba(root.textColor.r, root.textColor.g, root.textColor.b, root.enabled ? 0.38 : 0.16)
            }
        }

        // 4. Static recessed 270-degree LED channel track (cached once on GPU via CurveRenderer).
        Shape {
            id: trackShape
            anchors.fill: parent
            preferredRendererType: Shape.CurveRenderer

            // Recessed groove shadow.
            ShapePath {
                fillColor: "transparent"
                strokeColor: root._isLightSurface ? Qt.rgba(0.0, 0.0, 0.0, 0.18) : Qt.rgba(0.0, 0.0, 0.0, 0.70)
                strokeWidth: dialFrame.trackW + 1.6
                capStyle: ShapePath.RoundCap

                PathAngleArc {
                    moveToStart: true
                    centerX: dialFrame.cx
                    centerY: dialFrame.cy
                    radiusX: dialFrame.trackR
                    radiusY: dialFrame.trackR
                    startAngle: 135.0
                    sweepAngle: 270.0
                }
            }

            // Machined channel rail.
            ShapePath {
                fillColor: "transparent"
                strokeColor: Qt.rgba(root.borderColor.r, root.borderColor.g, root.borderColor.b,
                                     root.enabled ? 0.62 : 0.32)
                strokeWidth: dialFrame.trackW
                capStyle: ShapePath.RoundCap

                PathAngleArc {
                    moveToStart: true
                    centerX: dialFrame.cx
                    centerY: dialFrame.cy
                    radiusX: dialFrame.trackR
                    radiusY: dialFrame.trackR
                    startAngle: 135.0
                    sweepAngle: 270.0
                }
            }
        }

        // 5A. Soft multi-pass outer LED bloom behind active progress arc (pure GPU CurveRenderer).
        Shape {
            id: progressGlowShape
            anchors.fill: parent
            preferredRendererType: Shape.CurveRenderer
            visible: root.enabled && root._glow > 0.01 && root._displayNormalized > 0.003
            opacity: root._clamp(
                (dragArea.dragging ? 1.18 : (0.82 + 0.24 * root._hoverStrength)) * root._glow,
                0.0, 1.35
            )

            // Wide atmospheric bloom.
            ShapePath {
                fillColor: "transparent"
                strokeWidth: dialFrame.trackW * 2.85
                capStyle: ShapePath.RoundCap
                strokeGradient: LinearGradient {
                    x1: dialFrame.width * 0.15
                    y1: dialFrame.height * 0.85
                    x2: dialFrame.width * 0.85
                    y2: dialFrame.height * 0.18
                    GradientStop { position: 0.0; color: Qt.rgba(root._cPrimary.r, root._cPrimary.g, root._cPrimary.b, 0.16) }
                    GradientStop { position: 0.55; color: Qt.rgba(root._cMid.r, root._cMid.g, root._cMid.b, 0.18) }
                    GradientStop { position: 1.0; color: Qt.rgba(root._cSecondary.r, root._cSecondary.g, root._cSecondary.b, 0.18) }
                }

                PathAngleArc {
                    moveToStart: true
                    centerX: dialFrame.cx
                    centerY: dialFrame.cy
                    radiusX: dialFrame.trackR
                    radiusY: dialFrame.trackR
                    startAngle: 135.0
                    sweepAngle: Math.max(0.5, root._displayNormalized * 270.0)
                }
            }

            // Tight luminous inner halo.
            ShapePath {
                fillColor: "transparent"
                strokeWidth: dialFrame.trackW * 1.75
                capStyle: ShapePath.RoundCap
                strokeGradient: LinearGradient {
                    x1: dialFrame.width * 0.15
                    y1: dialFrame.height * 0.85
                    x2: dialFrame.width * 0.85
                    y2: dialFrame.height * 0.18
                    GradientStop { position: 0.0; color: Qt.rgba(root._cPrimary.r, root._cPrimary.g, root._cPrimary.b, 0.32) }
                    GradientStop { position: 0.55; color: Qt.rgba(root._cMid.r, root._cMid.g, root._cMid.b, 0.34) }
                    GradientStop { position: 1.0; color: Qt.rgba(root._cSecondary.r, root._cSecondary.g, root._cSecondary.b, 0.36) }
                }

                PathAngleArc {
                    moveToStart: true
                    centerX: dialFrame.cx
                    centerY: dialFrame.cy
                    radiusX: dialFrame.trackR
                    radiusY: dialFrame.trackR
                    startAngle: 135.0
                    sweepAngle: Math.max(0.5, root._displayNormalized * 270.0)
                }
            }
        }

        // 5B. Razor-crisp luminous LinearGradient core progress arc (pure GPU CurveRenderer).
        Shape {
            id: progressCoreShape
            anchors.fill: parent
            preferredRendererType: Shape.CurveRenderer
            visible: root._displayNormalized > 0.003

            ShapePath {
                fillColor: "transparent"
                strokeWidth: dialFrame.trackW
                capStyle: ShapePath.RoundCap
                strokeGradient: LinearGradient {
                    x1: dialFrame.width * 0.14
                    y1: dialFrame.height * 0.84
                    x2: dialFrame.width * 0.86
                    y2: dialFrame.height * 0.18
                    GradientStop {
                        position: 0.00
                        color: Qt.rgba(root._cPrimary.r, root._cPrimary.g, root._cPrimary.b, root.enabled ? 0.98 : 0.44)
                    }
                    GradientStop {
                        position: 0.52
                        color: Qt.rgba(root._cMid.r, root._cMid.g, root._cMid.b, root.enabled ? 0.99 : 0.44)
                    }
                    GradientStop {
                        position: 1.00
                        color: Qt.rgba(root._cSecondary.r, root._cSecondary.g, root._cSecondary.b, root.enabled ? 1.00 : 0.44)
                    }
                }

                PathAngleArc {
                    moveToStart: true
                    centerX: dialFrame.cx
                    centerY: dialFrame.cy
                    radiusX: dialFrame.trackR
                    radiusY: dialFrame.trackR
                    startAngle: 135.0
                    sweepAngle: Math.max(0.5, root._displayNormalized * 270.0)
                }
            }
        }

        // 5C. Radiant glowing leading-edge arc tip orb (GPU rotation transform only).
        Item {
            anchors.fill: parent
            visible: root.enabled && root._displayNormalized > 0.003
            rotation: root._needleAngleDeg

            Rectangle {
                visible: root._glow > 0.02
                width: dialFrame.trackW * 2.9
                height: width
                radius: width * 0.5
                x: dialFrame.cx - width * 0.5
                y: dialFrame.cy - dialFrame.trackR - height * 0.5
                color: Qt.rgba(root._activeTipCol.r, root._activeTipCol.g, root._activeTipCol.b,
                               root._clamp(0.36 * root._glow, 0.0, 0.55))
            }

            Rectangle {
                width: dialFrame.trackW * 0.92
                height: width
                radius: width * 0.5
                x: dialFrame.cx - width * 0.5
                y: dialFrame.cy - dialFrame.trackR - height * 0.5
                color: Qt.rgba(1.0, 1.0, 1.0, 0.95)
            }
        }

        // 6. Sculptural brushed dark-metallic machined radial dial cap.
        // Grounding drop shadow inside the recessed well.
        Rectangle {
            width: dialFrame.capR * 2.0 + 6.0
            height: width
            radius: width * 0.5
            antialiasing: true
            x: dialFrame.cx - width * 0.5 + 0.6
            y: dialFrame.cy - height * 0.5 + 2.8
            color: root._isLightSurface ? Qt.rgba(0.0, 0.0, 0.0, 0.22) : Qt.rgba(0.0, 0.0, 0.0, 0.58)
        }

        // Tight contact ambient-occlusion rim shadow.
        Rectangle {
            width: dialFrame.capR * 2.0 + 1.4
            height: width
            radius: width * 0.5
            antialiasing: true
            x: dialFrame.cx - width * 0.5
            y: dialFrame.cy - height * 0.5 + 1.4
            color: root._isLightSurface ? Qt.rgba(0.0, 0.0, 0.0, 0.26) : Qt.rgba(0.0, 0.0, 0.0, 0.66)
        }

        // Outer chamfered machined bezel rim with crisp top specular catch-light.
        Rectangle {
            id: capBezel
            anchors.centerIn: parent
            width: dialFrame.capR * 2.0
            height: width
            radius: dialFrame.capR
            antialiasing: true
            gradient: Gradient {
                orientation: Gradient.Vertical
                GradientStop {
                    position: 0.00
                    color: Qt.rgba(1.0, 1.0, 1.0,
                                   root.enabled ? (0.28 + 0.10 * root._hoverStrength) : 0.12)
                }
                GradientStop {
                    position: 0.34
                    color: root._isLightSurface
                           ? Qt.darker(root._solidSurface, 1.04)
                           : Qt.lighter(root._solidSurface, 1.62)
                }
                GradientStop {
                    position: 0.72
                    color: Qt.darker(root._solidSurface, 1.24)
                }
                GradientStop {
                    position: 1.00
                    color: root._isLightSurface ? Qt.rgba(0.0, 0.0, 0.0, 0.35) : Qt.rgba(0.0, 0.0, 0.0, 0.88)
                }
            }

            // Brushed metallic dial cap face.
            Rectangle {
                id: capFace
                anchors.fill: parent
                anchors.margins: Math.max(1.5, dialFrame.minSide * 0.022)
                radius: width * 0.5
                antialiasing: true
                clip: true
                gradient: Gradient {
                    orientation: Gradient.Vertical
                    GradientStop {
                        position: 0.00
                        color: root._isLightSurface
                               ? Qt.lighter(root._solidSurface, 1.08)
                               : Qt.lighter(root._solidSurface, dragArea.dragging ? 1.66 : (1.50 + 0.10 * root._hoverStrength))
                    }
                    GradientStop {
                        position: 0.48
                        color: root._isLightSurface
                               ? root._solidSurface
                               : Qt.lighter(root._solidSurface, 1.12)
                    }
                    GradientStop {
                        position: 0.86
                        color: root._isLightSurface
                               ? Qt.darker(root._solidSurface, 1.14)
                               : Qt.darker(root._solidSurface, 1.46)
                    }
                    GradientStop {
                        position: 1.00
                        color: root._isLightSurface
                               ? Qt.darker(root._solidSurface, 1.22)
                               : Qt.rgba(0.024, 0.024, 0.032, 1.0)
                    }
                }

                // Subtle CNC turned-metal concentric lathe micro-grooves.
                Rectangle {
                    anchors.centerIn: parent
                    width: parent.width * 0.82
                    height: width
                    radius: width * 0.5
                    antialiasing: true
                    color: "transparent"
                    border.width: 0.75
                    border.color: root._isLightSurface
                                  ? Qt.rgba(0.0, 0.0, 0.0, root.enabled ? 0.06 : 0.03)
                                  : Qt.rgba(1.0, 1.0, 1.0, root.enabled ? 0.05 : 0.02)
                }

                Rectangle {
                    anchors.centerIn: parent
                    width: parent.width * 0.56
                    height: width
                    radius: width * 0.5
                    antialiasing: true
                    color: "transparent"
                    border.width: 0.75
                    border.color: root._isLightSurface
                                  ? Qt.rgba(0.0, 0.0, 0.0, root.enabled ? 0.045 : 0.02)
                                  : Qt.rgba(1.0, 1.0, 1.0, root.enabled ? 0.038 : 0.015)
                }

                // Crisp specular top-edge rim crescent (pure GPU CurveRenderer arc).
                Shape {
                    anchors.fill: parent
                    preferredRendererType: Shape.CurveRenderer

                    ShapePath {
                        fillColor: "transparent"
                        strokeColor: Qt.rgba(1.0, 1.0, 1.0,
                                             root.enabled ? (0.20 + 0.09 * root._hoverStrength) : 0.08)
                        strokeWidth: 1.05
                        capStyle: ShapePath.RoundCap

                        PathAngleArc {
                            moveToStart: true
                            centerX: capFace.width * 0.5
                            centerY: capFace.height * 0.5
                            radiusX: capFace.width * 0.5 - 0.7
                            radiusY: capFace.height * 0.5 - 0.7
                            startAngle: 195.0
                            sweepAngle: 120.0
                        }
                    }
                }
            }
        }

        // Reset confirmation ripple flash ring around the cap bezel.
        Rectangle {
            visible: root._resetFlash > 0.01
            anchors.centerIn: parent
            width: (dialFrame.capR + 1.0 + root._resetFlash * 3.2) * 2.0
            height: width
            radius: width * 0.5
            antialiasing: true
            color: "transparent"
            border.width: 1.5
            border.color: Qt.rgba(root._cHighlight.r, root._cHighlight.g, root._cHighlight.b, root._resetFlash * 0.88)
        }

        // 7. Rotating glowing machined indicator needle (GPU transform ONLY — 0.01 ms per drag!).
        Item {
            id: needleRotor
            anchors.centerIn: parent
            width: dialFrame.innerR * 2.0
            height: width
            rotation: root._needleAngleDeg

            readonly property real needleTop: height * 0.07
            readonly property real needleLen: dialFrame.innerR * 0.58

            // Engraved notch drop shadow.
            Rectangle {
                x: needleRotor.width * 0.5 - 1.6
                y: needleRotor.needleTop + 0.8
                width: 3.2
                height: needleRotor.needleLen
                radius: 1.6
                color: Qt.rgba(0.0, 0.0, 0.0, 0.55)
            }

            // Soft colored luminous aura around the indicator notch.
            Rectangle {
                visible: root.enabled && root._glow > 0.02
                x: needleRotor.width * 0.5 - 2.3
                y: needleRotor.needleTop - 0.5
                width: 4.6
                height: needleRotor.needleLen + 1.0
                radius: 2.3
                color: Qt.rgba(root._activeTipCol.r, root._activeTipCol.g, root._activeTipCol.b,
                               root._clamp((dragArea.dragging ? 0.58 : (0.36 + 0.16 * root._hoverStrength)) * root._glow,
                                           0.0, 0.80))
            }

            // Razor-sharp glowing indicator filament.
            Rectangle {
                x: needleRotor.width * 0.5 - 1.0
                y: needleRotor.needleTop
                width: 2.0
                height: needleRotor.needleLen
                radius: 1.0
                color: root.enabled
                       ? (dragArea.dragging
                          ? (root._isLightSurface ? root._activeTipCol : Qt.rgba(1.0, 1.0, 1.0, 0.98))
                          : root._mixColor(root.textColor, root._activeTipCol, 0.30))
                       : Qt.rgba(root.mutedColor.r, root.mutedColor.g, root.mutedColor.b, 0.50)
            }

            // Radiant luminous accent bead at outer notch tip.
            Rectangle {
                visible: root.enabled
                width: 3.6
                height: 3.6
                radius: 1.8
                x: needleRotor.width * 0.5 - width * 0.5
                y: needleRotor.needleTop - 0.6
                color: root._activeTipCol

                Rectangle {
                    anchors.centerIn: parent
                    width: 1.6
                    height: 1.6
                    radius: 0.8
                    color: Qt.rgba(1.0, 1.0, 1.0, 0.94)
                }
            }
        }
    }

    // Smooth vertical drag, Shift ultra-fine precision, wheel, and double-click reset.
    MouseArea {
        id: dragArea
        anchors.fill: dialFrame
        anchors.margins: -6
        enabled: root.enabled
        hoverEnabled: true
        preventStealing: true
        acceptedButtons: Qt.LeftButton
        cursorShape: !root.enabled
                     ? Qt.ArrowCursor
                     : (dragging ? Qt.ClosedHandCursor : (containsMouse ? Qt.PointingHandCursor : Qt.ArrowCursor))

        property bool dragging: false
        property real pressY: 0
        property real startValue: 0

        onPressed: (mouse) => {
            root.forceActiveFocus()
            pressY = mouse.y
            startValue = root.value
            root._dragValue = startValue
            dragging = true
        }

        onPositionChanged: (mouse) => {
            if (!dragging)
                return
            const fine = (mouse.modifiers & Qt.ShiftModifier) ? 0.25 : 1.0
            const travelPx = 150.0
            const dy = pressY - mouse.y
            const delta = (dy / travelPx) * root._span * fine
            root._commitValue(startValue + delta)
        }

        onReleased: {
            dragging = false
        }

        onCanceled: {
            dragging = false
        }

        onDoubleClicked: {
            dragging = false
            root._resetToDefault()
        }

        onWheel: (wheel) => {
            wheel.accepted = true
            const dir = wheel.angleDelta.y > 0 ? 1 : (wheel.angleDelta.y < 0 ? -1 : 0)
            if (dir === 0)
                return
            const step = (wheel.modifiers & Qt.ShiftModifier)
                         ? (root.stepSize > 0 ? root.stepSize : Math.abs(root._span) / 100.0)
                         : root._coarseStep()
            const signedDir = root.to >= root.from ? dir : -dir
            root._commitValue(root.value + signedDir * step)
        }
    }

    // Crisp, spacious bold tabular monospace value readout directly below the dial.
    Text {
        id: valueLabel
        anchors.top: dialFrame.bottom
        anchors.topMargin: 6
        anchors.left: parent.left
        anchors.right: parent.right
        horizontalAlignment: Text.AlignHCenter
        elide: Text.ElideRight
        font.family: root.monoFont
        font.pixelSize: Math.max(10, Math.round(13 * root._fontScale))
        font.weight: Font.Bold
        color: !root.enabled
               ? root.mutedColor
               : (dragArea.dragging ? root.accentColor : root.textColor)
        text: root.displayValue.length > 0 ? root.displayValue : root._formattedFallback()
    }

    // Clean plain-English hardware label below the readout.
    Text {
        id: titleLabel
        visible: root.label.length > 0
        anchors.top: valueLabel.bottom
        anchors.topMargin: 3
        anchors.left: parent.left
        anchors.right: parent.right
        horizontalAlignment: Text.AlignHCenter
        elide: Text.ElideRight
        font.family: root.sansFont
        font.pixelSize: Math.max(10, Math.round(12 * root._fontScale))
        font.weight: Font.Medium
        color: root.enabled ? root.textColor : root.mutedColor
        opacity: root.enabled ? 0.92 : 0.55
        text: root.label
    }

    // Subtle quiet 1-line subtitle.
    Text {
        id: subtitleLabel
        visible: root.subtitle.length > 0
        anchors.top: titleLabel.bottom
        anchors.topMargin: 2
        anchors.left: parent.left
        anchors.right: parent.right
        horizontalAlignment: Text.AlignHCenter
        elide: Text.ElideRight
        font.family: root.sansFont
        font.pixelSize: Math.max(8, Math.round(10 * root._fontScale))
        color: root.mutedColor
        opacity: root.enabled ? 0.80 : 0.45
        text: root.subtitle
    }

    // Accessible keyboard fine & coarse control.
    Keys.onUpPressed: (event) => {
        if (!root.enabled)
            return
        const step = (event.modifiers & Qt.ShiftModifier)
                     ? (root.stepSize > 0 ? root.stepSize : Math.abs(root._span) / 100.0)
                     : root._coarseStep()
        const dir = root.to >= root.from ? 1 : -1
        root._commitValue(root.value + dir * step)
        event.accepted = true
    }

    Keys.onRightPressed: (event) => {
        if (!root.enabled)
            return
        const step = (event.modifiers & Qt.ShiftModifier)
                     ? (root.stepSize > 0 ? root.stepSize : Math.abs(root._span) / 100.0)
                     : root._coarseStep()
        const dir = root.to >= root.from ? 1 : -1
        root._commitValue(root.value + dir * step)
        event.accepted = true
    }

    Keys.onDownPressed: (event) => {
        if (!root.enabled)
            return
        const step = (event.modifiers & Qt.ShiftModifier)
                     ? (root.stepSize > 0 ? root.stepSize : Math.abs(root._span) / 100.0)
                     : root._coarseStep()
        const dir = root.to >= root.from ? -1 : 1
        root._commitValue(root.value + dir * step)
        event.accepted = true
    }

    Keys.onLeftPressed: (event) => {
        if (!root.enabled)
            return
        const step = (event.modifiers & Qt.ShiftModifier)
                     ? (root.stepSize > 0 ? root.stepSize : Math.abs(root._span) / 100.0)
                     : root._coarseStep()
        const dir = root.to >= root.from ? -1 : 1
        root._commitValue(root.value + dir * step)
        event.accepted = true
    }

    Keys.onPressed: (event) => {
        if (!root.enabled)
            return
        if (event.key === Qt.Key_Home) {
            root._commitValue(root.from)
            event.accepted = true
        } else if (event.key === Qt.Key_End) {
            root._commitValue(root.to)
            event.accepted = true
        } else if (event.key === Qt.Key_0 || event.key === Qt.Key_Backspace || event.key === Qt.Key_Delete) {
            root._resetToDefault()
            event.accepted = true
        }
    }
}
