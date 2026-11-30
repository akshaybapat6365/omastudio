import QtQuick
import QtQuick.Layouts

// Sculpted Smoked Liquid Glass acoustic profile card with glowing top accent
// light-pipe, soft inner luminous wash, specular rim, and pill keycap badge.
Item {
    id: root

    property string profileId: ""
    property string title: ""
    property string subtitle: ""
    property string shortcutKey: ""
    property bool active: false
    property bool bypassed: false

    property color primaryColor: "#c96734"
    property color secondaryColor: "#5eead4"
    property color surfaceColor: Qt.rgba(0.10, 0.08, 0.07, 0.72)
    property color surfaceElevatedColor: Qt.rgba(0.15, 0.12, 0.10, 0.82)
    property color borderColor: Qt.rgba(0.40, 0.35, 0.32, 0.34)
    property color glassTopColor: Qt.rgba(1.0, 1.0, 1.0, 0.13)
    property color glassSheenColor: Qt.rgba(1.0, 1.0, 1.0, 0.055)
    property color accentWashColor: Qt.rgba(primaryColor.r, primaryColor.g, primaryColor.b, 0.15)
    property color accentRimColor: Qt.rgba(primaryColor.r, primaryColor.g, primaryColor.b, 0.55)
    property color textColor: "#e9ebd7"
    property color secondaryTextColor: "#c4bcb5"
    property color mutedColor: "#9a8f88"
    property int cornerRadius: 12
    property string sansFont: "Inter"
    property string monoFont: "JetBrainsMono Nerd Font"

    signal clicked()

    readonly property bool lit: active && !bypassed
    readonly property bool hovered: cardMouse.containsMouse
    readonly property int effectiveRadius: Math.max(10, root.cornerRadius)

    implicitWidth: 215
    implicitHeight: 64

    // Soft exterior luminous glow behind the active profile glass card.
    Rectangle {
        visible: root.lit
        anchors.fill: parent
        anchors.margins: -2
        radius: root.effectiveRadius + 2
        color: Qt.rgba(root.primaryColor.r, root.primaryColor.g, root.primaryColor.b, 0.11)
        opacity: root.lit ? 1.0 : 0.0
        Behavior on opacity { NumberAnimation { duration: 160 } }
    }

    Rectangle {
        id: cardBody
        anchors.fill: parent
        radius: root.effectiveRadius
        color: {
            if (root.lit)
                return root.surfaceElevatedColor
            if (root.hovered)
                return Qt.rgba(Math.min(1.0, root.surfaceColor.r + 0.045),
                               Math.min(1.0, root.surfaceColor.g + 0.045),
                               Math.min(1.0, root.surfaceColor.b + 0.045),
                               Math.min(0.92, root.surfaceColor.a + 0.08))
            return root.surfaceColor
        }
        border.width: 1
        border.color: {
            if (root.lit)
                return root.accentRimColor
            if (root.active && root.bypassed)
                return Qt.rgba(root.primaryColor.r, root.primaryColor.g, root.primaryColor.b, 0.30)
            return root.hovered ? Qt.rgba(1.0, 1.0, 1.0, 0.22) : root.borderColor
        }
        clip: true

        Behavior on color { ColorAnimation { duration: 140 } }
        Behavior on border.color { ColorAnimation { duration: 140 } }

        // Subtle concave upper liquid-glass sheen.
        Rectangle {
            anchors.top: parent.top
            anchors.left: parent.left
            anchors.right: parent.right
            height: parent.height * 0.52
            radius: parent.radius
            gradient: Gradient {
                GradientStop { position: 0.0; color: root.glassSheenColor }
                GradientStop { position: 1.0; color: "transparent" }
            }
        }

        // Luminous top-down jewel accent wash when active or hovered.
        Rectangle {
            anchors.fill: parent
            anchors.margins: 1
            radius: Math.max(0, root.effectiveRadius - 1)
            visible: root.lit || (root.hovered && !root.bypassed)
            opacity: root.lit ? 1.0 : 0.45
            Behavior on opacity { NumberAnimation { duration: 150 } }
            gradient: Gradient {
                GradientStop {
                    position: 0.0
                    color: Qt.rgba(root.primaryColor.r, root.primaryColor.g, root.primaryColor.b, 0.19)
                }
                GradientStop {
                    position: 0.58
                    color: Qt.rgba(root.secondaryColor.r, root.secondaryColor.g, root.secondaryColor.b, 0.05)
                }
                GradientStop {
                    position: 1.0
                    color: "transparent"
                }
            }
        }

        // Specular top glass hairline (shown on resting cards).
        Rectangle {
            visible: !root.lit
            anchors.top: parent.top
            anchors.topMargin: 1
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.leftMargin: root.effectiveRadius
            anchors.rightMargin: root.effectiveRadius
            height: 1
            color: root.glassTopColor
        }

        // Soft diffused glow directly beneath the active top light-pipe.
        Rectangle {
            visible: root.lit
            anchors.top: parent.top
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.leftMargin: root.effectiveRadius + 4
            anchors.rightMargin: root.effectiveRadius + 4
            height: 9
            gradient: Gradient {
                GradientStop {
                    position: 0.0
                    color: Qt.rgba(root.primaryColor.r, root.primaryColor.g, root.primaryColor.b, 0.36)
                }
                GradientStop { position: 1.0; color: "transparent" }
            }
        }

        // Glowing sculpted top active indicator bar (cleanly inset inside rounded corners).
        Rectangle {
            anchors.top: parent.top
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.leftMargin: root.effectiveRadius + 2
            anchors.rightMargin: root.effectiveRadius + 2
            height: root.lit ? 2.5 : 1.5
            radius: 1.5
            visible: root.active || root.hovered
            opacity: root.lit ? 1.0 : (root.active ? 0.40 : 0.32)
            Behavior on opacity { NumberAnimation { duration: 140 } }
            gradient: Gradient {
                orientation: Gradient.Horizontal
                GradientStop { position: 0.0; color: root.primaryColor }
                GradientStop { position: 0.55; color: root.secondaryColor }
                GradientStop { position: 1.0; color: root.primaryColor }
            }
        }

        ColumnLayout {
            anchors.fill: parent
            anchors.leftMargin: 14
            anchors.rightMargin: 12
            anchors.topMargin: 11
            anchors.bottomMargin: 10
            spacing: 4

            RowLayout {
                Layout.fillWidth: true
                Layout.fillHeight: false
                spacing: 8

                // Luminous status LED orb with soft active bloom.
                Item {
                    Layout.preferredWidth: 8
                    Layout.preferredHeight: 8
                    Layout.alignment: Qt.AlignVCenter

                    Rectangle {
                        visible: root.lit
                        anchors.centerIn: parent
                        width: 14
                        height: 14
                        radius: 7
                        color: Qt.rgba(root.primaryColor.r, root.primaryColor.g, root.primaryColor.b, 0.32)
                    }

                    Rectangle {
                        anchors.centerIn: parent
                        width: 6
                        height: 6
                        radius: 3
                        color: root.lit
                               ? root.primaryColor
                               : (root.active
                                  ? root.mutedColor
                                  : Qt.rgba(root.mutedColor.r, root.mutedColor.g, root.mutedColor.b, 0.45))
                        Behavior on color { ColorAnimation { duration: 140 } }
                    }
                }

                Text {
                    text: root.title
                    font.family: root.sansFont
                    font.pixelSize: 13
                    font.weight: root.lit ? Font.DemiBold : Font.Medium
                    color: root.lit
                           ? root.textColor
                           : (root.hovered
                              ? root.textColor
                              : Qt.rgba(root.textColor.r, root.textColor.g, root.textColor.b, 0.90))
                    elide: Text.ElideRight
                    Layout.fillWidth: true
                }

                // Crisp rounded pill keycap badge (`1`..`4`).
                Rectangle {
                    visible: root.shortcutKey.length > 0
                    implicitWidth: 22
                    implicitHeight: 20
                    radius: 10
                    color: root.lit
                           ? Qt.rgba(root.primaryColor.r, root.primaryColor.g, root.primaryColor.b, 0.22)
                           : Qt.rgba(1.0, 1.0, 1.0, 0.05)
                    border.width: 1
                    border.color: root.lit
                                  ? Qt.rgba(root.primaryColor.r, root.primaryColor.g, root.primaryColor.b, 0.50)
                                  : Qt.rgba(1.0, 1.0, 1.0, 0.11)

                    Text {
                        anchors.centerIn: parent
                        text: root.shortcutKey
                        font.family: root.monoFont
                        font.pixelSize: 10
                        font.weight: Font.DemiBold
                        color: root.lit ? root.primaryColor : root.mutedColor
                    }
                }
            }

            Text {
                text: root.subtitle
                font.family: root.sansFont
                font.pixelSize: 11
                color: root.lit ? root.secondaryTextColor : root.mutedColor
                elide: Text.ElideRight
                Layout.fillWidth: true
            }
        }
    }

    MouseArea {
        id: cardMouse
        anchors.fill: parent
        hoverEnabled: true
        cursorShape: Qt.PointingHandCursor
        onClicked: root.clicked()
    }
}
