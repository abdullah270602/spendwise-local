#version 460 core
#include <flutter/runtime_effect.glsl>

// One coin, turned any way: satin glaze over turned metal, a raised rim and a
// milled edge. Seen without perspective, so equal coins are equal heights.
//
// View space: x right, y up, z towards the viewer. Lengths are in radii.
// Colours arrive squared and leave through a square root, near enough to
// light.

precision highp float;

uniform vec2 uCentre;  // the middle of the coin's body, logical px
uniform vec4 uShape;   // radius px, half thickness, reeds, one device pixel px
uniform vec3 uAxis;    // the coin's upward axis, unit
uniform vec3 uRight;   // the way its device reads, unit
uniform float uSpin;
uniform vec3 uLight;   // towards the lamp, unit
uniform vec2 uUp;      // the world's up: sin and cos of the elevation
uniform vec4 uAbove;   // the coin above: right, nearer, gap, how solid
uniform vec4 uLook;    // alpha, 1 on paper, dimming by its surroundings, device
uniform vec3 uTop;     // glaze on the upper face
uniform vec3 uUnder;   // on the lower
uniform vec3 uSide;    // round the edge
uniform vec4 uBeside;  // the stack next to it: its glaze, and from which side

out vec4 fragColor;

// pow() of a negative number is anything a driver likes.
float bump(float x) { return exp(-x * x); }

vec3 lit(vec3 base, vec3 n, float occlusion, float gloss) {
  vec3 up = vec3(0.0, uUp.y, uUp.x);
  float paper = uLook.y;
  float lamp = max(dot(n, uLight), 0.0);
  float sky = 0.5 + 0.5 * dot(n, up);
  vec3 h = normalize(uLight + vec3(0.0, 0.0, 1.0));
  float nh = max(dot(n, h), 0.0);
  // A broad window and the lamp inside it.
  float sheen = 0.16 * pow(nh, 9.0) + 0.50 * pow(nh, 90.0) * gloss;
  float graze = pow(1.0 - clamp(n.z, 0.0, 1.0), 3.0) * (0.35 + 0.65 * sky);
  vec3 body = base * (mix(0.18, 0.44, paper) + 0.30 * sky + 0.70 * lamp);
  vec3 shine = mix(vec3(1.0), base, mix(0.35, 0.65, paper));
  return (body + shine * (sheen + graze * 0.16)) * occlusion;
}

// The mark SpendWise goes by, four discs in a row, each lying on the last and
// struck up out of the field. Gives the way its edges fall, where it stands
// proud, and the shade gathered at its foot.
vec4 device(vec2 at, float px) {
  vec2 fall = vec2(0.0);
  float bare = 1.0, proud = 0.0, foot = 0.0;
  float bevel = max(0.022, px * 1.1);
  for (int i = 0; i < 4; i++) {
    // From the front one back.
    float k = 3.0 - float(i);
    float tall = i == 3 ? 0.46 : i == 2 ? 0.368 : i == 1 ? 0.303 : 0.276;
    vec2 r = vec2(tall * 0.36, tall);
    vec2 d = (at - vec2(-0.285 + 0.184 * k, 0.0)) / r;
    float len = max(length(d), 0.0001);
    vec2 up = d / r;
    float steep = max(length(up), 0.0001);
    float away = (len - 1.0) * len / steep;
    float on = clamp(0.5 - away / px, 0.0, 1.0);
    // A rounded shoulder, and a face that is very slightly domed.
    float shoulder = smoothstep(-2.0 * bevel, 0.0, away);
    fall += bare * on * (up / steep) * (shoulder * 1.05 + 0.10 * len);
    foot = max(foot, bare * (1.0 - on) * exp(-max(away, 0.0) / (bevel * 1.3)));
    proud += bare * on;
    bare *= 1.0 - on;
  }
  return vec4(fall, proud, foot);
}

