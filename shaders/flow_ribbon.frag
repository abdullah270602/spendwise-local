#version 460 core
#include <flutter/runtime_effect.glsl>

// Bands of lacquer. Each runs straight, turns once, and runs straight again,
// so its distance field is exact and every pixel knows where along the band it
// lies and how far across.

precision highp float;

uniform vec4 uPage;   // one device pixel, 1 on paper, the light: where, how much
uniform vec3 uGround;
uniform vec3 uKeep;   // what a band is before it turns: money that came in
uniform vec3 uGone;   // or money that was drawn on instead
// Four to a band:
//   x, half width, way (1 down, -1 up), y it turns to
//   start before the turn, radius, visible length, presence
//   colour, 1 when its near side was never joined to another
//   middle and half width of the trunk, where its far side parts, where it
//   parts itself and takes its colour
uniform vec4 uBand[28];

out vec4 fragColor;

const vec3 L = vec3(-0.424, -0.627, 0.654);

void place(vec2 p, vec4 a, vec4 b, out float u, out float s, out vec2 eu,
           out vec2 es) {
  vec2 v = vec2(p.x - a.x - b.y, (p.y - a.w) * a.z + b.y);
  float turn = -b.y - b.x;
  if (v.y < 0.0) {
    u = v.x + b.y;
    s = turn + v.y;
    eu = vec2(1.0, 0.0);
    es = vec2(0.0, 1.0);
  } else if (v.x > 0.0) {
    u = b.y - v.y;
    s = turn + b.y * 1.5708 + v.x;
    eu = vec2(0.0, -1.0);
    es = vec2(1.0, 0.0);
  } else {
    float r = max(length(v), 0.001);
    u = b.y - r;
    s = turn + b.y * atan(v.y, -v.x);
    eu = -v / r;
    es = vec2(v.y, -v.x) / r;
  }
  eu.y *= a.z;
  es.y *= a.z;
}

// The corners are rounded only on a side that is not joined to another band.
float outline(float u, float s, float half_, float seen, vec2 open) {
  float corner = min(half_, 9.0) * (u < 0.0 ? open.x : open.y);
  vec2 q = vec2(abs(u) - half_, max(-s, s - seen)) + corner;
  return min(max(q.x, q.y), 0.0) + length(max(q, 0.0)) - corner;
}

float slope(float inside, float width) {
  float t = clamp(1.0 - inside / width, 0.0, 1.0);
  return t * t * 1.5;
}

void band(vec2 p, vec4 a, vec4 b, vec4 c, vec4 d, inout vec4 col,
          inout float shade) {
  if (a.y < 0.05 || b.z < 0.5) return;
  float u, s;
  vec2 eu, es;
  float turn = -b.y - b.x;

  // Its shadow, on the page and on whatever band lies under it.
  place(p - vec2(5.0, 9.0), a, b, u, s, eu, es);
  float thrown = 1.0 - smoothstep(-13.0, 13.0, outline(u, s, a.y, b.z, vec2(1.0)));
  thrown *= min(a.y / 5.0, 1.0) * b.w;
  shade = max(shade, thrown);
  float free = smoothstep(turn - 20.0, turn + 24.0, s);

  place(p, a, b, u, s, eu, es);
  // Joined to its neighbours at first: the seams open as it nears its turn.
  float near = smoothstep(d.w - 40.0, d.w + 6.0, s);
  float left = max(c.w, near);
  float right = smoothstep(d.z - 40.0, d.z + 6.0, s);
  float dist = outline(u, s, a.y, b.z, vec2(left, right));
  // Where it enters, its corners are the whole trunk's, however thin the
  // band that stands at the edge of it.
  if (s < 12.0) {
    vec2 q = vec2(abs(p.x - d.x) - d.y, -s) + min(d.y, 9.0);
    dist = max(dist, length(max(q, 0.0)) - min(d.y, 9.0));
  }

  float touch = exp(-max(dist, 0.0) / 4.0) * smoothstep(turn - 30.0, turn, s);
  shade = max(shade, touch * 0.6 * b.w);
  col.rgb *= 1.0 - mix(0.62, 0.36, uPage.y) * max(thrown * free, touch * 0.7);

  float cover = clamp(0.5 - (dist - 0.7 * (1.0 - min(left, right))) / uPage.x,
                      0.0, 1.0);
  if (cover <= 0.0) return;

  float round_ = min(a.y, 6.5);
  float across = slope(a.y - u, round_) * right - slope(a.y + u, round_) * left;
  across += 0.17 * mix((p.x - d.x) / max(d.y, 1.0), u / max(a.y, 5.0), near);
  float along = slope(b.z - s, mix(6.5, round_, min(left, right))) - 0.8 * slope(s, 20.0);
  vec3 n = normalize(vec3(eu * across + es * along, 1.0));

  vec3 from = a.z > 0.0 ? uKeep : uGone;
  vec3 tone = mix(from, c.rgb, smoothstep(d.w - 6.0, d.w + 64.0, s));
  float key = max(dot(n, L), 0.0) / L.z;
  vec3 lit = tone * mix(mix(0.30, 0.48, uPage.y), 1.0, key);
  // Glaze runs thin over an edge and shows paler there.
  float thin = clamp(length(vec2(across, along)) - 0.3, 0.0, 1.0);
  lit = mix(lit, sqrt(lit), thin * 0.22 * max(key - 0.5, 0.0));

  // One long window up and to the left, mirrored.
  vec3 r = 2.0 * n.z * n - vec3(0.0, 0.0, 1.0);
  float q = dot(r.xy, vec2(-0.60, -0.80));
  float pane = smoothstep(0.02, 0.135, q) * (1.0 - smoothstep(0.150, 0.165, q));
  float rim = smoothstep(0.55, 0.85, q);
  float away = (s - uPage.z) / 54.0;
  float gleam = uPage.w * exp(-away * away);
  float gloss = pane * (mix(0.16, 0.07, uPage.y) + 0.34 * gleam) +
                rim * 0.30 + gleam * 0.05;
  lit += gloss * mix(vec3(1.0), tone, 0.15);

  lit = mix(uGround, lit, b.w);
  col = mix(col, vec4(lit, 1.0), cover);
}

void main() {
  vec2 p = FlutterFragCoord().xy;
  vec4 col = vec4(0.0);
  float shade = 0.0;
  band(p, uBand[0], uBand[1], uBand[2], uBand[3], col, shade);
  band(p, uBand[4], uBand[5], uBand[6], uBand[7], col, shade);
  band(p, uBand[8], uBand[9], uBand[10], uBand[11], col, shade);
  band(p, uBand[12], uBand[13], uBand[14], uBand[15], col, shade);
  band(p, uBand[16], uBand[17], uBand[18], uBand[19], col, shade);
  band(p, uBand[20], uBand[21], uBand[22], uBand[23], col, shade);
  band(p, uBand[24], uBand[25], uBand[26], uBand[27], col, shade);
  float dark = shade * mix(0.55, 0.17, uPage.y) * (1.0 - col.a);
  // The colours are given squared, which is near enough to light.
  vec3 ink = sqrt(clamp(col.rgb / max(col.a, 0.001), 0.0, 1.0));
  fragColor = vec4(ink * col.a, col.a + dark);
}
