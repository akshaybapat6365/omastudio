import QtQuick
import QtQuick.Controls
import QtQuick.Controls.Material
import QtQuick.Layouts

// Self-contained In-App Appearance & Settings Studio for Studio Audio (`omastudio v2.0.0`).
// Spacious slide-over console (536px) with 5 deep customization tabs, live WCAG 2.1 contrast
// telemetry, 8-mode mathematical Color Harmony generator, 9 per-token color pickers, 6-slider
// non-destructive color grading, 5 surface materials, 4 GPU backdrops, 3D & visualizer styling,
// named Blueprints, JSON import/export, and 50-step Undo/Redo. Zero Canvas anywhere.
Item {
    id: root

    property bool shown: false
    property int activeSection: 0 // 0=Palette, 1=Grading, 2=Surfaces, 3=3D & Visuals, 4=Blueprints
    property var studioPalette: null
    property var catalogSource: (typeof themeCatalog !== "undefined" && themeCatalog) ? themeCatalog : null
    property string sansFont: "Inter"
    property string monoFont: "JetBrainsMono Nerd Font"
    property bool qaStaticRender: false
    property string languageKey: (typeof translator !== "undefined" && translator) ? translator.language : "en"

    signal closeRequested()

    readonly property bool textInputFocused: blueprintNameField.activeFocus || jsonImportField.activeFocus

    // Internal UI state
    property string themeFilter: "all"       // "all" | "studio" | "classic" | "dark" | "light"
    property bool seedPickerOpen: false
    property string editingTokenRole: ""     // "" | "bg" | "surface" | ... | "highlight"
    property string editingVizStop: ""       // "" | "low" | "mid" | "high"
    property bool jsonCopied: false
    property string jsonImportStatus: ""     // "" | "ok" | "err"

    readonly property var _pal: studioPalette
    readonly property bool _isDark: _pal ? _pal.isDark : true
    readonly property color _bg: _pal ? _pal.bg : "#060914"
    readonly property color _fg: _pal ? _pal.fg : "#F0F6FF"
    readonly property color _textSec: _pal ? _pal.textSecondary : "#B8C7E6"
    readonly property color _muted: _pal ? _pal.muted : "#8496BD"
    readonly property color _primary: _pal ? _pal.primary : "#38BDF8"
    readonly property color _secondary: _pal ? _pal.secondary : "#A78BFA"
    readonly property color _highlight: _pal ? _pal.highlight : "#5EEAD4"
    readonly property color _primaryFg: _pal ? _pal.primaryFg : "#04101D"
    readonly property color _ok: _pal ? _pal.ok : "#34D399"
    readonly property color _warn: _pal ? _pal.warn : "#FBBF24"
    readonly property color _danger: _pal ? _pal.danger : "#FB7185"
    readonly property color _surface: _pal ? _pal.surface : "#0F162B"
    readonly property color _panelFill: _pal ? _pal.panelFill : Qt.rgba(0.086, 0.125, 0.235, 0.78)
    readonly property color _panelElev: _pal ? _pal.panelElevated : Qt.rgba(0.118, 0.168, 0.305, 0.86)
    readonly property color _panelWell: _pal ? _pal.panelWell : Qt.rgba(0.024, 0.039, 0.086, 0.86)
    readonly property color _border: _pal ? _pal.borderSubtle : Qt.rgba(0.35, 0.42, 0.62, 0.38)
    readonly property color _glassTop: _pal ? _pal.glassTop : Qt.rgba(1.0, 1.0, 1.0, 0.13)
    readonly property color _glassSheen: _pal ? _pal.glassSheen : Qt.rgba(1.0, 1.0, 1.0, 0.055)
    readonly property color _accentWash: _pal ? _pal.accentWash : Qt.rgba(0.22, 0.74, 0.97, 0.14)
    readonly property color _accentWashStrong: _pal ? _pal.accentWashStrong : Qt.rgba(0.22, 0.74, 0.97, 0.24)
    readonly property color _accentRim: _pal ? _pal.accentRim : Qt.rgba(0.22, 0.74, 0.97, 0.56)
    readonly property color _grid: _pal ? _pal.grid : Qt.rgba(1.0, 1.0, 1.0, 0.08)
    readonly property int _cardR: _pal ? _pal.cardRadius : 14
    readonly property int _ctrlR: _pal ? _pal.controlRadius : 11
    readonly property int _pillR: _pal ? _pal.pillRadius : 999
    readonly property real _fs: _pal ? _pal.fontScale : 1.0
    readonly property bool _dockLeft: _pal ? (_pal.panelPosition === 1) : false

    readonly property var _allThemes: (catalogSource && catalogSource.themes) ? catalogSource.themes : []
    readonly property string _selectedId: catalogSource ? String(catalogSource.selectedThemeId) : "obsidian-aurora"
    readonly property var _blueprints: (catalogSource && catalogSource.blueprints) ? catalogSource.blueprints : []

    readonly property var filteredThemes: {
        var list = root._allThemes
        var out = []
        var f = root.themeFilter
        for (var i = 0; i < list.length; ++i) {
            var t = list[i]
            if (!t) continue
            if (f === "studio" && t.category !== "studio") continue
            if (f === "classic" && t.category !== "classic") continue
            if (f === "dark" && !Boolean(t.isDark)) continue
            if (f === "light" && Boolean(t.isDark)) continue
            out.push(t)
        }
        return out
    }

    function fmtNum(val, decimals) {
        var _dep = root.languageKey
        return Number(val).toLocaleString(Qt.locale(), "f", decimals)
    }

    function gradeColor(grade) {
        if (grade === "AAA") return root._ok
        if (grade === "AA") return root._warn
        return root._danger
    }

    function displayThemeName(entry) {
        var _dep = root.languageKey
        if (!entry) return ""
        if (root._pal && typeof root._pal._localizedThemeName === "function")
            return root._pal._localizedThemeName(String(entry.id), String(entry.name || entry.id))
        return String(entry.name || entry.id)
    }

    function activeTokenColor(role) {
        if (!root._pal) return Qt.color("#38BDF8")
        switch (role) {
        case "bg": return root._pal.bg
        case "surface": return root._pal.surface
        case "surfaceElevated": return root._pal.surfaceElevated
        case "border": return root._pal.border
        case "fg": return root._pal.fg
        case "muted": return root._pal.muted
        case "primary": return root._pal.primary
        case "secondary": return root._pal.secondary
        case "highlight": return root._pal.highlight
        default: return root._pal.primary
        }
    }

    function hasTokenOverride(role) {
        if (!catalogSource) return false
        switch (role) {
        case "bg": return String(catalogSource.customBg).length > 0
        case "surface": return String(catalogSource.customSurface).length > 0
        case "surfaceElevated": return String(catalogSource.customSurfaceElevated).length > 0
        case "border": return String(catalogSource.customBorder).length > 0
        case "fg": return String(catalogSource.customFg).length > 0
        case "muted": return String(catalogSource.customMuted).length > 0
        case "primary": return String(catalogSource.customPrimary).length > 0
        case "secondary": return String(catalogSource.customSecondary).length > 0
        case "highlight": return String(catalogSource.customHighlight).length > 0
        default: return false
        }
    }

    function activeVizStopColor(stop) {
        if (!root._pal) return Qt.color("#38BDF8")
        if (stop === "low") return root._pal.vizLow
        if (stop === "mid") return root._pal.vizMid
        return root._pal.vizHigh
    }

    visible: opacity > 0.01
    opacity: shown ? 1.0 : 0.0
    Behavior on opacity {
        enabled: !root.qaStaticRender
        NumberAnimation { duration: 150; easing.type: Easing.OutCubic }
    }

    // Hidden clipboard bridge for Export Style JSON
    TextEdit {
        id: clipboardBridge
        visible: false
    }

    Timer {
        id: copiedTimer
        interval: 1600
        onTriggered: root.jsonCopied = false
    }

    Timer {
        id: importStatusTimer
        interval: 2200
        onTriggered: root.jsonImportStatus = ""
    }

    // Subtle atmospheric scrim keeping the live 3D Stage visible beside the drawer
    Rectangle {
        anchors.fill: parent
        color: root._isDark
               ? Qt.rgba(root._bg.r, root._bg.g, root._bg.b, 0.36)
               : Qt.rgba(0.0, 0.0, 0.0, 0.16)

        MouseArea {
            anchors.fill: parent
            onClicked: root.closeRequested()
        }
    }

    // Reusable tactile inline glass toggle component
    component StudioSwitchTile: Rectangle {
        id: swTile
        property string label: ""
        property bool checked: false
        signal toggled(bool nextVal)

        Layout.fillWidth: true
        Layout.preferredHeight: 36
        radius: Math.max(4, Math.min(10, root._ctrlR))
        color: root._panelWell
        border.width: 1
        border.color: swTile.checked ? root._accentRim : root._border

        RowLayout {
            anchors.fill: parent
            anchors.leftMargin: 10
            anchors.rightMargin: 10
            spacing: 8

            Text {
                Layout.fillWidth: true
                text: swTile.label
                font.family: root.sansFont
                font.pixelSize: Math.round(11 * root._fs)
                font.weight: Font.Medium
                color: root._fg
                elide: Text.ElideRight
            }

            Rectangle {
                Layout.preferredWidth: 34
                Layout.preferredHeight: 18
                radius: 9
                color: swTile.checked ? root._primary : root._surface
                border.width: 1
                border.color: swTile.checked ? Qt.rgba(1, 1, 1, 0.25) : root._border

                Rectangle {
                    width: 12
                    height: 12
                    radius: 6
                    anchors.verticalCenter: parent.verticalCenter
                    x: swTile.checked ? (parent.width - width - 3) : 3
                    color: swTile.checked ? root._primaryFg : root._textSec
                }
            }
        }

        MouseArea {
            anchors.fill: parent
            cursorShape: Qt.PointingHandCursor
            onClicked: swTile.toggled(!swTile.checked)
        }
    }

    // =========================================================================
    // SLIDE-OVER APPEARANCE STUDIO DRAWER (488px — aligns cleanly over console)
    // =========================================================================
    Rectangle {
        id: drawerPanel
        readonly property int drawerWidth: Math.min(parent.width - 48, 488)
        width: drawerWidth
        anchors.top: parent.top
        anchors.bottom: parent.bottom
        anchors.margins: 12
        x: {
            var targetX = root._dockLeft ? 12 : (parent.width - width - 12)
            var hiddenX = root._dockLeft ? (-width - 20) : (parent.width + 20)
            return root.shown ? targetX : hiddenX
        }
        Behavior on x {
            enabled: !root.qaStaticRender
            NumberAnimation { duration: 190; easing.type: Easing.OutCubic }
        }

        radius: root._cardR
        color: Qt.rgba(root._surface.r, root._surface.g, root._surface.b, 1.0)
        border.width: 1
        border.color: root._accentRim
        clip: true

        // Absorb clicks inside panel so scrim doesn't dismiss
        MouseArea {
            anchors.fill: parent
            onClicked: {}
        }

        // Upper liquid-glass sheen
        Rectangle {
            anchors.top: parent.top
            anchors.left: parent.left
            anchors.right: parent.right
            height: 68
            gradient: Gradient {
                GradientStop { position: 0.0; color: root._glassSheen }
                GradientStop { position: 1.0; color: "transparent" }
            }
        }

        // Luminous top accent filament
        Rectangle {
            anchors.top: parent.top
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.leftMargin: root._cardR + 6
            anchors.rightMargin: root._cardR + 6
            height: 2
            radius: 1
            gradient: Gradient {
                orientation: Gradient.Horizontal
                GradientStop { position: 0.0; color: root._primary }
                GradientStop { position: 0.5; color: root._secondary }
                GradientStop { position: 1.0; color: root._highlight }
            }
        }

        ColumnLayout {
            anchors.fill: parent
            anchors.margins: 16
            spacing: 10

            // -----------------------------------------------------------------
            // HEADER TOOLBAR: Title + Undo / Redo / Randomize / Reset / Close
            // -----------------------------------------------------------------
            RowLayout {
                Layout.fillWidth: true
                spacing: 8

                // Jewel chromatic badge
                Rectangle {
                    Layout.preferredWidth: 30
                    Layout.preferredHeight: 30
                    radius: 9
                    border.width: 1
                    border.color: Qt.rgba(1, 1, 1, 0.22)
                    gradient: Gradient {
                        GradientStop { position: 0.0; color: root._primary }
                        GradientStop { position: 0.55; color: root._secondary }
                        GradientStop { position: 1.0; color: root._highlight }
                    }

                    Text {
                        anchors.centerIn: parent
                        text: "✦"
                        font.family: root.sansFont
                        font.pixelSize: 13
                        font.weight: Font.Bold
                        color: root._primaryFg
                    }
                }

                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: 1

                    Text {
                        text: qsTr("Appearance Studio")
                        font.family: root.sansFont
                        font.pixelSize: Math.round(15 * root._fs)
                        font.weight: Font.DemiBold
                        color: root._fg
                        elide: Text.ElideRight
                        Layout.fillWidth: true
                    }

                    Text {
                        text: (root._pal ? root._pal.name : "") + " · " + (root._isDark ? qsTr("Dark") : qsTr("Light"))
                        font.family: root.monoFont
                        font.pixelSize: 10
                        color: root._muted
                        elide: Text.ElideRight
                        Layout.fillWidth: true
                    }
                }

                // Undo / Redo / Randomize / Reset / Close pill strip
                Rectangle {
                    implicitWidth: hdrBtnRow.implicitWidth + 8
                    implicitHeight: 32
                    radius: height / 2
                    color: root._panelWell
                    border.width: 1
                    border.color: root._border

                    Row {
                        id: hdrBtnRow
                        anchors.centerIn: parent
                        spacing: 2

                        // Undo
                        Rectangle {
                            width: 26; height: 26; radius: 13
                            color: undoMa.containsMouse && undoMa.enabled ? root._panelElev : "transparent"
                            opacity: catalogSource && catalogSource.canUndo ? 1.0 : 0.38
                            Text {
                                anchors.centerIn: parent
                                text: "↶"
                                font.family: root.sansFont
                                font.pixelSize: 14
                                color: root._fg
                            }
                            MouseArea {
                                id: undoMa
                                anchors.fill: parent
                                hoverEnabled: true
                                enabled: catalogSource && catalogSource.canUndo
                                cursorShape: enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
                                onClicked: catalogSource.undo()
                            }
                        }

                        // Redo
                        Rectangle {
                            width: 26; height: 26; radius: 13
                            color: redoMa.containsMouse && redoMa.enabled ? root._panelElev : "transparent"
                            opacity: catalogSource && catalogSource.canRedo ? 1.0 : 0.38
                            Text {
                                anchors.centerIn: parent
                                text: "↷"
                                font.family: root.sansFont
                                font.pixelSize: 14
                                color: root._fg
                            }
                            MouseArea {
                                id: redoMa
                                anchors.fill: parent
                                hoverEnabled: true
                                enabled: catalogSource && catalogSource.canRedo
                                cursorShape: enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
                                onClicked: catalogSource.redo()
                            }
                        }

                        // Randomize Harmony
                        Rectangle {
                            width: 26; height: 26; radius: 13
                            color: randMa.containsMouse ? root._accentWashStrong : "transparent"
                            Text {
                                anchors.centerIn: parent
                                text: "✦"
                                font.family: root.sansFont
                                font.pixelSize: 12
                                color: root._secondary
                            }
                            MouseArea {
                                id: randMa
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: if (catalogSource) catalogSource.randomizeHarmony()
                            }
                        }

                        // Reset All Visual Style
                        Rectangle {
                            width: 26; height: 26; radius: 13
                            color: rstMa.containsMouse ? root._panelElev : "transparent"
                            Text {
                                anchors.centerIn: parent
                                text: "↺"
                                font.family: root.sansFont
                                font.pixelSize: 13
                                color: root._fg
                            }
                            MouseArea {
                                id: rstMa
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: {
                                    root.editingTokenRole = ""
                                    root.editingVizStop = ""
                                    root.seedPickerOpen = false
                                    if (catalogSource) catalogSource.resetVisualStyle()
                                }
                            }
                        }

                        Rectangle {
                            width: 1; height: 14
                            anchors.verticalCenter: parent.verticalCenter
                            color: root._border
                        }

                        // Close
                        Rectangle {
                            width: 26; height: 26; radius: 13
                            color: clsMa.containsMouse ? Qt.rgba(root._danger.r, root._danger.g, root._danger.b, 0.22) : "transparent"
                            Text {
                                anchors.centerIn: parent
                                text: "×"
                                font.family: root.sansFont
                                font.pixelSize: 16
                                color: clsMa.containsMouse ? root._danger : root._fg
                            }
                            MouseArea {
                                id: clsMa
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: root.closeRequested()
                            }
                        }
                    }
                }
            }

            // -----------------------------------------------------------------
            // 5 SUB-TABS SEGMENTED BAR
            // -----------------------------------------------------------------
            Rectangle {
                Layout.fillWidth: true
                Layout.preferredHeight: 34
                radius: height / 2
                color: root._panelWell
                border.width: 1
                border.color: root._border

                RowLayout {
                    anchors.fill: parent
                    anchors.margins: 3
                    spacing: 2

                    Repeater {
                        model: [
                            { idx: 0, label: qsTr("Palette") },
                            { idx: 1, label: qsTr("Grading") },
                            { idx: 2, label: qsTr("Surfaces") },
                            { idx: 3, label: qsTr("3D & Visuals") },
                            { idx: 4, label: qsTr("Blueprints") }
                        ]

                        delegate: Rectangle {
                            id: secTab
                            required property var modelData
                            readonly property bool selected: root.activeSection === modelData.idx
                            Layout.fillWidth: true
                            Layout.fillHeight: true
                            radius: height / 2
                            color: selected
                                   ? root._accentWashStrong
                                   : (secMa.containsMouse ? Qt.rgba(root._fg.r, root._fg.g, root._fg.b, 0.07) : "transparent")
                            border.width: selected ? 1 : 0
                            border.color: root._accentRim

                            Text {
                                anchors.centerIn: parent
                                text: secTab.modelData.label
                                font.family: root.sansFont
                                font.pixelSize: Math.round(10 * root._fs)
                                font.weight: secTab.selected ? Font.DemiBold : Font.Medium
                                color: secTab.selected ? root._fg : root._textSec
                                elide: Text.ElideRight
                                maximumLineCount: 1
                            }

                            MouseArea {
                                id: secMa
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: root.activeSection = secTab.modelData.idx
                            }
                        }
                    }
                }
            }

            // =================================================================
            // SUB-TAB 0: PALETTE & HARMONY + PER-TOKEN EDITOR + WCAG 2.1 METER
            // =================================================================
            Flickable {
                visible: root.activeSection === 0
                Layout.fillWidth: true
                Layout.fillHeight: true
                contentWidth: width
                contentHeight: tab0Col.implicitHeight + 8
                clip: true
                boundsBehavior: Flickable.StopAtBounds

                ColumnLayout {
                    id: tab0Col
                    width: parent.width
                    spacing: 10

                    // Live WCAG 2.1 Contrast Telemetry Capsule
                    Rectangle {
                        Layout.fillWidth: true
                        Layout.preferredHeight: 38
                        radius: Math.max(4, root._ctrlR)
                        color: root._panelWell
                        border.width: 1
                        border.color: root._border

                        RowLayout {
                            anchors.fill: parent
                            anchors.leftMargin: 12
                            anchors.rightMargin: 12
                            spacing: 10

                            Text {
                                text: "WCAG 2.1"
                                font.family: root.monoFont
                                font.pixelSize: 9
                                font.weight: Font.Bold
                                font.letterSpacing: 0.8
                                color: root._muted
                            }

                            // Text contrast
                            Row {
                                spacing: 5
                                Text {
                                    anchors.verticalCenter: parent.verticalCenter
                                    text: qsTr("Text") + " " + root.fmtNum(root._pal ? root._pal.textContrastRatio : 14.0, 1) + ":1"
                                    font.family: root.monoFont
                                    font.pixelSize: 10
                                    font.weight: Font.DemiBold
                                    color: root._fg
                                }
                                Rectangle {
                                    readonly property string gradeText: root._pal ? root._pal.textContrastGrade : "AAA"
                                    readonly property color gradeCol: root.gradeColor(gradeText)
                                    anchors.verticalCenter: parent.verticalCenter
                                    implicitWidth: tgTxt.implicitWidth + 10
                                    implicitHeight: 16
                                    radius: 8
                                    color: Qt.rgba(gradeCol.r, gradeCol.g, gradeCol.b, 0.20)
                                    border.width: 1
                                    border.color: Qt.rgba(gradeCol.r, gradeCol.g, gradeCol.b, 0.65)
                                    Text {
                                        id: tgTxt
                                        anchors.centerIn: parent
                                        text: parent.gradeText
                                        font.family: root.monoFont
                                        font.pixelSize: 8
                                        font.weight: Font.Bold
                                        color: parent.gradeCol
                                    }
                                }
                            }

                            Rectangle { width: 1; height: 14; color: root._border }

                            // Accent contrast
                            Row {
                                spacing: 5
                                Text {
                                    anchors.verticalCenter: parent.verticalCenter
                                    text: qsTr("Accent") + " " + root.fmtNum(root._pal ? root._pal.accentContrastRatio : 7.5, 1) + ":1"
                                    font.family: root.monoFont
                                    font.pixelSize: 10
                                    font.weight: Font.DemiBold
                                    color: root._fg
                                }
                                Rectangle {
                                    readonly property string gradeText: root._pal ? root._pal.accentContrastGrade : "AAA"
                                    readonly property color gradeCol: root.gradeColor(gradeText)
                                    anchors.verticalCenter: parent.verticalCenter
                                    implicitWidth: agTxt.implicitWidth + 10
                                    implicitHeight: 16
                                    radius: 8
                                    color: Qt.rgba(gradeCol.r, gradeCol.g, gradeCol.b, 0.20)
                                    border.width: 1
                                    border.color: Qt.rgba(gradeCol.r, gradeCol.g, gradeCol.b, 0.65)
                                    Text {
                                        id: agTxt
                                        anchors.centerIn: parent
                                        text: parent.gradeText
                                        font.family: root.monoFont
                                        font.pixelSize: 8
                                        font.weight: Font.Bold
                                        color: parent.gradeCol
                                    }
                                }
                            }

                            Item { Layout.fillWidth: true }

                            // 3-dot live active palette swatch preview
                            Row {
                                spacing: 3
                                Rectangle { width: 9; height: 9; radius: 4.5; color: root._primary }
                                Rectangle { width: 9; height: 9; radius: 4.5; color: root._secondary }
                                Rectangle { width: 9; height: 9; radius: 4.5; color: root._highlight }
                            }
                        }
                    }

                    // Theme Gallery (22 Curated Built-In Themes)
                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 6

                        Text {
                            text: qsTr("PALETTES") + " (" + root._allThemes.length + ")"
                            font.family: root.monoFont
                            font.pixelSize: 9
                            font.weight: Font.DemiBold
                            font.letterSpacing: 1.0
                            color: root._muted
                        }

                        Item { Layout.fillWidth: true }

                        Rectangle {
                            implicitWidth: galFilterRow.implicitWidth + 6
                            implicitHeight: 24
                            radius: 12
                            color: root._panelWell
                            border.width: 1
                            border.color: root._border

                            Row {
                                id: galFilterRow
                                anchors.centerIn: parent
                                spacing: 2

                                Repeater {
                                    model: [
                                        { id: "all", label: qsTr("All") },
                                        { id: "studio", label: qsTr("Studio") },
                                        { id: "classic", label: qsTr("Classic") },
                                        { id: "dark", label: qsTr("Dark") },
                                        { id: "light", label: qsTr("Light") }
                                    ]

                                    delegate: Rectangle {
                                        id: gfChip
                                        required property var modelData
                                        readonly property bool sel: root.themeFilter === modelData.id
                                        implicitWidth: gfTxt.implicitWidth + 10
                                        height: 18
                                        radius: 9
                                        color: sel ? root._accentWashStrong : "transparent"
                                        border.width: sel ? 1 : 0
                                        border.color: root._accentRim

                                        Text {
                                            id: gfTxt
                                            anchors.centerIn: parent
                                            text: gfChip.modelData.label
                                            font.family: root.sansFont
                                            font.pixelSize: 9
                                            font.weight: gfChip.sel ? Font.DemiBold : Font.Medium
                                            color: gfChip.sel ? root._fg : root._textSec
                                        }

                                        MouseArea {
                                            anchors.fill: parent
                                            cursorShape: Qt.PointingHandCursor
                                            onClicked: root.themeFilter = gfChip.modelData.id
                                        }
                                    }
                                }
                            }
                        }
                    }

                    Flickable {
                        id: galleryTray
                        Layout.fillWidth: true
                        Layout.preferredHeight: 152
                        contentWidth: width
                        contentHeight: galleryGrid.implicitHeight
                        clip: true
                        boundsBehavior: Flickable.StopAtBounds

                        GridLayout {
                            id: galleryGrid
                            width: galleryTray.width
                            columns: 2
                            columnSpacing: 6
                            rowSpacing: 5

                            Repeater {
                                model: root.filteredThemes

                                delegate: Rectangle {
                                    id: tCard
                                    required property var modelData
                                    readonly property bool sel: String(modelData.id) === root._selectedId
                                                                && (!catalogSource || catalogSource.harmonyMode === 0)
                                    readonly property color sBg: Qt.color(String(modelData.bg || "#0c0c10"))
                                    readonly property color sP: Qt.color(String(modelData.primary || "#38BDF8"))
                                    readonly property color sS: Qt.color(String(modelData.secondary || "#A78BFA"))
                                    readonly property color sH: Qt.color(String(modelData.highlight || "#5EEAD4"))

                                    Layout.fillWidth: true
                                    Layout.preferredHeight: 33
                                    radius: Math.max(4, Math.min(10, root._ctrlR))
                                    color: sel ? root._panelElev : (tcMa.containsMouse ? root._panelElev : root._panelWell)
                                    border.width: 1
                                    border.color: sel ? root._accentRim : root._border
                                    clip: true

                                    Rectangle {
                                        visible: tCard.sel
                                        anchors.fill: parent
                                        radius: parent.radius
                                        color: root._accentWash
                                    }

                                    RowLayout {
                                        anchors.fill: parent
                                        anchors.leftMargin: 8
                                        anchors.rightMargin: 8
                                        spacing: 7

                                        Rectangle {
                                            Layout.preferredWidth: 34
                                            Layout.preferredHeight: 16
                                            radius: 8
                                            color: tCard.sBg
                                            border.width: 1
                                            border.color: Qt.rgba(tCard.sP.r, tCard.sP.g, tCard.sP.b, 0.45)

                                            Row {
                                                anchors.centerIn: parent
                                                spacing: 2.5
                                                Rectangle { width: 7; height: 7; radius: 3.5; color: tCard.sP }
                                                Rectangle { width: 7; height: 7; radius: 3.5; color: tCard.sS }
                                                Rectangle { width: 7; height: 7; radius: 3.5; color: tCard.sH }
                                            }
                                        }

                                        Text {
                                            Layout.fillWidth: true
                                            text: root.displayThemeName(tCard.modelData)
                                            font.family: root.sansFont
                                            font.pixelSize: 10
                                            font.weight: tCard.sel ? Font.DemiBold : Font.Medium
                                            color: tCard.sel ? root._fg : root._textSec
                                            elide: Text.ElideRight
                                        }

                                        Rectangle {
                                            visible: tCard.sel
                                            Layout.preferredWidth: 15
                                            Layout.preferredHeight: 15
                                            radius: 7.5
                                            color: root._primary
                                            Text {
                                                anchors.centerIn: parent
                                                text: "✓"
                                                font.family: root.sansFont
                                                font.pixelSize: 9
                                                font.weight: Font.Bold
                                                color: root._primaryFg
                                            }
                                        }
                                    }

                                    MouseArea {
                                        id: tcMa
                                        anchors.fill: parent
                                        hoverEnabled: true
                                        cursorShape: Qt.PointingHandCursor
                                        onClicked: if (catalogSource) catalogSource.selectTheme(String(tCard.modelData.id))
                                    }
                                }
                            }
                        }
                    }

                    Rectangle { Layout.fillWidth: true; height: 1; color: root._grid }

                    // Color Harmony Generator (Seed + 8 Harmony Modes + Dark/Light Anchor)
                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 6

                        Text {
                            text: qsTr("COLOR HARMONY GENERATOR")
                            font.family: root.monoFont
                            font.pixelSize: 9
                            font.weight: Font.DemiBold
                            font.letterSpacing: 1.0
                            color: root._muted
                            Layout.fillWidth: true
                        }

                        // Dark / Light Anchor Toggle (-1 Auto | 0 Light | 1 Dark)
                        Rectangle {
                            implicitWidth: anchorRow.implicitWidth + 6
                            implicitHeight: 24
                            radius: 12
                            color: root._panelWell
                            border.width: 1
                            border.color: root._border

                            Row {
                                id: anchorRow
                                anchors.centerIn: parent
                                spacing: 2

                                Repeater {
                                    model: [
                                        { val: -1, label: qsTr("Auto") },
                                        { val: 0, label: qsTr("Light") },
                                        { val: 1, label: qsTr("Dark") }
                                    ]

                                    delegate: Rectangle {
                                        id: ancPill
                                        required property var modelData
                                        readonly property bool sel: catalogSource && catalogSource.darkModeOverride === modelData.val
                                        implicitWidth: ancTxt.implicitWidth + 10
                                        height: 18
                                        radius: 9
                                        color: sel ? root._accentWashStrong : "transparent"
                                        border.width: sel ? 1 : 0
                                        border.color: root._accentRim

                                        Text {
                                            id: ancTxt
                                            anchors.centerIn: parent
                                            text: ancPill.modelData.label
                                            font.family: root.sansFont
                                            font.pixelSize: 9
                                            font.weight: ancPill.sel ? Font.DemiBold : Font.Medium
                                            color: ancPill.sel ? root._fg : root._textSec
                                        }

                                        MouseArea {
                                            anchors.fill: parent
                                            cursorShape: Qt.PointingHandCursor
                                            onClicked: if (catalogSource) catalogSource.darkModeOverride = ancPill.modelData.val
                                        }
                                    }
                                }
                            }
                        }
                    }

                    // Seed Color bar + Randomize CTA
                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 8

                        Rectangle {
                            Layout.fillWidth: true
                            Layout.preferredHeight: 32
                            radius: Math.max(4, root._ctrlR)
                            color: root._panelWell
                            border.width: 1
                            border.color: root.seedPickerOpen ? root._accentRim : root._border

                            RowLayout {
                                anchors.fill: parent
                                anchors.leftMargin: 8
                                anchors.rightMargin: 10
                                spacing: 8

                                Rectangle {
                                    Layout.preferredWidth: 18
                                    Layout.preferredHeight: 18
                                    radius: 9
                                    color: catalogSource ? String(catalogSource.seedColor) : "#38BDF8"
                                    border.width: 1
                                    border.color: Qt.rgba(1, 1, 1, 0.35)
                                }

                                Text {
                                    text: qsTr("Seed Color")
                                    font.family: root.sansFont
                                    font.pixelSize: 11
                                    font.weight: Font.Medium
                                    color: root._fg
                                }

                                Text {
                                    text: catalogSource ? String(catalogSource.seedColor) : "#38BDF8"
                                    font.family: root.monoFont
                                    font.pixelSize: 10
                                    color: root._primary
                                    Layout.fillWidth: true
                                }

                                Text {
                                    text: root.seedPickerOpen ? "▴" : "▾"
                                    font.family: root.sansFont
                                    font.pixelSize: 11
                                    color: root._muted
                                }
                            }

                            MouseArea {
                                anchors.fill: parent
                                cursorShape: Qt.PointingHandCursor
                                onClicked: {
                                    root.seedPickerOpen = !root.seedPickerOpen
                                    if (root.seedPickerOpen) root.editingTokenRole = ""
                                }
                            }
                        }

                        StudioStatusPill {
                            text: qsTr("Randomize")
                            clickable: true
                            active: true
                            fontSize: 10
                            horizontalPadding: 11
                            verticalPadding: 6
                            studioPalette: root._pal
                            primaryColor: root._secondary
                            onClicked: if (catalogSource) catalogSource.randomizeHarmony()
                        }
                    }

                    // Expandable inline GPU Seed Color Picker
                    Rectangle {
                        visible: root.seedPickerOpen
                        Layout.fillWidth: true
                        implicitHeight: seedPicker.implicitHeight + 16
                        radius: Math.max(4, root._ctrlR)
                        color: root._panelWell
                        border.width: 1
                        border.color: root._accentRim

                        StudioColorPicker {
                            id: seedPicker
                            anchors.left: parent.left
                            anchors.right: parent.right
                            anchors.top: parent.top
                            anchors.margins: 8
                            compact: true
                            colorValue: catalogSource ? Qt.color(String(catalogSource.seedColor)) : Qt.color("#38BDF8")
                            fgColor: root._fg
                            mutedColor: root._muted
                            panelColor: root._surface
                            borderColor: root._border
                            accentColor: root._primary
                            cornerRadius: root._ctrlR
                            sansFont: root.sansFont
                            monoFont: root.monoFont
                            onColorEdited: function(hex) {
                                if (catalogSource)
                                    catalogSource.seedColor = hex
                            }
                        }
                    }

                    // 8 Harmony Mode Chips (4x2 crisp grid)
                    GridLayout {
                        Layout.fillWidth: true
                        columns: 4
                        columnSpacing: 5
                        rowSpacing: 5

                        Repeater {
                            model: [
                                { m: 0, label: qsTr("Preset") },
                                { m: 1, label: qsTr("Mono") },
                                { m: 2, label: qsTr("Analogous") },
                                { m: 3, label: qsTr("Complement") },
                                { m: 4, label: qsTr("Triadic") },
                                { m: 5, label: qsTr("Split-Comp") },
                                { m: 6, label: qsTr("Pastel") },
                                { m: 7, label: qsTr("Neon") }
                            ]

                            delegate: Rectangle {
                                id: hChip
                                required property var modelData
                                readonly property bool sel: catalogSource && catalogSource.harmonyMode === modelData.m
                                Layout.fillWidth: true
                                Layout.preferredHeight: 26
                                radius: 13
                                color: sel ? root._accentWashStrong : (hmMa.containsMouse ? root._panelElev : root._panelWell)
                                border.width: 1
                                border.color: sel ? root._accentRim : root._border

                                Text {
                                    anchors.centerIn: parent
                                    width: parent.width - 8
                                    horizontalAlignment: Text.AlignHCenter
                                    text: hChip.modelData.label
                                    font.family: root.sansFont
                                    font.pixelSize: 10
                                    font.weight: hChip.sel ? Font.DemiBold : Font.Medium
                                    color: hChip.sel ? root._fg : root._textSec
                                    elide: Text.ElideRight
                                }

                                MouseArea {
                                    id: hmMa
                                    anchors.fill: parent
                                    hoverEnabled: true
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: {
                                        if (!catalogSource) return
                                        if (hChip.modelData.m === 0)
                                            catalogSource.harmonyMode = 0
                                        else
                                            catalogSource.generateFromSeed(catalogSource.seedColor,
                                                                           hChip.modelData.m,
                                                                           catalogSource.darkModeOverride)
                                    }
                                }
                            }
                        }
                    }

                    Rectangle { Layout.fillWidth: true; height: 1; color: root._grid }

                    // Per-Token 9-Role Color Editor
                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 6

                        Text {
                            text: qsTr("TOKEN OVERRIDES")
                            font.family: root.monoFont
                            font.pixelSize: 9
                            font.weight: Font.DemiBold
                            font.letterSpacing: 1.0
                            color: root._muted
                            Layout.fillWidth: true
                        }

                        StudioStatusPill {
                            text: qsTr("Reset Tokens")
                            clickable: true
                            fontSize: 9
                            horizontalPadding: 9
                            verticalPadding: 3
                            studioPalette: root._pal
                            onClicked: {
                                root.editingTokenRole = ""
                                if (catalogSource) catalogSource.resetCustomColors()
                            }
                        }
                    }

                    GridLayout {
                        Layout.fillWidth: true
                        columns: 3
                        columnSpacing: 6
                        rowSpacing: 5

                        Repeater {
                            model: [
                                { role: "bg", label: qsTr("Background") },
                                { role: "surface", label: qsTr("Surface") },
                                { role: "surfaceElevated", label: qsTr("Elevated") },
                                { role: "border", label: qsTr("Border") },
                                { role: "fg", label: qsTr("Text") },
                                { role: "muted", label: qsTr("Muted Text") },
                                { role: "primary", label: qsTr("Primary") },
                                { role: "secondary", label: qsTr("Secondary") },
                                { role: "highlight", label: qsTr("Highlight") }
                            ]

                            delegate: Rectangle {
                                id: tokChip
                                required property var modelData
                                readonly property bool sel: root.editingTokenRole === modelData.role
                                readonly property bool overridden: root.hasTokenOverride(modelData.role)
                                readonly property color tokColor: root.activeTokenColor(modelData.role)

                                Layout.fillWidth: true
                                Layout.preferredHeight: 30
                                radius: Math.max(4, Math.min(9, root._ctrlR))
                                color: sel ? root._panelElev : root._panelWell
                                border.width: 1
                                border.color: sel ? root._accentRim : (overridden ? Qt.rgba(root._secondary.r, root._secondary.g, root._secondary.b, 0.55) : root._border)

                                RowLayout {
                                    anchors.fill: parent
                                    anchors.leftMargin: 7
                                    anchors.rightMargin: 7
                                    spacing: 6

                                    Rectangle {
                                        Layout.preferredWidth: 14
                                        Layout.preferredHeight: 14
                                        radius: 4
                                        color: tokChip.tokColor
                                        border.width: 1
                                        border.color: Qt.rgba(1, 1, 1, 0.30)
                                    }

                                    Text {
                                        Layout.fillWidth: true
                                        text: tokChip.modelData.label
                                        font.family: root.sansFont
                                        font.pixelSize: 10
                                        font.weight: tokChip.sel ? Font.DemiBold : Font.Medium
                                        color: tokChip.sel ? root._fg : root._textSec
                                        elide: Text.ElideRight
                                    }

                                    Rectangle {
                                        visible: tokChip.overridden
                                        Layout.preferredWidth: 5
                                        Layout.preferredHeight: 5
                                        radius: 2.5
                                        color: root._secondary
                                    }
                                }

                                MouseArea {
                                    anchors.fill: parent
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: {
                                        root.editingTokenRole = (root.editingTokenRole === tokChip.modelData.role)
                                                                ? ""
                                                                : tokChip.modelData.role
                                        if (root.editingTokenRole.length > 0)
                                            root.seedPickerOpen = false
                                    }
                                }
                            }
                        }
                    }

                    // Inline Token Color Picker when a token role is active
                    Rectangle {
                        visible: root.editingTokenRole.length > 0
                        Layout.fillWidth: true
                        implicitHeight: tokPickerCol.implicitHeight + 16
                        radius: Math.max(4, root._ctrlR)
                        color: root._panelWell
                        border.width: 1
                        border.color: root._accentRim

                        ColumnLayout {
                            id: tokPickerCol
                            anchors.left: parent.left
                            anchors.right: parent.right
                            anchors.top: parent.top
                            anchors.margins: 8
                            spacing: 6

                            RowLayout {
                                Layout.fillWidth: true
                                Text {
                                    text: qsTr("Editing Token") + ": " + root.editingTokenRole
                                    font.family: root.monoFont
                                    font.pixelSize: 10
                                    font.weight: Font.DemiBold
                                    color: root._primary
                                    Layout.fillWidth: true
                                }

                                StudioStatusPill {
                                    visible: root.hasTokenOverride(root.editingTokenRole)
                                    text: qsTr("Inherit")
                                    clickable: true
                                    fontSize: 9
                                    horizontalPadding: 8
                                    verticalPadding: 2
                                    studioPalette: root._pal
                                    onClicked: if (catalogSource) catalogSource.setTokenColor(root.editingTokenRole, "")
                                }
                            }

                            StudioColorPicker {
                                Layout.fillWidth: true
                                compact: true
                                colorValue: root.activeTokenColor(root.editingTokenRole)
                                fgColor: root._fg
                                mutedColor: root._muted
                                panelColor: root._surface
                                borderColor: root._border
                                accentColor: root._primary
                                cornerRadius: root._ctrlR
                                sansFont: root.sansFont
                                monoFont: root.monoFont
                                onColorEdited: function(hex) {
                                    if (catalogSource && root.editingTokenRole.length > 0)
                                        catalogSource.setTokenColor(root.editingTokenRole, hex)
                                }
                            }
                        }
                    }
                }
            }

            // =================================================================
            // SUB-TAB 1: 6-SLIDER REAL-TIME NON-DESTRUCTIVE COLOR GRADING
            // =================================================================
            Flickable {
                visible: root.activeSection === 1
                Layout.fillWidth: true
                Layout.fillHeight: true
                contentWidth: width
                contentHeight: tab1Col.implicitHeight + 8
                clip: true
                boundsBehavior: Flickable.StopAtBounds

                ColumnLayout {
                    id: tab1Col
                    width: parent.width
                    spacing: 11

                    // Live Graded Palette Preview Card + WCAG Grades
                    Rectangle {
                        Layout.fillWidth: true
                        Layout.preferredHeight: 54
                        radius: Math.max(4, root._ctrlR)
                        color: root._panelWell
                        border.width: 1
                        border.color: root._border

                        RowLayout {
                            anchors.fill: parent
                            anchors.leftMargin: 10
                            anchors.rightMargin: 10
                            spacing: 6

                            Repeater {
                                model: [
                                    { c: root._bg, tag: "BG" },
                                    { c: root._surface, tag: "SRF" },
                                    { c: root._fg, tag: "FG" },
                                    { c: root._primary, tag: "PRI" },
                                    { c: root._secondary, tag: "SEC" },
                                    { c: root._highlight, tag: "HI" }
                                ]

                                delegate: Column {
                                    required property var modelData
                                    spacing: 3
                                    Layout.alignment: Qt.AlignVCenter

                                    Rectangle {
                                        width: 24
                                        height: 20
                                        radius: 6
                                        color: modelData.c
                                        border.width: 1
                                        border.color: Qt.rgba(1, 1, 1, 0.25)
                                    }

                                    Text {
                                        anchors.horizontalCenter: parent.horizontalCenter
                                        text: modelData.tag
                                        font.family: root.monoFont
                                        font.pixelSize: 8
                                        color: root._muted
                                    }
                                }
                            }

                            Item { Layout.fillWidth: true }

                            ColumnLayout {
                                spacing: 2
                                Layout.alignment: Qt.AlignVCenter

                                Text {
                                    Layout.alignment: Qt.AlignRight
                                    text: qsTr("Text") + " " + root.fmtNum(root._pal ? root._pal.textContrastRatio : 14.0, 1) + ":1 (" + (root._pal ? root._pal.textContrastGrade : "AAA") + ")"
                                    font.family: root.monoFont
                                    font.pixelSize: 9
                                    font.weight: Font.DemiBold
                                    color: root.gradeColor(root._pal ? root._pal.textContrastGrade : "AAA")
                                }
                                Text {
                                    Layout.alignment: Qt.AlignRight
                                    text: qsTr("Accent") + " " + root.fmtNum(root._pal ? root._pal.accentContrastRatio : 7.5, 1) + ":1 (" + (root._pal ? root._pal.accentContrastGrade : "AAA") + ")"
                                    font.family: root.monoFont
                                    font.pixelSize: 9
                                    font.weight: Font.DemiBold
                                    color: root.gradeColor(root._pal ? root._pal.accentContrastGrade : "AAA")
                                }
                            }
                        }
                    }

                    RowLayout {
                        Layout.fillWidth: true
                        Text {
                            text: qsTr("REAL-TIME COLOR GRADING")
                            font.family: root.monoFont
                            font.pixelSize: 9
                            font.weight: Font.DemiBold
                            font.letterSpacing: 1.0
                            color: root._muted
                            Layout.fillWidth: true
                        }

                        StudioStatusPill {
                            text: qsTr("Reset Grading")
                            clickable: true
                            fontSize: 9
                            horizontalPadding: 10
                            verticalPadding: 4
                            studioPalette: root._pal
                            onClicked: if (catalogSource) catalogSource.resetColorGrading()
                        }
                    }

                    StudioSlider {
                        Layout.fillWidth: true
                        label: qsTr("Hue Shift")
                        subtitle: qsTr("Rotate accent and surface hue spectrum smoothly")
                        from: -180
                        to: 180
                        stepSize: 1
                        defaultValue: 0
                        rainbowTrack: true
                        value: catalogSource ? catalogSource.gradeHueShift : 0
                        displayValue: (value > 0.5 ? "+" : "") + root.fmtNum(Math.round(value), 0) + "°"
                        studioPalette: root._pal
                        sansFont: root.sansFont
                        monoFont: root.monoFont
                        onMoved: function(v) { if (catalogSource) catalogSource.gradeHueShift = v }
                    }

                    StudioSlider {
                        Layout.fillWidth: true
                        label: qsTr("Vibrance")
                        subtitle: qsTr("Boost or tame chromatic saturation across all tokens")
                        from: -50
                        to: 50
                        stepSize: 1
                        defaultValue: 0
                        value: catalogSource ? catalogSource.gradeVibrance : 0
                        displayValue: (value > 0.5 ? "+" : "") + root.fmtNum(Math.round(value), 0)
                        studioPalette: root._pal
                        sansFont: root.sansFont
                        monoFont: root.monoFont
                        onMoved: function(v) { if (catalogSource) catalogSource.gradeVibrance = v }
                    }

                    StudioSlider {
                        Layout.fillWidth: true
                        label: qsTr("Contrast")
                        subtitle: qsTr("Expand or soften tonal separation between glass and text")
                        from: -30
                        to: 40
                        stepSize: 1
                        defaultValue: 0
                        value: catalogSource ? catalogSource.gradeContrast : 0
                        displayValue: (value > 0.5 ? "+" : "") + root.fmtNum(Math.round(value), 0)
                        studioPalette: root._pal
                        sansFont: root.sansFont
                        monoFont: root.monoFont
                        onMoved: function(v) { if (catalogSource) catalogSource.gradeContrast = v }
                    }

                    StudioSlider {
                        Layout.fillWidth: true
                        label: qsTr("Temperature")
                        subtitle: qsTr("Shift overall white balance from cool studio slate to warm amber")
                        from: -40
                        to: 40
                        stepSize: 1
                        defaultValue: 0
                        value: catalogSource ? catalogSource.gradeTemperature : 0
                        displayValue: (value > 0.5 ? "+" : "") + root.fmtNum(Math.round(value), 0)
                        studioPalette: root._pal
                        accentColor: "#38BDF8"
                        secondaryColor: "#F59E0B"
                        sansFont: root.sansFont
                        monoFont: root.monoFont
                        onMoved: function(v) { if (catalogSource) catalogSource.gradeTemperature = v }
                    }

                    StudioSlider {
                        Layout.fillWidth: true
                        label: qsTr("Shadows")
                        subtitle: qsTr("Lift or deepen obsidian wells and recessed dark chambers")
                        from: -25
                        to: 25
                        stepSize: 1
                        defaultValue: 0
                        value: catalogSource ? catalogSource.gradeShadows : 0
                        displayValue: (value > 0.5 ? "+" : "") + root.fmtNum(Math.round(value), 0)
                        studioPalette: root._pal
                        sansFont: root.sansFont
                        monoFont: root.monoFont
                        onMoved: function(v) { if (catalogSource) catalogSource.gradeShadows = v }
                    }

                    StudioSlider {
                        Layout.fillWidth: true
                        label: qsTr("Highlights")
                        subtitle: qsTr("Sculpt specular brightness on luminous crests and typography")
                        from: -25
                        to: 25
                        stepSize: 1
                        defaultValue: 0
                        value: catalogSource ? catalogSource.gradeHighlights : 0
                        displayValue: (value > 0.5 ? "+" : "") + root.fmtNum(Math.round(value), 0)
                        studioPalette: root._pal
                        secondaryColor: root._highlight
                        sansFont: root.sansFont
                        monoFont: root.monoFont
                        onMoved: function(v) { if (catalogSource) catalogSource.gradeHighlights = v }
                    }
                }
            }

            // =================================================================
            // SUB-TAB 2: SURFACES, MATERIALS, BACKDROP & LAYOUT CHROME
            // =================================================================
            Flickable {
                visible: root.activeSection === 2
                Layout.fillWidth: true
                Layout.fillHeight: true
                contentWidth: width
                contentHeight: tab2Col.implicitHeight + 8
                clip: true
                boundsBehavior: Flickable.StopAtBounds

                ColumnLayout {
                    id: tab2Col
                    width: parent.width
                    spacing: 10

                    Text {
                        text: qsTr("SURFACE MATERIAL")
                        font.family: root.monoFont
                        font.pixelSize: 9
                        font.weight: Font.DemiBold
                        font.letterSpacing: 1.0
                        color: root._muted
                    }

                    // 5 Material Presets
                    GridLayout {
                        Layout.fillWidth: true
                        columns: 3
                        columnSpacing: 6
                        rowSpacing: 5

                        Repeater {
                            model: [
                                { id: 0, label: qsTr("Frosted Glass") },
                                { id: 1, label: qsTr("Obsidian Matte") },
                                { id: 2, label: qsTr("OLED Black") },
                                { id: 3, label: qsTr("Brushed Slate") },
                                { id: 4, label: qsTr("Soft Studio") }
                            ]

                            delegate: Rectangle {
                                id: matCard
                                required property var modelData
                                readonly property bool sel: catalogSource && catalogSource.materialPreset === modelData.id
                                Layout.fillWidth: true
                                Layout.preferredHeight: 30
                                radius: Math.max(4, Math.min(10, root._ctrlR))
                                color: sel ? root._accentWashStrong : (mmMa.containsMouse ? root._panelElev : root._panelWell)
                                border.width: 1
                                border.color: sel ? root._accentRim : root._border

                                Text {
                                    anchors.centerIn: parent
                                    width: parent.width - 10
                                    horizontalAlignment: Text.AlignHCenter
                                    text: matCard.modelData.label
                                    font.family: root.sansFont
                                    font.pixelSize: 10
                                    font.weight: matCard.sel ? Font.DemiBold : Font.Medium
                                    color: matCard.sel ? root._fg : root._textSec
                                    elide: Text.ElideRight
                                }

                                MouseArea {
                                    id: mmMa
                                    anchors.fill: parent
                                    hoverEnabled: true
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: if (catalogSource) catalogSource.materialPreset = matCard.modelData.id
                                }
                            }
                        }
                    }

                    // 4 Surface Sliders
                    StudioSlider {
                        Layout.fillWidth: true
                        implicitHeight: 38
                        label: qsTr("Glass Opacity")
                        from: 0.35
                        to: 0.98
                        stepSize: 0.01
                        defaultValue: 0.78
                        showScaleTicks: false
                        value: catalogSource ? catalogSource.glassOpacity : 0.78
                        displayValue: root.fmtNum(Math.round(value * 100), 0) + "%"
                        studioPalette: root._pal
                        sansFont: root.sansFont
                        monoFont: root.monoFont
                        onMoved: function(v) { if (catalogSource) catalogSource.glassOpacity = v }
                    }

                    StudioSlider {
                        Layout.fillWidth: true
                        implicitHeight: 38
                        label: qsTr("Border Strength")
                        from: 0.0
                        to: 2.0
                        stepSize: 0.05
                        defaultValue: 1.0
                        showScaleTicks: false
                        value: catalogSource ? catalogSource.borderStrength : 1.0
                        displayValue: root.fmtNum(Math.round(value * 100), 0) + "%"
                        studioPalette: root._pal
                        sansFont: root.sansFont
                        monoFont: root.monoFont
                        onMoved: function(v) { if (catalogSource) catalogSource.borderStrength = v }
                    }

                    StudioSlider {
                        Layout.fillWidth: true
                        implicitHeight: 38
                        label: qsTr("Corner Roundness")
                        from: -1
                        to: 24
                        stepSize: 1
                        defaultValue: 14
                        showScaleTicks: false
                        value: catalogSource ? catalogSource.cornerRadius : 14
                        displayValue: value < 0 ? qsTr("Auto") : (root.fmtNum(Math.round(value), 0) + " px")
                        studioPalette: root._pal
                        sansFont: root.sansFont
                        monoFont: root.monoFont
                        onMoved: function(v) { if (catalogSource) catalogSource.cornerRadius = Math.round(v) }
                    }

                    StudioSlider {
                        Layout.fillWidth: true
                        implicitHeight: 38
                        label: qsTr("Glow Intensity")
                        from: 0.0
                        to: 1.5
                        stepSize: 0.05
                        defaultValue: 1.0
                        showScaleTicks: false
                        value: catalogSource ? catalogSource.glowIntensity : 1.0
                        displayValue: root.fmtNum(Math.round(value * 100), 0) + "%"
                        studioPalette: root._pal
                        secondaryColor: root._highlight
                        sansFont: root.sansFont
                        monoFont: root.monoFont
                        onMoved: function(v) { if (catalogSource) catalogSource.glowIntensity = v }
                    }

                    Rectangle { Layout.fillWidth: true; height: 1; color: root._grid }

                    // GPU Backdrop & Motion
                    Text {
                        text: qsTr("GPU BACKDROP & MOTION")
                        font.family: root.monoFont
                        font.pixelSize: 9
                        font.weight: Font.DemiBold
                        font.letterSpacing: 1.0
                        color: root._muted
                    }

                    Rectangle {
                        Layout.fillWidth: true
                        Layout.preferredHeight: 28
                        radius: 14
                        color: root._panelWell
                        border.width: 1
                        border.color: root._border

                        RowLayout {
                            anchors.fill: parent
                            anchors.margins: 2
                            spacing: 2

                            Repeater {
                                model: [
                                    { m: 0, label: qsTr("Aurora") },
                                    { m: 1, label: qsTr("Spotlight") },
                                    { m: 2, label: qsTr("Tech Grid") },
                                    { m: 3, label: qsTr("Pure Solid") }
                                ]

                                delegate: Rectangle {
                                    id: bdmPill
                                    required property var modelData
                                    readonly property bool sel: catalogSource && catalogSource.backdropMode === modelData.m
                                    Layout.fillWidth: true
                                    Layout.fillHeight: true
                                    radius: height / 2
                                    color: sel ? root._accentWashStrong : "transparent"
                                    border.width: sel ? 1 : 0
                                    border.color: root._accentRim

                                    Text {
                                        anchors.centerIn: parent
                                        text: bdmPill.modelData.label
                                        font.family: root.sansFont
                                        font.pixelSize: 10
                                        font.weight: bdmPill.sel ? Font.DemiBold : Font.Medium
                                        color: bdmPill.sel ? root._fg : root._textSec
                                    }

                                    MouseArea {
                                        anchors.fill: parent
                                        cursorShape: Qt.PointingHandCursor
                                        onClicked: if (catalogSource) catalogSource.backdropMode = bdmPill.modelData.m
                                    }
                                }
                            }
                        }
                    }

                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 10

                        StudioSlider {
                            Layout.fillWidth: true
                            implicitHeight: 38
                            label: qsTr("Ambient Speed")
                            from: 0.0
                            to: 2.0
                            stepSize: 0.05
                            defaultValue: 1.0
                            showScaleTicks: false
                            value: catalogSource ? catalogSource.ambientSpeed : 1.0
                            displayValue: root.fmtNum(Math.round(value * 100), 0) + "%"
                            studioPalette: root._pal
                            sansFont: root.sansFont
                            monoFont: root.monoFont
                            onMoved: function(v) { if (catalogSource) catalogSource.ambientSpeed = v }
                        }

                        StudioSlider {
                            Layout.fillWidth: true
                            implicitHeight: 38
                            label: qsTr("Backdrop Depth")
                            from: 0.0
                            to: 1.5
                            stepSize: 0.05
                            defaultValue: 1.0
                            showScaleTicks: false
                            value: catalogSource ? catalogSource.backdropIntensity : 1.0
                            displayValue: root.fmtNum(Math.round(value * 100), 0) + "%"
                            studioPalette: root._pal
                            sansFont: root.sansFont
                            monoFont: root.monoFont
                            onMoved: function(v) { if (catalogSource) catalogSource.backdropIntensity = v }
                        }
                    }

                    Rectangle { Layout.fillWidth: true; height: 1; color: root._grid }

                    // Typography & Layout
                    Text {
                        text: qsTr("TYPOGRAPHY, LAYOUT & CHROME")
                        font.family: root.monoFont
                        font.pixelSize: 9
                        font.weight: Font.DemiBold
                        font.letterSpacing: 1.0
                        color: root._muted
                    }

                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 8

                        Text {
                            text: qsTr("UI Density")
                            font.family: root.sansFont
                            font.pixelSize: 11
                            font.weight: Font.Medium
                            color: root._fg
                            Layout.preferredWidth: 96
                        }

                        Rectangle {
                            Layout.fillWidth: true
                            Layout.preferredHeight: 28
                            radius: 14
                            color: root._panelWell
                            border.width: 1
                            border.color: root._border

                            RowLayout {
                                anchors.fill: parent
                                anchors.margins: 2
                                spacing: 2

                                Repeater {
                                    model: [
                                        { d: 0, label: qsTr("Compact") },
                                        { d: 1, label: qsTr("Comfortable") },
                                        { d: 2, label: qsTr("Spacious") }
                                    ]

                                    delegate: Rectangle {
                                        id: denPill
                                        required property var modelData
                                        readonly property bool sel: catalogSource && catalogSource.uiDensity === modelData.d
                                        Layout.fillWidth: true
                                        Layout.fillHeight: true
                                        radius: height / 2
                                        color: sel ? root._accentWashStrong : "transparent"
                                        border.width: sel ? 1 : 0
                                        border.color: root._accentRim

                                        Text {
                                            anchors.centerIn: parent
                                            text: denPill.modelData.label
                                            font.family: root.sansFont
                                            font.pixelSize: 10
                                            font.weight: denPill.sel ? Font.DemiBold : Font.Medium
                                            color: denPill.sel ? root._fg : root._textSec
                                        }

                                        MouseArea {
                                            anchors.fill: parent
                                            cursorShape: Qt.PointingHandCursor
                                            onClicked: if (catalogSource) catalogSource.uiDensity = denPill.modelData.d
                                        }
                                    }
                                }
                            }
                        }
                    }

                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 8

                        Text {
                            text: qsTr("Inspector Side")
                            font.family: root.sansFont
                            font.pixelSize: 11
                            font.weight: Font.Medium
                            color: root._fg
                            Layout.preferredWidth: 96
                        }

                        Rectangle {
                            Layout.fillWidth: true
                            Layout.preferredHeight: 28
                            radius: 14
                            color: root._panelWell
                            border.width: 1
                            border.color: root._border

                            RowLayout {
                                anchors.fill: parent
                                anchors.margins: 2
                                spacing: 2

                                Repeater {
                                    model: [
                                        { p: 1, label: qsTr("Left") },
                                        { p: 0, label: qsTr("Right") }
                                    ]

                                    delegate: Rectangle {
                                        id: posPill
                                        required property var modelData
                                        readonly property bool sel: catalogSource && catalogSource.panelPosition === modelData.p
                                        Layout.fillWidth: true
                                        Layout.fillHeight: true
                                        radius: height / 2
                                        color: sel ? root._accentWashStrong : "transparent"
                                        border.width: sel ? 1 : 0
                                        border.color: root._accentRim

                                        Text {
                                            anchors.centerIn: parent
                                            text: posPill.modelData.label
                                            font.family: root.sansFont
                                            font.pixelSize: 10
                                            font.weight: posPill.sel ? Font.DemiBold : Font.Medium
                                            color: posPill.sel ? root._fg : root._textSec
                                        }

                                        MouseArea {
                                            anchors.fill: parent
                                            cursorShape: Qt.PointingHandCursor
                                            onClicked: if (catalogSource) catalogSource.panelPosition = posPill.modelData.p
                                        }
                                    }
                                }
                            }
                        }
                    }

                    StudioSlider {
                        Layout.fillWidth: true
                        implicitHeight: 38
                        label: qsTr("Font Scale")
                        from: 0.88
                        to: 1.16
                        stepSize: 0.02
                        defaultValue: 1.0
                        showScaleTicks: false
                        value: catalogSource ? catalogSource.fontScale : 1.0
                        displayValue: root.fmtNum(Math.round(value * 100), 0) + "%"
                        studioPalette: root._pal
                        sansFont: root.sansFont
                        monoFont: root.monoFont
                        onMoved: function(v) { if (catalogSource) catalogSource.fontScale = v }
                    }

                    // 5 Modular Chrome Switches
                    GridLayout {
                        Layout.fillWidth: true
                        columns: 2
                        columnSpacing: 6
                        rowSpacing: 6

                        StudioSwitchTile {
                            label: qsTr("FPS Pill")
                            checked: catalogSource ? catalogSource.showFpsPill : true
                            onToggled: function(v) { if (catalogSource) catalogSource.showFpsPill = v }
                        }
                        StudioSwitchTile {
                            label: qsTr("dB Grid Lines")
                            checked: catalogSource ? catalogSource.showGridLines : true
                            onToggled: function(v) { if (catalogSource) catalogSource.showGridLines = v }
                        }
                        StudioSwitchTile {
                            label: qsTr("Meter Readouts")
                            checked: catalogSource ? catalogSource.showMeterReadouts : true
                            onToggled: function(v) { if (catalogSource) catalogSource.showMeterReadouts = v }
                        }
                        StudioSwitchTile {
                            label: qsTr("Compact Header")
                            checked: catalogSource ? catalogSource.compactHeader : false
                            onToggled: function(v) { if (catalogSource) catalogSource.compactHeader = v }
                        }
                        StudioSwitchTile {
                            Layout.columnSpan: 2
                            label: qsTr("30 FPS Eco Mode")
                            checked: catalogSource ? catalogSource.ecoMode : false
                            onToggled: function(v) { if (catalogSource) catalogSource.ecoMode = v }
                        }
                    }
                }
            }

            // =================================================================
            // SUB-TAB 3: 3D & VISUALIZER ENGINE CUSTOMIZATION
            // =================================================================
            Flickable {
                visible: root.activeSection === 3
                Layout.fillWidth: true
                Layout.fillHeight: true
                contentWidth: width
                contentHeight: tab3Col.implicitHeight + 8
                clip: true
                boundsBehavior: Flickable.StopAtBounds

                ColumnLayout {
                    id: tab3Col
                    width: parent.width
                    spacing: 10

                    Text {
                        text: qsTr("VISUALIZER COLOR ENGINE")
                        font.family: root.monoFont
                        font.pixelSize: 9
                        font.weight: Font.DemiBold
                        font.letterSpacing: 1.0
                        color: root._muted
                    }

                    // 6 Visualizer Gradient Modes (3x2 grid)
                    GridLayout {
                        Layout.fillWidth: true
                        columns: 3
                        columnSpacing: 6
                        rowSpacing: 5

                        Repeater {
                            model: [
                                { m: 0, label: qsTr("Follow Theme") },
                                { m: 1, label: qsTr("Custom 3-Stop") },
                                { m: 2, label: qsTr("Thermal Heat") },
                                { m: 3, label: qsTr("Prism Rainbow") },
                                { m: 4, label: qsTr("Cyber Neon") },
                                { m: 5, label: qsTr("Mono OLED") }
                            ]

                            delegate: Rectangle {
                                id: vpCard
                                required property var modelData
                                readonly property bool sel: catalogSource && catalogSource.vizPaletteMode === modelData.m
                                Layout.fillWidth: true
                                Layout.preferredHeight: 30
                                radius: Math.max(4, Math.min(10, root._ctrlR))
                                color: sel ? root._accentWashStrong : (vpMa.containsMouse ? root._panelElev : root._panelWell)
                                border.width: 1
                                border.color: sel ? root._accentRim : root._border

                                Text {
                                    anchors.centerIn: parent
                                    width: parent.width - 10
                                    horizontalAlignment: Text.AlignHCenter
                                    text: vpCard.modelData.label
                                    font.family: root.sansFont
                                    font.pixelSize: 10
                                    font.weight: vpCard.sel ? Font.DemiBold : Font.Medium
                                    color: vpCard.sel ? root._fg : root._textSec
                                    elide: Text.ElideRight
                                }

                                MouseArea {
                                    id: vpMa
                                    anchors.fill: parent
                                    hoverEnabled: true
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: if (catalogSource) catalogSource.vizPaletteMode = vpCard.modelData.m
                                }
                            }
                        }
                    }

                    // Live 3-Stop Visualizer Gradient Preview Bar
                    Rectangle {
                        Layout.fillWidth: true
                        Layout.preferredHeight: 14
                        radius: 7
                        border.width: 1
                        border.color: root._border
                        gradient: Gradient {
                            orientation: Gradient.Horizontal
                            GradientStop { position: 0.0; color: root._pal ? root._pal.vizLow : root._primary }
                            GradientStop { position: 0.5; color: root._pal ? root._pal.vizMid : root._secondary }
                            GradientStop { position: 1.0; color: root._pal ? root._pal.vizHigh : root._highlight }
                        }
                    }

                    // 3 Interactive Color Stop Swatches (Low / Mid / High)
                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 6

                        Repeater {
                            model: [
                                { id: "low", label: qsTr("Low Stop") },
                                { id: "mid", label: qsTr("Mid Stop") },
                                { id: "high", label: qsTr("High Stop") }
                            ]

                            delegate: Rectangle {
                                id: vStopBtn
                                required property var modelData
                                readonly property bool sel: root.editingVizStop === modelData.id
                                readonly property color stopC: root.activeVizStopColor(modelData.id)

                                Layout.fillWidth: true
                                Layout.preferredHeight: 32
                                radius: Math.max(4, Math.min(10, root._ctrlR))
                                color: sel ? root._panelElev : root._panelWell
                                border.width: 1
                                border.color: sel ? root._accentRim : root._border

                                RowLayout {
                                    anchors.fill: parent
                                    anchors.leftMargin: 8
                                    anchors.rightMargin: 8
                                    spacing: 6

                                    Rectangle {
                                        Layout.preferredWidth: 16
                                        Layout.preferredHeight: 16
                                        radius: 8
                                        color: vStopBtn.stopC
                                        border.width: 1
                                        border.color: Qt.rgba(1, 1, 1, 0.35)
                                    }

                                    Text {
                                        Layout.fillWidth: true
                                        text: vStopBtn.modelData.label
                                        font.family: root.sansFont
                                        font.pixelSize: 10
                                        font.weight: vStopBtn.sel ? Font.DemiBold : Font.Medium
                                        color: vStopBtn.sel ? root._fg : root._textSec
                                        elide: Text.ElideRight
                                    }
                                }

                                MouseArea {
                                    anchors.fill: parent
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: root.editingVizStop = (root.editingVizStop === vStopBtn.modelData.id) ? "" : vStopBtn.modelData.id
                                }
                            }
                        }
                    }

                    // Expandable inline Color Picker for Low/Mid/High visualizer stop
                    Rectangle {
                        visible: root.editingVizStop.length > 0
                        Layout.fillWidth: true
                        implicitHeight: vizStopPicker.implicitHeight + 16
                        radius: Math.max(4, root._ctrlR)
                        color: root._panelWell
                        border.width: 1
                        border.color: root._accentRim

                        StudioColorPicker {
                            id: vizStopPicker
                            anchors.left: parent.left
                            anchors.right: parent.right
                            anchors.top: parent.top
                            anchors.margins: 8
                            compact: true
                            colorValue: root.activeVizStopColor(root.editingVizStop)
                            fgColor: root._fg
                            mutedColor: root._muted
                            panelColor: root._surface
                            borderColor: root._border
                            accentColor: root._primary
                            cornerRadius: root._ctrlR
                            sansFont: root.sansFont
                            monoFont: root.monoFont
                            onColorEdited: function(hex) {
                                if (!catalogSource) return
                                if (root.editingVizStop === "low") catalogSource.vizLowColor = hex
                                else if (root.editingVizStop === "mid") catalogSource.vizMidColor = hex
                                else if (root.editingVizStop === "high") catalogSource.vizHighColor = hex
                            }
                        }
                    }

                    Rectangle { Layout.fillWidth: true; height: 1; color: root._grid }

                    Text {
                        text: qsTr("3D ENGINE & SPECTRUM TUNING")
                        font.family: root.monoFont
                        font.pixelSize: 9
                        font.weight: Font.DemiBold
                        font.letterSpacing: 1.0
                        color: root._muted
                    }

                    // 3D Mesh Style Selector (Lit Solid | Holo Wireframe | Solid + Grid)
                    Rectangle {
                        Layout.fillWidth: true
                        Layout.preferredHeight: 30
                        radius: 15
                        color: root._panelWell
                        border.width: 1
                        border.color: root._border

                        RowLayout {
                            anchors.fill: parent
                            anchors.margins: 2
                            spacing: 2

                            Repeater {
                                model: [
                                    { s: 0, label: qsTr("Lit Solid") },
                                    { s: 1, label: qsTr("Holo Wireframe") },
                                    { s: 2, label: qsTr("Solid + Grid") }
                                ]

                                delegate: Rectangle {
                                    id: meshPill
                                    required property var modelData
                                    readonly property bool sel: catalogSource && catalogSource.viz3dStyle === modelData.s
                                    Layout.fillWidth: true
                                    Layout.fillHeight: true
                                    radius: height / 2
                                    color: sel ? root._accentWashStrong : "transparent"
                                    border.width: sel ? 1 : 0
                                    border.color: root._accentRim

                                    Text {
                                        anchors.centerIn: parent
                                        text: meshPill.modelData.label
                                        font.family: root.sansFont
                                        font.pixelSize: 10
                                        font.weight: meshPill.sel ? Font.DemiBold : Font.Medium
                                        color: meshPill.sel ? root._fg : root._textSec
                                    }

                                    MouseArea {
                                        anchors.fill: parent
                                        cursorShape: Qt.PointingHandCursor
                                        onClicked: if (catalogSource) catalogSource.viz3dStyle = meshPill.modelData.s
                                    }
                                }
                            }
                        }
                    }

                    StudioSwitchTile {
                        label: qsTr("3D Auto-Orbit Camera")
                        checked: catalogSource ? catalogSource.viz3dAutoOrbit : true
                        onToggled: function(v) { if (catalogSource) catalogSource.viz3dAutoOrbit = v }
                    }

                    StudioSlider {
                        Layout.fillWidth: true
                        implicitHeight: 38
                        label: qsTr("Audio Sensitivity")
                        from: 0.5
                        to: 2.0
                        stepSize: 0.05
                        defaultValue: 1.0
                        showScaleTicks: false
                        value: catalogSource ? catalogSource.vizSensitivity : 1.0
                        displayValue: root.fmtNum(Math.round(value * 100), 0) + "%"
                        studioPalette: root._pal
                        sansFont: root.sansFont
                        monoFont: root.monoFont
                        onMoved: function(v) { if (catalogSource) catalogSource.vizSensitivity = v }
                    }

                    StudioSlider {
                        Layout.fillWidth: true
                        implicitHeight: 38
                        label: qsTr("3D Bloom")
                        from: 0.0
                        to: 1.5
                        stepSize: 0.05
                        defaultValue: 1.0
                        showScaleTicks: false
                        value: catalogSource ? catalogSource.viz3dBloom : 1.0
                        displayValue: root.fmtNum(Math.round(value * 100), 0) + "%"
                        studioPalette: root._pal
                        secondaryColor: root._highlight
                        sansFont: root.sansFont
                        monoFont: root.monoFont
                        onMoved: function(v) { if (catalogSource) catalogSource.viz3dBloom = v }
                    }

                    StudioSlider {
                        Layout.fillWidth: true
                        implicitHeight: 38
                        label: qsTr("Camera Elevation")
                        from: 10
                        to: 65
                        stepSize: 1
                        defaultValue: 28
                        showScaleTicks: false
                        value: catalogSource ? catalogSource.viz3dElevation : 28
                        displayValue: root.fmtNum(Math.round(value), 0) + "°"
                        studioPalette: root._pal
                        sansFont: root.sansFont
                        monoFont: root.monoFont
                        onMoved: function(v) { if (catalogSource) catalogSource.viz3dElevation = v }
                    }

                    StudioSlider {
                        Layout.fillWidth: true
                        implicitHeight: 38
                        label: qsTr("OLED Bar Density")
                        from: 24
                        to: 64
                        stepSize: 4
                        defaultValue: 48
                        showScaleTicks: false
                        value: catalogSource ? catalogSource.vizBarDensity : 48
                        displayValue: root.fmtNum(Math.round(value), 0) + " " + qsTr("bands")
                        studioPalette: root._pal
                        sansFont: root.sansFont
                        monoFont: root.monoFont
                        onMoved: function(v) { if (catalogSource) catalogSource.vizBarDensity = Math.round(v) }
                    }
                }
            }

            // =================================================================
            // SUB-TAB 4: BLUEPRINTS & JSON IMPORT / EXPORT
            // =================================================================
            Flickable {
                visible: root.activeSection === 4
                Layout.fillWidth: true
                Layout.fillHeight: true
                contentWidth: width
                contentHeight: tab4Col.implicitHeight + 8
                clip: true
                boundsBehavior: Flickable.StopAtBounds

                ColumnLayout {
                    id: tab4Col
                    width: parent.width
                    spacing: 10

                    Text {
                        text: qsTr("SAVE APPEARANCE BLUEPRINT")
                        font.family: root.monoFont
                        font.pixelSize: 9
                        font.weight: Font.DemiBold
                        font.letterSpacing: 1.0
                        color: root._muted
                    }

                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 8

                        TextField {
                            id: blueprintNameField
                            Layout.fillWidth: true
                            Layout.preferredHeight: 38
                            leftPadding: 12
                            rightPadding: 12
                            placeholderText: qsTr("Blueprint name")
                            font.family: root.sansFont
                            font.pixelSize: 12
                            color: root._fg
                            placeholderTextColor: root._muted
                            Material.theme: root._isDark ? Material.Dark : Material.Light
                            Material.accent: root._primary

                            background: Rectangle {
                                radius: Math.max(4, root._ctrlR)
                                color: root._panelWell
                                border.width: 1
                                border.color: blueprintNameField.activeFocus ? root._accentRim : root._border
                            }

                            onAccepted: {
                                if (catalogSource && text.trim().length > 0) {
                                    catalogSource.saveBlueprint(text.trim())
                                    text = ""
                                }
                            }
                        }

                        StudioStatusPill {
                            Layout.preferredHeight: 36
                            text: qsTr("Save")
                            clickable: blueprintNameField.text.trim().length > 0
                            active: blueprintNameField.text.trim().length > 0
                            solidActive: true
                            glowActive: true
                            studioPalette: root._pal
                            horizontalPadding: 14
                            verticalPadding: 6
                            opacity: clickable ? 1.0 : 0.45
                            onClicked: {
                                if (catalogSource && blueprintNameField.text.trim().length > 0) {
                                    catalogSource.saveBlueprint(blueprintNameField.text.trim())
                                    blueprintNameField.text = ""
                                }
                            }
                        }
                    }

                    // Saved Blueprints Cards
                    ColumnLayout {
                        Layout.fillWidth: true
                        spacing: 6
                        visible: root._blueprints.length > 0

                        Repeater {
                            model: root._blueprints

                            delegate: Rectangle {
                                id: bpCard
                                required property var modelData
                                Layout.fillWidth: true
                                Layout.preferredHeight: 54
                                radius: Math.max(4, root._ctrlR)
                                color: bpMa.containsMouse ? root._panelElev : root._panelWell
                                border.width: 1
                                border.color: bpMa.containsMouse ? root._accentRim : root._border

                                RowLayout {
                                    anchors.fill: parent
                                    anchors.leftMargin: 12
                                    anchors.rightMargin: 10
                                    spacing: 8

                                    ColumnLayout {
                                        Layout.fillWidth: true
                                        spacing: 4

                                        Text {
                                            text: String(bpCard.modelData.name || "")
                                            font.family: root.sansFont
                                            font.pixelSize: 12
                                            font.weight: Font.DemiBold
                                            color: root._fg
                                            elide: Text.ElideRight
                                            Layout.fillWidth: true
                                        }

                                        // 5-swatch preview strip
                                        Row {
                                            spacing: 4
                                            Repeater {
                                                model: bpCard.modelData.swatches ? bpCard.modelData.swatches : []
                                                delegate: Rectangle {
                                                    required property var modelData
                                                    width: 14
                                                    height: 8
                                                    radius: 4
                                                    color: Qt.color(String(modelData))
                                                    border.width: 1
                                                    border.color: Qt.rgba(1, 1, 1, 0.25)
                                                }
                                            }
                                        }
                                    }

                                    StudioStatusPill {
                                        text: qsTr("Apply")
                                        clickable: true
                                        active: true
                                        fontSize: 10
                                        horizontalPadding: 10
                                        verticalPadding: 4
                                        studioPalette: root._pal
                                        onClicked: if (catalogSource) catalogSource.loadBlueprint(String(bpCard.modelData.id))
                                    }

                                    StudioStatusPill {
                                        text: qsTr("Clone")
                                        clickable: true
                                        fontSize: 10
                                        horizontalPadding: 9
                                        verticalPadding: 4
                                        studioPalette: root._pal
                                        onClicked: if (catalogSource) catalogSource.duplicateBlueprint(String(bpCard.modelData.id))
                                    }

                                    Rectangle {
                                        width: 24; height: 24; radius: 12
                                        color: bpDelMa.containsMouse ? Qt.rgba(root._danger.r, root._danger.g, root._danger.b, 0.22) : "transparent"
                                        Text {
                                            anchors.centerIn: parent
                                            text: "×"
                                            font.family: root.sansFont
                                            font.pixelSize: 14
                                            color: bpDelMa.containsMouse ? root._danger : root._muted
                                        }
                                        MouseArea {
                                            id: bpDelMa
                                            anchors.fill: parent
                                            hoverEnabled: true
                                            cursorShape: Qt.PointingHandCursor
                                            onClicked: if (catalogSource) catalogSource.deleteBlueprint(String(bpCard.modelData.id))
                                        }
                                    }
                                }

                                MouseArea {
                                    id: bpMa
                                    anchors.fill: parent
                                    z: -1
                                    hoverEnabled: true
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: if (catalogSource) catalogSource.loadBlueprint(String(bpCard.modelData.id))
                                }
                            }
                        }
                    }

                    Rectangle {
                        visible: root._blueprints.length === 0
                        Layout.fillWidth: true
                        implicitHeight: 54
                        radius: Math.max(4, root._ctrlR)
                        color: root._panelWell
                        border.width: 1
                        border.color: root._border

                        Text {
                            anchors.centerIn: parent
                            width: parent.width - 24
                            horizontalAlignment: Text.AlignHCenter
                            wrapMode: Text.WordWrap
                            text: qsTr("No blueprints saved yet. Craft your studio look and save a snapshot above.")
                            font.family: root.sansFont
                            font.pixelSize: 11
                            color: root._textSec
                        }
                    }

                    Rectangle { Layout.fillWidth: true; height: 1; color: root._grid }

                    // Portable JSON Export / Import
                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 8

                        Text {
                            text: qsTr("PORTABLE STYLE JSON")
                            font.family: root.monoFont
                            font.pixelSize: 9
                            font.weight: Font.DemiBold
                            font.letterSpacing: 1.0
                            color: root._muted
                            Layout.fillWidth: true
                        }

                        StudioStatusPill {
                            text: root.jsonCopied ? qsTr("Copied JSON") : qsTr("Export JSON")
                            clickable: true
                            active: root.jsonCopied
                            fontSize: 10
                            horizontalPadding: 11
                            verticalPadding: 4
                            studioPalette: root._pal
                            primaryColor: root.jsonCopied ? root._ok : root._primary
                            onClicked: {
                                if (!catalogSource) return
                                clipboardBridge.text = catalogSource.exportStyleJson()
                                clipboardBridge.selectAll()
                                clipboardBridge.copy()
                                root.jsonCopied = true
                                copiedTimer.restart()
                            }
                        }
                    }

                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 8

                        TextField {
                            id: jsonImportField
                            Layout.fillWidth: true
                            Layout.preferredHeight: 38
                            leftPadding: 12
                            rightPadding: 12
                            placeholderText: qsTr("Paste style JSON to import...")
                            font.family: root.monoFont
                            font.pixelSize: 10
                            color: root._fg
                            placeholderTextColor: root._muted
                            Material.theme: root._isDark ? Material.Dark : Material.Light
                            Material.accent: root._primary

                            background: Rectangle {
                                radius: Math.max(4, root._ctrlR)
                                color: root._panelWell
                                border.width: 1
                                border.color: jsonImportField.activeFocus ? root._accentRim : root._border
                            }
                        }

                        StudioStatusPill {
                            Layout.preferredHeight: 36
                            text: root.jsonImportStatus === "ok"
                                  ? qsTr("Imported")
                                  : (root.jsonImportStatus === "err" ? qsTr("Invalid JSON") : qsTr("Import"))
                            clickable: jsonImportField.text.trim().length > 0
                            active: root.jsonImportStatus.length > 0 || jsonImportField.text.trim().length > 0
                            fontSize: 10
                            horizontalPadding: 12
                            verticalPadding: 6
                            studioPalette: root._pal
                            primaryColor: root.jsonImportStatus === "ok"
                                          ? root._ok
                                          : (root.jsonImportStatus === "err" ? root._danger : root._secondary)
                            opacity: clickable || root.jsonImportStatus.length > 0 ? 1.0 : 0.45
                            onClicked: {
                                if (!catalogSource || jsonImportField.text.trim().length === 0) return
                                var ok = catalogSource.importStyleJson(jsonImportField.text.trim())
                                root.jsonImportStatus = ok ? "ok" : "err"
                                if (ok) jsonImportField.text = ""
                                importStatusTimer.restart()
                            }
                        }
                    }
                }
            }
        }
    }
}
