/* The light of the case, in shaders. All LEDs lie close to one plane, so what they
   throw around is a picture of that plane, blurred: `near`, `mid` and `far`. Every
   surface looks up its light there, a little further the way it faces, and what it
   mirrors where the reflection goes. */

export const FIELD = /* glsl */ `
uniform sampler2D near; uniform sampler2D mid; uniform sampler2D far; uniform vec2 half_;
vec2 at(vec2 p) { return p / (2. * half_) + .5; }
vec3 nearOf(vec2 p) { return texture(near, at(p)).rgb; }
vec3 midOf(vec2 p) { return texture(mid, at(p)).rgb; }
vec3 farOf(vec2 p) { return texture(far, at(p)).rgb; }
float hash(vec2 p) { vec3 q = fract(vec3(p.xyx) * .1031); q += dot(q, q.yzx + 33.33); return fract((q.x + q.y) * q.z); }
`
/** The full screen, or a square target. */
export const FULL = /* glsl */ `out vec2 uv; void main() { uv = vec2((gl_VertexID << 1) & 2, gl_VertexID & 2); gl_Position = vec4(uv * 2. - 1., 0., 1.); }`

export const SOLID_VERT = /* glsl */ `
in vec3 position; in vec3 normal; in vec4 skin;
#ifdef TURNS
in mat4 instanceMatrix;
#endif
uniform mat4 modelMatrix; uniform mat4 viewMatrix; uniform mat4 projectionMatrix;
out vec3 P; out vec3 N; out vec4 S;
void main() {
  vec4 p = vec4(position, 1.); vec3 n = normal;
#ifdef TURNS
  p = instanceMatrix * p; n = mat3(instanceMatrix) * n;
#endif
  P = p.xyz; N = n; S = skin;
  gl_Position = projectionMatrix * viewMatrix * modelMatrix * p;
}`
export const SOLID_FRAG = /* glsl */ `
precision highp float;
${FIELD}
uniform vec3 eye; uniform vec3 ground; uniform vec3 edge; uniform sampler2D shade; uniform vec2 size; uniform float dim; uniform vec4 spot;
in vec3 P; in vec3 N; in vec4 S; out vec4 colour;
void main() {
  vec3 n = normalize(N), v = normalize(eye - P);
  if (dot(n, v) < 0.) n = -n;
  // Brushed metal: the grain runs across, and turns the highlights a little.
  if (S.w > 0.) n = normalize(n + vec3(0., (hash(vec2(floor(P.y * 3.), floor(P.z * 1.5))) - .5) * .05 * S.w, 0.));
  float reach = exp(-max(0., 16. - P.z) / 48.), front = .5 + .5 * n.z, open = mix(1., texture(shade, P.xy / size + .5).r, S.z);
  vec3 light = nearOf(P.xy + n.xy * 11.) * (reach * 2.1) + midOf(P.xy + n.xy * 40.) * (.25 + .75 * reach) * .95 + farOf(P.xy + n.xy * 110.) * .42;
  // What faces you stands before the lights: hardly anything of them falls on it.
  float before = mix(1., .30, smoothstep(.75, .98, n.z) * smoothstep(-8., 9., P.z));
  vec3 c = light * S.x * (.12 + .88 * front * front) * open * before;
  if (S.w < 0.) c *= 1. + 1.9 * texture(shade, P.xy / size + .5).g;
  // What it mirrors: the lights lie sideways of it, not where you are.
  vec3 r = reflect(-v, n);
  float aside = 1. - smoothstep(.25, .97, r.z), facing = max(dot(n, v), 0.), fresnel = .06 + .94 * pow(1. - facing, 5.);
  vec3 seen = mix(nearOf(P.xy + r.xy * 20.) * 2.6, midOf(P.xy + r.xy * 62.) * 1.8, .35);
  c += seen * S.y * aside * (.42 + fresnel) * mix(1., open, .5);
  // A trace of the room: a high window behind you, to the left.
  float sky = max(0., dot(n, normalize(vec3(-.45, .75, .5))));
  c += ground * (.10 + .34 * sky) * S.x * open + edge * (pow(1. - facing, 3.) * .012 + pow(max(0., dot(r, normalize(vec3(-.42, .80, .42)))), 14.) * .10) * S.y;
  // The part you work on stands out, the rest steps back.
  vec2 d = max(abs(P.xy - spot.xy) - spot.zw, 0.);
  c *= mix(1., .16 + .84 * exp(-dot(d, d) / 1100.), dim);
  colour = vec4(c, 1.);
}`

