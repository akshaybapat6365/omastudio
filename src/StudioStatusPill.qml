import QtQuick
import QtQuick.Layouts

// Smoked Liquid Glass pill badge and tactile luminous capsule button.
Item {
    id: root

    property string text: ""
    property string shortcutHint: ""
    property bool active: false
    property bool solidActive: false
    property bool clickable: false
    property bool glowActive: false
    property color dotColor: "transparent"
    property color primaryColor: "#c96734"
    property color secondaryColor: primaryColor
    property color accentTextColor: "#080201"
    property color surfaceColor: Qt.rgba(0.10, 0.08, 0.07, 0.72)
    property color borderColor: Qt.rgba(0.35, 0.30, 0.28, 0.36)
    property color glassTopColor: Qt.rgba(1.0, 1.0, 1.0, 0.13)
    property color textColor: "#e9ebd7"
    property color mutedColor: "#a0958d"
    property int cornerRadius: 999
    property bool monospace: false
    property string sansFont: "Inter"
    property string monoFont: "JetBrainsMono Nerd Font"
    property int fontSize: 11
    property int horizontalPadding: 11
    property int verticalPadding: 5

    signal clicked()

    readonly property bool hovered: pillMouse.containsMouse && root.clickable
    readonly property int effectiveRadius: (cornerRadius >= 100 || cornerRadius < 0)
                                           ? Math.round(height / 2)
                                           : Math.min(Math.round(height / 2), Math.max(0, cornerRadius))

    implicitWidth: contentRow.implicitWidth + horizontalPadding * 2
    implicitHeight: Math.max(26, contentRow.implicitHeight + verticalPadding * 2)

    // Soft outer ambient halo for luminous hero buttons (e.g., DSP Active).
    Rectangle {
        visible: root.glowActive && root.active
        anchors.fill: parent
        anchors.margins: -3
        radius: root.effectiveRadius + 3
        color: Qt.rgba(root.primaryColor.r, root.primaryColor.g, root.primaryColor.b,
                       root.hovered ? 0.30 : 0.18)
        Behavior on color { ColorAnimation { duration: 150 } }
    }

    Rectangle {
        id: pillBody
        anchors.fill: parent
        radius: root.effectiveRadius
        color: {
            if (root.active && root.solidActive)
                return root.hovered ? Qt.lighter(root.primaryColor, 1.08) : root.primaryColor
            if (root.active)
                return Qt.rgba(root.primaryColor.r, root.primaryColor.g, root.primaryColor.b,
                               root.hovered ? 0.26 : 0.18)
            if (root.hovered)
                return Qt.rgba(Math.min(1.0, root.surfaceColor.r + 0.06),
                               Math.min(1.0, root.surfaceColor.g + 0.06),
                               Math.min(1.0, root.surfaceColor.b + 0.06),
                               Math.min(0.95, Math.max(0.82, root.surfaceColor.a + 0.10)))
            return root.surfaceColor
        }
        border.width: 1
        border.color: {
            if (root.active)
                return root.solidActive
                       ? Qt.rgba(1.0, 1.0, 1.0, 0.24)
                       : Qt.rgba(root.primaryColor.r, root.primaryColor.g, root.primaryColor.b, 0.58)
            return root.hovered ? Qt.rgba(1.0, 1.0, 1.0, 0.24) : root.borderColor
        }
        clip: true

        Behavior on color { ColorAnimation { duration: 130 } }
        Behavior on border.color { ColorAnimation { duration: 130 } }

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
            visible: !(root.active && root.solidActive)
            anchors.top: parent.top
            anchors.topMargin: 1
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.leftMargin: Math.min(parent.width * 0.25, Math.max(6, root.effectiveRadius * 0.65))
            anchors.rightMargin: Math.min(parent.width * 0.25, Math.max(6, root.effectiveRadius * 0.65))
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
                    visible: root.active && !root.solidActive
                    anchors.centerIn: parent
                    width: 12
                    height: 12
                    radius: 6
                    color: Qt.rgba(root.dotColor.r, root.dotColor.g, root.dotColor.b, 0.28)
                }

                Rectangle {
                    anchors.centerIn: parent
                    width: 6
                    height: 6
                    radius: 3
                    color: root.dotColor
                }
            }

            Text {
                text: root.text
                font.family: root.monospace ? root.monoFont : root.sansFont
                font.pixelSize: root.fontSize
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
                radius: 9
                color: root.active && root.solidActive
                       ? Qt.rgba(root.accentTextColor.r, root.accentTextColor.g, root.accentTextColor.b, 0.15)
                       : Qt.rgba(1.0, 1.0, 1.0, 0.07)
                border.width: 1
                border.color: root.active && root.solidActive
                              ? Qt.rgba(root.accentTextColor.r, root.accentTextColor.g, root.accentTextColor.b, 0.24)
                              : Qt.rgba(1.0, 1.0, 1.0, 0.12)
                Layout.alignment: Qt.AlignVCenter

                Text {
                    id: hintText
                    anchors.centerIn: parent
                    text: root.shortcutHint
                    font.family: root.monoFont
                    font.pixelSize: 9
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
