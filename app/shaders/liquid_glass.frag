#version 460 core

// Liquid glass pane: refracts a snapshot of what lies behind a rounded
// rectangle like a thick lens with a rounded rim, with chromatic dispersion,
// a light frost, a tint for legibility and a specular rim light.
//
// Drawn by RenderLiquidGlass (lib/core/widgets/liquid_glass.dart) over the
// pane's own bounds; FlutterFragCoord() is in pane-local logical pixels.

precision highp float;

#include <flutter/runtime_effect.glsl>

uniform vec2 uSize;        // pane size
uniform float uRadius;     // corner radius
uniform vec2 uSnapOrigin;  // pane top-left inside the snapshot
uniform vec2 uSnapSize;    // snapshot size
uniform float uScale;      // pane-local to snapshot units (route transitions)
uniform float uRefraction; // displacement at the rim
uniform float uBevel;      // how far the rounded rim reaches inwards
uniform float uDispersion; // chromatic spread, fraction of the displacement
uniform float uFrost;      // blur radius
uniform vec4 uTint;        // rgb + mix amount
uniform float uSaturation; // 1 = unchanged
uniform float uHighlight;  // rim light strength
uniform vec2 uLight;       // unit vector towards the light

uniform sampler2D uTexture;

out vec4 fragColor;

float sdRoundBox(vec2 p, vec2 b, float r) {
  vec2 q = abs(p) - b + vec2(r);
  return min(max(q.x, q.y), 0.0) + length(max(q, 0.0)) - r;
}

vec4 snapshot(vec2 p) {
  vec2 uv = (uSnapOrigin + p * uScale) / uSnapSize;
#ifdef IMPELLER_TARGET_OPENGLES
  // Offscreen render targets are stored bottom-up on GLES.
  uv.y = 1.0 - uv.y;
#endif
  return texture(uTexture, clamp(uv, vec2(0.0), vec2(1.0)));
}

void main() {
  vec2 p = FlutterFragCoord().xy;
  vec2 halfSize = uSize * 0.5;
  float r = min(uRadius, min(halfSize.x, halfSize.y));
  vec2 c = p - halfSize;
  float d = sdRoundBox(c, halfSize, r);
  float coverage = clamp(0.5 - d, 0.0, 1.0);
  if (coverage <= 0.0) {
    fragColor = vec4(0.0);
    return;
  }

  // Outward surface normal from the distance field.
  float e = 0.75;
  vec2 grad = vec2(
    sdRoundBox(c + vec2(e, 0.0), halfSize, r) - sdRoundBox(c - vec2(e, 0.0), halfSize, r),
    sdRoundBox(c + vec2(0.0, e), halfSize, r) - sdRoundBox(c - vec2(0.0, e), halfSize, r)
  );
  vec2 n = grad / max(length(grad), 0.0001);

  // 1 at the rim, 0 where the glass becomes flat. A convex rim bends rays
  // inwards, so the pane shows what lies further inside: the background
  // looks magnified and pulled towards the edge. The rim is a quarter
  // circle in profile, so it steepens towards the edge: the bend gathers in
  // the last few pixels and the middle, where the labels sit, stays calm.
  float rim = 1.0 - clamp(-d / max(uBevel, 1.0), 0.0, 1.0);
  float bend = 1.0 - sqrt(max(1.0 - rim * rim, 0.0));
  vec2 shift = -n * uRefraction * bend;

  // Frosted, dispersed sample: a small golden-angle disc, every channel
  // displaced a little differently (blue bends most, red least).
  vec3 col = vec3(0.0);
  float weight = 0.0;
  for (int i = 0; i < 16; i++) {
    float fi = float(i);
    float radius = uFrost * sqrt(fi / 15.0);
    float angle = fi * 2.39996;
    vec2 o = vec2(cos(angle), sin(angle)) * radius;
    float w = 1.0 - 0.5 * fi / 15.0;
    col.r += snapshot(p + o + shift * (1.0 - uDispersion)).r * w;
    col.g += snapshot(p + o + shift).g * w;
    col.b += snapshot(p + o + shift * (1.0 + uDispersion)).b * w;
    weight += w;
  }
  col /= weight;

  float luma = dot(col, vec3(0.2126, 0.7152, 0.0722));
  col = mix(vec3(luma), col, uSaturation);

  // Adaptive tint: where the background contrasts with the glass, such as
  // dark text under light glass, the flat middle takes more tint so the
  // pane's own labels stay legible. Soft backgrounds keep the plain tint,
  // and the rim keeps showing the refraction.
  float contrast = smoothstep(0.15, 0.8, length(col - uTint.rgb) * 0.57735);
  float amount = uTint.a + (1.0 - uTint.a) * 0.6 * contrast * (1.0 - rim);
  col = mix(col, uTint.rgb, amount);

  // Light: a crisp specular line along the rim (strong where the rim faces
  // the light, fainter on the opposite side), a soft glow inside the lit
  // bevel and a little shade on the far one.
  float facing = dot(n, uLight);
  float line = 1.0 - smoothstep(0.0, 1.6, -d);
  float specular = line * (0.28 + 0.72 * max(facing, 0.0) + 0.45 * max(-facing, 0.0));
  float glow = rim * rim * rim * max(facing, 0.0) * 0.38;
  float shade = rim * rim * max(-facing, 0.0) * 0.10;
  col = col * (1.0 - shade) + vec3(uHighlight) * (specular + glow);

  fragColor = vec4(clamp(col, 0.0, 1.0) * coverage, coverage);
}
