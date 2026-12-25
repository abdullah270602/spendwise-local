#version 460 core
#include <flutter/runtime_effect.glsl>

// Glaze lying in a ceramic basin. One shader draws both the free-standing
// basin on Home and a well cut into the slab on Accounts.
//
// x runs right, y up, z towards the viewer; the rim is y = 0. The basin is
// marched as a distance field, the glaze is a height field over it.

precision highp float;

uniform vec2 uCentre;   // where the middle of the rim falls, logical px
uniform float uScale;   // logical px per unit
uniform float uPixel;   // one device pixel, in units
uniform vec3 uView;     // sin and cos of the camera's elevation, perspective
uniform vec4 uShape;    // half width, half length, corner, depth
uniform vec3 uBody;     // wall thickness (large = a slab), lip, foot radius
uniform vec2 uLevel;    // glaze, and the saved layer under it: 0..1 of depth
uniform vec4 uWave;     // slosh across, slosh along, ring, second across
uniform vec4 uDrop;     // x, z, height, phase of ripples from one point
uniform vec4 uStream;   // x, top, bottom, radius of the falling glaze
uniform vec4 uTicks;    // days, days so far, marked day, strength
uniform float uLight;   // 1 on paper, 0 on graphite
uniform vec3 uClay;
uniform vec3 uGlaze;
uniform vec3 uSaved;
uniform sampler2D uTide; // the inner wall's history, floor at 0, rim at 1

out vec4 fragColor;

const vec3 L = vec3(-0.451, 0.798, 0.399);

float footprint(vec2 p) {
  vec2 q = abs(p) - uShape.xy + uShape.z;
  return length(max(q, 0.0)) + min(max(q.x, q.y), 0.0) - uShape.z;
}

// Positive inside the clay's hollow.
float hollow(float d, float y) {
  const float r = 0.26;
  vec2 q = vec2(d, -y - uShape.w) + r;
  return r - length(max(q, 0.0)) - min(max(q.x, q.y), 0.0);
}

// Where two faces meet, rolled over by k.
float roll(float a, float b, float k) {
  return min(max(a, b), -k) + length(max(vec2(a, b) + k, 0.0));
}

float clayField(vec3 p) {
  float d = footprint(p.xz);
  float body = roll(d - uBody.x, -p.y - uShape.w - 0.14, uBody.z);
  return roll(roll(body, p.y, uBody.y), hollow(d, p.y), uBody.y);
}

vec3 clayNormal(vec3 p) {
  const vec2 e = vec2(0.004, -0.004);
  return normalize(e.xyy * clayField(p + e.xyy) + e.yyx * clayField(p + e.yyx) +
                   e.yxy * clayField(p + e.yxy) + e.xxx * clayField(p + e.xxx));
}

float brim() { return -uShape.w * (1.0 - uLevel.x * 0.92); }

// Height of the surface above its level, as standing waves of the basin.
float swell(vec2 p) {
  vec2 q = p / uShape.xy;
  float rho = min(length(q), 1.2);
  float h = uWave.x * sin(1.5708 * clamp(q.x, -1.0, 1.0)) +
            uWave.y * sin(1.5708 * clamp(q.y, -1.0, 1.0)) +
            uWave.z * cos(3.6 * rho) + uWave.w * sin(4.7124 * q.x);
  if (uDrop.z > 0.0001) {
    float r = length(p - uDrop.xy);
    h += uDrop.z * cos(17.0 * r - uDrop.w) * exp(-2.4 * sqrt(r * r + 0.012));
  }
  return h;
}

vec3 surfaceNormal(vec2 p) {
  const float e = 0.012;
  float h = swell(p);
  vec2 g = vec2(swell(p + vec2(e, 0.0)) - h, swell(p + vec2(0.0, e)) - h) / e;
  // Thick glaze domes a little, and climbs where it touches the wall.
  float d = footprint(p);
  vec2 out2 = vec2(footprint(p + vec2(e, 0.0)) - d,
                   footprint(p + vec2(0.0, e)) - d) / e;
  g += out2 * 0.9 * exp(d * 26.0) - 0.07 * p / uShape.xy;
  return normalize(vec3(-g.x, 1.0, -g.y));
}

// How much of the key light reaches p past the lip.
float lit(vec3 p) {
  float drop = max(-p.y, 0.0);
  float w = 0.03 + 0.22 * drop;
  return 1.0 - smoothstep(-w, w, footprint(p.xz + L.xz * drop / L.y) + w * 0.4);
}

