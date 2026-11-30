import QtQuick
import QtQuick.Layouts

// Frosted Smoked Liquid Glass keyboard shortcuts and interaction overlay (? / Esc).
Item {
    id: root

    property bool shown: false
    property color bgColor: "#080201"
    property color surfaceColor: Qt.rgba(0.11, 0.09, 0.08, 0.94)
    property color surfaceElevatedColor: Qt.rgba(0.16, 0.13, 0.12, 0.88)
    property color borderColor: Qt.rgba(0.45, 0.38, 0.34, 0.36)
    property color glassTopColor: Qt.rgba(1.0, 1.0, 1.0, 0.14)
    property color glassSheenColor: Qt.rgba(1.0, 1.0, 1.0, 0.055)
    property color accentRimColor: Qt.rgba(primaryColor.r, primaryColor.g, primaryColor.b, 0.52)
    property color primaryColor: "#c96734"
    property color secondaryColor: "#5eead4"
    property color textColor: "#e9ebd7"
    property color secondaryTextColor: "#c4bcb5"
    property color mutedColor: "#9a8f88"
    property int cornerRadius: 16
    property string sansFont: "Inter"
    property string monoFont: "JetBrainsMono Nerd Font"

    signal closeRequested()

    readonly property int effectiveRadius: Math.max(0, root.cornerRadius)

    visible: opacity > 0.01
    opacity: shown ? 1.0 : 0.0
    Behavior on opacity { NumberAnimation { duration: 150; easing.type: Easing.OutCubic } }

    // Deep frosted atmospheric scrim.
    Rectangle {
        anchors.fill: parent
        color: Qt.rgba(root.bgColor.r, root.bgColor.g, root.bgColor.b, 0.80)

        MouseArea {
            anchors.fill: parent
            onClicked: root.closeRequested()
        }
    }

    // Soft ambient shadow halo behind the modal card.
    Rectangle {
        anchors.centerIn: modal
        width: modal.width + 16
        height: modal.height + 16
        radius: root.effectiveRadius > 0 ? root.effectiveRadius + 8 : 0
        color: Qt.rgba(0.0, 0.0, 0.0, 0.45)
    }

    // Centered frosted glass modal card.
    Rectangle {
        id: modal
        anchors.centerIn: parent
        width: Math.min(parent.width - 56, 680)
        implicitHeight: modalColumn.implicitHeight + 52
        radius: root.effectiveRadius
        color: Qt.rgba(root.surfaceColor.r, root.surfaceColor.g, root.surfaceColor.b, 0.95)
        border.width: 1
        border.color: root.accentRimColor
        clip: true
        scale: root.shown ? 1.0 : 0.97
        Behavior on scale { NumberAnimation { duration: 160; easing.type: Easing.OutCubic } }

        // Prevent backdrop dismiss when clicking inside the modal.
        MouseArea {
            anchors.fill: parent
            onClicked: {}
        }

        // Subtle upper liquid-glass sheen.
        Rectangle {
            anchors.top: parent.top
            anchors.left: parent.left
            anchors.right: parent.right
            height: 72
            gradient: Gradient {
                GradientStop { position: 0.0; color: root.glassSheenColor }
                GradientStop { position: 1.0; color: "transparent" }
            }
        }

        // Luminous top accent filament inset cleanly inside rounded corners.
        Rectangle {
            anchors.top: parent.top
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.leftMargin: root.effectiveRadius + 6
            anchors.rightMargin: root.effectiveRadius + 6
            height: 2.5
            radius: 1.5
            gradient: Gradient {
                orientation: Gradient.Horizontal
                GradientStop { position: 0.0; color: root.primaryColor }
                GradientStop { position: 0.5; color: root.secondaryColor }
                GradientStop { position: 1.0; color: root.primaryColor }
            }
        }

        ColumnLayout {
            id: modalColumn
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.top: parent.top
            anchors.margins: 26
            spacing: 18

            // Header
            RowLayout {
                Layout.fillWidth: true
                spacing: 12

                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: 3

                    Text {
                        Layout.fillWidth: true
                        text: qsTr("Keyboard Shortcuts")
                        font.family: root.sansFont
                        font.pixelSize: 17
                        font.weight: Font.DemiBold
                        color: root.textColor
                    }

                    Text {
                        Layout.fillWidth: true
                        text: qsTr("Fast studio console navigation without lifting your hands")
                        font.family: root.sansFont
                        font.pixelSize: 12
                        color: root.secondaryTextColor
                    }
                }

                StudioStatusPill {
                    text: qsTr("Close")
                    shortcutHint: "Esc"
                    clickable: true
                    primaryColor: root.primaryColor
                    surfaceColor: root.surfaceElevatedColor
                    borderColor: root.borderColor
                    glassTopColor: root.glassTopColor
                    textColor: root.textColor
                    mutedColor: root.mutedColor
                    cornerRadius: 999
                    sansFont: root.sansFont
                    monoFont: root.monoFont
                    horizontalPadding: 12
                    verticalPadding: 6
                    onClicked: root.closeRequested()
                }
            }

            Rectangle {
                Layout.fillWidth: true
                height: 1
                color: root.borderColor
            }

            // Crisp two-column sculpted keycap grid
            GridLayout {
                Layout.fillWidth: true
                columns: 2
                columnSpacing: 26
                rowSpacing: 12

                Repeater {
                    model: [
                        { key: "Space", desc: qsTr("Toggle A/B speaker bypass") },
                        { key: "1 – 4", desc: qsTr("Switch flagship Studio profile") },
                        { key: "V", desc: qsTr("Cycle all 6 GPU visualizer modes") },
                        { key: "C", desc: qsTr("Cycle featured studio themes") },
                        { key: "A / ,", desc: qsTr("Open Appearance & Settings Studio") },
                        { key: "D", desc: qsTr("Toggle ambient demo wave") },
                        { key: "M", desc: qsTr("Mute or unmute speakers") },
                        { key: "Ctrl+Z", desc: qsTr("Undo last tuning change") },
                        { key: "Ctrl+Shift+Z", desc: qsTr("Redo tuning change") },
                        { key: "R", desc: qsTr("Reset profile controls to defaults") },
                        { key: "?", desc: qsTr("Show or hide keyboard shortcuts") },
                        { key: "Q", desc: qsTr("Quit Studio Audio") }
                    ]

                    RowLayout {
                        required property var modelData
                        Layout.fillWidth: true
                        spacing: 12

                        // Sculpted translucent glass keycap
                        Rectangle {
                            Layout.preferredWidth: Math.max(54, keyLabel.implicitWidth + 18)
                            Layout.preferredHeight: 26
                            radius: 8
                            color: Qt.rgba(root.surfaceElevatedColor.r, root.surfaceElevatedColor.g,
                                           root.surfaceElevatedColor.b, 0.90)
                            border.width: 1
                            border.color: Qt.rgba(root.primaryColor.r, root.primaryColor.g,
                                                  root.primaryColor.b, 0.36)

                            // Fine specular glass cap highlight
                            Rectangle {
                                anchors.top: parent.top
                                anchors.topMargin: 1
                                anchors.left: parent.left
                                anchors.right: parent.right
                                anchors.leftMargin: 6
                                anchors.rightMargin: 6
                                height: 1
                                color: root.glassTopColor
                            }

                            Text {
                                id: keyLabel
                                anchors.centerIn: parent
                                text: modelData.key
                                font.family: root.monoFont
                                font.pixelSize: 10
                                font.weight: Font.DemiBold
                                color: root.primaryColor
                            }
                        }

                        Text {
                            text: modelData.desc
                            font.family: root.sansFont
                            font.pixelSize: 12
                            color: root.textColor
                            elide: Text.ElideRight
                            Layout.fillWidth: true
                        }
                    }
                }
            }

            Rectangle {
                Layout.fillWidth: true
                height: 1
                color: root.borderColor
            }

            // Tactile pointer tips footer
            Text {
                Layout.fillWidth: true
                wrapMode: Text.WordWrap
                text: qsTr("Tip: Drag knobs vertically, scroll for fine steps (hold Shift for micro steps), double-click any control to reset, orbit the 3D Terrain with mouse & wheel, or sculpt width and depth directly across the 3D Stage.")
                font.family: root.sansFont
                font.pixelSize: 11
                lineHeight: 1.4
                color: root.secondaryTextColor
            }
        }
    }
}
