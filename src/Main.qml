import QtQuick
import QtQuick.Controls
import QtQuick.Controls.Material
import QtQuick.Layouts
import QtQuick.Shapes
import QtQuick.Window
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

    Material.theme: pal.isDark ? Material.Dark : Material.Light
    Material.accent: pal.primary
    Material.background: pal.bg
    Material.foreground: pal.fg
    Material.roundedScale: Material.MediumScale

    // Context property aliases (prevent child property shadowing)
    readonly property var audioAnalyzer: (typeof analyzer !== "undefined" && analyzer) ? analyzer : null
    readonly property var appearanceCatalog: (typeof themeCatalog !== "undefined" && themeCatalog) ? themeCatalog : null

    // Public UI state properties (directly controllable from keyboard & offscreen QA harnesses)
    property int activeTab: 0         // 0=Tuning, 1=Apps, 2=Presets, 3=Style
    property int vizMode: backend ? Math.max(0, Math.min(5, backend.preferredVizMode)) : 0
    property int paletteIndex: 0
    property bool appearanceVisible: false
    property int appearanceTab: 0     // 0=Palette, 1=Grading, 2=Surfaces, 3=3D & Visuals, 4=Blueprints
    property bool helpVisible: false
    property bool showCrossover: true
    property bool showRightChannel: true
    property bool ambientEffects: true
    property bool qaStaticRender: false
    property real qaStagePhase: 0.36
    property bool _initialized: false

    readonly property string sansFont: "Inter"
    readonly property string monoFont: "JetBrainsMono Nerd Font"
    readonly property string _lang: (typeof translator !== "undefined" && translator) ? translator.language : "en"
    readonly property bool textInputFocused: presetNameField.activeFocus || appearanceStudio.textInputFocused
    readonly property real liveLevelLeft: Math.max(backend ? backend.levelLeft : 0.0,
                                                   audioAnalyzer ? audioAnalyzer.levelLeft : 0.0)
    readonly property real liveLevelRight: Math.max(backend ? backend.levelRight : 0.0,
                                                    audioAnalyzer ? audioAnalyzer.levelRight : 0.0)
    readonly property real liveBassEnergy: audioAnalyzer ? audioAnalyzer.bassEnergy : 0.0
    readonly property real liveMidEnergy: audioAnalyzer ? audioAnalyzer.midEnergy : 0.0
    readonly property real liveTrebleEnergy: audioAnalyzer ? audioAnalyzer.trebleEnergy : 0.0
    readonly property bool controlsEditable: backend ? (backend.isStudioProfile && !backend.bypassed) : false
    readonly property bool legacyProfileActive: backend ? (!backend.isStudioProfile && !backend.bypassed) : false
    readonly property color studioOkDot: pal.isOmarchyLive ? Qt.color("#34D399") : pal.ok
    property bool diagnosticsCopied: false

    // Responsive Density & Font Scale metrics driven by Appearance Engine
    readonly property int outerPad: pal.uiDensity === 0 ? 12 : (pal.uiDensity === 2 ? 22 : 18)
    readonly property int outerVPad: pal.uiDensity === 0 ? 8 : (pal.uiDensity === 2 ? 16 : 12)
    readonly property int gapUnit: pal.uiDensity === 0 ? 8 : (pal.uiDensity === 2 ? 15 : 12)
    readonly property int paneGap: pal.uiDensity === 0 ? 12 : (pal.uiDensity === 2 ? 20 : 16)
    readonly property int innerPad: pal.uiDensity === 0 ? 10 : (pal.uiDensity === 2 ? 18 : 14)
    readonly property int knobDiameter: pal.uiDensity === 0 ? 74 : (pal.uiDensity === 2 ? 84 : 80)
    readonly property bool showGlassSheen: pal.materialPreset !== 1 && pal.materialPreset !== 2

    function fs(basePx) {
        return Math.max(8, Math.round(basePx * pal.fontScale))
    }

    // Locale-aware numeric formatters reactive to live Omarchy language switches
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
        var clamped = ((Math.floor(nextMode) % 6) + 6) % 6
        win.vizMode = clamped
        if (backend && backend.preferredVizMode !== clamped)
            backend.preferredVizMode = clamped
    }

    function selectPalette(idx) {
        var clamped = ((Math.floor(idx) % pal.paletteCount) + pal.paletteCount) % pal.paletteCount
        win.paletteIndex = clamped
        pal.select(clamped)
        if (backend && backend.preferredPalette !== clamped)
            backend.preferredPalette = clamped
    }

    function selectTheme(id) {
        return pal.selectById(id)
    }

    function seed3dDemo() {
        if (terrain3dLoader.item && typeof terrain3dLoader.item.seedDemo === "function")
            terrain3dLoader.item.seedDemo()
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

    function _syncWindowLifecycle() {
        var isHidden = !win.visible
                       || win.visibility === Window.Hidden
                       || win.visibility === Window.Minimized
                       || Qt.application.state === Qt.ApplicationSuspended
                       || Qt.application.state === Qt.ApplicationHidden
        var activeNow = !isHidden
        if (win.audioAnalyzer && typeof win.audioAnalyzer.setWindowVisible === "function")
            win.audioAnalyzer.setWindowVisible(activeNow)
        if (backend && typeof backend.setWindowActive === "function")
            backend.setWindowActive(activeNow)
    }

    Component.onCompleted: {
        win._initialized = true
        win._syncWindowLifecycle()
    }

    onVisibleChanged: win._syncWindowLifecycle()
    onVisibilityChanged: win._syncWindowLifecycle()

    onPaletteIndexChanged: {
        if (win._initialized && pal.paletteIndex !== win.paletteIndex)
            pal.select(win.paletteIndex)
    }

    onQaStaticRenderChanged: {
        if (win.qaStaticRender)
            win.seed3dDemo()
    }

    Connections {
        target: Qt.application
        function onStateChanged() {
            win._syncWindowLifecycle()
        }
    }

    Connections {
        target: backend
        function onPreferencesChanged() {
            if (backend.preferredVizMode !== win.vizMode)
                win.vizMode = Math.max(0, Math.min(5, backend.preferredVizMode))
        }
    }

    StudioPalette {
        id: pal
        catalogSource: win.appearanceCatalog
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
            else if (win.appearanceVisible)
                win.appearanceVisible = false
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
        onActivated: win.setVizMode((win.vizMode + 1) % 6)
    }
    Shortcut {
        sequence: "C"
        context: Qt.ApplicationShortcut
        enabled: !win.textInputFocused
        onActivated: pal.cycle()
    }
    Shortcut {
        sequences: ["A", ","]
        context: Qt.ApplicationShortcut
        enabled: !win.textInputFocused
        onActivated: win.appearanceVisible = !win.appearanceVisible
    }
    Shortcut {
        sequence: "D"
        context: Qt.ApplicationShortcut
        enabled: !win.textInputFocused
        onActivated: if (win.audioAnalyzer) win.audioAnalyzer.toggleDemoMode()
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
        enabled: !win.textInputFocused && win.controlsEditable && !win.appearanceVisible
        onActivated: if (backend) backend.resetToProfileDefaults()
    }
    Shortcut {
        sequences: [StandardKey.Undo]
        context: Qt.ApplicationShortcut
        enabled: !win.textInputFocused
        onActivated: {
            if (win.appearanceVisible && win.appearanceCatalog && win.appearanceCatalog.canUndo)
                win.appearanceCatalog.undo()
            else if (backend && backend.canUndo)
                backend.undo()
        }
    }
    Shortcut {
        sequences: [StandardKey.Redo]
        context: Qt.ApplicationShortcut
        enabled: !win.textInputFocused
        onActivated: {
            if (win.appearanceVisible && win.appearanceCatalog && win.appearanceCatalog.canRedo)
                win.appearanceCatalog.redo()
            else if (backend && backend.canRedo)
                backend.redo()
        }
    }

    // 4-Mode Pure GPU Shader Backdrop (Aurora / Spotlight / Tech Grid / Pure Solid)
    StudioAmbientBackdrop {
        anchors.fill: parent
        studioPalette: pal
        bassEnergy: win.liveBassEnergy
        midEnergy: win.liveMidEnergy
        trebleEnergy: win.liveTrebleEnergy
        effectsEnabled: win.ambientEffects
        bypassed: backend ? backend.bypassed : false
        animate: !win.qaStaticRender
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
            anchors.leftMargin: win.outerPad
            anchors.rightMargin: win.outerPad
            anchors.topMargin: win.outerVPad
            anchors.bottomMargin: win.outerVPad
            spacing: win.gapUnit

            // =================================================================
            // 1. SLEEK SINGLE TOP BAR (52px standard / 42px compact header)
            // =================================================================
            RowLayout {
                Layout.fillWidth: true
                Layout.fillHeight: false
                Layout.preferredHeight: pal.compactHeader ? 42 : 52
                Layout.maximumHeight: pal.compactHeader ? 42 : 52
                spacing: 10

                // Left: Pure-GPU Aperture Emblem + Studio Audio + Studio Ultra v2.0 pill
                StudioLogoMark {
                    Layout.preferredWidth: pal.compactHeader ? 30 : 36
                    Layout.preferredHeight: pal.compactHeader ? 30 : 36
                    studioPalette: pal
                    energy: win.liveBassEnergy
                    bypassed: backend ? backend.bypassed : false
                }

                ColumnLayout {
                    spacing: 2
                    Layout.alignment: Qt.AlignVCenter

                    RowLayout {
                        spacing: 9

                        Text {
                            text: qsTr("Studio Audio")
                            font.family: win.sansFont
                            font.pixelSize: win.fs(pal.compactHeader ? 15 : 17)
                            font.weight: Font.DemiBold
                            color: pal.fg
                        }

                        StudioStatusPill {
                            visible: win.width >= 900
                            text: "Studio Ultra v2.0"
                            monospace: true
                            fontSize: win.fs(10)
                            horizontalPadding: 9
                            verticalPadding: pal.compactHeader ? 3 : 4
                            dotColor: backend && !backend.bypassed ? win.studioOkDot : pal.muted
                            studioPalette: pal
                            sansFont: win.sansFont
                            monoFont: win.monoFont
                        }
                    }

                    Text {
                        visible: !pal.compactHeader && backend && backend.statusMessage.length > 0 && win.width >= 1040
                        text: backend ? backend.statusMessage : ""
                        font.family: win.sansFont
                        font.pixelSize: win.fs(10)
                        color: pal.muted
                        elide: Text.ElideRight
                        Layout.maximumWidth: 300
                    }
                }

                Item { Layout.fillWidth: true }

                // Center-Right: Quick Active Theme Swatch Pill (click -> Style tab; C cycles)
                Rectangle {
                    id: quickThemePill
                    visible: win.width >= 920
                    implicitWidth: quickThemeRow.implicitWidth + 18
                    implicitHeight: pal.compactHeader ? 32 : 36
                    radius: height / 2
                    color: quickThemeMouse.containsMouse ? pal.panelElevated : pal.panelFill
                    border.width: 1
                    border.color: win.activeTab === 3 ? pal.accentRim : pal.borderSubtle
                    Layout.alignment: Qt.AlignVCenter

                    Rectangle {
                        visible: win.showGlassSheen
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
                        id: quickThemeRow
                        anchors.centerIn: parent
                        spacing: 7

                        // 3-dot active palette triad
                        Row {
                            anchors.verticalCenter: parent.verticalCenter
                            spacing: 3
                            Rectangle {
                                width: 8; height: 8; radius: 4
                                color: pal.primary
                                border.width: 1; border.color: Qt.rgba(1, 1, 1, 0.30)
                            }
                            Rectangle {
                                width: 8; height: 8; radius: 4
                                color: pal.secondary
                                border.width: 1; border.color: Qt.rgba(1, 1, 1, 0.25)
                            }
                            Rectangle {
                                width: 8; height: 8; radius: 4
                                color: pal.highlight
                                border.width: 1; border.color: Qt.rgba(1, 1, 1, 0.25)
                            }
                        }

                        Text {
                            anchors.verticalCenter: parent.verticalCenter
                            text: pal.name
                            font.family: win.sansFont
                            font.pixelSize: win.fs(11)
                            font.weight: Font.Medium
                            color: pal.fg
                            elide: Text.ElideRight
                            maximumLineCount: 1
                        }
                    }

                    MouseArea {
                        id: quickThemeMouse
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: win.activeTab = 3
                    }
                }

                // Dedicated Appearance & Settings Studio Launcher Pill (A / ,)
                StudioStatusPill {
                    Layout.alignment: Qt.AlignVCenter
                    Layout.preferredHeight: pal.compactHeader ? 32 : 36
                    text: qsTr("Appearance")
                    shortcutHint: "A"
                    active: win.appearanceVisible
                    glowActive: win.appearanceVisible
                    clickable: true
                    dotColor: pal.secondary
                    studioPalette: pal
                    primaryColor: pal.secondary
                    sansFont: win.sansFont
                    monoFont: win.monoFont
                    fontSize: win.fs(11)
                    horizontalPadding: 11
                    verticalPadding: pal.compactHeader ? 5 : 7
                    onClicked: win.appearanceVisible = !win.appearanceVisible
                }

                // Prominent Tactile Glowing DSP Active / Bypassed Pill (Space)
                StudioStatusPill {
                    id: bypassPill
                    Layout.alignment: Qt.AlignVCenter
                    Layout.preferredHeight: pal.compactHeader ? 32 : 36
                    text: backend && backend.bypassed ? qsTr("Bypassed") : qsTr("DSP Active")
                    shortcutHint: "Space"
                    active: backend ? !backend.bypassed : true
                    solidActive: true
                    glowActive: true
                    clickable: true
                    dotColor: backend && backend.bypassed ? pal.muted : pal.primaryFg
                    studioPalette: pal
                    sansFont: win.sansFont
                    monoFont: win.monoFont
                    fontSize: win.fs(12)
                    horizontalPadding: 13
                    verticalPadding: pal.compactHeader ? 5 : 7
                    onClicked: if (backend) backend.toggleBypass()
                }

                // Refined Pill Glass Utility Actions: Undo, Redo, Reset, Help (?)
                Rectangle {
                    implicitWidth: actionStripRow.implicitWidth + 10
                    implicitHeight: pal.compactHeader ? 32 : 36
                    radius: height / 2
                    color: pal.panelFill
                    border.width: 1
                    border.color: pal.borderSubtle
                    Layout.alignment: Qt.AlignVCenter

                    Rectangle {
                        visible: win.showGlassSheen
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
                            width: 26; height: 26; radius: 13
                            color: undoMouse.containsMouse && undoMouse.enabled ? pal.panelElevated : "transparent"
                            opacity: backend && backend.canUndo ? 1.0 : 0.45

                            Text {
                                anchors.centerIn: parent
                                text: "↶"
                                font.family: win.sansFont
                                font.pixelSize: 15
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
                            width: 26; height: 26; radius: 13
                            color: redoMouse.containsMouse && redoMouse.enabled ? pal.panelElevated : "transparent"
                            opacity: backend && backend.canRedo ? 1.0 : 0.45

                            Text {
                                anchors.centerIn: parent
                                text: "↷"
                                font.family: win.sansFont
                                font.pixelSize: 15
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
                            width: 26; height: 26; radius: 13
                            color: resetMouse.containsMouse && resetMouse.enabled ? pal.panelElevated : "transparent"
                            opacity: win.controlsEditable ? 1.0 : 0.45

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
                            width: 1; height: 14
                            anchors.verticalCenter: parent.verticalCenter
                            color: pal.borderSubtle
                        }

                        // Shortcuts Help (?)
                        Rectangle {
                            width: 26; height: 26; radius: 13
                            color: win.helpVisible
                                   ? pal.accentWashStrong
                                   : (helpMouse.containsMouse ? pal.panelElevated : "transparent")
                            border.width: win.helpVisible ? 1 : 0
                            border.color: pal.accentRim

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
                        width: 7; height: 7; radius: 4
                        color: pal.danger
                    }

                    Text {
                        text: backend ? backend.errorBanner : ""
                        font.family: win.sansFont
                        font.pixelSize: win.fs(11)
                        color: pal.fg
                        wrapMode: Text.WordWrap
                        Layout.fillWidth: true
                    }

                    StudioStatusPill {
                        text: qsTr("Dismiss")
                        clickable: true
                        studioPalette: pal
                        primaryColor: pal.danger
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
                Layout.preferredHeight: pal.uiDensity === 0 ? 56 : (pal.uiDensity === 2 ? 68 : 62)
                Layout.maximumHeight: 68
                Layout.minimumHeight: 54
                spacing: pal.uiDensity === 0 ? 8 : 10

                StudioProfileCard {
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    profileId: "studio-deep"
                    title: qsTr("Studio Deep")
                    subtitle: qsTr("Deep punch & warm clarity")
                    shortcutKey: "1"
                    active: win.isProfileHighlighted("studio-deep")
                    bypassed: backend ? backend.bypassed : false
                    studioPalette: pal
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
                    studioPalette: pal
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
                    studioPalette: pal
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
                    studioPalette: pal
                    sansFont: win.sansFont
                    monoFont: win.monoFont
                    onClicked: if (backend) backend.switchProfile("studio-voice")
                }

                // Sleek Legacy & Raw Profiles Dropdown Card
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
                                  : (legacyBtnMouse.containsMouse ? Qt.rgba(pal.fg.r, pal.fg.g, pal.fg.b, 0.24) : pal.borderSubtle)
                    clip: true

                    Rectangle {
                        visible: win.showGlassSheen
                        anchors.top: parent.top
                        anchors.left: parent.left
                        anchors.right: parent.right
                        height: parent.height * 0.5
                        gradient: Gradient {
                            GradientStop { position: 0.0; color: pal.glassSheen }
                            GradientStop { position: 1.0; color: "transparent" }
                        }
                    }

                    Rectangle {
                        visible: win.showGlassSheen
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
                        anchors.topMargin: 10
                        anchors.bottomMargin: 9
                        spacing: 3

                        RowLayout {
                            Layout.fillWidth: true
                            Layout.fillHeight: false
                            spacing: 4

                            Text {
                                text: win.legacyProfileActive ? win.activeLegacyDisplayName() : qsTr("Legacy")
                                font.family: win.sansFont
                                font.pixelSize: win.fs(13)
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
                            font.pixelSize: win.fs(11)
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
                            color: Qt.rgba(pal.surfaceElevated.r, pal.surfaceElevated.g, pal.surfaceElevated.b, 0.97)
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
                                    radius: Math.max(4, pal.controlRadius - 2)
                                    color: selected
                                           ? pal.accentWash
                                           : (rowMouse.containsMouse ? Qt.rgba(pal.fg.r, pal.fg.g, pal.fg.b, 0.06) : "transparent")
                                    border.width: selected ? 1 : 0
                                    border.color: pal.accentRim

                                    RowLayout {
                                        anchors.fill: parent
                                        anchors.leftMargin: 10
                                        anchors.rightMargin: 10
                                        spacing: 8

                                        Rectangle {
                                            width: 6; height: 6; radius: 3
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
            // 3. DUAL-PANE LIQUID-GLASS WORKSPACE (Swaps Left/Right via panelPosition!)
            // =================================================================
            Item {
                id: workspaceArea
                Layout.fillWidth: true
                Layout.fillHeight: true

                readonly property bool consoleOnLeft: pal.panelPosition === 1
                readonly property int consoleW: Math.max(360, Math.round((width - win.paneGap) * 0.41))
                readonly property int stageW: Math.max(420, width - win.paneGap - consoleW)

                // -------------------------------------------------------------
                // HERO GPU VISUALIZER STAGE + MASTER OUTPUT + TELEMETRY (~59%)
                // -------------------------------------------------------------
                ColumnLayout {
                    id: heroPane
                    x: workspaceArea.consoleOnLeft ? (workspaceArea.consoleW + win.paneGap) : 0
                    y: 0
                    width: workspaceArea.stageW
                    height: workspaceArea.height
                    spacing: win.gapUnit

                    // A. UNIFIED DEEP-WELL GPU VISUALIZER STAGE (6 Modes!)
                    Rectangle {
                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        Layout.minimumHeight: 280
                        radius: pal.cardRadius
                        color: pal.panelFill
                        border.width: 1
                        border.color: pal.borderSubtle
                        clip: true

                        Rectangle {
                            visible: win.showGlassSheen
                            anchors.top: parent.top
                            anchors.left: parent.left
                            anchors.right: parent.right
                            height: 46
                            gradient: Gradient {
                                GradientStop { position: 0.0; color: pal.glassSheen }
                                GradientStop { position: 1.0; color: "transparent" }
                            }
                        }

                        Rectangle {
                            visible: win.showGlassSheen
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
                            anchors.margins: win.innerPad
                            spacing: 10

                            // Single-row 6-mode floating translucent visualization pill bar
                            StudioSpectrumBar {
                                id: spectrumBar
                                Layout.fillWidth: true
                                Layout.fillHeight: false
                                Layout.preferredHeight: implicitHeight
                                activeView: win.vizMode
                                audioAnalyzer: win.audioAnalyzer
                                studioPalette: pal
                                measuredFps: win.qaStaticRender ? 0 : (win.audioAnalyzer ? win.audioAnalyzer.measuredFps : 0)
                                bypassed: backend ? backend.bypassed : false
                                animateTransitions: !win.qaStaticRender
                                sansFont: win.sansFont
                                monoFont: win.monoFont
                                onViewSelected: function(index) {
                                    win.setVizMode(index)
                                }
                            }

                            // Full-height living GPU visualization stage + GLSL OLED meters
                            RowLayout {
                                Layout.fillWidth: true
                                Layout.fillHeight: true
                                spacing: 12

                                // Deep Recessed Optical Chamber
                                Rectangle {
                                    id: stageFrame
                                    Layout.fillWidth: true
                                    Layout.fillHeight: true
                                    radius: pal.controlRadius
                                    color: pal.vizWell
                                    border.width: 1
                                    border.color: pal.borderSubtle
                                    clip: true

                                    // Mode 0: Real QtQuick3D 3D Sonic Landscape (Lazy Loader: ZERO inactive View3D!)
                                    Loader {
                                        id: terrain3dLoader
                                        anchors.fill: parent
                                        active: win.vizMode === 0
                                        visible: active
                                        onLoaded: {
                                            if (item && (win.qaStaticRender || (win.audioAnalyzer && win.audioAnalyzer.demoMode)))
                                                item.seedDemo()
                                        }
                                        sourceComponent: Component {
                                            Studio3DLandscape {
                                                source: win.audioAnalyzer
                                                studioPalette: pal
                                                active: win.vizMode === 0
                                                animate: !win.qaStaticRender
                                                bypassed: backend ? backend.bypassed : false
                                                bassEnergy: win.liveBassEnergy
                                                midEnergy: win.liveMidEnergy
                                                radius: pal.controlRadius
                                                sansFont: win.sansFont
                                                monoFont: win.monoFont
                                            }
                                        }
                                    }

                                    // Mode 1: Real QtQuick3D 3D Dell XPS 17 Spatial Soundfield (Lazy Loader: ZERO inactive View3D!)
                                    Loader {
                                        id: stage3dLoader
                                        anchors.fill: parent
                                        active: win.vizMode === 1
                                        visible: active
                                        sourceComponent: Component {
                                            StudioSoundstage {
                                                studioPalette: pal
                                                active: win.vizMode === 1
                                                spatialXtc: backend ? backend.spatialXtc : 0.28
                                                stageDepth: backend ? backend.stageDepth : 0.85
                                                bassDepth: backend ? backend.bassDepth : 1.0
                                                warmthBody: backend ? backend.warmthBody : 1.0
                                                excursionGuard: backend ? backend.excursionGuard : true
                                                bypassed: backend ? backend.bypassed : false
                                                bassEnergy: win.liveBassEnergy
                                                midEnergy: win.liveMidEnergy
                                                stereoWidth: win.audioAnalyzer ? win.audioAnalyzer.stereoWidth : 0.0
                                                profileLabel: backend ? backend.activeProfileLabel : ""
                                                defaultSpatialXtc: backend ? backend.defaultValueFor("spatialXtc") : 0.28
                                                defaultStageDepth: backend ? backend.defaultValueFor("stageDepth") : 0.85
                                                interactive: win.controlsEditable
                                                animate: !win.qaStaticRender
                                                animationPhase: win.qaStagePhase
                                                guardColor: win.studioOkDot
                                                borderColor: "transparent"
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
                                    }

                                    // Modes 2 (GPU Aurora), 3 (GPU OLED Bars), 5 (GPU Vectorscope)
                                    StudioGpuViz {
                                        id: gpuSpectrumView
                                        anchors.fill: parent
                                        visible: spectrumBar.spectrumMode >= 0
                                        active: visible
                                        source: win.audioAnalyzer
                                        studioPalette: pal
                                        mode: Math.max(0, spectrumBar.spectrumMode)
                                        bassDepth: backend ? backend.bassDepth : 1.0
                                        spatialXtc: backend ? backend.spatialXtc : 0.28
                                        bypassed: backend ? backend.bypassed : false
                                        phase: win.qaStagePhase
                                        monoFont: win.monoFont
                                    }

                                    // Gentle floating glass invitation pill when audio is silent & Demo is off
                                    Rectangle {
                                        visible: (win.vizMode === 0 || gpuSpectrumView.visible)
                                                 && win.audioAnalyzer && !win.audioAnalyzer.hasSignal && !win.audioAnalyzer.demoMode
                                        anchors.horizontalCenter: parent.horizontalCenter
                                        anchors.bottom: parent.bottom
                                        anchors.bottomMargin: win.vizMode === 0 ? 52 : 20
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
                                                font.pixelSize: win.fs(11)
                                                color: pal.textSecondary
                                            }

                                            StudioStatusPill {
                                                text: qsTr("Demo Wave")
                                                shortcutHint: "D"
                                                clickable: true
                                                active: true
                                                studioPalette: pal
                                                primaryColor: pal.secondary
                                                sansFont: win.sansFont
                                                monoFont: win.monoFont
                                                fontSize: win.fs(10)
                                                horizontalPadding: 9
                                                verticalPadding: 3
                                                onClicked: if (win.audioAnalyzer) win.audioAnalyzer.setDemoMode(true)
                                            }
                                        }
                                    }

                                    // Mode 4: Static-Cached 32,768-tap L/R FIR Curve layered cleanly over GPU Live RTA!
                                    ColumnLayout {
                                        anchors.fill: parent
                                        visible: win.vizMode === 4
                                        spacing: 0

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
                                                    font.pixelSize: win.fs(11)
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
                                                    studioPalette: pal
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
                                                    studioPalette: pal
                                                    primaryColor: pal.secondary
                                                    sansFont: win.sansFont
                                                    monoFont: win.monoFont
                                                    onClicked: win.showRightChannel = !win.showRightChannel
                                                }

                                                StudioStatusPill {
                                                    text: qsTr("Crossover")
                                                    clickable: true
                                                    active: win.showCrossover
                                                    fontSize: 10
                                                    horizontalPadding: 10
                                                    verticalPadding: 3
                                                    studioPalette: pal
                                                    sansFont: win.sansFont
                                                    monoFont: win.monoFont
                                                    onClicked: win.showCrossover = !win.showCrossover
                                                }
                                            }
                                        }

                                        Item {
                                            Layout.fillWidth: true
                                            Layout.fillHeight: true

                                            // Zero-CPU GPU Live RTA curtain behind static-cached FIR curves
                                            StudioGpuViz {
                                                anchors.fill: parent
                                                visible: win.vizMode === 4
                                                active: visible
                                                source: win.audioAnalyzer
                                                studioPalette: pal
                                                mode: 3
                                                alignToFirPlot: true
                                                bassDepth: backend ? backend.bassDepth : 1.0
                                                spatialXtc: backend ? backend.spatialXtc : 0.28
                                                bypassed: backend ? backend.bypassed : false
                                                phase: win.qaStagePhase
                                                monoFont: win.monoFont
                                            }

                                            FirCurveItem {
                                                id: firCurve
                                                anchors.fill: parent
                                                source: win.audioAnalyzer
                                                transparentBackground: true
                                                showGridLines: pal.showGridLines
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
                                                accentColor: pal.vizLow
                                                secondaryColor: pal.vizMid
                                                gridColor: pal.grid
                                                textColor: pal.fg
                                                surfaceColor: pal.vizWell
                                                radius: pal.controlRadius
                                            }
                                        }
                                    }
                                }

                                // Hardware-Accelerated GLSL Shader 32-Segment OLED Stereo Peak Meters (Zero Canvas!)
                                StudioMeter {
                                    Layout.preferredWidth: 52
                                    Layout.fillHeight: true
                                    studioPalette: pal
                                    levelLeft: win.liveLevelLeft
                                    levelRight: win.liveLevelRight
                                    peakLeft: win.audioAnalyzer ? win.audioAnalyzer.peakLeft : 0.0
                                    peakRight: win.audioAnalyzer ? win.audioAnalyzer.peakRight : 0.0
                                    bypassed: backend ? backend.bypassed : false
                                    muted: backend ? backend.speakerMuted : false
                                    glowIntensity: pal.glowIntensity
                                    showMeterReadouts: pal.showMeterReadouts
                                    primaryColor: pal.vizLow
                                    secondaryColor: pal.vizMid
                                    highlightColor: pal.vizHigh
                                    warnColor: pal.warn
                                    dangerColor: pal.danger
                                    surfaceColor: pal.vizWell
                                    borderColor: pal.borderSubtle
                                    textColor: pal.fg
                                    mutedColor: pal.muted
                                    cornerRadius: pal.controlRadius
                                    monoFont: win.monoFont
                                    segmentCount: 32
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
                            visible: win.showGlassSheen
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

                            // Circular Pure-GPU Mute Toggle (Shortcut M — ZERO Canvas!)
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
                                              : (muteMouse.containsMouse ? Qt.rgba(pal.fg.r, pal.fg.g, pal.fg.b, 0.28) : pal.borderSubtle)

                                // Pure GPU CurveRenderer vector speaker glyph
                                Shape {
                                    id: speakerIconShape
                                    anchors.centerIn: parent
                                    width: 18
                                    height: 18
                                    preferredRendererType: Shape.CurveRenderer
                                    readonly property bool isMuted: backend ? backend.speakerMuted : false
                                    readonly property color bodyCol: isMuted ? pal.danger : pal.fg

                                    ShapePath {
                                        strokeWidth: 0
                                        strokeColor: "transparent"
                                        fillColor: speakerIconShape.bodyCol
                                        startX: 2.5; startY: 6.5
                                        PathLine { x: 5.8; y: 6.5 }
                                        PathLine { x: 9.5; y: 3.5 }
                                        PathLine { x: 9.5; y: 14.5 }
                                        PathLine { x: 5.8; y: 11.5 }
                                        PathLine { x: 2.5; y: 11.5 }
                                        PathLine { x: 2.5; y: 6.5 }
                                    }

                                    // Muted X cross
                                    ShapePath {
                                        strokeColor: speakerIconShape.isMuted ? pal.danger : "transparent"
                                        strokeWidth: 1.65
                                        capStyle: ShapePath.RoundCap
                                        fillColor: "transparent"
                                        startX: 12.2; startY: 6.2
                                        PathLine { x: 16.2; y: 11.8 }
                                        PathMove { x: 16.2; y: 6.2 }
                                        PathLine { x: 12.2; y: 11.8 }
                                    }

                                    // Inner sound wave arc (when unmuted)
                                    ShapePath {
                                        strokeColor: speakerIconShape.isMuted ? "transparent" : pal.primary
                                        strokeWidth: 1.55
                                        capStyle: ShapePath.RoundCap
                                        fillColor: "transparent"
                                        PathAngleArc {
                                            centerX: 9.8; centerY: 9.0
                                            radiusX: 3.3; radiusY: 3.3
                                            startAngle: -43; sweepAngle: 86
                                        }
                                    }

                                    // Outer sound wave arc (when unmuted)
                                    ShapePath {
                                        strokeColor: speakerIconShape.isMuted ? "transparent" : pal.primary
                                        strokeWidth: 1.55
                                        capStyle: ShapePath.RoundCap
                                        fillColor: "transparent"
                                        PathAngleArc {
                                            centerX: 9.8; centerY: 9.0
                                            radiusX: 5.9; radiusY: 5.9
                                            startAngle: -45; sweepAngle: 90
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
                                    font.pixelSize: win.fs(12)
                                    font.weight: Font.DemiBold
                                    color: pal.fg
                                }
                                Text {
                                    text: backend && backend.speakerMuted ? qsTr("Muted") : qsTr("Master out")
                                    font.family: win.sansFont
                                    font.pixelSize: win.fs(10)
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
                                studioPalette: pal
                                sansFont: win.sansFont
                                monoFont: win.monoFont
                                onMoved: function(newValue) {
                                    if (backend)
                                        backend.setSpeakerVolume(Math.round(newValue))
                                }
                            }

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
                                    font.pixelSize: win.fs(13)
                                    font.weight: Font.DemiBold
                                    color: backend && backend.speakerMuted ? pal.danger : pal.fg
                                }

                                Text {
                                    Layout.alignment: Qt.AlignRight
                                    text: qsTr("Press M to mute")
                                    font.family: win.sansFont
                                    font.pixelSize: win.fs(9)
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
                            visible: win.showGlassSheen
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

                            Text {
                                text: "32k L/R FIR · " + win.fmtNum(backend ? backend.latencyMs : 14.3, 1) + " ms"
                                font.family: win.monoFont
                                font.pixelSize: win.fs(11)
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

                            Text {
                                text: "S24_32LE · Q" + (backend ? backend.resampleQuality : 14) + " · "
                                      + qsTr("%n Xruns", "", backend ? backend.xrunCount : 0)
                                font.family: win.monoFont
                                font.pixelSize: win.fs(11)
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

                            Text {
                                visible: win.width >= 1020
                                text: backend ? String(backend.driverVersion).split(" · ")[0] : "RT1316"
                                font.family: win.monoFont
                                font.pixelSize: win.fs(11)
                                color: pal.textSecondary
                                elide: Text.ElideRight
                                Layout.fillWidth: true
                            }

                            Item {
                                visible: win.width < 1020
                                Layout.fillWidth: true
                            }

                            RowLayout {
                                spacing: 7
                                Layout.alignment: Qt.AlignVCenter

                                Item {
                                    Layout.preferredWidth: 10
                                    Layout.preferredHeight: 10
                                    Layout.alignment: Qt.AlignVCenter

                                    Rectangle {
                                        anchors.centerIn: parent
                                        width: 12; height: 12; radius: 6
                                        color: backend && backend.excursionGuard
                                               ? Qt.rgba(win.studioOkDot.r, win.studioOkDot.g, win.studioOkDot.b, 0.30)
                                               : Qt.rgba(pal.warn.r, pal.warn.g, pal.warn.b, 0.30)
                                    }

                                    Rectangle {
                                        anchors.centerIn: parent
                                        width: 6; height: 6; radius: 3
                                        color: backend && backend.excursionGuard ? win.studioOkDot : pal.warn
                                    }
                                }

                                Text {
                                    text: backend && backend.excursionGuard
                                          ? qsTr("Cone Guard On")
                                          : qsTr("Cone Guard Off")
                                    font.family: win.sansFont
                                    font.pixelSize: win.fs(11)
                                    font.weight: Font.DemiBold
                                    color: backend && backend.excursionGuard ? pal.fg : pal.warn
                                }
                            }
                        }
                    }
                }

                // -------------------------------------------------------------
                // MASTERING CONSOLE (~41%, Right or Left via panelPosition!)
                // 4 Segmented Pill Tabs: Tuning | Apps | Presets | Style
                // -------------------------------------------------------------
                Rectangle {
                    id: consolePane
                    x: workspaceArea.consoleOnLeft ? 0 : (workspaceArea.stageW + win.paneGap)
                    y: 0
                    width: workspaceArea.consoleW
                    height: workspaceArea.height
                    radius: pal.cardRadius
                    color: pal.panelFill
                    border.width: 1
                    border.color: pal.borderSubtle
                    clip: true

                    Rectangle {
                        visible: win.showGlassSheen
                        anchors.top: parent.top
                        anchors.left: parent.left
                        anchors.right: parent.right
                        height: 46
                        gradient: Gradient {
                            GradientStop { position: 0.0; color: pal.glassSheen }
                            GradientStop { position: 1.0; color: "transparent" }
                        }
                    }

                    Rectangle {
                        visible: win.showGlassSheen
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
                        anchors.leftMargin: win.innerPad + 2
                        anchors.rightMargin: win.innerPad + 2
                        anchors.topMargin: win.innerPad
                        anchors.bottomMargin: win.innerPad
                        spacing: win.gapUnit

                        // 4-Tab Segmented Pill Bar: Tuning | Apps | Presets | Style
                        Rectangle {
                            id: rackTabBar
                            Layout.fillWidth: true
                            Layout.preferredHeight: 36
                            radius: height / 2
                            color: pal.panelWell
                            border.width: 1
                            border.color: pal.borderSubtle
                            clip: true

                            Rectangle {
                                visible: win.showGlassSheen
                                anchors.top: parent.top
                                anchors.topMargin: 1
                                anchors.left: parent.left
                                anchors.right: parent.right
                                anchors.leftMargin: 14
                                anchors.rightMargin: 14
                                height: 1
                                color: pal.glassTop
                            }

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
                                    NumberAnimation { duration: 140; easing.type: Easing.OutCubic }
                                }
                                Behavior on width {
                                    enabled: !win.qaStaticRender
                                    NumberAnimation { duration: 140; easing.type: Easing.OutCubic }
                                }

                                Rectangle {
                                    anchors.fill: parent
                                    radius: parent.radius
                                    color: pal.accentWash
                                }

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
                                spacing: 2

                                Repeater {
                                    id: tabRepeater
                                    model: [
                                        { idx: 0, label: qsTr("Tuning") },
                                        { idx: 1, label: qsTr("Apps") },
                                        { idx: 2, label: qsTr("Presets") },
                                        { idx: 3, label: qsTr("Style") }
                                    ]

                                    delegate: Item {
                                        id: tabBtn
                                        required property var modelData
                                        readonly property bool selected: win.activeTab === modelData.idx
                                        Layout.fillWidth: true
                                        Layout.fillHeight: true

                                        Rectangle {
                                            visible: !tabBtn.selected && tabMouse.containsMouse
                                            anchors.fill: parent
                                            radius: height / 2
                                            color: Qt.rgba(pal.fg.r, pal.fg.g, pal.fg.b, 0.06)
                                        }

                                        Row {
                                            anchors.centerIn: parent
                                            spacing: 5

                                            Text {
                                                text: tabBtn.modelData.label
                                                anchors.verticalCenter: parent.verticalCenter
                                                font.family: win.sansFont
                                                font.pixelSize: win.fs(11)
                                                font.weight: tabBtn.selected ? Font.DemiBold : Font.Medium
                                                color: tabBtn.selected
                                                       ? pal.fg
                                                       : (tabMouse.containsMouse ? pal.fg : pal.textSecondary)
                                            }

                                            Rectangle {
                                                visible: tabBtn.modelData.idx === 1 && backend && backend.appStreams.length > 0
                                                anchors.verticalCenter: parent.verticalCenter
                                                implicitWidth: Math.max(16, appCountText.implicitWidth + 8)
                                                implicitHeight: 15
                                                radius: 7.5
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
                        // TAB 0: TUNING (Pure-GPU 80px Knobs + Optimistic Faders)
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
                                        font.pixelSize: win.fs(10)
                                        color: pal.fg
                                    }
                                }

                                // --- Group 1: BASS & WARMTH ---
                                RowLayout {
                                    Layout.fillWidth: true

                                    Text {
                                        text: qsTr("BASS & WARMTH")
                                        font.family: win.monoFont
                                        font.pixelSize: win.fs(10)
                                        font.weight: Font.DemiBold
                                        font.letterSpacing: 1.1
                                        color: pal.muted
                                    }

                                    Item { Layout.fillWidth: true }

                                    Text {
                                        text: qsTr("Double-click to reset")
                                        font.family: win.sansFont
                                        font.pixelSize: win.fs(10)
                                        color: pal.muted
                                        opacity: 0.78
                                    }
                                }

                                RowLayout {
                                    Layout.fillWidth: true
                                    spacing: 8

                                    StudioKnob {
                                        Layout.fillWidth: true
                                        dialSize: win.knobDiameter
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
                                        studioPalette: pal
                                        sansFont: win.sansFont
                                        monoFont: win.monoFont
                                        onMoved: function(newValue) { if (backend) backend.bassDepth = newValue }
                                    }

                                    StudioKnob {
                                        Layout.fillWidth: true
                                        dialSize: win.knobDiameter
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
                                        studioPalette: pal
                                        sansFont: win.sansFont
                                        monoFont: win.monoFont
                                        onMoved: function(newValue) { if (backend) backend.physicalBassHz = newValue }
                                    }

                                    StudioKnob {
                                        Layout.fillWidth: true
                                        dialSize: win.knobDiameter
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
                                        studioPalette: pal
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

                                // --- Group 2: SOUNDSTAGE ---
                                RowLayout {
                                    Layout.fillWidth: true

                                    Text {
                                        text: qsTr("SOUNDSTAGE")
                                        font.family: win.monoFont
                                        font.pixelSize: win.fs(10)
                                        font.weight: Font.DemiBold
                                        font.letterSpacing: 1.1
                                        color: pal.muted
                                    }

                                    Item { Layout.fillWidth: true }

                                    StudioStatusPill {
                                        text: qsTr("Sculpt in 3D")
                                        clickable: true
                                        active: win.vizMode === 1
                                        fontSize: win.fs(10)
                                        horizontalPadding: 11
                                        verticalPadding: 4
                                        studioPalette: pal
                                        primaryColor: pal.secondary
                                        sansFont: win.sansFont
                                        monoFont: win.monoFont
                                        onClicked: win.setVizMode(1)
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
                                        dialSize: win.knobDiameter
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
                                        studioPalette: pal
                                        accentColor: pal.secondary
                                        secondaryColor: pal.highlight
                                        sansFont: win.sansFont
                                        monoFont: win.monoFont
                                        onMoved: function(newValue) { if (backend) backend.spatialXtc = newValue }
                                    }

                                    StudioKnob {
                                        Layout.fillWidth: true
                                        dialSize: win.knobDiameter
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
                                        studioPalette: pal
                                        accentColor: pal.secondary
                                        secondaryColor: pal.highlight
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
                                    font.pixelSize: win.fs(10)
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
                                    studioPalette: pal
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
                                    studioPalette: pal
                                    secondaryColor: pal.highlight
                                    sansFont: win.sansFont
                                    monoFont: win.monoFont
                                    onMoved: function(newValue) { if (backend) backend.ceilingDbfs = newValue }
                                }

                                // Speaker Cone Guard row with glowing jewel switch
                                Rectangle {
                                    Layout.fillWidth: true
                                    implicitHeight: 44
                                    radius: pal.controlRadius
                                    color: pal.panelWell
                                    border.width: 1
                                    border.color: backend && backend.excursionGuard
                                                  ? Qt.rgba(pal.primary.r, pal.primary.g, pal.primary.b, 0.34)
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
                                                font.pixelSize: win.fs(12)
                                                font.weight: Font.Medium
                                                color: pal.fg
                                            }
                                            Text {
                                                text: qsTr("Protects woofers from over-excursion")
                                                font.family: win.sansFont
                                                font.pixelSize: win.fs(10)
                                                color: pal.muted
                                                elide: Text.ElideRight
                                                Layout.fillWidth: true
                                            }
                                        }

                                        Item {
                                            id: guardSwitchWrap
                                            readonly property bool checked: backend ? backend.excursionGuard : true
                                            Layout.preferredWidth: 46
                                            Layout.preferredHeight: 24
                                            Layout.alignment: Qt.AlignVCenter

                                            Rectangle {
                                                visible: guardSwitchWrap.checked && pal.glowIntensity > 0.05
                                                anchors.fill: parent
                                                anchors.margins: -3
                                                radius: 15
                                                color: Qt.rgba(pal.primary.r, pal.primary.g, pal.primary.b,
                                                               Math.min(0.40, (guardMouse.containsMouse ? 0.30 : 0.20) * pal.glowIntensity))
                                            }

                                            Rectangle {
                                                anchors.fill: parent
                                                radius: height / 2
                                                color: guardSwitchWrap.checked ? pal.primary : pal.surface
                                                border.width: 1
                                                border.color: guardSwitchWrap.checked
                                                              ? Qt.rgba(1.0, 1.0, 1.0, 0.26)
                                                              : pal.borderSubtle
                                                clip: true

                                                Rectangle {
                                                    anchors.fill: parent
                                                    radius: parent.radius
                                                    opacity: guardSwitchWrap.checked ? 1.0 : 0.0
                                                    gradient: Gradient {
                                                        orientation: Gradient.Horizontal
                                                        GradientStop { position: 0.0; color: pal.primary }
                                                        GradientStop { position: 1.0; color: pal.secondary }
                                                    }
                                                }
                                            }

                                            Rectangle {
                                                width: 18; height: 18; radius: 9
                                                anchors.verticalCenter: parent.verticalCenter
                                                x: guardSwitchWrap.checked ? (parent.width - width - 3) : 3
                                                color: guardSwitchWrap.checked ? "#F8FAFC" : pal.textSecondary
                                                border.width: 1
                                                border.color: guardSwitchWrap.checked
                                                              ? Qt.rgba(1.0, 1.0, 1.0, 0.90)
                                                              : Qt.rgba(1.0, 1.0, 1.0, 0.18)
                                                Behavior on x {
                                                    enabled: !win.qaStaticRender
                                                    NumberAnimation { duration: 130; easing.type: Easing.OutCubic }
                                                }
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
                                        font.pixelSize: win.fs(10)
                                        font.weight: Font.DemiBold
                                        font.letterSpacing: 1.1
                                        color: pal.muted
                                    }
                                    Text {
                                        text: qsTr("Capped safely at 100% to prevent digital clipping")
                                        font.family: win.sansFont
                                        font.pixelSize: win.fs(10)
                                        color: pal.textSecondary
                                        elide: Text.ElideRight
                                        Layout.fillWidth: true
                                    }
                                }

                                StudioStatusPill {
                                    text: qsTr("Refresh")
                                    clickable: true
                                    studioPalette: pal
                                    sansFont: win.sansFont
                                    monoFont: win.monoFont
                                    onClicked: if (backend) backend.refreshAppStreams()
                                }
                            }

                            ListView {
                                id: appListView
                                visible: backend && backend.appStreams.length > 0
                                Layout.fillWidth: true
                                Layout.fillHeight: true
                                clip: true
                                spacing: 10
                                model: backend ? backend.appStreams : []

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
                                                    font.pixelSize: win.fs(13)
                                                    font.weight: Font.DemiBold
                                                    color: pal.fg
                                                    elide: Text.ElideRight
                                                    Layout.fillWidth: true
                                                }

                                                Text {
                                                    visible: modelData.name && modelData.name !== modelData.appName
                                                    text: modelData.name
                                                    font.family: win.sansFont
                                                    font.pixelSize: win.fs(10)
                                                    color: pal.muted
                                                    elide: Text.ElideRight
                                                    Layout.maximumWidth: 150
                                                }

                                                Text {
                                                    text: modelData.muted
                                                          ? qsTr("Muted")
                                                          : (win.fmtNum(modelData.volumePct, 0) + "%")
                                                    font.family: win.monoFont
                                                    font.pixelSize: win.fs(12)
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
                                                    fontSize: win.fs(10)
                                                    horizontalPadding: 10
                                                    verticalPadding: 3
                                                    studioPalette: pal
                                                    primaryColor: pal.danger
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
                                                    studioPalette: pal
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
                                        font.pixelSize: win.fs(13)
                                        font.weight: Font.DemiBold
                                        color: pal.fg
                                    }

                                    Text {
                                        Layout.fillWidth: true
                                        horizontalAlignment: Text.AlignHCenter
                                        wrapMode: Text.WordWrap
                                        text: qsTr("Start music, video, or a browser tab to balance per-app volume safely here.")
                                        font.family: win.sansFont
                                        font.pixelSize: win.fs(11)
                                        lineHeight: 1.4
                                        color: pal.textSecondary
                                    }
                                }
                            }
                        }

                        // =====================================================
                        // TAB 2: PRESETS (Custom DSP Presets + System Diagnostics)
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

                                Text {
                                    text: qsTr("CUSTOM PRESETS")
                                    font.family: win.monoFont
                                    font.pixelSize: win.fs(10)
                                    font.weight: Font.DemiBold
                                    font.letterSpacing: 1.1
                                    color: pal.muted
                                }

                                RowLayout {
                                    Layout.fillWidth: true
                                    spacing: 10

                                    TextField {
                                        id: presetNameField
                                        Layout.fillWidth: true
                                        Layout.preferredHeight: 40
                                        leftPadding: 14
                                        rightPadding: 14
                                        topPadding: 8
                                        bottomPadding: 8
                                        placeholderText: qsTr("Preset name")
                                        font.family: win.sansFont
                                        font.pixelSize: win.fs(12)
                                        color: pal.fg
                                        placeholderTextColor: pal.muted
                                        Material.theme: pal.isDark ? Material.Dark : Material.Light
                                        Material.accent: pal.primary

                                        background: Rectangle {
                                            radius: pal.controlRadius
                                            color: pal.panelWell
                                            border.width: 1
                                            border.color: presetNameField.activeFocus ? pal.accentRim : pal.borderSubtle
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
                                        studioPalette: pal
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
                                            border.color: presetRowMouse.containsMouse ? pal.accentRim : pal.borderSubtle

                                            RowLayout {
                                                anchors.fill: parent
                                                anchors.leftMargin: 14
                                                anchors.rightMargin: 10
                                                spacing: 8

                                                Text {
                                                    text: modelData.name
                                                    font.family: win.sansFont
                                                    font.pixelSize: win.fs(12)
                                                    font.weight: Font.Medium
                                                    color: pal.fg
                                                    elide: Text.ElideRight
                                                    Layout.fillWidth: true
                                                }

                                                Rectangle {
                                                    visible: modelData.profile && String(modelData.profile).length > 0
                                                    implicitWidth: profTagText.implicitWidth + 12
                                                    implicitHeight: 20
                                                    radius: 10
                                                    color: Qt.rgba(pal.fg.r, pal.fg.g, pal.fg.b, 0.06)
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
                                                    fontSize: win.fs(10)
                                                    horizontalPadding: 10
                                                    verticalPadding: 3
                                                    studioPalette: pal
                                                    sansFont: win.sansFont
                                                    monoFont: win.monoFont
                                                    onClicked: if (backend) backend.loadUserPreset(modelData.name)
                                                }

                                                Rectangle {
                                                    width: 24; height: 24; radius: 12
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
                                    font.pixelSize: win.fs(11)
                                    color: pal.textSecondary
                                }

                                Rectangle {
                                    Layout.fillWidth: true
                                    height: 1
                                    color: pal.grid
                                }

                                RowLayout {
                                    Layout.fillWidth: true
                                    spacing: 8

                                    Text {
                                        text: qsTr("SYSTEM DIAGNOSTICS")
                                        font.family: win.monoFont
                                        font.pixelSize: win.fs(10)
                                        font.weight: Font.DemiBold
                                        font.letterSpacing: 1.1
                                        color: pal.muted
                                        Layout.fillWidth: true
                                    }

                                    StudioStatusPill {
                                        text: qsTr("Refresh")
                                        clickable: true
                                        fontSize: win.fs(10)
                                        horizontalPadding: 10
                                        verticalPadding: 4
                                        studioPalette: pal
                                        primaryColor: pal.secondary
                                        sansFont: win.sansFont
                                        monoFont: win.monoFont
                                        onClicked: if (backend) backend.refreshAll()
                                    }

                                    StudioStatusPill {
                                        text: win.diagnosticsCopied ? qsTr("Copied") : qsTr("Copy Diagnostics")
                                        clickable: true
                                        active: win.diagnosticsCopied
                                        fontSize: win.fs(10)
                                        horizontalPadding: 11
                                        verticalPadding: 4
                                        studioPalette: pal
                                        primaryColor: win.diagnosticsCopied ? win.studioOkDot : pal.primary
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

                                Rectangle {
                                    Layout.fillWidth: true
                                    implicitHeight: diagColumn.implicitHeight + 22
                                    radius: pal.controlRadius
                                    color: pal.panelWell
                                    border.width: 1
                                    border.color: pal.borderSubtle
                                    clip: true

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
                                                        font.pixelSize: win.fs(11)
                                                        color: pal.muted
                                                        elide: Text.ElideRight
                                                    }

                                                    Text {
                                                        Layout.fillWidth: true
                                                        text: modelData.v
                                                        font.family: win.monoFont
                                                        font.pixelSize: win.fs(10)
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

                        // =====================================================
                        // TAB 3: STYLE (Quick Appearance Controls + Studio Launcher)
                        // =====================================================
                        StudioThemeDrawer {
                            visible: win.activeTab === 3
                            Layout.fillWidth: true
                            Layout.fillHeight: true
                            studioPalette: pal
                            catalogSource: win.appearanceCatalog
                            sansFont: win.sansFont
                            monoFont: win.monoFont
                            qaStaticRender: win.qaStaticRender
                            languageKey: win._lang
                            onOpenStudioRequested: function(sectionIndex) {
                                win.appearanceTab = sectionIndex
                                win.appearanceVisible = true
                            }
                        }
                    }
                }
            }
        }

        // =====================================================================
        // 4. FULL IN-APP APPEARANCE & SETTINGS STUDIO SLIDE-OVER (A / ,)
        // =====================================================================
        StudioAppearanceStudio {
            id: appearanceStudio
            anchors.fill: parent
            shown: win.appearanceVisible
            activeSection: win.appearanceTab
            studioPalette: pal
            catalogSource: win.appearanceCatalog
            sansFont: win.sansFont
            monoFont: win.monoFont
            qaStaticRender: win.qaStaticRender
            languageKey: win._lang
            onActiveSectionChanged: {
                if (win.appearanceTab !== activeSection)
                    win.appearanceTab = activeSection
            }
            onCloseRequested: win.appearanceVisible = false
        }

        // =====================================================================
        // 5. FROSTED GLASS KEYBOARD SHORTCUTS OVERLAY (? / Esc)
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
