#version 440

layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;

layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    vec4 bgColor;
    vec4 primaryColor;
    vec4 secondaryColor;
    vec4 highlightColor;
    vec4 gridColor;
    float bassEnergy;
    float midEnergy;
    float trebleEnergy;
    float glowIntensity;
    float backdropIntensity;
    float ambientSpeed;
    float phase;
    float effectsEnabled;
    float bypassed;
    float backdropMode;
    float viewWidth;
    float viewHeight;
};

float luma(vec3 c) {
    return dot(c, vec3(0.2126, 0.7152, 0.0722));
}

// Fast 1/255 triangular dither eliminates 8-bit gradient banding on dark monitors.
float ditherTri(vec2 fragPx) {
    float n = fract(sin(dot(fragPx, vec2(12.9898, 78.233))) * 43758.5453);
    float n2 = fract(sin(dot(fragPx + vec2(1.0, 0.0), vec2(39.3468, 11.135))) * 43758.5453);
    return (n + n2 - 1.0) / 255.0;
}

float gaussianPool(vec2 uv, vec2 center, vec2 radii) {
    vec2 d = (uv - center) / max(radii, vec2(0.001));
    return exp(-dot(d, d) * 2.25);
}

void main() {
    vec2 uv = qt_TexCoord0;
    vec2 res = max(vec2(viewWidth, viewHeight), vec2(1.0));
    vec2 px = uv * res;
    float aspect = res.x / res.y;

    vec3 bg = bgColor.rgb;
    vec3 pri = primaryColor.rgb;
    vec3 sec = secondaryColor.rgb;
    vec3 hi = highlightColor.rgb;
    vec3 grd = gridColor.rgb;

    float bgLuma = luma(bg);
    float isLight = step(0.45, bgLuma);

    float bass = clamp(bassEnergy, 0.0, 1.0);
    float mid = clamp(midEnergy, 0.0, 1.0);
    float treb = clamp(trebleEnergy, 0.0, 1.0);
    float glow = clamp(glowIntensity, 0.0, 1.5);
    float bInt = clamp(backdropIntensity, 0.0, 1.5);
    float fx = clamp(effectsEnabled, 0.0, 1.0);
    float byp = clamp(bypassed, 0.0, 1.0);
    float spd = clamp(ambientSpeed, 0.0, 2.0);

    // Subtle tonal zenith lift across the studio canvas.
    vec3 zenithCol = mix(
        min(vec3(1.0), bg * 1.22 + pri * 0.024),
        mix(bg, pri, 0.030) + vec3(0.012),
        isLight
    );
    vec3 nadirCol = mix(bg * 0.78, bg * 0.94, isLight);
    vec3 col = mix(zenithCol, bg, smoothstep(0.0, 0.42, uv.y));
    col = mix(col, nadirCol, smoothstep(0.55, 1.0, uv.y));

    float ang = phase * 6.2831853;
    float driftAmp = mix(0.35, 1.0, clamp(spd, 0.0, 1.0));
    vec2 drift = vec2(sin(ang) * 0.020, cos(ang) * 0.016) * driftAmp;

    float activeScale = fx * bInt * mix(1.0, 0.30, byp);
    float lightDamp = mix(1.0, 0.44, isLight);

    // =========================================================================
    // Mode 0: Aurora Shader (Volumetric Gaussian jewel pools + micro-dot lattice)
    // =========================================================================
    if (backdropMode < 0.5) {
        float poolScale = activeScale * glow * lightDamp;

        vec2 p1Radii = vec2(0.44 * (0.96 + bass * 0.14), 0.38 * (0.96 + bass * 0.12));
        float p1 = gaussianPool(uv, vec2(0.27, 0.35) + drift, p1Radii);
        float w1 = (0.25 + bass * 0.14) * poolScale;

        vec2 p2Radii = vec2(0.40 * (0.96 + mid * 0.13), 0.36 * (0.96 + mid * 0.11));
        float p2 = gaussianPool(uv, vec2(0.78, 0.62) - drift * 0.82, p2Radii);
        float w2 = (0.21 + mid * 0.13) * poolScale;

        float p3 = gaussianPool(uv, vec2(0.47, 0.02) + vec2(drift.x * 0.45, 0.0), vec2(0.48, 0.18));
        float w3 = (0.12 + treb * 0.08) * poolScale;

        float p4 = gaussianPool(uv, vec2(0.36, 0.99) - vec2(drift.x * 0.35, 0.0), vec2(0.44, 0.16));
        float w4 = (0.09 + 0.5 * (bass + mid) * 0.07) * poolScale;

        vec3 bloom = pri * (p1 * w1)
                   + sec * (p2 * w2)
                   + hi  * (p3 * w3)
                   + mix(pri, sec, 0.42) * (p4 * w4);

        col = mix(col + bloom, mix(col, col * 0.96 + bloom * 0.85, 0.88), isLight);

        // Whisper-fine analytical acoustic micro-dot lattice.
        float pitch = 36.0;
        vec2 cell = mod(px + vec2(pitch * 0.5), pitch) - vec2(pitch * 0.5);
        float dotHit = 1.0 - smoothstep(0.45, 1.05, length(cell));
        vec2 centerD = (uv - vec2(0.5, 0.46)) * vec2(aspect, 1.0);
        float radialFade = clamp(1.0 - dot(centerD, centerD) * 1.15, 0.0, 1.0);
        float latticeAlpha = dotHit * radialFade * 0.068 * activeScale;
        col = mix(col, grd, latticeAlpha);
    }
    // =========================================================================
    // Mode 1: Studio Spotlight (Architectural mastering-room overhead key beams)
    // =========================================================================
    else if (backdropMode < 1.5) {
        float spotScale = activeScale * (0.55 + 0.45 * glow) * lightDamp;

        // Primary architectural conical key beam sweeping gently from upper-left ceiling.
        vec2 srcA = vec2(0.24 + drift.x * 0.6, -0.14);
        vec2 dA = uv - srcA;
        float distA = length(dA * vec2(aspect * 0.68, 1.0));
        vec2 dirA = normalize(vec2(0.22, 1.0));
        float alignA = max(0.0, dot(normalize(dA), dirA));
        float coneA = pow(alignA, 4.8) * exp(-distA * 1.35) * (0.34 + 0.16 * bass);

        // Secondary sculptural rim spotlight from upper-right console rack.
        vec2 srcB = vec2(0.84 - drift.x * 0.5, -0.12);
        vec2 dB = uv - srcB;
        float distB = length(dB * vec2(aspect * 0.72, 1.0));
        vec2 dirB = normalize(vec2(-0.18, 1.0));
        float alignB = max(0.0, dot(normalize(dB), dirB));
        float coneB = pow(alignB, 5.4) * exp(-distB * 1.45) * (0.26 + 0.14 * mid);

        // Soft console desk bounce pool along lower center.
        float deskPool = gaussianPool(uv, vec2(0.48, 0.88), vec2(0.55, 0.24)) * (0.12 + 0.08 * (bass + mid) * 0.5);

        vec3 spotLight = mix(pri, hi, 0.26) * coneA
                       + mix(sec, hi, 0.22) * coneB
                       + mix(pri, sec, 0.5) * deskPool;

        col = mix(col + spotLight * spotScale, mix(col, col * 0.95 + spotLight * spotScale * 0.85, 0.85), isLight);
    }
    // =========================================================================
    // Mode 2: Tech Grid (Precision acoustic coordinate matrix + subtle radar pulse)
    // =========================================================================
    else if (backdropMode < 2.5) {
        float gridScale = activeScale * lightDamp;

        // Minor 18px & major 72px anti-aliased engineering hairlines.
        vec2 minorCell = abs(fract(px / 18.0 + 0.5) - 0.5) * 18.0;
        float minorLine = 1.0 - smoothstep(0.0, 1.05, min(minorCell.x, minorCell.y));

        vec2 majorCell = abs(fract(px / 72.0 + 0.5) - 0.5) * 72.0;
        float majorLine = 1.0 - smoothstep(0.0, 1.25, min(majorCell.x, majorCell.y));

        // Crosshair intersection pips on the major 72px grid.
        float crossPip = (1.0 - smoothstep(0.0, 1.4, max(majorCell.x, majorCell.y)))
                       + (1.0 - smoothstep(0.0, 1.0, min(majorCell.x, majorCell.y)))
                         * (1.0 - smoothstep(2.5, 4.5, max(majorCell.x, majorCell.y)));

        // Radial distance from acoustic chamber center for soft edge fade + radar rings.
        vec2 cDelta = (uv - vec2(0.42, 0.46)) * vec2(aspect, 1.0);
        float cRad = length(cDelta);
        float gridFade = clamp(1.0 - smoothstep(0.32, 1.12, cRad), 0.14, 1.0);

        // Expanding gentle acoustic radar wave synced with phase & bassEnergy.
        float pulseR = fract(phase * 0.85 + 0.15) * 1.15;
        float pulseRing = exp(-abs(cRad - pulseR) * 14.0) * (0.28 + 0.35 * bass) * glow;

        // Soft corner dual-accent wash beneath the matrix.
        float bgWash = gaussianPool(uv, vec2(0.30, 0.42), vec2(0.50, 0.42)) * 0.16 * glow;
        float bgWash2 = gaussianPool(uv, vec2(0.80, 0.65), vec2(0.42, 0.38)) * 0.13 * glow;
        col += (pri * bgWash + sec * bgWash2) * gridScale;

        vec3 gridTint = mix(grd, mix(pri, sec, uv.x), 0.32);
        float minorAlpha = minorLine * 0.055 * gridFade * activeScale;
        float majorAlpha = majorLine * 0.135 * gridFade * activeScale;
        float pipAlpha = clamp(crossPip, 0.0, 1.0) * 0.22 * gridFade * activeScale;

        col = mix(col, gridTint, minorAlpha);
        col = mix(col, mix(gridTint, hi, 0.24), majorAlpha);
        col += mix(pri, hi, 0.45) * pipAlpha * (0.45 + 0.35 * glow);
        col += mix(pri, sec, uv.x) * (majorLine * 0.55 + 0.12) * pulseRing * gridScale * 0.45;
    }
    // =========================================================================
    // Mode 3: Pure Solid (Minimalist OLED / studio matte canvas)
    // =========================================================================
    else {
        col = mix(bg, col, 0.30 * activeScale);
    }

    // Optical cinema vignette for crisp figure-ground focus.
    float vigStrength = (backdropMode >= 2.5) ? 0.14 : mix(0.44, 0.10, isLight);
    vec2 vigD = (uv - vec2(0.5, 0.45)) * vec2(1.12, 1.18);
    float vigAmount = smoothstep(0.48, 1.06, length(vigD)) * vigStrength * mix(0.4, 1.0, fx);
    col *= (1.0 - vigAmount);

    // Precision anodized 1px top specular hairline rim.
    float topLine = (1.0 - smoothstep(0.0, 1.35, px.y)) * fx * (backdropMode < 2.5 ? 1.0 : 0.35);
    float rimFade = smoothstep(0.0, 0.18, uv.x) * (1.0 - smoothstep(0.82, 1.0, uv.x));
    vec3 rimCol = mix(pri, hi, smoothstep(0.18, 0.48, uv.x));
    rimCol = mix(rimCol, sec, smoothstep(0.48, 0.80, uv.x));
    float rimAlpha = topLine * rimFade * mix(0.54, 0.18, byp) * clamp(0.65 + 0.35 * glow, 0.0, 1.2);
    col = mix(col, rimCol, rimAlpha);

    col += vec3(ditherTri(px));
    fragColor = vec4(clamp(col, 0.0, 1.0), 1.0) * qt_Opacity;
}
