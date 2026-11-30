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
    float barDensity;
    float showGridLines;
    float bypassed;
    float viewWidth;
    float viewHeight;
};

layout(binding = 1) uniform sampler2D specTex;

float luma(vec3 c) {
    return dot(c, vec3(0.2126, 0.7152, 0.0722));
}

float sdRoundedBox(vec2 p, vec2 b, float r) {
    vec2 q = abs(p) - b + vec2(r);
    return length(max(q, vec2(0.0))) + min(max(q.x, q.y), 0.0) - r;
}

vec3 jewelRamp(float u, float v, vec3 pri, vec3 sec, vec3 hi) {
    vec3 horiz = mix(pri, sec, smoothstep(0.0, 0.60, u));
    horiz = mix(horiz, hi, smoothstep(0.56, 1.0, u));
    return mix(horiz * 0.88, mix(horiz, hi, 0.56), smoothstep(0.45, 0.96, v));
}

vec3 opticalLayer(vec3 base, vec3 tint, float amount, float isLight) {
    float a = clamp(amount, 0.0, 1.0);
    return mix(base + tint * amount, mix(base, tint * 0.90, clamp(a * 0.88, 0.0, 0.92)), isLight);
}

void main() {
    vec2 uv = qt_TexCoord0;
    vec2 res = max(vec2(viewWidth, viewHeight), vec2(1.0));
    float pxY = 1.0 / res.y;

    float glow = clamp(glowIntensity, 0.0, 1.5);
    float byp = clamp(bypassed, 0.0, 1.0);
    float bass = clamp(bassEnergy, 0.0, 1.0);
    float gridOn = clamp(showGridLines, 0.0, 1.0);
    float bandCount = clamp(floor(barDensity + 0.5), 16.0, 64.0);

    vec3 steel = vec3(0.56, 0.58, 0.62);
    vec3 pri = mix(primaryColor.rgb, steel, byp * 0.62);
    vec3 sec = mix(secondaryColor.rgb, steel, byp * 0.62);
    vec3 hi  = mix(highlightColor.rgb, vec3(0.78, 0.80, 0.84), byp * 0.58);

    vec3 surf = surfaceColor.rgb;
    float isLight = step(0.45, luma(surf));

    // 1. Recessed smoked obsidian OR clean frosted light OLED analyzer chamber.
    vec3 bgTop = mix(surf * 1.10, min(vec3(1.0), surf * 1.03), isLight);
    vec3 bgBot = mix(surf * 0.62, surf * 0.93, isLight);
    vec3 col = mix(bgTop, bgBot, smoothstep(0.0, 1.0, uv.y));

    vec2 auraD = (uv - vec2(0.48, 0.72)) * vec2(1.2, 2.3);
    float auraAmt = exp(-dot(auraD, auraD) * 2.6) * (0.055 + 0.08 * bass) * glow * mix(1.0, 0.25, byp) * mix(1.0, 0.35, isLight);
    col = opticalLayer(col, mix(pri, sec, uv.x), auraAmt, isLight);

    float padL = 0.028;
    float padR = 0.028;
    float topPad = 0.055;
    float horizonY = 0.74;
    float usableH = horizonY - topPad;
    float plotW = 1.0 - padL - padR;

    float hFade = smoothstep(padL, padL + 0.07, uv.x) * (1.0 - smoothstep(1.0 - padR - 0.07, 1.0 - padR, uv.x));

    // Subtle horizontal calibration hairlines (toggleable via showGridLines).
    if (gridOn > 0.5) {
        for (int g = 1; g <= 3; ++g) {
            float gy = horizonY - usableH * (float(g) * 0.25);
            float gl = 1.0 - smoothstep(0.0, pxY * 1.1, abs(uv.y - gy));
            col = mix(col, gridColor.rgb, gl * hFade * mix(0.28, 0.36, isLight));
        }
    }

    // 2. Configurable 24..64 discrete segmented OLED columns.
    if (uv.x >= padL && uv.x <= 1.0 - padR) {
        float uPlot = (uv.x - padL) / plotW;
        float bandF = clamp(uPlot * bandCount, 0.0, bandCount - 0.0001);
        float bandIdx = floor(bandF);
        float bandU = (bandIdx + 0.5) / bandCount;

        float val = texture(specTex, vec2(bandU, 0.125)).g;
        float peak = texture(specTex, vec2(bandU, 0.625)).r;
        float spark = texture(specTex, vec2(bandU, 0.625)).g;

        float colWpx = (plotW * res.x) / bandCount;
        float localXpx = (fract(bandF) - 0.5) * colWpx;
        float barHalfW = max(1.4, colWpx * 0.37);

        float segCount = 24.0;
        float usableHpx = usableH * res.y;
        float pitchY = usableHpx / segCount;
        float segHpx = max(1.6, pitchY * 0.68);
        float segRad = min(1.8, min(barHalfW * 0.45, segHpx * 0.4));

        // Above horizon: 24-segment vertical OLED pill columns + floating peak cap.
        if (uv.y >= topPad && uv.y <= horizonY) {
            float yUpPx = (horizonY - uv.y) * res.y;
            float segIdx = clamp(floor(yUpPx / pitchY), 0.0, segCount - 1.0);
            float segFrac = (segIdx + 0.5) / segCount;
            float segCenterY = (segIdx + 0.5) * pitchY;

            vec2 segDelta = vec2(localXpx, yUpPx - segCenterY);
            float dSeg = sdRoundedBox(segDelta, vec2(barHalfW, segHpx * 0.5), segRad);
            float segMask = 1.0 - smoothstep(-0.6, 0.6, dSeg);

            float scaledVal = clamp(val * 0.94, 0.0, 1.0);
            float exactSeg = scaledVal * segCount;
            float fillAmt = clamp(exactSeg - segIdx, 0.0, 1.0);

            float scaledPeak = clamp(max(peak, val) * 0.94, 0.0, 1.0);
            float peakIdx = (scaledPeak > 0.025) ? clamp(floor(scaledPeak * segCount), 0.0, segCount - 1.0) : -1.0;
            float isPeakCap = step(abs(segIdx - peakIdx), 0.25) * step(floor(exactSeg) - 0.25, peakIdx);

            vec3 cellCol = jewelRamp(bandU, segFrac, pri, sec, hi);

            // Subtle unlit OLED hardware matrix silhouette (light-mode uses subtle cool tint).
            vec3 unlitDark = col + vec3(0.028);
            vec3 unlitLight = mix(col, gridColor.rgb, 0.14);
            col = mix(col, mix(unlitDark, unlitLight, isLight), segMask);

            // Soft continuous vertical glow behind lit column.
            float litPxH = scaledVal * usableHpx;
            if (yUpPx <= litPxH + 10.0 && scaledVal > 0.015) {
                float colHalo = exp(-abs(localXpx) / max(barHalfW * 2.2, 2.0))
                              * (1.0 - smoothstep(litPxH - 2.0, litPxH + 12.0, yUpPx));
                col = opticalLayer(col, cellCol, colHalo * (0.14 + 0.08 * spark) * glow * mix(1.0, 0.25, byp) * mix(1.0, 0.45, isLight), isLight);
            }

            // Illuminated OLED capsule.
            if (fillAmt > 0.02) {
                float cellBloom = exp(-max(dSeg, 0.0) * 0.75) * fillAmt * 0.26 * glow * mix(1.0, 0.25, byp) * mix(1.0, 0.40, isLight);
                col = opticalLayer(col, cellCol, cellBloom, isLight);

                float bodyAlpha = mix(0.96, 0.42, byp) * (0.34 + 0.66 * fillAmt);
                vec3 litCol = mix(cellCol, cellCol * 0.92, isLight);
                float topSheen = smoothstep(0.0, segHpx * 0.5, segDelta.y) * 0.26 * fillAmt * (1.0 - byp) * mix(1.0, 0.4, isLight);
                litCol += vec3(topSheen);
                col = mix(col, litCol, segMask * bodyAlpha);
            }

            // Glowing floating peak-hold OLED cap.
            if (isPeakCap > 0.5 && fillAmt <= 0.02) {
                vec3 capCol = mix(cellCol, hi, 0.72);
                float capHalo = exp(-max(dSeg, 0.0) * 0.55) * 0.48 * glow * mix(1.0, 0.28, byp) * mix(1.0, 0.45, isLight);
                col = opticalLayer(col, capCol, capHalo, isLight);
                vec3 hotCap = mix(mix(capCol, vec3(1.0), 0.48 * (1.0 - byp)), capCol * 0.80, isLight);
                col = mix(col, hotCap, segMask * mix(0.98, 0.45, byp));
            }
        }
        // Below horizon: Mirrored dark/frosted-glass floor reflection of the OLED bars.
        else if (uv.y > horizonY) {
            float reflDepth = clamp((uv.y - horizonY) / (1.0 - horizonY), 0.0, 1.0);
            float yDownPx = (uv.y - horizonY) * res.y;
            float scaledVal = clamp(val * 0.94, 0.0, 1.0);
            float reflHpx = scaledVal * (1.0 - horizonY) * res.y * 0.74;

            if (yDownPx <= reflHpx + 4.0 && scaledVal > 0.015) {
                float segIdx = floor(yDownPx / pitchY);
                float segCenterY = (segIdx + 0.5) * pitchY;
                vec2 segDelta = vec2(localXpx, yDownPx - segCenterY);
                float dSeg = sdRoundedBox(segDelta, vec2(barHalfW, segHpx * 0.5), segRad);
                float segMask = 1.0 - smoothstep(-0.8, 0.8, dSeg);

                float fade = exp(-reflDepth * 3.6) * (1.0 - smoothstep(reflHpx - 3.0, reflHpx + 3.0, yDownPx));
                vec3 rCol = jewelRamp(bandU, clamp(yDownPx / max(usableHpx, 1.0), 0.0, 1.0), pri, sec, hi);
                float rAmt = (segMask * 0.34 + 0.08 * exp(-max(dSeg, 0.0) * 0.5)) * fade * (0.75 + 0.25 * glow) * mix(1.0, 0.32, byp);
                col = opticalLayer(col, rCol, rAmt, isLight);
            }
        }
    }

    // 3. Crisp luminous horizon reflection beam.
    float hLine = exp(-abs(uv.y - horizonY) / max(pxY * 1.1, 0.0022));
    float hGlow = exp(-abs(uv.y - horizonY) / max(pxY * 7.5, 0.014)) * 0.13 * glow;
    col = opticalLayer(col, mix(pri, hi, 0.45), (hLine * 0.55 + hGlow) * hFade * mix(1.0, 0.35, byp), isLight);

    // 4. Subtle chamber vignette & top glass rim.
    vec2 vD = (uv - vec2(0.5, 0.5)) * vec2(1.06, 1.12);
    col *= (1.0 - smoothstep(0.54, 1.05, length(vD)) * mix(0.32, 0.05, isLight));
    col += vec3((1.0 - smoothstep(0.0, pxY * 1.5, uv.y)) * hFade * mix(0.10, 0.22, isLight));

    fragColor = vec4(clamp(col, 0.0, 1.0), 1.0) * qt_Opacity;
}
