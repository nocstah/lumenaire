import { AdditiveBlending, CanvasTexture, CustomBlending, GLSL3, LinearFilter, LinearMipmapLinearFilter, Mesh, OneFactor, OneMinusSrcAlphaFactor, PlaneGeometry, RawShaderMaterial, RepeatWrapping, Vector2, Vector3, Vector4, type IUniform, type Texture } from 'three'
import type { Leds } from '@stage/leds'
import type { CasePlan } from '@stage/plan'
import { CaseScene } from '@stage/room/scene'
import { screenDepth } from '@stage/room/model'
import { FIELD, LAST_FRAG } from '@stage/room/shaders'
import { Air } from './air'
import { Apart } from './apart'
import { Things } from './things'
import { FOOT, THROUGH, WALL, Window, WINDOW } from './window'
import type { Words } from './words'

/* The app's room, for a page: a plastered back wall that the case shines on, words painted on it, a window with
   the world of the theme outside, and air that you can see the light in. */

const VERT = /* glsl */ `
in vec3 position; uniform mat4 modelMatrix; uniform mat4 viewMatrix; uniform mat4 projectionMatrix; uniform vec3 place; uniform vec2 wh;
out vec2 uv; out vec3 P;
void main() { uv = position.xy + .5; P = vec3(position.xy * wh, 0.) + place; gl_Position = projectionMatrix * viewMatrix * modelMatrix * vec4(P, 1.); }`
/** What reaches a place on the wall, and how the plaster there leans. */
const WALL_LIGHT = /* glsl */ `
uniform sampler2D cloud; uniform vec4 win; uniform vec3 outside;
vec2 leans(vec2 p) { return (texture(cloud, p / 900.).rg - .5) * 1.3 + (texture(cloud, p / 233. + .37).rg - .5) * .7; }
vec3 thrown(vec2 p, vec2 n) {
  vec3 c = farOf(p * .68) * .62 + farOf(p * .44) * .46 + farOf(p * .25) * .26;
  return c * (1. + dot(n, normalize(-p + vec2(0., 60.))) * .95);
}
/** The wall beside the window has a little of what is outside. */
vec3 beside(vec2 p) { vec2 q = max(abs(p - win.xy) - win.zw, 0.); return outside * exp(-length(q) / 150.) * .10; }`
const WASH_FRAG = /* glsl */ `
precision highp float;
${FIELD}
${WALL_LIGHT}
uniform float gain; in vec2 uv; in vec3 P; out vec4 colour;
void main() {
  vec2 n = leans(P.xy);
  // Near the floor the wall goes into the dark, as the app's has it.
  float up = smoothstep(-470., -60., P.y);
  colour = vec4(thrown(P.xy, n) * gain * (.4 + .6 * up) + beside(P.xy), 1.);
}`
/** Matt white paint: it has no light of its own, only a trace that keeps it readable while the case is lit. */
const PAINT_FRAG = /* glsl */ `
precision highp float;
${FIELD}
${WALL_LIGHT}
uniform sampler2D words; uniform vec3 ground; uniform float on; uniform float lit;
in vec2 uv; in vec3 P; out vec4 colour;
void main() {
  float a = texture(words, uv).r; if (a < .004) discard;
  vec2 n = leans(P.xy);
  vec3 l = thrown(P.xy, n) * 3.1;
  // Coloured light on white paint still reads as white paint: part of it is scattered to no colour.
  float m = max(l.r, max(l.g, l.b)); l = mix(l, vec3(m), .36); l *= (1. - exp(-m * 3.2)) / max(m, 1e-4) * 1.12;
  vec3 c = l + vec3(.150, .147, .160) * lit * (1. - min(1., m * 2.2)) + ground * .30 + beside(P.xy) * 2.;
  colour = vec4(c * a * on, a * on);
}`

/** Light of the room by itself, linear: at night hardly any, at noon what comes in by one window. */
const NIGHT = [new Vector3(.0125, .0125, .017), new Vector3(.62, .62, .72)], NOON = [new Vector3(.46, .52, .63), new Vector3(1, 1, 1)]
const SUN = { high: new Vector3(.62, .58, .50), low: new Vector3(.86, .30, .10) }

