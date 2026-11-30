#version 440

layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;

layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    vec4 primaryColor;
    vec4 secondaryColor;
    vec4 highlightColor;
    vec4 dangerColor;
    vec4 gridColor;
    vec4 surfaceColor;
    float stereoCorrelation;
    float stereoWidth;
    float bassEnergy;
    float glowIntensity;
    float spatialXtc;
    float showGridLines;
    float bypassed;
    float hasSignal;
    float viewWidth;
    float viewHeight;
};

layout(binding = 1) uniform sampler2D specTex;

float luma(vec3 c) {
    return dot(c, vec3(0.2126, 0.7152, 0.0722));
}

float sdSegment(vec2 p, vec2 a, vec2 b) {
    vec2 pa = p - a;
    vec2 ba = b - a;
    float h = clamp(dot(pa, ba) / max(dot(ba, ba), 1e-6), 0.0, 1.0);
    return length(pa - ba * h);
}

vec2 fetchLissajous(int idx) {
    float u = (float(idx) + 0.5) / 64.0;
    vec2 raw = texture(specTex, vec2(u, 0.875)).rg;
    return (raw * 2.0 - vec2(1.0)) * 0.90;
}

void main() {
    vec2 uv = qt_TexCoord0;
    vec2 res = max(vec2(viewWidth, viewHeight), vec2(1.0));
    float minDim = min(res.x, res.y);
    float radiusPx = minDim * 0.395;
    vec2 centerPx = res * vec2(0.5, 0.50);

    vec2 pPx = qt_TexCoord0 * res - centerPx;
    vec2 p = vec2(pPx.x, -pPx.y) / max(radiusPx, 1.0);
    float r = length(p);
    float pxN = 1.0 / max(radiusPx, 1.0);

    float glow = clamp(glowIntensity, 0.0, 1.5);
    float byp = clamp(bypassed, 0.0, 1.0);
    float bass = clamp(bassEnergy, 0.0, 1.0);
    float widthVal = clamp(stereoWidth, 0.0, 1.0);
    float corr = clamp(stereoCorrelation, -1.0, 1.0);
    float activeSig = clamp(hasSignal, 0.0, 1.0);
    float gridOn = clamp(showGridLines, 0.0, 1.0);

    vec3 steel = vec3(0.56, 0.58, 0.62);
    vec3 pri = mix(primaryColor.rgb, steel, byp * 0.62);
    vec3 sec = mix(secondaryColor.rgb, steel, byp * 0.62);
    vec3 hi  = mix(highlightColor.rgb, vec3(0.78, 0.80, 0.84), byp * 0.58);
    vec3 dng = dangerColor.rgb;

    vec3 surf = surfaceColor.rgb;
    float isLight = step(0.45, luma(surf));

    // 1. Deep obsidian OR clean frosted light studio chamber backdrop.
    vec3 bgTop = mix(surf * 1.10, min(vec3(1.0), surf * 1.03), isLight);
    vec3 bgBot = mix(surf * 0.64, surf * 0.93, isLight);
    vec3 col = mix(bgTop, bgBot, smoothstep(0.0, 1.0, uv.y));

    float outerAura = exp(-max(r - 0.85, 0.0) * 3.8) * exp(-r * r * 0.55);
    float auraStrength = outerAura * (0.09 + 0.12 * bass + 0.07 * widthVal) * glow * mix(1.0, 0.25, byp);
    vec3 auraTint = mix(pri, sec, 0.5 + 0.5 * clamp(p.x, -1.0, 1.0));
    col = mix(col + auraTint * auraStrength, mix(col, auraTint, clamp(auraStrength * 0.6, 0.0, 0.30)), isLight);

    // 2. Recessed dark OLED smoked-glass goniometer lens (deep dark instrument aperture in BOTH dark & light modes!).
    float insideDial = 1.0 - smoothstep(1.0 - pxN * 1.2, 1.0 + pxN * 1.2, r);
    // Subtle soft bezel drop-shadow on Light Mode for hardware instrument depth.
    float bezelShadow = exp(-max(r - 1.0, 0.0) * 14.0) * (1.0 - insideDial) * 0.14 * isLight;
    col *= (1.0 - bezelShadow);

    vec3 dialWell = mix(
        mix(surf * 0.52, vec3(0.018, 0.022, 0.032), 0.62),
        vec3(0.055, 0.072, 0.105),
        isLight
    );
    dialWell += mix(pri, sec, 0.5) * exp(-r * r * 2.2) * (0.06 + 0.09 * bass) * glow * mix(1.0, 0.22, byp);
    col = mix(col, dialWell, insideDial);

    // 3. Concentric radial depth grid (25%, 50%, 75%, 100%) + M / S / L / R axes inside dark lens.
    vec3 gridCol = mix(gridColor.rgb, vec3(0.75, 0.80, 0.88), 0.34);
    float ring100 = 1.0 - smoothstep(0.0, pxN * 1.85, abs(r - 1.00));

    if (gridOn > 0.5) {
        float ring25 = 1.0 - smoothstep(0.0, pxN * 1.25, abs(r - 0.25));
        float ring50 = 1.0 - smoothstep(0.0, pxN * 1.25, abs(r - 0.50));
        float ring75 = 1.0 - smoothstep(0.0, pxN * 1.25, abs(r - 0.75));
        col = mix(col, gridCol, (ring25 * 0.18 + ring50 * 0.26 + ring75 * 0.20) * insideDial);

        float axisM = 1.0 - smoothstep(0.0, pxN * 1.15, abs(p.x));
        float axisS = 1.0 - smoothstep(0.0, pxN * 1.15, abs(p.y));
        float diagL = 1.0 - smoothstep(0.0, pxN * 1.25, abs(p.x + p.y) * 0.70710678);
        float diagR = 1.0 - smoothstep(0.0, pxN * 1.25, abs(p.x - p.y) * 0.70710678);
        float radialFade = smoothstep(0.06, 0.20, r) * (1.0 - smoothstep(0.96, 1.0, r));
        col = mix(col, gridCol, (axisM * 0.24 + axisS * 0.18) * radialFade * insideDial);
        col = mix(col, pri, diagL * 0.26 * radialFade * insideDial);
        col = mix(col, sec, diagR * 0.26 * radialFade * insideDial);

        float ang = atan(p.y, p.x);
        float tickPhase = abs(fract(ang * 24.0 / 6.2831853 + 0.5) - 0.5);
        float inTickBand = smoothstep(0.955, 0.965, r) * (1.0 - smoothstep(1.00, 1.01, r));
        float tickHit = (1.0 - smoothstep(0.0, 0.045, tickPhase)) * inTickBand;
        col = mix(col, hi, tickHit * 0.38);
    }

    col = mix(col, mix(gridCol, hi, 0.32), ring100 * 0.62);

    // 4. Outer Stereo Width & Phase Correlation Glowing Arc Gauges (radius = 1.11).
    float arcR = 1.11;
    float dArc = abs(r - arcR);
    float arcThickness = pxN * 2.8;
    float arcMask = 1.0 - smoothstep(arcThickness * 0.45, arcThickness * 1.25, dArc);
    float arcHalo = exp(-dArc / max(pxN * 8.0, 0.025)) * 0.28 * glow;

    float topDelta = abs(atan(p.x, p.y));
    float maxWidthAngle = 1.05;
    float inWidthTrack = 1.0 - smoothstep(maxWidthAngle - 0.02, maxWidthAngle + 0.02, topDelta);
    float activeWidthAngle = max(0.06, clamp(widthVal * 0.85 + spatialXtc * 0.25, 0.0, 1.0) * maxWidthAngle);
    float inWidthFill = 1.0 - smoothstep(activeWidthAngle - 0.025, activeWidthAngle + 0.025, topDelta);

    vec3 widthCol = mix(pri, sec, step(0.0, p.x));
    widthCol = mix(widthCol, hi, smoothstep(0.0, maxWidthAngle, topDelta) * 0.45);
    col = mix(col, gridCol, arcMask * inWidthTrack * mix(0.24, 0.40, isLight));
    vec3 widthDark = col + widthCol * (arcMask * 0.85 + arcHalo) * inWidthFill * inWidthTrack * mix(1.0, 0.32, byp);
    vec3 widthLight = mix(col, widthCol, clamp(arcMask * 0.92 * inWidthFill * inWidthTrack * mix(1.0, 0.4, byp), 0.0, 1.0));
    col = mix(widthDark, widthLight, isLight);

    float botAng = atan(p.x, -p.y);
    float corrSpan = 0.78;
    float inCorrTrack = 1.0 - smoothstep(corrSpan - 0.02, corrSpan + 0.02, abs(botAng));
    float corrTarget = corr * corrSpan;
    vec3 corrCol = (corr < -0.05) ? dng : mix(sec, hi, clamp(corr, 0.0, 1.0));
    col = mix(col, gridCol, arcMask * inCorrTrack * mix(0.24, 0.40, isLight));

    float inCorrFill = step(min(0.0, corrTarget), botAng) * step(botAng, max(0.0, corrTarget));
    vec3 corrDark = col + corrCol * (arcMask * 0.78 + arcHalo * 0.8) * inCorrFill * inCorrTrack * mix(1.0, 0.35, byp);
    vec3 corrLight = mix(col, corrCol, clamp(arcMask * 0.90 * inCorrFill * inCorrTrack * mix(1.0, 0.4, byp), 0.0, 1.0));
    col = mix(corrDark, corrLight, isLight);

    vec2 beadPos = vec2(sin(corrTarget), -cos(corrTarget)) * arcR;
    float dBead = length(p - beadPos);
    float beadCore = 1.0 - smoothstep(pxN * 2.2, pxN * 4.2, dBead);
    float beadGlow = exp(-dBead / max(pxN * 9.0, 0.025)) * 0.55 * glow * mix(1.0, 0.35, isLight);
    col += corrCol * beadGlow * mix(1.0, 0.35, byp) * (1.0 - isLight * 0.7);
    col = mix(col, mix(corrCol, vec3(1.0), mix(0.55, 0.15, isLight)), beadCore * mix(1.0, 0.45, byp));

    // 5. Analytical GPU Phosphor Lissajous Spline Cloud (smooth quadratic-subdivided analog CRT curve!).
    if (r < 1.08 && activeSig > 0.01) {
        vec3 phosphorAccum = vec3(0.0);
        vec2 pPrev = fetchLissajous(0);
        vec2 pCur = fetchLissajous(1);
        float coreInv = 1.0 / max(pxN * 2.1, 0.0085);
        float bloomInv = 1.0 / max(pxN * 12.0, 0.050);

        for (int i = 1; i < 63; ++i) {
            vec2 pNext = fetchLissajous(i + 1);
            vec2 m0 = 0.5 * (pPrev + pCur);
            vec2 m1 = 0.5 * (pCur + pNext);
            vec2 qMid = 0.25 * m0 + 0.5 * pCur + 0.25 * m1;

            float d = min(sdSegment(p, m0, qMid), sdSegment(p, qMid, m1));

            float age = float(i) / 62.0;
            float persist = 0.24 + 0.76 * age * age;

            float core = exp(-d * coreInv * d * coreInv);
            float halo = exp(-d * bloomInv) * 0.18 * glow;

            float stereoPan = clamp(pCur.x * 0.9 + 0.5, 0.0, 1.0);
            vec3 segCol = mix(pri, sec, stereoPan);
            segCol = mix(segCol, hi, 0.36 * (1.0 - abs(stereoPan * 2.0 - 1.0)));

            phosphorAccum += segCol * (core * 0.62 + halo) * persist;
            phosphorAccum += vec3(1.0) * (core * core * 0.32 * persist);

            pPrev = pCur;
            pCur = pNext;
        }

        vec3 phTone = phosphorAccum / (vec3(1.0) + phosphorAccum * 0.60);
        col += phTone * insideDial * mix(1.22, 0.44, byp) * (0.75 + 0.25 * glow);
    } else if (insideDial > 0.01) {
        float idleDot = exp(-r * r * 120.0) * 0.35 * glow;
        col += hi * idleDot * insideDial;
    }

    // 6. Subtle chamber vignette & top glass rim.
    vec2 vD = (uv - vec2(0.5, 0.5)) * vec2(1.06, 1.12);
    col *= (1.0 - smoothstep(0.54, 1.05, length(vD)) * mix(0.32, 0.05, isLight));
    float hFade = smoothstep(0.0, 0.18, uv.x) * (1.0 - smoothstep(0.82, 1.0, uv.x));
    col += vec3((1.0 - smoothstep(0.0, (1.0 / res.y) * 1.5, uv.y)) * hFade * mix(0.10, 0.22, isLight));

    fragColor = vec4(clamp(col, 0.0, 1.0), 1.0) * qt_Opacity;
}
