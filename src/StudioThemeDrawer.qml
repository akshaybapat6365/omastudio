import QtQuick
import QtQuick.Layouts

// Quick-Access `Style` tab mounted inside the Right Mastering Console.
// Provides instant curated palette picks, quick visualizer gradient & material toggles,
// live glass/glow/roundness sliders, and a prominent hero launcher for the full
// 5-tab In-App Appearance Studio (hotkey `,` or `A`). Zero Canvas, zero external wallpaper scraping.
Item {
    id: root

    property var studioPalette: null
    property var catalogSource: (typeof themeCatalog !== "undefined" && themeCatalog) ? themeCatalog : null
    property string sansFont: "Inter"
    property string monoFont: "JetBrainsMono Nerd Font"
    property bool qaStaticRender: false
    property string languageKey: (typeof translator !== "undefined" && translator) ? translator.language : "en"

    // Filter state: "studio" | "classic" | "dark" | "light"
    property string activeFilter: "studio"

    signal openStudioRequested(int sectionIndex)

    readonly property var _pal: studioPalette
    readonly property color _fg: _pal ? _pal.fg : "#F0F6FF"
    readonly property color _textSecondary: _pal ? _pal.textSecondary : "#B8C7E6"
    readonly property color _muted: _pal ? _pal.muted : "#8496BD"
    readonly property color _primary: _pal ? _pal.primary : "#38BDF8"
    readonly property color _secondary: _pal ? _pal.secondary : "#A78BFA"
    readonly property color _highlight: _pal ? _pal.highlight : "#5EEAD4"
    readonly property color _primaryFg: _pal ? _pal.primaryFg : "#04101D"
    readonly property color _panelElevated: _pal ? _pal.panelElevated : Qt.rgba(0.118, 0.168, 0.305, 0.82)
    readonly property color _panelWell: _pal ? _pal.panelWell : Qt.rgba(0.024, 0.039, 0.086, 0.82)
    readonly property color _borderSubtle: _pal ? _pal.borderSubtle : Qt.rgba(0.35, 0.42, 0.62, 0.36)
    readonly property color _accentWash: _pal ? _pal.accentWash : Qt.rgba(0.22, 0.74, 0.97, 0.14)
    readonly property color _accentWashStrong: _pal ? _pal.accentWashStrong : Qt.rgba(0.22, 0.74, 0.97, 0.24)
    readonly property color _accentRim: _pal ? _pal.accentRim : Qt.rgba(0.22, 0.74, 0.97, 0.55)
    readonly property color _grid: _pal ? _pal.grid : Qt.rgba(1.0, 1.0, 1.0, 0.075)
    readonly property int _ctrlRadius: _pal ? _pal.controlRadius : 12

    readonly property var _allThemes: (catalogSource && catalogSource.themes) ? catalogSource.themes : []
    readonly property string _selectedId: catalogSource ? String(catalogSource.selectedThemeId) : "obsidian-aurora"

    readonly property var filteredThemes: {
        var list = root._allThemes
        var out = []
        var f = root.activeFilter
        for (var i = 0; i < list.length; ++i) {
            var t = list[i]
            if (!t) continue
            if (f === "studio" && t.category !== "studio" && t.category !== "system") continue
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

    function displayThemeName(entry) {
        var _dep = root.languageKey
        if (!entry) return ""
        if (root._pal && typeof root._pal._localizedThemeName === "function")
            return root._pal._localizedThemeName(String(entry.id), String(entry.name || entry.id))
        return String(entry.name || entry.id)
    }

    Flickable {
        id: drawerScroll
        anchors.fill: parent
        contentWidth: width
        contentHeight: drawerCol.implicitHeight + 4
        clip: true
        boundsBehavior: Flickable.StopAtBounds

        ColumnLayout {
            id: drawerCol
            width: drawerScroll.width
            spacing: 9

            // 1. HERO LAUNCHER FOR FULL 5-TAB APPEARANCE STUDIO
            RowLayout {
                Layout.fillWidth: true
                spacing: 6

                StudioStatusPill {
                    Layout.fillWidth: true
                    text: qsTr("Open Appearance Studio")
                    shortcutHint: "A"
                    clickable: true
                    active: true
                    solidActive: true
                    glowActive: true
                    fontSize: 11
                    horizontalPadding: 12
                    verticalPadding: 7
                    studioPalette: root._pal
                    sansFont: root.sansFont
                    monoFont: root.monoFont
                    onClicked: root.openStudioRequested(0)
                }

                StudioStatusPill {
                    text: qsTr("Random")
                    clickable: true
                    fontSize: 10
                    horizontalPadding: 10
                    verticalPadding: 7
                    studioPalette: root._pal
                    primaryColor: root._secondary
                    sansFont: root.sansFont
                    monoFont: root.monoFont
                    onClicked: if (root.catalogSource) root.catalogSource.randomizeHarmony()
                }

                StudioStatusPill {
                    text: qsTr("Reset")
                    clickable: true
                    fontSize: 10
                    horizontalPadding: 9
                    verticalPadding: 7
                    studioPalette: root._pal
                    sansFont: root.sansFont
                    monoFont: root.monoFont
                    onClicked: if (root.catalogSource) root.catalogSource.resetVisualStyle()
                }
            }

            // Quick deep-link shortcuts into Appearance Studio sub-tabs
            RowLayout {
                Layout.fillWidth: true
                spacing: 5

                Repeater {
                    model: [
                        { sec: 1, label: qsTr("Color Grading") },
                        { sec: 2, label: qsTr("Surfaces") },
                        { sec: 3, label: qsTr("3D & Visuals") },
                        { sec: 4, label: qsTr("Blueprints") }
                    ]

                    delegate: Rectangle {
                        id: jumpChip
                        required property var modelData
                        Layout.fillWidth: true
                        Layout.preferredHeight: 24
                        radius: 12
                        color: jcMa.containsMouse ? root._panelElevated : root._panelWell
                        border.width: 1
                        border.color: jcMa.containsMouse ? root._accentRim : root._borderSubtle

                        Text {
                            anchors.centerIn: parent
                            width: parent.width - 8
                            horizontalAlignment: Text.AlignHCenter
                            text: jumpChip.modelData.label
                            font.family: root.sansFont
                            font.pixelSize: 9
                            font.weight: Font.Medium
                            color: jcMa.containsMouse ? root._fg : root._textSecondary
                            elide: Text.ElideRight
                        }

                        MouseArea {
                            id: jcMa
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: root.openStudioRequested(jumpChip.modelData.sec)
                        }
                    }
                }
            }

            Rectangle { Layout.fillWidth: true; height: 1; color: root._grid }

            // 2. BUILT-IN CURATED PALETTES (22 Built-In Themes)
            ColumnLayout {
                Layout.fillWidth: true
                spacing: 6

                RowLayout {
                    Layout.fillWidth: true
                    spacing: 6

                    Text {
                        text: qsTr("PALETTES") + " (" + root._allThemes.length + ")"
                        font.family: root.monoFont
                        font.pixelSize: 9
                        font.weight: Font.DemiBold
                        font.letterSpacing: 0.9
                        color: root._muted
                    }

                    Item { Layout.fillWidth: true }

                    Rectangle {
                        implicitWidth: filterRow.implicitWidth + 6
                        implicitHeight: 24
                        radius: 12
                        color: root._panelWell
                        border.width: 1
                        border.color: root._borderSubtle

                        Row {
                            id: filterRow
                            anchors.centerIn: parent
                            spacing: 2

                            Repeater {
                                model: [
                                    { id: "studio", label: qsTr("Studio") },
                                    { id: "classic", label: qsTr("Classic") },
                                    { id: "dark", label: qsTr("Dark") },
                                    { id: "light", label: qsTr("Light") }
                                ]

                                delegate: Rectangle {
                                    id: chip
                                    required property var modelData
                                    readonly property bool selected: root.activeFilter === modelData.id
                                    implicitWidth: chipText.implicitWidth + 11
                                    height: 18
                                    radius: 9
                                    color: selected ? root._accentWashStrong : "transparent"
                                    border.width: selected ? 1 : 0
                                    border.color: root._accentRim

                                    Text {
                                        id: chipText
                                        anchors.centerIn: parent
                                        text: chip.modelData.label
                                        font.family: root.sansFont
                                        font.pixelSize: 9
                                        font.weight: chip.selected ? Font.DemiBold : Font.Medium
                                        color: chip.selected ? root._fg : root._textSecondary
                                    }

                                    MouseArea {
                                        anchors.fill: parent
                                        cursorShape: Qt.PointingHandCursor
                                        onClicked: root.activeFilter = chip.modelData.id
                                    }
                                }
                            }
                        }
                    }
                }

                Flickable {
                    id: themeTray
                    Layout.fillWidth: true
                    Layout.preferredHeight: Math.min(182, Math.max(36, themeGrid.implicitHeight + 2))
                    contentWidth: width
                    contentHeight: themeGrid.implicitHeight
                    clip: true
                    interactive: contentHeight > height + 2
                    boundsBehavior: Flickable.StopAtBounds

                    GridLayout {
                        id: themeGrid
                        width: themeTray.width
                        columns: 2
                        columnSpacing: 6
                        rowSpacing: 5

                        Repeater {
                            model: root.filteredThemes

                            delegate: Rectangle {
                                id: themeCard
                                required property var modelData
                                readonly property bool selected: String(modelData.id) === root._selectedId
                                readonly property color swatchBg: Qt.color(String(modelData.bg || "#0c0c10"))
                                readonly property color dotPrimary: Qt.color(String(modelData.primary || "#38BDF8"))
                                readonly property color dotSecondary: Qt.color(String(modelData.secondary || "#A78BFA"))
                                readonly property color dotHighlight: Qt.color(String(modelData.highlight || "#5EEAD4"))
                                Layout.fillWidth: true
                                Layout.preferredHeight: 32
                                radius: Math.max(4, Math.min(10, root._ctrlRadius))
                                color: selected ? root._panelElevated : (cardMouse.containsMouse ? root._panelElevated : root._panelWell)
                                border.width: 1
                                border.color: selected ? root._accentRim : root._borderSubtle
                                clip: true

                                Rectangle {
                                    visible: themeCard.selected
                                    anchors.fill: parent
                                    radius: parent.radius
                                    color: root._accentWash
                                }

                                RowLayout {
                                    anchors.fill: parent
                                    anchors.leftMargin: 7
                                    anchors.rightMargin: 7
                                    spacing: 6

                                    Rectangle {
                                        Layout.preferredWidth: 34
                                        Layout.preferredHeight: 16
                                        radius: 8
                                        color: themeCard.swatchBg
                                        border.width: 1
                                        border.color: Qt.rgba(themeCard.dotPrimary.r, themeCard.dotPrimary.g, themeCard.dotPrimary.b, 0.42)

                                        Row {
                                            anchors.centerIn: parent
                                            spacing: 2.5
                                            Rectangle { width: 7; height: 7; radius: 3.5; color: themeCard.dotPrimary }
                                            Rectangle { width: 7; height: 7; radius: 3.5; color: themeCard.dotSecondary }
                                            Rectangle { width: 7; height: 7; radius: 3.5; color: themeCard.dotHighlight }
                                        }
                                    }

                                    Text {
                                        Layout.fillWidth: true
                                        text: root.displayThemeName(themeCard.modelData)
                                        font.family: root.sansFont
                                        font.pixelSize: 10
                                        font.weight: themeCard.selected ? Font.DemiBold : Font.Medium
                                        color: themeCard.selected ? root._fg : root._textSecondary
                                        elide: Text.ElideRight
                                    }

                                    Rectangle {
                                        visible: themeCard.selected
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
                                    id: cardMouse
                                    anchors.fill: parent
                                    hoverEnabled: true
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: if (root.catalogSource) root.catalogSource.selectTheme(String(themeCard.modelData.id))
                                }
                            }
                        }
                    }
                }
            }

            Rectangle { Layout.fillWidth: true; height: 1; color: root._grid }

            // 3. QUICK BACKDROP & VISUALIZER MODE PILLS
            RowLayout {
                Layout.fillWidth: true
                spacing: 8

                Text {
                    text: qsTr("Backdrop")
                    font.family: root.sansFont
                    font.pixelSize: 10
                    font.weight: Font.Medium
                    color: root._textSecondary
                    Layout.preferredWidth: 66
                    elide: Text.ElideRight
                }

                Rectangle {
                    Layout.fillWidth: true
                    Layout.preferredHeight: 26
                    radius: 13
                    color: root._panelWell
                    border.width: 1
                    border.color: root._borderSubtle

                    RowLayout {
                        anchors.fill: parent
                        anchors.margins: 2
                        spacing: 2

                        Repeater {
                            model: [
                                { m: 0, label: qsTr("Aurora") },
                                { m: 1, label: qsTr("Spotlight") },
                                { m: 2, label: qsTr("Grid") },
                                { m: 3, label: qsTr("Solid") }
                            ]

                            delegate: Rectangle {
                                id: bdP
                                required property var modelData
                                readonly property bool sel: root.catalogSource && root.catalogSource.backdropMode === modelData.m
                                Layout.fillWidth: true
                                Layout.fillHeight: true
                                radius: height / 2
                                color: sel ? root._accentWashStrong : "transparent"
                                border.width: sel ? 1 : 0
                                border.color: root._accentRim

                                Text {
                                    anchors.centerIn: parent
                                    text: bdP.modelData.label
                                    font.family: root.sansFont
                                    font.pixelSize: 9
                                    font.weight: bdP.sel ? Font.DemiBold : Font.Medium
                                    color: bdP.sel ? root._fg : root._textSecondary
                                }

                                MouseArea {
                                    anchors.fill: parent
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: if (root.catalogSource) root.catalogSource.backdropMode = bdP.modelData.m
                                }
                            }
                        }
                    }
                }
            }

            // 4. QUICK FINE-TUNE SLIDERS
            StudioSlider {
                Layout.fillWidth: true
                implicitHeight: 36
                label: qsTr("Hue Shift")
                from: -180
                to: 180
                stepSize: 1
                defaultValue: 0
                rainbowTrack: true
                showScaleTicks: false
                value: root.catalogSource ? root.catalogSource.gradeHueShift : 0
                displayValue: (value > 0.5 ? "+" : "") + root.fmtNum(Math.round(value), 0) + "°"
                studioPalette: root._pal
                sansFont: root.sansFont
                monoFont: root.monoFont
                onMoved: function(v) { if (root.catalogSource) root.catalogSource.gradeHueShift = v }
            }

            StudioSlider {
                Layout.fillWidth: true
                implicitHeight: 36
                label: qsTr("Glass Opacity")
                from: 0.35
                to: 0.98
                stepSize: 0.01
                defaultValue: 0.78
                showScaleTicks: false
                value: root.catalogSource ? root.catalogSource.glassOpacity : 0.78
                displayValue: root.fmtNum(Math.round(value * 100), 0) + "%"
                studioPalette: root._pal
                sansFont: root.sansFont
                monoFont: root.monoFont
                onMoved: function(v) { if (root.catalogSource) root.catalogSource.glassOpacity = v }
            }

            StudioSlider {
                Layout.fillWidth: true
                implicitHeight: 36
                label: qsTr("Corner Roundness")
                from: -1
                to: 24
                stepSize: 1
                defaultValue: 14
                showScaleTicks: false
                value: root.catalogSource ? root.catalogSource.cornerRadius : 14
                displayValue: value < 0 ? qsTr("Auto") : (root.fmtNum(Math.round(value), 0) + " px")
                studioPalette: root._pal
                sansFont: root.sansFont
                monoFont: root.monoFont
                onMoved: function(v) { if (root.catalogSource) root.catalogSource.cornerRadius = Math.round(v) }
            }

            StudioSlider {
                Layout.fillWidth: true
                implicitHeight: 36
                label: qsTr("Glow Intensity")
                from: 0.0
                to: 1.5
                stepSize: 0.05
                defaultValue: 1.0
                showScaleTicks: false
                value: root.catalogSource ? root.catalogSource.glowIntensity : 1.0
                displayValue: root.fmtNum(Math.round(value * 100), 0) + "%"
                studioPalette: root._pal
                secondaryColor: root._highlight
                sansFont: root.sansFont
                monoFont: root.monoFont
                onMoved: function(v) { if (root.catalogSource) root.catalogSource.glowIntensity = v }
            }
        }
    }
}
