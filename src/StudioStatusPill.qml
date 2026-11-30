import QtQuick
import QtQuick.Layouts

// Smoked Liquid Glass pill badge and tactile luminous capsule button (100% pure GPU).
// Zero drag/theme lag; smooth hover overlay; live Corner Roundness, Glass Frost, Glow,
// and Light/Dark theme reactivity via StudioPalette or direct tokens.
Item {
    id: root

    // Optional StudioPalette object for live Appearance Studio token inheritance.
    property var studioPalette: null

    property string text: ""
    property string shortcutHint: ""
    property bool active: false
    property bool solidActive: false
    property bool clickable: false
    property bool glowActive: false
    property color dotColor: "transparent"
    property color primaryColor: studioPalette ? studioPalette.primary : "#c96734"
    property color secondaryColor: studioPalette ? studioPalette.secondary : primaryColor
    property color accentTextColor: (studioPalette && studioPalette.primaryFg !== undefined)
                                    ? studioPalette.primaryFg : "#080201"
    property color surfaceColor: studioPalette ? studioPalette.panelFill : Qt.rgba(0.10, 0.08, 0.07, 0.72)
    property color borderColor: studioPalette ? studioPalette.borderSubtle : Qt.rgba(0.35, 0.30, 0.28, 0.36)
    property color glassTopColor: studioPalette ? studioPalette.glassTop : Qt.rgba(1.0, 1.0, 1.0, 0.13)
    property color textColor: studioPalette ? studioPalette.fg : "#e9ebd7"
    property color mutedColor: studioPalette ? studioPalette.muted : "#a0958d"
    property int cornerRadius: (studioPalette && studioPalette.pillRadius !== undefined)
                               ? studioPalette.pillRadius : 999
    property real glassOpacity: (studioPalette && studioPalette.glassOpacity !== undefined)
                                ? studioPalette.glassOpacity : -1.0
    property real glowIntensity: (studioPalette && studioPalette.glowIntensity !== undefined)
                                 ? studioPalette.glowIntensity : 1.0
    property real fontScale: (studioPalette && studioPalette.fontScale !== undefined)
                             ? studioPalette.fontScale : 1.0
    property real borderStrength: (studioPalette && studioPalette.borderStrength !== undefined)
                                  ? studioPalette.borderStrength : 1.0
    property int materialPreset: (studioPalette && studioPalette.materialPreset !== undefined)
                                 ? studioPalette.materialPreset : 0
    property bool monospace: false
    property string sansFont: "Inter"
    property string monoFont: "JetBrainsMono Nerd Font"
    property int fontSize: 11
    property int horizontalPadding: 11
    property int verticalPadding: 5

    signal clicked()

    readonly property bool hovered: pillMouse.containsMouse && root.clickable
    readonly property real _glow: Math.max(0.0, Math.min(1.5, glowIntensity))
    readonly property real _fontScale: Math.max(0.85, Math.min(1.20, fontScale))
    readonly property real _borderStrength: Math.max(0.0, Math.min(2.0, borderStrength))
    readonly property bool _matteSurface: materialPreset === 1 || materialPreset === 2
    readonly property bool _isLightSurface: (0.2126 * surfaceColor.r + 0.7152 * surfaceColor.g + 0.0722 * surfaceColor.b) > 0.55

    readonly property int effectiveRadius: {
        const half = Math.round(height / 2)
        if (cornerRadius >= 100 || cornerRadius < 0) {
            // Respect sharp/architectural Corner Roundness when user dials controlRadius very low.
            if (studioPalette && studioPalette.controlRadius !== undefined && studioPalette.controlRadius <= 4) {
                return studioPalette.controlRadius <= 0
                       ? 2
                       : Math.min(half, studioPalette.controlRadius + 3)
            }
            return half
        }
        return Math.min(half, Math.max(0, cornerRadius))
    }

    readonly property color _resolvedSurface: (root.glassOpacity >= 0.0 && root.surfaceColor.a > 0.98)
                                              ? Qt.rgba(root.surfaceColor.r, root.surfaceColor.g, root.surfaceColor.b,
                                                        Math.max(0.35, Math.min(0.95, root.glassOpacity)))
                                              : root.surfaceColor

    implicitWidth: contentRow.implicitWidth + horizontalPadding * 2
    implicitHeight: Math.max(26, contentRow.implicitHeight + verticalPadding * 2)

    // Soft outer ambient halo for luminous hero buttons (e.g., DSP Active), live with glowIntensity.
    Rectangle {
        visible: root.glowActive && root.active && root._glow > 0.01
        anchors.fill: parent
        anchors.margins: -3
        radius: root.effectiveRadius > 0 ? (root.effectiveRadius + 3) : 2
        color: Qt.rgba(root.primaryColor.r, root.primaryColor.g, root.primaryColor.b,
                       Math.min(0.45, (root.hovered ? 0.30 : 0.18) * root._glow))
    }

    Rectangle {
        id: pillBody
        anchors.fill: parent
        radius: root.effectiveRadius
        antialiasing: true
        color: {
            if (root.active && root.solidActive)
                return root.primaryColor
            if (root.active)
                return Qt.rgba(root.primaryColor.r, root.primaryColor.g, root.primaryColor.b, 0.18)
            return root._resolvedSurface
        }
        border.width: (root.active || root.hovered || root._borderStrength > 0.02) ? 1 : 0
        border.color: {
            if (root.active)
                return root.solidActive
                       ? Qt.rgba(1.0, 1.0, 1.0, 0.24)
                       : Qt.rgba(root.primaryColor.r, root.primaryColor.g, root.primaryColor.b, 0.58)
            if (root.hovered)
                return root._isLightSurface ? Qt.rgba(0.0, 0.0, 0.0, 0.24) : Qt.rgba(1.0, 1.0, 1.0, 0.24)
            return root.borderColor
        }
        clip: true

        // Smooth hover overlay (keeps theme/Hue/Glass slider drags 100% instant with 0ms lag).
        Rectangle {
            anchors.fill: parent
            radius: parent.radius
            color: (root.active && root.solidActive)
                   ? Qt.rgba(1.0, 1.0, 1.0, 0.12)
                   : (root.active
                      ? Qt.rgba(root.primaryColor.r, root.primaryColor.g, root.primaryColor.b, 0.10)
                      : (root._isLightSurface ? Qt.rgba(0.0, 0.0, 0.0, 0.06) : Qt.rgba(1.0, 1.0, 1.0, 0.08)))
            opacity: root.hovered ? 1.0 : 0.0
            Behavior on opacity { NumberAnimation { duration: 100; easing.type: Easing.OutCubic } }
        }

        // Subtle luminous depth sheen inside solid active pills.
        Rectangle {
            visible: root.active && root.solidActive
            anchors.fill: parent
            radius: parent.radius
            gradient: Gradient {
                GradientStop { position: 0.0; color: Qt.rgba(1.0, 1.0, 1.0, 0.20) }
                GradientStop { position: 0.45; color: Qt.rgba(1.0, 1.0, 1.0, 0.0) }
                GradientStop { position: 1.0; color: Qt.rgba(0.0, 0.0, 0.0, 0.14) }
            }
        }

        // Whisper-fine top specular glass edge highlight.
        Rectangle {
            visible: !(root.active && root.solidActive) && !root._matteSurface
            anchors.top: parent.top
            anchors.topMargin: 1
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.leftMargin: Math.min(parent.width * 0.25, Math.max(2, root.effectiveRadius * 0.65))
            anchors.rightMargin: Math.min(parent.width * 0.25, Math.max(2, root.effectiveRadius * 0.65))
            height: 1
            color: root.active
                   ? Qt.rgba(1.0, 1.0, 1.0, 0.18)
                   : root.glassTopColor
        }

        RowLayout {
            id: contentRow
            anchors.centerIn: parent
            spacing: 7

            // Luminous status LED orb with subtle outer bloom.
            Item {
                visible: root.dotColor.a > 0.01
                Layout.preferredWidth: 8
                Layout.preferredHeight: 8
                Layout.alignment: Qt.AlignVCenter

                Rectangle {
                    visible: root.active && !root.solidActive && root._glow > 0.02
                    anchors.centerIn: parent
                    width: 12
                    height: 12
                    radius: 6
                    antialiasing: true
                    color: Qt.rgba(root.dotColor.r, root.dotColor.g, root.dotColor.b,
                                   Math.min(0.48, 0.28 * root._glow))
                }

                Rectangle {
                    anchors.centerIn: parent
                    width: 6
                    height: 6
                    radius: 3
                    antialiasing: true
                    color: root.dotColor
                }
            }

            Text {
                text: root.text
                font.family: root.monospace ? root.monoFont : root.sansFont
                font.pixelSize: Math.max(8, Math.round(root.fontSize * root._fontScale))
                font.weight: root.active ? Font.DemiBold : Font.Medium
                color: {
                    if (root.active && root.solidActive)
                        return root.accentTextColor
                    if (root.active)
                        return root.textColor
                    return root.clickable ? root.textColor : root.mutedColor
                }
                Layout.alignment: Qt.AlignVCenter
            }

            // Sculpted rounded keycap hint badge.
            Rectangle {
                visible: root.shortcutHint.length > 0
                implicitWidth: hintText.implicitWidth + 10
                implicitHeight: 18
                radius: Math.min(9, Math.max(2, root.effectiveRadius - 2))
                antialiasing: true
                color: root.active && root.solidActive
                       ? Qt.rgba(root.accentTextColor.r, root.accentTextColor.g, root.accentTextColor.b, 0.15)
                       : (root._isLightSurface ? Qt.rgba(0.0, 0.0, 0.0, 0.06) : Qt.rgba(1.0, 1.0, 1.0, 0.07))
                border.width: 1
                border.color: root.active && root.solidActive
                              ? Qt.rgba(root.accentTextColor.r, root.accentTextColor.g, root.accentTextColor.b, 0.24)
                              : (root._isLightSurface ? Qt.rgba(0.0, 0.0, 0.0, 0.14) : Qt.rgba(1.0, 1.0, 1.0, 0.12))
                Layout.alignment: Qt.AlignVCenter

                Text {
                    id: hintText
                    anchors.centerIn: parent
                    text: root.shortcutHint
                    font.family: root.monoFont
                    font.pixelSize: Math.max(8, Math.round(9 * root._fontScale))
                    font.weight: Font.DemiBold
                    color: root.active && root.solidActive ? root.accentTextColor : root.mutedColor
                }
            }
        }
    }

    MouseArea {
        id: pillMouse
        anchors.fill: parent
        enabled: root.clickable
        hoverEnabled: root.clickable
        cursorShape: root.clickable ? Qt.PointingHandCursor : Qt.ArrowCursor
        onClicked: root.clicked()
    }
}