/** What comes in by the window falls on the floor, with the bars in it and the case before it. */
const FLOOR_VERT = /* glsl */ `
in vec3 position; uniform mat4 viewMatrix; uniform mat4 projectionMatrix; out vec3 P;
void main() { P = vec3(position.x * 4200., ${FOOT + 1}., ${WALL}. + (position.y + .5) * 2400.); gl_Position = projectionMatrix * viewMatrix * vec4(P, 1.); }`
const FLOOR_FRAG = /* glsl */ `
precision highp float;
${FIELD}
${THROUGH}
uniform vec2 size; uniform sampler2D cloud; in vec3 P; out vec4 colour;
void main() { colour = vec4(beam * reaches(P, size) * (.7 + .5 * texture(cloud, P.xz / 500.).b) * .85 * exp(-max(0., P.z) / 1100.), 1.); }`

/** Trowelled plaster: which way each place of the wall leans, and in blue the clouds of it, for the haze. It repeats, and nobody sees where. */
function plaster() {
  const n = 256, h = new Float32Array(n * n), hash = (x: number, y: number, s: number) => { let v = Math.imul(x, 374761393) ^ Math.imul(y, 668265263) ^ Math.imul(s, 1274126177); v = Math.imul(v ^ (v >>> 13), 1274126177); return ((v ^ (v >>> 16)) >>> 0) / 4294967296 }
  for (const [cells, tall, long] of [[5, 1, 1], [11, .6, 2], [27, .32, 2], [61, .13, 1]]) {
    const w = cells * long
    for (let y = 0; y < n; y++) for (let x = 0; x < n; x++) {
      const u = (x / n) * cells, v = (y / n) * w, i = Math.floor(u), j = Math.floor(v), f = u - i, g = v - j, a = f * f * (3 - 2 * f), b = g * g * (3 - 2 * g), q = (p: number, r: number) => hash(p % cells, r % w, cells)
      h[y * n + x] += tall * (q(i, j) * (1 - a) * (1 - b) + q(i + 1, j) * a * (1 - b) + q(i, j + 1) * (1 - a) * b + q(i + 1, j + 1) * a * b)
    }
  }
  const c = document.createElement('canvas'); c.width = c.height = n
  const g = c.getContext('2d')!, d = g.createImageData(n, n), at = (x: number, y: number) => h[((y + n) % n) * n + ((x + n) % n)]
  for (let y = 0; y < n; y++) for (let x = 0; x < n; x++) { const i = (y * n + x) * 4; d.data[i] = 128 + (at(x + 1, y) - at(x - 1, y)) * 520; d.data[i + 1] = 128 + (at(x, y - 1) - at(x, y + 1)) * 520; d.data[i + 2] = Math.max(0, Math.min(255, (at(x, y) / 2.05) * 255)); d.data[i + 3] = 255 }
  g.putImageData(d, 0, 0)
  const t = new CanvasTexture(c); t.wrapS = t.wrapT = RepeatWrapping; t.generateMipmaps = true; t.minFilter = LinearMipmapLinearFilter; t.magFilter = LinearFilter
  return t
}

export class SiteScene extends CaseScene {
  private painted = new Map<Words, { mesh: Mesh; wh: Vector2; place: Vector3; on: { value: number } }>()
  private pane = this.keep(new PlaneGeometry(1, 1))
  private ray = new Vector3()
  /** How much of the page is the picture outside, and which piece of it. */
  readonly into = { value: 0 }; /** How much of its light is that of a screen, still. */ readonly glare = { value: 0 }
  private dusk = { value: 0 }; private side = { value: 1 }
  private pane4 = new Vector4(0, 0, 1, 1)
  private wall = { lit: { value: 0 } }
  readonly window: Window
  readonly air: Air
  readonly apart: Apart
  readonly things: Things
  private light: Record<string, IUniform>
  private sun = new Vector3(); private v = 0

