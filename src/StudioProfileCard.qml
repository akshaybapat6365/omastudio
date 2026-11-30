import QtQuick
import QtQuick.Layouts

// Sculpted Smoked Liquid Glass acoustic profile card (100% pure GPU, zero drag/theme lag)
// with glowing top accent light-pipe, soft inner luminous wash, specular rim, and keycap badge.
// Adapts live to StudioPalette Corner Roundness, Glass Frost, Glow Intensity, and Light/Dark themes.
Item {
    id: root

    // Optional StudioPalette object for live Appearance Studio token inheritance.
    property var studioPalette: null

    property string profileId: ""
    property string title: ""
    property string subtitle: ""
    property string shortcutKey: ""
    property bool active: false
    property bool bypassed: false

    property color primaryColor: studioPalette ? studioPalette.primary : "#c96734"
    property color secondaryColor: studioPalette ? studioPalette.secondary : "#5eead4"
    property color surfaceColor: studioPalette ? studioPalette.panelFill : Qt.rgba(0.10, 0.08, 0.07, 0.72)
    property color surfaceElevatedColor: studioPalette ? studioPalette.panelElevated : Qt.rgba(0.15, 0.12, 0.10, 0.82)
    property color borderColor: studioPalette ? studioPalette.borderSubtle : Qt.rgba(0.40, 0.35, 0.32, 0.34)
    property color glassTopColor: studioPalette ? studioPalette.glassTop : Qt.rgba(1.0, 1.0, 1.0, 0.13)
    property color glassSheenColor: studioPalette ? studioPalette.glassSheen : Qt.rgba(1.0, 1.0, 1.0, 0.055)
    property color accentWashColor: studioPalette ? studioPalette.accentWash : Qt.rgba(primaryColor.r, primaryColor.g, primaryColor.b, 0.15)
    property color accentRimColor: studioPalette ? studioPalette.accentRim : Qt.rgba(primaryColor.r, primaryColor.g, primaryColor.b, 0.55)
    property color textColor: studioPalette ? studioPalette.fg : "#e9ebd7"
    property color secondaryTextColor: studioPalette ? studioPalette.textSecondary : "#c4bcb5"
    property color mutedColor: studioPalette ? studioPalette.muted : "#9a8f88"
    property int cornerRadius: (studioPalette && studioPalette.controlRadius !== undefined)
                               ? studioPalette.controlRadius : 12
    property real glassOpacity: (studioPalette && studioPalette.glassOpacity !== undefined)
                                ? studioPalette.glassOpacity : -1.0
    property real glowIntensity: (studioPalette && studioPalette.glowIntensity !== undefined)
                                 ? studioPalette.glowIntensity : 1.0
    property real fontScale: (studioPalette && studioPalette.fontScale !== undefined)
                             ? studioPalette.fontScale : 1.0
    property real borderStrength: (studioPalette && studioPalette.borderStrength !== undefined)
                                  ? studioPalette.borderStrength : 1.0
    property int materialPreset: (studioPalette && studioPalette.materialPreset !== undefined)
                                 ? studioPalette.materialPreset : 0
    property int uiDensity: (studioPalette && studioPalette.uiDensity !== undefined)
                            ? studioPalette.uiDensity : 1
    property string sansFont: "Inter"
    property string monoFont: "JetBrainsMono Nerd Font"

    signal clicked()

    readonly property bool lit: active && !bypassed
    readonly property bool hovered: cardMouse.containsMouse
    // Honor full 0..24 px dynamic Corner Roundness range cleanly (never clamp away sharp 0px mode!).
    readonly property int effectiveRadius: Math.max(0, Math.min(24, root.cornerRadius))
    readonly property int _keycapRadius: effectiveRadius <= 0 ? 2 : Math.min(10, Math.max(3, Math.round(effectiveRadius * 0.78)))
    readonly property real _glow: Math.max(0.0, Math.min(1.5, glowIntensity))
    readonly property real _fontScale: Math.max(0.85, Math.min(1.20, fontScale))
    readonly property real _borderStrength: Math.max(0.0, Math.min(2.0, borderStrength))
    readonly property bool _matteSurface: materialPreset === 1 || materialPreset === 2
    readonly property bool _isLightSurface: (0.2126 * surfaceColor.r + 0.7152 * surfaceColor.g + 0.0722 * surfaceColor.b) > 0.55

    // Apply explicit glassOpacity override only if caller didn't already bind translucent panelFill.
    readonly property color _baseFill: root.lit ? root.surfaceElevatedColor : root.surfaceColor
    readonly property color _resolvedFill: (root.glassOpacity >= 0.0 && _baseFill.a > 0.98)
                                           ? Qt.rgba(_baseFill.r, _baseFill.g, _baseFill.b,
                                                     Math.max(0.35, Math.min(0.98, root.glassOpacity)))
                                           : _baseFill

    implicitWidth: 215
    implicitHeight: 64

    // Soft exterior luminous glow behind the active profile glass card (live glowIntensity).
    Rectangle {
        visible: root.lit && root._glow > 0.01
        anchors.fill: parent
        anchors.margins: -2
        radius: root.effectiveRadius > 0 ? (root.effectiveRadius + 2) : 2
        color: Qt.rgba(root.primaryColor.r, root.primaryColor.g, root.primaryColor.b,
                       Math.min(0.24, 0.11 * root._glow))
    }

    Rectangle {
        id: cardBody
        anchors.fill: parent
        radius: root.effectiveRadius
        antialiasing: true
        color: root._resolvedFill
        border.width: (root.lit || root.hovered || root._borderStrength > 0.02) ? 1 : 0
        border.color: {
            if (root.lit)
                return root.accentRimColor
            if (root.active && root.bypassed)
                return Qt.rgba(root.primaryColor.r, root.primaryColor.g, root.primaryColor.b, 0.30)
            if (root.hovered)
                return root._isLightSurface ? Qt.rgba(0.0, 0.0, 0.0, 0.24) : Qt.rgba(1.0, 1.0, 1.0, 0.22)
            return root.borderColor
        }
        clip: true

        // Crisp hover wash overlay (smooth on hover without lagging Hue/Frost/Theme drags).
        Rectangle {
            anchors.fill: parent
            radius: parent.radius
            color: root._isLightSurface ? Qt.rgba(0.0, 0.0, 0.0, 0.045) : Qt.rgba(1.0, 1.0, 1.0, 0.055)
            opacity: (!root.lit && root.hovered) ? 1.0 : 0.0
            Behavior on opacity { NumberAnimation { duration: 100; easing.type: Easing.OutCubic } }
        }

        // Subtle concave upper liquid-glass sheen (softened automatically in Matte/OLED material presets).
        Rectangle {
            visible: !root._matteSurface
            anchors.top: parent.top
            anchors.left: parent.left
            anchors.right: parent.right
            height: parent.height * 0.52
            radius: parent.radius
            gradient: Gradient {
                GradientStop { position: 0.0; color: root.glassSheenColor }
                GradientStop { position: 1.0; color: "transparent" }
            }
        }

        // Luminous top-down jewel accent wash when active or hovered.
        Rectangle {
            anchors.fill: parent
            anchors.margins: 1
            radius: Math.max(0, root.effectiveRadius - 1)
            visible: root.lit || (root.hovered && !root.bypassed)
            opacity: (root.lit ? 1.0 : 0.45) * Math.min(1.35, 0.35 + 0.65 * root._glow)
            gradient: Gradient {
                GradientStop {
                    position: 0.0
                    color: Qt.rgba(root.primaryColor.r, root.primaryColor.g, root.primaryColor.b, 0.19)
                }
                GradientStop {
                    position: 0.58
                    color: Qt.rgba(root.secondaryColor.r, root.secondaryColor.g, root.secondaryColor.b, 0.05)
                }
                GradientStop {
                    position: 1.0
                    color: "transparent"
                }
            }
        }

        // Specular top glass hairline (shown on resting cards).
        Rectangle {
            visible: !root.lit && !root._matteSurface
            anchors.top: parent.top
            anchors.topMargin: 1
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.leftMargin: Math.min(root.effectiveRadius, 14)
            anchors.rightMargin: Math.min(root.effectiveRadius, 14)
            height: 1
            color: root.glassTopColor
        }

        // Soft diffused glow directly beneath the active top light-pipe.
        Rectangle {
            visible: root.lit && root._glow > 0.01
            anchors.top: parent.top
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.leftMargin: Math.min(root.effectiveRadius + 4, 18)
            anchors.rightMargin: Math.min(root.effectiveRadius + 4, 18)
            height: 9
            gradient: Gradient {
                GradientStop {
                    position: 0.0
                    color: Qt.rgba(root.primaryColor.r, root.primaryColor.g, root.primaryColor.b,
                                   Math.min(0.55, 0.36 * root._glow))
                }
                GradientStop { position: 1.0; color: "transparent" }
            }
        }

        // Glowing sculpted top active indicator bar (cleanly inset inside rounded corners).
        Rectangle {
            anchors.top: parent.top
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.leftMargin: Math.min(root.effectiveRadius + 2, 16)
            anchors.rightMargin: Math.min(root.effectiveRadius + 2, 16)
            height: root.lit ? 2.5 : 1.5
            radius: 1.25
            visible: root.active || root.hovered
            opacity: root.lit ? 1.0 : (root.active ? 0.40 : 0.32)
            gradient: Gradient {
                orientation: Gradient.Horizontal
                GradientStop { position: 0.0; color: root.primaryColor }
                GradientStop { position: 0.55; color: root.secondaryColor }
                GradientStop { position: 1.0; color: root.primaryColor }
            }
        }

        ColumnLayout {
            anchors.fill: parent
            anchors.leftMargin: root.uiDensity === 0 ? 11 : (root.uiDensity === 2 ? 16 : 14)
            anchors.rightMargin: root.uiDensity === 0 ? 10 : (root.uiDensity === 2 ? 14 : 12)
            anchors.topMargin: root.uiDensity === 0 ? 9 : 11
            anchors.bottomMargin: root.uiDensity === 0 ? 8 : 10
            spacing: root.uiDensity === 0 ? 2 : 4

            RowLayout {
                Layout.fillWidth: true
                Layout.fillHeight: false
                spacing: 8

                // Luminous status LED orb with soft active bloom.
                Item {
                    Layout.preferredWidth: 8
                    Layout.preferredHeight: 8
                    Layout.alignment: Qt.AlignVCenter

                    Rectangle {
                        visible: root.lit && root._glow > 0.02
                        anchors.centerIn: parent
                        width: 14
                        height: 14
                        radius: 7
                        antialiasing: true
                        color: Qt.rgba(root.primaryColor.r, root.primaryColor.g, root.primaryColor.b,
                                       Math.min(0.52, 0.32 * root._glow))
                    }

                    Rectangle {
                        anchors.centerIn: parent
                        width: 6
                        height: 6
                        radius: 3
                        antialiasing: true
                        color: root.lit
                               ? root.primaryColor
                               : (root.active
                                  ? root.mutedColor
                                  : Qt.rgba(root.mutedColor.r, root.mutedColor.g, root.mutedColor.b, 0.45))
                    }
                }

                Text {
                    text: root.title
                    font.family: root.sansFont
                    font.pixelSize: Math.max(11, Math.round(13 * root._fontScale))
                    font.weight: root.lit ? Font.DemiBold : Font.Medium
                    color: root.lit
                           ? root.textColor
                           : (root.hovered
                              ? root.textColor
                              : Qt.rgba(root.textColor.r, root.textColor.g, root.textColor.b, 0.90))
                    elide: Text.ElideRight
                    Layout.fillWidth: true
                }

                // Crisp sculpted keycap badge (`1`..`4`).
                Rectangle {
                    visible: root.shortcutKey.length > 0
                    implicitWidth: 22
                    implicitHeight: 20
                    radius: root._keycapRadius
                    antialiasing: true
                    color: root.lit
                           ? Qt.rgba(root.primaryColor.r, root.primaryColor.g, root.primaryColor.b, 0.22)
                           : (root._isLightSurface ? Qt.rgba(0.0, 0.0, 0.0, 0.06) : Qt.rgba(1.0, 1.0, 1.0, 0.05))
                    border.width: 1
                    border.color: root.lit
                                  ? Qt.rgba(root.primaryColor.r, root.primaryColor.g, root.primaryColor.b, 0.50)
                                  : (root._isLightSurface ? Qt.rgba(0.0, 0.0, 0.0, 0.14) : Qt.rgba(1.0, 1.0, 1.0, 0.11))

                    Text {
                        anchors.centerIn: parent
                        text: root.shortcutKey
                        font.family: root.monoFont
                        font.pixelSize: Math.max(9, Math.round(10 * root._fontScale))
                        font.weight: Font.DemiBold
                        color: root.lit ? root.primaryColor : root.mutedColor
                    }
                }
            }

            Text {
                text: root.subtitle
                font.family: root.sansFont
                font.pixelSize: Math.max(9, Math.round(11 * root._fontScale))
                color: root.lit ? root.secondaryTextColor : root.mutedColor
                elide: Text.ElideRight
                Layout.fillWidth: true
            }
        }
    }

    MouseArea {
        id: cardMouse
        anchors.fill: parent
        hoverEnabled: true
        cursorShape: Qt.PointingHandCursor
        onClicked: root.clicked()
    }
}
