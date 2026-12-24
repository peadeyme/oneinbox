#version 460 core
#include <flutter/runtime_effect.glsl>
precision highp float;

// G4 (24-12): a blur that grows little by little toward the top (BackdropFilter +
// ImageFilter.shader, Impeller): sharp at the lower edge, soft under the clock. One pass.

uniform vec2 uSize;     // set by the engine: size of the backdrop texture
uniform vec4 uRect;     // the strip, in the same pixels as FlutterFragCoord (x, y, w, h)
uniform float uMax;     // how far the blur reaches at the very top (px)
uniform sampler2D uTex; // set by the engine: what's behind

out vec4 fragColor;

vec4 at(vec2 p) {
  vec2 uv = clamp(p / uSize, vec2(0.0), vec2(1.0));
#ifdef IMPELLER_TARGET_OPENGLES
  uv.y = 1.0 - uv.y;
#endif
  return texture(uTex, uv);
}

void main() {
  vec2 frag = FlutterFragCoord().xy;
  vec4 R = uRect;
  if (R.x + R.z > uSize.x + 2.0 || R.y + R.w > uSize.y + 2.0 || R.x < -2.0 || R.y < -2.0) {
    R = vec4(0.0, 0.0, uSize);
  }
  float t = clamp((frag.y - R.y) / max(R.w, 1.0), 0.0, 1.0); // 0 top, 1 bottom
  float k = 1.0 - smoothstep(0.35, 1.0, t);
  float r = uMax * k;
  vec4 sum = at(frag);
  float w = 1.0;
  // a golden spiral: even all around, more of it near the middle
  for (int i = 1; i <= 22; i++) {
    float f = float(i);
    float a = f * 2.3999632;
    float q = sqrt(f / 22.0);
    float g = exp(-1.8 * q * q);
    sum += at(frag + vec2(cos(a), sin(a)) * q * r) * g;
    w += g;
  }
  fragColor = sum / w;
}
