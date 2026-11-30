import QtQuick
import QtQuick3D
import QtQuick3D.Helpers

// Sculptural native GPU QtQuick3D Dell XPS 17 9720 Spatial Soundfield stage.
//
// Features:
// - CNC anodized-aluminum 3D Dell XPS 17 9720 laptop chassis with InfinityEdge
//   tilted display lid and pulsing twin Left/Right woofer + tweeter emitters.
// - 3D expanding translucent acoustic wavefront rings projecting toward the
//   luminous floating 55 cm Sweet Spot listener beacon.
// - Floating glowing 3D L' and R' phantom soundstage spheres sweeping wider
//   (±17.2° physical -> ±34°..±68° virtual XTC) and deeper along -Z as Stage Depth rises.
// - Emerald glowing Excursion Guard ring hugging the chassis when active.
// - Fully wired to v2.0.0 Appearance Engine: vizLow/vizMid/vizHigh, viz3dStyle
//   (0=Lit Solid, 1=Holo Wireframe, 2=Solid + Grid), viz3dBloom, glowIntensity, showGridLines.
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

    // Lifecycle, animation & Appearance Engine 3D visual controls.
    property bool active: true
    property bool animate: true
    property real animationPhase: 0.36
    property real glowIntensity: 1.0
    property real viz3dBloom: 1.0
    property int viz3dStyle: 0
    property bool showGridLines: true

    // Camera controls (driven externally by StudioSoundstage Orbit 3D mode).
    property real cameraYaw: -14.0
    property real cameraPitch: -30.0
    property real cameraDistance: 378.0

    // Palette tokens (supports independent vizLow / vizMid / vizHigh 3-stop gradient).
    property color primaryColor: "#38BDF8"
    property color secondaryColor: "#A78BFA"
    property color highlightColor: "#5EEAD4"
    property color vizLow: primaryColor
    property color vizMid: secondaryColor
    property color vizHigh: highlightColor
    property color surfaceColor: "#060914"
    property color guardColor: "#34D399"
    property int radius: 14

    // Computed Dell XPS 17 9720 virtual acoustic half-angle (degrees).
    // Physical speaker baseline at 55 cm listening distance: atan(17 cm / 55 cm) = 17.2 deg.
    readonly property real physicalHalfAngleDeg: 17.2
    readonly property real virtualHalfAngleDeg: {
        if (root.bypassed)
            return physicalHalfAngleDeg
        const xtc = Math.max(0.0, Math.min(1.0, root.spatialXtc))
        const sw = Math.max(0.0, Math.min(1.0, root.stereoWidth))
        return Math.min(72.0, physicalHalfAngleDeg + xtc * 47.8 + sw * 6.0)
    }

    // Internal normalized acoustic scalars.
    readonly property int _clampedRadius: Math.max(0, Math.min(24, root.radius))
    readonly property real _clampedGlow: Math.max(0.0, Math.min(1.5, root.glowIntensity))
    readonly property real _clampedBloom: Math.max(0.0, Math.min(1.5, root.viz3dBloom))
    readonly property real _combinedBloom: Math.min(2.0, _clampedGlow * _clampedBloom)
    readonly property bool _isHoloWire: root.viz3dStyle === 1
    readonly property bool _isSolidGrid: root.viz3dStyle === 2

    readonly property real _xtcNorm: root.bypassed ? 0.0 : Math.max(0.0, Math.min(1.0, root.spatialXtc))
    readonly property real _depthNorm: root.bypassed ? 0.0 : Math.max(0.0, Math.min(1.0, root.stageDepth / 1.5))
    readonly property real _bassNorm: root.bypassed ? 0.0 : Math.max(0.0, Math.min(1.0, root.bassDepth / 1.5))
    readonly property real _warmthNorm: root.bypassed ? 0.0 : Math.max(0.0, Math.min(1.0, root.warmthBody / 1.5))
    readonly property real _bassLive: root.bypassed ? 0.0 : Math.max(0.0, Math.min(1.4, root.bassEnergy))
    readonly property real _midLive: root.bypassed ? 0.0 : Math.max(0.0, Math.min(1.4, root.midEnergy))

    readonly property color _effPrimary: root.bypassed ? "#64748B" : root.vizLow
    readonly property color _effSecondary: root.bypassed ? "#475569" : root.vizMid
    readonly property color _effHighlight: root.bypassed ? "#CBD5E1" : root.vizHigh
    readonly property color _effGuard: root.bypassed ? "#475569" : root.guardColor

    // Acoustic stage geometry anchors (world units, +Z toward listener, -Z deep into virtual room).
    readonly property real _listenerZ: 98.0
    readonly property real _laptopZ: 10.0

    // Phantom L' / R' 3D orbital coordinates (sweeps wider with XTC and deeper along -Z with Stage Depth).
    readonly property real _visualAngleRad: {
        const deg = root.bypassed
                    ? 17.2
                    : Math.max(24.0, Math.min(68.0, 26.0 + root._xtcNorm * 42.0 + root.stereoWidth * 3.5))
        return deg * Math.PI / 180.0
    }
    readonly property real _phantomArcRadius: root.bypassed ? 98.0 : (116.0 + root._depthNorm * 88.0)
    readonly property real _phantomX: Math.sin(root._visualAngleRad) * root._phantomArcRadius * 0.92
    readonly property real _phantomZ: root._listenerZ - Math.cos(root._visualAngleRad) * root._phantomArcRadius
    readonly property real _phantomY: (root.bypassed ? 15.0 : (24.0 + root._depthNorm * 22.0))
                                      + Math.sin(root.animationPhase * Math.PI * 2.0) * (root.bypassed ? 0.4 : 2.4)

    // Woofer / tweeter pulse intensity.
    readonly property real _wooferPulse: root.bypassed ? 0.12 : (0.45 + root._bassNorm * 0.35 + root._bassLive * 0.85)
    readonly property real _tweeterPulse: root.bypassed ? 0.12 : (0.40 + root._warmthNorm * 0.30 + root._midLive * 0.80)

    function _mix(a, b, t) {
        const u = Math.max(0.0, Math.min(1.0, t))
        return Qt.rgba(a.r * (1.0 - u) + b.r * u,
                       a.g * (1.0 - u) + b.g * u,
                       a.b * (1.0 - u) + b.b * u,
                       1.0)
    }

    // Exact gimbal-lock-free quaternion aligning #Cylinder's local +Y axis to vector (dx, dy, dz).
    function _alignYTo(dx, dy, dz) {
        const len = Math.sqrt(dx * dx + dy * dy + dz * dz)
        if (len < 1e-5)
            return Qt.quaternion(1, 0, 0, 0)
        const ux = dx / len
        const uy = dy / len
        const uz = dz / len
        if (uy < -0.9995)
            return Qt.quaternion(0, 1, 0, 0)
        const qw = 1.0 + uy
        const qx = uz
        const qy = 0.0
        const qz = -ux
        const qLen = Math.sqrt(qw * qw + qx * qx + qz * qz)
        return Qt.quaternion(qw / qLen, qx / qLen, qy, qz / qLen)
    }

    function _beamLength(x0, y0, z0, x1, y1, z1) {
        const dx = x1 - x0
        const dy = y1 - y0
        const dz = z1 - z0
        return Math.sqrt(dx * dx + dy * dy + dz * dz)
    }

    implicitWidth: 580
    implicitHeight: 360
    clip: true

    // Deep obsidian optical stage chamber behind transparent View3D
    // (always keeps strong acoustic contrast even when host UI is in Light Mode).
    Rectangle {
        anchors.fill: parent
        radius: root._clampedRadius
        gradient: Gradient {
            GradientStop {
                position: 0.0
                color: Qt.rgba(Math.min(0.14, root.surfaceColor.r * 0.42) + root._effSecondary.r * 0.06,
                               Math.min(0.14, root.surfaceColor.g * 0.42) + root._effSecondary.g * 0.06,
                               Math.min(0.18, root.surfaceColor.b * 0.48) + root._effSecondary.b * 0.08,
                               0.94)
            }
            GradientStop {
                position: 0.55
                color: Qt.rgba(Math.min(0.10, root.surfaceColor.r * 0.34) + root._effPrimary.r * 0.04,
                               Math.min(0.10, root.surfaceColor.g * 0.34) + root._effPrimary.g * 0.04,
                               Math.min(0.13, root.surfaceColor.b * 0.38) + root._effPrimary.b * 0.05,
                               0.96)
            }
            GradientStop {
                position: 1.0
                color: Qt.rgba(Math.min(0.07, root.surfaceColor.r * 0.22),
                               Math.min(0.07, root.surfaceColor.g * 0.22),
                               Math.min(0.09, root.surfaceColor.b * 0.26),
                               0.98)
            }
        }
    }

    // Native Hardware GPU QtQuick3D Spatial Soundfield Viewport.
    View3D {
        id: stageView3D
        anchors.fill: parent
        visible: root.active && root.visible
        camera: stageCamera

        environment: ExtendedSceneEnvironment {
            backgroundMode: SceneEnvironment.Transparent
            tonemapMode: SceneEnvironment.TonemapModeAces
            exposure: 1.06
            antialiasingMode: SceneEnvironment.MSAA
            antialiasingQuality: SceneEnvironment.High
            specularAAEnabled: true

            glowEnabled: root._combinedBloom > 0.02 && !root.bypassed
            glowQualityHigh: false
            glowStrength: 0.48 * root._combinedBloom
            glowBloom: 0.32 * Math.min(1.35, root._clampedBloom)
            glowHDRMinimumValue: root._isHoloWire ? 0.78 : 0.90
            glowBlendMode: ExtendedSceneEnvironment.Additive

            probeExposure: 0.50
            lightProbe: Texture {
                textureData: ProceduralSkyTextureData {
                    textureQuality: ProceduralSkyTextureData.SkyTextureQualityLow
                    skyTopColor: root._mix("#10182C", root._effSecondary, 0.24)
                    skyHorizonColor: root._mix("#1E2C45", root._effPrimary, 0.30)
                    skyEnergy: 0.92
                    groundHorizonColor: "#0B101C"
                    groundBottomColor: "#04060B"
                    groundEnergy: 0.42
                    sunColor: root._mix("#F8FAFC", root._effHighlight, 0.32)
                    sunLatitude: 42
                    sunLongitude: -24
                    sunEnergy: 0.80
                }
            }
        }

        // Direct spherical orbit PerspectiveCamera (explicitly bound to View3D.camera).
        PerspectiveCamera {
            id: stageCamera
            readonly property real yawRad: root.cameraYaw * Math.PI / 180.0
            readonly property real elevRad: (-root.cameraPitch) * Math.PI / 180.0
            readonly property real horizDist: root.cameraDistance * Math.cos(elevRad)

            position: Qt.vector3d(horizDist * Math.sin(yawRad),
                                  12.0 + root.cameraDistance * Math.sin(elevRad),
                                  6.0 + horizDist * Math.cos(yawRad))
            eulerRotation: Qt.vector3d(root.cameraPitch, root.cameraYaw, 0)
            clipNear: 6.0
            clipFar: 2400.0
            fieldOfView: 42.0
        }

        // --- Studio Key & Rim Lighting Rig ---
        DirectionalLight {
            eulerRotation: Qt.vector3d(-46, -24, 0)
            color: root._mix("#F1F5F9", root._effHighlight, 0.22)
            ambientColor: Qt.rgba(root._effPrimary.r * 0.08 + 0.04,
                                  root._effPrimary.g * 0.08 + 0.045,
                                  root._effPrimary.b * 0.10 + 0.06,
                                  1.0)
            brightness: 1.25
        }

        DirectionalLight {
            eulerRotation: Qt.vector3d(-24, 148, 0)
            color: root._mix("#DBEAFE", root._effSecondary, 0.30)
            brightness: 0.55
        }

        PointLight {
            position: Qt.vector3d(0, 128, 48)
            color: root._mix("#FFFFFF", root._effHighlight, 0.22)
            brightness: 1.55
            constantFade: 1.0
            linearFade: 0.0
            quadraticFade: 0.0
        }

        // --- Reflective Obsidian Acoustic Stage Floor & Polar Coordinate Rings ---
        Model {
            source: "#Cylinder"
            position: Qt.vector3d(0, -4.0, -6)
            scale: Qt.vector3d(3.96, 0.07, 3.96)
            materials: PrincipledMaterial {
                baseColor: "#080C15"
                metalness: 0.72
                roughness: 0.24
                specularAmount: 0.85
                opacity: root._isHoloWire ? 0.45 : 1.0
            }
        }

        Model {
            visible: root.showGridLines || root.viz3dStyle !== 0
            position: Qt.vector3d(0, -0.35, -6)
            eulerRotation: Qt.vector3d(-90, 0, 0)
            geometry: GridGeometry {
                horizontalLines: 17
                verticalLines: 17
                horizontalStep: 20.0
                verticalStep: 20.0
            }
            materials: PrincipledMaterial {
                lighting: PrincipledMaterial.NoLighting
                baseColor: root._mix("#1E293B", root._effPrimary, root._isHoloWire ? 0.70 : 0.38)
                opacity: root.bypassed ? 0.12 : (root._isHoloWire ? 0.46 : (root._isSolidGrid ? 0.38 : 0.22))
            }
        }

        // Concentric horizontal acoustic range rings on the studio stage floor (XZ plane).
        Repeater3D {
            model: [86.0, 138.0, 192.0]
            delegate: Model {
                required property real modelData
                required property int index
                position: Qt.vector3d(0, 0.1, -6)
                eulerRotation: Qt.vector3d(0, 0, 0)
                geometry: TorusGeometry {
                    asynchronous: false
                    rings: 84
                    segments: 12
                    radius: modelData
                    tubeRadius: index === 2 ? 0.65 : 0.42
                }
                materials: PrincipledMaterial {
                    lighting: PrincipledMaterial.NoLighting
                    baseColor: index === 1 ? root._effSecondary : root._effPrimary
                    opacity: root.bypassed
                             ? 0.12
                             : ((root._isHoloWire || root._isSolidGrid) ? 0.48 : (index === 2 ? 0.38 : 0.24))
                }
            }
        }

        // --- 3D Expanding Translucent Horizontal Acoustic Wavefront Rings ---
        Repeater3D {
            model: 4
            delegate: Model {
                required property int index
                readonly property real phase: (root.animationPhase + index * 0.25) % 1.0
                readonly property real expandScale: 0.44 + phase * (1.10 + root._xtcNorm * 0.48)
                readonly property real ringOpacity: root.bypassed
                                                    ? 0.04
                                                    : Math.sin(phase * Math.PI) * (0.48 + root._midLive * 0.18)
                readonly property color ringColor: root._mix(root._effPrimary, root._effSecondary, phase)

                position: Qt.vector3d(0,
                                      5.0 + phase * (14.0 + root._depthNorm * 14.0),
                                      root._laptopZ + 4.0 + phase * (34.0 - root._depthNorm * 40.0))
                eulerRotation: Qt.vector3d(phase * -8.0, 0, 0)
                scale: Qt.vector3d(expandScale, 1.0, expandScale * (0.86 + root._depthNorm * 0.28))

                geometry: TorusGeometry {
                    asynchronous: false
                    rings: 80
                    segments: 12
                    radius: 80.0
                    tubeRadius: root._isHoloWire ? 0.95 : 0.78
                }
                materials: PrincipledMaterial {
                    baseColor: ringColor
                    metalness: 0.2
                    roughness: 0.25
                    opacity: ringOpacity
                    emissiveFactor: Qt.vector3d(ringColor.r * 0.75 * root._combinedBloom,
                                                ringColor.g * 0.75 * root._combinedBloom,
                                                ringColor.b * 0.75 * root._combinedBloom)
                }
            }
        }

        // --- Emerald Glowing Excursion Guard Protective Horizontal Chassis Ring ---
        Model {
            visible: root.excursionGuard && !root.bypassed
            position: Qt.vector3d(0, 1.8, root._laptopZ)
            eulerRotation: Qt.vector3d(0, 0, 0)
            scale: {
                const pulse = 1.0 + root._bassLive * 0.036
                return Qt.vector3d(1.12 * pulse, 1.0, 0.80 * pulse)
            }
            geometry: TorusGeometry {
                asynchronous: false
                rings: 80
                segments: 14
                radius: 62.0
                tubeRadius: 1.15
            }
            materials: PrincipledMaterial {
                baseColor: root._effGuard
                metalness: 0.30
                roughness: 0.18
                opacity: 0.92
                emissiveFactor: Qt.vector3d(root._effGuard.r * (0.78 + root._bassLive * 0.35) * root._combinedBloom,
                                            root._effGuard.g * (0.78 + root._bassLive * 0.35) * root._combinedBloom,
                                            root._effGuard.b * (0.78 + root._bassLive * 0.35) * root._combinedBloom)
            }
        }

        Model {
            visible: root.excursionGuard && !root.bypassed
            position: Qt.vector3d(0, 0.7, root._laptopZ)
            eulerRotation: Qt.vector3d(0, 0, 0)
            scale: Qt.vector3d(1.22, 1.0, 0.88)
            geometry: TorusGeometry {
                asynchronous: false
                rings: 76
                segments: 10
                radius: 62.0
                tubeRadius: 0.52
            }
            materials: PrincipledMaterial {
                lighting: PrincipledMaterial.NoLighting
                baseColor: root._effGuard
                opacity: 0.32 + root._bassLive * 0.14
            }
        }

        // --- Sculpted 3D Dell XPS 17 9720 Anodized-Aluminum Laptop ---
        Node {
            id: xps17Chassis
            position: Qt.vector3d(0, 0, root._laptopZ)

            // CNC Machined Anodized-Aluminum Base Unibody (374x248mm true 17" proportion).
            Model {
                source: "#Cube"
                position: Qt.vector3d(0, 2.3, 0)
                scale: Qt.vector3d(0.98, 0.044, 0.64)
                materials: PrincipledMaterial {
                    baseColor: root._isHoloWire ? root._mix("#162238", root._effPrimary, 0.35) : "#464F5E"
                    metalness: 0.80
                    roughness: 0.24
                    specularAmount: 0.92
                    clearcoatAmount: 0.25
                    clearcoatRoughnessAmount: 0.22
                    opacity: root._isHoloWire ? 0.58 : 1.0
                    emissiveFactor: root._isHoloWire
                                    ? Qt.vector3d(root._effPrimary.r * 0.24, root._effPrimary.g * 0.24, root._effPrimary.b * 0.24)
                                    : Qt.vector3d(0, 0, 0)
                }
            }

            // Diamond-cut bright chamfer front edge lip.
            Model {
                source: "#Cube"
                position: Qt.vector3d(0, 2.6, 32.1)
                scale: Qt.vector3d(0.96, 0.012, 0.008)
                materials: PrincipledMaterial {
                    baseColor: root._isHoloWire ? root._effHighlight : "#CBD5E1"
                    metalness: 0.88
                    roughness: 0.16
                    emissiveFactor: root._isHoloWire
                                    ? Qt.vector3d(root._effHighlight.r * 0.6, root._effHighlight.g * 0.6, root._effHighlight.b * 0.6)
                                    : Qt.vector3d(0, 0, 0)
                }
            }

            // Signature XPS Carbon-Fiber Palmrest & Deck Inlay.
            Model {
                source: "#Cube"
                position: Qt.vector3d(0, 4.55, 0.4)
                scale: Qt.vector3d(0.93, 0.006, 0.59)
                materials: PrincipledMaterial {
                    baseColor: "#151922"
                    metalness: 0.30
                    roughness: 0.52
                    opacity: root._isHoloWire ? 0.50 : 1.0
                }
            }

            // Recessed Chiclet Keyboard Well.
            Model {
                source: "#Cube"
                position: Qt.vector3d(0, 4.88, -7.2)
                scale: Qt.vector3d(0.62, 0.006, 0.26)
                materials: PrincipledMaterial {
                    baseColor: "#0B0E15"
                    metalness: 0.22
                    roughness: 0.60
                }
            }

            // Precision Smoked-Glass Touchpad.
            Model {
                source: "#Cube"
                position: Qt.vector3d(0, 4.88, 16.4)
                scale: Qt.vector3d(0.28, 0.005, 0.175)
                materials: PrincipledMaterial {
                    baseColor: "#1D2432"
                    metalness: 0.55
                    roughness: 0.14
                    clearcoatAmount: 0.40
                }
            }

            // --- Twin Left & Right XPS 17 Up-Firing Tweeter Emitters ---
            Model {
                source: "#Cube"
                position: Qt.vector3d(-38.5, 5.05, -7.2)
                scale: Qt.vector3d(0.082, 0.010, 0.27)
                materials: PrincipledMaterial {
                    baseColor: root._effPrimary
                    metalness: 0.35
                    roughness: 0.22
                    emissiveFactor: Qt.vector3d(root._effPrimary.r * root._tweeterPulse * 1.15 * root._combinedBloom,
                                                root._effPrimary.g * root._tweeterPulse * 1.15 * root._combinedBloom,
                                                root._effPrimary.b * root._tweeterPulse * 1.15 * root._combinedBloom)
                }
            }

            Model {
                source: "#Cube"
                position: Qt.vector3d(38.5, 5.05, -7.2)
                scale: Qt.vector3d(0.082, 0.010, 0.27)
                materials: PrincipledMaterial {
                    baseColor: root._effSecondary
                    metalness: 0.35
                    roughness: 0.22
                    emissiveFactor: Qt.vector3d(root._effSecondary.r * root._tweeterPulse * 1.15 * root._combinedBloom,
                                                root._effSecondary.g * root._tweeterPulse * 1.15 * root._combinedBloom,
                                                root._effSecondary.b * root._tweeterPulse * 1.15 * root._combinedBloom)
                }
            }

            // --- Twin Left & Right XPS 17 Woofer Acoustic Emitters (Pulse with bassEnergy) ---
            Repeater3D {
                model: [-1, 1]
                delegate: Node {
                    required property int modelData
                    readonly property color emitCol: modelData < 0 ? root._effPrimary : root._effSecondary
                    position: Qt.vector3d(modelData * 38.5, 5.15, 13.5)

                    Model {
                        source: "#Cylinder"
                        scale: {
                            const s = 0.095 + root._bassLive * 0.022
                            return Qt.vector3d(s, 0.010, s)
                        }
                        materials: PrincipledMaterial {
                            baseColor: emitCol
                            metalness: 0.25
                            roughness: 0.18
                            emissiveFactor: Qt.vector3d(emitCol.r * root._wooferPulse * 1.25 * root._combinedBloom,
                                                        emitCol.g * root._wooferPulse * 1.25 * root._combinedBloom,
                                                        emitCol.b * root._wooferPulse * 1.25 * root._combinedBloom)
                        }
                    }

                    Model {
                        position: Qt.vector3d(0, 0.8 + root._bassLive * 2.2, 0)
                        eulerRotation: Qt.vector3d(0, 0, 0)
                        scale: {
                            const s = 1.0 + root._bassLive * 0.28
                            return Qt.vector3d(s, 1.0, s)
                        }
                        geometry: TorusGeometry {
                            asynchronous: false
                            rings: 48
                            segments: 12
                            radius: 7.4
                            tubeRadius: 0.62
                        }
                        materials: PrincipledMaterial {
                            baseColor: root._effHighlight
                            opacity: root.bypassed ? 0.15 : 0.86
                            emissiveFactor: Qt.vector3d(root._effHighlight.r * root._wooferPulse * 0.72 * root._combinedBloom,
                                                        root._effHighlight.g * root._wooferPulse * 0.72 * root._combinedBloom,
                                                        root._effHighlight.b * root._wooferPulse * 0.72 * root._combinedBloom)
                        }
                    }
                }
            }

            // --- InfinityEdge 17" Tilted Display Lid ---
            Node {
                position: Qt.vector3d(0, 4.5, -31.5)
                eulerRotation: Qt.vector3d(-16, 0, 0)

                Model {
                    source: "#Cube"
                    position: Qt.vector3d(0, 31.0, 0)
                    scale: Qt.vector3d(0.98, 0.62, 0.018)
                    materials: PrincipledMaterial {
                        baseColor: root._isHoloWire ? root._mix("#162238", root._effSecondary, 0.35) : "#424B5A"
                        metalness: 0.78
                        roughness: 0.25
                        specularAmount: 0.90
                        opacity: root._isHoloWire ? 0.52 : 1.0
                    }
                }

                Model {
                    source: "#Cube"
                    position: Qt.vector3d(0, 31.0, 1.05)
                    scale: Qt.vector3d(0.94, 0.58, 0.006)
                    materials: PrincipledMaterial {
                        baseColor: root._mix("#080D18", root._effPrimary, 0.10)
                        metalness: 0.35
                        roughness: 0.12
                        clearcoatAmount: 0.50
                        opacity: root._isHoloWire ? 0.56 : 1.0
                        emissiveFactor: Qt.vector3d(root._effPrimary.r * 0.12,
                                                    root._effPrimary.g * 0.12,
                                                    root._effPrimary.b * 0.16)
                    }
                }

                Model {
                    source: "#Cube"
                    position: Qt.vector3d(0, 26.0, 1.5)
                    scale: Qt.vector3d(0.56 + root._bassLive * 0.14, 0.018 + root._midLive * 0.014, 0.004)
                    materials: PrincipledMaterial {
                        baseColor: root._effHighlight
                        emissiveFactor: Qt.vector3d(root._effPrimary.r * 0.85 * root._combinedBloom,
                                                    root._effPrimary.g * 0.85 * root._combinedBloom,
                                                    root._effPrimary.b * 0.85 * root._combinedBloom)
                    }
                }
            }
        }

        // --- Luminous Floating 55 cm Sweet Spot Listener Beacon ---
        Node {
            id: listenerBeacon
            position: Qt.vector3d(0, 0, root._listenerZ)

            Model {
                position: Qt.vector3d(0, 0.5, 0)
                eulerRotation: Qt.vector3d(0, 0, 0)
                geometry: TorusGeometry {
                    asynchronous: false
                    rings: 64
                    segments: 12
                    radius: 17.5
                    tubeRadius: 0.72
                }
                materials: PrincipledMaterial {
                    baseColor: root._effHighlight
                    opacity: root.bypassed ? 0.25 : 0.88
                    emissiveFactor: Qt.vector3d(root._effHighlight.r * 0.68 * root._combinedBloom,
                                                root._effHighlight.g * 0.68 * root._combinedBloom,
                                                root._effHighlight.b * 0.68 * root._combinedBloom)
                }
            }

            Model {
                source: "#Cylinder"
                position: Qt.vector3d(0, 7.0, 0)
                scale: Qt.vector3d(0.014, 0.13, 0.014)
                materials: PrincipledMaterial {
                    lighting: PrincipledMaterial.NoLighting
                    baseColor: root._effHighlight
                    opacity: 0.50
                }
            }

            Model {
                source: "#Sphere"
                position: Qt.vector3d(0, 14.5, 0)
                scale: Qt.vector3d(0.13, 0.13, 0.13)
                materials: PrincipledMaterial {
                    baseColor: root._effHighlight
                    metalness: 0.35
                    roughness: 0.18
                    clearcoatAmount: 0.50
                    emissiveFactor: Qt.vector3d(root._effHighlight.r * 0.58 * root._combinedBloom,
                                                root._effHighlight.g * 0.58 * root._combinedBloom,
                                                root._effHighlight.b * 0.58 * root._combinedBloom)
                }
            }

            Model {
                position: Qt.vector3d(0, 14.5, 0)
                eulerRotation: Qt.vector3d(22, root.animationPhase * 360.0 * 0.5, 14)
                geometry: TorusGeometry {
                    asynchronous: false
                    rings: 56
                    segments: 12
                    radius: 11.5
                    tubeRadius: 0.48
                }
                materials: PrincipledMaterial {
                    baseColor: root._effPrimary
                    opacity: 0.74
                    emissiveFactor: Qt.vector3d(root._effPrimary.r * 0.62 * root._combinedBloom,
                                                root._effPrimary.g * 0.62 * root._combinedBloom,
                                                root._effPrimary.b * 0.62 * root._combinedBloom)
                }
            }
        }

        // --- Floating Glowing 3D L' and R' Phantom Soundstage Spheres ---
        Repeater3D {
            model: [-1, 1]
            delegate: Node {
                required property int modelData
                readonly property real sx: modelData * root._phantomX
                readonly property real sy: root._phantomY
                readonly property real sz: root._phantomZ
                readonly property color orbCol: modelData < 0 ? root._effPrimary : root._effSecondary
                readonly property real pulse: root.bypassed ? 0.15 : (0.62 + root._bassLive * 0.24 + root._midLive * 0.18)

                Node {
                    position: Qt.vector3d(sx, sy, sz)

                    PointLight {
                        color: orbCol
                        brightness: root.bypassed ? 0.20 : ((1.10 + root._midLive * 0.75) * (0.72 + 0.30 * root._clampedGlow))
                        constantFade: 1.0
                        linearFade: 0.0
                        quadraticFade: 0.0
                    }

                    Model {
                        source: "#Sphere"
                        scale: {
                            const s = root.bypassed ? 0.15 : (0.20 + root._bassLive * 0.036 + root._xtcNorm * 0.028)
                            return Qt.vector3d(s, s, s)
                        }
                        materials: PrincipledMaterial {
                            baseColor: orbCol
                            metalness: 0.38
                            roughness: 0.18
                            clearcoatAmount: 0.55
                            emissiveFactor: Qt.vector3d(orbCol.r * pulse * 0.65 * root._combinedBloom,
                                                        orbCol.g * pulse * 0.65 * root._combinedBloom,
                                                        orbCol.b * pulse * 0.65 * root._combinedBloom)
                        }
                    }

                    Model {
                        eulerRotation: Qt.vector3d(26,
                                                   modelData * (32 + root.animationPhase * 360.0),
                                                   18 * modelData)
                        geometry: TorusGeometry {
                            asynchronous: false
                            rings: 56
                            segments: 12
                            radius: 17.5
                            tubeRadius: 0.62
                        }
                        materials: PrincipledMaterial {
                            baseColor: root._effHighlight
                            metalness: 0.35
                            roughness: 0.18
                            opacity: root.bypassed ? 0.20 : 0.88
                            emissiveFactor: Qt.vector3d(root._effHighlight.r * 0.68 * root._combinedBloom,
                                                        root._effHighlight.g * 0.68 * root._combinedBloom,
                                                        root._effHighlight.b * 0.68 * root._combinedBloom)
                        }
                    }

                    Model {
                        eulerRotation: Qt.vector3d(-32,
                                                   -modelData * (18 + root.animationPhase * 360.0 * 0.5),
                                                   -24 * modelData)
                        geometry: TorusGeometry {
                            asynchronous: false
                            rings: 56
                            segments: 10
                            radius: 23.0
                            tubeRadius: 0.40
                        }
                        materials: PrincipledMaterial {
                            baseColor: orbCol
                            opacity: root.bypassed ? 0.10 : 0.52
                            emissiveFactor: Qt.vector3d(orbCol.r * 0.58 * root._combinedBloom,
                                                        orbCol.g * 0.58 * root._combinedBloom,
                                                        orbCol.b * 0.58 * root._combinedBloom)
                        }
                    }
                }

                Model {
                    source: "#Cylinder"
                    position: Qt.vector3d(sx, sy * 0.5, sz)
                    scale: Qt.vector3d(0.012, Math.max(0.02, sy / 100.0), 0.012)
                    materials: PrincipledMaterial {
                        lighting: PrincipledMaterial.NoLighting
                        baseColor: orbCol
                        opacity: root.bypassed ? 0.15 : 0.44
                    }
                }

                Model {
                    position: Qt.vector3d(sx, 0.35, sz)
                    eulerRotation: Qt.vector3d(0, 0, 0)
                    geometry: TorusGeometry {
                        asynchronous: false
                        rings: 56
                        segments: 12
                        radius: 13.5
                        tubeRadius: 0.58
                    }
                    materials: PrincipledMaterial {
                        baseColor: orbCol
                        opacity: root.bypassed ? 0.16 : 0.68
                        emissiveFactor: Qt.vector3d(orbCol.r * 0.60 * root._combinedBloom,
                                                    orbCol.g * 0.60 * root._combinedBloom,
                                                    orbCol.b * 0.60 * root._combinedBloom)
                    }
                }

                // Acoustic stereo sightline beam connecting 55 cm Sweet Spot -> L' / R'.
                Model {
                    readonly property real len: root._beamLength(0, 14.0, root._listenerZ, sx, sy, sz)
                    source: "#Cylinder"
                    position: Qt.vector3d(sx * 0.5, (14.0 + sy) * 0.5, (root._listenerZ + sz) * 0.5)
                    rotation: root._alignYTo(sx, sy - 14.0, sz - root._listenerZ)
                    scale: Qt.vector3d(0.016, len / 100.0, 0.016)
                    materials: PrincipledMaterial {
                        lighting: PrincipledMaterial.NoLighting
                        baseColor: orbCol
                        opacity: root.bypassed ? 0.18 : (root._isHoloWire ? 0.68 : 0.48)
                    }
                }
            }
        }

        // --- 3D Phantom Soundstage Horizon Constellation Arc connecting L' -> Center -> R' ---
        Repeater3D {
            model: 13
            delegate: Model {
                required property int index
                readonly property real t: (index + 1) / 14.0
                readonly property real u: (t - 0.5) * 2.0
                readonly property real archLift: (1.0 - u * u)
                readonly property color beadCol: root._mix(root._effPrimary, root._effSecondary, t)

                source: "#Sphere"
                position: Qt.vector3d(u * root._phantomX,
                                      root._phantomY + archLift * (10.0 + root._depthNorm * 14.0),
                                      root._phantomZ - archLift * (18.0 + root._depthNorm * 26.0))
                scale: {
                    const s = root.bypassed ? 0.025 : (0.042 + archLift * 0.024)
                    return Qt.vector3d(s, s, s)
                }
                materials: PrincipledMaterial {
                    baseColor: beadCol
                    opacity: root.bypassed ? 0.22 : (0.55 + archLift * 0.35)
                    emissiveFactor: Qt.vector3d(beadCol.r * 1.15 * root._combinedBloom,
                                                beadCol.g * 1.15 * root._combinedBloom,
                                                beadCol.b * 1.15 * root._combinedBloom)
                }
            }
        }
    }
}
