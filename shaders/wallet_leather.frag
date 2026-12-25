#version 460 core
#include <flutter/runtime_effect.glsl>

// One piece of leather: a rounded panel whose top edge may dip, with a turned
// edge, a heat crease, a channel for the thread and pebbled grain. Drawn once
// into an image for each size, never per frame.

precision highp float;

uniform vec2 uSize;     // logical px
uniform vec4 uForm;     // top radius, foot radius, dip of the lip, thread inset
uniform vec2 uGrain;    // depth and size of the grain
uniform float uLight;   // 1 on paper, 0 on graphite
uniform vec3 uColour;

out vec4 fragColor;

float outline(vec2 p) {
  float hw = uSize.x * 0.5;
  float x = p.x - hw;
  float u = x / hw;
  float slope = 2.0 * uForm.z * u / hw;
  float top = (uForm.z * (1.0 - u * u) - p.y) / sqrt(1.0 + slope * slope);
  float foot = p.y - uSize.y;
  float r = top > foot ? uForm.x : uForm.y;
  vec2 q = vec2(abs(x) - hw, max(top, foot)) + r;
  return length(max(q, 0.0)) + min(max(q.x, q.y), 0.0) - r;
}

vec2 hash(vec2 p) {
  vec3 q = fract(vec3(p.xyx) * vec3(0.1031, 0.1030, 0.0973));
  q += dot(q, q.yzx + 33.33);
  return fract((q.xx + q.yz) * q.zy);
}

float noise(vec2 p) {
  vec2 i = floor(p), f = fract(p);
  f = f * f * (3.0 - 2.0 * f);
  return mix(mix(hash(i).x, hash(i + vec2(1.0, 0.0)).x, f.x),
             mix(hash(i + vec2(0.0, 1.0)).x, hash(i + vec2(1.0)).x, f.x), f.y);
}

// Pebbles are the gap between the nearest two of a scatter of points.
float pebble(vec2 p) {
  p += 0.55 * vec2(noise(p * 0.6), noise(p * 0.6 + 17.0));
  vec2 i = floor(p), f = fract(p);
  float a = 8.0, b = 8.0;
  for (int y = -1; y <= 1; y++) {
    for (int x = -1; x <= 1; x++) {
      vec2 c = vec2(float(x), float(y));
      vec2 d = c + hash(i + c) * 0.85 - f;
      float l = dot(d, d);
      if (l < a) { b = a; a = l; } else if (l < b) { b = l; }
    }
  }
  return smoothstep(0.0, 0.42, sqrt(b) - sqrt(a));
}

float bell(float x) { return exp(-x * x); }

float height(vec2 p) {
  float e = -outline(p);
  float h = -2.2 * exp(-max(e, 0.0) / 1.7);
  h -= 0.55 * bell((e - 4.6) / 0.8);
  h -= uForm.w > 0.0 ? 0.9 * bell((e - uForm.w) / 2.0) : 0.0;
  float calm = smoothstep(1.5, 5.5, e);
  h += uGrain.x * calm * (pebble(p / uGrain.y) + 0.35 * noise(p / uGrain.y * 3.1));
  return h;
}

void main() {
  vec2 p = FlutterFragCoord().xy;
  float d = outline(p);
  float cover = clamp(0.5 - d * 2.5, 0.0, 1.0);
  if (cover <= 0.0) { fragColor = vec4(0.0); return; }

  const float s = 0.3;
  float h = height(p);
  vec2 g = vec2(height(p + vec2(s, 0.0)) - h, height(p + vec2(0.0, s)) - h) / s;
  // The panel is filled from inside, so it turns away towards its sides.
  vec2 c = (p / uSize - 0.5) * 2.0;
  g -= vec2(c.x * c.x * c.x * 0.30, c.y * c.y * c.y * 0.34);
  vec3 n = normalize(vec3(-g, 1.0));

  const vec3 key = vec3(-0.40, -0.62, 0.675);
  float lit = max(dot(n, key), 0.0) / 0.675;
  vec3 half_ = normalize(key + vec3(0.0, 0.0, 1.0));
  float gloss = pow(max(dot(n, half_), 0.0), 26.0);
  float fall = 1.10 - 0.30 * p.y / uSize.y - 0.10 * p.x / uSize.x;
  float tone = 0.93 + 0.14 * noise(p * 0.035) - 0.05;

  vec3 col = uColour * tone * fall * (0.26 + 0.78 * lit);
  col += (0.045 + 0.03 * uLight) * gloss * fall * (0.5 + uColour);
  fragColor = vec4(clamp(col, 0.0, 1.0), 1.0) * cover;
}
