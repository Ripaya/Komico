#include <flutter/runtime_effect.glsl>

// Real-time Contrast-Adaptive Sharpening (CAS) GPU fragment shader for Komico Reader.
// Sharpens low-resolution comic/manga scans while preserving flat cel-shaded regions
// and avoiding haloing around black ink linework.

uniform vec2 uSize;        // Viewport / image size in pixels
uniform float uStrength;   // 0.0 (Off), 0.45 (Balanced), 0.90 (High)
uniform float uWarmth;     // 0.0 (Neutral) .. 1.0 (Warm Night Filter)
uniform vec4 uCropRect;    // Normalized crop rect (left, top, width, height) in [0..1]
uniform sampler2D uTexture;

out vec4 fragColor;

float luma(vec3 c) {
    return dot(c, vec3(0.299, 0.587, 0.114));
}

void main() {
    vec2 localUv = clamp(FlutterFragCoord().xy / max(uSize, vec2(1.0)), 0.0, 1.0);
    vec2 minUv = uCropRect.xy;
    vec2 maxUv = min(vec2(1.0), uCropRect.xy + max(uCropRect.zw, vec2(0.0001)));
    vec2 uv = minUv + localUv * (maxUv - minUv);
    vec2 texel = (maxUv - minUv) / max(uSize, vec2(1.0));

    vec4 centerSample = texture(uTexture, uv);
    vec3 c = centerSample.rgb;

    if (uStrength > 0.01) {
        vec3 n = texture(uTexture, clamp(uv + vec2(0.0, -texel.y), minUv, maxUv)).rgb;
        vec3 s = texture(uTexture, clamp(uv + vec2(0.0,  texel.y), minUv, maxUv)).rgb;
        vec3 w = texture(uTexture, clamp(uv + vec2(-texel.x, 0.0), minUv, maxUv)).rgb;
        vec3 e = texture(uTexture, clamp(uv + vec2( texel.x, 0.0), minUv, maxUv)).rgb;

        vec3 minRgb = min(c, min(min(n, s), min(w, e)));
        vec3 maxRgb = max(c, max(max(n, s), max(w, e)));

        float contrast = luma(maxRgb - minRgb);
        // Attenuate sharpening on ultra-high-contrast edges (ink lines) to avoid ringing.
        float adaptiveWeight = uStrength * smoothstep(0.02, 0.18, contrast) * (1.0 - 0.35 * smoothstep(0.55, 0.95, contrast));

        vec3 blur = (n + s + w + e) * 0.25;
        vec3 sharpened = c + (c - blur) * (adaptiveWeight * 1.65);
        c = clamp(sharpened, minRgb * 0.92, min(vec3(1.0), maxRgb * 1.08));
    }

    if (uWarmth > 0.01) {
        vec3 warmTint = vec3(1.0, 1.0 - 0.14 * uWarmth, 1.0 - 0.32 * uWarmth);
        c = c * warmTint;
    }

    fragColor = vec4(clamp(c, 0.0, 1.0), centerSample.a);
}
