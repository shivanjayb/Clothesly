#version 460 core
#include <flutter/runtime_effect.glsl>

// A fogged window pane.
//
// Two copies of the same scene go in: sharp and fogged. The pane shows the
// fogged one, and lets the sharp one through wherever water or a finger has
// cleared the glass: behind sliding drops, along the trails they leave, and
// under the wipe mask.

precision highp float;

uniform vec2 uSize;      // logical pixels
uniform float uTime;     // seconds
uniform float uDrops;    // 0 dry pane .. 1 heavy rain
uniform float uFrost;    // 0 none .. 1 frozen edges
uniform float uOpen;     // 1 the whole pane is clear .. 0 fogged over
uniform sampler2D uScene;
uniform sampler2D uFog;
uniform sampler2D uWipe;

out vec4 fragColor;

const vec2 kScene = vec2(540.0, 1170.0);

// Brightest the pane may get, as relative luminance. Keeps white and
// secondary text at 4.5:1 or better anywhere on the glass.
const float kMaxLuma = 0.085;

float hash(vec2 p) {
  p = fract(p * vec2(123.34, 456.21));
  p += dot(p, p + 45.32);
  return fract(p.x * p.y);
}

float noise(vec2 p) {
  vec2 i = floor(p);
  vec2 f = fract(p);
  f = f * f * f * (f * (f * 6.0 - 15.0) + 10.0);
  return mix(mix(hash(i), hash(i + vec2(1.0, 0.0)), f.x),
             mix(hash(i + vec2(0.0, 1.0)), hash(i + vec2(1.0, 1.0)), f.x), f.y);
}

// Height of the uneven glass surface: broad swells with finer hammering on top.
float relief(vec2 p) {
  p += 5.0 * vec2(noise(p * 0.05), noise(p * 0.05 + 40.0)); // hide the noise grid
  return 0.6 * noise(p * vec2(0.09, 0.15)) + 0.4 * noise(p * vec2(0.2, 0.31) + 17.0);
}

// Fill the pane with the scene, cropping what doesn't fit.
vec2 cover(vec2 p) {
  float s = max(uSize.x / kScene.x, uSize.y / kScene.y);
  return clamp((p - 0.5 * uSize) / s / kScene + 0.5, 0.001, 0.999);
}

// One sheet of sliding drops, one per column.
// xy: refraction offset inside a drop, z: how clear the glass is, w: inside a drop.
vec4 slide(vec2 p, float w, float seed) {
  float col = floor(p.x / w);
  float n = hash(vec2(col, seed));
  if (n > uDrops) return vec4(0.0);

  float travel = uSize.y * 1.9;
  float t = uTime * (0.018 + 0.03 * hash(vec2(col, seed + 1.0))) + n * 17.0;
  t += 0.012 * sin(t * 71.0); // drops stick, then let go
  float cycle = floor(t);
  float head = fract(t) * travel - 20.0;

  float r = w * (0.085 + 0.055 * hash(vec2(col + cycle, seed + 2.0)));
  float cx = (col + 0.5 + (hash(vec2(col, seed + cycle)) - 0.5) * 0.36) * w;
  float bend = sin(p.y * 0.021 + n * 40.0) * 0.07 + sin(p.y * 0.063 + n * 90.0) * 0.025;
  float headBend = sin(head * 0.021 + n * 40.0) * 0.07 + sin(head * 0.063 + n * 90.0) * 0.025;

  vec2 d = p - vec2(cx + headBend * w, head);
  d.y *= d.y < 0.0 ? 0.72 : 0.95; // teardrop
  float inside = smoothstep(r, r * 0.88, length(d));

  // The trail: a clear track that breaks into beads, then fogs over again.
  float behind = head - p.y;
  float age = clamp(behind / (uSize.y * 0.62), 0.0, 1.0);
  float width = r * mix(0.95, 0.45, age) * (0.72 + 0.5 * noise(vec2(p.y * 0.11, col + seed)));
  float track = smoothstep(width, width * 0.35, abs(p.x - cx - bend * w));
  float broken = smoothstep(age * 1.05 - 0.22, age * 1.05 + 0.12, noise(vec2(p.y * 0.16, col * 7.0 + seed)));
  float trail = track * broken * step(0.0, behind) * (1.0 - age * age);

  return vec4(-d * 2.6 * inside, max(trail, inside), inside);
}