export const LED_VERT = /* glsl */ `
in vec3 position; in vec4 seg; in vec4 more; in vec3 tint; in vec3 tail;
uniform mat4 modelMatrix; uniform mat4 viewMatrix; uniform mat4 projectionMatrix;
out vec3 C; out vec3 D; out vec2 Q; out vec3 P; out float strong;
void main() {
  vec2 a = seg.xy, b = seg.zw, d = b - a; float l = max(length(d), .001); vec2 u = d / l, s = vec2(-u.y, u.x);
#ifdef FLAT
  // Seen from far, a light is wider than it is.
  float w = more.z + 3.;
  vec3 p = vec3(mix(a, b, position.x + .5) + s * position.y * w, 0.); strong = more.w * more.z / w;
#else
  vec3 p = vec3(mix(a, b, position.x + .5) + s * position.y * more.z, mix(more.x, more.y, position.x + .5) + position.z * 3.); strong = 1.;
#endif
  C = tint; D = tail; Q = position.xy; P = p;
  gl_Position = projectionMatrix * viewMatrix * modelMatrix * vec4(p, 1.);
}`
export const LED_FRAG = /* glsl */ `
precision highp float;
uniform float gain; uniform float dim; uniform vec4 spot;
in vec3 C; in vec3 D; in vec2 Q; in vec3 P; in float strong; out vec4 colour;
void main() {
#ifdef FLAT
  colour = vec4(mix(C, D, Q.x + .5) * strong * gain, 1.);
#else
  // A milky bar: brightest along its middle.
  float y = .35 + 1.1 * exp(-Q.y * Q.y * 9.);
  vec2 d = max(abs(P.xy - spot.xy) - spot.zw, 0.);
  colour = vec4((mix(C, D, Q.x + .5) * gain * y + .006) * mix(1., .10 + .90 * exp(-dot(d, d) / 700.), dim), 1.);
#endif
}`

export const LCD_VERT = /* glsl */ `
in vec3 position; uniform mat4 modelMatrix; uniform mat4 viewMatrix; uniform mat4 projectionMatrix; uniform vec3 place; uniform vec2 wh;
out vec2 uv; out vec3 P;
void main() { uv = position.xy / wh + .5; P = position + place; gl_Position = projectionMatrix * viewMatrix * modelMatrix * vec4(P, 1.); }`
export const LCD_FRAG = /* glsl */ `
precision highp float;
uniform sampler2D a; uniform sampler2D b; uniform vec2 fitA; uniform vec2 fitB; uniform float mix_; uniform float gain; uniform vec3 eye; uniform vec2 on; uniform float dim; uniform vec4 spot;
in vec2 uv; in vec3 P; out vec4 colour;
vec3 lin(vec3 c) { return pow(c, vec3(2.2)); }
void main() {
  vec3 c = mix(lin(texture(a, (uv - .5) * fitA + .5).rgb) * on.x, lin(texture(b, (uv - .5) * fitB + .5).rgb) * on.y, mix_) * gain;
#ifndef FLAT
  // Glass over it: a sheen that slides as you turn the case.
  vec3 v = normalize(eye - P); float s = uv.x * .55 + uv.y * .5 - v.x * 1.6 - v.y * .8;
  c += vec3(.0022) + vec3(.0032) * smoothstep(.30, .56, s) * smoothstep(.62, .58, s);
  vec2 d = max(abs(P.xy - spot.xy) - spot.zw, 0.);
  c *= mix(1., .16 + .84 * exp(-dot(d, d) / 700.), dim);
#endif
  colour = vec4(c, 1.);
}`

export const GLASS_FRAG = /* glsl */ `
precision highp float;
${FIELD}
uniform vec3 eye; uniform vec3 edge; uniform vec2 size;
in vec2 uv; in vec3 P; out vec4 colour;
void main() {
  vec3 v = normalize(eye - P); float s = P.x / size.x * .8 + P.y / size.y * .55 - v.x * 1.9 - v.y * 1.1;
  float sheen = smoothstep(.30, .36, s) * smoothstep(.56, .44, s) + .5 * smoothstep(.60, .62, s) * smoothstep(.69, .66, s);
  float rim = pow(1. - max(v.z, 0.), 4.);
  vec2 q = size * .5 - 12. - abs(P.xy); float cut = 1. - smoothstep(0., 3., min(q.x, q.y));
  vec3 c = edge * (sheen * .0045 + rim * .02) + nearOf(P.xy * .985) * (cut * .16 + rim * .3) + midOf(P.xy) * cut * .15;
  colour = vec4(c, 1.);
}`

