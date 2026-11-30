import QtQuick
import QtQuick.Controls
import QtQuick.Controls.Material
import QtQuick.Layouts
import OmaStudio 1.0

ApplicationWindow {
    id: win

    width: 1200
    height: 800
    minimumWidth: 860
    minimumHeight: 620
    visible: true
    title: qsTr("Studio Audio")
    color: pal.bg

    Material.theme: Material.Dark
    Material.accent: pal.primary
    Material.background: pal.bg
    Material.foreground: pal.fg
    Material.roundedScale: Material.MediumScale

    // Public UI state properties (also directly controllable from offscreen QA harnesses).
    property int activeTab: 0
    property int vizMode: backend ? backend.preferredVizMode : 0
    property int paletteIndex: backend ? backend.preferredPalette : 0
    property bool helpVisible: false
    property bool showCrossover: true
    property bool showRightChannel: true
    property bool ambientEffects: true
    property bool qaStaticRender: false
    property real qaStagePhase: 0.36

    readonly property string sansFont: "Inter"
    readonly property string monoFont: "JetBrainsMono Nerd Font"
    readonly property string _lang: (typeof translator !== "undefined" && translator) ? translator.language : "en"
    readonly property bool textInputFocused: presetNameField.activeFocus
    readonly property real liveLevelLeft: Math.max(backend ? backend.levelLeft : 0.0,
                                                   analyzer ? analyzer.levelLeft : 0.0)
    readonly property real liveLevelRight: Math.max(backend ? backend.levelRight : 0.0,
                                                    analyzer ? analyzer.levelRight : 0.0)
    readonly property real liveBassEnergy: analyzer ? analyzer.bassEnergy : 0.0
    readonly property real liveMidEnergy: analyzer ? analyzer.midEnergy : 0.0
    readonly property real liveTrebleEnergy: analyzer ? analyzer.trebleEnergy : 0.0
    readonly property bool controlsEditable: backend ? (backend.isStudioProfile && !backend.bypassed) : false
    readonly property bool legacyProfileActive: backend ? (!backend.isStudioProfile && !backend.bypassed) : false
    // Clean emerald studio LED indicator (never muddy olive on warm themes).
    readonly property color studioOkDot: pal.isOmarchyLive ? Qt.color("#34D399") : pal.ok
    property bool diagnosticsCopied: false

    // Locale-aware numeric formatters reactive to live Omarchy language switches.
    function fmtNum(val, decimals) {
        var _langDep = win._lang
        return Number(val).toLocaleString(Qt.locale(), "f", decimals)
    }

    function fmtPercent(ratio) {
        return fmtNum(Math.round(ratio * 100), 0) + "%"
    }

    function fmtHz(hz) {
        return fmtNum(Math.round(hz), 0) + " Hz"
    }

    function fmtDb(db, decimals, signed) {
        var prefix = (signed && db > 0.001) ? "+" : ""
        return prefix + fmtNum(db, decimals) + " dB"
    }

    function fmtDbfs(db) {
        return fmtNum(db, 1) + " dBFS"
    }

    function setVizMode(nextMode) {
        var clamped = ((nextMode % 5) + 5) % 5
        win.vizMode = clamped
        if (backend && backend.preferredVizMode !== clamped)
            backend.preferredVizMode = clamped
    }

    function selectPalette(idx) {
        var clamped = ((idx % pal.paletteCount) + pal.paletteCount) % pal.paletteCount
        win.paletteIndex = clamped
        if (backend && backend.preferredPalette !== clamped)
            backend.preferredPalette = clamped
    }

    function isProfileHighlighted(id) {
        if (!backend)
            return false
        if (backend.bypassed)
            return backend.lastStudioProfile === id
        return backend.activeProfile === id
    }

    function activeLegacyDisplayName() {
        if (!backend)
            return qsTr("Legacy")
        switch (backend.activeProfile) {
        case "warm": return qsTr("Warm")
        case "warm-rich": return qsTr("Warm · Rich")
        case "warm-clear": return qsTr("Warm · Clear")
        case "balanced": return qsTr("Balanced")
        case "flat": return qsTr("Flat")
        case "off": return qsTr("Off (Raw)")
        default: return qsTr("More")
        }
    }

    onPaletteIndexChanged: {
        if (pal.paletteIndex !== win.paletteIndex)
            pal.select(win.paletteIndex)
    }

    Connections {
        target: backend
        function onPreferencesChanged() {
            if (backend.preferredPalette !== win.paletteIndex)
                win.paletteIndex = backend.preferredPalette
            if (backend.preferredVizMode !== win.vizMode)
                win.vizMode = backend.preferredVizMode
        }
    }

    StudioPalette {
        id: pal
        paletteIndex: win.paletteIndex
    }

    Timer {
        id: copiedResetTimer
        interval: 1600
        repeat: false
        onTriggered: win.diagnosticsCopied = false
    }

    // --- Keyboard-first application shortcuts ---
    Shortcut {
        sequence: "?"
        context: Qt.ApplicationShortcut
        enabled: !win.textInputFocused
        onActivated: win.helpVisible = !win.helpVisible
    }
    Shortcut {
        sequence: "Escape"
        context: Qt.ApplicationShortcut
        onActivated: {
            if (win.helpVisible)
                win.helpVisible = false
            else if (legacyPopup.visible)
                legacyPopup.close()
            else if (win.textInputFocused)
                presetNameField.focus = false
        }
    }
    Shortcut {
        sequence: "Q"
        context: Qt.ApplicationShortcut
        enabled: !win.textInputFocused
        onActivated: Qt.quit()
    }
    Shortcut {
        sequence: "Space"
        context: Qt.ApplicationShortcut
        enabled: !win.textInputFocused
        onActivated: if (backend) backend.toggleBypass()
    }
    Shortcut {
        sequence: "1"
        context: Qt.ApplicationShortcut
        enabled: !win.textInputFocused
        onActivated: if (backend) backend.switchProfile("studio-deep")
    }
    Shortcut {
        sequence: "2"
        context: Qt.ApplicationShortcut
        enabled: !win.textInputFocused
        onActivated: if (backend) backend.switchProfile("studio-spatial")
    }
    Shortcut {
        sequence: "3"
        context: Qt.ApplicationShortcut
        enabled: !win.textInputFocused
        onActivated: if (backend) backend.switchProfile("studio-ref")
    }
    Shortcut {
        sequence: "4"
        context: Qt.ApplicationShortcut
        enabled: !win.textInputFocused
        onActivated: if (backend) backend.switchProfile("studio-voice")
    }
    Shortcut {
        sequence: "V"
        context: Qt.ApplicationShortcut
        enabled: !win.textInputFocused
        onActivated: win.setVizMode((win.vizMode + 1) % 5)
    }
    Shortcut {
        sequence: "C"
        context: Qt.ApplicationShortcut
        enabled: !win.textInputFocused
        onActivated: win.selectPalette((win.paletteIndex + 1) % pal.paletteCount)
    }
    Shortcut {
        sequence: "D"
        context: Qt.ApplicationShortcut
        enabled: !win.textInputFocused
        onActivated: if (analyzer) analyzer.toggleDemoMode()
    }
    Shortcut {
        sequence: "M"
        context: Qt.ApplicationShortcut
        enabled: !win.textInputFocused
        onActivated: if (backend) backend.toggleSpeakerMute()
    }
    Shortcut {
        sequence: "R"
        context: Qt.ApplicationShortcut
        enabled: !win.textInputFocused && win.controlsEditable
        onActivated: if (backend) backend.resetToProfileDefaults()
    }
    Shortcut {
        sequences: [StandardKey.Undo]
        context: Qt.ApplicationShortcut
        enabled: !win.textInputFocused && backend && backend.canUndo
        onActivated: backend.undo()
    }
    Shortcut {
        sequences: [StandardKey.Redo]
        context: Qt.ApplicationShortcut
        enabled: !win.textInputFocused && backend && backend.canRedo
        onActivated: backend.redo()
    }

    // Layered GPU-accelerated atmospheric dual-bloom backdrop.
    StudioAmbientBackdrop {
        anchors.fill: parent
        studioPalette: pal
        bassEnergy: win.liveBassEnergy
        midEnergy: win.liveMidEnergy
        trebleEnergy: win.liveTrebleEnergy
        effectsEnabled: win.ambientEffects
        bypassed: backend ? backend.bypassed : false
        phase: win.qaStagePhase
    }

    // Right-to-left languages mirror the entire console cleanly.
    Item {
        id: mirroredRoot
        anchors.fill: parent
        LayoutMirroring.enabled: Qt.application.layoutDirection === Qt.RightToLeft
        LayoutMirroring.childrenInherit: true

        ColumnLayout {
            anchors.fill: parent
            anchors.leftMargin: 18
            anchors.rightMargin: 18
            anchors.topMargin: 12
            anchors.bottomMargin: 12
            spacing: 12

            // =================================================================
            // 1. SLEEK SINGLE TOP BAR (52px)
            // =================================================================
            RowLayout {
                Layout.fillWidth: true
                Layout.fillHeight: false
                Layout.preferredHeight: 52
                Layout.maximumHeight: 52
                spacing: 12

                // Left: Iconic aperture emblem + Studio Audio + Studio Ultra v2.0 pill
                StudioLogoMark {
                    Layout.preferredWidth: 36
                    Layout.preferredHeight: 36
                    studioPalette: pal
                    energy: win.liveBassEnergy
                    bypassed: backend ? backend.bypassed : false
                }

                ColumnLayout {
                    spacing: 2
                    Layout.alignment: Qt.AlignVCenter

                    RowLayout {
                        spacing: 10

                        Text {
                            text: qsTr("Studio Audio")
                            font.family: win.sansFont
                            font.pixelSize: 17
                            font.weight: Font.DemiBold
                            color: pal.fg
                        }

                        StudioStatusPill {
                            visible: win.width >= 880
                            text: "Studio Ultra v2.0"
                            monospace: true
                            fontSize: 10
                            horizontalPadding: 10
                            verticalPadding: 4
                            dotColor: backend && !backend.bypassed ? win.studioOkDot : pal.muted
                            primaryColor: pal.primary
                            secondaryColor: pal.secondary
                            accentTextColor: pal.onPrimary
                            surfaceColor: pal.panelFill
                            borderColor: pal.borderSubtle
                            glassTopColor: pal.glassTop
                            textColor: pal.fg
                            mutedColor: pal.textSecondary
                            cornerRadius: pal.pillRadius
                            sansFont: win.sansFont
                            monoFont: win.monoFont
                        }
                    }

                    Text {
                        visible: backend && backend.statusMessage.length > 0 && win.width >= 1000
                        text: backend ? backend.statusMessage : ""
                        font.family: win.sansFont
                        font.pixelSize: 10
                        color: pal.muted
                        elide: Text.ElideRight
                        Layout.maximumWidth: 320
                    }
                }

                Item { Layout.fillWidth: true }

                // Center-Right: Sleek 5-Orb Jewel Palette Switcher Pill (Shortcut C)
                Rectangle {
                    id: paletteStrip
                    implicitWidth: paletteRow.implicitWidth + 20
                    implicitHeight: 36
                    radius: height / 2
                    color: pal.panelFill
                    border.width: 1
                    border.color: pal.borderSubtle
                    Layout.alignment: Qt.AlignVCenter

                    // Top glass specular hairline
                    Rectangle {
                        anchors.top: parent.top
                        anchors.topMargin: 1
                        anchors.left: parent.left
                        anchors.right: parent.right
                        anchors.leftMargin: 14
                        anchors.rightMargin: 14
                        height: 1
                        color: pal.glassTop
                    }

                    Row {
                        id: paletteRow
                        anchors.centerIn: parent
                        spacing: 7

                        Repeater {
                            model: pal.palettes

                            delegate: Item {
                                id: swatchWrap
                                required property var modelData
                                readonly property bool selected: win.paletteIndex === modelData.index
                                width: 18
                                height: 18
                                anchors.verticalCenter: parent.verticalCenter

                                // Ambient active jewel bloom
                                Rectangle {
                                    visible: swatchWrap.selected
                                    anchors.centerIn: parent
                                    width: 22
                                    height: 22
                                    radius: 11
                                    color: Qt.rgba(Qt.color(modelData.primary).r,
                                                   Qt.color(modelData.primary).g,
                                                   Qt.color(modelData.primary).b, 0.24)
                                }

                                // Crisp active selection ring
                                Rectangle {
                                    anchors.centerIn: parent
                                    width: swatchWrap.selected ? 18 : 13
                                    height: width
                                    radius: width / 2
                                    color: "transparent"
                                    border.width: swatchWrap.selected ? 1.5 : 0
                                    border.color: pal.fg
                                    opacity: swatchWrap.selected ? 0.94 : 0.0
                                    Behavior on width { NumberAnimation { duration: 130; easing.type: Easing.OutCubic } }
                                }

                                // Dual-tone luminous jewel orb with specular highlight glint
                                Rectangle {
                                    anchors.centerIn: parent
                                    width: swatchWrap.selected ? 11 : (swatchMouse.containsMouse ? 12 : 10)
                                    height: width
                                    radius: width / 2
                                    border.width: 1
                                    border.color: Qt.rgba(1.0, 1.0, 1.0, 0.30)
                                    gradient: Gradient {
                                        GradientStop { position: 0.0; color: modelData.primary }
                                        GradientStop { position: 1.0; color: modelData.secondary }
                                    }
                                    Behavior on width { NumberAnimation { duration: 110 } }

                                    Rectangle {
                                        x: 2
                                        y: 2
                                        width: 3
                                        height: 3
                                        radius: 1.5
                                        color: Qt.rgba(1.0, 1.0, 1.0, 0.55)
                                    }
                                }

                                MouseArea {
                                    id: swatchMouse
                                    anchors.fill: parent
                                    anchors.margins: -3
                                    hoverEnabled: true
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: win.selectPalette(modelData.index)
                                }
                            }
                        }

                        Rectangle {
                            visible: win.width >= 960
                            width: 1
                            height: 14
                            anchors.verticalCenter: parent.verticalCenter
                            color: pal.borderSubtle
                        }

                        Text {
                            visible: win.width >= 960
                            text: pal.name
                            anchors.verticalCenter: parent.verticalCenter
                            font.family: win.sansFont
                            font.pixelSize: 11
                            font.weight: Font.Medium
                            color: pal.textSecondary
                        }
                    }
                }

                // Prominent Tactile Glowing DSP Active / Bypassed Pill (Space)
                StudioStatusPill {
                    id: bypassPill
                    Layout.alignment: Qt.AlignVCenter
                    Layout.preferredHeight: 36
                    text: backend && backend.bypassed ? qsTr("Bypassed") : qsTr("DSP Active")
                    shortcutHint: "Space"
                    active: backend ? !backend.bypassed : true
                    solidActive: true
                    glowActive: true
                    clickable: true
                    dotColor: backend && backend.bypassed ? pal.muted : pal.onPrimary
                    primaryColor: pal.primary
                    secondaryColor: pal.secondary
                    accentTextColor: pal.onPrimary
                    surfaceColor: pal.panelFill
                    borderColor: pal.borderSubtle
                    glassTopColor: pal.glassTop
                    textColor: pal.fg
                    mutedColor: pal.textSecondary
                    cornerRadius: pal.pillRadius
                    sansFont: win.sansFont
                    monoFont: win.monoFont
                    fontSize: 12
                    horizontalPadding: 14
                    verticalPadding: 7
                    onClicked: if (backend) backend.toggleBypass()
                }

                // Refined Pill Glass Utility Actions: Undo, Redo, Reset, Help (?)
                Rectangle {
                    implicitWidth: actionStripRow.implicitWidth + 10
                    implicitHeight: 36
                    radius: height / 2
                    color: pal.panelFill
                    border.width: 1
                    border.color: pal.borderSubtle
                    Layout.alignment: Qt.AlignVCenter

                    Rectangle {
                        anchors.top: parent.top
                        anchors.topMargin: 1
                        anchors.left: parent.left
                        anchors.right: parent.right
                        anchors.leftMargin: 12
                        anchors.rightMargin: 12
                        height: 1
                        color: pal.glassTop
                    }

                    Row {
                        id: actionStripRow
                        anchors.centerIn: parent
                        spacing: 3

                        // Undo (Ctrl+Z)
                        Rectangle {
                            width: 28
                            height: 28
                            radius: 14
                            color: undoMouse.containsMouse && undoMouse.enabled ? pal.panelElevated : "transparent"
                            opacity: backend && backend.canUndo ? 1.0 : 0.50
                            Behavior on color { ColorAnimation { duration: 110 } }

                            Text {
                                anchors.centerIn: parent
                                text: "↶"
                                font.family: win.sansFont
                                font.pixelSize: 16
                                color: pal.fg
                            }

                            MouseArea {
                                id: undoMouse
                                anchors.fill: parent
                                enabled: backend && backend.canUndo
                                hoverEnabled: true
                                cursorShape: enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
                                onClicked: backend.undo()
                            }
                        }

                        // Redo (Ctrl+Shift+Z)
                        Rectangle {
                            width: 28
                            height: 28
                            radius: 14
                            color: redoMouse.containsMouse && redoMouse.enabled ? pal.panelElevated : "transparent"
                            opacity: backend && backend.canRedo ? 1.0 : 0.50
                            Behavior on color { ColorAnimation { duration: 110 } }

                            Text {
                                anchors.centerIn: parent
                                text: "↷"
                                font.family: win.sansFont
                                font.pixelSize: 16
                                color: pal.fg
                            }

                            MouseArea {
                                id: redoMouse
                                anchors.fill: parent
                                enabled: backend && backend.canRedo
                                hoverEnabled: true
                                cursorShape: enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
                                onClicked: backend.redo()
                            }
                        }

                        // Reset profile defaults (R)
                        Rectangle {
                            width: 28
                            height: 28
                            radius: 14
                            color: resetMouse.containsMouse && resetMouse.enabled ? pal.panelElevated : "transparent"
                            opacity: win.controlsEditable ? 1.0 : 0.50
                            Behavior on color { ColorAnimation { duration: 110 } }

                            Text {
                                anchors.centerIn: parent
                                text: "↺"
                                font.family: win.sansFont
                                font.pixelSize: 13
                                color: pal.fg
                            }

                            MouseArea {
                                id: resetMouse
                                anchors.fill: parent
                                enabled: win.controlsEditable
                                hoverEnabled: true
                                cursorShape: enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
                                onClicked: backend.resetToProfileDefaults()
                            }
                        }

                        Rectangle {
                            width: 1
                            height: 14
                            anchors.verticalCenter: parent.verticalCenter
                            color: pal.borderSubtle
                        }

                        // Shortcuts Help (?)
                        Rectangle {
                            width: 28
                            height: 28
                            radius: 14
                            color: win.helpVisible
                                   ? pal.accentWashStrong
                                   : (helpMouse.containsMouse ? pal.panelElevated : "transparent")
                            border.width: win.helpVisible ? 1 : 0
                            border.color: pal.accentRim
                            Behavior on color { ColorAnimation { duration: 110 } }

                            Text {
                                anchors.centerIn: parent
                                text: "?"
                                font.family: win.monoFont
                                font.pixelSize: 12
                                font.weight: Font.DemiBold
                                color: win.helpVisible ? pal.primary : pal.fg
                            }

                            MouseArea {
                                id: helpMouse
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: win.helpVisible = !win.helpVisible
                            }
                        }
                    }
                }
            }

            // =================================================================
            // OPTIONAL ERROR BANNER (Reports real tool/device failures honestly)
            // =================================================================
            Rectangle {
                visible: backend && backend.errorBanner.length > 0
                Layout.fillWidth: true
                implicitHeight: visible ? errorRow.implicitHeight + 14 : 0
                radius: pal.controlRadius
                color: Qt.rgba(pal.danger.r, pal.danger.g, pal.danger.b, 0.16)
                border.width: 1
                border.color: Qt.rgba(pal.danger.r, pal.danger.g, pal.danger.b, 0.58)

                RowLayout {
                    id: errorRow
                    anchors.fill: parent
                    anchors.leftMargin: 14
                    anchors.rightMargin: 12
                    spacing: 10

                    Rectangle {
                        width: 7
                        height: 7
                        radius: 4
                        color: pal.danger
                    }

                    Text {
                        text: backend ? backend.errorBanner : ""
                        font.family: win.sansFont
                        font.pixelSize: 11
                        color: pal.fg
                        wrapMode: Text.WordWrap
                        Layout.fillWidth: true
                    }

                    StudioStatusPill {
                        text: qsTr("Dismiss")
                        clickable: true
                        primaryColor: pal.danger
                        surfaceColor: pal.panelElevated
                        borderColor: Qt.rgba(pal.danger.r, pal.danger.g, pal.danger.b, 0.50)
                        glassTopColor: pal.glassTop
                        textColor: pal.fg
                        mutedColor: pal.muted
                        cornerRadius: pal.pillRadius
                        sansFont: win.sansFont
                        monoFont: win.monoFont
                        onClicked: if (backend) backend.clearErrorBanner()
                    }
                }
            }

            // =================================================================
            // 2. REFINED SCULPTED PROFILE STRIP (64px)
            // =================================================================
            RowLayout {
                Layout.fillWidth: true
                Layout.fillHeight: false
                Layout.preferredHeight: 64
                Layout.maximumHeight: 64
                Layout.minimumHeight: 60
                spacing: 10

                StudioProfileCard {
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    profileId: "studio-deep"
                    title: qsTr("Studio Deep")
                    subtitle: qsTr("Deep punch & warm clarity")
                    shortcutKey: "1"
                    active: win.isProfileHighlighted("studio-deep")
                    bypassed: backend ? backend.bypassed : false
                    primaryColor: pal.primary
                    secondaryColor: pal.secondary
                    surfaceColor: pal.panelFill
                    surfaceElevatedColor: pal.panelElevated
                    borderColor: pal.borderSubtle
                    glassTopColor: pal.glassTop
                    glassSheenColor: pal.glassSheen
                    accentWashColor: pal.accentWash
                    accentRimColor: pal.accentRim
                    textColor: pal.fg
                    secondaryTextColor: pal.textSecondary
                    mutedColor: pal.muted
                    cornerRadius: pal.controlRadius
                    sansFont: win.sansFont
                    monoFont: win.monoFont
                    onClicked: if (backend) backend.switchProfile("studio-deep")
                }

                StudioProfileCard {
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    profileId: "studio-spatial"
                    title: qsTr("Studio Spatial")
                    subtitle: qsTr("Wide 3D cinema soundstage")
                    shortcutKey: "2"
                    active: win.isProfileHighlighted("studio-spatial")
                    bypassed: backend ? backend.bypassed : false
                    primaryColor: pal.primary
                    secondaryColor: pal.secondary
                    surfaceColor: pal.panelFill
                    surfaceElevatedColor: pal.panelElevated
                    borderColor: pal.borderSubtle
                    glassTopColor: pal.glassTop
                    glassSheenColor: pal.glassSheen
                    accentWashColor: pal.accentWash
                    accentRimColor: pal.accentRim
                    textColor: pal.fg
                    secondaryTextColor: pal.textSecondary
                    mutedColor: pal.muted
                    cornerRadius: pal.controlRadius
                    sansFont: win.sansFont
                    monoFont: win.monoFont
                    onClicked: if (backend) backend.switchProfile("studio-spatial")
                }

                StudioProfileCard {
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    profileId: "studio-ref"
                    title: qsTr("Studio Reference")
                    subtitle: qsTr("Flat studio monitor truth")
                    shortcutKey: "3"
                    active: win.isProfileHighlighted("studio-ref")
                    bypassed: backend ? backend.bypassed : false
                    primaryColor: pal.primary
                    secondaryColor: pal.secondary
                    surfaceColor: pal.panelFill
                    surfaceElevatedColor: pal.panelElevated
                    borderColor: pal.borderSubtle
                    glassTopColor: pal.glassTop
                    glassSheenColor: pal.glassSheen
                    accentWashColor: pal.accentWash
                    accentRimColor: pal.accentRim
                    textColor: pal.fg
                    secondaryTextColor: pal.textSecondary
                    mutedColor: pal.muted
                    cornerRadius: pal.controlRadius
                    sansFont: win.sansFont
                    monoFont: win.monoFont
                    onClicked: if (backend) backend.switchProfile("studio-ref")
                }

                StudioProfileCard {
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    profileId: "studio-voice"
                    title: qsTr("Studio Voice")
                    subtitle: qsTr("Crisp dialogue & vocal focus")
                    shortcutKey: "4"
                    active: win.isProfileHighlighted("studio-voice")
                    bypassed: backend ? backend.bypassed : false
                    primaryColor: pal.primary
                    secondaryColor: pal.secondary
                    surfaceColor: pal.panelFill
                    surfaceElevatedColor: pal.panelElevated
                    borderColor: pal.borderSubtle
                    glassTopColor: pal.glassTop
                    glassSheenColor: pal.glassSheen
                    accentWashColor: pal.accentWash
                    accentRimColor: pal.accentRim
                    textColor: pal.fg
                    secondaryTextColor: pal.textSecondary
                    mutedColor: pal.muted
                    cornerRadius: pal.controlRadius
                    sansFont: win.sansFont
                    monoFont: win.monoFont
                    onClicked: if (backend) backend.switchProfile("studio-voice")
                }

                // Sleek Smoked-Glass Legacy & Raw Profiles Dropdown Card
                Rectangle {
                    id: legacyButton
                    Layout.preferredWidth: 118
                    Layout.fillHeight: true
                    radius: pal.controlRadius
                    color: win.legacyProfileActive
                           ? pal.panelElevated
                           : (legacyBtnMouse.containsMouse ? pal.panelElevated : pal.panelFill)
                    border.width: 1
                    border.color: win.legacyProfileActive
                                  ? pal.accentRim
                                  : (legacyBtnMouse.containsMouse ? Qt.rgba(1.0, 1.0, 1.0, 0.22) : pal.borderSubtle)
                    clip: true

                    Behavior on color { ColorAnimation { duration: 130 } }
                    Behavior on border.color { ColorAnimation { duration: 130 } }

                    // Subtle concave upper glass sheen
                    Rectangle {
                        anchors.top: parent.top
                        anchors.left: parent.left
                        anchors.right: parent.right
                        height: parent.height * 0.5
                        gradient: Gradient {
                            GradientStop { position: 0.0; color: pal.glassSheen }
                            GradientStop { position: 1.0; color: "transparent" }
                        }
                    }

                    // Top specular hairline
                    Rectangle {
                        anchors.top: parent.top
                        anchors.topMargin: 1
                        anchors.left: parent.left
                        anchors.right: parent.right
                        anchors.leftMargin: pal.controlRadius
                        anchors.rightMargin: pal.controlRadius
                        height: 1
                        color: pal.glassTop
                    }

                    ColumnLayout {
                        anchors.fill: parent
                        anchors.leftMargin: 13
                        anchors.rightMargin: 11
                        anchors.topMargin: 11
                        anchors.bottomMargin: 10
                        spacing: 4

                        RowLayout {
                            Layout.fillWidth: true
                            Layout.fillHeight: false
                            spacing: 4

                            Text {
                                text: win.legacyProfileActive ? win.activeLegacyDisplayName() : qsTr("Legacy")
                                font.family: win.sansFont
                                font.pixelSize: 13
                                font.weight: win.legacyProfileActive ? Font.DemiBold : Font.Medium
                                color: win.legacyProfileActive ? pal.primary : pal.fg
                                elide: Text.ElideRight
                                Layout.fillWidth: true
                            }

                            Text {
                                text: legacyPopup.visible ? "▴" : "▾"
                                font.family: win.sansFont
                                font.pixelSize: 13
                                color: pal.textSecondary
                            }
                        }

                        Text {
                            text: qsTr("Raw & EQ")
                            font.family: win.sansFont
                            font.pixelSize: 11
                            color: pal.muted
                            elide: Text.ElideRight
                            Layout.fillWidth: true
                        }
                    }

                    MouseArea {
                        id: legacyBtnMouse
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: {
                            if (legacyPopup.visible)
                                legacyPopup.close()
                            else
                                legacyPopup.open()
                        }
                    }

                    Popup {
                        id: legacyPopup
                        y: parent.height + 6
                        x: parent.width - width
                        width: 214
                        padding: 8
                        modal: false
                        focus: true
                        closePolicy: Popup.CloseOnEscape | Popup.CloseOnPressOutsideParent

                        background: Rectangle {
                            radius: pal.cardRadius
                            color: Qt.rgba(pal.surfaceElevated.r, pal.surfaceElevated.g, pal.surfaceElevated.b, 0.96)
                            border.width: 1
                            border.color: pal.borderSubtle
                        }

                        contentItem: ColumnLayout {
                            spacing: 3

                            Text {
                                text: qsTr("LEGACY & RAW PROFILES")
                                font.family: win.monoFont
                                font.pixelSize: 9
                                font.weight: Font.DemiBold
                                font.letterSpacing: 0.9
                                color: pal.muted
                                Layout.leftMargin: 10
                                Layout.topMargin: 4
                                Layout.bottomMargin: 4
                            }

                            Repeater {
                                model: [
                                    { id: "warm", label: qsTr("Warm"), note: qsTr("Smooth bass lift") },
                                    { id: "warm-rich", label: qsTr("Warm · Rich"), note: qsTr("Fuller low mids") },
                                    { id: "warm-clear", label: qsTr("Warm · Clear"), note: qsTr("Warm with bright air") },
                                    { id: "balanced", label: qsTr("Balanced"), note: qsTr("Neutral EQ curve") },
                                    { id: "flat", label: qsTr("Flat"), note: qsTr("Minimal shaping") },
                                    { id: "off", label: qsTr("Off (Raw)"), note: qsTr("Direct hardware speakers") }
                                ]

                                delegate: Rectangle {
                                    required property var modelData
                                    readonly property bool selected: backend && backend.activeProfile === modelData.id
                                    Layout.fillWidth: true
                                    height: 38
                                    radius: pal.controlRadius - 2
                                    color: selected
                                           ? pal.accentWash
                                           : (rowMouse.containsMouse ? Qt.rgba(1.0, 1.0, 1.0, 0.06) : "transparent")
                                    border.width: selected ? 1 : 0
                                    border.color: pal.accentRim

                                    RowLayout {
                                        anchors.fill: parent
                                        anchors.leftMargin: 10
                                        anchors.rightMargin: 10
                                        spacing: 8

                                        Rectangle {
                                            width: 6
                                            height: 6
                                            radius: 3
                                            color: selected ? pal.primary : "transparent"
                                            border.width: selected ? 0 : 1
                                            border.color: pal.borderSubtle
                                        }

                                        ColumnLayout {
                                            Layout.fillWidth: true
                                            spacing: 1

                                            Text {
                                                text: modelData.label
                                                font.family: win.sansFont
                                                font.pixelSize: 11
                                                font.weight: selected ? Font.DemiBold : Font.Medium
                                                color: selected ? pal.primary : pal.fg
                                            }
                                            Text {
                                                text: modelData.note
                                                font.family: win.sansFont
                                                font.pixelSize: 10
                                                color: pal.muted
                                                elide: Text.ElideRight
                                                Layout.fillWidth: true
                                            }
                                        }
                                    }

                                    MouseArea {
                                        id: rowMouse
                                        anchors.fill: parent
                                        hoverEnabled: true
                                        cursorShape: Qt.PointingHandCursor
                                        onClicked: {
                                            legacyPopup.close()
                                            if (backend)
                                                backend.switchProfile(modelData.id)
                                        }
                                    }
                                }
                            }
                        }
                    }
                }
            }

            // =================================================================
            // 3. MAIN DUAL-PANE LIQUID-GLASS WORKSPACE (59% Left / 41% Right)
            // =================================================================
            RowLayout {
                Layout.fillWidth: true
                Layout.fillHeight: true
                spacing: 16

                // -------------------------------------------------------------
                // LEFT HERO CHAMBER (~59%): Visualizer Stage + Master + Status
                // -------------------------------------------------------------
                ColumnLayout {
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    Layout.preferredWidth: Math.round((mirroredRoot.width - 52) * 0.59)
                    spacing: 12

                    // A. UNIFIED DEEP-WELL SMOKED-GLASS VISUALIZER STAGE
                    Rectangle {
                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        Layout.minimumHeight: 280
                        radius: pal.cardRadius
                        color: pal.panelFill
                        border.width: 1
                        border.color: pal.borderSubtle
                        clip: true

                        // Soft upper liquid-glass sheen
                        Rectangle {
                            anchors.top: parent.top
                            anchors.left: parent.left
                            anchors.right: parent.right
                            height: 46
                            gradient: Gradient {
                                GradientStop { position: 0.0; color: pal.glassSheen }
                                GradientStop { position: 1.0; color: "transparent" }
                            }
                        }

                        // Specular top edge hairline
                        Rectangle {
                            anchors.top: parent.top
                            anchors.topMargin: 1
                            anchors.left: parent.left
                            anchors.right: parent.right
                            anchors.leftMargin: pal.cardRadius
                            anchors.rightMargin: pal.cardRadius
                            height: 1
                            color: pal.glassTop
                        }

                        ColumnLayout {
                            anchors.fill: parent
                            anchors.margins: 14
                            spacing: 10

                            // Single-row floating translucent visualization pill bar
                            StudioSpectrumBar {
                                id: spectrumBar
                                Layout.fillWidth: true
                                Layout.fillHeight: false
                                Layout.preferredHeight: implicitHeight
                                activeView: win.vizMode
                                audioAnalyzer: analyzer
                                studioPalette: pal
                                bypassed: backend ? backend.bypassed : false
                                sansFont: win.sansFont
                                monoFont: win.monoFont
                                onViewSelected: function(index) {
                                    win.setVizMode(index)
                                }
                            }

                            // Full-height living visualization canvas + segmented OLED meters
                            RowLayout {
                                Layout.fillWidth: true
                                Layout.fillHeight: true
                                spacing: 12

                                // Deep Recessed Acoustic Chamber
                                Rectangle {
                                    id: stageFrame
                                    Layout.fillWidth: true
                                    Layout.fillHeight: true
                                    radius: pal.controlRadius
                                    color: pal.panelWell
                                    border.width: 1
                                    border.color: pal.borderSubtle
                                    clip: true

                                    // Modes 0 (Aurora), 1 (OLED Bars), 4 (Phosphor Vectorscope)
                                    SpectrumItem {
                                        id: spectrumView
                                        anchors.fill: parent
                                        visible: spectrumBar.spectrumMode >= 0
                                        source: analyzer
                                        mode: Math.max(0, spectrumBar.spectrumMode)
                                        primaryColor: pal.primary
                                        secondaryColor: pal.secondary
                                        highlightColor: pal.highlight
                                        gridColor: pal.grid
                                        textColor: pal.textSecondary
                                        surfaceColor: pal.panelWell
                                        radius: pal.controlRadius
                                        bassDepth: backend ? backend.bassDepth : 1.0
                                        spatialXtc: backend ? backend.spatialXtc : 0.28
                                        bypassed: backend ? backend.bypassed : false
                                    }

                                    // Gentle floating glass invitation pill when audio is silent & Demo is off
                                    Rectangle {
                                        visible: spectrumView.visible
                                                 && analyzer && !analyzer.hasSignal && !analyzer.demoMode
                                        anchors.horizontalCenter: parent.horizontalCenter
                                        anchors.bottom: parent.bottom
                                        anchors.bottomMargin: 20
                                        implicitWidth: idleHintRow.implicitWidth + 24
                                        implicitHeight: 34
                                        radius: height / 2
                                        color: pal.panelElevated
                                        border.width: 1
                                        border.color: pal.borderSubtle

                                        Row {
                                            id: idleHintRow
                                            anchors.centerIn: parent
                                            spacing: 10

                                            Text {
                                                text: qsTr("Play audio to visualize live, or try Demo Wave")
                                                anchors.verticalCenter: parent.verticalCenter
                                                font.family: win.sansFont
                                                font.pixelSize: 11
                                                color: pal.textSecondary
                                            }

                                            StudioStatusPill {
                                                text: qsTr("Demo Wave")
                                                shortcutHint: "D"
                                                clickable: true
                                                active: true
                                                primaryColor: pal.secondary
                                                surfaceColor: pal.panelFill
                                                borderColor: pal.borderSubtle
                                                glassTopColor: pal.glassTop
                                                textColor: pal.fg
                                                mutedColor: pal.muted
                                                cornerRadius: pal.pillRadius
                                                sansFont: win.sansFont
                                                monoFont: win.monoFont
                                                fontSize: 10
                                                horizontalPadding: 9
                                                verticalPadding: 3
                                                onClicked: if (analyzer) analyzer.setDemoMode(true)
                                            }
                                        }
                                    }

                                    // Mode 2: Real 32,768-tap L/R FIR Curve + Live Translucent RTA
                                    ColumnLayout {
                                        anchors.fill: parent
                                        visible: win.vizMode === 2
                                        spacing: 0

                                        // Clean integrated translucent FIR header bar
                                        Item {
                                            Layout.fillWidth: true
                                            Layout.fillHeight: false
                                            Layout.preferredHeight: 36
                                            Layout.maximumHeight: 36

                                            Rectangle {
                                                anchors.bottom: parent.bottom
                                                anchors.left: parent.left
                                                anchors.right: parent.right
                                                anchors.leftMargin: 12
                                                anchors.rightMargin: 12
                                                height: 1
                                                color: pal.grid
                                            }

                                            RowLayout {
                                                anchors.fill: parent
                                                anchors.leftMargin: 12
                                                anchors.rightMargin: 10
                                                spacing: 8

                                                Text {
                                                    text: qsTr("Acoustic Response & L/R Calibration")
                                                    font.family: win.sansFont
                                                    font.pixelSize: 11
                                                    font.weight: Font.Medium
                                                    color: pal.textSecondary
                                                    elide: Text.ElideRight
                                                    Layout.fillWidth: true
                                                }

                                                StudioStatusPill {
                                                    visible: firCurve.hoverActive && firCurve.hoverFreqText.length > 0
                                                    text: firCurve.hoverFreqText + " · " + firCurve.hoverDbText
                                                    monospace: true
                                                    active: true
                                                    fontSize: 10
                                                    horizontalPadding: 9
                                                    verticalPadding: 3
                                                    primaryColor: pal.primary
                                                    surfaceColor: pal.panelFill
                                                    borderColor: pal.borderSubtle
                                                    glassTopColor: pal.glassTop
                                                    textColor: pal.fg
                                                    mutedColor: pal.muted
                                                    cornerRadius: pal.pillRadius
                                                    sansFont: win.sansFont
                                                    monoFont: win.monoFont
                                                }

                                                StudioStatusPill {
                                                    text: "L/R"
                                                    monospace: true
                                                    clickable: true
                                                    active: win.showRightChannel
                                                    fontSize: 10
                                                    horizontalPadding: 9
                                                    verticalPadding: 3
                                                    primaryColor: pal.secondary
                                                    surfaceColor: pal.panelFill
                                                    borderColor: pal.borderSubtle
                                                    glassTopColor: pal.glassTop
                                                    textColor: pal.fg
                                                    mutedColor: pal.textSecondary
                                                    cornerRadius: pal.pillRadius
                                                    sansFont: win.sansFont
                                                    monoFont: win.monoFont
                                                    onClicked: win.showRightChannel = !win.showRightChannel
                                                }

                                                StudioStatusPill {
                                                    text: qsTr("Crossover")
                                                    monospace: false
                                                    clickable: true
                                                    active: win.showCrossover
                                                    fontSize: 10
                                                    horizontalPadding: 10
                                                    verticalPadding: 3
                                                    primaryColor: pal.primary
                                                    surfaceColor: pal.panelFill
                                                    borderColor: pal.borderSubtle
                                                    glassTopColor: pal.glassTop
                                                    textColor: pal.fg
                                                    mutedColor: pal.textSecondary
                                                    cornerRadius: pal.pillRadius
                                                    sansFont: win.sansFont
                                                    monoFont: win.monoFont
                                                    onClicked: win.showCrossover = !win.showCrossover
                                                }
                                            }
                                        }

                                        FirCurveItem {
                                            id: firCurve
                                            Layout.fillWidth: true
                                            Layout.fillHeight: true
                                            source: analyzer
                                            profileId: backend ? backend.activeProfile : "studio-deep"
                                            bassDepth: backend ? backend.bassDepth : 1.0
                                            physicalBassHz: backend ? backend.physicalBassHz : 82.0
                                            warmthBody: backend ? backend.warmthBody : 1.0
                                            spatialXtc: backend ? backend.spatialXtc : 0.28
                                            stageDepth: backend ? backend.stageDepth : 0.85
                                            driveDb: backend ? backend.driveDb : 7.0
                                            ceilingDbfs: backend ? backend.ceilingDbfs : -0.8
                                            bypassed: backend ? backend.bypassed : false
                                            showCrossover: win.showCrossover
                                            showRightChannel: win.showRightChannel
                                            accentColor: pal.primary
                                            secondaryColor: pal.secondary
                                            gridColor: pal.grid
                                            textColor: pal.fg
                                            surfaceColor: pal.panelWell
                                            radius: pal.controlRadius
                                        }
                                    }

                                    // Mode 3: Interactive Sculptural 2.5D XPS 17 Soundstage
                                    StudioSoundstage {
                                        id: soundstageView
                                        anchors.fill: parent
                                        visible: win.vizMode === 3
                                        spatialXtc: backend ? backend.spatialXtc : 0.28
                                        stageDepth: backend ? backend.stageDepth : 0.85
                                        bassDepth: backend ? backend.bassDepth : 1.0
                                        warmthBody: backend ? backend.warmthBody : 1.0
                                        excursionGuard: backend ? backend.excursionGuard : true
                                        bypassed: backend ? backend.bypassed : false
                                        bassEnergy: win.liveBassEnergy
                                        midEnergy: win.liveMidEnergy
                                        stereoWidth: analyzer ? analyzer.stereoWidth : 0.0
                                        profileLabel: backend ? backend.activeProfileLabel : ""
                                        defaultSpatialXtc: backend ? backend.defaultValueFor("spatialXtc") : 0.28
                                        defaultStageDepth: backend ? backend.defaultValueFor("stageDepth") : 0.85
                                        interactive: win.controlsEditable
                                        animate: !win.qaStaticRender
                                        animationPhase: win.qaStagePhase
                                        primaryColor: pal.primary
                                        secondaryColor: pal.secondary
                                        highlightColor: pal.highlight
                                        gridColor: pal.grid
                                        textColor: pal.fg
                                        mutedColor: pal.textSecondary
                                        surfaceColor: pal.panelWell
                                        borderColor: "transparent"
                                        guardColor: win.studioOkDot
                                        radius: pal.controlRadius
                                        sansFont: win.sansFont
                                        monoFont: win.monoFont
                                        onSpatialXtcMoved: function(newValue) {
                                            if (backend && win.controlsEditable)
                                                backend.spatialXtc = newValue
                                        }
                                        onStageDepthMoved: function(newValue) {
                                            if (backend && win.controlsEditable)
                                                backend.stageDepth = newValue
                                        }
                                    }
                                }

                                // Sleek 30-Segment OLED Stereo Peak Meters (L / R)
                                StudioMeter {
                                    Layout.preferredWidth: 52
                                    Layout.fillHeight: true
                                    levelLeft: win.liveLevelLeft
                                    levelRight: win.liveLevelRight
                                    peakLeft: analyzer ? analyzer.peakLeft : 0.0
                                    peakRight: analyzer ? analyzer.peakRight : 0.0
                                    bypassed: backend ? backend.bypassed : false
                                    muted: backend ? backend.speakerMuted : false
                                    primaryColor: pal.primary
                                    secondaryColor: pal.secondary
                                    highlightColor: pal.highlight
                                    warnColor: pal.warn
                                    dangerColor: pal.danger
                                    surfaceColor: pal.panelWell
                                    borderColor: pal.borderSubtle
                                    textColor: pal.fg
                                    mutedColor: pal.muted
                                    cornerRadius: pal.controlRadius
                                    monoFont: win.monoFont
                                    segmentCount: 30
                                }
                            }
                        }
                    }

                    // B. CLEAN MASTER OUTPUT BAR (52px)
                    Rectangle {
                        Layout.fillWidth: true
                        Layout.fillHeight: false
                        Layout.preferredHeight: 52
                        Layout.maximumHeight: 52
                        radius: pal.cardRadius
                        color: pal.panelFill
                        border.width: 1
                        border.color: pal.borderSubtle
                        clip: true

                        Rectangle {
                            anchors.top: parent.top
                            anchors.topMargin: 1
                            anchors.left: parent.left
                            anchors.right: parent.right
                            anchors.leftMargin: pal.cardRadius
                            anchors.rightMargin: pal.cardRadius
                            height: 1
                            color: pal.glassTop
                        }

                        RowLayout {
                            anchors.fill: parent
                            anchors.leftMargin: 14
                            anchors.rightMargin: 16
                            spacing: 14

                            // Circular Smoked-Glass Mute Toggle (Shortcut M)
                            Rectangle {
                                id: muteBtn
                                Layout.preferredWidth: 36
                                Layout.preferredHeight: 36
                                radius: 18
                                color: backend && backend.speakerMuted
                                       ? Qt.rgba(pal.danger.r, pal.danger.g, pal.danger.b, 0.24)
                                       : (muteMouse.containsMouse ? pal.panelElevated : pal.panelWell)
                                border.width: 1
                                border.color: backend && backend.speakerMuted
                                              ? pal.danger
                                              : (muteMouse.containsMouse ? Qt.rgba(1.0, 1.0, 1.0, 0.24) : pal.borderSubtle)

                                Behavior on color { ColorAnimation { duration: 120 } }
                                Behavior on border.color { ColorAnimation { duration: 120 } }

                                Canvas {
                                    id: speakerIconCanvas
                                    anchors.centerIn: parent
                                    width: 18
                                    height: 18
                                    antialiasing: true
                                    property bool isMuted: backend ? backend.speakerMuted : false
                                    property color strokeColor: isMuted ? pal.danger : pal.fg
                                    property color accentStroke: pal.primary
                                    onIsMutedChanged: requestPaint()
                                    onStrokeColorChanged: requestPaint()
                                    onAccentStrokeChanged: requestPaint()
                                    Component.onCompleted: requestPaint()

                                    onPaint: {
                                        var ctx = getContext("2d")
                                        ctx.reset()
                                        ctx.clearRect(0, 0, width, height)
                                        ctx.strokeStyle = strokeColor
                                        ctx.fillStyle = strokeColor
                                        ctx.lineWidth = 1.6
                                        ctx.lineCap = "round"
                                        ctx.lineJoin = "round"

                                        ctx.beginPath()
                                        ctx.moveTo(2.5, 6.5)
                                        ctx.lineTo(5.8, 6.5)
                                        ctx.lineTo(9.5, 3.5)
                                        ctx.lineTo(9.5, 14.5)
                                        ctx.lineTo(5.8, 11.5)
                                        ctx.lineTo(2.5, 11.5)
                                        ctx.closePath()
                                        ctx.fill()

                                        if (isMuted) {
                                            ctx.beginPath()
                                            ctx.moveTo(12.2, 6.2)
                                            ctx.lineTo(16.2, 11.8)
                                            ctx.moveTo(16.2, 6.2)
                                            ctx.lineTo(12.2, 11.8)
                                            ctx.stroke()
                                        } else {
                                            ctx.strokeStyle = accentStroke
                                            ctx.beginPath()
                                            ctx.arc(9.8, 9.0, 3.2, -0.75, 0.75)
                                            ctx.stroke()
                                            ctx.beginPath()
                                            ctx.arc(9.8, 9.0, 5.8, -0.78, 0.78)
                                            ctx.stroke()
                                        }
                                    }
                                }

                                MouseArea {
                                    id: muteMouse
                                    anchors.fill: parent
                                    hoverEnabled: true
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: if (backend) backend.toggleSpeakerMute()
                                }
                            }

                            ColumnLayout {
                                spacing: 1
                                Layout.preferredWidth: 74

                                Text {
                                    text: qsTr("Speakers")
                                    font.family: win.sansFont
                                    font.pixelSize: 12
                                    font.weight: Font.DemiBold
                                    color: pal.fg
                                }
                                Text {
                                    text: backend && backend.speakerMuted ? qsTr("Muted") : qsTr("Master out")
                                    font.family: win.sansFont
                                    font.pixelSize: 10
                                    color: backend && backend.speakerMuted ? pal.danger : pal.muted
                                }
                            }

                            StudioSlider {
                                Layout.fillWidth: true
                                compact: true
                                from: 0
                                to: 100
                                stepSize: 1
                                defaultValue: 55
                                value: backend ? backend.speakerVolume : 55
                                muted: backend ? backend.speakerMuted : false
                                accentColor: pal.primary
                                secondaryColor: pal.secondary
                                surfaceColor: pal.panelWell
                                borderColor: pal.borderSubtle
                                textColor: pal.fg
                                mutedColor: pal.muted
                                cornerRadius: pal.pillRadius
                                sansFont: win.sansFont
                                monoFont: win.monoFont
                                onMoved: function(newValue) {
                                    if (backend)
                                        backend.setSpeakerVolume(Math.round(newValue))
                                }
                            }

                            // Bold tabular monospace percentage & dB readout
                            ColumnLayout {
                                spacing: 1
                                Layout.minimumWidth: 112
                                Layout.alignment: Qt.AlignVCenter

                                Text {
                                    Layout.alignment: Qt.AlignRight
                                    text: backend
                                          ? (win.fmtNum(backend.speakerVolume, 0) + "% · "
                                             + (backend.speakerVolume <= 0 || backend.speakerMuted
                                                ? "−∞ dB"
                                                : win.fmtDb(backend.speakerVolumeDb, 1, false)))
                                          : "55% · -15.6 dB"
                                    font.family: win.monoFont
                                    font.pixelSize: 13
                                    font.weight: Font.DemiBold
                                    color: backend && backend.speakerMuted ? pal.danger : pal.fg
                                }

                                Text {
                                    Layout.alignment: Qt.AlignRight
                                    text: qsTr("Press M to mute")
                                    font.family: win.sansFont
                                    font.pixelSize: 9
                                    color: pal.muted
                                }
                            }
                        }
                    }

                    // C. SINGLE UNIFIED HARDWARE STATUS CAPSULE (38px)
                    Rectangle {
                        Layout.fillWidth: true
                        Layout.fillHeight: false
                        Layout.preferredHeight: 38
                        Layout.maximumHeight: 38
                        radius: height / 2
                        color: pal.panelFill
                        border.width: 1
                        border.color: pal.borderSubtle
                        clip: true

                        Rectangle {
                            anchors.top: parent.top
                            anchors.topMargin: 1
                            anchors.left: parent.left
                            anchors.right: parent.right
                            anchors.leftMargin: 18
                            anchors.rightMargin: 18
                            height: 1
                            color: pal.glassTop
                        }

                        RowLayout {
                            anchors.fill: parent
                            anchors.leftMargin: 16
                            anchors.rightMargin: 16
                            spacing: 9

                            // Engine telemetry
                            Text {
                                text: "32k L/R FIR · " + win.fmtNum(backend ? backend.latencyMs : 14.3, 1) + " ms"
                                font.family: win.monoFont
                                font.pixelSize: 11
                                font.weight: Font.Medium
                                color: pal.fg
                                elide: Text.ElideRight
                            }

                            Text {
                                text: "·"
                                font.family: win.monoFont
                                font.pixelSize: 11
                                color: pal.muted
                                opacity: 0.55
                            }

                            // Pipeline telemetry (preserving live CLDR plural Xruns)
                            Text {
                                text: "S24_32LE · Q" + (backend ? backend.resampleQuality : 14) + " · "
                                      + qsTr("%n Xruns", "", backend ? backend.xrunCount : 0)
                                font.family: win.monoFont
                                font.pixelSize: 11
                                color: backend && backend.xrunCount > 0 ? pal.warn : pal.textSecondary
                                elide: Text.ElideRight
                                Layout.fillWidth: win.width < 1020
                            }

                            Text {
                                visible: win.width >= 1020
                                text: "·"
                                font.family: win.monoFont
                                font.pixelSize: 11
                                color: pal.muted
                                opacity: 0.55
                            }

                            // Amplifier driver version
                            Text {
                                visible: win.width >= 1020
                                text: backend ? String(backend.driverVersion).split(" · ")[0] : "RT1316"
                                font.family: win.monoFont
                                font.pixelSize: 11
                                color: pal.textSecondary
                                elide: Text.ElideRight
                                Layout.fillWidth: true
                            }

                            Item {
                                visible: win.width < 1020
                                Layout.fillWidth: true
                            }

                            // Live Protection status indicator with luminous green LED orb
                            RowLayout {
                                spacing: 7
                                Layout.alignment: Qt.AlignVCenter

                                Item {
                                    Layout.preferredWidth: 10
                                    Layout.preferredHeight: 10
                                    Layout.alignment: Qt.AlignVCenter

                                    Rectangle {
                                        anchors.centerIn: parent
                                        width: 12
                                        height: 12
                                        radius: 6
                                        color: backend && backend.excursionGuard
                                               ? Qt.rgba(win.studioOkDot.r, win.studioOkDot.g, win.studioOkDot.b, 0.30)
                                               : Qt.rgba(pal.warn.r, pal.warn.g, pal.warn.b, 0.30)
                                    }

                                    Rectangle {
                                        anchors.centerIn: parent
                                        width: 6
                                        height: 6
                                        radius: 3
                                        color: backend && backend.excursionGuard ? win.studioOkDot : pal.warn
                                    }
                                }

                                Text {
                                    text: backend && backend.excursionGuard
                                          ? qsTr("Cone Guard On")
                                          : qsTr("Cone Guard Off")
                                    font.family: win.sansFont
                                    font.pixelSize: 11
                                    font.weight: Font.DemiBold
                                    color: backend && backend.excursionGuard ? pal.fg : pal.warn
                                }
                            }
                        }
                    }
                }

                // -------------------------------------------------------------
                // RIGHT MASTERING CONSOLE (~41%): Cohesive Smoked-Glass Rack
                // -------------------------------------------------------------
                Rectangle {
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    Layout.preferredWidth: Math.round((mirroredRoot.width - 52) * 0.41)
                    Layout.minimumWidth: 360
                    radius: pal.cardRadius
                    color: pal.panelFill
                    border.width: 1
                    border.color: pal.borderSubtle
                    clip: true

                    // Soft upper liquid-glass sheen
                    Rectangle {
                        anchors.top: parent.top
                        anchors.left: parent.left
                        anchors.right: parent.right
                        height: 46
                        gradient: Gradient {
                            GradientStop { position: 0.0; color: pal.glassSheen }
                            GradientStop { position: 1.0; color: "transparent" }
                        }
                    }

                    // Specular top edge hairline
                    Rectangle {
                        anchors.top: parent.top
                        anchors.topMargin: 1
                        anchors.left: parent.left
                        anchors.right: parent.right
                        anchors.leftMargin: pal.cardRadius
                        anchors.rightMargin: pal.cardRadius
                        height: 1
                        color: pal.glassTop
                    }

                    ColumnLayout {
                        anchors.fill: parent
                        anchors.leftMargin: 16
                        anchors.rightMargin: 16
                        anchors.topMargin: 14
                        anchors.bottomMargin: 14
                        spacing: 12

                        // Sleek Pill Segmented Tab Bar with Animated Sliding Accent Pill
                        Rectangle {
                            id: rackTabBar
                            Layout.fillWidth: true
                            Layout.preferredHeight: 36
                            radius: height / 2
                            color: pal.panelWell
                            border.width: 1
                            border.color: pal.borderSubtle
                            clip: true

                            // Top glass specular hairline
                            Rectangle {
                                anchors.top: parent.top
                                anchors.topMargin: 1
                                anchors.left: parent.left
                                anchors.right: parent.right
                                anchors.leftMargin: 14
                                anchors.rightMargin: 14
                                height: 1
                                color: pal.glassTop
                            }

                            // Smoothly sliding luminous active tab pill
                            Rectangle {
                                id: tabActivePill
                                readonly property Item targetTab: (tabRepeater.count > win.activeTab && win.activeTab >= 0)
                                                                  ? tabRepeater.itemAt(win.activeTab)
                                                                  : null
                                visible: targetTab !== null && width > 4
                                y: 3
                                height: parent.height - 6
                                x: targetTab ? (tabRow.x + targetTab.x) : 3
                                width: targetTab ? targetTab.width : 0
                                radius: height / 2
                                color: pal.panelElevated
                                border.width: 1
                                border.color: pal.accentRim

                                Behavior on x {
                                    enabled: !win.qaStaticRender
                                    NumberAnimation { duration: 150; easing.type: Easing.OutCubic }
                                }
                                Behavior on width {
                                    enabled: !win.qaStaticRender
                                    NumberAnimation { duration: 150; easing.type: Easing.OutCubic }
                                }

                                // Soft luminous accent wash inside active pill
                                Rectangle {
                                    anchors.fill: parent
                                    radius: parent.radius
                                    color: pal.accentWash
                                }

                                // Fine jewel crown filament along top of active tab pill
                                Rectangle {
                                    anchors.top: parent.top
                                    anchors.topMargin: 1
                                    anchors.left: parent.left
                                    anchors.right: parent.right
                                    anchors.leftMargin: Math.min(parent.height * 0.55, parent.width * 0.25)
                                    anchors.rightMargin: Math.min(parent.height * 0.55, parent.width * 0.25)
                                    height: 1.2
                                    radius: 0.6
                                    gradient: Gradient {
                                        orientation: Gradient.Horizontal
                                        GradientStop { position: 0.0; color: pal.primary }
                                        GradientStop { position: 0.5; color: pal.highlight }
                                        GradientStop { position: 1.0; color: pal.secondary }
                                    }
                                }
                            }

                            RowLayout {
                                id: tabRow
                                anchors.fill: parent
                                anchors.margins: 3
                                spacing: 3

                                Repeater {
                                    id: tabRepeater
                                    model: [
                                        { idx: 0, label: qsTr("Tuning") },
                                        { idx: 1, label: qsTr("Apps") },
                                        { idx: 2, label: qsTr("Presets & System") }
                                    ]

                                    delegate: Item {
                                        id: tabBtn
                                        required property var modelData
                                        readonly property bool selected: win.activeTab === modelData.idx
                                        Layout.fillWidth: true
                                        Layout.fillHeight: true

                                        // Subtle hover pill wash on inactive tabs
                                        Rectangle {
                                            visible: !tabBtn.selected && tabMouse.containsMouse
                                            anchors.fill: parent
                                            radius: height / 2
                                            color: Qt.rgba(1.0, 1.0, 1.0, 0.06)
                                        }

                                        Row {
                                            anchors.centerIn: parent
                                            spacing: 6

                                            Text {
                                                text: tabBtn.modelData.label
                                                anchors.verticalCenter: parent.verticalCenter
                                                font.family: win.sansFont
                                                font.pixelSize: 11
                                                font.weight: tabBtn.selected ? Font.DemiBold : Font.Medium
                                                color: tabBtn.selected
                                                       ? pal.fg
                                                       : (tabMouse.containsMouse ? pal.fg : pal.textSecondary)
                                                Behavior on color { ColorAnimation { duration: 110 } }
                                            }

                                            // Live active app counter badge pill
                                            Rectangle {
                                                visible: tabBtn.modelData.idx === 1 && backend && backend.appStreams.length > 0
                                                anchors.verticalCenter: parent.verticalCenter
                                                implicitWidth: Math.max(18, appCountText.implicitWidth + 10)
                                                implicitHeight: 16
                                                radius: 8
                                                color: pal.accentWashStrong
                                                border.width: 1
                                                border.color: Qt.rgba(pal.primary.r, pal.primary.g, pal.primary.b, 0.40)

                                                Text {
                                                    id: appCountText
                                                    anchors.centerIn: parent
                                                    text: backend ? String(backend.appStreams.length) : "0"
                                                    font.family: win.monoFont
                                                    font.pixelSize: 9
                                                    font.weight: Font.DemiBold
                                                    color: pal.primary
                                                }
                                            }
                                        }

                                        MouseArea {
                                            id: tabMouse
                                            anchors.fill: parent
                                            hoverEnabled: true
                                            cursorShape: Qt.PointingHandCursor
                                            onClicked: {
                                                win.activeTab = tabBtn.modelData.idx
                                                if (tabBtn.modelData.idx === 1 && backend)
                                                    backend.refreshAppStreams()
                                            }
                                        }
                                    }
                                }
                            }
                        }

                        // =====================================================
                        // TAB 0: TUNING (Sculptural 80px Knobs + Glass Faders)
                        // =====================================================
                        Flickable {
                            visible: win.activeTab === 0
                            Layout.fillWidth: true
                            Layout.fillHeight: true
                            contentWidth: width
                            contentHeight: tuningColumn.implicitHeight
                            clip: true
                            boundsBehavior: Flickable.StopAtBounds

                            ColumnLayout {
                                id: tuningColumn
                                width: parent.width
                                spacing: 6

                                // Contextual notice when Bypassed or on a Legacy profile
                                Rectangle {
                                    visible: !win.controlsEditable
                                    Layout.fillWidth: true
                                    implicitHeight: noticeText.implicitHeight + 14
                                    radius: pal.controlRadius
                                    color: Qt.rgba(pal.warn.r, pal.warn.g, pal.warn.b, 0.13)
                                    border.width: 1
                                    border.color: Qt.rgba(pal.warn.r, pal.warn.g, pal.warn.b, 0.42)

                                    Text {
                                        id: noticeText
                                        anchors.fill: parent
                                        anchors.margins: 7
                                        horizontalAlignment: Text.AlignHCenter
                                        wrapMode: Text.WordWrap
                                        text: backend && backend.bypassed
                                              ? qsTr("DSP is bypassed — press Space to resume live tuning")
                                              : qsTr("Select a Studio profile (1–4) to adjust live DSP knobs")
                                        font.family: win.sansFont
                                        font.pixelSize: 10
                                        color: pal.fg
                                    }
                                }

                                // --- Group 1: BASS & WARMTH (3 Flagship 80px Rotary Knobs) ---
                                RowLayout {
                                    Layout.fillWidth: true

                                    Text {
                                        text: qsTr("BASS & WARMTH")
                                        font.family: win.monoFont
                                        font.pixelSize: 10
                                        font.weight: Font.DemiBold
                                        font.letterSpacing: 1.1
                                        color: pal.muted
                                    }

                                    Item { Layout.fillWidth: true }

                                    Text {
                                        text: qsTr("Double-click to reset")
                                        font.family: win.sansFont
                                        font.pixelSize: 10
                                        color: pal.muted
                                        opacity: 0.78
                                    }
                                }

                                RowLayout {
                                    Layout.fillWidth: true
                                    spacing: 8

                                    StudioKnob {
                                        Layout.fillWidth: true
                                        dialSize: 80
                                        label: qsTr("Bass Depth")
                                        subtitle: qsTr("Low-end weight")
                                        from: 0.0
                                        to: 1.5
                                        stepSize: 0.01
                                        value: backend ? backend.bassDepth : 1.0
                                        defaultValue: backend ? backend.defaultValueFor("bassDepth") : 1.0
                                        displayValue: win.fmtPercent(value)
                                        enabled: win.controlsEditable
                                        animateTransitions: !win.qaStaticRender
                                        accentColor: pal.primary
                                        secondaryColor: pal.secondary
                                        highlightColor: pal.highlight
                                        surfaceColor: pal.surfaceElevated
                                        borderColor: pal.border
                                        textColor: pal.fg
                                        mutedColor: pal.muted
                                        sansFont: win.sansFont
                                        monoFont: win.monoFont
                                        onMoved: function(newValue) { if (backend) backend.bassDepth = newValue }
                                    }

                                    StudioKnob {
                                        Layout.fillWidth: true
                                        dialSize: 80
                                        label: qsTr("Low-End Reach")
                                        subtitle: qsTr("Woofer floor")
                                        from: 65.0
                                        to: 180.0
                                        stepSize: 1.0
                                        value: backend ? backend.physicalBassHz : 82.0
                                        defaultValue: backend ? backend.defaultValueFor("physicalBassHz") : 82.0
                                        displayValue: win.fmtHz(value)
                                        enabled: win.controlsEditable
                                        animateTransitions: !win.qaStaticRender
                                        accentColor: pal.primary
                                        secondaryColor: pal.secondary
                                        highlightColor: pal.highlight
                                        surfaceColor: pal.surfaceElevated
                                        borderColor: pal.border
                                        textColor: pal.fg
                                        mutedColor: pal.muted
                                        sansFont: win.sansFont
                                        monoFont: win.monoFont
                                        onMoved: function(newValue) { if (backend) backend.physicalBassHz = newValue }
                                    }

                                    StudioKnob {
                                        Layout.fillWidth: true
                                        dialSize: 80
                                        label: qsTr("Warmth & Body")
                                        subtitle: qsTr("Richness & fullness")
                                        from: 0.0
                                        to: 1.5
                                        stepSize: 0.01
                                        value: backend ? backend.warmthBody : 1.0
                                        defaultValue: backend ? backend.defaultValueFor("warmthBody") : 1.0
                                        displayValue: win.fmtPercent(value)
                                        enabled: win.controlsEditable
                                        animateTransitions: !win.qaStaticRender
                                        accentColor: pal.primary
                                        secondaryColor: pal.secondary
                                        highlightColor: pal.highlight
                                        surfaceColor: pal.surfaceElevated
                                        borderColor: pal.border
                                        textColor: pal.fg
                                        mutedColor: pal.muted
                                        sansFont: win.sansFont
                                        monoFont: win.monoFont
                                        onMoved: function(newValue) { if (backend) backend.warmthBody = newValue }
                                    }
                                }

                                Rectangle {
                                    Layout.fillWidth: true
                                    Layout.topMargin: 1
                                    Layout.bottomMargin: 1
                                    height: 1
                                    color: pal.grid
                                }

                                // --- Group 2: SOUNDSTAGE (2 Symmetrically Centered 80px Knobs) ---
                                RowLayout {
                                    Layout.fillWidth: true

                                    Text {
                                        text: qsTr("SOUNDSTAGE")
                                        font.family: win.monoFont
                                        font.pixelSize: 10
                                        font.weight: Font.DemiBold
                                        font.letterSpacing: 1.1
                                        color: pal.muted
                                    }

                                    Item { Layout.fillWidth: true }

                                    StudioStatusPill {
                                        text: qsTr("Sculpt in 3D")
                                        clickable: true
                                        active: win.vizMode === 3
                                        fontSize: 10
                                        horizontalPadding: 11
                                        verticalPadding: 4
                                        primaryColor: pal.secondary
                                        surfaceColor: pal.panelElevated
                                        borderColor: pal.borderSubtle
                                        glassTopColor: pal.glassTop
                                        textColor: pal.fg
                                        mutedColor: pal.textSecondary
                                        cornerRadius: pal.pillRadius
                                        sansFont: win.sansFont
                                        monoFont: win.monoFont
                                        onClicked: win.setVizMode(3)
                                    }
                                }

                                RowLayout {
                                    Layout.fillWidth: true
                                    spacing: 12

                                    Item {
                                        Layout.preferredWidth: Math.round(tuningColumn.width * 0.13)
                                        Layout.minimumWidth: 12
                                    }

                                    StudioKnob {
                                        Layout.fillWidth: true
                                        dialSize: 80
                                        label: qsTr("3D Width (XTC)")
                                        subtitle: qsTr("Wide stereo hologram")
                                        from: 0.0
                                        to: 1.0
                                        stepSize: 0.01
                                        value: backend ? backend.spatialXtc : 0.28
                                        defaultValue: backend ? backend.defaultValueFor("spatialXtc") : 0.28
                                        displayValue: win.fmtPercent(value)
                                        enabled: win.controlsEditable
                                        animateTransitions: !win.qaStaticRender
                                        accentColor: pal.secondary
                                        secondaryColor: pal.highlight
                                        highlightColor: pal.highlight
                                        surfaceColor: pal.surfaceElevated
                                        borderColor: pal.border
                                        textColor: pal.fg
                                        mutedColor: pal.muted
                                        sansFont: win.sansFont
                                        monoFont: win.monoFont
                                        onMoved: function(newValue) { if (backend) backend.spatialXtc = newValue }
                                    }

                                    StudioKnob {
                                        Layout.fillWidth: true
                                        dialSize: 80
                                        label: qsTr("Room Depth")
                                        subtitle: qsTr("Front-to-back space")
                                        from: 0.0
                                        to: 1.5
                                        stepSize: 0.01
                                        value: backend ? backend.stageDepth : 0.85
                                        defaultValue: backend ? backend.defaultValueFor("stageDepth") : 0.85
                                        displayValue: win.fmtPercent(value)
                                        enabled: win.controlsEditable
                                        animateTransitions: !win.qaStaticRender
                                        accentColor: pal.secondary
                                        secondaryColor: pal.highlight
                                        highlightColor: pal.highlight
                                        surfaceColor: pal.surfaceElevated
                                        borderColor: pal.border
                                        textColor: pal.fg
                                        mutedColor: pal.muted
                                        sansFont: win.sansFont
                                        monoFont: win.monoFont
                                        onMoved: function(newValue) { if (backend) backend.stageDepth = newValue }
                                    }

                                    Item {
                                        Layout.preferredWidth: Math.round(tuningColumn.width * 0.13)
                                        Layout.minimumWidth: 12
                                    }
                                }

                                Rectangle {
                                    Layout.fillWidth: true
                                    Layout.topMargin: 1
                                    Layout.bottomMargin: 1
                                    height: 1
                                    color: pal.grid
                                }

                                // --- Group 3: DYNAMICS & PROTECTION ---
                                Text {
                                    text: qsTr("DYNAMICS & PROTECTION")
                                    font.family: win.monoFont
                                    font.pixelSize: 10
                                    font.weight: Font.DemiBold
                                    font.letterSpacing: 1.1
                                    color: pal.muted
                                }

                                StudioSlider {
                                    Layout.fillWidth: true
                                    label: qsTr("Mastering Drive")
                                    subtitle: qsTr("Smooth loudness energy before peak limiting")
                                    from: 0.0
                                    to: 12.0
                                    stepSize: 0.1
                                    value: backend ? backend.driveDb : 7.0
                                    defaultValue: backend ? backend.defaultValueFor("driveDb") : 7.0
                                    displayValue: win.fmtDb(value, 1, true)
                                    enabled: win.controlsEditable
                                    accentColor: pal.primary
                                    secondaryColor: pal.secondary
                                    surfaceColor: pal.panelWell
                                    borderColor: pal.borderSubtle
                                    textColor: pal.fg
                                    mutedColor: pal.muted
                                    cornerRadius: pal.pillRadius
                                    sansFont: win.sansFont
                                    monoFont: win.monoFont
                                    onMoved: function(newValue) { if (backend) backend.driveDb = newValue }
                                }

                                StudioSlider {
                                    Layout.fillWidth: true
                                    label: qsTr("Peak Ceiling")
                                    subtitle: qsTr("Maximum true-peak headroom to amplifier")
                                    from: -9.0
                                    to: -0.3
                                    stepSize: 0.1
                                    value: backend ? backend.ceilingDbfs : -0.8
                                    defaultValue: backend ? backend.defaultValueFor("ceilingDbfs") : -0.8
                                    displayValue: win.fmtDbfs(value)
                                    enabled: win.controlsEditable
                                    accentColor: pal.primary
                                    secondaryColor: pal.highlight
                                    surfaceColor: pal.panelWell
                                    borderColor: pal.borderSubtle
                                    textColor: pal.fg
                                    mutedColor: pal.muted
                                    cornerRadius: pal.pillRadius
                                    sansFont: win.sansFont
                                    monoFont: win.monoFont
                                    onMoved: function(newValue) { if (backend) backend.ceilingDbfs = newValue }
                                }

                                // Clean pill-styled Speaker Cone Guard row with custom glowing jewel switch
                                Rectangle {
                                    Layout.fillWidth: true
                                    implicitHeight: 44
                                    radius: pal.controlRadius
                                    color: pal.panelWell
                                    border.width: 1
                                    border.color: backend && backend.excursionGuard
                                                  ? Qt.rgba(pal.primary.r, pal.primary.g, pal.primary.b, 0.32)
                                                  : pal.borderSubtle
                                    opacity: win.controlsEditable ? 1.0 : 0.45

                                    RowLayout {
                                        anchors.fill: parent
                                        anchors.leftMargin: 13
                                        anchors.rightMargin: 12
                                        spacing: 10

                                        ColumnLayout {
                                            Layout.fillWidth: true
                                            spacing: 1

                                            Text {
                                                text: qsTr("Speaker Cone Guard")
                                                font.family: win.sansFont
                                                font.pixelSize: 12
                                                font.weight: Font.Medium
                                                color: pal.fg
                                            }
                                            Text {
                                                text: qsTr("Protects woofers from over-excursion")
                                                font.family: win.sansFont
                                                font.pixelSize: 10
                                                color: pal.muted
                                                elide: Text.ElideRight
                                                Layout.fillWidth: true
                                            }
                                        }

                                        // Custom glowing Liquid-Glass jewel toggle switch
                                        Item {
                                            id: guardSwitchWrap
                                            readonly property bool checked: backend ? backend.excursionGuard : true
                                            Layout.preferredWidth: 46
                                            Layout.preferredHeight: 24
                                            Layout.alignment: Qt.AlignVCenter

                                            // Soft luminous outer halo when active
                                            Rectangle {
                                                visible: guardSwitchWrap.checked
                                                anchors.fill: parent
                                                anchors.margins: -3
                                                radius: 15
                                                color: Qt.rgba(pal.primary.r, pal.primary.g, pal.primary.b,
                                                               guardMouse.containsMouse ? 0.30 : 0.20)
                                                Behavior on color { ColorAnimation { duration: 140 } }
                                            }

                                            // Sculpted switch track
                                            Rectangle {
                                                id: guardTrack
                                                anchors.fill: parent
                                                radius: height / 2
                                                color: guardSwitchWrap.checked ? pal.primary : pal.surface
                                                border.width: 1
                                                border.color: guardSwitchWrap.checked
                                                              ? Qt.rgba(1.0, 1.0, 1.0, 0.26)
                                                              : pal.borderSubtle
                                                clip: true
                                                Behavior on color { ColorAnimation { duration: 140 } }

                                                // Jewel luminous gradient overlay when ON
                                                Rectangle {
                                                    anchors.fill: parent
                                                    radius: parent.radius
                                                    opacity: guardSwitchWrap.checked ? 1.0 : 0.0
                                                    Behavior on opacity { NumberAnimation { duration: 140 } }
                                                    gradient: Gradient {
                                                        orientation: Gradient.Horizontal
                                                        GradientStop { position: 0.0; color: pal.primary }
                                                        GradientStop { position: 1.0; color: pal.secondary }
                                                    }
                                                }

                                                // Subtle upper glass sheen inside track
                                                Rectangle {
                                                    anchors.top: parent.top
                                                    anchors.left: parent.left
                                                    anchors.right: parent.right
                                                    height: parent.height * 0.45
                                                    radius: parent.radius
                                                    color: Qt.rgba(1.0, 1.0, 1.0, guardSwitchWrap.checked ? 0.16 : 0.05)
                                                }
                                            }

                                            // Brushed pearl thumb with drop shadow
                                            Rectangle {
                                                width: 18
                                                height: 18
                                                radius: 9
                                                anchors.verticalCenter: parent.verticalCenter
                                                anchors.verticalCenterOffset: 1
                                                x: guardSwitchWrap.checked ? (parent.width - width - 3) : 3
                                                color: Qt.rgba(0.0, 0.0, 0.0, 0.35)
                                                Behavior on x {
                                                    enabled: !win.qaStaticRender
                                                    NumberAnimation { duration: 150; easing.type: Easing.OutCubic }
                                                }
                                            }

                                            Rectangle {
                                                width: 18
                                                height: 18
                                                radius: 9
                                                anchors.verticalCenter: parent.verticalCenter
                                                x: guardSwitchWrap.checked ? (parent.width - width - 3) : 3
                                                color: guardSwitchWrap.checked ? "#F8FAFC" : pal.textSecondary
                                                border.width: 1
                                                border.color: guardSwitchWrap.checked
                                                              ? Qt.rgba(1.0, 1.0, 1.0, 0.90)
                                                              : Qt.rgba(1.0, 1.0, 1.0, 0.18)
                                                Behavior on x {
                                                    enabled: !win.qaStaticRender
                                                    NumberAnimation { duration: 150; easing.type: Easing.OutCubic }
                                                }
                                                Behavior on color { ColorAnimation { duration: 140 } }
                                            }

                                            MouseArea {
                                                id: guardMouse
                                                anchors.fill: parent
                                                anchors.margins: -4
                                                enabled: win.controlsEditable
                                                hoverEnabled: true
                                                cursorShape: enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
                                                onClicked: {
                                                    if (backend)
                                                        backend.excursionGuard = !backend.excursionGuard
                                                }
                                            }
                                        }
                                    }
                                }
                            }
                        }

                        // =====================================================
                        // TAB 1: APPS (Per-App Safe 0–100% Playback Mixer)
                        // =====================================================
                        ColumnLayout {
                            visible: win.activeTab === 1
                            Layout.fillWidth: true
                            Layout.fillHeight: true
                            spacing: 12

                            RowLayout {
                                Layout.fillWidth: true
                                spacing: 10

                                ColumnLayout {
                                    Layout.fillWidth: true
                                    spacing: 2

                                    Text {
                                        text: qsTr("ACTIVE AUDIO APPS")
                                        font.family: win.monoFont
                                        font.pixelSize: 10
                                        font.weight: Font.DemiBold
                                        font.letterSpacing: 1.1
                                        color: pal.muted
                                    }
                                    Text {
                                        text: qsTr("Capped safely at 100% to prevent digital clipping")
                                        font.family: win.sansFont
                                        font.pixelSize: 10
                                        color: pal.textSecondary
                                        elide: Text.ElideRight
                                        Layout.fillWidth: true
                                    }
                                }

                                StudioStatusPill {
                                    text: qsTr("Refresh")
                                    clickable: true
                                    primaryColor: pal.primary
                                    surfaceColor: pal.panelElevated
                                    borderColor: pal.borderSubtle
                                    glassTopColor: pal.glassTop
                                    textColor: pal.fg
                                    mutedColor: pal.textSecondary
                                    cornerRadius: pal.pillRadius
                                    sansFont: win.sansFont
                                    monoFont: win.monoFont
                                    onClicked: if (backend) backend.refreshAppStreams()
                                }
                            }

                            // Active app stream list
                            ListView {
                                id: appListView
                                visible: backend && backend.appStreams.length > 0
                                Layout.fillWidth: true
                                Layout.fillHeight: true
                                clip: true
                                spacing: 10
                                model: backend ? backend.appStreams : []

                                // Delegate is a full-width Item per omarchy-app ListView rule.
                                delegate: Item {
                                    required property var modelData
                                    width: appListView.width
                                    height: 76

                                    Rectangle {
                                        anchors.fill: parent
                                        radius: pal.controlRadius
                                        color: pal.panelWell
                                        border.width: 1
                                        border.color: modelData.muted
                                                      ? Qt.rgba(pal.danger.r, pal.danger.g, pal.danger.b, 0.45)
                                                      : pal.borderSubtle
                                        clip: true

                                        Rectangle {
                                            anchors.top: parent.top
                                            anchors.topMargin: 1
                                            anchors.left: parent.left
                                            anchors.right: parent.right
                                            anchors.leftMargin: pal.controlRadius
                                            anchors.rightMargin: pal.controlRadius
                                            height: 1
                                            color: pal.glassTop
                                        }

                                        ColumnLayout {
                                            anchors.fill: parent
                                            anchors.leftMargin: 14
                                            anchors.rightMargin: 14
                                            anchors.topMargin: 10
                                            anchors.bottomMargin: 10
                                            spacing: 6

                                            RowLayout {
                                                Layout.fillWidth: true
                                                spacing: 8

                                                Text {
                                                    text: modelData.appName && modelData.appName.length > 0
                                                          ? modelData.appName
                                                          : qsTr("Audio Stream")
                                                    font.family: win.sansFont
                                                    font.pixelSize: 13
                                                    font.weight: Font.DemiBold
                                                    color: pal.fg
                                                    elide: Text.ElideRight
                                                    Layout.fillWidth: true
                                                }

                                                Text {
                                                    visible: modelData.name && modelData.name !== modelData.appName
                                                    text: modelData.name
                                                    font.family: win.sansFont
                                                    font.pixelSize: 10
                                                    color: pal.muted
                                                    elide: Text.ElideRight
                                                    Layout.maximumWidth: 150
                                                }

                                                Text {
                                                    text: modelData.muted
                                                          ? qsTr("Muted")
                                                          : (win.fmtNum(modelData.volumePct, 0) + "%")
                                                    font.family: win.monoFont
                                                    font.pixelSize: 12
                                                    font.weight: Font.DemiBold
                                                    color: modelData.muted ? pal.danger : pal.primary
                                                }
                                            }

                                            RowLayout {
                                                Layout.fillWidth: true
                                                spacing: 10

                                                StudioStatusPill {
                                                    text: modelData.muted ? qsTr("Unmute") : qsTr("Mute")
                                                    clickable: true
                                                    active: modelData.muted
                                                    fontSize: 10
                                                    horizontalPadding: 10
                                                    verticalPadding: 3
                                                    primaryColor: pal.danger
                                                    surfaceColor: pal.panelElevated
                                                    borderColor: pal.borderSubtle
                                                    glassTopColor: pal.glassTop
                                                    textColor: pal.fg
                                                    mutedColor: pal.textSecondary
                                                    cornerRadius: pal.pillRadius
                                                    sansFont: win.sansFont
                                                    monoFont: win.monoFont
                                                    onClicked: if (backend) backend.toggleAppMute(modelData.index)
                                                }

                                                StudioSlider {
                                                    Layout.fillWidth: true
                                                    compact: true
                                                    from: 0
                                                    to: 100
                                                    stepSize: 1
                                                    defaultValue: 100
                                                    value: modelData.volumePct
                                                    muted: modelData.muted
                                                    accentColor: pal.primary
                                                    secondaryColor: pal.secondary
                                                    surfaceColor: pal.panelFill
                                                    borderColor: pal.borderSubtle
                                                    textColor: pal.fg
                                                    mutedColor: pal.muted
                                                    cornerRadius: pal.pillRadius
                                                    sansFont: win.sansFont
                                                    monoFont: win.monoFont
                                                    onMoved: function(newValue) {
                                                        if (backend)
                                                            backend.setAppVolume(modelData.index, Math.round(newValue))
                                                    }
                                                }
                                            }
                                        }
                                    }
                                }
                            }

                            // Clean empty state when no apps are playing
                            Item {
                                visible: !backend || backend.appStreams.length === 0
                                Layout.fillWidth: true
                                Layout.fillHeight: true

                                ColumnLayout {
                                    anchors.centerIn: parent
                                    width: Math.min(parent.width - 36, 300)
                                    spacing: 12

                                    StudioLogoMark {
                                        Layout.alignment: Qt.AlignHCenter
                                        Layout.preferredWidth: 48
                                        Layout.preferredHeight: 48
                                        studioPalette: pal
                                        bypassed: true
                                        opacity: 0.72
                                    }

                                    Text {
                                        Layout.fillWidth: true
                                        horizontalAlignment: Text.AlignHCenter
                                        wrapMode: Text.WordWrap
                                        text: qsTr("No apps are currently playing audio")
                                        font.family: win.sansFont
                                        font.pixelSize: 13
                                        font.weight: Font.DemiBold
                                        color: pal.fg
                                    }

                                    Text {
                                        Layout.fillWidth: true
                                        horizontalAlignment: Text.AlignHCenter
                                        wrapMode: Text.WordWrap
                                        text: qsTr("Start music, video, or a browser tab to balance per-app volume safely here.")
                                        font.family: win.sansFont
                                        font.pixelSize: 11
                                        lineHeight: 1.4
                                        color: pal.textSecondary
                                    }
                                }
                            }
                        }

                        // =====================================================
                        // TAB 2: PRESETS & SYSTEM (Custom Presets + Diagnostics)
                        // =====================================================
                        Flickable {
                            visible: win.activeTab === 2
                            Layout.fillWidth: true
                            Layout.fillHeight: true
                            contentWidth: width
                            contentHeight: systemColumn.implicitHeight
                            clip: true
                            boundsBehavior: Flickable.StopAtBounds

                            ColumnLayout {
                                id: systemColumn
                                width: parent.width
                                spacing: 12

                                // --- Save Custom Tuning Preset ---
                                Text {
                                    text: qsTr("CUSTOM PRESETS")
                                    font.family: win.monoFont
                                    font.pixelSize: 10
                                    font.weight: Font.DemiBold
                                    font.letterSpacing: 1.1
                                    color: pal.muted
                                }

                                RowLayout {
                                    Layout.fillWidth: true
                                    spacing: 10

                                    // Floating-label Material TextField styled with rounded smoked glass
                                    TextField {
                                        id: presetNameField
                                        Layout.fillWidth: true
                                        Layout.preferredHeight: 42
                                        leftPadding: 14
                                        rightPadding: 14
                                        topPadding: 8
                                        bottomPadding: 8
                                        placeholderText: qsTr("Preset name")
                                        font.family: win.sansFont
                                        font.pixelSize: 12
                                        color: pal.fg
                                        placeholderTextColor: pal.muted
                                        Material.theme: Material.Dark
                                        Material.accent: pal.primary
                                        Material.roundedScale: Material.MediumScale

                                        background: Rectangle {
                                            radius: pal.controlRadius
                                            color: pal.panelWell
                                            border.width: 1
                                            border.color: presetNameField.activeFocus ? pal.accentRim : pal.borderSubtle
                                            Behavior on border.color { ColorAnimation { duration: 130 } }
                                        }

                                        onAccepted: {
                                            if (text.trim().length > 0 && backend) {
                                                if (backend.saveUserPreset(text.trim()))
                                                    text = ""
                                            }
                                        }
                                    }

                                    StudioStatusPill {
                                        Layout.preferredHeight: 38
                                        text: qsTr("Save")
                                        clickable: presetNameField.text.trim().length > 0
                                        active: presetNameField.text.trim().length > 0
                                        solidActive: true
                                        glowActive: true
                                        primaryColor: pal.primary
                                        secondaryColor: pal.secondary
                                        accentTextColor: pal.onPrimary
                                        surfaceColor: pal.panelElevated
                                        borderColor: pal.borderSubtle
                                        glassTopColor: pal.glassTop
                                        textColor: pal.fg
                                        mutedColor: pal.textSecondary
                                        cornerRadius: pal.pillRadius
                                        sansFont: win.sansFont
                                        monoFont: win.monoFont
                                        horizontalPadding: 16
                                        verticalPadding: 8
                                        opacity: clickable ? 1.0 : 0.45
                                        onClicked: {
                                            if (backend && presetNameField.text.trim().length > 0) {
                                                if (backend.saveUserPreset(presetNameField.text.trim()))
                                                    presetNameField.text = ""
                                            }
                                        }
                                    }
                                }

                                // Saved preset smoked-glass rows
                                ColumnLayout {
                                    Layout.fillWidth: true
                                    spacing: 7
                                    visible: backend && backend.userPresets.length > 0

                                    Repeater {
                                        model: backend ? backend.userPresets : []

                                        delegate: Rectangle {
                                            required property var modelData
                                            Layout.fillWidth: true
                                            height: 42
                                            radius: pal.controlRadius
                                            color: presetRowMouse.containsMouse ? pal.panelElevated : pal.panelWell
                                            border.width: 1
                                            border.color: presetRowMouse.containsMouse
                                                          ? pal.accentRim
                                                          : pal.borderSubtle

                                            Behavior on color { ColorAnimation { duration: 120 } }
                                            Behavior on border.color { ColorAnimation { duration: 120 } }

                                            RowLayout {
                                                anchors.fill: parent
                                                anchors.leftMargin: 14
                                                anchors.rightMargin: 10
                                                spacing: 8

                                                Text {
                                                    text: modelData.name
                                                    font.family: win.sansFont
                                                    font.pixelSize: 12
                                                    font.weight: Font.Medium
                                                    color: pal.fg
                                                    elide: Text.ElideRight
                                                    Layout.fillWidth: true
                                                }

                                                // Subtle profile pill tag
                                                Rectangle {
                                                    visible: modelData.profile && String(modelData.profile).length > 0
                                                    implicitWidth: profTagText.implicitWidth + 12
                                                    implicitHeight: 20
                                                    radius: 10
                                                    color: Qt.rgba(1.0, 1.0, 1.0, 0.05)
                                                    border.width: 1
                                                    border.color: pal.borderSubtle

                                                    Text {
                                                        id: profTagText
                                                        anchors.centerIn: parent
                                                        text: modelData.profile ? String(modelData.profile) : ""
                                                        font.family: win.monoFont
                                                        font.pixelSize: 9
                                                        color: pal.textSecondary
                                                    }
                                                }

                                                StudioStatusPill {
                                                    text: qsTr("Load")
                                                    clickable: true
                                                    active: true
                                                    fontSize: 10
                                                    horizontalPadding: 10
                                                    verticalPadding: 3
                                                    primaryColor: pal.primary
                                                    surfaceColor: pal.panelFill
                                                    borderColor: pal.borderSubtle
                                                    glassTopColor: pal.glassTop
                                                    textColor: pal.fg
                                                    mutedColor: pal.textSecondary
                                                    cornerRadius: pal.pillRadius
                                                    sansFont: win.sansFont
                                                    monoFont: win.monoFont
                                                    onClicked: if (backend) backend.loadUserPreset(modelData.name)
                                                }

                                                Rectangle {
                                                    width: 24
                                                    height: 24
                                                    radius: 12
                                                    color: delMouse.containsMouse
                                                           ? Qt.rgba(pal.danger.r, pal.danger.g, pal.danger.b, 0.24)
                                                           : "transparent"

                                                    Text {
                                                        anchors.centerIn: parent
                                                        text: "×"
                                                        font.family: win.sansFont
                                                        font.pixelSize: 14
                                                        color: delMouse.containsMouse ? pal.danger : pal.muted
                                                    }

                                                    MouseArea {
                                                        id: delMouse
                                                        anchors.fill: parent
                                                        hoverEnabled: true
                                                        cursorShape: Qt.PointingHandCursor
                                                        onClicked: if (backend) backend.deleteUserPreset(modelData.name)
                                                    }
                                                }
                                            }

                                            MouseArea {
                                                id: presetRowMouse
                                                anchors.fill: parent
                                                z: -1
                                                hoverEnabled: true
                                                cursorShape: Qt.PointingHandCursor
                                                onClicked: if (backend) backend.loadUserPreset(modelData.name)
                                            }
                                        }
                                    }
                                }

                                Text {
                                    visible: !backend || backend.userPresets.length === 0
                                    Layout.fillWidth: true
                                    wrapMode: Text.WordWrap
                                    text: qsTr("No custom presets saved yet. Dial in your sound and save a snapshot above.")
                                    font.family: win.sansFont
                                    font.pixelSize: 11
                                    color: pal.textSecondary
                                }

                                Rectangle {
                                    Layout.fillWidth: true
                                    height: 1
                                    color: pal.grid
                                }

                                // --- Live Hardware & Driver Diagnostics ---
                                RowLayout {
                                    Layout.fillWidth: true
                                    spacing: 8

                                    Text {
                                        text: qsTr("SYSTEM DIAGNOSTICS")
                                        font.family: win.monoFont
                                        font.pixelSize: 10
                                        font.weight: Font.DemiBold
                                        font.letterSpacing: 1.1
                                        color: pal.muted
                                        Layout.fillWidth: true
                                    }

                                    StudioStatusPill {
                                        text: qsTr("Refresh")
                                        clickable: true
                                        fontSize: 10
                                        horizontalPadding: 10
                                        verticalPadding: 4
                                        primaryColor: pal.secondary
                                        surfaceColor: pal.panelElevated
                                        borderColor: pal.borderSubtle
                                        glassTopColor: pal.glassTop
                                        textColor: pal.fg
                                        mutedColor: pal.textSecondary
                                        cornerRadius: pal.pillRadius
                                        sansFont: win.sansFont
                                        monoFont: win.monoFont
                                        onClicked: if (backend) backend.refreshAll()
                                    }

                                    StudioStatusPill {
                                        text: win.diagnosticsCopied ? qsTr("Copied") : qsTr("Copy Diagnostics")
                                        clickable: true
                                        active: win.diagnosticsCopied
                                        fontSize: 10
                                        horizontalPadding: 11
                                        verticalPadding: 4
                                        primaryColor: win.diagnosticsCopied ? win.studioOkDot : pal.primary
                                        surfaceColor: pal.panelElevated
                                        borderColor: pal.borderSubtle
                                        glassTopColor: pal.glassTop
                                        textColor: pal.fg
                                        mutedColor: pal.textSecondary
                                        cornerRadius: pal.pillRadius
                                        sansFont: win.sansFont
                                        monoFont: win.monoFont
                                        onClicked: {
                                            if (backend) {
                                                backend.copyDiagnostics()
                                                win.diagnosticsCopied = true
                                                copiedResetTimer.restart()
                                            }
                                        }
                                    }
                                }

                                // Structured crisp aligned diagnostics table card
                                Rectangle {
                                    Layout.fillWidth: true
                                    implicitHeight: diagColumn.implicitHeight + 22
                                    radius: pal.controlRadius
                                    color: pal.panelWell
                                    border.width: 1
                                    border.color: pal.borderSubtle
                                    clip: true

                                    Rectangle {
                                        anchors.top: parent.top
                                        anchors.topMargin: 1
                                        anchors.left: parent.left
                                        anchors.right: parent.right
                                        anchors.leftMargin: pal.controlRadius
                                        anchors.rightMargin: pal.controlRadius
                                        height: 1
                                        color: pal.glassTop
                                    }

                                    ColumnLayout {
                                        id: diagColumn
                                        anchors.fill: parent
                                        anchors.leftMargin: 14
                                        anchors.rightMargin: 14
                                        anchors.topMargin: 11
                                        anchors.bottomMargin: 11
                                        spacing: 0

                                        Repeater {
                                            model: [
                                                { k: qsTr("Engine"), v: backend ? backend.engineVersion : "Studio Ultra v2.0" },
                                                { k: qsTr("FIR Kernels"), v: backend ? backend.firSummary : "32,768-tap L/R" },
                                                { k: qsTr("Latency"), v: win.fmtNum(backend ? backend.latencyMs : 14.3, 1) + " ms" },
                                                { k: qsTr("Audio Format"), v: backend ? backend.sampleFormat : "48 kHz · S24_32LE" },
                                                { k: qsTr("Resampler"), v: "Q" + (backend ? backend.resampleQuality : 14) + " · " + (backend ? backend.rtIsolation : "P-Core 0–11") },
                                                { k: qsTr("Amplifier"), v: backend ? backend.driverVersion : "RT1316" },
                                                { k: qsTr("Crossover"), v: backend ? backend.crossoverStatus : "LR4 2.3 kHz" },
                                                { k: qsTr("IPC4 Guard"), v: backend ? backend.ipc4Status : "IPC4" },
                                                { k: qsTr("Thermal Model"), v: backend ? backend.coilTempText : "" }
                                            ]

                                            delegate: ColumnLayout {
                                                required property var modelData
                                                required property int index
                                                Layout.fillWidth: true
                                                spacing: 0

                                                RowLayout {
                                                    Layout.fillWidth: true
                                                    Layout.preferredHeight: 26
                                                    spacing: 10

                                                    Text {
                                                        Layout.preferredWidth: 104
                                                        text: modelData.k
                                                        font.family: win.sansFont
                                                        font.pixelSize: 11
                                                        color: pal.muted
                                                        elide: Text.ElideRight
                                                    }

                                                    Text {
                                                        Layout.fillWidth: true
                                                        text: modelData.v
                                                        font.family: win.monoFont
                                                        font.pixelSize: 10
                                                        color: pal.fg
                                                        elide: Text.ElideRight
                                                    }
                                                }

                                                Rectangle {
                                                    visible: index < 8
                                                    Layout.fillWidth: true
                                                    height: 1
                                                    color: pal.grid
                                                }
                                            }
                                        }
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }

        // =====================================================================
        // 4. FROSTED GLASS KEYBOARD SHORTCUTS OVERLAY (? / Esc)
        // =====================================================================
        StudioHelpOverlay {
            anchors.fill: parent
            shown: win.helpVisible
            bgColor: pal.bg
            surfaceColor: pal.surface
            surfaceElevatedColor: pal.panelElevated
            borderColor: pal.borderSubtle
            glassTopColor: pal.glassTop
            glassSheenColor: pal.glassSheen
            accentRimColor: pal.accentRim
            primaryColor: pal.primary
            secondaryColor: pal.secondary
            textColor: pal.fg
            secondaryTextColor: pal.textSecondary
            mutedColor: pal.muted
            cornerRadius: pal.cardRadius
            sansFont: win.sansFont
            monoFont: win.monoFont
            onCloseRequested: win.helpVisible = false
        }
    }
}
