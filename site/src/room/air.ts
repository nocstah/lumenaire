import { AdditiveBlending, BufferGeometry, Float32BufferAttribute, GLSL3, HalfFloatType, Matrix4, Points, RawShaderMaterial, Vector2, WebGLRenderTarget, type IUniform } from 'three'
import { FIELD, FULL } from '@stage/room/shaders'
import { THROUGH } from './window'

/* The air of the room. A little haze hangs in it, thicker here than there, and takes the light of the case and what
   comes in by the window; dust floats through both. The haze is drawn at a third of the size: it has no edges. */

const HAZE = /* glsl */ `
precision highp float;
${FIELD}
${THROUGH}
uniform mat4 back; uniform vec3 eye; uniform vec2 size; uniform sampler2D cloud; uniform sampler2D glow; uniform vec2 heart; uniform float time; uniform float thick;
in vec2 uv; out vec4 colour;
void main() {
  vec4 h = back * vec4(uv * 2. - 1., .5, 1.); vec3 d = h.xyz / h.w - eye; d /= -d.z;
  float j = hash(gl_FragCoord.xy); vec3 c = vec3(0.);
  // Before the case: sheets of haze, further from the lights and so softer in them.
  for (int i = 0; i < 4; i++) {
    float f = float(i) + j * .8, z = 60. + f * 135.; if (z > eye.z - 60.) break;
    vec2 p = eye.xy + d.xy * (eye.z - z);
    float n = texture(cloud, p / 1700. + vec2(time * .0050, -time * .0032) + f * .23).b * .62 + texture(cloud, p / 610. + vec2(-time * .0080, -time * .0062) + f * .41).b * .38;
    vec2 e = smoothstep(half_, half_ * .55, abs(p));
    c += (farOf(p * (.90 - f * .05)) + midOf(p) * .10) * smoothstep(.30, .74, n) * e.x * e.y * (.115 - f * .018);
  }
  // What the window lets in, on its way across the room. What is behind the case is hidden by it.
  vec2 q = abs(eye.xy + d.xy * (eye.z - 33.)) - size * .5; bool covered = max(q.x, q.y) < 0.;
  if (beam.r + beam.g + beam.b > .0005) for (int i = 0; i < 9; i++) {
    float z = mix(WALL + 16., 560., (float(i) + j) / 9.); if (z > eye.z - 60. || (covered && z < 33.)) continue;
    vec3 p = vec3(eye.xy + d.xy * (eye.z - z), z);
    c += beam * reaches(p, size) * (.35 + 1.1 * texture(cloud, p.xy / 1200. + vec2(time * .005, 0.) + z * .0004).b) * .030;
  }
  // Streaks out of the brightest lights.
  vec2 s = uv - heart; float a = atan(s.y, s.x) / 6.2832; vec3 g = vec3(0.);
  for (int i = 1; i < 11; i++) { float k = (float(i) - j * .7) * .030; g += texture(glow, uv - s * k).rgb * exp(-float(i) * .16); }
  float shafts = smoothstep(.34, .72, texture(cloud, vec2(a * 3., time * .010)).b) * .8 + smoothstep(.4, .7, texture(cloud, vec2(a * 9., .5 - time * .014)).b) * .5;
  c += min(g, vec3(6.)) * shafts * .0145;
  colour = vec4(c * thick, 1.);
}`
const DUST_VERT = /* glsl */ `
precision highp float;
${FIELD}
${THROUGH}
in vec3 position; in vec3 own; uniform mat4 viewMatrix; uniform mat4 projectionMatrix; uniform float time; uniform float scale; uniform vec2 size; uniform float thick;
out vec3 C; out float blur;
void main() {
  float t = time * (.5 + own.x); vec3 p = position;
  p += vec3(sin(t * .11 + own.y * 6.3) * 90. + sin(t * .37 + own.x * 9.) * 14., 0., cos(t * .09 + own.z * 6.3) * 70.);
  p.y = mod(p.y + 440. + t * (7. * own.z - 9.) + sin(t * .23 + own.y * 20.) * 16., 1300.) - 440.;
  // The fans draw it in and send it round.
  float r = length(p.xy); float k = exp(-r * r / 260000.) * smoothstep(420., 60., p.z) * smoothstep(20., 60., p.z), w = time * .16 * k * (own.y - .3) + k * sin(time * .2 + own.x * 6.) * .5; p.xy = mat2(cos(w), sin(w), -sin(w), cos(w)) * p.xy;
  vec2 e = smoothstep(half_, half_ * .6, abs(p.xy));
  vec3 l = (textureLod(far, at(p.xy * .9), 0.).rgb * .9 + textureLod(mid, at(p.xy), 0.).rgb * .25) * e.x * e.y * exp(-max(0., p.z) / 520.) + beam * reaches(p, size) * 1.4;
  vec4 v = viewMatrix * vec4(p, 1.); gl_Position = projectionMatrix * v;
  blur = clamp(abs(p.z - 60.) / 420., 0., 1.); float px = (1.1 + own.z * 1.5) * (1. + blur * 3.4) * scale / max(1., -v.z);
  gl_PointSize = clamp(px, 1.4, 26.); C = l * thick * (.55 + own.y) * mix(1.25, .16, blur) * min(1., px / 1.4);
}`
const DUST_FRAG = /* glsl */ `
precision highp float; in vec3 C; in float blur; out vec4 colour;
void main() { float r = length(gl_PointCoord - .5) * 2.; if (r > 1.) discard; colour = vec4(C * mix(exp(-r * r * 4.), smoothstep(1., .72, r) * .8, blur), 1.); }`

type U = Record<string, IUniform>
export class Air {
  target = new WebGLRenderTarget(2, 2, { type: HalfFloatType, depthBuffer: false })
  readonly haze: RawShaderMaterial
  readonly dust: Points<BufferGeometry, RawShaderMaterial>
  readonly back = new Matrix4()
  readonly heart = new Vector2(.5, .5)
  constructor(all: U, count: number) {
    const u: U = { ...all, back: { value: this.back }, glow: { value: null }, heart: { value: this.heart }, thick: { value: 1 }, scale: { value: 1 } }
    this.haze = new RawShaderMaterial({ glslVersion: GLSL3, vertexShader: FULL, fragmentShader: HAZE, uniforms: u, depthTest: false, depthWrite: false })
    const g = new BufferGeometry(), at = new Float32Array(count * 3), own = new Float32Array(count * 3)
    let s = 7; const r = () => { s = (s * 16807) % 2147483647; return s / 2147483647 }
    for (let i = 0; i < count; i++) { at.set([(r() - .5) * 2300, r() * 1300 - 440, -430 + r() ** 1.3 * 1350], i * 3); own.set([r(), r(), r()], i * 3) }
    g.setAttribute('position', new Float32BufferAttribute(at, 3)); g.setAttribute('own', new Float32BufferAttribute(own, 3))
    this.dust = new Points(g, new RawShaderMaterial({ glslVersion: GLSL3, vertexShader: DUST_VERT, fragmentShader: DUST_FRAG, uniforms: u, transparent: true, depthWrite: false, blending: AdditiveBlending }))
    this.dust.frustumCulled = false; this.dust.renderOrder = 6
  }
  resize(w: number, h: number) { this.target.setSize(Math.max(2, Math.round(w / 3)), Math.max(2, Math.round(h / 3))) }
  dispose() { this.target.dispose(); this.haze.dispose(); this.dust.geometry.dispose(); this.dust.material.dispose() }
}