vec3 clayAt(vec3 p, vec3 n, bool inside) {
  vec3 base = uClay;
  float shadow = 1.0;
  float open = 1.0;
  if (inside) {
    float up = clamp(1.0 + p.y / uShape.w, 0.0, 1.0);
    // Averaged over the pixel: a line here is finer than one.
    float tap = uPixel / (uView.y * uShape.w) * 0.25;
    vec4 stain = (texture(uTide, vec2(0.5, 1.0 - up - 1.5 * tap)) +
                  texture(uTide, vec2(0.5, 1.0 - up - 0.5 * tap)) +
                  texture(uTide, vec2(0.5, 1.0 - up + 0.5 * tap)) +
                  texture(uTide, vec2(0.5, 1.0 - up + 1.5 * tap))) * 0.25;
    // The floor keeps no lines, only the wall does.
    float wall = 1.0 - smoothstep(0.45, 0.9, n.y);
    base = mix(base, stain.rgb / max(stain.a, 0.001), stain.a * wall);
    // The shade begins below the lip, not at a line along it.
    float below = smoothstep(0.0, 0.09, -p.y);
    shadow = mix(1.0, lit(p), below);
    float wide = min(uShape.x, uShape.y);
    open = 1.0 / (1.0 + 0.95 * pow(-min(p.y, 0.0) / wide, 1.3));
    // Corners hold less light.
    open *= mix(0.78, 1.0, smoothstep(0.0, 0.3, p.y + uShape.w));
  } else if (p.y < -0.02) {
    // The outside turns down towards its own shadow.
    float low = clamp(-p.y / (uShape.w + 0.14), 0.0, 1.0);
    open = mix(1.0, 0.42, low * low);
  }
  float key = max(dot(n, L), 0.0) * shadow;
  float sky = 0.62 + 0.38 * n.y;
  // Satin: a broad sheen where the clay turns through the light.
  float sheen = pow(max(dot(n, normalize(L + vec3(0.0, uView.x, uView.y))), 0.0), 26.0);
  // Level clay in the open comes out exactly the colour it was given.
  return base * (mix(0.36, 0.60, uLight) * sky * open +
                 mix(0.64, 0.40, uLight) * key / L.y) +
         sheen * shadow * mix(0.030, 0.0, uLight) * step(n.y, 0.995);
}

float room(vec3 p) { return hollow(footprint(p.xz), p.y); }

// Light above the basin: a dim room and one soft window.
vec3 sky(vec3 r) {
  vec2 q = vec2(r.x, r.y) / max(-r.z, 0.25);
  vec2 w = abs(q - vec2(-0.13, 0.80)) - vec2(0.13, 0.035);
  float window = 1.0 - smoothstep(-0.02, 0.10, length(max(w, 0.0)) +
                                                   min(max(w.x, w.y), 0.0));
  vec3 air = mix(uClay * 0.9, vec3(1.0), mix(0.10, 0.55, uLight));
  return air * mix(0.7, 0.3, uLight) + vec3(window) * mix(5.0, 9.0, uLight);
}