// Tiny condensation beads that come and go.
float beads(vec2 p) {
  vec2 cell = floor(p / 19.0);
  float n = hash(cell + 3.1);
  if (n > 0.16) return 0.0;
  vec2 c = (cell + 0.3 + 0.4 * vec2(hash(cell + 7.7), hash(cell + 9.2))) * 19.0;
  float life = 0.5 + 0.5 * sin(uTime * 0.25 + n * 200.0);
  float r = 0.9 + 1.9 * hash(cell + 5.5);
  return smoothstep(r, r * 0.4, length(p - c)) * life;
}

float frost(vec2 p) {
  vec2 uv = p / uSize;
  float edge = 1.0 - smoothstep(0.0, 0.34, min(min(uv.x, 1.0 - uv.x) * 1.2, min(uv.y, 1.0 - uv.y)));
  float fern = 0.0;
  float a = 0.5;
  vec2 q = p * 0.022;
  for (int i = 0; i < 4; i++) {
    fern += a * (1.0 - abs(2.0 * noise(q) - 1.0));
    q = mat2(1.6, 1.2, -1.2, 1.6) * q + 11.3;
    a *= 0.5;
  }
  return smoothstep(0.62, 0.95, fern) * (0.25 + 0.75 * edge);
}

float luma(vec3 c) {
  return dot(c * c, vec3(0.2126, 0.7152, 0.0722)); // close enough to linear light
}

void main() {
  vec2 p = FlutterFragCoord().xy;
  float wiped = texture(uWipe, p / uSize).r;

  // Uneven glass: the fog layer wobbles in short horizontal ripples.
  float h = relief(p);
  vec2 ripple = vec2(relief(p + vec2(1.6, 0.0)) - h, relief(p + vec2(0.0, 1.6)) - h);
  vec3 fog = texture(uFog, cover(p + ripple * 26.0)).rgb;
  fog += (ripple.y - ripple.x) * 0.075;

  vec4 a = slide(p, 74.0, 1.0);
  vec4 b = slide(p + vec2(31.0, 0.0), 47.0, 5.0);
  vec4 drop = a.w > b.w ? a : b;
  float clear = max(max(a.z, b.z), max(beads(p) * 0.7, wiped * 0.95));
  if (uOpen > 0.0) {
    // Fog creeps back from the edges in uneven patches.
    vec2 c = p / uSize - vec2(0.5, 0.46);
    float hold = 0.62 * dot(c, c) * 2.2 + 0.38 * noise(p * 0.014 + 9.0);
    clear = max(clear, smoothstep(hold - 0.12, hold + 0.34, uOpen * 1.34) * 0.96);
  }
  // Trails gather light from the scene, so look slightly through them.
  vec3 scene = texture(uScene, cover(p + drop.xy + ripple * 6.0 * (1.0 - drop.w))).rgb;
  vec3 col = mix(fog, scene, clear);

  float ice = frost(p) * uFrost * (1.0 - wiped);
  col = mix(col, vec3(0.62, 0.72, 0.84), ice * 0.34);

  // Roll bright areas off towards the cap instead of clipping them flat.
  float l = max(luma(col), 1e-4);
  col *= sqrt(kMaxLuma * (1.0 - exp(-l / kMaxLuma)) / l);

  // Water: dark rim, one small highlight.
  if (drop.w > 0.0) {
    float rim = smoothstep(9.0, 26.0, length(drop.xy));
    col *= 1.0 - 0.45 * rim * drop.w;
    vec2 spot = drop.xy - vec2(8.0, 10.0);
    col += 0.5 * smoothstep(4.5, 1.0, length(spot)) * drop.w;
  }
  fragColor = vec4(col, 1.0);
}
