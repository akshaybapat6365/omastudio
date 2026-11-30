import QtQuick
import QtQuick.Layouts

// Pure-GPU HSV Color Picker (ZERO Canvas!) for Studio Audio Appearance Studio.
// Features a 2D Saturation/Value gradient pad, full-spectrum Hue bar, live hex input,
// and curated studio quick-swatches with zero per-frame allocations.
Item {
    id: root

    // Public API
    property color colorValue: "#38BDF8"
    property color fgColor: "#F0F6FF"
    property color mutedColor: "#8496BD"
    property color panelColor: Qt.rgba(0.05, 0.07, 0.12, 0.88)
    property color borderColor: Qt.rgba(1.0, 1.0, 1.0, 0.16)
    property color accentColor: "#38BDF8"
    property int cornerRadius: 10
    property string sansFont: "Inter"
    property string monoFont: "JetBrainsMono Nerd Font"
    property bool compact: false

    signal colorEdited(string hexColor)

    // Internal HSV state (h in 0..360, s in 0..1, v in 0..1)
    property real hue: 200.0
    property real sat: 0.77
    property real val: 0.97
    property bool _internalUpdate: false

    implicitWidth: 260
    implicitHeight: pickerCol.implicitHeight

    function _clamp(x, lo, hi) {
        return Math.max(lo, Math.min(hi, x))
    }

    function _hsvToColor(h, s, v) {
        var hh = ((h % 360.0) + 360.0) % 360.0
        var c = v * s
        var x = c * (1.0 - Math.abs(((hh / 60.0) % 2.0) - 1.0))
        var m = v - c
        var r = 0, g = 0, b = 0
        if (hh < 60) { r = c; g = x; b = 0 }
        else if (hh < 120) { r = x; g = c; b = 0 }
        else if (hh < 180) { r = 0; g = c; b = x }
        else if (hh < 240) { r = 0; g = x; b = c }
        else if (hh < 300) { r = x; g = 0; b = c }
        else { r = c; g = 0; b = x }
        return Qt.rgba(_clamp(r + m, 0.0, 1.0), _clamp(g + m, 0.0, 1.0), _clamp(b + m, 0.0, 1.0), 1.0)
    }

    function _colorToHex(c) {
        function ch(v) {
            var n = Math.round(_clamp(v, 0.0, 1.0) * 255.0)
            var s = n.toString(16).toUpperCase()
            return s.length < 2 ? ("0" + s) : s
        }
        return "#" + ch(c.r) + ch(c.g) + ch(c.b)
    }

    function _syncFromColor(c) {
        if (_internalUpdate)
            return
        var r = c.r
        var g = c.g
        var b = c.b
        var mx = Math.max(r, g, b)
        var mn = Math.min(r, g, b)
        var d = mx - mn
        var v = mx
        var s = mx > 1e-5 ? (d / mx) : 0.0
        var h = root.hue
        if (d > 1e-5) {
            if (mx === r)
                h = 60.0 * (((g - b) / d) % 6.0)
            else if (mx === g)
                h = 60.0 * (((b - r) / d) + 2.0)
            else
                h = 60.0 * (((r - g) / d) + 4.0)
            if (h < 0.0)
                h += 360.0
        }
        root.hue = _clamp(h, 0.0, 360.0)
        root.sat = _clamp(s, 0.0, 1.0)
        root.val = _clamp(v, 0.0, 1.0)
        if (!hexInput.activeFocus)
            hexInput.text = _colorToHex(c)
    }

    function _emitCurrentHsv() {
        _internalUpdate = true
        var c = _hsvToColor(hue, sat, val)
        var hex = _colorToHex(c)
        root.colorValue = c
        if (!hexInput.activeFocus)
            hexInput.text = hex
        _internalUpdate = false
        root.colorEdited(hex)
    }

    onColorValueChanged: _syncFromColor(colorValue)
    Component.onCompleted: _syncFromColor(colorValue)

    readonly property color pureHueColor: _hsvToColor(hue, 1.0, 1.0)

    ColumnLayout {
        id: pickerCol
        width: root.width
        spacing: root.compact ? 6 : 8

        // 1. Pure-GPU 2D Saturation / Value Pad (Zero Canvas!)
        Item {
            id: svPad
            Layout.fillWidth: true
            Layout.preferredHeight: root.compact ? 86 : 112

            Rectangle {
                anchors.fill: parent
                radius: Math.max(4, Math.min(10, root.cornerRadius - 2))
                color: root.pureHueColor
                clip: true
                border.width: 1
                border.color: root.borderColor

                // Horizontal White -> Transparent saturation wash
                Rectangle {
                    anchors.fill: parent
                    anchors.margins: 1
                    radius: Math.max(0, parent.radius - 1)
                    gradient: Gradient {
                        orientation: Gradient.Horizontal
                        GradientStop { position: 0.0; color: "#FFFFFFFF" }
                        GradientStop { position: 1.0; color: "#00FFFFFF" }
                    }
                }

                // Vertical Transparent -> Black value wash
                Rectangle {
                    anchors.fill: parent
                    anchors.margins: 1
                    radius: Math.max(0, parent.radius - 1)
                    gradient: Gradient {
                        orientation: Gradient.Vertical
                        GradientStop { position: 0.0; color: "#00000000" }
                        GradientStop { position: 1.0; color: "#FF000000" }
                    }
                }

                // Crisp circular tactile crosshair handle
                Rectangle {
                    width: 14
                    height: 14
                    radius: 7
                    x: Math.round(root.sat * parent.width - width * 0.5)
                    y: Math.round((1.0 - root.val) * parent.height - height * 0.5)
                    color: root.colorValue
                    border.width: 2
                    border.color: "#FFFFFF"

                    Rectangle {
                        anchors.fill: parent
                        anchors.margins: -1
                        radius: 8
                        color: "transparent"
                        border.width: 1
                        border.color: Qt.rgba(0, 0, 0, 0.55)
                    }
                }
            }

            MouseArea {
                anchors.fill: parent
                preventStealing: true
                cursorShape: Qt.CrossCursor

                function updateSv(mx, my) {
                    root.sat = root._clamp(mx / Math.max(1, width), 0.0, 1.0)
                    root.val = root._clamp(1.0 - (my / Math.max(1, height)), 0.0, 1.0)
                    root._emitCurrentHsv()
                }
                onPressed: function(mouse) { updateSv(mouse.x, mouse.y) }
                onPositionChanged: function(mouse) { if (pressed) updateSv(mouse.x, mouse.y) }
            }
        }

        // 2. Full-Spectrum Rainbow Hue Bar (0..360°)
        Item {
            id: hueBar
            Layout.fillWidth: true
            Layout.preferredHeight: 16

            Rectangle {
                id: hueTrack
                anchors.verticalCenter: parent.verticalCenter
                anchors.left: parent.left
                anchors.right: parent.right
                height: 10
                radius: 5
                border.width: 1
                border.color: root.borderColor
                gradient: Gradient {
                    orientation: Gradient.Horizontal
                    GradientStop { position: 0.000; color: "#FF0000" }
                    GradientStop { position: 0.167; color: "#FFFF00" }
                    GradientStop { position: 0.333; color: "#00FF00" }
                    GradientStop { position: 0.500; color: "#00FFFF" }
                    GradientStop { position: 0.667; color: "#0000FF" }
                    GradientStop { position: 0.833; color: "#FF00FF" }
                    GradientStop { position: 1.000; color: "#FF0000" }
                }
            }

            Rectangle {
                width: 14
                height: 14
                radius: 7
                anchors.verticalCenter: hueTrack.verticalCenter
                x: Math.round(root._clamp(root.hue / 360.0, 0.0, 1.0) * Math.max(1, hueTrack.width - width))
                color: root.pureHueColor
                border.width: 2
                border.color: "#FFFFFF"
            }

            MouseArea {
                anchors.fill: parent
                preventStealing: true
                cursorShape: Qt.PointingHandCursor

                function updateHue(mx) {
                    root.hue = root._clamp((mx / Math.max(1, width)) * 360.0, 0.0, 359.5)
                    root._emitCurrentHsv()
                }
                onPressed: function(mouse) { updateHue(mouse.x) }
                onPositionChanged: function(mouse) { if (pressed) updateHue(mouse.x) }
            }
        }

        // 3. Live Color Preview Chip + Editable Hex Field + Swatches
        RowLayout {
            Layout.fillWidth: true
            spacing: 8

            Rectangle {
                Layout.preferredWidth: 26
                Layout.preferredHeight: 24
                radius: 6
                color: root.colorValue
                border.width: 1
                border.color: root.borderColor
            }

            Rectangle {
                Layout.preferredWidth: 92
                Layout.preferredHeight: 24
                radius: 6
                color: root.panelColor
                border.width: 1
                border.color: hexInput.activeFocus ? root.accentColor : root.borderColor

                TextInput {
                    id: hexInput
                    anchors.fill: parent
                    anchors.leftMargin: 8
                    anchors.rightMargin: 6
                    verticalAlignment: TextInput.AlignVCenter
                    font.family: root.monoFont
                    font.pixelSize: 11
                    font.weight: Font.DemiBold
                    color: root.fgColor
                    selectByMouse: true
                    maximumLength: 7
                    text: root._colorToHex(root.colorValue)

                    onEditingFinished: {
                        var raw = text.trim()
                        if (raw.length === 6 && raw[0] !== "#")
                            raw = "#" + raw
                        if (/^#[0-9A-Fa-f]{6}$/.test(raw)) {
                            var normalized = raw.toUpperCase()
                            text = normalized
                            root._syncFromColor(Qt.color(normalized))
                            root.colorValue = Qt.color(normalized)
                            root.colorEdited(normalized)
                        } else {
                            text = root._colorToHex(root.colorValue)
                        }
                    }
                }
            }

            // Quick studio swatch row
            RowLayout {
                Layout.fillWidth: true
                spacing: 4

                Repeater {
                    model: ["#38BDF8", "#A78BFA", "#10B981", "#F59E0B", "#F43F5E", "#E879F9", "#2DD4BF", "#F8FAFC"]

                    delegate: Rectangle {
                        required property string modelData
                        Layout.preferredWidth: 16
                        Layout.preferredHeight: 16
                        radius: 8
                        color: modelData
                        border.width: root._colorToHex(root.colorValue) === modelData ? 2 : 1
                        border.color: root._colorToHex(root.colorValue) === modelData
                                      ? root.fgColor
                                      : Qt.rgba(1, 1, 1, 0.25)

                        MouseArea {
                            anchors.fill: parent
                            cursorShape: Qt.PointingHandCursor
                            onClicked: {
                                root._syncFromColor(Qt.color(modelData))
                                root.colorValue = Qt.color(modelData)
                                hexInput.text = modelData
                                root.colorEdited(modelData)
                            }
                        }
                    }
                }
            }
        }
    }
}