export const ROOM_FRAG = /* glsl */ `
precision highp float;
${FIELD}
uniform vec3 eye; uniform vec3 ground; uniform vec2 size; uniform sampler2D mirror; uniform vec2 screen; uniform float floor_;
in vec2 uv; in vec3 P; out vec4 colour;
void main() {
  float foot = -size.y * .5 - 9.;
  if (floor_ < .5) {
    // The wall behind the case catches what gets past it.
    float up = smoothstep(foot, foot + 320., P.y);
    vec3 c = farOf(P.xy * .74) * .11 + farOf(P.xy * .5) * .07;
    c += ground * (.055 + .05 * up) * (1. - .55 * smoothstep(300., 1300., length(P.xy)));
    colour = vec4(c * (.35 + .65 * up), 1.); return;
  }
  float out_ = max(0., P.z - 30.), back = max(0., -P.z - 80.);
  float away = exp(-(out_ + back) / 260.);
  vec3 c = (farOf(vec2(P.x, foot + 40.)) * .22 + midOf(vec2(P.x, foot + 70.)) * .10) * away;
  float under = smoothstep(-14., 26., abs(P.z + 20.) - 46.) + smoothstep(-10., 30., abs(P.x) - size.x * .5); 
  c *= .25 + .75 * min(1., under);
  // Polished stone: sharp where the case stands, softer further out.
  vec2 px = gl_FragCoord.xy / screen; vec3 v = normalize(eye - P);
  float soft = .6 + min(4., out_ * .014), f = .22 + .60 * pow(1. - max(v.y, 0.), 4.);
  vec3 m = vec3(0.); float w = 0.;
  for (int i = 0; i < 9; i++) {
    float o = (float(i) - 4.) * (.0016 + out_ * .000022), j = (hash(gl_FragCoord.xy + float(i) * 7.) - .5) * .0012;
    float k = exp(-float((i - 4) * (i - 4)) * .12); m += textureLod(mirror, px + vec2(j, o + j), soft).rgb * k; w += k;
  }
  c += m / w * f * exp(-out_ / 340.);
  c += ground * .05 * exp(-(out_ + back) / 700.);
  colour = vec4(c, 1.);
}`

export const BLUR_FRAG = /* glsl */ `
precision highp float; uniform sampler2D from; uniform vec2 by; in vec2 uv; out vec4 colour;
void main() {
  vec3 c = vec3(0.); float w = 0.;
  for (int i = -8; i <= 8; i++) { float k = exp(-float(i * i) / 26.); c += texture(from, uv + by * float(i)).rgb * k; w += k; }
  colour = vec4(c / w, 1.);
}`
export const DOWN_FRAG = /* glsl */ `
precision highp float; uniform sampler2D from; uniform vec2 by; uniform float first; in vec2 uv; out vec4 colour;
vec3 s(float x, float y) { return min(texture(from, uv + by * vec2(x, y)).rgb, vec3(14.)); }
void main() {
  vec3 c = s(0., 0.) * .125 + (s(-2., 2.) + s(2., 2.) + s(-2., -2.) + s(2., -2.)) * .03125 + (s(0., 2.) + s(-2., 0.) + s(2., 0.) + s(0., -2.)) * .0625 + (s(-1., 1.) + s(1., 1.) + s(-1., -1.) + s(1., -1.)) * .125;
  // Only what is bright glows.
  if (first > .5) { float m = max(c.r, max(c.g, c.b)); c *= smoothstep(.10, .9, m); }
  colour = vec4(c, 1.);
}`
export const UP_FRAG = /* glsl */ `
precision highp float; uniform sampler2D from; uniform vec2 by; uniform float k; in vec2 uv; out vec4 colour;
vec3 s(float x, float y) { return texture(from, uv + by * vec2(x, y)).rgb; }
void main() { colour = vec4((s(0., 0.) * 4. + (s(-1., 0.) + s(1., 0.) + s(0., 1.) + s(0., -1.)) * 2. + s(-1., 1.) + s(1., 1.) + s(-1., -1.) + s(1., -1.)) / 16. * k, 1.); }`
export const LAST_FRAG = /* glsl */ `
precision highp float; uniform sampler2D from; uniform sampler2D glow; uniform float bloom; uniform vec2 screen; uniform vec4 words; uniform float time; in vec2 uv; out vec4 colour;
float hash(vec2 p) { vec3 q = fract(vec3(p.xyx) * .1031); q += dot(q, q.yzx + 33.33); return fract((q.x + q.y) * q.z); }
void main() {
  vec3 c = texture(from, uv).rgb + texture(glow, uv).rgb * bloom;
  // Quiet behind the words above and below the case.
  float y = (1. - uv.y) * screen.y, quiet = max(1. - smoothstep(words.x * .45, words.x * 1.25, y), smoothstep(screen.y - words.y * 1.3, screen.y - words.y * .55, y));
  c *= 1. - quiet * words.z;
  // An eye that adapts: what is brightest goes towards white, its hue last.
  float m = max(c.r, max(c.g, c.b)), t = 1. - exp(-m * 1.25); c *= t / max(m, 1e-4);
  c = mix(c, vec3(t), .62 * smoothstep(.9, 5., m));
  c = pow(c, vec3(1. / 2.2));
  c += (hash(gl_FragCoord.xy + fract(time) * 61.) - .5) / 255. * 1.6;
  colour = vec4(c, 1.);
}`
