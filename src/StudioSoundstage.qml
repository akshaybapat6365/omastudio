import QtQuick
import OmaStudio 1.0

// Interactive 2.5D acoustic soundstage surface wrapping SoundstageItem.
// Drag horizontally to sweep 3D Soundstage (XTC), vertically to sweep
// Haas Room Depth, hold Shift for fine precision, or double-click to reset.
Item {
    id: root

    // Acoustic DSP parameters.
    property real spatialXtc: 0.28
    property real stageDepth: 0.45
    property real bassDepth: 1.0
    property real warmthBody: 1.0
    property bool excursionGuard: true
    property bool bypassed: false

    // Live audio-analyzer energy feeds.
    property real bassEnergy: 0.0
    property real midEnergy: 0.0
    property real stereoWidth: 0.0

    // Optional profile watermark and reset targets.
    property string profileLabel: ""
    property real defaultSpatialXtc: 0.28
    property real defaultStageDepth: 0.45

    // Interaction & animation controls (set animate: false for deterministic QA captures).
    property bool interactive: true
    property bool animate: true
    property real animationPhase: 0.0

    // Palette & Omarchy theme tokens.
    property color primaryColor: "#F59E0B"
    property color secondaryColor: "#38BDF8"
    property color highlightColor: "#FDE68A"
    property color gridColor: "#2D2724"
    property color textColor: "#ECE8E1"
    property color mutedColor: "#8B837E"
    property color surfaceColor: "#151210"
    property color borderColor: "#322A26"
    property color guardColor: "#F59E0B"
    property int radius: 14
    property string sansFont: "Inter"
    property string monoFont: "JetBrainsMono Nerd Font"

    // Exposed read-only interaction metrics.
    readonly property bool dragging: dragArea.dragging
    readonly property bool hovered: dragArea.containsMouse
    readonly property real virtualHalfAngleDeg: stageItem.virtualHalfAngleDeg

    // Unidirectional change signals so external backend bindings stay intact.
    signal spatialXtcMoved(real newValue)
    signal stageDepthMoved(real newValue)
    signal stageEdited(real newSpatialXtc, real newStageDepth)
    signal resetRequested()

    implicitWidth: 560
    implicitHeight: 360
    activeFocusOnTab: root.interactive && root.enabled
    Accessible.role: Accessible.Pane
    Accessible.name: qsTr("3D Soundstage")
    Accessible.description: qsTr("Drag horizontally to adjust 3D soundstage width and vertically to adjust room depth. Double-click to reset.")

    // Keep locale formatting reactive to live Omarchy language switches.
    readonly property string _lang: (typeof translator !== "undefined" && translator) ? translator.language : ""

    property real _dragXtc: spatialXtc
    property real _dragDepth: stageDepth
    property real _pointerX: width * 0.5
    property real _pointerY: height * 0.45
    property bool _resetToastVisible: false

    readonly property real _effectiveXtc: dragArea.dragging ? _dragXtc : spatialXtc
    readonly property real _effectiveDepth: dragArea.dragging ? _dragDepth : stageDepth
    readonly property int _clampedRadius: Math.max(0, Math.min(24, root.radius))

    function _clamp(v, lo, hi) {
        return Math.max(lo, Math.min(hi, v))
    }

    function _roundStep(v, step) {
        return Math.round(v / step) * step
    }

    function _formatPercent(v) {
        void root._lang
        return Number(Math.round(v * 100)).toLocaleString(Qt.locale(), "f", 0) + "%"
    }

    function _emitStageValues(newXtc, newDepth) {
        const cx = _clamp(_roundStep(newXtc, 0.01), 0.0, 1.0)
        const cd = _clamp(_roundStep(newDepth, 0.01), 0.0, 1.5)
        const xtcChanged = Math.abs(cx - _dragXtc) >= 0.005 || !dragArea.dragging
        const depthChanged = Math.abs(cd - _dragDepth) >= 0.005 || !dragArea.dragging
        _dragXtc = cx
        _dragDepth = cd
        if (xtcChanged)
            root.spatialXtcMoved(cx)
        if (depthChanged)
            root.stageDepthMoved(cd)
        if (xtcChanged || depthChanged)
            root.stageEdited(cx, cd)
    }

    function _triggerReset() {
        const rx = _clamp(root.defaultSpatialXtc, 0.0, 1.0)
        const rd = _clamp(root.defaultStageDepth, 0.0, 1.5)
        _dragXtc = rx
        _dragDepth = rd
        root.spatialXtcMoved(rx)
        root.stageDepthMoved(rd)
        root.stageEdited(rx, rd)
        root.resetRequested()

        resetPulseAnim.restart()
        _resetToastVisible = true
        resetToastTimer.restart()
    }

    onBypassedChanged: {
        if (bypassed) {
            _resetToastVisible = false
            resetToastTimer.stop()
        }
    }

    NumberAnimation on animationPhase {
        from: 0.0
        to: 1.0
        duration: 4400
        loops: Animation.Infinite
        running: root.animate && root.visible && !root.bypassed
    }

    Timer {
        id: resetToastTimer
        interval: 1050
        repeat: false
        onTriggered: root._resetToastVisible = false
    }

    // Main C++ anti-aliased 2.5D sculptural acoustic soundstage canvas.
    SoundstageItem {
        id: stageItem
        anchors.fill: parent
        spatialXtc: root._effectiveXtc
        stageDepth: root._effectiveDepth
        bassDepth: root.bassDepth
        warmthBody: root.warmthBody
        excursionGuard: root.excursionGuard
        bypassed: root.bypassed
        bassEnergy: root.bassEnergy
        midEnergy: root.midEnergy
        stereoWidth: root.stereoWidth
        primaryColor: root.primaryColor
        secondaryColor: root.secondaryColor
        highlightColor: root.highlightColor
        gridColor: root.gridColor
        textColor: root.textColor
        surfaceColor: root.surfaceColor
        guardColor: root.guardColor
        animationPhase: root.animationPhase
        profileLabel: root.profileLabel
        dragging: dragArea.dragging
        hovered: dragArea.containsMouse
        radius: root._clampedRadius
    }

    // Whisper-fine liquid-glass inner specular rim (illuminates gently on hover, drag, or focus).
    Rectangle {
        anchors.fill: parent
        radius: root._clampedRadius
        color: "transparent"
        border.width: root.activeFocus ? 2 : 1
        border.color: root.activeFocus
                      ? Qt.rgba(root.primaryColor.r, root.primaryColor.g, root.primaryColor.b, 0.80)
                      : (dragArea.dragging
                         ? Qt.rgba(root.primaryColor.r, root.primaryColor.g, root.primaryColor.b, 0.65)
                         : (dragArea.containsMouse && root.interactive && !root.bypassed
                            ? Qt.rgba(root.primaryColor.r, root.primaryColor.g, root.primaryColor.b, 0.30)
                            : Qt.rgba(1, 1, 1, 0.06)))

        Behavior on border.color {
            ColorAnimation { duration: 160 }
        }
    }

    // Tactile expanding feedback ripple at pointer when resetting via double-click.
    Rectangle {
        id: resetPulse
        width: 24
        height: 24
        radius: width * 0.5
        x: root._pointerX - width * 0.5
        y: root._pointerY - height * 0.5
        color: "transparent"
        border.width: 2
        border.color: root.highlightColor
        opacity: 0.0
        scale: 0.6

        ParallelAnimation {
            id: resetPulseAnim
            NumberAnimation {
                target: resetPulse
                property: "scale"
                from: 0.6
                to: 3.4
                duration: 360
                easing.type: Easing.OutCubic
            }
            SequentialAnimation {
                NumberAnimation {
                    target: resetPulse
                    property: "opacity"
                    from: 0.0
                    to: 0.85
                    duration: 70
                }
                NumberAnimation {
                    target: resetPulse
                    property: "opacity"
                    from: 0.85
                    to: 0.0
                    duration: 290
                    easing.type: Easing.OutQuad
                }
            }
        }
    }

    // Tactile luminous pointer reticle shown directly under the cursor during active drag.
    Rectangle {
        id: dragReticle
        width: 20
        height: 20
        radius: 10
        x: root._clamp(root._pointerX - width * 0.5, 4, root.width - width - 4)
        y: root._clamp(root._pointerY - height * 0.5, 4, root.height - height - 4)
        color: Qt.rgba(root.primaryColor.r, root.primaryColor.g, root.primaryColor.b, 0.16)
        border.width: 2
        border.color: root.highlightColor
        visible: dragArea.dragging && !root.bypassed
        opacity: visible ? 1.0 : 0.0

        Rectangle {
            anchors.centerIn: parent
            width: 5
            height: 5
            radius: 2.5
            color: root.highlightColor
        }
    }

    // Live frosted liquid-glass readout capsule following the pointer while dragging or after reset.
    Rectangle {
        id: tooltipPill
        readonly property bool showing: (dragArea.dragging && !root.bypassed) || root._resetToastVisible
        visible: opacity > 0.01
        opacity: showing ? 1.0 : 0.0
        implicitWidth: tooltipText.implicitWidth + 22
        implicitHeight: tooltipText.implicitHeight + 10
        width: implicitWidth
        height: implicitHeight
        radius: height * 0.5
        color: Qt.rgba(root.surfaceColor.r * 0.55, root.surfaceColor.g * 0.55, root.surfaceColor.b * 0.55, 0.90)
        border.width: 1
        border.color: root._resetToastVisible && !dragArea.dragging
                      ? Qt.rgba(root.secondaryColor.r, root.secondaryColor.g, root.secondaryColor.b, 0.72)
                      : Qt.rgba(root.primaryColor.r, root.primaryColor.g, root.primaryColor.b, 0.65)

        x: root._clamp(root._pointerX - width * 0.5, 12, Math.max(12, root.width - width - 12))
        y: root._clamp(root._pointerY - height - 18, 42, Math.max(42, root.height - height - 34))

        Behavior on opacity {
            NumberAnimation { duration: 140; easing.type: Easing.OutCubic }
        }

        Text {
            id: tooltipText
            anchors.centerIn: parent
            color: root.textColor
            font.family: root.monoFont
            font.pixelSize: 11
            font.weight: Font.DemiBold
            text: root._resetToastVisible && !dragArea.dragging
                  ? qsTr("Stage reset · %1 / %2")
                        .arg(root._formatPercent(root._effectiveXtc))
                        .arg(root._formatPercent(root._effectiveDepth))
                  : qsTr("3D XTC %1 · Depth %2")
                        .arg(root._formatPercent(root._effectiveXtc))
                        .arg(root._formatPercent(root._effectiveDepth))
        }
    }

    // Clean whisper-refined interactive drag hint that softly fades on hover and dissolves during drag.
    Rectangle {
        id: hoverHint
        readonly property bool roomyStage: root.height >= 325 && root.width >= 400
        readonly property bool canShow: root.interactive && root.enabled && !root.bypassed
                                        && !dragArea.dragging && !root._resetToastVisible
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.bottom: parent.bottom
        anchors.bottomMargin: 7
        visible: opacity > 0.01 && root.width >= 340
        opacity: !canShow
                 ? 0.0
                 : (dragArea.containsMouse ? 0.96 : (roomyStage ? 0.72 : 0.0))

        implicitWidth: hintLabel.implicitWidth + 22
        implicitHeight: 21
        width: Math.min(implicitWidth, root.width - 24)
        height: implicitHeight
        radius: height * 0.5
        color: dragArea.containsMouse
               ? Qt.rgba(root.surfaceColor.r * 0.62, root.surfaceColor.g * 0.62, root.surfaceColor.b * 0.62, 0.88)
               : Qt.rgba(0.03, 0.04, 0.06, 0.42)
        border.width: 1
        border.color: dragArea.containsMouse
                      ? Qt.rgba(root.primaryColor.r, root.primaryColor.g, root.primaryColor.b, 0.36)
                      : Qt.rgba(1, 1, 1, 0.07)

        Behavior on opacity {
            NumberAnimation { duration: 220; easing.type: Easing.OutCubic }
        }
        Behavior on color {
            ColorAnimation { duration: 200 }
        }
        Behavior on border.color {
            ColorAnimation { duration: 200 }
        }

        Text {
            id: hintLabel
            anchors.centerIn: parent
            width: Math.min(implicitWidth, parent.width - 14)
            horizontalAlignment: Text.AlignHCenter
            elide: Text.ElideRight
            color: dragArea.containsMouse ? root.textColor : root.mutedColor
            font.family: root.sansFont
            font.pixelSize: 10
            font.weight: Font.Medium
            text: qsTr("Drag horizontally for 3D Width · vertically for Room Depth")

            Behavior on color {
                ColorAnimation { duration: 180 }
            }
        }
    }

    // Direct interactive X/Y drag, wheel fine adjustment, and double-click reset.
    MouseArea {
        id: dragArea
        anchors.fill: parent
        enabled: root.interactive && root.enabled
        hoverEnabled: true
        preventStealing: true
        acceptedButtons: Qt.LeftButton
        cursorShape: {
            if (!root.interactive || !root.enabled || root.bypassed)
                return Qt.ArrowCursor
            return dragging ? Qt.ClosedHandCursor : Qt.OpenHandCursor
        }

        property bool dragging: false
        property real pressX: 0
        property real pressY: 0
        property real startXtc: 0
        property real startDepth: 0

        onPressed: (mouse) => {
            root.forceActiveFocus()
            if (root.bypassed)
                return
            pressX = mouse.x
            pressY = mouse.y
            startXtc = root.spatialXtc
            startDepth = root.stageDepth
            root._dragXtc = startXtc
            root._dragDepth = startDepth
            root._pointerX = mouse.x
            root._pointerY = mouse.y
            root._resetToastVisible = false
            dragging = true
        }

        onPositionChanged: (mouse) => {
            root._pointerX = mouse.x
            root._pointerY = mouse.y
            if (!dragging || root.bypassed)
                return
            const fine = (mouse.modifiers & Qt.ShiftModifier) ? 0.25 : 1.0
            const spanX = Math.max(150.0, root.width * 0.52)
            const spanY = Math.max(120.0, root.height * 0.56)
            const dx = (mouse.x - pressX) / spanX
            // Dragging upward deepens the virtual acoustic room.
            const dy = (pressY - mouse.y) / spanY
            root._emitStageValues(startXtc + dx * fine, startDepth + dy * 1.5 * fine)
        }

        onReleased: {
            dragging = false
        }

        onCanceled: {
            dragging = false
        }

        onDoubleClicked: (mouse) => {
            if (root.bypassed)
                return
            dragging = false
            root._pointerX = mouse.x
            root._pointerY = mouse.y
            root._triggerReset()
        }

        onWheel: (wheel) => {
            if (root.bypassed) {
                wheel.accepted = false
                return
            }
            wheel.accepted = true
            const dir = wheel.angleDelta.y > 0 ? 1 : (wheel.angleDelta.y < 0 ? -1 : 0)
            if (dir === 0)
                return
            const fine = (wheel.modifiers & Qt.ShiftModifier) ? 0.01 : 0.05
            if (wheel.modifiers & Qt.ControlModifier) {
                root._emitStageValues(root.spatialXtc + dir * fine, root.stageDepth)
            } else {
                root._emitStageValues(root.spatialXtc, root.stageDepth + dir * fine * 1.5)
            }
        }
    }

    // Accessible keyboard fine control on the acoustic stage.
    Keys.onLeftPressed: (event) => {
        if (!root.interactive || root.bypassed)
            return
        const step = (event.modifiers & Qt.ShiftModifier) ? 0.01 : 0.05
        root._emitStageValues(root.spatialXtc - step, root.stageDepth)
        event.accepted = true
    }

    Keys.onRightPressed: (event) => {
        if (!root.interactive || root.bypassed)
            return
        const step = (event.modifiers & Qt.ShiftModifier) ? 0.01 : 0.05
        root._emitStageValues(root.spatialXtc + step, root.stageDepth)
        event.accepted = true
    }

    Keys.onUpPressed: (event) => {
        if (!root.interactive || root.bypassed)
            return
        const step = (event.modifiers & Qt.ShiftModifier) ? 0.02 : 0.08
        root._emitStageValues(root.spatialXtc, root.stageDepth + step)
        event.accepted = true
    }

    Keys.onDownPressed: (event) => {
        if (!root.interactive || root.bypassed)
            return
        const step = (event.modifiers & Qt.ShiftModifier) ? 0.02 : 0.08
        root._emitStageValues(root.spatialXtc, root.stageDepth - step)
        event.accepted = true
    }

    Keys.onPressed: (event) => {
        if (!root.interactive || root.bypassed)
            return
        if (event.key === Qt.Key_0 || event.key === Qt.Key_Backspace || event.key === Qt.Key_Delete) {
            root._pointerX = root.width * 0.5
            root._pointerY = root.height * 0.44
            root._triggerReset()
            event.accepted = true
        }
    }
}
