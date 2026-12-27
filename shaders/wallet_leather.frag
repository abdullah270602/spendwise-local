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
// Off the square, or the eye finds the rows the plates were sown in.
const mat2 kTurn = mat2(0.829, 0.559, -0.559, 0.829);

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

// How far in from a cut edge. The strap has none at its top: it goes on over
// the back, and is known by its square corners.
float inside(vec2 p) {
  if (uForm.x < 2.0) p.y = max(p.y, 12.0);
  return max(-outline(p), 0.0);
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

// How the panel is cut, turned and pressed. The grain is not in it, because
// that knows its own slope.
float height(vec2 p) {
  float e = inside(p);
  float h = -1.9 * exp(-e / 1.25);
  h -= 0.34 * bell((e - 3.9) / 0.62);
  h -= uLines.x > 0.0 ? 0.62 * bell((e - uLines.x) / 1.5) : 0.0;
  // The second pocket: a rolled edge, and a crease run along under it.
  float s = seam(p);
  h += 1.15 * smoothstep(-0.7, 0.9, s) - 0.26 * bell((s - 3.7) / 0.6);
  return h;
}

// The grain of a hide: plates with rolled edges, and the creases between them.
// Gives the slope, how deep in a crease this is, and a number for the plate.
vec4 grain(vec2 p) {
  p = kTurn * p;
  vec2 n = floor(p), f = p - n;
  float near = 9.0, next = 9.0, which = 0.0;
  vec2 to = vec2(0.0);
  for (int j = -1; j <= 1; j++) {
    for (int i = -1; i <= 1; i++) {
      vec2 at = vec2(float(i), float(j));
      vec2 o = hash(n + at);
      vec2 r = at + o - f;
      float d = dot(r, r);
      if (d < near) {
        next = near; near = d; to = r; which = o.x;
      } else if (d < next) {
        next = d;
      }
    }
  }
  near = sqrt(near);
  float in_ = sqrt(next) - near;
  float roll = 1.0 - smoothstep(0.0, 0.55, in_);
  to = to * kTurn;
  return vec4(to / max(near, 0.08) * roll, 1.0 - smoothstep(0.0, 0.36, in_), which);
}

void main() {
  vec2 p = FlutterFragCoord().xy;
  float d = outline(p);
  float cover = clamp(0.5 - d * 2.5, 0.0, 1.0);
  if (cover <= 0.0) { fragColor = vec4(0.0); return; }
  float e = inside(p);

  const float s = 0.3;
  float h = height(p);
  vec2 g = vec2(height(p + vec2(s, 0.0)) - h, height(p + vec2(0.0, s)) - h) / s;
  // Filled from inside, so it turns away towards its sides.
  vec2 c = (p / uSize - 0.5) * 2.0;
  g -= vec2(c.x * c.x * c.x * 0.10, c.y * c.y * c.y * 0.12);

  // No two parts of a hide grew alike: the plates draw together and spread
  // apart, and lie in larger ones where the skin has folded.
  vec2 drift = vec2(noise(p * 0.11), noise(p * 0.11 + 41.0));
  float flank = noise(p * 0.026 + 3.0);
  vec4 fine = grain(p * 0.50 + 1.6 * drift);
  vec4 fold = grain(p * vec2(0.13, 0.17) + 1.1 * drift + 17.0);
  // It is ironed flat where it is turned, stitched and pressed.
  float flat_ = uLines.x > 0.0 ? bell((e - uLines.x) / 2.2) : 0.0;
  float full = uGrain * smoothstep(1.2, 5.0, e) * (1.0 - 0.7 * flat_) * (0.7 + 0.6 * flank);
  g += full * (0.15 * fine.xy + 0.035 * fold.xy);

  vec3 n = normalize(vec3(-g, 1.0));
  const vec3 key = vec3(-0.30, -0.46, 0.836);
  float lit = max(dot(n, key), 0.0) / 0.836;
  // Halfway between the light and the eye. Waxed leather has a wide soft shine
  // on it, strongest where the light falls first, and none down in a crease.
  const vec3 half_ = vec3(-0.1566, -0.2401, 0.9580);
  float turned = max(dot(n, half_), 0.0);
  vec2 lamp = (p / uSize - vec2(0.27, 0.16)) / vec2(0.62, 0.60);
  float shine = (0.055 * pow(turned, 16.0) + 0.10 * pow(turned, 70.0))
              * (0.35 + 0.65 * exp(-dot(lamp, lamp))) * (1.0 - 0.6 * full * fine.z);

  // Dye settles in the creases and takes a little differently on every plate.
  float tone = 1.0 - full * (0.045 * fine.z + 0.022 * fold.z - 0.035 * (fine.w - 0.5))
             + 0.05 * (flank - 0.5);
  // The edge is burnished until it is darker than the face.
  tone *= 1.0 - 0.24 * exp(-e / 0.8) - 0.07 * exp(-e / 5.0) - 0.05 * flat_;

  // Soft light from the top left, gone by the lower right.
  float fall = 1.085 - 0.150 * p.y / uSize.y - 0.065 * p.x / uSize.x;
  // The second pocket lies in the shade of its own turned edge.
  float below = seam(p);
  float shade = below > 0.0 ? 1.0 - 0.10 * exp(-below / 13.0)
                            : 1.0 - 0.26 * exp(below / 1.0) - 0.06 * exp(below / 5.0);

  // Pale leather has less room above it before it is only white.
  float most = max(max(uColour.r, uColour.g), max(uColour.b, 0.001));
  shine *= 1.7 - 1.25 * most;

  float v = tone * fall * shade * (0.34 + 0.66 * lit);
  // Shade on leather is a deeper colour of its own, never a greyer one.
  vec3 col = most * pow(uColour / most, vec3(1.0 + 1.3 * clamp(1.0 - v, 0.0, 1.0))) * v;
  fragColor = vec4(clamp(col + shine, 0.0, 1.0), 1.0) * cover;
}
