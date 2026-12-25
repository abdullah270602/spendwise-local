#version 460 core
#include <flutter/runtime_effect.glsl>

// The place a stack stands in: a shallow seat cut into the page, the shadow
// the stack throws from it, and, when more is owed than there is, a hole as
// deep as what is owed.

precision highp float;

uniform vec2 uCentre;  // the middle of the seat's mouth, logical px
uniform vec2 uShape;   // mouth radius px, one device pixel px
uniform vec2 uUp;      // sin and cos of the camera's elevation
uniform vec3 uCast;    // where the shadow falls per unit of height; its depth
uniform vec4 uStack;   // height, radius of a coin, depth of the hole, presence
uniform vec3 uTone;    // what the hole is lit with, squared
uniform vec3 uPage;    // the page, squared
uniform float uPaper;
uniform float uHole;   // 0 for a seat, 1 for a hole

out vec4 fragColor;

// pow() of a negative number is anything a driver likes.
float bump(float x) { return exp(-x * x); }

void main() {
  float px = uShape.y / uShape.x;
  vec2 s = (FlutterFragCoord().xy - uCentre) / uShape.x;
  vec2 g = vec2(s.x, s.y / uUp.x);
  float rho = length(g);

  // Shadow of the stack: a capsule on the page, softer the further it runs.
  vec2 reach = uCast.xy * uStack.x;
  float t = clamp(dot(g, reach) / max(dot(reach, reach), 0.0001), 0.0, 1.0);
  float off = length(g - reach * t) - uStack.y;
  float soft = 0.10 + 0.55 * t * length(reach);
  float shadow = (1.0 - smoothstep(-soft, soft, off)) * (1.0 - 0.80 * t);
  float touch = exp(-max(rho - uStack.y, 0.0) * 7.0);
  float dark = uStack.w * max(shadow * uCast.z, touch * uCast.z * 0.9);

  float edge = (rho - 1.0) * rho /
      max(length(vec2(g.x, g.y / uUp.x)), 0.0001);
  float inside = clamp(0.5 - edge / px, 0.0, 1.0);

  vec4 colour = vec4(0.0, 0.0, 0.0, dark);

  if (inside > 0.0) {
    float x = clamp(g.x, -0.999, 0.999);
    float far = sqrt(1.0 - x * x);
    float drop = uStack.z;
    float z = g.y - drop * uUp.y / uUp.x;
    vec3 c;
    if (z > -far) {
      float in_ = length(vec2(x, z));
      float ao = 1.0 - 0.40 * exp(-(1.0 - min(in_, 1.0)) * 9.0 / (1.0 + 3.0 * drop));
      vec3 floor_ = mix(uPage * mix(1.0, 0.95, uPaper) + mix(0.006, 0.0, uPaper),
          uTone, uHole * min(0.10 + drop * 0.6, 0.40));
      c = floor_ * ao / (1.0 + uHole * drop * 0.9);
    } else {
      float deep = (g.y + far) / uUp.y * uUp.x / max(drop, 0.0001);
      float face = 0.60 + 0.40 * (-x * -0.5 + far * 0.6);
      c = mix(uPage * mix(0.6, 0.90, uPaper), uTone, uHole * 0.8) * face *
          mix(1.0, mix(0.10, mix(0.85, 0.30, uHole), uPaper), clamp(deep, 0.0, 1.0));
    }
    c *= 1.0 - 0.8 * dark;
    colour = mix(colour, vec4(sqrt(clamp(c, 0.0, 1.0)), 1.0), inside);
  }
  // The lip catches the light at the front and loses it at the back.
  float lip = bump((edge - px) / (px * 1.1));
  float front = clamp(g.y / max(rho, 0.001) * 0.7 + 0.3 - g.x * 0.25, 0.0, 1.0);
  float gleam = lip * front * mix(0.20, 0.70, uPaper) * (1.0 - dark);
  colour = colour * (1.0 - gleam) + vec4(gleam);
  fragColor = colour;
}
