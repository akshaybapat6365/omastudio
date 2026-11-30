import QtQuick
import QtQuick.Layouts

// Flagship high-precision segmented OLED stereo peak meters (L / R) with 30 fine
// luminous segments per channel transitioning smoothly from primary -> secondary ->
// highlight -> crisp red 0 dB clip indicator, glowing floating peak-hold caps,
// recessed rounded dark glass channel wells, and ultra-legible 0 / -6 / -12 / -24 / -48 dB scale.
Item {
    id: root

    // Public API (100% backwards-compatible).
    property real levelLeft: 0.0
    property real levelRight: 0.0
    property real peakLeft: 0.0
    property real peakRight: 0.0
    property bool bypassed: false
    property bool muted: false

    // Palette tokens.
    property color primaryColor: "#c96734"
    property color secondaryColor: "#5eead4"
    property color highlightColor: "#fde68a"
    property color warnColor: "#c9a638"
    property color dangerColor: "#c95a3c"
    property color surfaceColor: "#171412"
    property color borderColor: "#322a26"
    property color textColor: "#e9ebd7"
    property color mutedColor: "#8b837e"
    property int cornerRadius: 8
    property string monoFont: "JetBrainsMono Nerd Font"

    // Optional OLED segment density (28–32 recommended).
    property int segmentCount: 30

    property real internalPeakLeft: 0.0
    property real internalPeakRight: 0.0

    readonly property real effectiveLeft: muted ? 0.0 : Math.max(0.0, Math.min(1.0, levelLeft))
    readonly property real effectiveRight: muted ? 0.0 : Math.max(0.0, Math.min(1.0, levelRight))
    readonly property real shownPeakLeft: muted ? 0.0 : Math.max(effectiveLeft, peakLeft > 0 ? peakLeft : internalPeakLeft)
    readonly property real shownPeakRight: muted ? 0.0 : Math.max(effectiveRight, peakRight > 0 ? peakRight : internalPeakRight)
    readonly property bool clippingLeft: !muted && shownPeakLeft >= 0.93
    readonly property bool clippingRight: !muted && shownPeakRight >= 0.93
    readonly property int wellRadius: Math.max(5, Math.min(8, cornerRadius > 0 ? Math.round(cornerRadius * 0.65) : 6))

    // Smooth responsive ballistics for OLED segment bars.
    property real _smoothLeft: effectiveLeft
    property real _smoothRight: effectiveRight

    Behavior on _smoothLeft {
        NumberAnimation { duration: 48; easing.type: Easing.OutQuad }
    }
    Behavior on _smoothRight {
        NumberAnimation { duration: 48; easing.type: Easing.OutQuad }
    }

    implicitWidth: 54
    implicitHeight: 220

    onEffectiveLeftChanged: {
        if (effectiveLeft >= internalPeakLeft)
            internalPeakLeft = effectiveLeft
    }
    onEffectiveRightChanged: {
        if (effectiveRight >= internalPeakRight)
            internalPeakRight = effectiveRight
    }

    on_SmoothLeftChanged: leftCanvas.requestPaint()
    on_SmoothRightChanged: rightCanvas.requestPaint()
    onShownPeakLeftChanged: leftCanvas.requestPaint()
    onShownPeakRightChanged: rightCanvas.requestPaint()
    onBypassedChanged: { leftCanvas.requestPaint(); rightCanvas.requestPaint() }
    onMutedChanged: { leftCanvas.requestPaint(); rightCanvas.requestPaint() }
    onPrimaryColorChanged: { leftCanvas.requestPaint(); rightCanvas.requestPaint() }
    onSecondaryColorChanged: { leftCanvas.requestPaint(); rightCanvas.requestPaint() }
    onHighlightColorChanged: { leftCanvas.requestPaint(); rightCanvas.requestPaint() }
    onWarnColorChanged: { leftCanvas.requestPaint(); rightCanvas.requestPaint() }
    onDangerColorChanged: { leftCanvas.requestPaint(); rightCanvas.requestPaint() }
    onSegmentCountChanged: { leftCanvas.requestPaint(); rightCanvas.requestPaint() }

    Timer {
        interval: 45
        repeat: true
        running: !root.muted && (root.internalPeakLeft > 0.005 || root.internalPeakRight > 0.005)
        onTriggered: {
            root.internalPeakLeft = Math.max(root.effectiveLeft, root.internalPeakLeft - 0.012)
            root.internalPeakRight = Math.max(root.effectiveRight, root.internalPeakRight - 0.012)
        }
    }

    // Shared OLED bar-graph painting helper for both L and R channels.
    function paintOledColumn(ctx, w, h, level, peak) {
        if (w <= 4 || h <= 16)
            return

        ctx.reset()
        ctx.clearRect(0, 0, w, h)

        function rgbaStr(c, a) {
            const r = Math.round(Math.max(0, Math.min(1, c.r)) * 255)
            const g = Math.round(Math.max(0, Math.min(1, c.g)) * 255)
            const b = Math.round(Math.max(0, Math.min(1, c.b)) * 255)
            return "rgba(" + r + "," + g + "," + b + "," + Math.max(0, Math.min(1, a)).toFixed(3) + ")"
        }

        function mixColor(a, b, t) {
            const u = Math.max(0, Math.min(1, t))
            return {
                r: a.r + (b.r - a.r) * u,
                g: a.g + (b.g - a.g) * u,
                b: a.b + (b.b - a.b) * u
            }
        }

        function segmentColor(frac) {
            if (frac >= 0.93)
                return root.dangerColor
            if (frac >= 0.85)
                return mixColor(root.highlightColor, root.warnColor, (frac - 0.85) / 0.08)
            if (frac >= 0.50)
                return mixColor(root.secondaryColor, root.highlightColor, (frac - 0.50) / 0.35)
            return mixColor(root.primaryColor, root.secondaryColor, frac / 0.50)
        }

        function drawRoundRect(x, y, rw, rh, rad) {
            const r = Math.min(rad, rw * 0.5, rh * 0.5)
            ctx.beginPath()
            ctx.moveTo(x + r, y)
            ctx.lineTo(x + rw - r, y)
            ctx.arcTo(x + rw, y, x + rw, y + r, r)
            ctx.lineTo(x + rw, y + rh - r)
            ctx.arcTo(x + rw, y + rh, x + rw - r, y + rh, r)
            ctx.lineTo(x + r, y + rh)
            ctx.arcTo(x, y + rh, x, y + rh - r, r)
            ctx.lineTo(x, y + r)
            ctx.arcTo(x, y, x + r, y, r)
            ctx.closePath()
        }

        const n = Math.max(20, Math.min(40, root.segmentCount))
        const padX = 2.0
        const padY = 3.0
        const segW = Math.max(3.0, w - padX * 2.0)
        const usableH = Math.max(16.0, h - padY * 2.0)
        const pitch = usableH / n
        const gap = Math.max(1.4, Math.min(3.0, pitch * 0.30))
        const segH = Math.max(1.8, pitch - gap)
        const segRad = Math.min(1.6, segH * 0.36)

        const activeOpacity = root.bypassed ? 0.36 : 0.98
        const litHeight = usableH * Math.max(0.0, Math.min(1.0, level))

        // 1. Soft internal OLED wall glow behind the illuminated portion of the column.
        if (!root.muted && level > 0.015) {
            const glowTop = h - padY - litHeight
            const bloomGrad = ctx.createLinearGradient(0, h - padY, 0, glowTop)
            bloomGrad.addColorStop(0.00, rgbaStr(root.primaryColor, root.bypassed ? 0.06 : 0.20))
            bloomGrad.addColorStop(0.55, rgbaStr(root.secondaryColor, root.bypassed ? 0.06 : 0.22))
            bloomGrad.addColorStop(0.88, rgbaStr(root.highlightColor, root.bypassed ? 0.06 : 0.24))
            bloomGrad.addColorStop(1.00, rgbaStr(level >= 0.93 ? root.dangerColor : root.highlightColor, root.bypassed ? 0.06 : 0.26))
            ctx.fillStyle = bloomGrad
            ctx.fillRect(0.5, glowTop - 2.0, w - 1.0, litHeight + 3.0)
        }

        // 2. Render each discrete OLED segment from bottom (i=0) to top (i=n-1).
        const exactFloat = level * n
        const peakIdx = (!root.muted && peak > 0.02)
                        ? Math.max(0, Math.min(n - 1, Math.floor(peak * n - 0.001)))
                        : -1

        for (let i = 0; i < n; ++i) {
            const frac = (i + 0.5) / n
            const segBottom = h - padY - i * pitch
            const segTop = segBottom - segH
            const col = segmentColor(frac)

            const fillAmt = root.muted ? 0.0 : Math.max(0.0, Math.min(1.0, exactFloat - i))
            const isPeakCap = (i === peakIdx && peakIdx >= Math.floor(exactFloat))

            if (fillAmt > 0.02) {
                const a = activeOpacity * (0.30 + 0.70 * fillAmt)

                // Soft OLED cell bloom spill.
                if (!root.bypassed) {
                    ctx.fillStyle = rgbaStr(col, 0.26 * fillAmt)
                    drawRoundRect(padX - 1.0, segTop - 0.7, segW + 2.0, segH + 1.4, segRad + 0.8)
                    ctx.fill()
                }

                // Vibrant illuminated OLED capsule body.
                ctx.fillStyle = rgbaStr(col, a)
                drawRoundRect(padX, segTop, segW, segH, segRad)
                ctx.fill()

                // Crisp specular top filament sheen inside each lit OLED cell.
                if (segH >= 2.6 && !root.bypassed) {
                    ctx.fillStyle = "rgba(255, 255, 255, " + (0.28 * fillAmt).toFixed(3) + ")"
                    drawRoundRect(padX + 0.8, segTop + 0.4, Math.max(1.0, segW - 1.6), Math.max(0.8, segH * 0.28), segRad * 0.6)
                    ctx.fill()
                }
            } else if (isPeakCap) {
                // Glowing floating peak-hold OLED cap.
                const capCol = (frac >= 0.92) ? root.dangerColor : root.highlightColor
                if (!root.bypassed) {
                    ctx.fillStyle = rgbaStr(capCol, 0.42)
                    drawRoundRect(padX - 1.2, segTop - 1.2, segW + 2.4, segH + 2.4, segRad + 1.0)
                    ctx.fill()
                }

                ctx.fillStyle = rgbaStr(capCol, root.bypassed ? 0.45 : 0.98)
                drawRoundRect(padX, segTop, segW, segH, segRad)
                ctx.fill()

                // Radiant white-hot center gleam on the floating peak cap.
                if (!root.bypassed) {
                    ctx.fillStyle = "rgba(255, 255, 255, 0.72)"
                    drawRoundRect(padX + 1.0, segTop + segH * 0.22, Math.max(1.0, segW - 2.0), Math.max(1.0, segH * 0.42), segRad * 0.5)
                    ctx.fill()
                }
            } else {
                // Unlit recessed dark OLED crystal cell (subtle hardware matrix presence).
                const isClipZone = (frac >= 0.93)
                ctx.fillStyle = isClipZone
                    ? rgbaStr(root.dangerColor, 0.11)
                    : "rgba(255, 255, 255, 0.042)"
                drawRoundRect(padX, segTop, segW, segH, segRad)
                ctx.fill()
            }
        }
    }

    ColumnLayout {
        anchors.fill: parent
        spacing: 5

        // Top stereo 0 dB Clipping LED Indicator Capsules
        RowLayout {
            Layout.fillWidth: true
            spacing: 2

            // Left clip indicator aligned above L well
            Item {
                Layout.fillWidth: true
                Layout.minimumWidth: 10
                Layout.maximumWidth: 15
                Layout.preferredHeight: 6

                Rectangle {
                    visible: root.clippingLeft
                    anchors.centerIn: parent
                    width: parent.width + 2
                    height: 8
                    radius: 4
                    color: Qt.rgba(root.dangerColor.r, root.dangerColor.g, root.dangerColor.b, 0.34)
                }

                Rectangle {
                    anchors.centerIn: parent
                    width: Math.max(8, parent.width - 2)
                    height: 4
                    radius: 2
                    color: root.clippingLeft
                           ? root.dangerColor
                           : Qt.rgba(1, 1, 1, 0.08)
                    border.width: 1
                    border.color: root.clippingLeft
                                  ? Qt.rgba(1, 1, 1, 0.35)
                                  : Qt.rgba(1, 1, 1, 0.07)
                    Behavior on color { ColorAnimation { duration: 90 } }
                }
            }

            // Center spacer matching dB spine
            Item {
                Layout.preferredWidth: Math.max(22, Math.min(26, root.width - 24))
                Layout.preferredHeight: 6
            }

            // Right clip indicator aligned above R well
            Item {
                Layout.fillWidth: true
                Layout.minimumWidth: 10
                Layout.maximumWidth: 15
                Layout.preferredHeight: 6

                Rectangle {
                    visible: root.clippingRight
                    anchors.centerIn: parent
                    width: parent.width + 2
                    height: 8
                    radius: 4
                    color: Qt.rgba(root.dangerColor.r, root.dangerColor.g, root.dangerColor.b, 0.34)
                }

                Rectangle {
                    anchors.centerIn: parent
                    width: Math.max(8, parent.width - 2)
                    height: 4
                    radius: 2
                    color: root.clippingRight
                           ? root.dangerColor
                           : Qt.rgba(1, 1, 1, 0.08)
                    border.width: 1
                    border.color: root.clippingRight
                                  ? Qt.rgba(1, 1, 1, 0.35)
                                  : Qt.rgba(1, 1, 1, 0.07)
                    Behavior on color { ColorAnimation { duration: 90 } }
                }
            }
        }

        // Main Recessed Dark Glass Channel Wells + Clean 0 / -6 / -12 / -24 / -48 dB Scale Spine
        RowLayout {
            Layout.fillWidth: true
            Layout.fillHeight: true
            spacing: 2

            // Left channel recessed glass OLED well
            Rectangle {
                id: leftWell
                Layout.fillWidth: true
                Layout.minimumWidth: 10
                Layout.maximumWidth: 15
                Layout.fillHeight: true
                radius: root.wellRadius
                color: Qt.rgba(0.02, 0.025, 0.04, 0.76)
                border.width: 1
                border.color: root.clippingLeft
                              ? Qt.rgba(root.dangerColor.r, root.dangerColor.g, root.dangerColor.b, 0.50)
                              : Qt.rgba(1, 1, 1, 0.09)
                clip: true

                Behavior on border.color { ColorAnimation { duration: 120 } }

                Canvas {
                    id: leftCanvas
                    anchors.fill: parent
                    anchors.margins: 1
                    antialiasing: true
                    renderStrategy: Canvas.Cooperative
                    Component.onCompleted: requestPaint()
                    onWidthChanged: requestPaint()
                    onHeightChanged: requestPaint()
                    onPaint: root.paintOledColumn(getContext("2d"), width, height,
                                                  root._smoothLeft, root.shownPeakLeft)
                }
            }

            // Center ultra-legible dB markings (0, -6, -12, -24, -48) with alignment ticks
            Item {
                Layout.preferredWidth: Math.max(22, Math.min(26, root.width - 24))
                Layout.fillHeight: true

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

                        // Whisper-fine alignment ticks flanking the dB number
                        Rectangle {
                            anchors.left: parent.left
                            anchors.verticalCenter: parent.verticalCenter
                            width: 2
                            height: 1
                            color: modelData.isZero && (root.clippingLeft || root.clippingRight)
                                   ? root.dangerColor
                                   : Qt.rgba(root.textColor.r, root.textColor.g, root.textColor.b, 0.22)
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
                            opacity: modelData.isZero ? 0.82 : 0.62
                        }

                        Rectangle {
                            anchors.right: parent.right
                            anchors.verticalCenter: parent.verticalCenter
                            width: 2
                            height: 1
                            color: modelData.isZero && (root.clippingLeft || root.clippingRight)
                                   ? root.dangerColor
                                   : Qt.rgba(root.textColor.r, root.textColor.g, root.textColor.b, 0.22)
                        }
                    }
                }
            }

            // Right channel recessed glass OLED well
            Rectangle {
                id: rightWell
                Layout.fillWidth: true
                Layout.minimumWidth: 10
                Layout.maximumWidth: 15
                Layout.fillHeight: true
                radius: root.wellRadius
                color: Qt.rgba(0.02, 0.025, 0.04, 0.76)
                border.width: 1
                border.color: root.clippingRight
                              ? Qt.rgba(root.dangerColor.r, root.dangerColor.g, root.dangerColor.b, 0.50)
                              : Qt.rgba(1, 1, 1, 0.09)
                clip: true

                Behavior on border.color { ColorAnimation { duration: 120 } }

                Canvas {
                    id: rightCanvas
                    anchors.fill: parent
                    anchors.margins: 1
                    antialiasing: true
                    renderStrategy: Canvas.Cooperative
                    Component.onCompleted: requestPaint()
                    onWidthChanged: requestPaint()
                    onHeightChanged: requestPaint()
                    onPaint: root.paintOledColumn(getContext("2d"), width, height,
                                                  root._smoothRight, root.shownPeakRight)
                }
            }
        }

        // Crisp Bottom L / dB / R Monospace Legend
        RowLayout {
            Layout.fillWidth: true
            spacing: 2

            Text {
                Layout.fillWidth: true
                Layout.minimumWidth: 10
                Layout.maximumWidth: 15
                horizontalAlignment: Text.AlignHCenter
                text: "L"
                font.family: root.monoFont
                font.pixelSize: 10
                font.weight: Font.Bold
                color: root.clippingLeft ? root.dangerColor : root.textColor
                opacity: root.muted ? 0.35 : 0.78
            }

            Text {
                Layout.preferredWidth: Math.max(22, Math.min(26, root.width - 24))
                horizontalAlignment: Text.AlignHCenter
                text: "dB"
                font.family: root.monoFont
                font.pixelSize: 8
                font.weight: Font.Medium
                color: root.mutedColor
                opacity: 0.72
            }

            Text {
                Layout.fillWidth: true
                Layout.minimumWidth: 10
                Layout.maximumWidth: 15
                horizontalAlignment: Text.AlignHCenter
                text: "R"
                font.family: root.monoFont
                font.pixelSize: 10
                font.weight: Font.Bold
                color: root.clippingRight ? root.dangerColor : root.textColor
                opacity: root.muted ? 0.35 : 0.78
            }
        }
    }
}
