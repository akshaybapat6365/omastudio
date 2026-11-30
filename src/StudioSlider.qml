import QtQuick
import QtQuick.Layouts

// Precision sculpted glass-channel mastering fader (100% pure GPU, zero drag lag):
// recessed beveled track, multi-stop luminous gradient fill (or optional HSV rainbow track),
// subtle scale tick pips, machined metallic thumb with luminous center dot & hover ring,
// optimistic 1:1 mouse drag tracking, fine wheel/keyboard stepping, and double-click reset.
// Adapts live to StudioPalette Corner Roundness, Glass Frost, Glow Intensity, and Light/Dark themes.
Item {
    id: root

    // Optional StudioPalette object for live Appearance Studio token inheritance.
    property var studioPalette: null

    // Public API (100% backwards-compatible).
    property string label: ""
    property string subtitle: ""
    property string displayValue: ""
    property real value: 0.0
    property real from: 0.0
    property real to: 1.0
    property real defaultValue: 0.5
    property real stepSize: 0.01
    property bool showDefaultMark: true
    property bool showScaleTicks: true
    property bool compact: false
    property bool muted: false
    property bool rainbowTrack: false

    // Palette tokens.
    property color accentColor: studioPalette ? studioPalette.primary : "#c96734"
    property color secondaryColor: studioPalette ? studioPalette.secondary : "#5eead4"
    property color surfaceColor: studioPalette ? studioPalette.panelWell : "#171412"
    property color borderColor: studioPalette ? studioPalette.borderSubtle : "#322a26"
    property color textColor: studioPalette ? studioPalette.fg : "#e9ebd7"
    property color mutedColor: studioPalette ? studioPalette.muted : "#8b837e"
    property int cornerRadius: (studioPalette && studioPalette.controlRadius !== undefined)
                               ? studioPalette.controlRadius : 10
    property real glassOpacity: (studioPalette && studioPalette.glassOpacity !== undefined)
                                ? studioPalette.glassOpacity : 0.74
    property real glowIntensity: (studioPalette && studioPalette.glowIntensity !== undefined)
                                 ? studioPalette.glowIntensity : 1.0
    property real fontScale: (studioPalette && studioPalette.fontScale !== undefined)
                             ? studioPalette.fontScale : 1.0
    property string sansFont: "Inter"
    property string monoFont: "JetBrainsMono Nerd Font"

    signal moved(real newValue)
    signal resetRequested()

    // Instant 1:1 optimistic tracking during drag (zero async IPC round-trip jitter).
    property real _dragValue: value
    property real _lastEmitted: value
    readonly property real _effectiveValue: sliderMouse.pressed ? _dragValue : value

    readonly property real span: Math.max(0.0001, to - from)
    readonly property real normalized: Math.max(0.0, Math.min(1.0, (_effectiveValue - from) / span))
    readonly property real defaultNormalized: Math.max(0.0, Math.min(1.0, (defaultValue - from) / span))
    readonly property bool interactiveActive: sliderMouse.pressed || sliderMouse.containsMouse || root.activeFocus
    readonly property real _glow: Math.max(0.0, Math.min(1.5, glowIntensity))
    readonly property real _glassAlpha: Math.max(0.35, Math.min(0.98, glassOpacity))
    readonly property real _fontScale: Math.max(0.85, Math.min(1.20, fontScale))

    readonly property color _midAccent: Qt.rgba(
        (accentColor.r + secondaryColor.r) * 0.5,
        (accentColor.g + secondaryColor.g) * 0.5,
        (accentColor.b + secondaryColor.b) * 0.5,
        1.0
    )
    // Ensure machined metallic thumb always renders opaque even if surfaceColor is translucent smoked glass.
    readonly property color _solidSurface: Qt.rgba(surfaceColor.r, surfaceColor.g, surfaceColor.b, 1.0)
    readonly property bool _isLightSurface: (0.2126 * _solidSurface.r + 0.7152 * _solidSurface.g + 0.0722 * _solidSurface.b) > 0.55

    // Respect live Corner Roundness from studioPalette (or explicit cornerRadius).
    readonly property int _effectiveControlRadius: (studioPalette && studioPalette.controlRadius !== undefined)
                                                   ? studioPalette.controlRadius
                                                   : (cornerRadius >= 100 ? 12 : Math.max(0, cornerRadius))
    readonly property int _trackRadius: _effectiveControlRadius <= 0
                                        ? 0
                                        : Math.min(3, Math.max(1, Math.round(_effectiveControlRadius * 0.30)))
    readonly property int _thumbRadius: _effectiveControlRadius <= 0
                                        ? 2
                                        : (_effectiveControlRadius >= 8
                                           ? 9
                                           : Math.min(9, Math.max(2, Math.round(_effectiveControlRadius * 1.1))))

    activeFocusOnTab: root.enabled
    Accessible.role: Accessible.Slider
    Accessible.name: root.label
    Accessible.description: root.subtitle
    implicitWidth: 220
    implicitHeight: compact ? 26 : (subtitle.length > 0 ? 58 : 42)
    opacity: enabled ? 1.0 : 0.44

    function quantizeAndEmit(rawVal) {
        var clamped = Math.max(root.from, Math.min(root.to, rawVal))
        if (root.stepSize > 0) {
            clamped = root.from + Math.round((clamped - root.from) / root.stepSize) * root.stepSize
            clamped = Math.max(root.from, Math.min(root.to, clamped))
            clamped = Math.round(clamped * 1e6) / 1e6
        }
        root._dragValue = clamped
        if (Math.abs(clamped - root._lastEmitted) < 1e-7 && Math.abs(clamped - root.value) < 1e-7)
            return
        root._lastEmitted = clamped
        root.moved(clamped)
    }

    function valueForTrackX(localX) {
        var usable = Math.max(1, trackArea.width - 18)
        var frac = Math.max(0.0, Math.min(1.0, (localX - 9) / usable))
        return root.from + frac * root.span
    }

    Keys.onLeftPressed: function(event) {
        if (!root.enabled) return
        var factor = (event.modifiers & Qt.ShiftModifier) ? 0.25 : 1.0
        var delta = (root.stepSize > 0 ? root.stepSize : root.span / 50.0) * factor
        quantizeAndEmit(root.value - delta)
        event.accepted = true
    }

    Keys.onRightPressed: function(event) {
        if (!root.enabled) return
        var factor = (event.modifiers & Qt.ShiftModifier) ? 0.25 : 1.0
        var delta = (root.stepSize > 0 ? root.stepSize : root.span / 50.0) * factor
        quantizeAndEmit(root.value + delta)
        event.accepted = true
    }

    Keys.onPressed: function(event) {
        if (!root.enabled) return
        if (event.key === Qt.Key_Home) {
            quantizeAndEmit(root.from)
            event.accepted = true
        } else if (event.key === Qt.Key_End) {
            quantizeAndEmit(root.to)
            event.accepted = true
        } else if (event.key === Qt.Key_0 || event.key === Qt.Key_Backspace || event.key === Qt.Key_Delete) {
            root._dragValue = root.defaultValue
            root._lastEmitted = root.defaultValue
            root.resetRequested()
            root.moved(root.defaultValue)
            event.accepted = true
        }
    }

    ColumnLayout {
        anchors.fill: parent
        spacing: root.compact ? 0 : 4

        // Optional header row (label + bold tabular monospace live value)
        RowLayout {
            visible: !root.compact && (root.label.length > 0 || root.displayValue.length > 0)
            Layout.fillWidth: true
            spacing: 8

            Text {
                text: root.label
                font.family: root.sansFont
                font.pixelSize: Math.max(10, Math.round(12 * root._fontScale))
                font.weight: Font.Medium
                color: root.textColor
                elide: Text.ElideRight
                Layout.fillWidth: true
            }

            Text {
                text: root.displayValue
                font.family: root.monoFont
                font.pixelSize: Math.max(10, Math.round(12 * root._fontScale))
                font.weight: Font.Bold
                color: root.muted ? root.mutedColor : (root.interactiveActive ? root.secondaryColor : root.accentColor)
            }
        }

        // Precision sculpted glass-channel track + 18x18 machined metallic thumb
        Item {
            id: trackArea
            Layout.fillWidth: true
            Layout.preferredHeight: 24

            // Subtle focus ring tracking live corner roundness
            Rectangle {
                visible: root.activeFocus
                anchors.fill: parent
                anchors.margins: -2
                radius: Math.min(12, Math.max(0, root._effectiveControlRadius))
                color: "transparent"
                border.width: 1
                border.color: Qt.rgba(root.accentColor.r, root.accentColor.g, root.accentColor.b, 0.55)
            }

            // Subtle scale & center tick pips cleanly aligned along the fader channel
            Repeater {
                model: root.showScaleTicks ? [0.0, 0.25, 0.5, 0.75, 1.0] : []

                delegate: Rectangle {
                    required property real modelData
                    readonly property bool isCenter: Math.abs(modelData - 0.5) < 0.01
                    readonly property bool lit: !root.muted && !root.rainbowTrack && (modelData <= root.normalized + 0.01)
                    x: Math.round(groove.x + groove.width * modelData - 0.5)
                    y: groove.y + groove.height + 3
                    width: 1
                    height: isCenter ? 4 : 3
                    radius: 0.5
                    color: lit
                           ? Qt.rgba(root.accentColor.r, root.accentColor.g, root.accentColor.b, isCenter ? 0.55 : 0.34)
                           : Qt.rgba(root.textColor.r, root.textColor.g, root.textColor.b, isCenter ? 0.22 : 0.12)
                }
            }

            // 6px recessed dark glass track with inner bevel (or optional HSV rainbow spectrum track)
            Rectangle {
                id: groove
                anchors.verticalCenter: parent.verticalCenter
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.leftMargin: 9
                anchors.rightMargin: 9
                height: 6
                radius: root._trackRadius
                color: root._isLightSurface
                       ? Qt.rgba(0.0, 0.0, 0.0, 0.14 + 0.10 * root._glassAlpha)
                       : Qt.rgba(0.0, 0.0, 0.0, 0.34 + 0.32 * root._glassAlpha)
                border.width: 1
                border.color: root._isLightSurface
                              ? Qt.rgba(0.0, 0.0, 0.0, 0.14)
                              : Qt.rgba(1.0, 1.0, 1.0, 0.08)
                clip: true

                // Optional HSV rainbow track (e.g., Accent Hue Shift customizer).
                Rectangle {
                    visible: root.rainbowTrack
                    anchors.fill: parent
                    anchors.margins: 1
                    radius: Math.max(0, parent.radius - 1)
                    opacity: root.muted ? 0.35 : 0.92
                    gradient: Gradient {
                        orientation: Gradient.Horizontal
                        GradientStop { position: 0.00; color: "#EF4444" }
                        GradientStop { position: 0.17; color: "#F59E0B" }
                        GradientStop { position: 0.33; color: "#10B981" }
                        GradientStop { position: 0.50; color: "#38BDF8" }
                        GradientStop { position: 0.67; color: "#8B5CF6" }
                        GradientStop { position: 0.83; color: "#EC4899" }
                        GradientStop { position: 1.00; color: "#EF4444" }
                    }
                }

                // Recessed top inner shadow bevel
                Rectangle {
                    visible: !root.rainbowTrack
                    anchors.top: parent.top
                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.leftMargin: 2
                    anchors.rightMargin: 2
                    height: 1
                    radius: 0.5
                    color: root._isLightSurface ? Qt.rgba(0, 0, 0, 0.18) : Qt.rgba(0, 0, 0, 0.65)
                }

                // Subtle bottom machined glass catch-light
                Rectangle {
                    visible: !root.rainbowTrack
                    anchors.bottom: parent.bottom
                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.leftMargin: 3
                    anchors.rightMargin: 3
                    height: 1
                    color: root._isLightSurface ? Qt.rgba(1, 1, 1, 0.35) : Qt.rgba(1, 1, 1, 0.08)
                }
            }

            // Soft layered outer LED glow halo behind active fill (scales live with glowIntensity).
            Rectangle {
                visible: !root.muted && !root.rainbowTrack && root._glow > 0.02 && root.normalized > 0.005
                anchors.verticalCenter: groove.verticalCenter
                x: groove.x - 1
                width: Math.max(0, groove.width * root.normalized + 2)
                height: 14
                radius: root._trackRadius <= 0 ? 2 : 7
                opacity: Math.min(0.50, (root.interactiveActive ? 0.30 : 0.17) * root._glow)
                gradient: Gradient {
                    orientation: Gradient.Horizontal
                    GradientStop { position: 0.0; color: root.accentColor }
                    GradientStop { position: 1.0; color: root.secondaryColor }
                }
                Behavior on opacity {
                    enabled: !sliderMouse.pressed
                    NumberAnimation { duration: 110 }
                }
            }

            // Vibrant multi-stop luminous gradient fill inside the 6px glass channel (instant 1:1 width).
            Rectangle {
                id: activeFill
                visible: !root.rainbowTrack
                anchors.verticalCenter: groove.verticalCenter
                x: groove.x
                width: Math.max(0, groove.width * root.normalized)
                height: 6
                radius: root._trackRadius
                opacity: root.muted ? 0.32 : 1.0
                clip: true
                gradient: Gradient {
                    orientation: Gradient.Horizontal
                    GradientStop { position: 0.00; color: root.accentColor }
                    GradientStop { position: 0.52; color: root._midAccent }
                    GradientStop { position: 1.00; color: root.secondaryColor }
                }

                // Liquid-glass top specular gloss filament along the illuminated fill
                Rectangle {
                    anchors.top: parent.top
                    anchors.topMargin: 1
                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.leftMargin: 2
                    anchors.rightMargin: 2
                    height: 1.2
                    radius: 0.6
                    color: Qt.rgba(1, 1, 1, root.muted ? 0.08 : 0.34)
                }
            }

            // Quiet precision reference detent tick for defaultValue
            Rectangle {
                visible: root.showDefaultMark
                anchors.verticalCenter: groove.verticalCenter
                x: Math.round(groove.x + groove.width * root.defaultNormalized - 1)
                width: 2
                height: 10
                radius: 1
                color: Qt.rgba(root.textColor.r, root.textColor.g, root.textColor.b, 0.34)
            }

            // Soft outer hover / press ring around the machined thumb (animates on hover only; instant on drag).
            Rectangle {
                visible: root.enabled && root._glow > 0.02
                opacity: root.interactiveActive ? (sliderMouse.pressed ? 1.0 : 0.78) : 0.0
                width: sliderMouse.pressed ? 27 : 24
                height: width
                radius: root._thumbRadius >= 9 ? width * 0.5 : (root._thumbRadius + 3)
                antialiasing: true
                anchors.centerIn: thumb
                color: Qt.rgba(root.accentColor.r, root.accentColor.g, root.accentColor.b,
                               Math.min(0.40, (sliderMouse.pressed ? 0.22 : 0.13) * root._glow))
                border.width: 1
                border.color: Qt.rgba(root.accentColor.r, root.accentColor.g, root.accentColor.b,
                                      Math.min(0.75, (sliderMouse.pressed ? 0.52 : 0.30) * root._glow))

                Behavior on opacity {
                    enabled: !sliderMouse.pressed
                    NumberAnimation { duration: 110; easing.type: Easing.OutCubic }
                }
            }

            // Grounding drop shadow beneath the 18x18 metallic thumb
            Rectangle {
                width: 19
                height: 19
                radius: root._thumbRadius >= 9 ? 9.5 : (root._thumbRadius + 0.5)
                antialiasing: true
                x: thumb.x - 0.5
                y: thumb.y + 2
                color: root._isLightSurface ? Qt.rgba(0, 0, 0, 0.22) : Qt.rgba(0, 0, 0, 0.52)
            }

            // Sleek 18x18 machined metallic thumb with luminous accent center dot (0ms drag latency).
            Rectangle {
                id: thumb
                width: 18
                height: 18
                radius: root._thumbRadius
                antialiasing: true
                anchors.verticalCenter: groove.verticalCenter
                x: Math.round(groove.x + groove.width * root.normalized - width * 0.5)

                // Outer chamfered machined aluminum rim (top-left bright specular -> deep bottom-right)
                gradient: Gradient {
                    orientation: Gradient.Vertical
                    GradientStop { position: 0.0; color: Qt.rgba(1, 1, 1, root._isLightSurface ? 0.85 : 0.44) }
                    GradientStop {
                        position: 0.42
                        color: root._isLightSurface
                               ? Qt.darker(root._solidSurface, 1.06)
                               : Qt.lighter(root._solidSurface, 1.62)
                    }
                    GradientStop { position: 1.0; color: root._isLightSurface ? Qt.rgba(0, 0, 0, 0.35) : Qt.rgba(0, 0, 0, 0.88) }
                }

                border.width: 1
                border.color: root.muted
                              ? Qt.rgba(root.mutedColor.r, root.mutedColor.g, root.mutedColor.b, 0.45)
                              : (sliderMouse.pressed
                                 ? Qt.rgba(root.secondaryColor.r, root.secondaryColor.g, root.secondaryColor.b, 0.88)
                                 : (root._isLightSurface
                                    ? Qt.rgba(0, 0, 0, root.interactiveActive ? 0.26 : 0.16)
                                    : Qt.rgba(1, 1, 1, root.interactiveActive ? 0.32 : 0.16)))

                // Recessed anodized metallic inner cap face
                Rectangle {
                    anchors.fill: parent
                    anchors.margins: 1.5
                    radius: Math.max(1, root._thumbRadius - 1.5)
                    antialiasing: true
                    gradient: Gradient {
                        orientation: Gradient.Vertical
                        GradientStop {
                            position: 0.0
                            color: root._isLightSurface
                                   ? Qt.lighter(root._solidSurface, 1.08)
                                   : Qt.lighter(root._solidSurface, root.interactiveActive ? 1.56 : 1.42)
                        }
                        GradientStop {
                            position: 0.55
                            color: root._isLightSurface
                                   ? root._solidSurface
                                   : Qt.lighter(root._solidSurface, 1.08)
                        }
                        GradientStop {
                            position: 1.0
                            color: root._isLightSurface
                                   ? Qt.darker(root._solidSurface, 1.12)
                                   : Qt.darker(root._solidSurface, 1.42)
                        }
                    }

                    // Subtle colored inner halo around the luminous center jewel dot
                    Rectangle {
                        visible: !root.muted && root._glow > 0.02
                        width: 10
                        height: 10
                        radius: 5
                        antialiasing: true
                        anchors.centerIn: parent
                        color: Qt.rgba(root.accentColor.r, root.accentColor.g, root.accentColor.b,
                                       Math.min(0.55, (sliderMouse.pressed ? 0.36 : 0.22) * root._glow))
                    }

                    // Luminous accent center dot
                    Rectangle {
                        width: 5
                        height: 5
                        radius: 2.5
                        antialiasing: true
                        anchors.centerIn: parent
                        color: root.muted
                               ? root.mutedColor
                               : (sliderMouse.pressed ? root.secondaryColor : root.accentColor)

                        // Tiny white-hot specular glint inside center jewel dot
                        Rectangle {
                            visible: !root.muted
                            width: 2
                            height: 2
                            radius: 1
                            x: 1
                            y: 1
                            color: Qt.rgba(1, 1, 1, 0.82)
                        }
                    }
                }
            }

            MouseArea {
                id: sliderMouse
                anchors.fill: parent
                enabled: root.enabled
                hoverEnabled: true
                preventStealing: true
                cursorShape: Qt.PointingHandCursor

                onPressed: function(mouse) {
                    root.forceActiveFocus()
                    root._lastEmitted = root.value
                    root.quantizeAndEmit(root.valueForTrackX(mouse.x))
                }
                onPositionChanged: function(mouse) {
                    if (pressed)
                        root.quantizeAndEmit(root.valueForTrackX(mouse.x))
                }
                onDoubleClicked: {
                    root._dragValue = root.defaultValue
                    root._lastEmitted = root.defaultValue
                    root.resetRequested()
                    root.moved(root.defaultValue)
                }
                onWheel: function(wheel) {
                    var step = root.stepSize > 0 ? root.stepSize : root.span / 40.0
                    if (wheel.modifiers & Qt.ShiftModifier)
                        step *= 0.25
                    var dir = wheel.angleDelta.y > 0 ? 1 : -1
                    root.quantizeAndEmit(root.value + dir * step)
                    wheel.accepted = true
                }
            }
        }

        // Optional plain-English 1-line subtitle
        Text {
            visible: !root.compact && root.subtitle.length > 0
            Layout.fillWidth: true
            text: root.subtitle
            font.family: root.sansFont
            font.pixelSize: Math.max(8, Math.round(10 * root._fontScale))
            color: root.mutedColor
            opacity: 0.82
            elide: Text.ElideRight
        }
    }
}
