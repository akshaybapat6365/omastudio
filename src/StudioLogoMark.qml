import QtQuick

// Iconic luminous sculpted acoustic-aperture brand mark for Studio Audio (`omastudio`),
// synchronized 1:1 with `pkgbuild/omastudio.svg`.
// Renders a machined obsidian glass tile with diagonal Fresnel copper/jewel specular rim,
// twin concentric precision driver rings, deep recessed acoustic diaphragm cavity, and a
// radiant glowing harmonic wave crest. Adapts live to StudioPalette & live audio energy.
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

    // Optional live energy (0.0..1.0) for a restrained luminous breathing pulse in the wave crest.
    property real energy: 0.0
    property bool bypassed: false

    // Tile corner radius: -1 uses sculpted squircle geometry (~23.5% of size, matching omastudio.svg);
    // >= 0 sets an explicit pixel radius override.
    property int cornerRadius: -1
    property bool showTile: true

    readonly property real _effectiveRadius: {
        var sz = Math.min(width, height)
        var maxR = sz * 0.30
        if (cornerRadius >= 0)
            return Math.min(maxR, cornerRadius)
        // Always sculptural rounded obsidian tile (matches rx=15 on 64px in omastudio.svg).
        return Math.min(maxR, sz * 0.235)
    }
    readonly property real _clampedEnergy: Math.max(0.0, Math.min(1.0, energy))

    Canvas {
        id: markCanvas
        anchors.fill: parent
        antialiasing: true
        renderStrategy: Canvas.Cooperative

        onWidthChanged: requestPaint()
        onHeightChanged: requestPaint()

        Connections {
            target: root
            function onTileColorChanged() { markCanvas.requestPaint() }
            function onBorderColorChanged() { markCanvas.requestPaint() }
            function onPrimaryColorChanged() { markCanvas.requestPaint() }
            function onSecondaryColorChanged() { markCanvas.requestPaint() }
            function onHighlightColorChanged() { markCanvas.requestPaint() }
            function onEnergyChanged() { markCanvas.requestPaint() }
            function onBypassedChanged() { markCanvas.requestPaint() }
            function onCornerRadiusChanged() { markCanvas.requestPaint() }
            function onShowTileChanged() { markCanvas.requestPaint() }
            function on_EffectiveRadiusChanged() { markCanvas.requestPaint() }
        }

        function _roundedRect(ctx, x, y, w, h, r) {
            var rr = Math.max(0, Math.min(r, Math.min(w, h) * 0.5))
            ctx.beginPath()
            if (rr <= 0.01) {
                ctx.rect(x, y, w, h)
            } else {
                ctx.moveTo(x + rr, y)
                ctx.lineTo(x + w - rr, y)
                ctx.arcTo(x + w, y, x + w, y + rr, rr)
                ctx.lineTo(x + w, y + h - rr)
                ctx.arcTo(x + w, y + h, x + w - rr, y + h, rr)
                ctx.lineTo(x + rr, y + h)
                ctx.arcTo(x, y + h, x, y + h - rr, rr)
                ctx.lineTo(x, y + rr)
                ctx.arcTo(x, y, x + rr, y, rr)
                ctx.closePath()
            }
        }

        onPaint: {
            var ctx = getContext("2d")
            ctx.reset()
            var sz = Math.min(width, height)
            if (sz <= 2)
                return

            var ox = (width - sz) * 0.5
            var oy = (height - sz) * 0.5
            var scale = sz / 64.0

            ctx.save()
            ctx.translate(ox, oy)
            ctx.scale(scale, scale)

            var pri = root.primaryColor
            var sec = root.secondaryColor
            var hi = root.highlightColor
            var e = root.bypassed ? 0.0 : root._clampedEnergy
            var alphaScale = root.bypassed ? 0.46 : 1.0

            // 1. Machined obsidian smoked-glass tile with diagonal Fresnel specular rim.
            if (root.showTile) {
                var tileR = (root._effectiveRadius / Math.max(0.01, scale))
                var tileGrad = ctx.createLinearGradient(2, 0, 62, 64)
                tileGrad.addColorStop(0.00, Qt.lighter(root.tileColor, 1.55))
                tileGrad.addColorStop(0.42, root.tileColor)
                tileGrad.addColorStop(1.00, Qt.darker(root.tileColor, 1.55))

                _roundedRect(ctx, 1.0, 1.0, 62.0, 62.0, tileR)
                ctx.fillStyle = tileGrad
                ctx.fill()

                // Delicate concave top liquid-glass sheen clipped inside the tile.
                ctx.save()
                _roundedRect(ctx, 1.5, 1.5, 61.0, 61.0, Math.max(0, tileR - 0.5))
                ctx.clip()

                var sheenGrad = ctx.createLinearGradient(0, 0, 0, 32)
                sheenGrad.addColorStop(0.00, Qt.rgba(1.0, 1.0, 1.0, 0.11 * alphaScale))
                sheenGrad.addColorStop(0.45, Qt.rgba(sec.r, sec.g, sec.b, 0.035 * alphaScale))
                sheenGrad.addColorStop(1.00, Qt.rgba(1.0, 1.0, 1.0, 0.00))
                ctx.fillStyle = sheenGrad
                ctx.beginPath()
                ctx.ellipse(-6, -12, 76, 40)
                ctx.fill()
                ctx.restore()

                // Outer Fresnel metallic rim (bright upper-left copper/jewel catch-light).
                var fresnelGrad = ctx.createLinearGradient(2, 2, 62, 62)
                fresnelGrad.addColorStop(0.00, Qt.rgba(hi.r, hi.g, hi.b, 0.62 * alphaScale))
                fresnelGrad.addColorStop(0.24, Qt.rgba(sec.r, sec.g, sec.b, 0.54 * alphaScale))
                fresnelGrad.addColorStop(0.54, Qt.rgba(pri.r, pri.g, pri.b, 0.36 * alphaScale))
                fresnelGrad.addColorStop(0.80, Qt.rgba(root.borderColor.r, root.borderColor.g, root.borderColor.b, 0.55))
                fresnelGrad.addColorStop(1.00, Qt.rgba(0.0, 0.0, 0.0, 0.72))
                _roundedRect(ctx, 1.0, 1.0, 62.0, 62.0, tileR)
                ctx.lineWidth = 1.45
                ctx.strokeStyle = fresnelGrad
                ctx.stroke()

                // Inner subtle recessed top specular edge.
                _roundedRect(ctx, 2.3, 2.3, 59.4, 59.4, Math.max(0, tileR - 1.2))
                ctx.lineWidth = 0.65
                ctx.strokeStyle = Qt.rgba(1.0, 1.0, 1.0, 0.08 * alphaScale)
                ctx.stroke()
            }

            // 2. Luminous centered acoustic core aura radiating inside the obsidian chamber.
            var coreGlow = ctx.createRadialGradient(32, 32, 1.0, 32, 32, 25.0)
            coreGlow.addColorStop(0.00, Qt.rgba(pri.r, pri.g, pri.b, (0.30 + e * 0.18) * alphaScale))
            coreGlow.addColorStop(0.45, Qt.rgba(sec.r, sec.g, sec.b, (0.12 + e * 0.08) * alphaScale))
            coreGlow.addColorStop(0.78, Qt.rgba(pri.r, pri.g, pri.b, 0.03 * alphaScale))
            coreGlow.addColorStop(1.00, Qt.rgba(pri.r, pri.g, pri.b, 0.00))
            ctx.beginPath()
            ctx.arc(32, 32, 25.0, 0, Math.PI * 2)
            ctx.fillStyle = coreGlow
            ctx.fill()

            // 3. Outer machined transducer surround ring (Ring 1: r = 22.8).
            // Recessed groove shadow immediately beneath the outer ring for sculpted depth.
            ctx.beginPath()
            ctx.arc(32, 32.5, 22.8, 0, Math.PI * 2)
            ctx.lineWidth = 2.4
            ctx.strokeStyle = Qt.rgba(0.0, 0.0, 0.0, 0.50)
            ctx.stroke()

            var outerGrad = ctx.createLinearGradient(10, 8, 54, 56)
            outerGrad.addColorStop(0.00, Qt.rgba(hi.r, hi.g, hi.b, 0.82 * alphaScale))
            outerGrad.addColorStop(0.32, Qt.rgba(sec.r, sec.g, sec.b, 0.78 * alphaScale))
            outerGrad.addColorStop(0.66, Qt.rgba(pri.r, pri.g, pri.b, 0.84 * alphaScale))
            outerGrad.addColorStop(1.00, Qt.rgba(pri.r * 0.45, pri.g * 0.45, pri.b * 0.45, 0.62 * alphaScale))

            ctx.beginPath()
            ctx.arc(32, 32, 22.8, 0, Math.PI * 2)
            ctx.lineWidth = 1.55
            ctx.strokeStyle = outerGrad
            ctx.stroke()

            // Precision 12-o'clock & 6-o'clock micro calibration notches.
            ctx.strokeStyle = Qt.rgba(sec.r, sec.g, sec.b, 0.56 * alphaScale)
            ctx.lineWidth = 1.25
            ctx.lineCap = "round"
            ctx.beginPath()
            ctx.moveTo(32, 6.8)
            ctx.lineTo(32, 9.6)
            ctx.moveTo(32, 54.4)
            ctx.lineTo(32, 57.2)
            ctx.stroke()

            // 4. Recessed inner acoustic driver aperture (Ring 2: r = 16.0).
            var coneFill = ctx.createRadialGradient(29, 27, 1.5, 32, 32, 16.2)
            coneFill.addColorStop(0.00, Qt.rgba(pri.r, pri.g, pri.b, (0.16 + e * 0.08) * alphaScale))
            coneFill.addColorStop(0.55, Qt.rgba(0.04, 0.032, 0.03, 0.82))
            coneFill.addColorStop(1.00, Qt.rgba(0.015, 0.012, 0.012, 0.96))
            ctx.beginPath()
            ctx.arc(32, 32, 16.0, 0, Math.PI * 2)
            ctx.fillStyle = coneFill
            ctx.fill()

            // Crisp metallic bevel ring framing the acoustic aperture.
            var innerGrad = ctx.createLinearGradient(16, 14, 48, 50)
            innerGrad.addColorStop(0.00, Qt.rgba(hi.r, hi.g, hi.b, 0.96 * alphaScale))
            innerGrad.addColorStop(0.36, Qt.rgba(sec.r, sec.g, sec.b, 0.94 * alphaScale))
            innerGrad.addColorStop(0.72, Qt.rgba(pri.r, pri.g, pri.b, 0.92 * alphaScale))
            innerGrad.addColorStop(1.00, Qt.rgba(pri.r * 0.52, pri.g * 0.52, pri.b * 0.52, 0.72 * alphaScale))
            ctx.beginPath()
            ctx.arc(32, 32, 16.0, 0, Math.PI * 2)
            ctx.lineWidth = 1.95
            ctx.strokeStyle = innerGrad
            ctx.stroke()

            // 5. Glowing harmonic wave crest suspended cleanly inside the driver aperture.
            var amp = 1.0 + e * 0.13
            function drawWavePath() {
                ctx.beginPath()
                ctx.moveTo(15.0, 32.0)
                ctx.bezierCurveTo(18.2, 32.0, 19.5, 32.0 + 5.6 * amp, 22.3, 32.0 + 5.6 * amp)
                ctx.bezierCurveTo(25.3, 32.0 + 5.6 * amp, 27.8, 32.0 - 11.8 * amp, 32.0, 32.0 - 11.8 * amp)
                ctx.bezierCurveTo(36.2, 32.0 - 11.8 * amp, 38.7, 32.0 + 5.6 * amp, 41.7, 32.0 + 5.6 * amp)
                ctx.bezierCurveTo(44.5, 32.0 + 5.6 * amp, 45.8, 32.0, 49.0, 32.0)
            }

            ctx.lineCap = "round"
            ctx.lineJoin = "round"

            // Three-pass smooth optical bloom behind the harmonic crest.
            drawWavePath()
            ctx.lineWidth = 7.6
            ctx.strokeStyle = Qt.rgba(pri.r, pri.g, pri.b, (0.09 + e * 0.08) * alphaScale)
            ctx.stroke()

            drawWavePath()
            ctx.lineWidth = 4.8
            ctx.strokeStyle = Qt.rgba(pri.r, pri.g, pri.b, (0.20 + e * 0.11) * alphaScale)
            ctx.stroke()

            drawWavePath()
            ctx.lineWidth = 3.2
            ctx.strokeStyle = Qt.rgba(sec.r, sec.g, sec.b, (0.34 + e * 0.12) * alphaScale)
            ctx.stroke()

            // Main luminous metallic harmonic crest stroke.
            var waveGrad = ctx.createLinearGradient(15.0, 32, 49.0, 32)
            waveGrad.addColorStop(0.00, Qt.rgba(pri.r, pri.g, pri.b, 0.96 * alphaScale))
            waveGrad.addColorStop(0.26, Qt.rgba(sec.r, sec.g, sec.b, 0.99 * alphaScale))
            waveGrad.addColorStop(0.50, Qt.rgba(hi.r, hi.g, hi.b, 1.00 * alphaScale))
            waveGrad.addColorStop(0.74, Qt.rgba(sec.r, sec.g, sec.b, 0.99 * alphaScale))
            waveGrad.addColorStop(1.00, Qt.rgba(pri.r, pri.g, pri.b, 0.96 * alphaScale))

            drawWavePath()
            ctx.lineWidth = 2.55
            ctx.strokeStyle = waveGrad
            ctx.stroke()

            // Ultra-crisp white-hot specular filament along the harmonic peak.
            var filamentGrad = ctx.createLinearGradient(17.0, 32, 47.0, 32)
            filamentGrad.addColorStop(0.00, Qt.rgba(1.0, 1.0, 1.0, 0.00))
            filamentGrad.addColorStop(0.32, Qt.rgba(1.0, 1.0, 1.0, 0.42 * alphaScale))
            filamentGrad.addColorStop(0.50, Qt.rgba(1.0, 1.0, 1.0, 0.85 * alphaScale))
            filamentGrad.addColorStop(0.68, Qt.rgba(1.0, 1.0, 1.0, 0.42 * alphaScale))
            filamentGrad.addColorStop(1.00, Qt.rgba(1.0, 1.0, 1.0, 0.00))

            drawWavePath()
            ctx.lineWidth = 0.95
            ctx.strokeStyle = filamentGrad
            ctx.stroke()

            // 6. Twin luminous stereo L/R transducer anchor glints on the outer surround ring.
            ctx.fillStyle = Qt.rgba(pri.r, pri.g, pri.b, 0.30 * alphaScale)
            ctx.beginPath()
            ctx.arc(9.2, 32.0, 2.8, 0, Math.PI * 2)
            ctx.arc(54.8, 32.0, 2.8, 0, Math.PI * 2)
            ctx.fill()

            ctx.fillStyle = Qt.rgba(hi.r, hi.g, hi.b, 0.96 * alphaScale)
            ctx.beginPath()
            ctx.arc(9.2, 32.0, 1.55, 0, Math.PI * 2)
            ctx.arc(54.8, 32.0, 1.55, 0, Math.PI * 2)
            ctx.fill()

            ctx.restore()
        }
    }
}