  constructor(canvas: HTMLCanvasElement, plan: CasePlan, leds: Leds, lost: () => void, small: boolean) {
    super(canvas, plan, leds, lost)
    // Known to everything in the room: where the window is, and how the light falls in by it.
    this.light = { cloud: { value: this.keep(plaster()) as Texture }, time: { value: 0 }, win: { value: new Vector4(-1000, WINDOW.y, WINDOW.w, WINDOW.h) }, slant: { value: new Vector3(.32, -.5, 1) }, beam: { value: new Vector3() } }
    const w = (this.window = this.keep(new Window(this.shared, this.light))), all = { ...this.shared, ...this.light, outside: { value: w.outside } }
    this.wall = Object.assign(this.wall, all)
    w.changed = () => { this.dirty = true }
    this.world.add(w.mesh()); this.mirrored.add(w.mesh())
    const wash = new Mesh(this.pane, this.keep(new RawShaderMaterial({ glslVersion: GLSL3, vertexShader: VERT, fragmentShader: WASH_FRAG, transparent: true, depthWrite: false, blending: AdditiveBlending,
      uniforms: { ...all, gain: { value: .34 }, wh: { value: new Vector2(5200, 3600) }, place: { value: new Vector3(0, FOOT + 1800, WALL - 3) } } })))
    const patch = new Mesh(this.pane, this.keep(new RawShaderMaterial({ glslVersion: GLSL3, vertexShader: FLOOR_VERT, fragmentShader: FLOOR_FRAG, transparent: true, depthWrite: false, blending: AdditiveBlending, uniforms: all })))
    wash.frustumCulled = patch.frustumCulled = false; this.world.add(wash, patch)
    const things = (this.things = this.keep(new Things(this.wall))); this.world.add(...things.meshes()); this.mirrored.add(...things.meshes(true))
    // When the case fills the page, the side with the words goes dark, and the words stand before it.
    const dusk = new Mesh(this.pane, this.keep(new RawShaderMaterial({ glslVersion: GLSL3, vertexShader: 'in vec3 position; out vec2 at; void main() { at = position.xy * 2.; gl_Position = vec4(at, 0., 1.); }', fragmentShader: `precision highp float; uniform float much; uniform float side; in vec2 at; out vec4 colour;
void main() { colour = vec4(0., 0., 0., much * smoothstep(-.36, .05, at.x * side)); }`, transparent: true, depthTest: false, depthWrite: false, uniforms: { much: this.dusk, side: this.side } })))
    dusk.frustumCulled = false; dusk.renderOrder = 6; this.world.add(dusk)
    this.air = this.keep(new Air(all, small ? 60 : 120)); this.world.add(this.air.dust)
    const hook = '  // Quiet behind the words'
    if (!LAST_FRAG.includes(hook)) throw new Error('The last pass has changed')
    this.last.fragmentShader = LAST_FRAG.replace('uniform sampler2D glow;', `uniform sampler2D glow; uniform sampler2D air; uniform vec2 airBy;
uniform sampler2D vb; uniform vec4 mb; uniform vec2 vg; uniform float into; uniform float glare; uniform vec4 pane;`)
      .replace(hook, `  c += (texture(air, uv + airBy * vec2(.75, .25)).rgb + texture(air, uv + airBy * vec2(-.25, .75)).rgb + texture(air, uv + airBy * vec2(-.75, -.25)).rgb + texture(air, uv + airBy * vec2(.25, -.75)).rgb) * .25;
  // Through a screen and out of the window: for a moment there is only the picture.
  if (into > .001) { vec2 q = pane.xy + (uv - .5) * pane.zw; vec3 v = pow(texture(vb, vec2(q.x * mb.z, q.y) * mb.w + mb.xy).rgb, vec3(2.2)) * mix(vg.y, 1.25, glare); c = mix(c, v, into); }
${hook}`)
    Object.assign(this.last.uniforms, { air: { value: this.air.target.texture }, airBy: { value: new Vector2() }, vb: w.uniforms.vb, mb: w.uniforms.mb, vg: w.uniforms.vg, into: this.into, glare: this.glare, pane: { value: this.pane4 } }); this.last.needsUpdate = true
    this.apart = new Apart(plan, this.group)
    this.day(0, 0)
  }
  /** `v`: how light it is outside; `along`: where the day is, 0 at sunrise and 1 at sunset. */
  day(v: number, along: number) {
    const s = this.shared, low = Math.min(1, Math.abs(along - .5) * 2.1)
    this.v = v
    ;(s.ground.value as Vector3).lerpVectors(NIGHT[0], NOON[0], v ** 1.6); (s.edge.value as Vector3).lerpVectors(NIGHT[1], NOON[1], v)
    ;(this.window.uniforms.sky.value as Vector2).set(v, along)
    this.sun.lerpVectors(SUN.high, SUN.low, low ** 2).multiplyScalar(Math.min(1, v * 1.5))
    // By night the moon stands still; by day the light goes round the room, and reaches further in the lower the sun is.
    const day = Math.min(1, v * 3); (this.light.slant.value as Vector3).set(.32 + (((.5 - along) * 1.5) - .32) * day, -.5 + (-(1.05 - low * .68) + .5) * day, 1)
    this.dirty = true
  }
  hush(much: number, right: boolean) { this.dusk.value = much; this.side.value = right ? 1 : -1 }
  private put(from: number[], to: number[], t: number) { const m = (i: number) => from[i] + (to[i] - from[i]) * t, z = (i: number) => from[i] * (to[i] / from[i]) ** t; this.pane4.set(m(0), m(1), z(2), z(3)) }
  private pump = [0, 0, .4, .4]
  /** The picture lies over the page just as the pump's screen shows it: its piece of what is outside. */
  enter() {
    this.aim()
    const c = this.camera, q = this.plan.screens.find((x) => x.role === 'screen.pump')!, z = screenDepth(this.plan, q.role), of = (x: number, y: number) => { const v = this.ray.set(x - this.plan.w / 2, this.plan.h / 2 - y, z).project(c); return [(v.x + 1) / 2, (v.y + 1) / 2] }
    const [l, b] = of(q.x, q.y + q.h), [r, t] = of(q.x + q.w, q.y), [x, y, w, h] = this.window.pumpHas()
    // Where the middle of the page is on the screen, and how much of the screen it shows.
    const kx = w / (r - l), ky = h / (t - b)
    this.pump = [x + (.5 - (l + r) / 2) * kx, y + (.5 - (t + b) / 2) * ky, kx, ky]; this.put(this.pump, this.pump, 0)
  }
  /** From that piece to what the eye sees from here through a window without a wall. */
  look(wide: number) {
    this.aim()
    const f = this.frame!, w = this.window, e = this.camera.position, a = w.seen(e, this.onWall(0, f.h)), b = w.seen(e, this.onWall(f.w, 0))
    // Never more than there is of the picture, wherever the eye is on its way.
    const m = w.uniforms.mb.value as Vector4, k = Math.min(1, .96 / m.w / Math.max(b.x - a.x, b.y - a.y)), W = (b.x - a.x) * k, H = (b.y - a.y) * k, keep = (v: number, half: number, at: number, turn: number) => ((Math.max(half * m.w, Math.min(1 - half * m.w, v * turn * m.w + at)) - at) * turn) / m.w
    this.put(this.pump, [keep((a.x + b.x) / 2, W / 2, m.x, m.z), keep((a.y + b.y) / 2, H / 2, m.y, 1), W, H], wide)
  }
  /** Moves the room behind the case, and lets the view outside go on. */
  room(dt: number, still: boolean) {
    const busy = this.window.step(dt, still), w = this.light.win.value as Vector4, b = this.light.beam.value as Vector3
    w.x = this.window.x.x; w.z = this.window.w; w.w = this.window.h; w.y = WINDOW.y - WINDOW.h + w.w; this.things.by(w.x, w.z)
    // Its light keeps the colour of what is out there, and hardly any of its strength.
    const o = this.window.outside, m = Math.max(o.x, o.y, o.z, 1e-4)
    b.copy(o).multiplyScalar((.10 / m) * Math.min(1, m * 9) * (1 - Math.min(1, this.v * 3))).add(this.sun)
    if (busy) this.dirty = true
    return busy
  }
  /** How near the eye is, as part of where it usually stands. */
  set near(v: number) { this.far = 1650 * v }
  /** How much of the lights is on, 0 to 1. */
  lit(v: number) { this.wall.lit.value = v }
  hang(w: Words, t: Texture) {
    this.unhang(w)
    const wh = new Vector2(1, 1), place = new Vector3(0, 0, WALL), on = { value: 1 }
    const m = new RawShaderMaterial({ glslVersion: GLSL3, vertexShader: VERT, fragmentShader: PAINT_FRAG, transparent: true, depthWrite: false, blending: CustomBlending, blendSrc: OneFactor, blendDst: OneMinusSrcAlphaFactor,
      uniforms: { ...this.shared, ...this.wall, words: { value: t }, wh: { value: wh }, place: { value: place }, on } })
    const mesh = new Mesh(this.pane, m)
    mesh.frustumCulled = false; mesh.visible = false; mesh.renderOrder = 7
    this.world.add(mesh); this.painted.set(w, { mesh, wh, place, on })
  }
  unhang(w: Words) { const p = this.painted.get(w); if (p) { this.world.remove(p.mesh); (p.mesh.material as RawShaderMaterial).dispose(); this.painted.delete(w) } }
  /** The point of the wall that is seen at a point of the page. */
  private onWall(x: number, y: number) {
    const f = this.frame!, c = this.camera, d = this.ray.set((x / f.w) * 2 - 1, 1 - (y / f.h) * 2, .5).unproject(c).sub(c.position), t = (WALL - c.position.z) / d.z
    return { x: c.position.x + d.x * t, y: c.position.y + d.y * t }
  }
  // The words stand on the wall where the page has them, however the room is turned.
  protected aim() {
    super.aim()
    const f = this.frame!
    for (const [w, p] of this.painted) {
      w.find()
      const seen = w.top < f.h && w.top + w.h > 0 && w.h > 0
      p.mesh.visible = seen; (p.mesh.material as RawShaderMaterial).depthTest = this.dusk.value < .02
      if (!seen) continue
      const a = this.onWall(w.left, w.top + w.h / 2), b = this.onWall(w.left + w.w, w.top + w.h / 2)
      p.wh.set(b.x - a.x, ((b.x - a.x) * w.h) / w.w); p.place.set((a.x + b.x) / 2, (a.y + b.y) / 2, WALL)
      // Up at the edge of the window the wall is out of the light.
      p.on.value = Math.min(1, Math.max(0, (w.top + w.h * .55) / (f.h * .10))) * w.said
    }
  }
  resize(f: Parameters<CaseScene['resize']>[0]) {
    super.resize(f); this.last.uniforms.words.value.set(1, 1, 0, 0)
    const w = this.view!.width, h = this.view!.height, a = this.air; a.resize(w, h); (this.last.uniforms.airBy.value as Vector2).set(3 / w, 3 / h)
  }
  protected also(t: number) {
    const a = this.air, c = this.camera, u = a.haze.uniforms
    a.back.multiplyMatrices(c.matrixWorld, c.projectionMatrixInverse)
    const at = this.ray.set(0, 0, 0).project(c); a.heart.set(at.x / 2 + .5, at.y / 2 + .5)
    u.glow.value = this.down[1].texture; void t
    this.pass(a.haze, a.target)
  }
  draw(t: number, dt: number, turn: boolean) {
    this.light.time.value = t % 3600
    this.air.dust.material.uniforms.scale.value = this.view!.height * 1.9 * (this.frame!.box.h / this.frame!.h)
    super.draw(t, dt, turn)
  }
}
