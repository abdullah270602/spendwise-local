#version 460 core
#include <flutter/runtime_effect.glsl>

// One piece of calfskin: a rounded panel whose top edge may have a thumb notch,
// with a turned and creased edge, a channel for the thread, and the edge of a
// second pocket across it. Drawn once into an image for each size, never per
// frame.

precision highp float;

uniform vec2 uSize;     // logical px
uniform vec4 uForm;     // top radius, foot radius, depth and half width of notch
uniform vec3 uLines;    // thread inset, height of the seam, depth of its notch
uniform float uGrain;   // 1 for the face of the hide, less for its back
uniform vec3 uColour;

out vec4 fragColor;

const float PI = 3.14159265;

// How far a line with a notch in it has fallen at x from the middle, and how
// steeply.
vec2 notch(float x, float depth) {
  float u = min(abs(x) / uForm.w, 1.0);
  return vec2(depth * 0.5 * (1.0 + cos(PI * u)),
              depth * 0.5 * PI / uForm.w * sin(PI * u));
}

float outline(vec2 p) {
  float hw = uSize.x * 0.5;
  float x = p.x - hw;
  vec2 lip = notch(x, uForm.z);
  float top = (lip.x - p.y) / sqrt(1.0 + lip.y * lip.y);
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

float bell(float x) { return exp(-x * x); }

// Signed distance below the seam; far above it where there is none.
float seam(vec2 p) {
  if (uLines.y <= 0.0) return -99.0;
  vec2 lip = notch(p.x - uSize.x * 0.5, uLines.z);
  return (p.y - uLines.y - lip.x) / sqrt(1.0 + lip.y * lip.y);
}

float height(vec2 p) {
  float e = -outline(p);
  float h = -1.5 * exp(-max(e, 0.0) / 1.1);
  h -= 0.30 * bell((e - 3.6) / 0.60);
  h -= uLines.x > 0.0 ? 0.42 * bell((e - uLines.x) / 1.7) : 0.0;
  h += 0.80 * smoothstep(-0.55, 0.55, seam(p));
  float calm = smoothstep(1.0, 5.0, e) * uGrain;
  h += calm * (0.13 * noise(p * 0.55) + 0.085 * noise(p * 1.15 + 9.0)
             + 0.045 * noise(p * 2.4 + 31.0));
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
  // Filled from inside, so it turns away towards its sides.
  vec2 c = (p / uSize - 0.5) * 2.0;
  g -= vec2(c.x * c.x * c.x * 0.10, c.y * c.y * c.y * 0.12);
  vec3 n = normalize(vec3(-g, 1.0));
  const vec3 key = vec3(-0.30, -0.46, 0.836);
  float lit = max(dot(n, key), 0.0) / 0.836;

  // The mottle is in the dye: small dark flecks that run together, over clouds
  // too wide to see as anything but unevenness.
  vec2 w = p + 1.7 * vec2(noise(p * 0.34), noise(p * 0.34 + 41.0));
  float fleck = smoothstep(0.34, 0.86, noise(w * 0.52) * 0.58 + noise(w * 1.05 + 7.0) * 0.42);
  float weave = noise(vec2(p.x * 1.5, p.y * 0.10)) + noise(vec2(p.x * 0.10, p.y * 1.5)) - 1.0;
  float tone = 1.0 - uGrain * (0.085 * fleck - 0.034 * weave)
             + 0.035 * (noise(p * 0.022 + 3.0) - 0.5);

  // Soft light from the top left, gone by the lower right.
  float fall = 1.085 - 0.125 * p.y / uSize.y - 0.055 * p.x / uSize.x;
  // The second pocket lies in the shade of its own turned edge.
  float below = seam(p);
  float shade = below > 0.0 ? 1.0 - 0.085 * exp(-below / 15.0)
                            : 1.0 - 0.16 * exp(below / 0.8);
  float rim = 1.0 - 0.20 * exp(-max(-d, 0.0) / 0.7);

  float v = tone * fall * shade * rim * (0.34 + 0.66 * lit);
  // Shade on leather is warmer than the leather, never greyer.
  vec3 col = pow(uColour, vec3(1.0) + clamp(1.0 - v, 0.0, 1.0) * vec3(0.05, 0.35, 0.75)) * v;
  fragColor = vec4(clamp(col, 0.0, 1.0), 1.0) * cover;
}
