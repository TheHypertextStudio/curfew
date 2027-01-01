// The Horizon sky. A port of the fragment shader in
// Documentation/design/horizon-prototype.html, and the GPU twin of
// CurfewKit/Sources/CurfewAtmosphere/HorizonField.swift. Keep the three in step.
//
// This source is not compiled by any target. Run scripts/build-horizon-shader.sh
// after editing it and commit the regenerated HorizonSky.metallib, which the app
// and the screen saver bundle as a resource, so no build needs the Metal toolchain.

#include <metal_stdlib>
#include <SwiftUI/SwiftUI_Metal.h>
using namespace metal;

namespace horizon {

constant float H = 0.26;
constant float N = 14.0;

float3 ph(float3 d, float3 g, float3 u, float3 n, float e) {
    if (e > 0.1) return mix(g, d, smoothstep(0.1, 0.55, e));
    if (e > -0.05) return mix(u, g, smoothstep(-0.05, 0.1, e));
    return mix(n, u, smoothstep(-0.4, -0.05, e));
}

// The palette arrives from Swift (`HorizonPalette.shaderTable`) so the CPU
// renderer and the shader share one table for every theme: for each of six
// stops (five ramp stops, then the ground), the day, last hour, dusk and night
// colours; then the moon's lit and unlit faces.
constant int TABLE_COUNT = 78;
constant int MOON = 72;
float3 entry(device const float *table, int stop, int palette) {
    int i = (stop * 4 + palette) * 3;
    return float3(table[i], table[i + 1], table[i + 2]);
}

float3 stopColor(device const float *table, int stop, float e) {
    return ph(entry(table, stop, 0), entry(table, stop, 1),
              entry(table, stop, 2), entry(table, stop, 3), e);
}

float3 ramp(device const float *table, float k, float e) {
    float x = clamp(k, 0.0, 1.0) * 4.0;
    if (x < 1.0) return mix(stopColor(table, 0, e), stopColor(table, 1, e), x);
    if (x < 2.0) return mix(stopColor(table, 1, e), stopColor(table, 2, e), x - 1.0);
    if (x < 3.0) return mix(stopColor(table, 2, e), stopColor(table, 3, e), x - 2.0);
    return mix(stopColor(table, 3, e), stopColor(table, 4, e), x - 3.0);
}

// The hush behind Today's text (HorizonHush.swift): Q is the dome's centre
// and radii, T its glow, scale, knee and discMask. Q = (0.5, 0.5, 1, 1) and
// T = (0, 1, 1, 0) leave the sky as the model draws it.
float hushWeight(float2 uv, float asp, float4 Q, float glow) {
    if (glow <= 0.0 || Q.z <= 0.0 || Q.w <= 0.0) return 0.0;
    float across = (uv.x - Q.x) * asp / Q.z;
    float above = max(uv.y - Q.y, 0.0) / Q.w;
    return exp(-(across * across + above * above));
}

float toneWeight(float2 uv, float asp, float4 Q, float4 T) {
    if (T.y >= 1.0 || Q.z <= 0.0 || Q.w <= 0.0) return 0.0;
    float coreX = Q.z / 2.1;
    float coreY = Q.w / 2.25;
    float rx = max(coreX * 1.42, 0.10);
    float ry = max(coreY * 1.42, 0.10);
    float radial = length(float2((uv.x - Q.x) * asp / rx, (uv.y - Q.y) / ry));
    float excess = max(radial - 1.0, 0.0);
    return exp(-excess * excess * 2.2);
}

float discVisibility(float2 uv, float asp, float4 Q, float discMask) {
    if (discMask <= 0.0 || Q.z <= 0.0 || Q.w <= 0.0) return 1.0;
    float coreX = Q.z / 2.1;
    float coreY = Q.w / 2.25;
    float dx = max(abs(uv.x - Q.x) * asp - coreX, 0.0);
    float dy = max(abs(uv.y - Q.y) - coreY, 0.0);
    float outside = length(float2(dx, dy));
    return mix(1.0 - discMask, 1.0, smoothstep(0.0, 0.03, outside));
}

float toned(float L, float4 T) {
    if (T.y >= 1.0) return L;
    if (L <= T.z) return L * T.y;
    float lowered = T.z * T.y;
    return lowered + (L - T.z) * (1.0 - lowered) / max(1.0 - T.z, 1e-4);
}

float brightness(float2 uv, float asp, float2 S, float2 M, float2 W, float E, float4 Q, float4 T) {
    float a = max((uv.y - H) / (1.0 - H), 0.0);
    float rs = length(float2((uv.x - S.x) * asp, uv.y - S.y));
    float rm = length(float2((uv.x - M.x) * asp, uv.y - M.y));
    float low = 1.0 - smoothstep(0.05, 0.6, abs(E));
    float quiet = 1.0 - T.x * hushWeight(uv, asp, Q, T.x);
    float raw = 1.0 - (1.0 - exp(-rs * 2.4) * W.x)
                    * (1.0 - exp(-rm * 3.2) * W.y * 0.7)
                    * (1.0 - exp(-a * 3.2) * mix(0.34, 0.9, low) * quiet);
    float tw = toneWeight(uv, asp, Q, T);
    return mix(raw, toned(raw, T), tw);
}

float starHash(float2 cell, float seed) {
    return fract(sin(dot(cell, float2(127.1 + seed, 311.7 + seed * 1.7))) * 43758.5453);
}

float starIntensity(
    float2 uv, float asp, float2 M, float W_moon, float E, float PH, float4 Q, float4 T
) {
    if (uv.y <= H || E >= -0.10) return 0.0;
    float nightFactor = 1.0 - smoothstep(-0.38, -0.10, E);
    float above = max((uv.y - H) / (1.0 - H), 0.0);
    float horizonFade = smoothstep(0.0, 0.18, above);
    float toMoon = length(float2((uv.x - M.x) * asp, uv.y - M.y));
    float moonFade = W_moon > 0.01 ? smoothstep(0.08, 0.22, toMoon) : 1.0;
    float textMask = 1.0 - 0.9 * max(toneWeight(uv, asp, Q, T), hushWeight(uv, asp, Q, T.x));

    float2 scaled = float2(uv.x * asp, uv.y) * 42.0;
    float2 cell = floor(scaled);
    float2 local = fract(scaled);
    float h = starHash(cell, 0.0);
    if (h <= 0.915) return 0.0;
    float h2 = starHash(cell, 17.3);
    float h3 = starHash(cell, 43.9);
    float h4 = starHash(cell, 89.1);
    float2 delta = local - float2(0.2 + 0.6 * h2, 0.2 + 0.6 * h3);
    float core = exp(-dot(delta, delta) * 65.0);
    float twinkle = 0.86 + 0.14 * sin(PH * 6.28318 + h2 * 6.28318);
    return core * (0.28 + 0.34 * h4) * twinkle * nightFactor * horizonFade * moonFade * textMask;
}

// HorizonField.moonLight: the lit face's share at a point in moon radii.
float moonLight(float2 q, float MO, float softness) {
    float width = cos(MO);
    float reach = sqrt(max(1.0 - q.y * q.y, 0.0));
    float slope = max(sqrt(reach * reach + width * width * q.y * q.y), 1e-4);
    float side = sin(MO) >= 0.0 ? q.x : -q.x;
    float away = (side - reach * width) * reach / slope;
    return smoothstep(-softness, softness, away - softness * width);
}

}  // namespace horizon

