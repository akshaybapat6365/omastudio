import QtQuick
import QtQuick3D
import QtQuick3D.Helpers
import OmaStudio 1.0

// Flagship real-time native GPU QtQuick3D 3D Sonic Landscape visualizer.
// Renders a 64x36 procedural SonicMeshGeometry (2,304 vertices, 4,410 triangles
// or 4,508 quad-lattice wireframe segments) with PBR metallic jewel shading,
// HDR ACES glow/tonemapping, dynamic dual bass/mid colored PointLights, studio
// plinth, floating 3D horizon rings, and smooth interactive orbit controls.
//
// Fully wired to v2.0.0 Studio Appearance Engine controls:
//   - palette.vizLow / vizMid / vizHigh (independent 3-stop visualizer gradient)
//   - viz3dStyle (0 = Lit Solid, 1 = Holo Wireframe, 2 = Solid + Grid)
//   - viz3dAutoOrbit, viz3dBloom, viz3dElevation, glowIntensity, showGridLines
Item {
    id: root

    // Live AudioAnalyzer feed (read zero-copy in C++ by SonicMeshGeometry).
    // Intentionally named `source` / `audioAnalyzer` (never `analyzer`) so QML
    // callers like `source: analyzer` never shadow the root context `analyzer`.
    property var source: null
    property var audioAnalyzer: source
    property var studioPalette: null
    readonly property var _resolvedAnalyzer: audioAnalyzer
                                             ? audioAnalyzer
                                             : (source ? source : ((typeof analyzer !== "undefined" && analyzer) ? analyzer : null))

    // Lifecycle & QA controls.
    property bool active: true
    property bool animate: true
    property bool bypassed: false

    // Live audio-reactive & Appearance Engine 3D controls.
    readonly property var _catalog: (typeof themeCatalog !== "undefined" && themeCatalog) ? themeCatalog : null
    property real sensitivity: (_catalog && _catalog.vizSensitivity !== undefined) ? _catalog.vizSensitivity : 1.0
    property real glowIntensity: (studioPalette && studioPalette.glowIntensity !== undefined)
                                 ? studioPalette.glowIntensity
                                 : ((_catalog && _catalog.glowIntensity !== undefined) ? _catalog.glowIntensity : 1.0)
    property real viz3dBloom: (_catalog && _catalog.viz3dBloom !== undefined) ? _catalog.viz3dBloom : 1.0
    property int viz3dStyle: (_catalog && _catalog.viz3dStyle !== undefined) ? _catalog.viz3dStyle : 0
    property bool viz3dAutoOrbit: (_catalog && _catalog.viz3dAutoOrbit !== undefined) ? _catalog.viz3dAutoOrbit : true
    property real viz3dElevation: (_catalog && _catalog.viz3dElevation !== undefined) ? _catalog.viz3dElevation : 28.0
    property bool showGridLines: (_catalog && _catalog.showGridLines !== undefined) ? _catalog.showGridLines : true

    property real bassEnergy: (_resolvedAnalyzer && _resolvedAnalyzer.bassEnergy !== undefined)
                              ? _resolvedAnalyzer.bassEnergy : 0.0
    property real midEnergy: (_resolvedAnalyzer && _resolvedAnalyzer.midEnergy !== undefined)
                             ? _resolvedAnalyzer.midEnergy : 0.0

    // 0 = 3D Frequency Terrain, 1 = 3D Radial Ripple Basin.
    property int meshStyle: 0
    // 0 = Orbit, 1 = Low Flyby, 2 = Aerial.
    property int cameraPreset: 0

    // UI chrome palette tokens (backwards-compatible direct props or via studioPalette).
    property color primaryColor: (studioPalette && studioPalette.primary) ? studioPalette.primary : "#38BDF8"
    property color secondaryColor: (studioPalette && studioPalette.secondary) ? studioPalette.secondary : "#A78BFA"
    property color highlightColor: (studioPalette && studioPalette.highlight) ? studioPalette.highlight : "#5EEAD4"
    property color surfaceColor: (studioPalette && studioPalette.panelWell) ? studioPalette.panelWell : "#060914"
    property color textColor: (studioPalette && studioPalette.fg) ? studioPalette.fg : "#F0F6FF"
    property color mutedColor: (studioPalette && studioPalette.textSecondary) ? studioPalette.textSecondary : "#8496BD"
    property color borderColor: (studioPalette && studioPalette.borderSubtle) ? studioPalette.borderSubtle : "#2B3B66"

    // Independent 3-stop visualizer gradient (follows studioPalette.vizLow/Mid/High or falls back to primary/secondary/highlight).
    property color vizLow: (studioPalette && studioPalette.vizLow) ? studioPalette.vizLow : primaryColor
    property color vizMid: (studioPalette && studioPalette.vizMid) ? studioPalette.vizMid : secondaryColor
    property color vizHigh: (studioPalette && studioPalette.vizHigh) ? studioPalette.vizHigh : highlightColor

    property int radius: (studioPalette && studioPalette.controlRadius !== undefined) ? studioPalette.controlRadius : 14
    property string sansFont: "Inter"
    property string monoFont: "JetBrainsMono Nerd Font"

    // Read-only interaction state.
    readonly property bool dragging: orbitArea.dragging
    readonly property bool hovered: orbitArea.containsMouse

    implicitWidth: 620
    implicitHeight: 380
    clip: true

    Accessible.role: Accessible.Graphic
    Accessible.name: root.meshStyle === 1 ? qsTr("3D Ripple Basin") : qsTr("3D Sonic Landscape")
    Accessible.description: qsTr("Drag to orbit the 3D camera, scroll to zoom, or double-click to reset view.")

    // Keep qsTr() bindings live on Omarchy language switches.
    readonly property string _lang: (typeof translator !== "undefined" && translator) ? translator.language : ""

    // Camera rig state (deg / QtQuick3D world units).
    // Initialized with literal defaults + _ready guard so Behavior never stalls at 0 on startup.
    readonly property real _clampedElevation: Math.max(10.0, Math.min(65.0, root.viz3dElevation))
    property bool _ready: false
    property real _camYaw: -22.0
    property real _camPitch: -28.0
    property real _camDistance: 445.0
    property real _camTargetY: 16.0
    property bool _userOrbited: false
    property real _ambientPhase: 0.0

    Component.onCompleted: {
        _camPitch = -_clampedElevation
        _ready = true
    }

    readonly property int _clampedRadius: Math.max(0, Math.min(24, root.radius))
    readonly property real _clampedGlow: Math.max(0.0, Math.min(1.5, root.glowIntensity))
    readonly property real _clampedBloom: Math.max(0.0, Math.min(1.5, root.viz3dBloom))
    readonly property real _combinedBloom: Math.min(2.0, _clampedGlow * _clampedBloom)
    readonly property bool _isHoloWire: root.viz3dStyle === 1
    readonly property bool _isSolidGrid: root.viz3dStyle === 2
    readonly property bool _wireActive: root.active && root.visible && root.viz3dStyle !== 0

    readonly property real _effBass: root.bypassed ? 0.0 : Math.max(0.0, Math.min(1.5, root.bassEnergy))
    readonly property real _effMid: root.bypassed ? 0.0 : Math.max(0.0, Math.min(1.5, root.midEnergy))
    readonly property color _effLow: root.bypassed ? "#64748B" : root.vizLow
    readonly property color _effMidCol: root.bypassed ? "#475569" : root.vizMid
    readonly property color _effHigh: root.bypassed ? "#CBD5E1" : root.vizHigh

    readonly property real _idleDriftYaw: (root.animate && root.active && root.viz3dAutoOrbit && !root.bypassed
                                           && !orbitArea.dragging && !root._userOrbited
                                           && root.cameraPreset === 0)
                                          ? Math.sin(root._ambientPhase * Math.PI * 2.0) * 8.0
                                          : 0.0

    function _mix(a, b, t) {
        const u = Math.max(0.0, Math.min(1.0, t))
        return Qt.rgba(a.r * (1.0 - u) + b.r * u,
                       a.g * (1.0 - u) + b.g * u,
                       a.b * (1.0 - u) + b.b * u,
                       1.0)
    }

    function applyCameraPreset(presetIdx) {
        const p = Math.max(0, Math.min(2, Math.floor(presetIdx)))
        root.cameraPreset = p
        root._userOrbited = false
        if (p === 1) {
            // Low Flyby: dramatic cinematic skim across the illuminated alpine crests.
            root._camYaw = -36.0
            root._camPitch = -15.0
            root._camDistance = 385.0
            root._camTargetY = 22.0
        } else if (p === 2) {
            // Aerial: crisp architectural top-down topographic studio map.
            root._camYaw = 0.0
            root._camPitch = -62.0
            root._camDistance = 455.0
            root._camTargetY = 4.0
        } else {
            // Orbit: flagship 3/4 sculptural hero composition honoring viz3dElevation.
            root._camYaw = -22.0
            root._camPitch = -root._clampedElevation
            root._camDistance = 445.0
            root._camTargetY = 18.0
        }
    }

    function resetCamera() {
        applyCameraPreset(root.cameraPreset)
    }

    function seedDemo() {
        sonicMesh.seedDemoHistory()
        if (root._wireActive)
            wireMesh.syncHistoryFrom(sonicMesh)
    }

    onCameraPresetChanged: applyCameraPreset(cameraPreset)
    onViz3dElevationChanged: {
        if (root.cameraPreset === 0 && !orbitArea.dragging) {
            root._userOrbited = false
            root._camPitch = -root._clampedElevation
        }
    }
    onViz3dStyleChanged: {
        if (root.viz3dStyle !== 0)
            wireMesh.syncHistoryFrom(sonicMesh)
    }
    on_WireActiveChanged: {
        if (root._wireActive)
            wireMesh.syncHistoryFrom(sonicMesh)
    }

    Behavior on _camYaw {
        enabled: root._ready && !orbitArea.dragging && root.animate
        NumberAnimation { duration: 420; easing.type: Easing.OutCubic }
    }
    Behavior on _camPitch {
        enabled: root._ready && !orbitArea.dragging && root.animate
        NumberAnimation { duration: 320; easing.type: Easing.OutCubic }
    }
    Behavior on _camDistance {
        enabled: root._ready && !orbitArea.dragging && root.animate
        NumberAnimation { duration: 360; easing.type: Easing.OutCubic }
    }
    Behavior on _camTargetY {
        enabled: root._ready && !orbitArea.dragging && root.animate
        NumberAnimation { duration: 420; easing.type: Easing.OutCubic }
    }

    NumberAnimation on _ambientPhase {
        from: 0.0
        to: 1.0
        duration: 18000
        loops: Animation.Infinite
        running: root.animate && root.active && root.visible && root.viz3dAutoOrbit && !root.bypassed
    }

    // Deep obsidian optical chamber backdrop behind the transparent View3D
    // (kept dark even on light themes so PBR 3D jewel waves stay crisp & dramatic).
    Rectangle {
        anchors.fill: parent
        radius: root._clampedRadius
        gradient: Gradient {
            GradientStop {
                position: 0.0
                color: Qt.rgba(Math.min(0.14, root.surfaceColor.r * 0.45) + root._effMidCol.r * 0.06,
                               Math.min(0.14, root.surfaceColor.g * 0.45) + root._effMidCol.g * 0.06,
                               Math.min(0.18, root.surfaceColor.b * 0.50) + root._effMidCol.b * 0.08,
                               0.94)
            }
            GradientStop {
                position: 0.52
                color: Qt.rgba(Math.min(0.10, root.surfaceColor.r * 0.36) + root._effLow.r * 0.04,
                               Math.min(0.10, root.surfaceColor.g * 0.36) + root._effLow.g * 0.04,
                               Math.min(0.13, root.surfaceColor.b * 0.40) + root._effLow.b * 0.05,
                               0.96)
            }
            GradientStop {
                position: 1.0
                color: Qt.rgba(Math.min(0.07, root.surfaceColor.r * 0.24),
                               Math.min(0.07, root.surfaceColor.g * 0.24),
                               Math.min(0.09, root.surfaceColor.b * 0.28),
                               0.98)
            }
        }
    }

    // Native Hardware GPU QtQuick3D Viewport.
    View3D {
        id: view3d
        anchors.fill: parent
        visible: root.active && root.visible
        camera: mainCamera

        environment: ExtendedSceneEnvironment {
            backgroundMode: SceneEnvironment.Transparent
            tonemapMode: SceneEnvironment.TonemapModeAces
            exposure: 1.04
            antialiasingMode: SceneEnvironment.MSAA
            antialiasingQuality: SceneEnvironment.High
            specularAAEnabled: true

            glowEnabled: root._combinedBloom > 0.02 && !root.bypassed
            glowQualityHigh: false
            glowStrength: 0.48 * root._combinedBloom
            glowBloom: 0.34 * Math.min(1.35, root._clampedBloom)
            glowHDRMinimumValue: root._isHoloWire ? 0.78 : 0.92
            glowBlendMode: ExtendedSceneEnvironment.Additive

            probeExposure: 0.34
            lightProbe: Texture {
                textureData: ProceduralSkyTextureData {
                    textureQuality: ProceduralSkyTextureData.SkyTextureQualityLow
                    skyTopColor: root._mix("#080d1a", root._effMidCol, 0.24)
                    skyHorizonColor: root._mix("#101b30", root._effLow, 0.30)
                    skyEnergy: 0.72
                    groundHorizonColor: root._mix("#070a14", root._effLow, 0.14)
                    groundBottomColor: "#03050a"
                    groundEnergy: 0.35
                    sunColor: root._effHigh
                    sunLatitude: 36
                    sunLongitude: -32
                    sunEnergy: 0.65
                }
            }
        }

        // Direct spherical orbit PerspectiveCamera (explicitly bound to View3D.camera).
        PerspectiveCamera {
            id: mainCamera
            readonly property real totalYawRad: (root._camYaw + root._idleDriftYaw) * Math.PI / 180.0
            readonly property real elevRad: (-root._camPitch) * Math.PI / 180.0
            readonly property real horizDist: root._camDistance * Math.cos(elevRad)

            position: Qt.vector3d(horizDist * Math.sin(totalYawRad),
                                  root._camTargetY + root._camDistance * Math.sin(elevRad),
                                  horizDist * Math.cos(totalYawRad))
            eulerRotation: Qt.vector3d(root._camPitch, root._camYaw + root._idleDriftYaw, 0)
            clipNear: 6.0
            clipFar: 2600.0
            fieldOfView: 42.0
        }

        // --- Dynamic Chiaroscuro PBR Studio Lighting Rig ---
        PointLight {
            position: Qt.vector3d(-165, 160, 145)
            color: root._effLow
            brightness: (1.55 + root._effBass * 0.95) * (0.75 + 0.32 * root._clampedGlow)
            constantFade: 1.0
            linearFade: 0.0
            quadraticFade: 0.0
        }

        PointLight {
            position: Qt.vector3d(175, 148, -115)
            color: root._effMidCol
            brightness: (1.40 + root._effMid * 0.85) * (0.75 + 0.32 * root._clampedGlow)
            constantFade: 1.0
            linearFade: 0.0
            quadraticFade: 0.0
        }

        DirectionalLight {
            eulerRotation: Qt.vector3d(-42, -26, 0)
            color: root._mix("#EEF6FF", root._effHigh, 0.38)
            ambientColor: Qt.rgba(root._effLow.r * 0.05 + 0.018,
                                  root._effLow.g * 0.05 + 0.020,
                                  root._effLow.b * 0.06 + 0.028,
                                  1.0)
            brightness: 0.95
        }

        DirectionalLight {
            eulerRotation: Qt.vector3d(-20, 154, 0)
            color: root._mix("#C8DCFF", root._effMidCol, 0.45)
            brightness: 0.32
        }

        // --- Hero Real-Time 3D Procedural Audio Terrain / Ripple Mesh (Lit Solid / Holo Occluder) ---
        Model {
            id: sonicTerrainModel
            position: Qt.vector3d(0, 1.5, 0)
            geometry: SonicMeshGeometry {
                id: sonicMesh
                analyzer: root._resolvedAnalyzer
                active: root.active && root.visible
                primaryColor: root._effLow
                secondaryColor: root._effMidCol
                highlightColor: root._effHigh
                surfaceColor: "#060914"
                sensitivity: root.sensitivity
                meshStyle: root.meshStyle
                wireframe: false
                bypassed: root.bypassed
            }
            materials: PrincipledMaterial {
                vertexColorsEnabled: !root._isHoloWire
                baseColor: root._isHoloWire ? root._mix("#050812", root._effLow, 0.12) : "#ffffff"
                metalness: root._isHoloWire ? 0.20 : 0.50
                roughness: root._isHoloWire ? 0.65 : 0.26
                specularAmount: root._isHoloWire ? 0.25 : 0.92
                clearcoatAmount: root._isHoloWire ? 0.0 : 0.26
                clearcoatRoughnessAmount: 0.22
                opacity: root._isHoloWire ? 0.34 : 1.0
                cullMode: Material.NoCulling
                emissiveFactor: {
                    if (root._isHoloWire)
                        return Qt.vector3d(0, 0, 0)
                    const lift = root.bypassed ? 0.015 : (0.045 + 0.03 * root._clampedGlow)
                    return Qt.vector3d(root._effLow.r * lift,
                                       root._effLow.g * lift,
                                       root._effLow.b * lift * 1.1)
                }
            }
        }

        // --- Holographic Quad-Lattice Wireframe Layer (Holo Wireframe & Solid + Grid modes) ---
        Model {
            id: wireframeTerrainModel
            visible: root.viz3dStyle !== 0
            position: Qt.vector3d(0, 1.5, 0)
            geometry: SonicMeshGeometry {
                id: wireMesh
                analyzer: root._resolvedAnalyzer
                active: root._wireActive
                primaryColor: root._effLow
                secondaryColor: root._effMidCol
                highlightColor: root._effHigh
                surfaceColor: "#060914"
                sensitivity: root.sensitivity
                meshStyle: root.meshStyle
                wireframe: true
                bypassed: root.bypassed
            }
            materials: PrincipledMaterial {
                lighting: PrincipledMaterial.NoLighting
                vertexColorsEnabled: true
                baseColor: "#ffffff"
                opacity: root._isHoloWire ? 0.96 : 0.68
            }
        }

        // --- Reflective Dark Anodized Studio Plinth (Rectangular for Terrain) ---
        Model {
            visible: root.meshStyle === 0
            source: "#Cube"
            position: Qt.vector3d(0, -4.4, 0)
            scale: Qt.vector3d(3.52, 0.08, 2.54)
            materials: PrincipledMaterial {
                baseColor: "#090D16"
                metalness: 0.74
                roughness: 0.22
                specularAmount: 0.85
            }
        }

        // Luminous jewel front plinth accent rail (Terrain mode).
        Model {
            visible: root.meshStyle === 0
            source: "#Cube"
            position: Qt.vector3d(0, -0.3, 127.2)
            scale: Qt.vector3d(3.46, 0.014, 0.018)
            materials: PrincipledMaterial {
                baseColor: root._effLow
                metalness: 0.25
                roughness: 0.2
                emissiveFactor: Qt.vector3d(root._effLow.r * 0.75 * root._clampedGlow,
                                            root._effLow.g * 0.75 * root._clampedGlow,
                                            root._effLow.b * 0.75 * root._clampedGlow)
            }
        }

        // --- Reflective Dark Circular Acoustic Plinth (Ripple Basin mode) ---
        Model {
            visible: root.meshStyle === 1
            source: "#Cylinder"
            position: Qt.vector3d(0, -4.4, 0)
            scale: Qt.vector3d(3.26, 0.08, 3.26)
            materials: PrincipledMaterial {
                baseColor: "#090D16"
                metalness: 0.74
                roughness: 0.22
                specularAmount: 0.85
            }
        }

        // --- Subtle Architectural Studio Reference Grid on Plinth ---
        Model {
            visible: root.showGridLines || root.viz3dStyle !== 0
            position: Qt.vector3d(0, -0.2, 0)
            eulerRotation: Qt.vector3d(-90, 0, 0)
            geometry: GridGeometry {
                horizontalLines: 21
                verticalLines: 17
                horizontalStep: 17.5
                verticalStep: 16.0
            }
            materials: PrincipledMaterial {
                lighting: PrincipledMaterial.NoLighting
                baseColor: root._mix("#1e293b", root._effLow, root._isHoloWire ? 0.68 : 0.44)
                opacity: root.bypassed ? 0.14 : (root._isHoloWire ? 0.44 : (root._isSolidGrid ? 0.36 : 0.28))
            }
        }

        // --- Floating 3D Horizontal Horizon Rings (silky 88-ring TorusGeometry in XZ plane) ---
        Model {
            position: Qt.vector3d(0, -1.5, 0)
            eulerRotation: Qt.vector3d(0, root._ambientPhase * 360.0 * 0.15, 0)
            geometry: TorusGeometry {
                asynchronous: false
                rings: 88
                segments: 14
                radius: root.meshStyle === 1 ? 174.0 : 218.0
                tubeRadius: 0.80
            }
            materials: PrincipledMaterial {
                baseColor: root._effLow
                metalness: 0.3
                roughness: 0.2
                opacity: root.bypassed ? 0.16 : 0.56
                emissiveFactor: Qt.vector3d(root._effLow.r * 0.65 * root._combinedBloom,
                                            root._effLow.g * 0.65 * root._combinedBloom,
                                            root._effLow.b * 0.65 * root._combinedBloom)
            }
        }

        Model {
            position: Qt.vector3d(0, 14.0, 0)
            eulerRotation: Qt.vector3d(4, -root._ambientPhase * 360.0 * 0.10, -3)
            geometry: TorusGeometry {
                asynchronous: false
                rings: 88
                segments: 12
                radius: root.meshStyle === 1 ? 198.0 : 242.0
                tubeRadius: 0.52
            }
            materials: PrincipledMaterial {
                baseColor: root._effMidCol
                metalness: 0.3
                roughness: 0.25
                opacity: root.bypassed ? 0.10 : 0.36
                emissiveFactor: Qt.vector3d(root._effMidCol.r * 0.55 * root._combinedBloom,
                                            root._effMidCol.g * 0.55 * root._combinedBloom,
                                            root._effMidCol.b * 0.55 * root._combinedBloom)
            }
        }
    }

    // Interactive Mouse / Trackpad Orbit, Zoom & Double-Click Reset.
    MouseArea {
        id: orbitArea
        anchors.fill: parent
        hoverEnabled: true
        preventStealing: true
        acceptedButtons: Qt.LeftButton
        cursorShape: dragging ? Qt.ClosedHandCursor : Qt.OpenHandCursor

        property bool dragging: false
        property real pressX: 0.0
        property real pressY: 0.0
        property real startYaw: 0.0
        property real startPitch: 0.0

        onPressed: (mouse) => {
            pressX = mouse.x
            pressY = mouse.y
            startYaw = root._camYaw + root._idleDriftYaw
            startPitch = root._camPitch
            root._camYaw = startYaw
            root._userOrbited = true
            dragging = true
        }

        onPositionChanged: (mouse) => {
            if (!dragging)
                return
            const dx = mouse.x - pressX
            const dy = mouse.y - pressY
            root._camYaw = startYaw - dx * 0.36
            root._camPitch = Math.max(-82.0, Math.min(-6.0, startPitch - dy * 0.30))
        }

        onReleased: dragging = false
        onCanceled: dragging = false

        onDoubleClicked: {
            dragging = false
            root.resetCamera()
        }

        onWheel: (wheel) => {
            wheel.accepted = true
            const step = wheel.angleDelta.y > 0 ? -24.0 : (wheel.angleDelta.y < 0 ? 24.0 : 0.0)
            if (step === 0.0)
                return
            root._camDistance = Math.max(240.0, Math.min(680.0, root._camDistance + step))
        }
    }

    // Whisper-fine liquid-glass inner specular border.
    Rectangle {
        anchors.fill: parent
        radius: root._clampedRadius
        color: "transparent"
        border.width: 1
        border.color: orbitArea.dragging
                      ? Qt.rgba(root._effLow.r, root._effLow.g, root._effLow.b, 0.58)
                      : (orbitArea.containsMouse
                         ? Qt.rgba(root._effLow.r, root._effLow.g, root._effLow.b, 0.28)
                         : Qt.rgba(1, 1, 1, 0.07))
        Behavior on border.color { ColorAnimation { duration: 160 } }
    }

    // Top-left minimal architectural mode pill.
    Rectangle {
        id: topBadge
        anchors.left: parent.left
        anchors.top: parent.top
        anchors.leftMargin: 12
        anchors.topMargin: 10
        height: 24
        width: badgeRow.implicitWidth + 18
        radius: 12
        color: Qt.rgba(0.03, 0.04, 0.08, 0.66)
        border.width: 1
        border.color: Qt.rgba(root._effLow.r, root._effLow.g, root._effLow.b, 0.32)

        Row {
            id: badgeRow
            anchors.centerIn: parent
            spacing: 7

            Rectangle {
                width: 6
                height: 6
                radius: 3
                anchors.verticalCenter: parent.verticalCenter
                color: root.bypassed ? "#94A3B8" : root._effHigh
            }

            Text {
                anchors.verticalCenter: parent.verticalCenter
                color: "#F1F5F9"
                font.family: root.monoFont
                font.pixelSize: 10
                font.weight: Font.DemiBold
                font.letterSpacing: 0.7
                text: {
                    void root._lang
                    if (root.bypassed)
                        return qsTr("3D LANDSCAPE · BYPASS")
                    if (root._isHoloWire)
                        return root.meshStyle === 1 ? qsTr("3D HOLO RIPPLE") : qsTr("3D HOLO WIREFRAME")
                    return root.meshStyle === 1
                           ? qsTr("3D RIPPLE BASIN")
                           : qsTr("3D SONIC LANDSCAPE")
                }
            }
        }
    }

    // Top-right crisp frequency span hint (Terrain mode, roomy width).
    Rectangle {
        visible: root.meshStyle === 0 && root.width >= 480
        anchors.right: parent.right
        anchors.top: parent.top
        anchors.rightMargin: 12
        anchors.topMargin: 10
        height: 24
        width: freqSpanText.implicitWidth + 16
        radius: 12
        color: Qt.rgba(0.03, 0.04, 0.08, 0.56)
        border.width: 1
        border.color: Qt.rgba(1, 1, 1, 0.09)

        Text {
            id: freqSpanText
            anchors.centerIn: parent
            color: "#94A3B8"
            font.family: root.monoFont
            font.pixelSize: 10
            font.weight: Font.Medium
            text: "24 Hz  ·  250 Hz  ·  2.3 kHz  ·  20 kHz"
        }
    }

    // Bottom-left sleek translucent glass Camera Preset pills (Orbit | Low Flyby | Aerial).
    Rectangle {
        id: cameraBar
        anchors.left: parent.left
        anchors.bottom: parent.bottom
        anchors.leftMargin: 12
        anchors.bottomMargin: 10
        height: 26
        width: cameraRow.implicitWidth + 6
        radius: 13
        color: Qt.rgba(0.03, 0.04, 0.08, 0.72)
        border.width: 1
        border.color: Qt.rgba(1, 1, 1, 0.12)

        Row {
            id: cameraRow
            anchors.centerIn: parent
            spacing: 2

            Repeater {
                model: {
                    void root._lang
                    return [
                        { idx: 0, label: qsTr("Orbit") },
                        { idx: 1, label: qsTr("Low Flyby") },
                        { idx: 2, label: qsTr("Aerial") }
                    ]
                }

                delegate: Rectangle {
                    required property var modelData
                    readonly property bool selected: root.cameraPreset === modelData.idx
                    height: 20
                    width: presetLabel.implicitWidth + 16
                    radius: 10
                    color: selected
                           ? Qt.rgba(root._effLow.r, root._effLow.g, root._effLow.b, 0.26)
                           : (presetMouse.containsMouse ? Qt.rgba(1, 1, 1, 0.08) : "transparent")
                    border.width: selected ? 1 : 0
                    border.color: Qt.rgba(root._effLow.r, root._effLow.g, root._effLow.b, 0.58)

                    Text {
                        id: presetLabel
                        anchors.centerIn: parent
                        color: selected ? "#F8FAFC" : "#94A3B8"
                        font.family: root.sansFont
                        font.pixelSize: 10
                        font.weight: selected ? Font.DemiBold : Font.Medium
                        text: modelData.label
                    }

                    MouseArea {
                        id: presetMouse
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: root.applyCameraPreset(modelData.idx)
                    }
                }
            }
        }
    }

    // Bottom-right sleek translucent glass Mesh Style toggle (Terrain | Ripple).
    Rectangle {
        id: meshBar
        anchors.right: parent.right
        anchors.bottom: parent.bottom
        anchors.rightMargin: 12
        anchors.bottomMargin: 10
        height: 26
        width: meshRow.implicitWidth + 6
        radius: 13
        color: Qt.rgba(0.03, 0.04, 0.08, 0.72)
        border.width: 1
        border.color: Qt.rgba(1, 1, 1, 0.12)

        Row {
            id: meshRow
            anchors.centerIn: parent
            spacing: 2

            Repeater {
                model: {
                    void root._lang
                    return [
                        { idx: 0, label: qsTr("Terrain") },
                        { idx: 1, label: qsTr("Ripple") }
                    ]
                }

                delegate: Rectangle {
                    required property var modelData
                    readonly property bool selected: root.meshStyle === modelData.idx
                    height: 20
                    width: styleLabel.implicitWidth + 16
                    radius: 10
                    color: selected
                           ? Qt.rgba(root._effMidCol.r, root._effMidCol.g, root._effMidCol.b, 0.26)
                           : (styleMouse.containsMouse ? Qt.rgba(1, 1, 1, 0.08) : "transparent")
                    border.width: selected ? 1 : 0
                    border.color: Qt.rgba(root._effMidCol.r, root._effMidCol.g, root._effMidCol.b, 0.58)

                    Text {
                        id: styleLabel
                        anchors.centerIn: parent
                        color: selected ? "#F8FAFC" : "#94A3B8"
                        font.family: root.sansFont
                        font.pixelSize: 10
                        font.weight: selected ? Font.DemiBold : Font.Medium
                        text: modelData.label
                    }

                    MouseArea {
                        id: styleMouse
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: root.meshStyle = modelData.idx
                    }
                }
            }
        }
    }
}
