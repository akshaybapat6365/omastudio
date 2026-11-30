#version 440

layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;

layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    vec4 primaryColor;
    vec4 secondaryColor;
    vec4 highlightColor;
    vec4 warnColor;
    vec4 dangerColor;
    vec4 bgColor;
    float levelLeft;
    float levelRight;
    float peakLeft;
    float peakRight;
    float glowIntensity;
    float segmentCount;
    float wellFrac;
    float wellRadiusPx;
    float bypassed;
    float muted;
    float viewWidth;
    float viewHeight;
};

float sdRoundedBox(vec2 p, vec2 b, float r) {
    vec2 q = abs(p) - b + vec2(r);
    return length(max(q, vec2(0.0))) + min(max(q.x, q.y), 0.0) - r;
}

vec3 segmentColor(float frac) {
    if (frac >= 0.93)
        return dangerColor.rgb;
    if (frac >= 0.85)
        return mix(highlightColor.rgb, warnColor.rgb, clamp((frac - 0.85) / 0.08, 0.0, 1.0));
    if (frac >= 0.50)
        return mix(secondaryColor.rgb, highlightColor.rgb, clamp((frac - 0.50) / 0.35, 0.0, 1.0));
    return mix(primaryColor.rgb, secondaryColor.rgb, clamp(frac / 0.50, 0.0, 1.0));
}

