#version 460 core
#include <flutter/runtime_effect.glsl>

// A thick piece of glass lying on the screen.
//
// Runs as a backdrop filter: uBackdrop is what is already drawn behind the
// glass. The rim is rounded, so light bends there (Snell's law) and the middle
// stays flat, or magnifies a little. See `LiquidGlass`.

precision highp float;

uniform vec2 uSize;     // backdrop, physical pixels (set by the engine)
uniform vec4 uRect;     // the glass: left, top, right, bottom
uniform float uRadius;  // corner radius
uniform float uBevel;   // width of the rounded rim
uniform float uBend;    // how far the rim throws the light
uniform float uZoom;    // magnification of the flat middle
uniform float uSplit;   // colour fringe at the rim, 0 none
uniform float uCap;     // brightest it may get, as relative luminance; 0 no limit
uniform sampler2D uBackdrop;

out vec4 fragColor;

const float kIndex = 1.5; // refractive index of glass

vec4 behind(vec2 p) {
  // No flip for OpenGL, whatever older examples say: Flutter 3.47 and later store it upright.
  return texture(uBackdrop, clamp(p, vec2(0.5), uSize - 0.5) / uSize);
}

float edge(vec2 p, vec2 halfSize, float r) {
  vec2 q = abs(p) - halfSize + r;
  return min(max(q.x, q.y), 0.0) + length(max(q, 0.0)) - r;
}

void main() {
  vec2 p = FlutterFragCoord().xy;
  vec2 halfSize = 0.5 * (uRect.zw - uRect.xy);
  vec2 centre = 0.5 * (uRect.xy + uRect.zw);
  vec2 q = p - centre;
  float r = min(uRadius, min(halfSize.x, halfSize.y));

  float d = edge(q, halfSize, r);
  vec2 n = vec2(edge(q + vec2(1.0, 0.0), halfSize, r) - edge(q - vec2(1.0, 0.0), halfSize, r),
                edge(q + vec2(0.0, 1.0), halfSize, r) - edge(q - vec2(0.0, 1.0), halfSize, r));
  n /= max(length(n), 1e-4);

  // The rim is a quarter circle: flat where it meets the middle, steep outside.
  float t = clamp(1.0 + d / uBevel, 0.0, 0.985);
  t = t * sqrt(t); // ease in, so lines curve into the rim instead of snapping
  float into = asin(t);
  float bent = asin(t / kIndex);
  float depth = sqrt(1.0 - t * t) + 0.35;
  float shift = tan(into - bent) * depth * uBend;

  vec2 at = centre + q / uZoom;
  vec4 c = behind(at - n * shift);
  if (uSplit > 0.0) {
    c.r = behind(at - n * shift * (1.0 - uSplit)).r;
    c.b = behind(at - n * shift * (1.0 + uSplit)).b;
  }

  if (uCap > 0.0) {
    // Roll bright things off towards the cap, so text on the glass stays readable.
    float l = max(dot(c.rgb * c.rgb, vec3(0.2126, 0.7152, 0.0722)), 1e-4);
    c.rgb *= sqrt(uCap * (1.0 - exp(-l / uCap)) / l);
  }
  fragColor = c;
}
