import QtQuick
import QtQuick.Layouts

// Hardware-accelerated 32-segment dual-channel stereo OLED peak meter (`L / R`)
// driven 100% by `oled_meter.frag.qsb` (`0` Canvas items, `0` CPU repaints/sec at 60 fps!).
// Preserves 100% backwards-compatible API while supporting dynamic `glowIntensity` and
// toggleable `showMeterReadouts` from the In-App Appearance Engine.
Item {
    id: root

    // Optional StudioPalette convenience binding.
    property var studioPalette: null
    readonly property var _cat: (typeof themeCatalog !== "undefined" && themeCatalog) ? themeCatalog : null

    // Public audio levels (0.0..1.0).
    property real levelLeft: 0.0
    property real levelRight: 0.0
    property real peakLeft: 0.0
    property real peakRight: 0.0
    property bool bypassed: false
    property bool muted: false

    // Palette tokens (100% backwards-compatible).
    property color primaryColor: studioPalette ? studioPalette.primary : "#c96734"
    property color secondaryColor: studioPalette ? studioPalette.secondary : "#5eead4"
    property color highlightColor: studioPalette ? studioPalette.highlight : "#fde68a"
    property color warnColor: studioPalette ? studioPalette.warn : "#c9a638"
    property color dangerColor: studioPalette ? studioPalette.danger : "#c95a3c"
    property color surfaceColor: studioPalette ? studioPalette.panelWell : "#171412"
    property color borderColor: studioPalette ? studioPalette.borderSubtle : "#322a26"
    property color textColor: studioPalette ? studioPalette.fg : "#e9ebd7"
    property color mutedColor: studioPalette ? studioPalette.muted : "#8b837e"
    property int cornerRadius: studioPalette ? studioPalette.controlRadius : 8
    property string monoFont: "JetBrainsMono Nerd Font"

    // Appearance controls.
    property int segmentCount: 32
    property real glowIntensity: (studioPalette && studioPalette.glowIntensity !== undefined)
        ? studioPalette.glowIntensity
        : (_cat && _cat.glowIntensity !== undefined ? _cat.glowIntensity : 1.0)
    property bool showMeterReadouts: (studioPalette && studioPalette.showMeterReadouts !== undefined)
        ? studioPalette.showMeterReadouts
        : (_cat && _cat.showMeterReadouts !== undefined ? _cat.showMeterReadouts : true)

    // Internal peak-hold fallback ONLY when caller does not supply external peakLeft/peakRight.
    property real internalPeakLeft: 0.0
    property real internalPeakRight: 0.0

    readonly property real effectiveLeft: muted ? 0.0 : Math.max(0.0, Math.min(1.0, levelLeft))
    readonly property real effectiveRight: muted ? 0.0 : Math.max(0.0, Math.min(1.0, levelRight))
    readonly property real shownPeakLeft: muted ? 0.0 : Math.max(effectiveLeft, peakLeft > 0 ? peakLeft : internalPeakLeft)
    readonly property real shownPeakRight: muted ? 0.0 : Math.max(effectiveRight, peakRight > 0 ? peakRight : internalPeakRight)
    readonly property bool clippingLeft: !muted && shownPeakLeft >= 0.93
    readonly property bool clippingRight: !muted && shownPeakRight >= 0.93
    readonly property int wellRadius: Math.max(4, Math.min(8, cornerRadius > 0 ? Math.round(cornerRadius * 0.65) : 6))

    // Exact shared column geometry so top clip LEDs, GPU OLED wells, dB spine, and L/R labels align 1:1.
    readonly property real _spineWidth: showMeterReadouts ? Math.max(20, Math.min(26, width - 24)) : 4
    readonly property real _wellWidth: Math.max(10, Math.min(showMeterReadouts ? 15 : 22, (width - _spineWidth - 4) * 0.5))

    implicitWidth: 54
    implicitHeight: 220

    onEffectiveLeftChanged: {
        if (peakLeft <= 0 && effectiveLeft >= internalPeakLeft)
            internalPeakLeft = effectiveLeft
    }
    onEffectiveRightChanged: {
        if (peakRight <= 0 && effectiveRight >= internalPeakRight)
            internalPeakRight = effectiveRight
    }

    Timer {
        interval: 45
        repeat: true
        running: !root.muted
                 && root.peakLeft <= 0 && root.peakRight <= 0
                 && (root.internalPeakLeft > 0.005 || root.internalPeakRight > 0.005)
        onTriggered: {
            root.internalPeakLeft = Math.max(root.effectiveLeft, root.internalPeakLeft - 0.012)
            root.internalPeakRight = Math.max(root.effectiveRight, root.internalPeakRight - 0.012)
        }
    }

    ColumnLayout {
        anchors.fill: parent
        spacing: 5

        // Top Stereo 0 dB Clipping LED Indicator Capsules
        Item {
            Layout.fillWidth: true
            Layout.preferredHeight: 6

            // Left clip LED aligned cleanly above Left OLED well
            Item {
                x: 0
                width: root._wellWidth
                height: parent.height

                Rectangle {
                    visible: root.clippingLeft
                    anchors.centerIn: parent
                    width: parent.width + 2
                    height: 8
                    radius: 4
                    color: Qt.rgba(root.dangerColor.r, root.dangerColor.g, root.dangerColor.b, 0.36)
                }

                Rectangle {
                    anchors.centerIn: parent
                    width: Math.max(8, parent.width - 2)
                    height: 4
                    radius: 2
                    color: root.clippingLeft ? root.dangerColor : Qt.rgba(1, 1, 1, 0.08)
                    border.width: 1
                    border.color: root.clippingLeft ? Qt.rgba(1, 1, 1, 0.35) : Qt.rgba(1, 1, 1, 0.07)
                    Behavior on color { ColorAnimation { duration: 90 } }
                }
            }

            // Right clip LED aligned cleanly above Right OLED well
            Item {
                x: parent.width - root._wellWidth
                width: root._wellWidth
                height: parent.height

                Rectangle {
                    visible: root.clippingRight
                    anchors.centerIn: parent
                    width: parent.width + 2
                    height: 8
                    radius: 4
                    color: Qt.rgba(root.dangerColor.r, root.dangerColor.g, root.dangerColor.b, 0.36)
                }

                Rectangle {
                    anchors.centerIn: parent
                    width: Math.max(8, parent.width - 2)
                    height: 4
                    radius: 2
                    color: root.clippingRight ? root.dangerColor : Qt.rgba(1, 1, 1, 0.08)
                    border.width: 1
                    border.color: root.clippingRight ? Qt.rgba(1, 1, 1, 0.35) : Qt.rgba(1, 1, 1, 0.07)
                    Behavior on color { ColorAnimation { duration: 90 } }
                }
            }
        }

        // Main GPU Shader Dual-Channel 32-Segment OLED Meter + Center dB Scale Spine
        Item {
            id: meterBody
            Layout.fillWidth: true
            Layout.fillHeight: true

            ShaderEffect {
                id: oledShader
                anchors.fill: parent
                visible: status !== ShaderEffect.Error

                property color primaryColor: root.primaryColor
                property color secondaryColor: root.secondaryColor
                property color highlightColor: root.highlightColor
                property color warnColor: root.warnColor
                property color dangerColor: root.dangerColor
                property color bgColor: root.surfaceColor
                property real levelLeft: root.effectiveLeft
                property real levelRight: root.effectiveRight
                property real peakLeft: root.shownPeakLeft
                property real peakRight: root.shownPeakRight
                property real glowIntensity: Math.max(0.0, Math.min(1.5, root.glowIntensity))
                property real segmentCount: Math.max(20, Math.min(40, root.segmentCount))
                property real wellFrac: Math.max(0.14, Math.min(0.44, root._wellWidth / Math.max(1.0, width)))
                property real wellRadiusPx: root.wellRadius
                property real bypassed: root.bypassed ? 1.0 : 0.0
                property real muted: root.muted ? 1.0 : 0.0
                property real viewWidth: Math.max(1.0, width)
                property real viewHeight: Math.max(1.0, height)

                fragmentShader: "qrc:/shaders/oled_meter.frag.qsb"
            }

            // Pure-QML zero-Canvas fallback if ShaderEffect fails on an exotic driver.
            Item {
                anchors.fill: parent
                visible: oledShader.status === ShaderEffect.Error

                Rectangle {
                    x: 0
                    width: root._wellWidth
                    height: parent.height
                    radius: root.wellRadius
                    color: Qt.rgba(0.02, 0.025, 0.04, 0.80)
                    border.width: 1
                    border.color: root.borderColor
                    clip: true

                    Rectangle {
                        anchors.left: parent.left
                        anchors.right: parent.right
                        anchors.bottom: parent.bottom
                        anchors.margins: 2
                        height: Math.max(0, (parent.height - 4) * root.effectiveLeft)
                        radius: 2
                        opacity: root.bypassed ? 0.40 : 0.95
                        gradient: Gradient {
                            GradientStop { position: 0.0; color: root.highlightColor }
                            GradientStop { position: 0.5; color: root.secondaryColor }
                            GradientStop { position: 1.0; color: root.primaryColor }
                        }
                    }
                }

                Rectangle {
                    x: parent.width - root._wellWidth
                    width: root._wellWidth
                    height: parent.height
                    radius: root.wellRadius
                    color: Qt.rgba(0.02, 0.025, 0.04, 0.80)
                    border.width: 1
                    border.color: root.borderColor
                    clip: true

                    Rectangle {
                        anchors.left: parent.left
                        anchors.right: parent.right
                        anchors.bottom: parent.bottom
                        anchors.margins: 2
                        height: Math.max(0, (parent.height - 4) * root.effectiveRight)
                        radius: 2
                        opacity: root.bypassed ? 0.40 : 0.95
                        gradient: Gradient {
                            GradientStop { position: 0.0; color: root.highlightColor }
                            GradientStop { position: 0.5; color: root.secondaryColor }
                            GradientStop { position: 1.0; color: root.primaryColor }
                        }
                    }
                }
            }

            // Center ultra-legible dB markings (0, -6, -12, -24, -48) with alignment ticks
            Item {
                visible: root.showMeterReadouts
                anchors.horizontalCenter: parent.horizontalCenter
                anchors.top: parent.top
                anchors.bottom: parent.bottom
                width: Math.max(18, meterBody.width - root._wellWidth * 2.0 - 2.0)

                Repeater {
                    model: [
                        { label: "0",   frac: 0.035, isZero: true },
                        { label: "-6",  frac: 0.20,  isZero: false },
                        { label: "-12", frac: 0.38,  isZero: false },
                        { label: "-24", frac: 0.63,  isZero: false },
                        { label: "-48", frac: 0.89,  isZero: false }
                    ]

                    Item {
                        required property var modelData
                        anchors.left: parent.left
                        anchors.right: parent.right
                        y: Math.round(parent.height * modelData.frac - height * 0.5)
                        height: 12

                        Rectangle {
                            anchors.left: parent.left
                            anchors.verticalCenter: parent.verticalCenter
                            width: 2
                            height: 1
                            color: modelData.isZero && (root.clippingLeft || root.clippingRight)
                                   ? root.dangerColor
                                   : Qt.rgba(root.textColor.r, root.textColor.g, root.textColor.b, 0.24)
                        }

                        Text {
                            anchors.centerIn: parent
                            text: modelData.label
                            font.family: root.monoFont
                            font.pixelSize: 8
                            font.weight: modelData.isZero ? Font.DemiBold : Font.Medium
                            color: modelData.isZero && (root.clippingLeft || root.clippingRight)
                                   ? root.dangerColor
                                   : root.textColor
                            opacity: modelData.isZero ? 0.85 : 0.66
                        }

                        Rectangle {
                            anchors.right: parent.right
                            anchors.verticalCenter: parent.verticalCenter
                            width: 2
                            height: 1
                            color: modelData.isZero && (root.clippingLeft || root.clippingRight)
                                   ? root.dangerColor
                                   : Qt.rgba(root.textColor.r, root.textColor.g, root.textColor.b, 0.24)
                        }
                    }
                }
            }
        }

        // Crisp Bottom L / dB / R Monospace Legend
        Item {
            visible: root.showMeterReadouts
            Layout.fillWidth: true
            Layout.preferredHeight: 13

            Text {
                x: 0
                width: root._wellWidth
                anchors.verticalCenter: parent.verticalCenter
                horizontalAlignment: Text.AlignHCenter
                text: "L"
                font.family: root.monoFont
                font.pixelSize: 10
                font.weight: Font.Bold
                color: root.clippingLeft ? root.dangerColor : root.textColor
                opacity: root.muted ? 0.35 : 0.80
            }

            Text {
                anchors.centerIn: parent
                horizontalAlignment: Text.AlignHCenter
                text: "dB"
                font.family: root.monoFont
                font.pixelSize: 8
                font.weight: Font.Medium
                color: root.mutedColor
                opacity: 0.84
            }

            Text {
                x: parent.width - root._wellWidth
                width: root._wellWidth
                anchors.verticalCenter: parent.verticalCenter
                horizontalAlignment: Text.AlignHCenter
                text: "R"
                font.family: root.monoFont
                font.pixelSize: 10
                font.weight: Font.Bold
                color: root.clippingRight ? root.dangerColor : root.textColor
                opacity: root.muted ? 0.35 : 0.80
            }
        }
    }
}