vec3 glazeAt(vec3 p, vec3 rd) {
  vec3 n = surfaceNormal(p.xz);
  vec3 bent = refract(rd, n, 0.69);

  // Down through the glaze to the clay under it.
  float path = 0.0;
  for (int i = 0; i < 9; i++) path += max(room(p + bent * path), 0.0);
  vec3 q = p + bent * path;
  float dq = footprint(q.xz);
  float onFloor = smoothstep(-0.02, -0.2, dq);
  vec2 away = -normalize(q.xz / uShape.xy + 0.0001);
  vec3 qn = normalize(mix(vec3(away.x, 0.25, away.y), vec3(0.0, 1.0, 0.0), onFloor));
  vec3 bed = clayAt(q, qn, true);

  // The saved layer lies at the bottom: how much of the path runs in it.
  float ys = -uShape.w * (1.0 - uLevel.y * 0.92);
  float inSaved = clamp((ys - q.y) / max(p.y - q.y, 0.001), 0.0, 1.0) * path;
  float inGlaze = path - inSaved;

  // Light goes in on the near side and gathers on the far one.
  float gather = dot(p.xz / uShape.xy, -normalize(L.xz + vec2(0.0, 0.5)));
  float light = mix(0.62, 1.0, lit(p)) * (1.0 + 0.30 * gather);
  // What each glaze lets through: its hue at full strength, so a dark tone
  // stains like coloured glass and not like smoke.
  vec3 hueG = uGlaze / max(max(uGlaze.r, uGlaze.g), uGlaze.b);
  vec3 hueS = uSaved / max(max(uSaved.r, uSaved.g), uSaved.b);
  vec3 deepG = uGlaze * mix(mix(vec3(1.0), hueG, 0.8) * 0.86, vec3(1.0), uLight);
  vec3 deepS = uSaved * mix(mix(vec3(1.0), hueS, 0.8) * 0.86, vec3(1.0), uLight);
  // White clay throws the stain back twice as strongly as dark clay does.
  hueG = pow(hueG, vec3(mix(1.0, 0.5, uLight)));
  hueS = pow(hueS, vec3(mix(1.0, 0.5, uLight)));
  // On dark clay the glaze glows over what is under it; on white it covers
  // it, and settles at its own tone where it is deep.
  vec3 col = bed;
  if (uLevel.y > 0.0) {
    float body = 1.0 - exp(-5.0 * inSaved);
    col *= exp(-(1.10 - hueS) * 6.0 * inSaved) * (1.0 - body * uLight);
    col += mix(uSaved, deepS, 1.0 - exp(-1.4 * inSaved)) * light * body;
  }
  float body = 1.0 - exp(-mix(2.0, 2.5, uLight) * inGlaze);
  col *= exp(-(1.10 - hueG) * mix(3.2, 3.0, uLight) * inGlaze) *
         (1.0 - body * uLight);
  col += mix(uGlaze, deepG, 1.0 - exp(-1.5 * inGlaze)) * light * body;

  // What the surface mirrors: the far wall, or the room above it.
  vec3 r = reflect(rd, n);
  float up = 0.0;
  for (int i = 0; i < 6; i++) up += max(room(p + r * up), 0.02);
  vec3 m = p + r * up;
  float open = smoothstep(-0.03, 0.02, m.y);
  vec2 wallN = -normalize(m.xz / uShape.xy + 0.0001);
  vec3 seen = mix(clayAt(m, vec3(wallN.x, 0.0, wallN.y), true) *
                      mix(1.0, 0.4, uLight), sky(r), open);
  float f = 0.035 + 0.965 * pow(1.0 - max(dot(-rd, n), 0.0), 5.0);
  col = mix(col, seen, f);

  // The bead of light where glaze meets clay.
  float edge = exp(footprint(p.xz) * 34.0);
  return col + uGlaze * edge * 0.16 * light;
}

