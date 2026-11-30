import QtQuick

// Flagship sculptural studio hardware rotary dial (78–84 px) with a deep recessed
// anodized shadow well, 21 precision radial micro-ticks along a 270-degree sweep,
// multi-pass backlit LED progress arc, brushed dark-metallic machined dial cap,
// razor-sharp glowing indicator notch, spring animation on reset/profile change,
// smooth vertical drag + Shift ultra-fine wheel/keyboard control, and double-click reset.
Item {
    id: root

    // Public control API (100% backwards-compatible).
    property string label: ""
    property string subtitle: ""
    property real value: 0.0
    property real from: 0.0
    property real to: 1.0
    property real defaultValue: 0.0
    property real stepSize: 0.01
    property string displayValue: ""

    // Palette tokens.
    property color accentColor: "#F59E0B"
    property color secondaryColor: "#38BDF8"
    property color highlightColor: Qt.lighter(accentColor, 1.38)
    property color surfaceColor: "#171412"
    property color borderColor: "#322A26"
    property color textColor: "#ECE8E1"
    property color mutedColor: "#8B837E"

    // Optional layout & typography tuning.
    property int dialSize: 80
    property bool showTicks: true
    property bool animateTransitions: true
    property string sansFont: "Inter"
    property string monoFont: "JetBrainsMono Nerd Font"

    // Exposed interaction states.
    readonly property bool pressed: dragArea.dragging
    readonly property bool hovered: dragArea.containsMouse

    signal moved(real newValue)
    signal resetRequested()

    implicitWidth: Math.max(root.dialSize + 28, 108)
    implicitHeight: root.dialSize
                    + 7 + valueLabel.implicitHeight
                    + (root.label.length > 0 ? 3 + titleLabel.implicitHeight : 0)
                    + (root.subtitle.length > 0 ? 2 + subtitleLabel.implicitHeight : 0)
                    + 4

    activeFocusOnTab: root.enabled
    Accessible.role: Accessible.Dial
    Accessible.name: root.label
    Accessible.description: root.subtitle

    // Keep numeric fallback formatting reactive to live Omarchy language switches.
    readonly property string _lang: (typeof translator !== "undefined" && translator) ? translator.language : ""

    property real _dragValue: value
    property real _resetFlash: 0.0
    property real _hoverStrength: (dragArea.containsMouse || dragArea.dragging || root.activeFocus) ? 1.0 : 0.0

    readonly property real _effectiveValue: dragArea.dragging ? _dragValue : value
    readonly property real _span: Math.abs(to - from) > 1e-9 ? (to - from) : 1.0
    readonly property real _normalized: _clamp((_effectiveValue - from) / _span, 0.0, 1.0)
    readonly property real _defaultNormalized: _clamp((defaultValue - from) / _span, 0.0, 1.0)

    // Smooth spring-damped visual sweep on profile switches / resets; instant 1:1 lock during drag.
    property real _displayNormalized: _normalized
    Behavior on _displayNormalized {
        enabled: root.animateTransitions && !dragArea.dragging
        SpringAnimation {
            spring: 8.2
            damping: 0.56
            mass: 0.30
            epsilon: 0.002
        }
    }

    Behavior on _hoverStrength {
        NumberAnimation { duration: 150; easing.type: Easing.OutCubic }
    }

    function _clamp(v, lo, hi) {
        return Math.max(lo, Math.min(hi, v))
    }

    function _quantize(raw) {
        const lo = Math.min(root.from, root.to)
        const hi = Math.max(root.from, root.to)
        let v = _clamp(raw, lo, hi)
        if (root.stepSize > 0) {
            const steps = Math.round((v - root.from) / root.stepSize)
            v = _clamp(root.from + steps * root.stepSize, lo, hi)
            // Guard against IEEE-754 trailing dust such as 0.30000000000000004.
            v = Math.round(v * 1e6) / 1e6
        }
        return v
    }

    function _commitValue(raw) {
        const next = _quantize(raw)
        if (Math.abs(next - _dragValue) < 1e-7 && Math.abs(next - root.value) < 1e-7)
            return
        _dragValue = next
        root.moved(next)
        dialCanvas.requestPaint()
    }

    function _resetToDefault() {
        const next = _quantize(root.defaultValue)
        _dragValue = next
        root.moved(next)
        root.resetRequested()
        resetFlashAnim.restart()
        dialCanvas.requestPaint()
    }

    function _coarseStep() {
        const range = Math.abs(root.to - root.from)
        const ideal = range / 25.0
        if (root.stepSize > 0)
            return Math.max(root.stepSize, Math.round(ideal / root.stepSize) * root.stepSize)
        return ideal
    }

    function _formattedFallback() {
        void root._lang
        const decimals = root.stepSize >= 1.0 ? 0 : (root.stepSize >= 0.1 ? 1 : 2)
        return Number(root._effectiveValue).toLocaleString(Qt.locale(), "f", decimals)
    }

    on_DisplayNormalizedChanged: dialCanvas.requestPaint()
    on_DefaultNormalizedChanged: dialCanvas.requestPaint()
    on_HoverStrengthChanged: dialCanvas.requestPaint()
    on_ResetFlashChanged: dialCanvas.requestPaint()
    onAccentColorChanged: dialCanvas.requestPaint()
    onSecondaryColorChanged: dialCanvas.requestPaint()
    onHighlightColorChanged: dialCanvas.requestPaint()
    onSurfaceColorChanged: dialCanvas.requestPaint()
    onBorderColorChanged: dialCanvas.requestPaint()
    onTextColorChanged: dialCanvas.requestPaint()
    onMutedColorChanged: dialCanvas.requestPaint()
    onEnabledChanged: dialCanvas.requestPaint()
    onActiveFocusChanged: dialCanvas.requestPaint()
    onShowTicksChanged: dialCanvas.requestPaint()

    SequentialAnimation {
        id: resetFlashAnim
        NumberAnimation {
            target: root
            property: "_resetFlash"
            from: 0.0
            to: 1.0
            duration: 90
            easing.type: Easing.OutQuad
        }
        NumberAnimation {
            target: root
            property: "_resetFlash"
            from: 1.0
            to: 0.0
            duration: 280
            easing.type: Easing.OutCubic
        }
    }

    // Sculptural 270-degree machined rotary dial canvas.
    Canvas {
        id: dialCanvas
        width: root.dialSize
        height: root.dialSize
        anchors.top: parent.top
        anchors.horizontalCenter: parent.horizontalCenter
        antialiasing: true
        renderStrategy: Canvas.Cooperative

        Component.onCompleted: requestPaint()
        onWidthChanged: requestPaint()
        onHeightChanged: requestPaint()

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

        onPaint: {
            const ctx = getContext("2d")
            const w = width
            const h = height
            if (w <= 4 || h <= 4)
                return

            ctx.reset()
            ctx.clearRect(0, 0, w, h)

            const cx = w * 0.5
            const cy = h * 0.5
            const minSide = Math.min(w, h)
            const startAngle = Math.PI * 0.75   // 135 deg (bottom-left)
            const sweepAngle = Math.PI * 1.50   // 270 deg clockwise sweep
            const endAngle = startAngle + sweepAngle

            const norm = root._clamp(root._displayNormalized, 0.0, 1.0)
            const activeAngle = startAngle + norm * sweepAngle
            const defaultAngle = startAngle + root._defaultNormalized * sweepAngle

            const isEnabled = root.enabled
            const isDragging = dragArea.dragging
            const hoverAmt = root._hoverStrength
            const flashAmt = root._resetFlash

            const cPrimary = isEnabled ? root.accentColor : root.mutedColor
            const cSecondary = isEnabled ? root.secondaryColor : root.mutedColor
            const cHighlight = isEnabled ? root.highlightColor : root.mutedColor
            const activeTipCol = mixColor(cPrimary, cSecondary, norm)

            const tickOuterR = minSide * 0.472
            const tickInnerMinorR = minSide * 0.436
            const tickInnerMajorR = minSide * 0.418
            const wellR = minSide * 0.398
            const trackR = minSide * 0.358
            const trackWidth = Math.max(3.0, minSide * 0.046)
            const capR = minSide * 0.284
            const innerR = capR - Math.max(1.5, minSide * 0.022)

            // 1. Ambient hover / drag / reset luminous aura behind the recessed dial well.
            if (isEnabled && (hoverAmt > 0.01 || flashAmt > 0.01)) {
                const haloAlpha = (isDragging ? 0.24 : 0.13) * hoverAmt + 0.26 * flashAmt
                const haloGrad = ctx.createRadialGradient(cx, cy, capR * 0.85, cx, cy, minSide * 0.49)
                haloGrad.addColorStop(0.0, rgbaStr(cPrimary, haloAlpha))
                haloGrad.addColorStop(0.62, rgbaStr(cSecondary, haloAlpha * 0.42))
                haloGrad.addColorStop(1.0, rgbaStr(cPrimary, 0.0))
                ctx.fillStyle = haloGrad
                ctx.beginPath()
                ctx.arc(cx, cy, minSide * 0.49, 0, Math.PI * 2)
                ctx.fill()
            }

            // Crisp outer focus halo ring cleanly separated from scale ticks.
            if (root.activeFocus && isEnabled) {
                ctx.strokeStyle = rgbaStr(cPrimary, 0.62)
                ctx.lineWidth = 1.2
                ctx.beginPath()
                ctx.arc(cx, cy, minSide * 0.488, 0, Math.PI * 2)
                ctx.stroke()
            }

            // 2. Deep recessed anodized circular shadow well.
            {
                const wellGrad = ctx.createRadialGradient(
                    cx + wellR * 0.14, cy + wellR * 0.16, capR * 0.72,
                    cx, cy, wellR
                )
                wellGrad.addColorStop(0.0, "rgba(0, 0, 0, 0.72)")
                wellGrad.addColorStop(0.76, "rgba(0, 0, 0, 0.46)")
                wellGrad.addColorStop(1.0, rgbaStr(Qt.darker(root.surfaceColor, 1.55), 0.72))
                ctx.fillStyle = wellGrad
                ctx.beginPath()
                ctx.arc(cx, cy, wellR, 0, Math.PI * 2)
                ctx.fill()

                // Recessed bevel rim: dark top-left inner shadow + subtle bottom-right catch-light.
                const wellRim = ctx.createLinearGradient(cx - wellR, cy - wellR, cx + wellR, cy + wellR)
                wellRim.addColorStop(0.0, "rgba(0, 0, 0, 0.65)")
                wellRim.addColorStop(0.48, "rgba(0, 0, 0, 0.20)")
                wellRim.addColorStop(1.0, "rgba(255, 255, 255, 0.10)")
                ctx.strokeStyle = wellRim
                ctx.lineWidth = 1.05
                ctx.beginPath()
                ctx.arc(cx, cy, wellR, 0, Math.PI * 2)
                ctx.stroke()
            }

            // 3. 21 fine radial precision scale micro-ticks around the 270-degree sweep.
            if (root.showTicks) {
                const tickSteps = 20 // 0..20 inclusive = exactly 21 precision micro-ticks
                for (let i = 0; i <= tickSteps; ++i) {
                    const frac = i / tickSteps
                    const ang = startAngle + frac * sweepAngle
                    const major = (i % 5 === 0)
                    const lit = isEnabled && (frac <= norm + 0.01) && norm > 0.004
                    const r0 = major ? tickInnerMajorR : tickInnerMinorR
                    const r1 = tickOuterR

                    const cosA = Math.cos(ang)
                    const sinA = Math.sin(ang)
                    const x0 = cx + cosA * r0
                    const y0 = cy + sinA * r0
                    const x1 = cx + cosA * r1
                    const y1 = cy + sinA * r1

                    if (lit) {
                        const tickCol = mixColor(cPrimary, cSecondary, frac)
                        // Subtle backlit fiber-optic glow behind illuminated ticks.
                        ctx.strokeStyle = rgbaStr(tickCol, major ? 0.30 : 0.16)
                        ctx.lineWidth = major ? 3.2 : 2.2
                        ctx.lineCap = "round"
                        ctx.beginPath()
                        ctx.moveTo(x0, y0)
                        ctx.lineTo(x1, y1)
                        ctx.stroke()

                        ctx.strokeStyle = rgbaStr(tickCol, major ? 0.94 : 0.68)
                        ctx.lineWidth = major ? 1.35 : 0.95
                        ctx.beginPath()
                        ctx.moveTo(x0, y0)
                        ctx.lineTo(x1, y1)
                        ctx.stroke()
                    } else {
                        ctx.strokeStyle = rgbaStr(root.mutedColor, major ? 0.44 : 0.22)
                        ctx.lineWidth = major ? 1.15 : 0.85
                        ctx.lineCap = "round"
                        ctx.beginPath()
                        ctx.moveTo(x0, y0)
                        ctx.lineTo(x1, y1)
                        ctx.stroke()
                    }
                }
            }

            // Quiet precision default-value detent dot along the outer channel rim.
            {
                const defR = trackR + trackWidth * 0.88
                const dx = cx + Math.cos(defaultAngle) * defR
                const dy = cy + Math.sin(defaultAngle) * defR
                ctx.fillStyle = rgbaStr(root.textColor, isEnabled ? 0.36 : 0.16)
                ctx.beginPath()
                ctx.arc(dx, dy, 1.25, 0, Math.PI * 2)
                ctx.fill()
            }

            // 4. Recessed machined 270-degree LED channel track.
            ctx.lineCap = "round"
            ctx.strokeStyle = "rgba(0, 0, 0, 0.68)"
            ctx.lineWidth = trackWidth + 1.6
            ctx.beginPath()
            ctx.arc(cx, cy, trackR, startAngle, endAngle)
            ctx.stroke()

            ctx.strokeStyle = rgbaStr(root.borderColor, isEnabled ? 0.58 : 0.32)
            ctx.lineWidth = trackWidth
            ctx.beginPath()
            ctx.arc(cx, cy, trackR, startAngle, endAngle)
            ctx.stroke()

            // 5. Multi-pass glowing luminous progress arc (accentColor -> secondaryColor).
            if (norm > 0.003) {
                const segs = Math.max(10, Math.ceil(norm * 44))

                if (isEnabled) {
                    // Pass A: Soft wide outer LED bloom.
                    for (let s = 0; s < segs; ++s) {
                        const f0 = (s / segs) * norm
                        const f1 = ((s + 1) / segs) * norm
                        const a0 = startAngle + f0 * sweepAngle
                        const a1 = startAngle + f1 * sweepAngle
                        const cMid = mixColor(cPrimary, cSecondary, (f0 + f1) * 0.5)
                        ctx.strokeStyle = rgbaStr(cMid, isDragging ? 0.18 : (0.11 + 0.06 * hoverAmt))
                        ctx.lineWidth = trackWidth * 3.1
                        ctx.lineCap = (s === 0 || s === segs - 1) ? "round" : "butt"
                        ctx.beginPath()
                        ctx.arc(cx, cy, trackR, a0, a1 + 0.012)
                        ctx.stroke()
                    }

                    // Pass B: Tight inner luminous LED halo.
                    for (let s = 0; s < segs; ++s) {
                        const f0 = (s / segs) * norm
                        const f1 = ((s + 1) / segs) * norm
                        const a0 = startAngle + f0 * sweepAngle
                        const a1 = startAngle + f1 * sweepAngle
                        const cMid = mixColor(cPrimary, cSecondary, (f0 + f1) * 0.5)
                        ctx.strokeStyle = rgbaStr(cMid, isDragging ? 0.36 : (0.24 + 0.09 * hoverAmt))
                        ctx.lineWidth = trackWidth * 1.85
                        ctx.lineCap = (s === 0 || s === segs - 1) ? "round" : "butt"
                        ctx.beginPath()
                        ctx.arc(cx, cy, trackR, a0, a1 + 0.012)
                        ctx.stroke()
                    }
                }

                // Pass C: Razor-crisp multi-stop core progress filament.
                for (let s = 0; s < segs; ++s) {
                    const f0 = (s / segs) * norm
                    const f1 = ((s + 1) / segs) * norm
                    const a0 = startAngle + f0 * sweepAngle
                    const a1 = startAngle + f1 * sweepAngle
                    const cMid = mixColor(cPrimary, cSecondary, (f0 + f1) * 0.5)
                    ctx.strokeStyle = rgbaStr(cMid, isEnabled ? 0.98 : 0.44)
                    ctx.lineWidth = trackWidth
                    ctx.lineCap = (s === 0 || s === segs - 1) ? "round" : "butt"
                    ctx.beginPath()
                    ctx.arc(cx, cy, trackR, a0, a1 + 0.014)
                    ctx.stroke()
                }

                // Radiant glowing specular tip dot at the leading edge of the arc.
                if (isEnabled) {
                    const tipX = cx + Math.cos(activeAngle) * trackR
                    const tipY = cy + Math.sin(activeAngle) * trackR

                    const tipBloom = ctx.createRadialGradient(tipX, tipY, 0.5, tipX, tipY, trackWidth * 1.8)
                    tipBloom.addColorStop(0.0, rgbaStr(cHighlight, 0.85))
                    tipBloom.addColorStop(0.45, rgbaStr(activeTipCol, 0.42))
                    tipBloom.addColorStop(1.0, rgbaStr(activeTipCol, 0.0))
                    ctx.fillStyle = tipBloom
                    ctx.beginPath()
                    ctx.arc(tipX, tipY, trackWidth * 1.8, 0, Math.PI * 2)
                    ctx.fill()

                    ctx.fillStyle = "rgba(255, 255, 255, 0.96)"
                    ctx.beginPath()
                    ctx.arc(tipX, tipY, trackWidth * 0.44, 0, Math.PI * 2)
                    ctx.fill()
                }
            }

            // 6. Sculptural brushed dark-metallic machined dial cap.
            // Deep soft multi-layer grounding drop shadow inside the well.
            {
                const shadowGrad = ctx.createRadialGradient(
                    cx + 0.8, cy + 3.2, capR * 0.45,
                    cx + 0.8, cy + 3.2, capR + 4.8
                )
                shadowGrad.addColorStop(0.0, "rgba(0, 0, 0, 0.82)")
                shadowGrad.addColorStop(0.68, "rgba(0, 0, 0, 0.48)")
                shadowGrad.addColorStop(1.0, "rgba(0, 0, 0, 0.0)")
                ctx.fillStyle = shadowGrad
                ctx.beginPath()
                ctx.arc(cx + 0.8, cy + 3.2, capR + 4.8, 0, Math.PI * 2)
                ctx.fill()

                // Tight contact ambient-occlusion rim shadow.
                ctx.fillStyle = "rgba(0, 0, 0, 0.64)"
                ctx.beginPath()
                ctx.arc(cx, cy + 1.6, capR + 0.6, 0, Math.PI * 2)
                ctx.fill()
            }

            // Outer chamfered machined bezel rim with crisp top-left specular highlight.
            {
                const rimGrad = ctx.createLinearGradient(cx - capR, cy - capR, cx + capR, cy + capR)
                rimGrad.addColorStop(0.00, "rgba(255, 255, 255, " + (isEnabled ? (0.24 + 0.10 * hoverAmt).toFixed(3) : "0.10") + ")")
                rimGrad.addColorStop(0.32, rgbaStr(Qt.lighter(root.surfaceColor, 1.65), 0.92))
                rimGrad.addColorStop(0.68, rgbaStr(Qt.darker(root.surfaceColor, 1.25), 0.95))
                rimGrad.addColorStop(1.00, "rgba(0, 0, 0, 0.86)")
                ctx.fillStyle = rimGrad
                ctx.beginPath()
                ctx.arc(cx, cy, capR, 0, Math.PI * 2)
                ctx.fill()
            }

            // Brushed dark-anodized metallic dial cap face with directional radial sheen.
            {
                const faceGrad = ctx.createRadialGradient(
                    cx - innerR * 0.34, cy - innerR * 0.36, innerR * 0.08,
                    cx + innerR * 0.10, cy + innerR * 0.14, innerR * 1.28
                )
                const hiMetal = Qt.lighter(root.surfaceColor, isDragging ? 1.68 : (1.52 + 0.10 * hoverAmt))
                const midMetal = Qt.lighter(root.surfaceColor, 1.12)
                const deepMetal = Qt.darker(root.surfaceColor, 1.48)
                faceGrad.addColorStop(0.00, rgbaStr(hiMetal, 1.0))
                faceGrad.addColorStop(0.42, rgbaStr(midMetal, 1.0))
                faceGrad.addColorStop(0.84, rgbaStr(deepMetal, 1.0))
                faceGrad.addColorStop(1.00, "rgba(6, 6, 8, 1.0)")
                ctx.fillStyle = faceGrad
                ctx.beginPath()
                ctx.arc(cx, cy, innerR, 0, Math.PI * 2)
                ctx.fill()

                // Subtle CNC turned-metal concentric lathe micro-grooves.
                const rings = [0.84, 0.64, 0.42]
                for (let rIdx = 0; rIdx < rings.length; ++rIdx) {
                    ctx.strokeStyle = "rgba(255, 255, 255, " + (isEnabled ? (0.048 - rIdx * 0.008).toFixed(3) : "0.020") + ")"
                    ctx.lineWidth = 0.7
                    ctx.beginPath()
                    ctx.arc(cx, cy, innerR * rings[rIdx], 0, Math.PI * 2)
                    ctx.stroke()
                }

                // Crisp top-left inner specular rim crescent (rgba(255,255,255,0.16)).
                ctx.strokeStyle = "rgba(255, 255, 255, " + (isEnabled ? (0.16 + 0.08 * hoverAmt).toFixed(3) : "0.07") + ")"
                ctx.lineWidth = 1.0
                ctx.lineCap = "round"
                ctx.beginPath()
                ctx.arc(cx, cy, innerR - 0.5, Math.PI * 0.92, Math.PI * 1.62)
                ctx.stroke()

                // Subtle colored ambient reflection kissed onto the bevel near the indicator notch.
                if (isEnabled && norm > 0.01) {
                    ctx.strokeStyle = rgbaStr(activeTipCol, 0.24 + 0.16 * hoverAmt)
                    ctx.lineWidth = 1.15
                    ctx.lineCap = "round"
                    ctx.beginPath()
                    ctx.arc(cx, cy, innerR - 0.4, activeAngle - 0.42, activeAngle + 0.42)
                    ctx.stroke()
                }
            }

            // Reset confirmation ripple flash ring around the cap bezel.
            if (flashAmt > 0.01) {
                ctx.strokeStyle = rgbaStr(cHighlight, flashAmt * 0.88)
                ctx.lineWidth = 1.6
                ctx.beginPath()
                ctx.arc(cx, cy, capR + 1.0 + flashAmt * 3.0, 0, Math.PI * 2)
                ctx.stroke()
            }

            // 7. Razor-sharp glowing indicator line / machined notch.
            {
                const cosAct = Math.cos(activeAngle)
                const sinAct = Math.sin(activeAngle)
                const needleStart = innerR * 0.30
                const needleEnd = innerR * 0.88

                const nx0 = cx + cosAct * needleStart
                const ny0 = cy + sinAct * needleStart
                const nx1 = cx + cosAct * needleEnd
                const ny1 = cy + sinAct * needleEnd

                // Engraved notch micro-channel shadow.
                ctx.strokeStyle = "rgba(0, 0, 0, 0.65)"
                ctx.lineWidth = 3.4
                ctx.lineCap = "round"
                ctx.beginPath()
                ctx.moveTo(nx0, ny0 + 0.8)
                ctx.lineTo(nx1, ny1 + 0.8)
                ctx.stroke()

                // Soft colored glowing aura around the indicator notch.
                if (isEnabled) {
                    ctx.strokeStyle = rgbaStr(activeTipCol, isDragging ? 0.55 : (0.34 + 0.16 * hoverAmt))
                    ctx.lineWidth = 4.2
                    ctx.lineCap = "round"
                    ctx.beginPath()
                    ctx.moveTo(nx0, ny0)
                    ctx.lineTo(nx1, ny1)
                    ctx.stroke()
                }

                // Razor-sharp luminous core indicator notch.
                ctx.strokeStyle = isEnabled
                    ? (isDragging ? "rgba(255, 255, 255, 0.98)" : rgbaStr(mixColor(root.textColor, activeTipCol, 0.25), 0.96))
                    : rgbaStr(root.mutedColor, 0.50)
                ctx.lineWidth = 2.0
                ctx.lineCap = "round"
                ctx.beginPath()
                ctx.moveTo(nx0, ny0)
                ctx.lineTo(nx1, ny1)
                ctx.stroke()

                // Radiant luminous accent bead at outer notch tip.
                if (isEnabled) {
                    ctx.fillStyle = rgbaStr(activeTipCol, 0.98)
                    ctx.beginPath()
                    ctx.arc(nx1, ny1, 1.75, 0, Math.PI * 2)
                    ctx.fill()

                    ctx.fillStyle = "rgba(255, 255, 255, 0.92)"
                    ctx.beginPath()
                    ctx.arc(nx1, ny1, 0.85, 0, Math.PI * 2)
                    ctx.fill()
                }
            }
        }
    }

    // Smooth vertical drag, Shift ultra-fine precision, wheel, and double-click reset.
    MouseArea {
        id: dragArea
        anchors.fill: dialCanvas
        anchors.margins: -6
        enabled: root.enabled
        hoverEnabled: true
        preventStealing: true
        acceptedButtons: Qt.LeftButton
        cursorShape: !root.enabled
                     ? Qt.ArrowCursor
                     : (dragging ? Qt.ClosedHandCursor : (containsMouse ? Qt.PointingHandCursor : Qt.ArrowCursor))

        property bool dragging: false
        property real pressY: 0
        property real startValue: 0

        onPressed: (mouse) => {
            root.forceActiveFocus()
            pressY = mouse.y
            startValue = root.value
            root._dragValue = startValue
            dragging = true
            dialCanvas.requestPaint()
        }

        onPositionChanged: (mouse) => {
            if (!dragging)
                return
            const fine = (mouse.modifiers & Qt.ShiftModifier) ? 0.25 : 1.0
            const travelPx = 150.0
            const dy = pressY - mouse.y
            const delta = (dy / travelPx) * root._span * fine
            root._commitValue(startValue + delta)
        }

        onReleased: {
            dragging = false
            dialCanvas.requestPaint()
        }

        onCanceled: {
            dragging = false
            dialCanvas.requestPaint()
        }

        onDoubleClicked: {
            dragging = false
            root._resetToDefault()
        }

        onWheel: (wheel) => {
            wheel.accepted = true
            const dir = wheel.angleDelta.y > 0 ? 1 : (wheel.angleDelta.y < 0 ? -1 : 0)
            if (dir === 0)
                return
            const step = (wheel.modifiers & Qt.ShiftModifier)
                         ? (root.stepSize > 0 ? root.stepSize : Math.abs(root._span) / 100.0)
                         : root._coarseStep()
            const signedDir = root.to >= root.from ? dir : -dir
            root._commitValue(root.value + signedDir * step)
        }
    }

    // Crisp, spacious bold tabular monospace value readout directly below the dial.
    Text {
        id: valueLabel
        anchors.top: dialCanvas.bottom
        anchors.topMargin: 6
        anchors.left: parent.left
        anchors.right: parent.right
        horizontalAlignment: Text.AlignHCenter
        elide: Text.ElideRight
        font.family: root.monoFont
        font.pixelSize: 13
        font.weight: Font.Bold
        color: !root.enabled
               ? root.mutedColor
               : (dragArea.dragging ? root.accentColor : root.textColor)
        text: root.displayValue.length > 0 ? root.displayValue : root._formattedFallback()

        Behavior on color {
            ColorAnimation { duration: 120 }
        }
    }

    // Clean plain-English hardware label below the readout.
    Text {
        id: titleLabel
        visible: root.label.length > 0
        anchors.top: valueLabel.bottom
        anchors.topMargin: 3
        anchors.left: parent.left
        anchors.right: parent.right
        horizontalAlignment: Text.AlignHCenter
        elide: Text.ElideRight
        font.family: root.sansFont
        font.pixelSize: 12
        font.weight: Font.Medium
        color: root.enabled ? root.textColor : root.mutedColor
        opacity: root.enabled ? 0.92 : 0.55
        text: root.label
    }

    // Subtle quiet 1-line subtitle.
    Text {
        id: subtitleLabel
        visible: root.subtitle.length > 0
        anchors.top: titleLabel.bottom
        anchors.topMargin: 2
        anchors.left: parent.left
        anchors.right: parent.right
        horizontalAlignment: Text.AlignHCenter
        elide: Text.ElideRight
        font.family: root.sansFont
        font.pixelSize: 10
        color: root.mutedColor
        opacity: root.enabled ? 0.80 : 0.45
        text: root.subtitle
    }

    // Accessible keyboard fine & coarse control.
    Keys.onUpPressed: (event) => {
        if (!root.enabled)
            return
        const step = (event.modifiers & Qt.ShiftModifier)
                     ? (root.stepSize > 0 ? root.stepSize : Math.abs(root._span) / 100.0)
                     : root._coarseStep()
        const dir = root.to >= root.from ? 1 : -1
        root._commitValue(root.value + dir * step)
        event.accepted = true
    }

    Keys.onRightPressed: (event) => {
        if (!root.enabled)
            return
        const step = (event.modifiers & Qt.ShiftModifier)
                     ? (root.stepSize > 0 ? root.stepSize : Math.abs(root._span) / 100.0)
                     : root._coarseStep()
        const dir = root.to >= root.from ? 1 : -1
        root._commitValue(root.value + dir * step)
        event.accepted = true
    }

    Keys.onDownPressed: (event) => {
        if (!root.enabled)
            return
        const step = (event.modifiers & Qt.ShiftModifier)
                     ? (root.stepSize > 0 ? root.stepSize : Math.abs(root._span) / 100.0)
                     : root._coarseStep()
        const dir = root.to >= root.from ? -1 : 1
        root._commitValue(root.value + dir * step)
        event.accepted = true
    }

    Keys.onLeftPressed: (event) => {
        if (!root.enabled)
            return
        const step = (event.modifiers & Qt.ShiftModifier)
                     ? (root.stepSize > 0 ? root.stepSize : Math.abs(root._span) / 100.0)
                     : root._coarseStep()
        const dir = root.to >= root.from ? -1 : 1
        root._commitValue(root.value + dir * step)
        event.accepted = true
    }

    Keys.onPressed: (event) => {
        if (!root.enabled)
            return
        if (event.key === Qt.Key_Home) {
            root._commitValue(root.from)
            event.accepted = true
        } else if (event.key === Qt.Key_End) {
            root._commitValue(root.to)
            event.accepted = true
        } else if (event.key === Qt.Key_0 || event.key === Qt.Key_Backspace || event.key === Qt.Key_Delete) {
            root._resetToDefault()
            event.accepted = true
        }
    }
}
