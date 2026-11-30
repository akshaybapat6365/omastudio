pragma ComponentBehavior: Bound
import QtQuick

// Compact single-row floating smoked-glass pill bar:
//   Left:  Animated pill tabs (`Aurora` | `Bars` | `FIR Curve` | `3D Stage` | `Vectorscope`)
//   Right: Unified glass telemetry capsule (`Demo` toggle + live `LUFS` + `Phase`)
Item {
    id: root

    // Visualization mode index:
    //   0 = Aurora            (SpectrumItem mode 0)
    //   1 = Bars              (SpectrumItem mode 1)
    //   2 = FIR Curve         (FirCurveItem)
    //   3 = 3D Stage          (StudioSoundstage)
    //   4 = Vectorscope       (SpectrumItem mode 2)
    property int activeView: 0

    // Optional C++ AudioAnalyzer & StudioPalette objects (auto-bind to context `analyzer` if present).
    property var audioAnalyzer: (typeof analyzer !== "undefined" && analyzer) ? analyzer : null
    property var studioPalette: null

    // Live audio state (automatically follows `audioAnalyzer` unless overridden explicitly).
    property bool demoMode: audioAnalyzer ? audioAnalyzer.demoMode : false
    property real momentaryLufs: audioAnalyzer ? audioAnalyzer.momentaryLufs : -60.0
    property real stereoCorrelation: audioAnalyzer ? audioAnalyzer.stereoCorrelation : 0.0
    property bool liveMonitoring: audioAnalyzer ? audioAnalyzer.monitoring : false
    property bool hasSignal: audioAnalyzer ? audioAnalyzer.hasSignal : false
    property bool bypassed: false

    // Palette tokens (inherit automatically from `studioPalette` when supplied).
    property color primaryColor: studioPalette ? studioPalette.primary : "#c96734"
    property color secondaryColor: studioPalette ? studioPalette.secondary : "#38BDF8"
    property color highlightColor: studioPalette ? studioPalette.highlight : "#FDE68A"
    property color surfaceColor: studioPalette ? studioPalette.surface : "#171412"
    property color surfaceElevatedColor: studioPalette ? studioPalette.surfaceElevated : "#221d1a"
    property color borderColor: studioPalette ? studioPalette.border : "#322a26"
    property color textColor: studioPalette ? studioPalette.fg : "#e9ebd7"
    property color mutedColor: studioPalette ? studioPalette.muted : "#8b837e"
    property color onPrimaryColor: studioPalette ? studioPalette.onPrimary : "#0d0b0a"
    property color okColor: studioPalette ? studioPalette.ok : "#7ea84c"
    property color warnColor: studioPalette ? studioPalette.warn : "#c9a638"
    property color dangerColor: studioPalette ? studioPalette.danger : "#c95a3c"
    property int cornerRadius: studioPalette ? studioPalette.radius : 0

    property string sansFont: "Inter"
    property string monoFont: "JetBrainsMono Nerd Font"
    property string languageKey: (typeof translator !== "undefined" && translator) ? translator.language : "en"

    // Smoked Liquid Glass tokens with safe standalone fallbacks.
    readonly property color _glassFill: (studioPalette && studioPalette.panelWell !== undefined)
                                        ? studioPalette.panelWell
                                        : Qt.rgba(surfaceColor.r, surfaceColor.g, surfaceColor.b, 0.80)
    readonly property color _glassBorder: (studioPalette && studioPalette.borderSubtle !== undefined)
                                          ? studioPalette.borderSubtle
                                          : Qt.rgba(borderColor.r, borderColor.g, borderColor.b, 0.45)
    readonly property color _glassTop: (studioPalette && studioPalette.glassTop !== undefined)
                                       ? studioPalette.glassTop
                                       : Qt.rgba(1, 1, 1, 0.13)
    readonly property color _accentWash: (studioPalette && studioPalette.accentWashStrong !== undefined)
                                         ? studioPalette.accentWashStrong
                                         : Qt.rgba(primaryColor.r, primaryColor.g, primaryColor.b, 0.24)
    readonly property color _accentRim: (studioPalette && studioPalette.accentRim !== undefined)
                                        ? studioPalette.accentRim
                                        : Qt.rgba(primaryColor.r, primaryColor.g, primaryColor.b, 0.56)
    readonly property color _textSecondary: (studioPalette && studioPalette.textSecondary !== undefined)
                                            ? studioPalette.textSecondary
                                            : mutedColor

    // Convenience mapping for SpectrumItem.mode (0, 1, 2) or -1 when FIR/3D Stage is active.
    readonly property int spectrumMode: activeView === 0 ? 0
                                      : activeView === 1 ? 1
                                      : activeView === 4 ? 2
                                      : -1

    readonly property bool compactMode: width > 0 && width < 560
    readonly property bool ultraCompactMode: width > 0 && width < 485
    readonly property int tabHorizPad: compactMode ? 14 : 20

    readonly property color phaseColor: {
        if (!hasSignal && !demoMode)
            return mutedColor
        if (stereoCorrelation >= 0.25)
            return okColor
        if (stereoCorrelation >= -0.15)
            return warnColor
        return dangerColor
    }

    readonly property string lufsText: {
        var _langDep = languageKey
        if ((!hasSignal && !demoMode) || momentaryLufs <= -59.5)
            return ultraCompactMode ? "—" : "— LUFS"
        var num = momentaryLufs.toLocaleString(Qt.locale(), "f", 1)
        return ultraCompactMode ? num : (num + " LUFS")
    }

    readonly property string correlationText: {
        var _langDep = languageKey
        if (!hasSignal && !demoMode)
            return "— Ø"
        var sign = stereoCorrelation >= 0 ? "+" : ""
        return sign + stereoCorrelation.toLocaleString(Qt.locale(), "f", 2)
    }

    signal viewSelected(int index)
    signal demoModeToggled(bool enabled)

    implicitWidth: modeRail.implicitWidth + telemetryCapsule.implicitWidth + 10
    implicitHeight: 32

    function selectView(index) {
        var clamped = Math.max(0, Math.min(4, index))
        if (activeView !== clamped)
            activeView = clamped
        viewSelected(clamped)
    }

    function toggleDemo() {
        var next = !demoMode
        if (audioAnalyzer && typeof audioAnalyzer.setDemoMode === "function")
            audioAnalyzer.setDemoMode(next)
        else
            demoMode = next
        demoModeToggled(next)
    }

    // Left: Floating smoked-glass segmented pill tab rail.
    Rectangle {
        id: modeRail
        anchors.left: parent.left
        anchors.verticalCenter: parent.verticalCenter
        implicitWidth: modeRow.implicitWidth + 8
        width: Math.min(Math.max(120, root.width - telemetryCapsule.implicitWidth - 8), implicitWidth)
        height: 32
        radius: height / 2
        color: root._glassFill
        border.width: 1
        border.color: root._glassBorder
        clip: true

        // Subtle curved top glass specular rim.
        Rectangle {
            anchors.top: parent.top
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.leftMargin: 12
            anchors.rightMargin: 12
            height: 1
            color: root._glassTop
        }

        // Smooth sliding luminous active tab capsule.
        Rectangle {
            id: activeIndicator
            readonly property Item targetTab: (modeRepeater.count > root.activeView && root.activeView >= 0)
                                              ? modeRepeater.itemAt(root.activeView)
                                              : null
            visible: targetTab !== null && width > 4
            y: 3
            height: parent.height - 6
            x: targetTab ? (modeRow.x + targetTab.x) : 4
            width: targetTab ? targetTab.width : 0
            radius: height / 2
            color: root.bypassed
                   ? Qt.rgba(root.mutedColor.r, root.mutedColor.g, root.mutedColor.b, 0.24)
                   : root._accentWash
            border.width: 1
            border.color: root.bypassed
                          ? Qt.rgba(root.mutedColor.r, root.mutedColor.g, root.mutedColor.b, 0.45)
                          : root._accentRim

            Behavior on x { NumberAnimation { duration: 120; easing.type: Easing.OutCubic } }
            Behavior on width { NumberAnimation { duration: 120; easing.type: Easing.OutCubic } }
            Behavior on color { ColorAnimation { duration: 120 } }

            // Soft luminous top sheen strictly along the flat crown of the active pill.
            Rectangle {
                anchors.top: parent.top
                anchors.topMargin: 0.8
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.leftMargin: Math.min(parent.height * 0.52, parent.width * 0.25)
                anchors.rightMargin: Math.min(parent.height * 0.52, parent.width * 0.25)
                height: 1
                radius: 0.5
                opacity: root.bypassed ? 0.35 : 0.88
                gradient: Gradient {
                    orientation: Gradient.Horizontal
                    GradientStop { position: 0.0; color: root.bypassed ? root.mutedColor : root.primaryColor }
                    GradientStop { position: 0.5; color: root.bypassed ? root.mutedColor : root.highlightColor }
                    GradientStop { position: 1.0; color: root.bypassed ? root.mutedColor : root.secondaryColor }
                }
            }
        }

        Row {
            id: modeRow
            anchors.verticalCenter: parent.verticalCenter
            anchors.left: parent.left
            anchors.leftMargin: 4
            spacing: 2

            Repeater {
                id: modeRepeater
                model: [
                    { idx: 0, label: qsTr("Aurora") },
                    { idx: 1, label: qsTr("Bars") },
                    { idx: 2, label: qsTr("FIR Curve") },
                    { idx: 3, label: qsTr("3D Stage") },
                    { idx: 4, label: qsTr("Vectorscope") }
                ]

                delegate: Item {
                    id: modePill
                    required property var modelData
                    readonly property bool isActive: root.activeView === modelData.idx
                    readonly property bool isHovered: pillArea.containsMouse

                    implicitWidth: pillLabel.implicitWidth + root.tabHorizPad
                    width: implicitWidth
                    height: 26

                    // Subtle hover wash for inactive tabs.
                    Rectangle {
                        anchors.fill: parent
                        radius: height / 2
                        visible: !modePill.isActive && modePill.isHovered
                        color: Qt.rgba(root.textColor.r, root.textColor.g, root.textColor.b, 0.075)
                    }

                    Text {
                        id: pillLabel
                        anchors.centerIn: parent
                        text: modePill.modelData.label
                        font.family: root.sansFont
                        font.pixelSize: 11
                        font.weight: modePill.isActive ? Font.DemiBold : Font.Medium
                        color: modePill.isActive
                               ? root.textColor
                               : (modePill.isHovered ? root.textColor : root._textSecondary)

                        Behavior on color { ColorAnimation { duration: 110 } }
                    }

                    MouseArea {
                        id: pillArea
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: root.selectView(modePill.modelData.idx)
                    }
                }
            }
        }
    }

    // Right: Unified floating smoked-glass capsule (`Demo` toggle + live `LUFS` + `Phase`).
    Rectangle {
        id: telemetryCapsule
        anchors.right: parent.right
        anchors.verticalCenter: parent.verticalCenter
        implicitWidth: rightContentRow.implicitWidth + 10
        width: implicitWidth
        height: 32
        radius: height / 2
        color: root._glassFill
        border.width: 1
        border.color: root._glassBorder

        // Subtle curved top glass specular rim.
        Rectangle {
            anchors.top: parent.top
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.leftMargin: 12
            anchors.rightMargin: 12
            height: 1
            color: root._glassTop
        }

        Row {
            id: rightContentRow
            anchors.verticalCenter: parent.verticalCenter
            anchors.left: parent.left
            anchors.leftMargin: 4
            spacing: root.compactMode ? 6 : 8

            // Nested luminous `Demo` toggle mini-pill (shortcut `D`).
            Rectangle {
                id: demoBtn
                readonly property bool isHovered: demoArea.containsMouse
                anchors.verticalCenter: parent.verticalCenter
                implicitWidth: demoInnerRow.implicitWidth + 16
                width: implicitWidth
                height: 24
                radius: height / 2
                color: {
                    if (root.demoMode)
                        return Qt.rgba(root.secondaryColor.r, root.secondaryColor.g, root.secondaryColor.b, isHovered ? 0.28 : 0.20)
                    return isHovered
                           ? Qt.rgba(root.textColor.r, root.textColor.g, root.textColor.b, 0.085)
                           : Qt.rgba(root.surfaceElevatedColor.r, root.surfaceElevatedColor.g, root.surfaceElevatedColor.b, 0.45)
                }
                border.width: 1
                border.color: root.demoMode
                              ? Qt.rgba(root.secondaryColor.r, root.secondaryColor.g, root.secondaryColor.b, 0.68)
                              : (isHovered ? root._glassTop : Qt.rgba(root.borderColor.r, root.borderColor.g, root.borderColor.b, 0.35))

                Behavior on color { ColorAnimation { duration: 120 } }
                Behavior on border.color { ColorAnimation { duration: 120 } }

                Row {
                    id: demoInnerRow
                    anchors.centerIn: parent
                    spacing: 5

                    Item {
                        width: 8
                        height: 8
                        anchors.verticalCenter: parent.verticalCenter

                        // Soft outer glow halo when active or monitoring.
                        Rectangle {
                            anchors.centerIn: parent
                            width: 10
                            height: 10
                            radius: 5
                            visible: root.demoMode || root.liveMonitoring
                            color: root.demoMode
                                   ? Qt.rgba(root.secondaryColor.r, root.secondaryColor.g, root.secondaryColor.b, 0.36)
                                   : Qt.rgba(root.okColor.r, root.okColor.g, root.okColor.b, 0.32)
                        }

                        Rectangle {
                            anchors.centerIn: parent
                            width: 6
                            height: 6
                            radius: 3
                            color: root.demoMode ? root.secondaryColor : (root.liveMonitoring ? root.okColor : root.mutedColor)
                        }
                    }

                    Text {
                        text: qsTr("Demo")
                        anchors.verticalCenter: parent.verticalCenter
                        font.family: root.sansFont
                        font.pixelSize: 11
                        font.weight: root.demoMode ? Font.DemiBold : Font.Medium
                        color: root.demoMode ? root.textColor : (demoBtn.isHovered ? root.textColor : root._textSecondary)
                    }
                }

                MouseArea {
                    id: demoArea
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: root.toggleDemo()
                }
            }

            // Hairline vertical glass divider.
            Rectangle {
                width: 1
                height: 12
                anchors.verticalCenter: parent.verticalCenter
                color: root._glassBorder
            }

            // Live BS.1770 Momentary LUFS readout.
            Text {
                text: root.lufsText
                anchors.verticalCenter: parent.verticalCenter
                font.family: root.monoFont
                font.pixelSize: 10
                font.weight: Font.Medium
                color: (root.hasSignal || root.demoMode) ? root.textColor : root.mutedColor
            }

            // Hairline vertical glass divider.
            Rectangle {
                width: 1
                height: 12
                anchors.verticalCenter: parent.verticalCenter
                color: root._glassBorder
            }

            // Live Stereo Phase Correlation glowing bead + numeric readout.
            Row {
                anchors.verticalCenter: parent.verticalCenter
                spacing: 5
                rightPadding: 4

                Item {
                    width: 8
                    height: 8
                    anchors.verticalCenter: parent.verticalCenter

                    Rectangle {
                        anchors.centerIn: parent
                        width: 10
                        height: 10
                        radius: 5
                        visible: root.hasSignal || root.demoMode
                        color: Qt.rgba(root.phaseColor.r, root.phaseColor.g, root.phaseColor.b, 0.34)
                    }

                    Rectangle {
                        anchors.centerIn: parent
                        width: 6
                        height: 6
                        radius: 3
                        color: root.phaseColor
                    }
                }

                Text {
                    text: root.correlationText
                    anchors.verticalCenter: parent.verticalCenter
                    font.family: root.monoFont
                    font.pixelSize: 10
                    font.weight: Font.DemiBold
                    color: root.phaseColor
                }
            }
        }
    }
}