/// SwiftUI colour effect. `position` is in points with y down; the scene
/// frame has y up. `scale` is pixels per point, so anti-aliasing and band
/// edges are measured in device pixels exactly as the prototype measures them.
[[ stitchable ]] half4 horizonSky(
    float2 position, half4 color, float2 size, float2 S, float2 M, float2 W,
    float E, float PH, float MO, float scale, float4 Q, float4 T,
    device const float *table, int count
) {
    using namespace horizon;
    if (count < TABLE_COUNT) return half4(0.0h, 0.0h, 0.0h, 1.0h);
    float2 uv = float2(position.x / size.x, 1.0 - position.y / size.y);
    float asp = size.x / size.y;
    float pixel = 1.0 / max(scale, 1.0);
    float2 uvx = float2((position.x + pixel) / size.x, uv.y);
    float2 uvy = float2(uv.x, 1.0 - (position.y + pixel) / size.y);

    float L = brightness(uv, asp, S, M, W, E, Q, T);
    float Lx = brightness(uvx, asp, S, M, W, E, Q, T);
    float Ly = brightness(uvy, asp, S, M, W, E, Q, T);

    float x = L * N + PH;
    float fw = (abs(Lx - L) + abs(Ly - L)) * N;
    float w = clamp(fw * 1.1, 0.0, 0.45);
    float kq = floor(x) + (w > 0.0 ? smoothstep(1.0 - w, 1.0, fract(x)) : 0.0);
    float k = (kq - PH) / N;

    float3 c = ramp(table, k, E + (k - 0.5) * 0.24);
    float aa = 1.5 / (size.y * max(scale, 1.0));
    float vis = discVisibility(uv, asp, Q, T.w);

    float rs = length(float2((uv.x - S.x) * asp, uv.y - S.y));
    float disc = (1.0 - smoothstep(0.05 - aa, 0.05 + aa, rs)) * step(0.01, W.x) * vis;
    c = mix(c, ramp(table, 1.0, E + 0.12) * 1.02 + 0.03, disc);

    float2 q = float2((uv.x - M.x) * asp, uv.y - M.y) / 0.04;
    float mq = dot(q, q);
    float lit = moonLight(q, MO, aa / 0.04);
    float moon = (1.0 - smoothstep(1.0 - aa * 40.0, 1.0 + aa * 40.0, mq)) * smoothstep(0.0, 0.25, W.y) * vis;
    float3 moonLit = float3(table[MOON], table[MOON + 1], table[MOON + 2]);
    float3 moonDark = float3(table[MOON + 3], table[MOON + 4], table[MOON + 5]);
    float star = starIntensity(uv, asp, M, W.y, E, PH, Q, T);
    c = mix(c, moonLit, clamp(star, 0.0, 1.0));
    c = mix(c, mix(moonDark, moonLit, lit), moon);

    float3 g = stopColor(table, 5, E);
    // Subtle atmospheric softening right along the horizon seam and fine grain
    // so the stepped bands read like screen-printed ink rather than flat banding.
    float seam = 1.0 - smoothstep(0.0, 0.022, max(uv.y - H, 0.0));
    c = mix(c, mix(c, g, 0.22), seam);
    float2 grainCell = floor(position * max(scale, 1.0));
    float grain = (fract(sin(dot(grainCell, float2(12.9898, 78.233))) * 43758.5453) - 0.5) * 0.016;
    float3 outColor = uv.y < H ? clamp(g + grain * 0.5, 0.0, 1.0) : clamp(c + grain, 0.0, 1.0);
    return half4(half3(outColor), 1.0h);
}
