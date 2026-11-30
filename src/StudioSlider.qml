import QtQuick
import QtQuick.Layouts

// Precision sculpted glass-channel mastering fader with a 6px recessed beveled track,
// multi-stop luminous gradient fill & soft LED glow halo, subtle scale tick pips,
// 18x18 machined metallic circular thumb with luminous center dot & hover ring,
// fine scroll-wheel/keyboard stepping, and double-click reset.
Item {
    id: root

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

    // Palette tokens.
    property color accentColor: "#c96734"
    property color secondaryColor: "#5eead4"
    property color surfaceColor: "#171412"
    property color borderColor: "#322a26"
    property color textColor: "#e9ebd7"
    property color mutedColor: "#8b837e"
    property int cornerRadius: 10
    property string sansFont: "Inter"
    property string monoFont: "JetBrainsMono Nerd Font"

    signal moved(real newValue)
    signal resetRequested()

    readonly property real span: Math.max(0.0001, to - from)
    readonly property real normalized: Math.max(0.0, Math.min(1.0, (value - from) / span))
    readonly property real defaultNormalized: Math.max(0.0, Math.min(1.0, (defaultValue - from) / span))
    readonly property bool interactiveActive: sliderMouse.pressed || sliderMouse.containsMouse || root.activeFocus
    readonly property color _midAccent: Qt.rgba(
        (accentColor.r + secondaryColor.r) * 0.5,
        (accentColor.g + secondaryColor.g) * 0.5,
        (accentColor.b + secondaryColor.b) * 0.5,
        1.0
    )
    // Ensure machined metallic thumb always renders opaque even if surfaceColor is translucent smoked glass.
    readonly property color _solidSurface: Qt.rgba(surfaceColor.r, surfaceColor.g, surfaceColor.b, 1.0)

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
                font.pixelSize: 12
                font.weight: Font.Medium
                color: root.textColor
                elide: Text.ElideRight
                Layout.fillWidth: true
            }

            Text {
                text: root.displayValue
                font.family: root.monoFont
                font.pixelSize: 12
                font.weight: Font.Bold
                color: root.muted ? root.mutedColor : (root.interactiveActive ? root.secondaryColor : root.accentColor)
                Behavior on color { ColorAnimation { duration: 130 } }
            }
        }

        // Precision sculpted glass-channel track + 18x18 machined metallic thumb
        Item {
            id: trackArea
            Layout.fillWidth: true
            Layout.preferredHeight: 24

            // Subtle pill-rounded keyboard focus ring
            Rectangle {
                visible: root.activeFocus
                anchors.fill: parent
                anchors.margins: -2
                radius: Math.min(12, Math.max(6, root.cornerRadius))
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
                    readonly property bool lit: !root.muted && (modelData <= root.normalized + 0.01)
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

            // 6px rounded recessed dark glass track with inner bevel
            Rectangle {
                id: groove
                anchors.verticalCenter: parent.verticalCenter
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.leftMargin: 9
                anchors.rightMargin: 9
                height: 6
                radius: 3
                color: Qt.rgba(0, 0, 0, 0.56)
                border.width: 1
                border.color: Qt.rgba(1, 1, 1, 0.07)

                // Recessed top inner shadow bevel
                Rectangle {
                    anchors.top: parent.top
                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.leftMargin: 2
                    anchors.rightMargin: 2
                    height: 1
                    radius: 0.5
                    color: Qt.rgba(0, 0, 0, 0.65)
                }

                // Subtle bottom machined glass catch-light
                Rectangle {
                    anchors.bottom: parent.bottom
                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.leftMargin: 3
                    anchors.rightMargin: 3
                    height: 1
                    color: Qt.rgba(1, 1, 1, 0.08)
                }
            }

            // Soft layered outer LED glow halo behind active fill
            Rectangle {
                visible: !root.muted && root.normalized > 0.005
                anchors.verticalCenter: groove.verticalCenter
                x: groove.x - 1
                width: Math.max(0, groove.width * root.normalized + 2)
                height: 14
                radius: 7
                opacity: root.interactiveActive ? 0.30 : 0.17
                gradient: Gradient {
                    orientation: Gradient.Horizontal
                    GradientStop { position: 0.0; color: root.accentColor }
                    GradientStop { position: 1.0; color: root.secondaryColor }
                }
                Behavior on opacity { NumberAnimation { duration: 150 } }
            }

            // Vibrant multi-stop luminous gradient fill inside the 6px glass channel
            Rectangle {
                id: activeFill
                anchors.verticalCenter: groove.verticalCenter
                x: groove.x
                width: Math.max(0, groove.width * root.normalized)
                height: 6
                radius: 3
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
                color: Qt.rgba(root.textColor.r, root.textColor.g, root.textColor.b, 0.32)
            }

            // Soft outer hover / press ring around the machined thumb
            Rectangle {
                visible: root.enabled
                opacity: root.interactiveActive ? (sliderMouse.pressed ? 1.0 : 0.78) : 0.0
                width: sliderMouse.pressed ? 28 : 24
                height: width
                radius: width * 0.5
                anchors.centerIn: thumb
                color: Qt.rgba(root.accentColor.r, root.accentColor.g, root.accentColor.b, sliderMouse.pressed ? 0.22 : 0.13)
                border.width: 1
                border.color: Qt.rgba(root.accentColor.r, root.accentColor.g, root.accentColor.b, sliderMouse.pressed ? 0.52 : 0.30)

                Behavior on width { NumberAnimation { duration: 120; easing.type: Easing.OutCubic } }
                Behavior on opacity { NumberAnimation { duration: 140; easing.type: Easing.OutCubic } }
            }

            // Grounding drop shadow beneath the 18x18 metallic thumb
            Rectangle {
                width: 19
                height: 19
                radius: 9.5
                x: thumb.x - 0.5
                y: thumb.y + 2
                color: Qt.rgba(0, 0, 0, 0.52)
            }

            // Sleek 18x18 machined metallic circular thumb with luminous accent center dot
            Rectangle {
                id: thumb
                width: 18
                height: 18
                radius: 9
                anchors.verticalCenter: groove.verticalCenter
                x: Math.round(groove.x + groove.width * root.normalized - width * 0.5)

                // Outer chamfered machined aluminum rim (top-left bright specular -> deep bottom-right)
                gradient: Gradient {
                    orientation: Gradient.Vertical
                    GradientStop { position: 0.0; color: Qt.rgba(1, 1, 1, 0.44) }
                    GradientStop { position: 0.42; color: Qt.lighter(root._solidSurface, 1.62) }
                    GradientStop { position: 1.0; color: Qt.rgba(0, 0, 0, 0.88) }
                }

                border.width: 1
                border.color: root.muted
                              ? Qt.rgba(root.mutedColor.r, root.mutedColor.g, root.mutedColor.b, 0.45)
                              : (sliderMouse.pressed
                                 ? Qt.rgba(root.secondaryColor.r, root.secondaryColor.g, root.secondaryColor.b, 0.85)
                                 : Qt.rgba(1, 1, 1, root.interactiveActive ? 0.30 : 0.16))

                Behavior on border.color { ColorAnimation { duration: 130 } }

                // Recessed anodized dark metallic inner cap face
                Rectangle {
                    anchors.fill: parent
                    anchors.margins: 1.5
                    radius: width * 0.5
                    gradient: Gradient {
                        orientation: Gradient.Vertical
                        GradientStop { position: 0.0; color: Qt.lighter(root._solidSurface, root.interactiveActive ? 1.56 : 1.42) }
                        GradientStop { position: 0.55; color: Qt.lighter(root._solidSurface, 1.08) }
                        GradientStop { position: 1.0; color: Qt.darker(root._solidSurface, 1.42) }
                    }

                    // Subtle colored inner halo around the luminous center jewel dot
                    Rectangle {
                        visible: !root.muted
                        width: 10
                        height: 10
                        radius: 5
                        anchors.centerIn: parent
                        color: Qt.rgba(root.accentColor.r, root.accentColor.g, root.accentColor.b, sliderMouse.pressed ? 0.36 : 0.22)
                    }

                    // Luminous accent center dot
                    Rectangle {
                        width: 5
                        height: 5
                        radius: 2.5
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
                    root.quantizeAndEmit(root.valueForTrackX(mouse.x))
                }
                onPositionChanged: function(mouse) {
                    if (pressed)
                        root.quantizeAndEmit(root.valueForTrackX(mouse.x))
                }
                onDoubleClicked: {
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
            font.pixelSize: 10
            color: root.mutedColor
            opacity: 0.82
            elide: Text.ElideRight
        }
    }
}