vec4 renderChannelWell(vec2 localPx, vec2 wellSize, float level, float peak, float glow, float byp, float mut) {
    vec2 halfWell = wellSize * 0.5;
    float rad = min(wellRadiusPx, min(halfWell.x, halfWell.y));
    float dWell = sdRoundedBox(localPx - halfWell, halfWell - vec2(0.5), rad);

    float wellMask = 1.0 - smoothstep(-0.6, 0.6, dWell);
    if (wellMask <= 0.001)
        return vec4(0.0);

    float clipping = step(0.93, peak) * (1.0 - mut);

    // Recessed dark glass OLED well backdrop.
    vec3 wellBase = mix(bgColor.rgb * 0.55, vec3(0.020, 0.025, 0.040), 0.68);
    vec3 col = wellBase;
    float alpha = 0.82 * wellMask;

    // Subtle vertical glass sheen inside recessed cavity.
    float cavityGrad = 1.0 - clamp(localPx.y / max(wellSize.y, 1.0), 0.0, 1.0);
    col += vec3(0.014) * cavityGrad;

    float padX = 2.5;
    float padY = 3.5;
    float segW = max(3.0, wellSize.x - padX * 2.0);
    float usableH = max(16.0, wellSize.y - padY * 2.0);
    float nSeg = clamp(floor(segmentCount + 0.5), 20.0, 40.0);
    float pitch = usableH / nSeg;
    float gap = clamp(pitch * 0.30, 1.35, 2.8);
    float segH = max(1.6, pitch - gap);
    float segRad = min(1.5, segH * 0.36);

    // Y measured upwards from the bottom inner pad.
    float yFromBottom = (wellSize.y - padY) - localPx.y;
    float normY = clamp(yFromBottom / usableH, 0.0, 1.0);

    // 1. Soft internal OLED wall glow behind the illuminated portion of the bar.
    float activeLvl = level * (1.0 - mut);
    if (activeLvl > 0.012 && yFromBottom >= -2.0 && yFromBottom <= activeLvl * usableH + 4.0) {
        vec3 wallCol = segmentColor(min(normY, activeLvl));
        float topSoft = 1.0 - smoothstep(activeLvl * usableH - 2.0, activeLvl * usableH + 5.0, yFromBottom);
        float wallStrength = mix(0.22, 0.06, byp) * glow * topSoft;
        col += wallCol * wallStrength;
    }

    // 2. Discrete OLED segment matrix (exact analytical capsule SDF).
    if (yFromBottom >= -pitch * 0.5 && yFromBottom <= usableH + pitch * 0.5) {
        float segIdx = clamp(floor(yFromBottom / pitch), 0.0, nSeg - 1.0);
        float frac = (segIdx + 0.5) / nSeg;
        vec3 sCol = segmentColor(frac);

        // Segment center in well coordinates.
        float segCenterY = (wellSize.y - padY) - (segIdx * pitch + segH * 0.5);
        vec2 segDelta = vec2(localPx.x - halfWell.x, localPx.y - segCenterY);
        float dSeg = sdRoundedBox(segDelta, vec2(segW * 0.5, segH * 0.5), segRad);
        float segMask = 1.0 - smoothstep(-0.55, 0.55, dSeg);

        float exactFloat = activeLvl * nSeg;
        float fillAmt = clamp(exactFloat - segIdx, 0.0, 1.0);

        float activePeak = peak * (1.0 - mut);
        float peakIdx = (activePeak > 0.02) ? clamp(floor(activePeak * nSeg - 0.001), 0.0, nSeg - 1.0) : -1.0;
        float isPeakCap = step(abs(segIdx - peakIdx), 0.25) * step(floor(exactFloat) - 0.25, peakIdx);

        // Unlit recessed OLED crystal cell.
        float isClipZone = step(0.93, frac);
        vec3 unlitCol = mix(vec3(1.0) * 0.055, dangerColor.rgb * 0.16, isClipZone);
        col = mix(col, col + unlitCol, segMask);

        // Soft bloom spill around lit segment.
        if (fillAmt > 0.02) {
            float bloomFalloff = exp(-max(dSeg, 0.0) * 0.85) * fillAmt * (1.0 - byp) * 0.30 * glow;
            col += sCol * bloomFalloff;

            float litAlpha = mix(0.98, 0.36, byp) * (0.32 + 0.68 * fillAmt);
            vec3 litBody = mix(col, sCol, litAlpha);

            // Crisp top specular filament sheen inside each lit OLED capsule.
            float sheenY = (segDelta.y + segH * 0.5) / max(segH, 1.0);
            float sheen = (1.0 - smoothstep(0.08, 0.42, sheenY)) * step(0.0, sheenY) * (1.0 - byp) * 0.30 * fillAmt;
            litBody += vec3(sheen);

            col = mix(col, litBody, segMask);
            alpha = max(alpha, segMask * 0.96 * wellMask);
        }

        // Floating radiant peak-hold OLED cap.
        if (isPeakCap > 0.5 && fillAmt <= 0.02) {
            vec3 capCol = mix(highlightColor.rgb, dangerColor.rgb, step(0.92, frac));
            float capBloom = exp(-max(dSeg, 0.0) * 0.65) * (1.0 - byp) * 0.48 * glow;
            col += capCol * capBloom;

            vec3 capBody = mix(col, capCol, mix(0.98, 0.45, byp));
            // White-hot center gleam on the floating peak cap.
            float gleam = exp(-abs(segDelta.y) * 1.6) * (1.0 - byp) * 0.68;
            capBody += vec3(gleam);
            col = mix(col, capBody, segMask);
            alpha = max(alpha, segMask * 0.98 * wellMask);
        }
    }

    // Crisp 1px anodized glass well border (illuminates dangerColor when clipping!).
    float borderRing = (1.0 - smoothstep(0.0, 1.1, abs(dWell + 0.45))) * wellMask;
    vec3 borderCol = mix(vec3(1.0), dangerColor.rgb, clipping);
    float borderAlpha = mix(0.11, 0.56, clipping);
    col = mix(col, borderCol, borderRing * borderAlpha);
    alpha = max(alpha, borderRing * borderAlpha);

    return vec4(clamp(col, 0.0, 1.0), clamp(alpha, 0.0, 1.0));
}

void main() {
    vec2 res = max(vec2(viewWidth, viewHeight), vec2(1.0));
    vec2 px = qt_TexCoord0 * res;

    float wellW = clamp(wellFrac, 0.12, 0.44) * res.x;
    float glow = clamp(glowIntensity, 0.0, 1.5);
    float byp = clamp(bypassed, 0.0, 1.0);
    float mut = clamp(muted, 0.0, 1.0);

    vec4 outRes = vec4(0.0);

    // Left channel OLED well: x in [0, wellW]
    if (px.x <= wellW + 1.0) {
        outRes = renderChannelWell(px, vec2(wellW, res.y),
                                   clamp(levelLeft, 0.0, 1.0),
                                   clamp(peakLeft, 0.0, 1.0),
                                   glow, byp, mut);
    }
    // Right channel OLED well: x in [res.x - wellW, res.x]
    else if (px.x >= res.x - wellW - 1.0) {
        vec2 rightPx = vec2(px.x - (res.x - wellW), px.y);
        outRes = renderChannelWell(rightPx, vec2(wellW, res.y),
                                   clamp(levelRight, 0.0, 1.0),
                                   clamp(peakRight, 0.0, 1.0),
                                   glow, byp, mut);
    }

    fragColor = vec4(outRes.rgb * outRes.a, outRes.a) * qt_Opacity;
}
