import QtQuick

// Interactive real 3D Dell XPS 17 9720 Spatial Soundfield surface wrapping Studio3DStage.
//
// Two interactive modes via sleek corner pill toggle:
//   0 = Sculpt Soundstage: drag horizontally for 3D Width (XTC), vertically for
//       Room Depth, wheel to fine-adjust, double-click to reset DSP parameters.
//   1 = Orbit 3D Camera: drag to orbit freely around the 3D XPS 17 acoustic field,
//       scroll to zoom in/out, double-click to reset camera angle.
//
// Preserves 100% drop-in compatibility with Main.qml's external properties and signals,
// while automatically honoring v2.0.0 Appearance Engine controls (vizLow/Mid/High,
// viz3dStyle, viz3dAutoOrbit, viz3dBloom, viz3dElevation, glowIntensity, showGridLines).
Item {
    id: root

    // Acoustic DSP parameters.
    property real spatialXtc: 0.28
    property real stageDepth: 0.85
    property real bassDepth: 1.0
    property real warmthBody: 1.0
    property bool excursionGuard: true
    property bool bypassed: false

    // Live audio-analyzer energy feeds.
    property real bassEnergy: 0.0
    property real midEnergy: 0.0
    property real stereoWidth: 0.0

    // Optional studioPalette object (v2.0.0) & profile/reset defaults.
    property var studioPalette: null
    property string profileLabel: ""
    property real defaultSpatialXtc: 0.28
    property real defaultStageDepth: 0.85

    // Appearance Engine 3D controls (bind directly or auto-read from themeCatalog).
    readonly property var _catalog: (typeof themeCatalog !== "undefined" && themeCatalog) ? themeCatalog : null
    property bool active: true
    property bool interactive: true
    property bool animate: true
    property real animationPhase: 0.36
    property real glowIntensity: (studioPalette && studioPalette.glowIntensity !== undefined)
                                 ? studioPalette.glowIntensity
                                 : ((_catalog && _catalog.glowIntensity !== undefined) ? _catalog.glowIntensity : 1.0)
    property real viz3dBloom: (_catalog && _catalog.viz3dBloom !== undefined) ? _catalog.viz3dBloom : 1.0
    property int viz3dStyle: (_catalog && _catalog.viz3dStyle !== undefined) ? _catalog.viz3dStyle : 0
    property bool viz3dAutoOrbit: (_catalog && _catalog.viz3dAutoOrbit !== undefined) ? _catalog.viz3dAutoOrbit : true
    property real viz3dElevation: (_catalog && _catalog.viz3dElevation !== undefined) ? _catalog.viz3dElevation : 28.0
    property bool showGridLines: (_catalog && _catalog.showGridLines !== undefined) ? _catalog.showGridLines : true

    // 0 = Sculpt Soundstage, 1 = Orbit 3D Camera.
    property int interactionMode: 0

    // Palette & Omarchy theme tokens (falls back seamlessly to studioPalette when provided).
    property color primaryColor: (studioPalette && studioPalette.primary) ? studioPalette.primary : "#38BDF8"
    property color secondaryColor: (studioPalette && studioPalette.secondary) ? studioPalette.secondary : "#A78BFA"
    property color highlightColor: (studioPalette && studioPalette.highlight) ? studioPalette.highlight : "#5EEAD4"
    property color vizLow: (studioPalette && studioPalette.vizLow) ? studioPalette.vizLow : primaryColor
    property color vizMid: (studioPalette && studioPalette.vizMid) ? studioPalette.vizMid : secondaryColor
    property color vizHigh: (studioPalette && studioPalette.vizHigh) ? studioPalette.vizHigh : highlightColor
    property color gridColor: (studioPalette && studioPalette.grid) ? studioPalette.grid : "#2B3B66"
    property color textColor: (studioPalette && studioPalette.fg) ? studioPalette.fg : "#F0F6FF"
    property color mutedColor: (studioPalette && studioPalette.textSecondary) ? studioPalette.textSecondary : "#8496BD"
    property color surfaceColor: (studioPalette && studioPalette.panelWell) ? studioPalette.panelWell : "#060914"
    property color borderColor: (studioPalette && studioPalette.borderSubtle) ? studioPalette.borderSubtle : "#2B3B66"
    property color guardColor: (studioPalette && studioPalette.ok) ? studioPalette.ok : "#34D399"
    property int radius: (studioPalette && studioPalette.controlRadius !== undefined) ? studioPalette.controlRadius : 14
    property string sansFont: "Inter"
    property string monoFont: "JetBrainsMono Nerd Font"

    // Exposed read-only interaction & acoustic metrics.
    readonly property bool dragging: stageMouse.dragging
    readonly property bool hovered: stageMouse.containsMouse
    readonly property real virtualHalfAngleDeg: stage3d.virtualHalfAngleDeg

    // Unidirectional change signals so external backend bindings stay intact.
    signal spatialXtcMoved(real newValue)
    signal stageDepthMoved(real newValue)
    signal stageEdited(real newSpatialXtc, real newStageDepth)
    signal sculpted(real xtc, real depth)
    signal resetRequested()

    implicitWidth: 580
    implicitHeight: 360
    activeFocusOnTab: root.interactive && root.enabled
    Accessible.role: Accessible.Pane
    Accessible.name: qsTr("3D Soundstage")
    Accessible.description: qsTr("Drag horizontally to adjust 3D soundstage width and vertically to adjust room depth, or switch to Orbit 3D Camera mode.")

    // Keep locale formatting reactive to live Omarchy language switches.
    readonly property string _lang: (typeof translator !== "undefined" && translator) ? translator.language : ""

    // Sculpt drag state.
    property real _dragXtc: spatialXtc
    property real _dragDepth: stageDepth
    property real _pointerX: width * 0.5
    property real _pointerY: height * 0.45
    property bool _resetToastVisible: false
    property bool _cameraResetToast: false

    // Orbit 3D camera rig state (honors Appearance Engine viz3dElevation & viz3dAutoOrbit).
    // Initialized with literal defaults + _ready guard so Behavior never stalls at 0 on startup.
    readonly property real _clampedElevation: Math.max(10.0, Math.min(65.0, root.viz3dElevation))
    property bool _ready: false
    property real _camYaw: -14.0
    property real _camPitch: -28.0
    property real _camDistance: 378.0
    property bool _userOrbited: false
    property real _orbitDriftPhase: 0.0

    Component.onCompleted: {
        _camPitch = -_clampedElevation
        _ready = true
    }

    readonly property real _effectiveXtc: (stageMouse.dragging && root.interactionMode === 0) ? _dragXtc : spatialXtc
    readonly property real _effectiveDepth: (stageMouse.dragging && root.interactionMode === 0) ? _dragDepth : stageDepth
    readonly property int _clampedRadius: Math.max(0, Math.min(24, root.radius))
    readonly property bool _orbiting: root.interactionMode === 1
    readonly property real _idleDriftYaw: (root.animate && root.active && root.viz3dAutoOrbit
                                           && !root.bypassed && !stageMouse.dragging && !root._userOrbited)
                                          ? Math.sin(root._orbitDriftPhase * Math.PI * 2.0) * 5.0
                                          : 0.0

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

    function _formatDegrees(v) {
        void root._lang
        return "±" + Number(Math.round(v)).toLocaleString(Qt.locale(), "f", 0) + "°"
    }

    function _emitStageValues(newXtc, newDepth) {
        const cx = _clamp(_roundStep(newXtc, 0.01), 0.0, 1.0)
        const cd = _clamp(_roundStep(newDepth, 0.01), 0.0, 1.5)
        const xtcChanged = Math.abs(cx - _dragXtc) >= 0.005 || !stageMouse.dragging
        const depthChanged = Math.abs(cd - _dragDepth) >= 0.005 || !stageMouse.dragging
        _dragXtc = cx
        _dragDepth = cd
        if (xtcChanged)
            root.spatialXtcMoved(cx)
        if (depthChanged)
            root.stageDepthMoved(cd)
        if (xtcChanged || depthChanged) {
            root.stageEdited(cx, cd)
            root.sculpted(cx, cd)
        }
    }

    function _triggerSculptReset() {
        const rx = _clamp(root.defaultSpatialXtc, 0.0, 1.0)
        const rd = _clamp(root.defaultStageDepth, 0.0, 1.5)
        _dragXtc = rx
        _dragDepth = rd
        root.spatialXtcMoved(rx)
        root.stageDepthMoved(rd)
        root.stageEdited(rx, rd)
        root.sculpted(rx, rd)
        root.resetRequested()

        resetPulseAnim.restart()
        _cameraResetToast = false
        _resetToastVisible = true
        resetToastTimer.restart()
    }

    function resetCamera() {
        _userOrbited = false
        _camYaw = -14.0
        _camPitch = -root._clampedElevation
        _camDistance = 378.0
        resetPulseAnim.restart()
        _cameraResetToast = true
        _resetToastVisible = true
        resetToastTimer.restart()
    }

    onBypassedChanged: {
        if (bypassed) {
            _resetToastVisible = false
            resetToastTimer.stop()
        }
    }

    onViz3dElevationChanged: {
        if (!stageMouse.dragging)
            root._camPitch = -root._clampedElevation
    }

    Behavior on _camYaw {
        enabled: root._ready && !stageMouse.dragging && root.animate
        NumberAnimation { duration: 380; easing.type: Easing.OutCubic }
    }
    Behavior on _camPitch {
        enabled: root._ready && !stageMouse.dragging && root.animate
        NumberAnimation { duration: 320; easing.type: Easing.OutCubic }
    }
    Behavior on _camDistance {
        enabled: root._ready && !stageMouse.dragging && root.animate
        NumberAnimation { duration: 320; easing.type: Easing.OutCubic }
    }

    NumberAnimation on animationPhase {
        from: 0.0
        to: 1.0
        duration: 4400
        loops: Animation.Infinite
        running: root.animate && root.active && root.visible && !root.bypassed
    }

    NumberAnimation on _orbitDriftPhase {
        from: 0.0
        to: 1.0
        duration: 20000
        loops: Animation.Infinite
        running: root.animate && root.active && root.visible && root.viz3dAutoOrbit && !root.bypassed
    }

    Timer {
        id: resetToastTimer
        interval: 1050
        repeat: false
        onTriggered: root._resetToastVisible = false
    }

    // Main Native Hardware GPU QtQuick3D XPS 17 Spatial Soundfield.
    Studio3DStage {
        id: stage3d
        anchors.fill: parent
        active: root.active && root.visible
        animate: root.animate
        animationPhase: root.animationPhase
        glowIntensity: root.glowIntensity
        viz3dBloom: root.viz3dBloom
        viz3dStyle: root.viz3dStyle
        showGridLines: root.showGridLines
        spatialXtc: root._effectiveXtc
        stageDepth: root._effectiveDepth
        bassDepth: root.bassDepth
        warmthBody: root.warmthBody
        excursionGuard: root.excursionGuard
        bypassed: root.bypassed
        bassEnergy: root.bassEnergy
        midEnergy: root.midEnergy
        stereoWidth: root.stereoWidth
        cameraYaw: root._camYaw + root._idleDriftYaw
        cameraPitch: root._camPitch
        cameraDistance: root._camDistance
        primaryColor: root.primaryColor
        secondaryColor: root.secondaryColor
        highlightColor: root.highlightColor
        vizLow: root.vizLow
        vizMid: root.vizMid
        vizHigh: root.vizHigh
        surfaceColor: root.surfaceColor
        guardColor: root.guardColor
        radius: root._clampedRadius
    }

    // Direct interactive drag (Sculpt Soundstage OR Orbit 3D Camera), wheel & double-click reset.
    MouseArea {
        id: stageMouse
        anchors.fill: parent
        enabled: root.enabled && (root.interactive || root._orbiting)
        hoverEnabled: true
        preventStealing: true
        acceptedButtons: Qt.LeftButton
        cursorShape: {
            if (!enabled || (root.bypassed && !root._orbiting))
                return Qt.ArrowCursor
            return dragging ? Qt.ClosedHandCursor : Qt.OpenHandCursor
        }

        property bool dragging: false
        property real pressX: 0.0
        property real pressY: 0.0
        property real startXtc: 0.0
        property real startDepth: 0.0
        property real startYaw: 0.0
        property real startPitch: 0.0

        onPressed: (mouse) => {
            root.forceActiveFocus()
            pressX = mouse.x
            pressY = mouse.y
            root._pointerX = mouse.x
            root._pointerY = mouse.y
            root._resetToastVisible = false

            if (root._orbiting) {
                startYaw = root._camYaw + root._idleDriftYaw
                startPitch = root._camPitch
                root._camYaw = startYaw
                root._userOrbited = true
                dragging = true
                return
            }

            if (root.bypassed || !root.interactive)
                return
            startXtc = root.spatialXtc
            startDepth = root.stageDepth
            root._dragXtc = startXtc
            root._dragDepth = startDepth
            dragging = true
        }

        onPositionChanged: (mouse) => {
            root._pointerX = mouse.x
            root._pointerY = mouse.y
            if (!dragging)
                return

            if (root._orbiting) {
                const dx = mouse.x - pressX
                const dy = mouse.y - pressY
                root._camYaw = startYaw - dx * 0.38
                root._camPitch = root._clamp(startPitch - dy * 0.30, -82.0, -8.0)
                return
            }

            if (root.bypassed)
                return
            const fine = (mouse.modifiers & Qt.ShiftModifier) ? 0.25 : 1.0
            const spanX = Math.max(150.0, root.width * 0.52)
            const spanY = Math.max(120.0, root.height * 0.56)
            const dx = (mouse.x - pressX) / spanX
            const dy = (pressY - mouse.y) / spanY
            root._emitStageValues(startXtc + dx * fine, startDepth + dy * 1.5 * fine)
        }

        onReleased: dragging = false
        onCanceled: dragging = false

        onDoubleClicked: (mouse) => {
            dragging = false
            root._pointerX = mouse.x
            root._pointerY = mouse.y
            if (root._orbiting) {
                root.resetCamera()
                return
            }
            if (root.bypassed || !root.interactive)
                return
            root._triggerSculptReset()
        }

        onWheel: (wheel) => {
            const dir = wheel.angleDelta.y > 0 ? 1 : (wheel.angleDelta.y < 0 ? -1 : 0)
            if (dir === 0)
                return
            wheel.accepted = true

            if (root._orbiting) {
                root._camDistance = root._clamp(root._camDistance - dir * 24.0, 210.0, 580.0)
                return
            }

            if (root.bypassed || !root.interactive) {
                wheel.accepted = false
                return
            }
            const fine = (wheel.modifiers & Qt.ShiftModifier) ? 0.01 : 0.05
            if (wheel.modifiers & Qt.ControlModifier) {
                root._emitStageValues(root.spatialXtc + dir * fine, root.stageDepth)
            } else {
                root._emitStageValues(root.spatialXtc, root.stageDepth + dir * fine * 1.5)
            }
        }
    }

    // Whisper-fine liquid-glass inner specular rim.
    Rectangle {
        anchors.fill: parent
        radius: root._clampedRadius
        color: "transparent"
        border.width: root.activeFocus ? 2 : 1
        border.color: root.activeFocus
                      ? Qt.rgba(root.vizLow.r, root.vizLow.g, root.vizLow.b, 0.80)
                      : (stageMouse.dragging
                         ? Qt.rgba(root.vizLow.r, root.vizLow.g, root.vizLow.b, 0.65)
                         : (stageMouse.containsMouse && !root.bypassed
                            ? Qt.rgba(root.vizLow.r, root.vizLow.g, root.vizLow.b, 0.30)
                            : Qt.rgba(1, 1, 1, 0.07)))

        Behavior on border.color { ColorAnimation { duration: 160 } }
    }

    // Top-left minimal acoustic telemetry pill (XPS 17 3D stage + live virtual half-angle + 55 cm sweet spot).
    Rectangle {
        anchors.left: parent.left
        anchors.top: parent.top
        anchors.leftMargin: 12
        anchors.topMargin: 10
        height: 24
        width: stageHudRow.implicitWidth + 18
        radius: 12
        color: Qt.rgba(0.03, 0.04, 0.08, 0.68)
        border.width: 1
        border.color: Qt.rgba(root.vizLow.r, root.vizLow.g, root.vizLow.b, 0.32)

        Row {
            id: stageHudRow
            anchors.centerIn: parent
            spacing: 8

            Rectangle {
                width: 6
                height: 6
                radius: 3
                anchors.verticalCenter: parent.verticalCenter
                color: root.bypassed ? "#94A3B8" : root.vizHigh
            }

            Text {
                anchors.verticalCenter: parent.verticalCenter
                color: "#F1F5F9"
                font.family: root.monoFont
                font.pixelSize: 10
                font.weight: Font.DemiBold
                font.letterSpacing: 0.6
                text: {
                    void root._lang
                    if (root.bypassed)
                        return qsTr("XPS 17 · BYPASS")
                    return qsTr("XPS 17 3D STAGE")
                }
            }

            Text {
                anchors.verticalCenter: parent.verticalCenter
                color: "#94A3B8"
                font.family: root.monoFont
                font.pixelSize: 10
                text: "·"
            }

            Text {
                anchors.verticalCenter: parent.verticalCenter
                color: root.bypassed ? "#94A3B8" : root.vizHigh
                font.family: root.monoFont
                font.pixelSize: 10
                font.weight: Font.DemiBold
                text: root._formatDegrees(root.virtualHalfAngleDeg)
            }

            Text {
                visible: root.width >= 440
                anchors.verticalCenter: parent.verticalCenter
                color: "#94A3B8"
                font.family: root.monoFont
                font.pixelSize: 10
                text: "· 55 cm"
            }
        }
    }

    // Top-right Excursion Guard emerald indicator pill (shown when active).
    Rectangle {
        visible: root.excursionGuard && !root.bypassed && root.width >= 420
        anchors.right: parent.right
        anchors.top: parent.top
        anchors.rightMargin: 12
        anchors.topMargin: 10
        height: 24
        width: guardRow.implicitWidth + 16
        radius: 12
        color: Qt.rgba(0.03, 0.07, 0.06, 0.68)
        border.width: 1
        border.color: Qt.rgba(root.guardColor.r, root.guardColor.g, root.guardColor.b, 0.44)

        Row {
            id: guardRow
            anchors.centerIn: parent
            spacing: 6

            Rectangle {
                width: 6
                height: 6
                radius: 3
                anchors.verticalCenter: parent.verticalCenter
                color: root.guardColor
            }

            Text {
                anchors.verticalCenter: parent.verticalCenter
                color: root.guardColor
                font.family: root.monoFont
                font.pixelSize: 10
                font.weight: Font.DemiBold
                text: {
                    void root._lang
                    return qsTr("Excursion Guard")
                }
            }
        }
    }

    // Tactile expanding feedback ripple on double-click reset.
    Rectangle {
        id: resetPulse
        width: 24
        height: 24
        radius: 12
        x: root._pointerX - 12
        y: root._pointerY - 12
        color: "transparent"
        border.width: 2
        border.color: root.vizHigh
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
                NumberAnimation { target: resetPulse; property: "opacity"; from: 0.0; to: 0.85; duration: 70 }
                NumberAnimation { target: resetPulse; property: "opacity"; from: 0.85; to: 0.0; duration: 290; easing.type: Easing.OutQuad }
            }
        }
    }

    // Tactile luminous pointer reticle shown under cursor during Sculpt drag.
    Rectangle {
        width: 20
        height: 20
        radius: 10
        x: root._clamp(root._pointerX - 10, 4, root.width - 24)
        y: root._clamp(root._pointerY - 10, 4, root.height - 24)
        color: Qt.rgba(root.vizLow.r, root.vizLow.g, root.vizLow.b, 0.16)
        border.width: 2
        border.color: root.vizHigh
        visible: stageMouse.dragging && !root._orbiting && !root.bypassed
        opacity: visible ? 1.0 : 0.0

        Rectangle {
            anchors.centerIn: parent
            width: 5
            height: 5
            radius: 2.5
            color: root.vizHigh
        }
    }

    // Live frosted liquid-glass readout capsule following pointer while dragging or after reset.
    Rectangle {
        id: tooltipPill
        readonly property bool showing: (stageMouse.dragging && (!root.bypassed || root._orbiting)) || root._resetToastVisible
        visible: opacity > 0.01
        opacity: showing ? 1.0 : 0.0
        implicitWidth: tooltipText.implicitWidth + 22
        implicitHeight: tooltipText.implicitHeight + 10
        width: implicitWidth
        height: implicitHeight
        radius: height * 0.5
        color: Qt.rgba(0.04, 0.05, 0.09, 0.90)
        border.width: 1
        border.color: root._resetToastVisible && !stageMouse.dragging
                      ? Qt.rgba(root.vizMid.r, root.vizMid.g, root.vizMid.b, 0.72)
                      : Qt.rgba(root.vizLow.r, root.vizLow.g, root.vizLow.b, 0.65)

        x: root._clamp(root._pointerX - width * 0.5, 12, Math.max(12, root.width - width - 12))
        y: root._clamp(root._pointerY - height - 18, 42, Math.max(42, root.height - height - 42))

        Behavior on opacity { NumberAnimation { duration: 140; easing.type: Easing.OutCubic } }

        Text {
            id: tooltipText
            anchors.centerIn: parent
            color: "#F8FAFC"
            font.family: root.monoFont
            font.pixelSize: 11
            font.weight: Font.DemiBold
            text: {
                void root._lang
                if (root._resetToastVisible && !stageMouse.dragging) {
                    if (root._cameraResetToast)
                        return qsTr("3D camera reset")
                    return qsTr("Stage reset · %1 / %2")
                        .arg(root._formatPercent(root._effectiveXtc))
                        .arg(root._formatPercent(root._effectiveDepth))
                }
                if (root._orbiting) {
                    return qsTr("Orbit %1° · Pitch %2°")
                        .arg(Math.round(root._camYaw))
                        .arg(Math.round(root._camPitch))
                }
                return qsTr("3D XTC %1 · Depth %2")
                    .arg(root._formatPercent(root._effectiveXtc))
                    .arg(root._formatPercent(root._effectiveDepth))
            }
        }
    }

    // Bottom-left sleek two-mode pill toggle: Sculpt Stage | Orbit 3D.
    Rectangle {
        id: modeBar
        anchors.left: parent.left
        anchors.bottom: parent.bottom
        anchors.leftMargin: 12
        anchors.bottomMargin: 10
        height: 26
        width: modeRow.implicitWidth + 6
        radius: 13
        color: Qt.rgba(0.03, 0.04, 0.08, 0.74)
        border.width: 1
        border.color: Qt.rgba(1, 1, 1, 0.12)

        Row {
            id: modeRow
            anchors.centerIn: parent
            spacing: 2

            Repeater {
                model: {
                    void root._lang
                    return [
                        { idx: 0, label: qsTr("Sculpt Stage") },
                        { idx: 1, label: qsTr("Orbit 3D") }
                    ]
                }

                delegate: Rectangle {
                    required property var modelData
                    readonly property bool selected: root.interactionMode === modelData.idx
                    height: 20
                    width: modeLabel.implicitWidth + 16
                    radius: 10
                    color: selected
                           ? Qt.rgba(root.vizLow.r, root.vizLow.g, root.vizLow.b, 0.26)
                           : (modeMouse.containsMouse ? Qt.rgba(1, 1, 1, 0.08) : "transparent")
                    border.width: selected ? 1 : 0
                    border.color: Qt.rgba(root.vizLow.r, root.vizLow.g, root.vizLow.b, 0.58)

                    Text {
                        id: modeLabel
                        anchors.centerIn: parent
                        color: selected ? "#F8FAFC" : "#94A3B8"
                        font.family: root.sansFont
                        font.pixelSize: 10
                        font.weight: selected ? Font.DemiBold : Font.Medium
                        text: modelData.label
                    }

                    MouseArea {
                        id: modeMouse
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: root.interactionMode = modelData.idx
                    }
                }
            }
        }
    }

    // Bottom-right subtle interaction hint pill (compact & never collides with mode toggle).
    Rectangle {
        visible: root.width >= 480 && !stageMouse.dragging && !root._resetToastVisible
        anchors.right: parent.right
        anchors.bottom: parent.bottom
        anchors.rightMargin: 12
        anchors.bottomMargin: 10
        height: 24
        width: hintLabel.implicitWidth + 18
        radius: 12
        color: Qt.rgba(0.03, 0.04, 0.08, 0.56)
        border.width: 1
        border.color: Qt.rgba(1, 1, 1, 0.09)

        Text {
            id: hintLabel
            anchors.centerIn: parent
            color: stageMouse.containsMouse ? "#F8FAFC" : "#94A3B8"
            font.family: root.sansFont
            font.pixelSize: 10
            font.weight: Font.Medium
            text: {
                void root._lang
                if (root._orbiting)
                    return qsTr("Drag to orbit · Scroll to zoom")
                return qsTr("Drag width & depth · Double-click reset")
            }
            Behavior on color { ColorAnimation { duration: 160 } }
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
            root._triggerSculptReset()
            event.accepted = true
        }
    }
}
