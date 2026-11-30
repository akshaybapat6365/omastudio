#version 440

layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;

layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    vec4 primaryColor;
    vec4 secondaryColor;
    vec4 highlightColor;
    vec4 gridColor;
    vec4 surfaceColor;
    float glowIntensity;
    float bassEnergy;
    float midEnergy;
    float phase;
    float bypassed;
    float rtaMode;
    float showGridLines;
    float viewWidth;
    float viewHeight;
};

layout(binding = 1) uniform sampler2D specTex;

float luma(vec3 c) {
    return dot(c, vec3(0.2126, 0.7152, 0.0722));
}

// Smooth Catmull-Rom cubic interpolation across the 64 frequency bands in specTex.
vec4 sampleRowCubic(float u, float rowV) {
    float fx = clamp(u, 0.0, 1.0) * 63.0;
    float idx = floor(fx);
    float t = fx - idx;

    float x0 = (max(0.0, idx - 1.0) + 0.5) / 64.0;
    float x1 = (idx + 0.5) / 64.0;
    float x2 = (min(63.0, idx + 1.0) + 0.5) / 64.0;
    float x3 = (min(63.0, idx + 2.0) + 0.5) / 64.0;

    vec4 p0 = texture(specTex, vec2(x0, rowV));
    vec4 p1 = texture(specTex, vec2(x1, rowV));
    vec4 p2 = texture(specTex, vec2(x2, rowV));
    vec4 p3 = texture(specTex, vec2(x3, rowV));

    float t2 = t * t;
    float t3 = t2 * t;
    vec4 res = 0.5 * (
        (2.0 * p1) +
        (-p0 + p2) * t +
        (2.0 * p0 - 5.0 * p1 + 4.0 * p2 - p3) * t2 +
        (-p0 + 3.0 * p1 - 3.0 * p2 + p3) * t3
    );
    return clamp(res, vec4(0.0), vec4(1.0));
}

vec3 jewelGradient(float u, vec3 pri, vec3 sec, vec3 hi) {
    vec3 c1 = mix(pri, sec, smoothstep(0.0, 0.56, u));
    return mix(c1, hi, smoothstep(0.50, 1.0, u));
}

// Optical blend helper: luminous additive bloom on dark obsidian, crisp pigmented tint on light surfaces!
vec3 opticalLayer(vec3 base, vec3 tint, float amount, float isLight) {
    float a = clamp(amount, 0.0, 1.0);
    vec3 darkOut = base + tint * amount;
    vec3 lightOut = mix(base, tint * 0.90, clamp(a * 0.92, 0.0, 0.94));
    return mix(darkOut, lightOut, isLight);
}