void main() {
  vec2 frag = (FlutterFragCoord().xy - uCentre) / uScale;
  float px = frag.x, py = -frag.y;
  float s = uView.x, c = uView.y;
  vec3 fwd = vec3(0.0, -s, -c);
  vec3 plane = vec3(px, py * c, -py * s);
  vec3 rd = normalize(fwd + uView.z * plane);
  vec3 ro = plane + rd * (-plane.y / rd.y);

  float t = 0.0;
  float near = 1.0;
  float nearT = 0.0;
  float before = 1e3;
  bool hit = false;
  bool lost = false;
  bool passed = false;
  float foot = -(uShape.w + 0.14);
  for (int i = 0; i < 44; i++) {
    vec3 p = ro + rd * t;
    float d = clayField(p);
    if (d < 0.0012) { hit = true; break; }
    // Slipping past an edge: remember how closely, to soften it.
    if (!passed && d > before) {
      passed = true;
      near = before;
      nearT = t;
    }
    before = d;
    t += d;
    if (p.y < foot) { lost = true; break; }
  }

  vec4 col = vec4(0.0);
  vec3 p = ro + rd * t;
  float d = footprint(p.xz);
  // A ray still grazing the inner wall when the steps run out has met it.
  if (!hit && !lost) hit = hollow(d, p.y) > -0.02;
  bool inside = hit && hollow(d, p.y) > -0.02 && p.y < 0.0;
  if (hit) {
    vec3 n = clayNormal(p);
    col = vec4(clayAt(p, n, inside), 1.0);

    // Days, cut into the front lip under the finger.
    if (uTicks.x > 1.5 && p.z > 0.0 && d > 0.0 && p.y > -0.05) {
      float at = (p.x / (uShape.x * 0.86) * 0.5 + 0.5) * (uTicks.x - 1.0);
      float day = clamp(floor(at + 0.5), 0.0, uTicks.x - 1.0);
      float pitch = uShape.x * 1.72 / (uTicks.x - 1.0);
      float off = abs(at - day) * pitch;
      float mid = abs(d - uBody.x * 0.5) - uBody.x * 0.17;
      float cut = (1.0 - smoothstep(0.004, 0.004 + uPixel * 1.4, off)) *
                  (1.0 - smoothstep(0.0, uPixel * 1.5, mid)) *
                  smoothstep(0.028, 0.045, pitch);
      col.rgb *= 1.0 - cut * (day < uTicks.y ? 0.5 : 0.16);
      float mark = length(vec2((at - uTicks.z) * pitch, d - uBody.x * 0.5));
      float r = uBody.x * 0.24;
      col.rgb = mix(col.rgb, uGlaze,
                    uTicks.w * (1.0 - smoothstep(r - uPixel, r + uPixel, mark)));
    }
    if (uBody.x > 50.0) {
      // A slab is drawn by the widget around it; only the well is drawn here.
      col *= 1.0 - smoothstep(uBody.y * 0.9, uBody.y * 1.5, d);
    }
  }

  // Glaze over whatever the ray found, if it met the surface first.
  if (uLevel.x > 0.001 && inside) {
    float y = brim();
    float tg = (y - ro.y) / rd.y;
    for (int i = 0; i < 3; i++) {
      tg = (y + swell((ro + rd * tg).xz) - ro.y) / rd.y;
    }
    float over = t - tg;
    if (over > 0.0) {
      vec3 g = ro + rd * tg;
      col.rgb = mix(col.rgb, glazeAt(g, rd),
                    smoothstep(0.0, uPixel * 2.0, over));
    }
  }

  // The ground: shadow under the basin, a little light around it.
  if (!hit && uBody.x < 50.0) {
    vec3 g = ro + rd * ((foot - ro.y) / rd.y);
    float gd = footprint(g.xz - vec2(0.10, 0.02)) - uBody.x + uBody.z * 0.6;
    float contact = 0.55 * exp(-max(gd, 0.0) * 9.0);
    float thrown = 0.30 * exp(-max(gd - 0.02, 0.0) * 3.2);
    float a = clamp(contact + thrown, 0.0, 1.0) * mix(0.85, 0.42, uLight);
    a *= smoothstep(1.30, 0.98, length(g.xz * vec2(1.0, 1.2)) / (1.0 + uBody.x));
    col = vec4(0.0, 0.0, 0.0, a);
  }

  if (passed && near < uPixel) {
    vec3 e = ro + rd * nearT;
    vec3 n = clayNormal(e);
    vec4 rim = vec4(
        clayAt(e, n, hollow(footprint(e.xz), e.y) > -0.02 && e.y < 0.0), 1.0);
    if (uBody.x < 50.0) col = mix(rim, col, smoothstep(0.0, uPixel, near));
  }

  // The strand falling in.
  if (uStream.w > 0.0) {
    float along = -ro.z / rd.z;
    vec3 a = ro + rd * along;
    float top = uStream.y, low = max(uStream.z, brim());
    // Thinner as it gathers speed, and spreading where it lands.
    float r = uStream.w * (0.72 + 0.34 * smoothstep(low, 0.8, a.y) +
                           0.06 * sin(a.y * 9.0 + uDrop.w * 0.9) +
                           0.9 * exp(-max(a.y - low, 0.0) * 26.0) *
                               step(uStream.z, brim()));
    // Both ends are drops, not cuts.
    float over = max(max(a.y - top, uStream.z - a.y), 0.0);
    float q = length(vec2(a.x - uStream.x, over * 0.8)) / r;
    if (q < 1.2 && a.y > low - r) {
      float x = clamp((a.x - uStream.x) / r, -1.0, 1.0);
      float body = sqrt(max(1.0 - q * q, 0.0));
      vec3 g = uGlaze * (0.5 + 0.5 * body - 0.22 * x);
      g += vec3(0.5) * exp(-pow((x + 0.38) * 5.0, 2.0)) * body;
      float edge = 1.0 - smoothstep(1.0 - uPixel / r, 1.0 + uPixel / r, q);
      edge *= smoothstep(low - r * 0.4, low + r * 0.3, a.y) *
              smoothstep(0.0, 18.0, FlutterFragCoord().y);
      col = mix(col, vec4(g, 1.0), edge);
    }
  }

  // Lit in a squared space; back to display, with a grain too fine to see
  // that keeps the long gradients from banding.
  float grain = fract(sin(dot(FlutterFragCoord().xy, vec2(12.99, 78.23))) * 43758.5);
  vec3 shown = sqrt(clamp(col.rgb / max(col.a, 0.001), 0.0, 1.0));
  shown += (grain - 0.5) * 0.012;
  fragColor = vec4(clamp(shown, 0.0, 1.0) * col.a, col.a);
}