void main() {
  float radius = uShape.x, thick = uShape.y;
  float px = uShape.w / radius;
  vec2 p = (FlutterFragCoord().xy - uCentre) / radius;
  p.y = -p.y;

  vec3 axis = uAxis;
  float lean = max(length(axis.xy), 0.0001);
  vec2 w = lean > 0.001 ? axis.xy / lean : vec2(0.0, 1.0);
  float squash = max(abs(axis.z), 0.0001);
  float half_ = thick * lean;

  // u runs along the axis as it falls on the screen, v across it.
  float u = dot(p, w);
  float v = dot(p, vec2(-w.y, w.x));

  // Signed distance to the outline, for its antialiasing.
  float past = max(abs(u) - half_, 0.0);
  vec2 e = vec2(v, past / squash);
  float el = max(length(e), 0.0001);
  float edge = (el - 1.0) * el / max(length(vec2(e.x, e.y / squash)), 0.0001);
  float cover = clamp(0.5 - edge / px, 0.0, 1.0);
  if (cover <= 0.0) {
    fragColor = vec4(0.0);
    return;
  }
  v = clamp(v, -0.9995, 0.9995);
  float bow = sqrt(1.0 - v * v);

  vec3 e1 = vec3(-w.y, w.x, 0.0);
  vec3 e2 = vec3(-w * axis.z, lean);

  // The face turned to us.
  float side = axis.z >= 0.0 ? 1.0 : -1.0;
  vec3 face = axis * side;
  float cu = u - side * half_;
  vec2 q = vec2(v, -cu / (squash * side));
  float rho = length(q);
  vec3 out_ = (e1 * q.x + e2 * q.y) / max(rho, 0.0001);
  float capEdge = (rho - 1.0) * rho /
      max(length(vec2(q.x, q.y / squash)), 0.0001);
  float cap = clamp(0.5 - capEdge / px, 0.0, 1.0);
  rho = min(rho, 1.0);

  vec3 colour = vec3(0.0);
  if (cap > 0.0) {
    vec3 base = side > 0.0 ? uTop : uUnder;
    // Outer roll, rim, the step down into the field, and the field's crown.
    float roll = smoothstep(0.94, 1.0, rho);
    float stepIn = bump((rho - 0.865) / 0.020);
    float slope = 0.95 * roll - 0.75 * stepIn + 0.10 * min(rho, 0.8);
    float field = 1.0 - smoothstep(0.82, 0.86, rho);

    // Where on the face this is, the way the device reads.
    vec3 on3 = e1 * q.x + e2 * q.y;
    vec3 ahead = cross(uRight, axis);
    vec2 flat_ = vec2(dot(on3, uRight) * side, dot(on3, ahead));
    float cs = cos(uSpin), sn = sin(uSpin);
    vec2 at = vec2(cs * flat_.x + sn * flat_.y, cs * flat_.y - sn * flat_.x);

    // A ring of beads inside the rim, as coins have.
    const float beads = 44.0;
    float turn = atan(at.y, at.x) * beads / 6.2831853;
    vec2 bead = vec2((fract(turn) - 0.5) * 6.2831853 / beads * rho, rho - 0.775);
    float bl = length(bead);
    float dome = 1.0 - smoothstep(0.018, 0.030, bl);
    vec2 bs = dome * smoothstep(0.004, 0.026, bl) * bead / max(bl, 0.0001) * 0.9;
    vec2 radial = at / max(length(at), 0.0001);
    vec2 lean2 = radial * bs.y + vec2(-radial.y, radial.x) * bs.x;
    // Foreshortened, a pixel covers more of the face.
    vec4 mark = rho < 0.56 ? device(at, px * 1.5) * uLook.w : vec4(0.0);
    lean2 += mark.xy;
    // Back out of the device's own directions.
    vec2 un = vec2(cs * lean2.x - sn * lean2.y, sn * lean2.x + cs * lean2.y);
    vec3 n = normalize(face + out_ * slope + uRight * un.x * side + ahead * un.y);
    // The heart is a second metal set into the first.
    float heart = 1.0 - smoothstep(0.655, 0.655 + 1.4 * px, rho);
    float joint = bump((rho - 0.66) / 0.014);
    n = normalize(n - out_ * joint * 0.7);
    float proud = max(heart, dome);
    base = mix(base, base * base * 1.15, 0.34 * heart * (1.0 - mark.z));
    float shade = 1.0 + 0.10 * mark.z - 0.42 * mark.w - 0.20 * joint - 0.17 * field * (1.0 - proud) -
        0.16 * bump((rho - 0.83) / 0.03);

    // What hangs over it.
    vec2 on = vec2(p.x - side * half_ * w.x, q.y);
    vec2 thrown = vec2(-uLight.x, uUp.x * uLight.y - uUp.y * uLight.z) * uAbove.z;
    float over = length(on - uAbove.xy - thrown);
    float soft = 0.05 + uAbove.z * 0.75;
    float dark = uAbove.w * (1.0 - smoothstep(1.0 - soft, 1.0 + soft, over)) /
        (1.0 + uAbove.z * 1.2);
    shade *= 1.0 - 0.72 * dark;

    // The lamp is near enough to be brighter on its own side.
    shade *= 1.0 + 0.16 * dot(on3, uLight) * (1.0 + field);
    colour = lit(base, n, shade, 1.0);
    // Turned metal: light gathers in a bow across the grain.
    vec3 h = normalize(uLight + vec3(0.0, 0.0, 1.0));
    float along = dot(cross(face, out_), h);
    float bowtie = pow(max(1.0 - along * along, 0.0), 26.0);
    colour += mix(vec3(1.0), base, 0.5) * bowtie * field * shade *
        smoothstep(0.15, 0.75, rho) * mix(0.17, 0.10, uLook.y) * max(dot(face, h), 0.0);
  }

  if (cap < 1.0) {
    float s = clamp((u + axis.z * bow) / max(half_, 0.0001), -1.0, 1.0);
    vec3 m = e1 * v + e2 * bow;
    float t = atan(v, bow) + uSpin;
    // Reeds fade where they are finer than the screen can hold.
    float pitch = 6.2831853 / uShape.z;
    float fine = clamp(1.5 - 1.3 * px / (pitch * max(bow, 0.05)), 0.0, 1.0);
    float land = smoothstep(0.80, 0.66, abs(s));
    float wave = t * uShape.z;
    float reed = land * fine;
    vec3 tangent = e1 * bow - e2 * v;
    vec3 n = m + tangent * sin(wave) * 0.62 * reed;
    float roll = smoothstep(0.62, 1.0, abs(s)) * sign(s);
    n = normalize(n + axis * roll * 0.95);
    float groove = 1.0 - 0.34 * reed * (0.5 - 0.5 * cos(wave));
    // The seam between this coin and its neighbours.
    float seam = 1.0 - 0.55 * smoothstep(0.62, 1.0, -s) -
        0.42 * smoothstep(0.72, 1.0, s) * uAbove.w * exp(-uAbove.z * 14.0);
    vec3 edge_ = lit(uSide, n, groove * seam, 0.7);
    // The next stack over, in the glaze.
    float facing = max(n.x * sign(uBeside.w), 0.0);
    edge_ += uBeside.rgb * abs(uBeside.w) * facing * facing * 0.30 * groove * seam;
    colour = mix(edge_, colour, cap);
  }

  float alpha = cover * uLook.x;
  fragColor = vec4(sqrt(clamp(colour * uLook.z, 0.0, 1.0)) * alpha, alpha);
}