void main() {
    vec2 uv = qt_TexCoord0;
    vec2 res = max(vec2(viewWidth, viewHeight), vec2(1.0));
    float pxY = 1.0 / res.y;
    float pxX = 1.0 / res.x;

    float glow = clamp(glowIntensity, 0.0, 1.5);
    float byp = clamp(bypassed, 0.0, 1.0);
    float bass = clamp(bassEnergy, 0.0, 1.0);
    float mid = clamp(midEnergy, 0.0, 1.0);
    float gridOn = clamp(showGridLines, 0.0, 1.0);

    vec3 steel = vec3(0.56, 0.58, 0.62);
    vec3 pri = mix(primaryColor.rgb, steel, byp * 0.62);
    vec3 sec = mix(secondaryColor.rgb, steel, byp * 0.62);
    vec3 hi  = mix(highlightColor.rgb, vec3(0.78, 0.80, 0.84), byp * 0.58);

    // =========================================================================
    // MODE B: Transparent Live Velvet RTA Curtain layered behind FirCurveItem
    // =========================================================================
    if (rtaMode > 0.5) {
        vec4 r0 = sampleRowCubic(uv.x, 0.125); // R=left, G=avg, B=slow
        float avgBand = r0.g;
        float slowBand = r0.b;

        float rtaScale = mix(1.0, 0.48, byp);
        float waveH = avgBand * 0.78;
        float slowH = slowBand * 0.74;
        float yUp = 1.0 - uv.y;

        float underMask = 1.0 - smoothstep(waveH - pxY * 1.4, waveH + pxY * 1.4, yUp);
        float underSlow = 1.0 - smoothstep(slowH - pxY * 2.0, slowH + pxY * 2.0, yUp);

        vec3 rtaTint = jewelGradient(uv.x, pri, sec, hi);
        vec3 crestTint = mix(rtaTint, hi, 0.35);

        float gradV = clamp(yUp / max(waveH, 0.02), 0.0, 1.0);
        float fillAlpha = underMask * mix(0.03, 0.28, pow(gradV, 1.25)) * rtaScale;
        float slowAlpha = underSlow * 0.09 * rtaScale;

        float distWave = yUp - waveH;
        float innerSheen = exp(-max(-distWave, 0.0) * 24.0) * underMask * 0.14 * rtaScale * glow;
        float ridgeLine = exp(-abs(distWave) / max(pxY * 1.45, 0.003)) * 0.52 * rtaScale;
        float ridgeHalo = exp(-abs(distWave) / max(pxY * 7.5, 0.015)) * 0.15 * rtaScale * glow;

        vec3 col = rtaTint * (fillAlpha + slowAlpha + innerSheen)
                 + crestTint * (ridgeLine + ridgeHalo);
        float alpha = clamp(fillAlpha + slowAlpha + innerSheen + ridgeLine * 0.85 + ridgeHalo, 0.0, 0.85);

        float edgeMask = smoothstep(0.0, 0.012, uv.x) * (1.0 - smoothstep(0.988, 1.0, uv.x));
        alpha *= edgeMask;
        col *= edgeMask;

        fragColor = vec4(col, alpha) * qt_Opacity;
        return;
    }

    // =========================================================================
    // MODE A: Full Flagship Volumetric Silk Aurora + Mirrored Glass Reflection
    // =========================================================================
    vec3 surf = surfaceColor.rgb;
    float isLight = step(0.45, luma(surf));

    // 1. Deep obsidian OR clean frosted light studio chamber.
    vec3 bgTop = mix(surf * 1.12, min(vec3(1.0), surf * 1.03), isLight);
    vec3 bgBot = mix(surf * 0.62, surf * 0.93, isLight);
    vec3 col = mix(bgTop, bgBot, smoothstep(0.0, 1.0, uv.y));

    vec2 domeD = (uv - vec2(0.46, 0.66)) * vec2(1.15, 2.2);
    float dome = exp(-dot(domeD, domeD) * 2.4);
    float domeAmt = dome * (0.07 + 0.09 * bass + 0.06 * mid) * glow * mix(1.0, 0.25, byp) * mix(1.0, 0.38, isLight);
    col = opticalLayer(col, mix(pri, sec, uv.x), domeAmt, isLight);

    float padL = 0.028;
    float padR = 0.028;
    float horizonY = 0.72;
    float topPad = 0.06;
    float usableH = horizonY - topPad;
    float uPlot = clamp((uv.x - padL) / (1.0 - padL - padR), 0.0, 1.0);
    float insideX = smoothstep(padL - pxX * 2.0, padL + pxX, uv.x)
                  * (1.0 - smoothstep(1.0 - padR - pxX, 1.0 - padR + pxX * 2.0, uv.x));

    // 2. Whisper-fine acoustic horizon grid (toggleable via showGridLines).
    float hFade = smoothstep(padL, padL + 0.08, uv.x) * (1.0 - smoothstep(1.0 - padR - 0.08, 1.0 - padR, uv.x));
    if (gridOn > 0.5) {
        for (int g = 1; g <= 3; ++g) {
            float gy = horizonY - usableH * (float(g) * 0.25);
            float gl = 1.0 - smoothstep(0.0, pxY * 1.1, abs(uv.y - gy));
            col = mix(col, gridColor.rgb, gl * hFade * mix(0.28, 0.36, isLight));
        }
    }

    vec4 row0 = sampleRowCubic(uPlot, 0.125); // R=left, G=avg, B=slow
    vec4 row1 = sampleRowCubic(uPlot, 0.375); // R=right, G=stereoDiff, B=leftShaped
    vec4 row2 = sampleRowCubic(uPlot, 0.625); // R=peakCap, G=transient, B=slowPeak

    float idleWave = (0.012 + 0.008 * sin(uPlot * 14.0 + phase * 6.28318)) * (1.0 - byp * 0.5);
    float mainAmp = max(row0.g, idleWave) * 0.90;
    float slowAmp = max(row0.b, idleWave * 0.9) * 0.92;
    float rightAmp = max(row1.r, idleWave * 0.85) * 0.84;
    float peakAmp = max(row2.r, mainAmp) * 0.92;
    float spark = row2.g;

    vec3 waveCol = jewelGradient(uPlot, pri, sec, hi);
    vec3 backCol = jewelGradient(clamp(uPlot * 0.92 + 0.08, 0.0, 1.0), sec, pri, hi);

    // 3. Above horizon: multi-layer volumetric silk aurora waves.
    if (uv.y <= horizonY + pxY * 2.0) {
        float yAbove = clamp((horizonY - uv.y) / usableH, 0.0, 1.15);

        // Layer A: Back velvety slow-decay atmospheric aurora curtain.
        float underSlow = 1.0 - smoothstep(slowAmp - pxY * 3.0, slowAmp + pxY * 3.0, yAbove);
        float slowGrad = clamp(yAbove / max(slowAmp, 0.04), 0.0, 1.0);
        col = opticalLayer(col, backCol, underSlow * mix(0.05, 0.28, pow(slowGrad, 1.4)) * insideX * (0.7 + 0.3 * glow), isLight);
        float slowRim = exp(-abs(yAbove - slowAmp) * 28.0) * 0.16 * glow * insideX;
        col = opticalLayer(col, backCol, slowRim, isLight);

        // Layer B: Stereo right-channel silk veil.
        float underRight = 1.0 - smoothstep(rightAmp - pxY * 2.2, rightAmp + pxY * 2.2, yAbove);
        float rightGrad = clamp(yAbove / max(rightAmp, 0.04), 0.0, 1.0);
        col = opticalLayer(col, mix(sec, hi, 0.35), underRight * mix(0.03, 0.19, pow(rightGrad, 1.6)) * insideX, isLight);
        float rightLine = exp(-abs(yAbove - rightAmp) / max(pxY * 2.0, 0.004)) * 0.34 * insideX;
        col = opticalLayer(col, mix(sec, hi, 0.45), rightLine, isLight);

        // Layer C: Hero front volumetric silk curtain.
        float underMain = 1.0 - smoothstep(mainAmp - pxY * 1.6, mainAmp + pxY * 1.6, yAbove);
        float mainGrad = clamp(yAbove / max(mainAmp, 0.03), 0.0, 1.0);
        float curtainRibbon = 0.88 + 0.12 * sin(uPlot * 42.0 - phase * 4.0);
        float bodyWeight = mix(0.08, 0.62, pow(mainGrad, 1.32)) * curtainRibbon;
        vec3 bodyDark = mix(col, waveCol, 0.78) + waveCol * 0.20;
        vec3 bodyLight = mix(col, waveCol * 0.94, 0.72);
        col = mix(col, mix(bodyDark, bodyLight, isLight), underMain * bodyWeight * insideX);

        float dMain = yAbove - mainAmp;
        float outerHalo = exp(-abs(dMain) * 14.0) * (0.24 + 0.14 * spark) * glow * insideX * mix(1.0, 0.30, byp);
        float tightHalo = exp(-abs(dMain) * 44.0) * 0.46 * glow * insideX * mix(1.0, 0.35, byp);
        float coreLine  = exp(-abs(dMain) / max(pxY * 1.65, 0.0034)) * insideX;

        col = opticalLayer(col, waveCol, (outerHalo + tightHalo) * mix(1.0, 0.55, isLight), isLight);
        vec3 coreTint = mix(mix(waveCol, vec3(1.0), 0.60), waveCol * 0.72, isLight);
        col = mix(col, coreTint, clamp(coreLine * mix(0.96, 0.52, byp), 0.0, 1.0));

        // Layer D: Floating glowing peak-hold silk crest filament & harmonic orbs.
        float peakGap = peakAmp - mainAmp;
        if (peakAmp > 0.06) {
            float dPeak = abs(yAbove - peakAmp);
            float peakFilament = exp(-dPeak / max(pxY * 1.4, 0.003)) * (0.45 + 0.35 * clamp(peakGap * 4.0, 0.0, 1.0));
            float peakAura = exp(-dPeak * 28.0) * 0.18 * glow;
            col = opticalLayer(col, hi, (peakFilament + peakAura) * insideX * mix(1.0, 0.35, byp), isLight);

            float bandF = uPlot * 32.0;
            float cellX = fract(bandF) - 0.5;
            float cellCenterU = (floor(bandF) + 0.5) / 32.0;
            float cellPeak = texture(specTex, vec2(cellCenterU, 0.625)).r * 0.92;
            float cellLeft = texture(specTex, vec2(max(0.0, cellCenterU - 1.0 / 32.0), 0.625)).r * 0.92;
            float cellRight = texture(specTex, vec2(min(1.0, cellCenterU + 1.0 / 32.0), 0.625)).r * 0.92;
            float isLocalCrest = step(cellLeft, cellPeak + 0.002) * step(cellRight, cellPeak + 0.002) * step(0.16, cellPeak);

            if (isLocalCrest > 0.5) {
                vec2 orbD = vec2(cellX * (res.x * (1.0 - padL - padR) / 32.0),
                                 (yAbove - cellPeak) * (usableH * res.y));
                float rOrb = length(orbD);
                float orbGlow = exp(-rOrb * rOrb * 0.022) * 0.44 * glow;
                float orbCore = exp(-rOrb * rOrb * 0.24) * 0.92;
                vec3 orbCol = mix(mix(hi, vec3(1.0), 0.55), waveCol * 0.72, isLight);
                col = opticalLayer(col, waveCol, orbGlow * insideX * mix(1.0, 0.30, byp), isLight);
                col = mix(col, orbCol, clamp(orbCore * insideX * mix(1.0, 0.35, byp), 0.0, 1.0));
            }
        }
    }

    // 4. Below horizon: Mirrored dark/frosted-glass water reflection.
    if (uv.y > horizonY) {
        float reflDepth = clamp((uv.y - horizonY) / (1.0 - horizonY), 0.0, 1.0);
        float rippleU = clamp(uPlot + sin(uv.y * 140.0 + phase * 6.28318) * 0.0018 * reflDepth, 0.0, 1.0);
        vec4 rRefl = sampleRowCubic(rippleU, 0.125);
        float reflAmp = max(rRefl.g, idleWave) * 0.90;

        float yMirror = reflDepth * 0.92;
        float underRefl = 1.0 - smoothstep(reflAmp * 0.62 - 0.03, reflAmp * 0.62 + 0.04, yMirror);
        float fadeOut = exp(-reflDepth * 3.2) * (1.0 - smoothstep(0.68, 0.98, reflDepth));

        vec3 reflCol = jewelGradient(rippleU, pri, sec, hi);
        col = opticalLayer(col, reflCol, underRefl * fadeOut * (0.30 + 0.10 * glow) * insideX * mix(1.0, 0.35, byp), isLight);

        float crestRefl = exp(-abs(yMirror - reflAmp * 0.62) * 18.0) * fadeOut * 0.26 * glow * insideX;
        col = opticalLayer(col, mix(reflCol, hi, 0.4), crestRefl * mix(1.0, 0.35, byp), isLight);
    }

    // 5. Crisp luminous edge-faded horizon specular beam.
    float horizonLine = exp(-abs(uv.y - horizonY) / max(pxY * 1.15, 0.0022));
    float horizonGlow = exp(-abs(uv.y - horizonY) / max(pxY * 8.0, 0.014)) * 0.14 * glow;
    vec3 horCol = mix(mix(pri, hi, 0.48), mix(pri, sec, 0.5), isLight);
    col = opticalLayer(col, horCol, (horizonLine * 0.58 + horizonGlow) * hFade * mix(1.0, 0.38, byp), isLight);

    // 6. Subtle chamber vignette + top inner glass rim sheen.
    vec2 vD = (uv - vec2(0.5, 0.5)) * vec2(1.06, 1.12);
    float vig = smoothstep(0.54, 1.05, length(vD)) * mix(0.32, 0.05, isLight);
    col *= (1.0 - vig);

    float topRim = (1.0 - smoothstep(0.0, pxY * 1.5, uv.y)) * hFade * mix(0.10, 0.22, isLight);
    col += vec3(topRim);

    fragColor = vec4(clamp(col, 0.0, 1.0), 1.0) * qt_Opacity;
}
