pragma ComponentBehavior: Bound
import QtQuick

// Compact single-row floating smoked-glass visualization & telemetry bar (100% pure GPU):
//   Left:  Animated glass mode tabs (`3D Terrain` | `3D Stage` | `Aurora` | `Bars` | `FIR Curve` | `Vectorscope`)
//   Right: Unified glass telemetry capsule (`Demo` toggle + live `LUFS` + `Phase` + `60 fps`/`Eco` badge)
Item {
    id: root

    // Visualization mode index (v2.0.0 — 6 pure-GPU live visualizers):
    //   0 = 3D Terrain        (Studio3DLandscape / QtQuick3D SonicMeshGeometry)
    //   1 = 3D Stage          (StudioSoundstage / QtQuick3D XPS 17 Soundfield)
    //   2 = Aurora            (GPU GLSL Aurora shader — spectrumMode 0)
    //   3 = Bars              (GPU GLSL OLED Bars shader — spectrumMode 1)
    //   4 = FIR Curve         (Cached 32k L/R FirCurveItem + GPU Live RTA)
    //   5 = Vectorscope       (GPU GLSL Phosphor Vectorscope shader — spectrumMode 2)
    property int activeView: 0
    readonly property int viewCount: 6

    // Optional C++ AudioAnalyzer & StudioPalette objects (auto-bind to context `analyzer` if present).
    property var audioAnalyzer: (typeof analyzer !== "undefined" && analyzer) ? analyzer : null
    property var studioPalette: null

    // Live audio state (automatically follows `audioAnalyzer` unless overridden explicitly).
    property bool demoMode: audioAnalyzer ? audioAnalyzer.demoMode : false
    property real momentaryLufs: audioAnalyzer ? audioAnalyzer.momentaryLufs : -60.0
    property real stereoCorrelation: audioAnalyzer ? audioAnalyzer.stereoCorrelation : 0.0
    property bool liveMonitoring: audioAnalyzer ? audioAnalyzer.monitoring : false
    property bool hasSignal: audioAnalyzer ? audioAnalyzer.hasSignal : false
    property real measuredFps: (audioAnalyzer && audioAnalyzer.measuredFps !== undefined)
                               ? audioAnalyzer.measuredFps : 0.0
    property bool ecoMode: (audioAnalyzer && audioAnalyzer.ecoMode !== undefined)
                           ? audioAnalyzer.ecoMode
                           : ((studioPalette && studioPalette.ecoMode !== undefined)
                              ? studioPalette.ecoMode : false)
    property bool bypassed: false
    property bool animateTransitions: true

    // Palette tokens (inherit automatically from `studioPalette` when supplied).
    property color primaryColor: studioPalette ? studioPalette.primary : "#c96734"
    property color secondaryColor: studioPalette ? studioPalette.secondary : "#38BDF8"
    property color highlightColor: studioPalette ? studioPalette.highlight : "#FDE68A"
    property color surfaceColor: studioPalette ? studioPalette.surface : "#171412"
    property color surfaceElevatedColor: studioPalette ? studioPalette.surfaceElevated : "#221d1a"
    property color borderColor: studioPalette ? studioPalette.border : "#322a26"
    property color textColor: studioPalette ? studioPalette.fg : "#e9ebd7"
    property color mutedColor: studioPalette ? studioPalette.muted : "#8b837e"
    property color primaryFgColor: (studioPalette && studioPalette.primaryFg !== undefined)
                                   ? studioPalette.primaryFg : "#0d0b0a"
    property color okColor: studioPalette ? studioPalette.ok : "#7ea84c"
    property color warnColor: studioPalette ? studioPalette.warn : "#c9a638"
    property color dangerColor: studioPalette ? studioPalette.danger : "#c95a3c"
    property int cornerRadius: (studioPalette && studioPalette.controlRadius !== undefined)
                               ? studioPalette.controlRadius
                               : (studioPalette ? studioPalette.radius : 14)
    property real glassOpacity: (studioPalette && studioPalette.glassOpacity !== undefined)
                                ? studioPalette.glassOpacity : 0.74
    property real glowIntensity: (studioPalette && studioPalette.glowIntensity !== undefined)
                                 ? studioPalette.glowIntensity : 1.0
    property bool showFpsPill: (studioPalette && studioPalette.showFpsPill !== undefined)
                               ? studioPalette.showFpsPill : true
    property real fontScale: (studioPalette && studioPalette.fontScale !== undefined)
                             ? studioPalette.fontScale : 1.0
    property real borderStrength: (studioPalette && studioPalette.borderStrength !== undefined)
                                  ? studioPalette.borderStrength : 1.0
    property int materialPreset: (studioPalette && studioPalette.materialPreset !== undefined)
                                 ? studioPalette.materialPreset : 0

    property string sansFont: "Inter"
    property string monoFont: "JetBrainsMono Nerd Font"
    property string languageKey: (typeof translator !== "undefined" && translator) ? translator.language : "en"

    readonly property real _glow: Math.max(0.0, Math.min(1.5, glowIntensity))
    readonly property real _glassAlpha: Math.max(0.35, Math.min(0.98, glassOpacity))
    readonly property real _fontScale: Math.max(0.85, Math.min(1.20, fontScale))
    readonly property real _borderStrength: Math.max(0.0, Math.min(2.0, borderStrength))
    readonly property bool _matteSurface: materialPreset === 1 || materialPreset === 2
    readonly property bool _isLightSurface: (0.2126 * surfaceColor.r + 0.7152 * surfaceColor.g + 0.0722 * surfaceColor.b) > 0.55

    // Dynamic corner radius tracking Appearance Studio Corner Roundness live (0px sharp -> full capsule pill).
    readonly property int _railRadius: {
        const half = Math.round(height / 2)
        if (cornerRadius <= 0)
            return 0
        if (cornerRadius >= 12)
            return half
        return Math.min(half, Math.max(2, Math.round(cornerRadius * 1.25)))
    }
    readonly property int _innerPillRadius: Math.max(0, _railRadius - 3)

    // Smoked Liquid Glass tokens with safe standalone fallbacks.
    readonly property color _glassFill: (studioPalette && studioPalette.panelWell !== undefined)
                                        ? studioPalette.panelWell
                                        : Qt.rgba(surfaceColor.r, surfaceColor.g, surfaceColor.b, _glassAlpha)
    readonly property color _glassBorder: (studioPalette && studioPalette.borderSubtle !== undefined)
                                          ? studioPalette.borderSubtle
                                          : Qt.rgba(borderColor.r, borderColor.g, borderColor.b, 0.45)
    readonly property color _glassTop: (studioPalette && studioPalette.glassTop !== undefined)
                                       ? studioPalette.glassTop
                                       : Qt.rgba(1, 1, 1, _isLightSurface ? 0.42 : 0.13)
    readonly property color _accentWash: (studioPalette && studioPalette.accentWashStrong !== undefined)
                                         ? studioPalette.accentWashStrong
                                         : Qt.rgba(primaryColor.r, primaryColor.g, primaryColor.b, 0.24)
    readonly property color _accentRim: (studioPalette && studioPalette.accentRim !== undefined)
                                        ? studioPalette.accentRim
                                        : Qt.rgba(primaryColor.r, primaryColor.g, primaryColor.b, 0.56)
    readonly property color _textSecondary: (studioPalette && studioPalette.textSecondary !== undefined)
                                            ? studioPalette.textSecondary
                                            : mutedColor
    readonly property color _hoverWash: _isLightSurface
                                        ? Qt.rgba(0.0, 0.0, 0.0, 0.065)
                                        : Qt.rgba(textColor.r, textColor.g, textColor.b, 0.08)

    // Convenience mapping for GPU 2D Shader mode (0=Aurora, 1=Bars, 2=Vectorscope) or -1 for 3D/FIR.
    readonly property int spectrumMode: activeView === 2 ? 0
                                      : activeView === 3 ? 1
                                      : activeView === 5 ? 2
                                      : -1

    // Responsive density tiers guaranteeing zero horizontal crowding at 1200 px window (~649 px bar)
    // and clean adaptation down to minimum window width (860 px).
    readonly property bool tightMode: width > 0 && width < 680
    readonly property bool compactMode: width > 0 && width < 580
    readonly property bool ultraCompactMode: width > 0 && width < 500
    readonly property int tabHorizPad: ultraCompactMode ? 8 : (compactMode ? 10 : (tightMode ? 12 : 16))
    readonly property int tabFontSize: Math.max(9, Math.min(12, Math.round((compactMode ? 10 : 11) * _fontScale)))
    readonly property int telemetryFontSize: Math.max(9, Math.min(11, Math.round(10 * _fontScale)))
    readonly property bool showFpsBadge: showFpsPill && measuredFps > 0.5 && !ultraCompactMode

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
        const _langDep = languageKey
        void _langDep
        if ((!hasSignal && !demoMode) || momentaryLufs <= -59.5)
            return compactMode ? "—" : "— LUFS"
        const num = momentaryLufs.toLocaleString(Qt.locale(), "f", 1)
        return compactMode ? num : (num + " LUFS")
    }

    readonly property string correlationText: {
        const _langDep = languageKey
        void _langDep
        if (!hasSignal && !demoMode)
            return "— Ø"
        const sign = stereoCorrelation >= 0 ? "+" : ""
        return sign + stereoCorrelation.toLocaleString(Qt.locale(), "f", 2)
    }

    readonly property string fpsBadgeText: {
        const _langDep = languageKey
        void _langDep
        if (ecoMode)
            return qsTr("Eco")
        return Math.round(measuredFps) + " fps"
    }

    signal viewSelected(int index)
    signal demoModeToggled(bool enabled)

    implicitWidth: modeRail.implicitWidth + telemetryCapsule.implicitWidth + 8
    implicitHeight: 32

    function selectView(index) {
        const clamped = Math.max(0, Math.min(viewCount - 1, index))
        if (activeView !== clamped)
            activeView = clamped
        viewSelected(clamped)
    }

    function toggleDemo() {
        const next = !demoMode
        if (audioAnalyzer && typeof audioAnalyzer.setDemoMode === "function")
            audioAnalyzer.setDemoMode(next)
        else
            demoMode = next
        demoModeToggled(next)
    }

    // Left: Floating smoked-glass segmented 6-mode pill rail.
    Rectangle {
        id: modeRail
        anchors.left: parent.left
        anchors.verticalCenter: parent.verticalCenter
        implicitWidth: modeRow.implicitWidth + 8
        width: Math.min(Math.max(120, root.width - telemetryCapsule.implicitWidth - 8), implicitWidth)
        height: 32
        radius: root._railRadius
        antialiasing: true
        color: root._glassFill
        border.width: root._borderStrength > 0.02 ? 1 : 0
        border.color: root._glassBorder
        clip: true

        // Subtle curved top glass specular rim.
        Rectangle {
            visible: !root._matteSurface
            anchors.top: parent.top
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.leftMargin: Math.min(12, root._railRadius)
            anchors.rightMargin: Math.min(12, root._railRadius)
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
            radius: root._innerPillRadius
            color: root.bypassed
                   ? Qt.rgba(root.mutedColor.r, root.mutedColor.g, root.mutedColor.b, 0.24)
                   : root._accentWash
            border.width: 1
            border.color: root.bypassed
                          ? Qt.rgba(root.mutedColor.r, root.mutedColor.g, root.mutedColor.b, 0.45)
                          : root._accentRim

            Behavior on x {
                enabled: root.animateTransitions
                NumberAnimation { duration: 120; easing.type: Easing.OutCubic }
            }
            Behavior on width {
                enabled: root.animateTransitions
                NumberAnimation { duration: 120; easing.type: Easing.OutCubic }
            }

            // Soft luminous top sheen strictly along the flat crown of the active pill.
            Rectangle {
                visible: root._glow > 0.02
                anchors.top: parent.top
                anchors.topMargin: 0.8
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.leftMargin: Math.min(root._innerPillRadius * 0.7, parent.width * 0.22)
                anchors.rightMargin: Math.min(root._innerPillRadius * 0.7, parent.width * 0.22)
                height: 1.1
                radius: 0.55
                opacity: Math.min(1.0, (root.bypassed ? 0.30 : 0.88) * root._glow)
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
            spacing: root.tightMode ? 1 : 2

            Repeater {
                id: modeRepeater
                model: [
                    { idx: 0, label: qsTr("3D Terrain") },
                    { idx: 1, label: qsTr("3D Stage") },
                    { idx: 2, label: qsTr("Aurora") },
                    { idx: 3, label: qsTr("Bars") },
                    { idx: 4, label: qsTr("FIR Curve") },
                    { idx: 5, label: qsTr("Vectorscope") }
                ]

                delegate: Item {
                    id: modePill
                    required property var modelData
                    readonly property bool isActive: root.activeView === modelData.idx
                    readonly property bool isHovered: pillArea.containsMouse

                    implicitWidth: pillLabel.implicitWidth + root.tabHorizPad
                    width: implicitWidth
                    height: 26

                    // Smooth hover wash overlay (no laggy ColorAnimation during theme/Hue drags).
                    Rectangle {
                        anchors.fill: parent
                        radius: root._innerPillRadius
                        color: root._hoverWash
                        opacity: (!modePill.isActive && modePill.isHovered) ? 1.0 : 0.0
                        Behavior on opacity { NumberAnimation { duration: 100; easing.type: Easing.OutCubic } }
                    }

                    Text {
                        id: pillLabel
                        anchors.centerIn: parent
                        text: modePill.modelData.label
                        font.family: root.sansFont
                        font.pixelSize: root.tabFontSize
                        font.weight: modePill.isActive ? Font.DemiBold : Font.Medium
                        color: modePill.isActive
                               ? root.textColor
                               : (modePill.isHovered ? root.textColor : root._textSecondary)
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

    // Right: Compact floating smoked-glass telemetry capsule (`Demo` + `LUFS` + `Phase` + `60 fps`/`Eco`).
    Rectangle {
        id: telemetryCapsule
        anchors.right: parent.right
        anchors.verticalCenter: parent.verticalCenter
        implicitWidth: rightContentRow.implicitWidth + 8
        width: implicitWidth
        height: 32
        radius: root._railRadius
        antialiasing: true
        color: root._glassFill
        border.width: root._borderStrength > 0.02 ? 1 : 0
        border.color: root._glassBorder

        // Subtle curved top glass specular rim.
        Rectangle {
            visible: !root._matteSurface
            anchors.top: parent.top
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.leftMargin: Math.min(12, root._railRadius)
            anchors.rightMargin: Math.min(12, root._railRadius)
            height: 1
            color: root._glassTop
        }

        Row {
            id: rightContentRow
            anchors.verticalCenter: parent.verticalCenter
            anchors.left: parent.left
            anchors.leftMargin: 4
            spacing: root.tightMode ? 5 : 7

            // Nested luminous `Demo` toggle mini-pill (shortcut `D`).
            Rectangle {
                id: demoBtn
                readonly property bool isHovered: demoArea.containsMouse
                anchors.verticalCenter: parent.verticalCenter
                implicitWidth: demoInnerRow.implicitWidth + (root.tightMode ? 12 : 14)
                width: implicitWidth
                height: 24
                radius: Math.max(0, Math.min(height / 2, root._innerPillRadius))
                color: root.demoMode
                       ? Qt.rgba(root.secondaryColor.r, root.secondaryColor.g, root.secondaryColor.b, 0.21)
                       : Qt.rgba(root.surfaceElevatedColor.r, root.surfaceElevatedColor.g, root.surfaceElevatedColor.b, 0.45)
                border.width: 1
                border.color: root.demoMode
                              ? Qt.rgba(root.secondaryColor.r, root.secondaryColor.g, root.secondaryColor.b, 0.68)
                              : (isHovered ? root._glassTop : Qt.rgba(root.borderColor.r, root.borderColor.g, root.borderColor.b, 0.35))

                // Crisp hover tint overlay.
                Rectangle {
                    anchors.fill: parent
                    radius: parent.radius
                    color: root._hoverWash
                    opacity: demoBtn.isHovered ? 1.0 : 0.0
                    Behavior on opacity { NumberAnimation { duration: 100; easing.type: Easing.OutCubic } }
                }

                Row {
                    id: demoInnerRow
                    anchors.centerIn: parent
                    spacing: 4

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
                            visible: (root.demoMode || root.liveMonitoring) && root._glow > 0.02
                            color: root.demoMode
                                   ? Qt.rgba(root.secondaryColor.r, root.secondaryColor.g, root.secondaryColor.b,
                                             Math.min(0.55, 0.36 * root._glow))
                                   : Qt.rgba(root.okColor.r, root.okColor.g, root.okColor.b,
                                             Math.min(0.50, 0.32 * root._glow))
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
                        font.pixelSize: root.tabFontSize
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
                font.pixelSize: root.telemetryFontSize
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
                spacing: 4
                rightPadding: root.showFpsBadge ? 0 : 4

                Item {
                    width: 8
                    height: 8
                    anchors.verticalCenter: parent.verticalCenter

                    Rectangle {
                        anchors.centerIn: parent
                        width: 10
                        height: 10
                        radius: 5
                        antialiasing: true
                        visible: (root.hasSignal || root.demoMode) && root._glow > 0.02
                        color: Qt.rgba(root.phaseColor.r, root.phaseColor.g, root.phaseColor.b,
                                       Math.min(0.55, 0.34 * root._glow))
                    }

                    Rectangle {
                        anchors.centerIn: parent
                        width: 6
                        height: 6
                        radius: 3
                        antialiasing: true
                        color: root.phaseColor
                    }
                }

                Text {
                    text: root.correlationText
                    anchors.verticalCenter: parent.verticalCenter
                    font.family: root.monoFont
                    font.pixelSize: root.telemetryFontSize
                    font.weight: Font.DemiBold
                    color: root.phaseColor
                }
            }

            // Subtle live `60 fps` / `Eco` pill badge (shown when `measuredFps > 0`).
            Rectangle {
                visible: root.showFpsBadge
                anchors.verticalCenter: parent.verticalCenter
                implicitWidth: fpsLabel.implicitWidth + 10
                width: implicitWidth
                height: 20
                radius: Math.max(0, Math.min(height / 2, root._innerPillRadius))
                color: root.ecoMode
                       ? Qt.rgba(root.okColor.r, root.okColor.g, root.okColor.b, 0.16)
                       : Qt.rgba(root.surfaceElevatedColor.r, root.surfaceElevatedColor.g, root.surfaceElevatedColor.b, 0.50)
                border.width: 1
                border.color: root.ecoMode
                              ? Qt.rgba(root.okColor.r, root.okColor.g, root.okColor.b, 0.45)
                              : root._glassBorder

                Text {
                    id: fpsLabel
                    anchors.centerIn: parent
                    text: root.fpsBadgeText
                    font.family: root.monoFont
                    font.pixelSize: 9
                    font.weight: Font.DemiBold
                    color: root.ecoMode ? root.okColor : root._textSecondary
                }
            }
        }
    }
}
