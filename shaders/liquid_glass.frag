#version 460 core
#include <flutter/runtime_effect.glsl>
precision highp float;

// Liquid glass over what's behind (BackdropFilter + ImageFilter.shader, Impeller).
// The rim bends the light inward; inside, a slow ripple and a slight magnify make
// whatever is underneath bend, so it never lines up with the text on the glass.

uniform vec2 uSize;     // set by the engine: size of the backdrop texture
uniform vec4 uRect;     // the glass, in the same pixels as FlutterFragCoord (x, y, w, h)
uniform float uRadius;  // corner radius (px)
uniform float uBand;    // how far in from the edge the rim bends (px)
uniform float uMag;     // how much the rim bends (px)
uniform float uWave;    // ripple inside (px)
uniform float uBright;  // 1.04 light, 1.10 dark
uniform sampler2D uTex; // set by the engine: what's behind

out vec4 fragColor;

float sdRR(vec2 p, vec2 b, float r) {
  vec2 q = abs(p) - b + r;
  return length(max(q, 0.0)) + min(max(q.x, q.y), 0.0) - r;
}

void main() {
  vec2 frag = FlutterFragCoord().xy;
  vec4 R = uRect;
  // Some engine versions hand over only the clipped area: then the texture is the glass.
  if (R.x + R.z > uSize.x + 2.0 || R.y + R.w > uSize.y + 2.0 || R.x < -2.0 || R.y < -2.0) {
    R = vec4(0.0, 0.0, uSize);
  }
  vec2 half_ = R.zw * 0.5;
  vec2 p = frag - (R.xy + half_);
  float r = min(uRadius, min(half_.x, half_.y));
  float d = sdRR(p, half_, r);
  vec2 n = vec2(
    sdRR(p + vec2(1.0, 0.0), half_, r) - sdRR(p - vec2(1.0, 0.0), half_, r),
    sdRR(p + vec2(0.0, 1.0), half_, r) - sdRR(p - vec2(0.0, 1.0), half_, r));
  n = n / max(length(n), 0.0001);

  float band = max(uBand, 1.0);
  float t = clamp(-d / band, 0.0, 1.0);          // 0 at the edge, 1 deep inside
  vec2 off = -n * uMag * pow(1.0 - t, 2.5);       // the rim: light bends inward

  vec2 u = (frag - R.xy) / max(R.zw, vec2(1.0));
  const float TAU = 6.2831853;
  off += t * uWave * vec2(
    sin(TAU * (u.y * 1.3 + u.x * 0.4)) * 0.8 + sin(TAU * u.x * 2.1) * 0.5,
    sin(TAU * (u.x * 1.1 - u.y * 0.5) + 1.3) * 0.8 + sin(TAU * u.y * 2.4) * 0.5);
  off += -p * 0.10 * t;                           // a slight magnify

  vec2 uv = (frag + off) / uSize;
#ifdef IMPELLER_TARGET_OPENGLES
  uv.y = 1.0 - uv.y;
#endif
  vec4 c = texture(uTex, clamp(uv, vec2(0.0), vec2(1.0)));
  float g = dot(c.rgb, vec3(0.299, 0.587, 0.114));
  c.rgb = clamp(mix(vec3(g), c.rgb, 1.6) * uBright, 0.0, 1.0);
  fragColor = c;
}
