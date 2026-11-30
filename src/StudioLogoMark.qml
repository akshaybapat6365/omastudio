import QtQuick
import QtQuick.Shapes

// Iconic luminous sculpted acoustic-aperture brand mark for Studio Audio (`omastudio`),
// synchronized 1:1 with `pkgbuild/omastudio.svg` and rendered 100% on GPU via Rectangle +
// QtQuick.Shapes CurveRenderer (zero Canvas CPU repaints). Adapts live to StudioPalette,
// Corner Roundness, Glow Intensity, Bypass state, and live audio energy via pure GPU transforms.
Item {
    id: root

    implicitWidth: 32
    implicitHeight: 32

    // Pass a StudioPalette instance via `studioPalette`, or bind individual colors directly.
    // (Named `studioPalette` rather than `palette` to avoid shadowing Qt 6's built-in Item.palette.)
    property var studioPalette: null
    property color tileColor: studioPalette ? Qt.darker(studioPalette.surface, 1.45) : "#110D0B"
    property color borderColor: studioPalette ? studioPalette.border : "#443227"
    property color primaryColor: studioPalette ? studioPalette.primary : "#D9793E"
    property color secondaryColor: studioPalette ? studioPalette.secondary : "#FDE08D"
    property color highlightColor: studioPalette ? studioPalette.highlight : "#FFF6D6"
    property real glowIntensity: (studioPalette && studioPalette.glowIntensity !== undefined)
                                 ? studioPalette.glowIntensity : 1.0

    // Optional live energy (0.0..1.0) for a restrained luminous breathing pulse in the wave crest.
    property real energy: 0.0
    property bool bypassed: false

    // Tile corner radius: -1 adapts cleanly from studioPalette.controlRadius (or ~23.5% squircle);
    // >= 0 sets an explicit pixel radius override.
    property int cornerRadius: -1
    property bool showTile: true

    readonly property real _sz: Math.max(4.0, Math.min(width, height))
    readonly property real _s: _sz / 64.0
    readonly property real _ox: (width - _sz) * 0.5
    readonly property real _oy: (height - _sz) * 0.5
    readonly property real _clampedEnergy: Math.max(0.0, Math.min(1.0, energy))
    readonly property real _e: bypassed ? 0.0 : _clampedEnergy
    readonly property real _alphaScale: bypassed ? 0.46 : 1.0
    readonly property real _glow: Math.max(0.0, Math.min(1.5, glowIntensity))
    readonly property real _effectiveRadius: {
        const maxR = _sz * 0.34
        if (cornerRadius >= 0)
            return Math.min(maxR, cornerRadius)
        if (studioPalette && studioPalette.controlRadius !== undefined) {
            // Respect sharp 0px or custom rounding from Appearance Studio while keeping default ~23.5% squircle.
            const cr = studioPalette.controlRadius
            if (cr <= 0)
                return 0
            return Math.min(maxR, Math.max(1, Math.round(cr * (_sz / 44.0))))
        }
        return Math.min(maxR, _sz * 0.235)
    }

    Item {
        id: markBox
        x: root._ox
        y: root._oy
        width: root._sz
        height: root._sz

        // 1. Machined obsidian smoked-glass tile with subtle concave sheen & Fresnel jewel rim.
        Rectangle {
            id: tileRect
            visible: root.showTile
            anchors.fill: parent
            anchors.margins: 1.0 * root._s
            radius: root._effectiveRadius
            antialiasing: true
            clip: true
            gradient: Gradient {
                orientation: Gradient.Vertical
                GradientStop { position: 0.00; color: Qt.lighter(root.tileColor, 1.50) }
                GradientStop { position: 0.44; color: root.tileColor }
                GradientStop { position: 1.00; color: Qt.darker(root.tileColor, 1.55) }
            }
            border.width: Math.max(1.0, 1.45 * root._s)
            border.color: Qt.rgba(
                root.primaryColor.r * 0.55 + root.secondaryColor.r * 0.45,
                root.primaryColor.g * 0.55 + root.secondaryColor.g * 0.45,
                root.primaryColor.b * 0.55 + root.secondaryColor.b * 0.45,
                0.56 * root._alphaScale
            )

            // Concave upper smoked-glass specular sheen.
            Rectangle {
                anchors.top: parent.top
                anchors.left: parent.left
                anchors.right: parent.right
                height: parent.height * 0.48
                radius: parent.radius
                gradient: Gradient {
                    GradientStop { position: 0.00; color: Qt.rgba(1.0, 1.0, 1.0, 0.12 * root._alphaScale) }
                    GradientStop {
                        position: 0.48
                        color: Qt.rgba(root.secondaryColor.r, root.secondaryColor.g, root.secondaryColor.b, 0.04 * root._alphaScale)
                    }
                    GradientStop { position: 1.00; color: "transparent" }
                }
            }

            // Delicate recessed inner top glass hairline.
            Rectangle {
                anchors.fill: parent
                anchors.margins: Math.max(1.0, 1.3 * root._s)
                radius: Math.max(0, parent.radius - 1)
                color: "transparent"
                border.width: 0.75
                border.color: Qt.rgba(1.0, 1.0, 1.0, 0.08 * root._alphaScale)
            }
        }

        // 2. Luminous centered acoustic core aura (GPU radial gradient; opacity breathes with energy).
        Shape {
            anchors.fill: parent
            preferredRendererType: Shape.CurveRenderer
            visible: root._glow > 0.01
            opacity: Math.min(1.3, (0.85 + root._e * 0.45) * root._alphaScale * root._glow)

            ShapePath {
                strokeColor: "transparent"
                strokeWidth: 0
                fillGradient: RadialGradient {
                    centerX: 32.0 * root._s
                    centerY: 32.0 * root._s
                    centerRadius: 25.0 * root._s
                    focalX: 32.0 * root._s
                    focalY: 32.0 * root._s
                    GradientStop { position: 0.00; color: Qt.rgba(root.primaryColor.r, root.primaryColor.g, root.primaryColor.b, 0.34) }
                    GradientStop { position: 0.46; color: Qt.rgba(root.secondaryColor.r, root.secondaryColor.g, root.secondaryColor.b, 0.14) }
                    GradientStop { position: 0.78; color: Qt.rgba(root.primaryColor.r, root.primaryColor.g, root.primaryColor.b, 0.03) }
                    GradientStop { position: 1.00; color: "transparent" }
                }
                PathAngleArc {
                    moveToStart: true
                    centerX: 32.0 * root._s
                    centerY: 32.0 * root._s
                    radiusX: 25.0 * root._s
                    radiusY: 25.0 * root._s
                    startAngle: 0
                    sweepAngle: 360
                }
            }
        }

        // 3 & 4. Twin concentric machined transducer rings + deep recessed diaphragm cavity.
        Shape {
            anchors.fill: parent
            preferredRendererType: Shape.CurveRenderer

            // Recessed shadow groove beneath outer ring.
            ShapePath {
                fillColor: "transparent"
                strokeColor: Qt.rgba(0.0, 0.0, 0.0, 0.50)
                strokeWidth: Math.max(1.2, 2.4 * root._s)
                PathAngleArc {
                    moveToStart: true
                    centerX: 32.0 * root._s
                    centerY: 32.5 * root._s
                    radiusX: 22.8 * root._s
                    radiusY: 22.8 * root._s
                    startAngle: 0
                    sweepAngle: 360
                }
            }

            // Outer precision transducer surround (Ring 1: r = 22.8).
            ShapePath {
                fillColor: "transparent"
                strokeWidth: Math.max(0.9, 1.55 * root._s)
                strokeGradient: LinearGradient {
                    x1: 10.0 * root._s; y1: 8.0 * root._s
                    x2: 54.0 * root._s; y2: 56.0 * root._s
                    GradientStop { position: 0.00; color: Qt.rgba(root.highlightColor.r, root.highlightColor.g, root.highlightColor.b, 0.84 * root._alphaScale) }
                    GradientStop { position: 0.32; color: Qt.rgba(root.secondaryColor.r, root.secondaryColor.g, root.secondaryColor.b, 0.80 * root._alphaScale) }
                    GradientStop { position: 0.66; color: Qt.rgba(root.primaryColor.r, root.primaryColor.g, root.primaryColor.b, 0.86 * root._alphaScale) }
                    GradientStop { position: 1.00; color: Qt.rgba(root.primaryColor.r * 0.45, root.primaryColor.g * 0.45, root.primaryColor.b * 0.45, 0.62 * root._alphaScale) }
                }
                PathAngleArc {
                    moveToStart: true
                    centerX: 32.0 * root._s
                    centerY: 32.0 * root._s
                    radiusX: 22.8 * root._s
                    radiusY: 22.8 * root._s
                    startAngle: 0
                    sweepAngle: 360
                }
            }

            // Deep recessed inner acoustic aperture (Ring 2: r = 16.0).
            ShapePath {
                strokeWidth: Math.max(1.0, 1.95 * root._s)
                fillGradient: RadialGradient {
                    centerX: 32.0 * root._s
                    centerY: 32.0 * root._s
                    centerRadius: 16.2 * root._s
                    focalX: 29.0 * root._s
                    focalY: 27.0 * root._s
                    GradientStop { position: 0.00; color: Qt.rgba(root.primaryColor.r, root.primaryColor.g, root.primaryColor.b, 0.18 * root._alphaScale) }
                    GradientStop { position: 0.56; color: Qt.rgba(0.04, 0.032, 0.03, 0.86) }
                    GradientStop { position: 1.00; color: Qt.rgba(0.015, 0.012, 0.012, 0.96) }
                }
                strokeGradient: LinearGradient {
                    x1: 16.0 * root._s; y1: 14.0 * root._s
                    x2: 48.0 * root._s; y2: 50.0 * root._s
                    GradientStop { position: 0.00; color: Qt.rgba(root.highlightColor.r, root.highlightColor.g, root.highlightColor.b, 0.96 * root._alphaScale) }
                    GradientStop { position: 0.36; color: Qt.rgba(root.secondaryColor.r, root.secondaryColor.g, root.secondaryColor.b, 0.94 * root._alphaScale) }
                    GradientStop { position: 0.72; color: Qt.rgba(root.primaryColor.r, root.primaryColor.g, root.primaryColor.b, 0.92 * root._alphaScale) }
                    GradientStop { position: 1.00; color: Qt.rgba(root.primaryColor.r * 0.52, root.primaryColor.g * 0.52, root.primaryColor.b * 0.52, 0.72 * root._alphaScale) }
                }
                PathAngleArc {
                    moveToStart: true
                    centerX: 32.0 * root._s
                    centerY: 32.0 * root._s
                    radiusX: 16.0 * root._s
                    radiusY: 16.0 * root._s
                    startAngle: 0
                    sweepAngle: 360
                }
            }
        }

        // Precision 12-o'clock & 6-o'clock micro calibration notches.
        Rectangle {
            x: 32.0 * root._s - width * 0.5
            y: 6.8 * root._s
            width: Math.max(1.0, 1.25 * root._s)
            height: Math.max(1.5, 2.8 * root._s)
            radius: width * 0.5
            color: Qt.rgba(root.secondaryColor.r, root.secondaryColor.g, root.secondaryColor.b, 0.58 * root._alphaScale)
        }
        Rectangle {
            x: 32.0 * root._s - width * 0.5
            y: 54.4 * root._s
            width: Math.max(1.0, 1.25 * root._s)
            height: Math.max(1.5, 2.8 * root._s)
            radius: width * 0.5
            color: Qt.rgba(root.secondaryColor.r, root.secondaryColor.g, root.secondaryColor.b, 0.58 * root._alphaScale)
        }

        // 5. Glowing harmonic wave crest (GPU CurveRenderer + pure GPU Scale pulse on live energy).
        Item {
            id: waveLayer
            anchors.fill: parent
            transform: Scale {
                origin.x: waveLayer.width * 0.5
                origin.y: waveLayer.height * 0.5
                xScale: 1.0
                yScale: 1.0 + root._e * 0.13
            }

            // Optical bloom behind harmonic crest.
            Shape {
                anchors.fill: parent
                preferredRendererType: Shape.CurveRenderer
                visible: root._glow > 0.01
                opacity: Math.min(1.3, (0.9 + root._e * 0.35) * root._alphaScale * root._glow)

                ShapePath {
                    fillColor: "transparent"
                    strokeColor: Qt.rgba(root.primaryColor.r, root.primaryColor.g, root.primaryColor.b, 0.16)
                    strokeWidth: Math.max(2.6, 7.2 * root._s)
                    capStyle: ShapePath.RoundCap
                    joinStyle: ShapePath.RoundJoin
                    startX: 15.0 * root._s; startY: 32.0 * root._s
                    PathCubic {
                        control1X: 18.2 * root._s; control1Y: 32.0 * root._s
                        control2X: 19.5 * root._s; control2Y: 37.6 * root._s
                        x: 22.3 * root._s; y: 37.6 * root._s
                    }
                    PathCubic {
                        control1X: 25.3 * root._s; control1Y: 37.6 * root._s
                        control2X: 27.8 * root._s; control2Y: 20.2 * root._s
                        x: 32.0 * root._s; y: 20.2 * root._s
                    }
                    PathCubic {
                        control1X: 36.2 * root._s; control1Y: 20.2 * root._s
                        control2X: 38.7 * root._s; control2Y: 37.6 * root._s
                        x: 41.7 * root._s; y: 37.6 * root._s
                    }
                    PathCubic {
                        control1X: 44.5 * root._s; control1Y: 37.6 * root._s
                        control2X: 45.8 * root._s; control2Y: 32.0 * root._s
                        x: 49.0 * root._s; y: 32.0 * root._s
                    }
                }

                ShapePath {
                    fillColor: "transparent"
                    strokeColor: Qt.rgba(root.secondaryColor.r, root.secondaryColor.g, root.secondaryColor.b, 0.32)
                    strokeWidth: Math.max(1.8, 3.8 * root._s)
                    capStyle: ShapePath.RoundCap
                    joinStyle: ShapePath.RoundJoin
                    startX: 15.0 * root._s; startY: 32.0 * root._s
                    PathCubic {
                        control1X: 18.2 * root._s; control1Y: 32.0 * root._s
                        control2X: 19.5 * root._s; control2Y: 37.6 * root._s
                        x: 22.3 * root._s; y: 37.6 * root._s
                    }
                    PathCubic {
                        control1X: 25.3 * root._s; control1Y: 37.6 * root._s
                        control2X: 27.8 * root._s; control2Y: 20.2 * root._s
                        x: 32.0 * root._s; y: 20.2 * root._s
                    }
                    PathCubic {
                        control1X: 36.2 * root._s; control1Y: 20.2 * root._s
                        control2X: 38.7 * root._s; control2Y: 37.6 * root._s
                        x: 41.7 * root._s; y: 37.6 * root._s
                    }
                    PathCubic {
                        control1X: 44.5 * root._s; control1Y: 37.6 * root._s
                        control2X: 45.8 * root._s; control2Y: 32.0 * root._s
                        x: 49.0 * root._s; y: 32.0 * root._s
                    }
                }
            }

            // Main luminous metallic harmonic crest + crisp white-hot specular filament.
            Shape {
                anchors.fill: parent
                preferredRendererType: Shape.CurveRenderer

                ShapePath {
                    fillColor: "transparent"
                    strokeWidth: Math.max(1.25, 2.55 * root._s)
                    capStyle: ShapePath.RoundCap
                    joinStyle: ShapePath.RoundJoin
                    strokeGradient: LinearGradient {
                        x1: 15.0 * root._s; y1: 32.0 * root._s
                        x2: 49.0 * root._s; y2: 32.0 * root._s
                        GradientStop { position: 0.00; color: Qt.rgba(root.primaryColor.r, root.primaryColor.g, root.primaryColor.b, 0.96 * root._alphaScale) }
                        GradientStop { position: 0.26; color: Qt.rgba(root.secondaryColor.r, root.secondaryColor.g, root.secondaryColor.b, 0.99 * root._alphaScale) }
                        GradientStop { position: 0.50; color: Qt.rgba(root.highlightColor.r, root.highlightColor.g, root.highlightColor.b, 1.00 * root._alphaScale) }
                        GradientStop { position: 0.74; color: Qt.rgba(root.secondaryColor.r, root.secondaryColor.g, root.secondaryColor.b, 0.99 * root._alphaScale) }
                        GradientStop { position: 1.00; color: Qt.rgba(root.primaryColor.r, root.primaryColor.g, root.primaryColor.b, 0.96 * root._alphaScale) }
                    }
                    startX: 15.0 * root._s; startY: 32.0 * root._s
                    PathCubic {
                        control1X: 18.2 * root._s; control1Y: 32.0 * root._s
                        control2X: 19.5 * root._s; control2Y: 37.6 * root._s
                        x: 22.3 * root._s; y: 37.6 * root._s
                    }
                    PathCubic {
                        control1X: 25.3 * root._s; control1Y: 37.6 * root._s
                        control2X: 27.8 * root._s; control2Y: 20.2 * root._s
                        x: 32.0 * root._s; y: 20.2 * root._s
                    }
                    PathCubic {
                        control1X: 36.2 * root._s; control1Y: 20.2 * root._s
                        control2X: 38.7 * root._s; control2Y: 37.6 * root._s
                        x: 41.7 * root._s; y: 37.6 * root._s
                    }
                    PathCubic {
                        control1X: 44.5 * root._s; control1Y: 37.6 * root._s
                        control2X: 45.8 * root._s; control2Y: 32.0 * root._s
                        x: 49.0 * root._s; y: 32.0 * root._s
                    }
                }

                ShapePath {
                    fillColor: "transparent"
                    strokeWidth: Math.max(0.6, 0.95 * root._s)
                    capStyle: ShapePath.RoundCap
                    joinStyle: ShapePath.RoundJoin
                    strokeGradient: LinearGradient {
                        x1: 17.0 * root._s; y1: 32.0 * root._s
                        x2: 47.0 * root._s; y2: 32.0 * root._s
                        GradientStop { position: 0.00; color: Qt.rgba(1.0, 1.0, 1.0, 0.00) }
                        GradientStop { position: 0.32; color: Qt.rgba(1.0, 1.0, 1.0, 0.44 * root._alphaScale) }
                        GradientStop { position: 0.50; color: Qt.rgba(1.0, 1.0, 1.0, 0.88 * root._alphaScale) }
                        GradientStop { position: 0.68; color: Qt.rgba(1.0, 1.0, 1.0, 0.44 * root._alphaScale) }
                        GradientStop { position: 1.00; color: Qt.rgba(1.0, 1.0, 1.0, 0.00) }
                    }
                    startX: 15.0 * root._s; startY: 32.0 * root._s
                    PathCubic {
                        control1X: 18.2 * root._s; control1Y: 32.0 * root._s
                        control2X: 19.5 * root._s; control2Y: 37.6 * root._s
                        x: 22.3 * root._s; y: 37.6 * root._s
                    }
                    PathCubic {
                        control1X: 25.3 * root._s; control1Y: 37.6 * root._s
                        control2X: 27.8 * root._s; control2Y: 20.2 * root._s
                        x: 32.0 * root._s; y: 20.2 * root._s
                    }
                    PathCubic {
                        control1X: 36.2 * root._s; control1Y: 20.2 * root._s
                        control2X: 38.7 * root._s; control2Y: 37.6 * root._s
                        x: 41.7 * root._s; y: 37.6 * root._s
                    }
                    PathCubic {
                        control1X: 44.5 * root._s; control1Y: 37.6 * root._s
                        control2X: 45.8 * root._s; control2Y: 32.0 * root._s
                        x: 49.0 * root._s; y: 32.0 * root._s
                    }
                }
            }
        }

        // 6. Twin luminous stereo L/R transducer anchor glints on the outer surround ring.
        Rectangle {
            visible: root._glow > 0.02
            width: Math.max(3.0, 5.6 * root._s)
            height: width
            radius: width * 0.5
            x: 9.2 * root._s - width * 0.5
            y: 32.0 * root._s - height * 0.5
            color: Qt.rgba(root.primaryColor.r, root.primaryColor.g, root.primaryColor.b,
                           Math.min(0.55, 0.30 * root._alphaScale * root._glow))
        }
        Rectangle {
            width: Math.max(1.8, 3.1 * root._s)
            height: width
            radius: width * 0.5
            x: 9.2 * root._s - width * 0.5
            y: 32.0 * root._s - height * 0.5
            color: Qt.rgba(root.highlightColor.r, root.highlightColor.g, root.highlightColor.b, 0.96 * root._alphaScale)
        }

        Rectangle {
            visible: root._glow > 0.02
            width: Math.max(3.0, 5.6 * root._s)
            height: width
            radius: width * 0.5
            x: 54.8 * root._s - width * 0.5
            y: 32.0 * root._s - height * 0.5
            color: Qt.rgba(root.primaryColor.r, root.primaryColor.g, root.primaryColor.b,
                           Math.min(0.55, 0.30 * root._alphaScale * root._glow))
        }
        Rectangle {
            width: Math.max(1.8, 3.1 * root._s)
            height: width
            radius: width * 0.5
            x: 54.8 * root._s - width * 0.5
            y: 32.0 * root._s - height * 0.5
            color: Qt.rgba(root.highlightColor.r, root.highlightColor.g, root.highlightColor.b, 0.96 * root._alphaScale)
        }
    }
}
