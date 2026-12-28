import { GLSL3, LinearFilter, LinearMipmapLinearFilter, Mesh, MirroredRepeatWrapping, PlaneGeometry, RawShaderMaterial, Texture, Vector2, Vector3, Vector4, type IUniform } from 'three'
import { Spring } from '@stage/room/rig'
import { FIELD } from '@stage/room/shaders'

/* The window beside the case. It is a real opening in the wall: you look past its edges, through its bars, at a
   picture that lies far behind them, so what is outside moves with you as it should. It rains there, or petals fall. */

export const WALL = -514, FOOT = -460
/** How high its middle is on the wall, and half its size. A wide page has a wider one, up to `most`; a narrow one a lower one, on the same sill. */
export const WINDOW = { y: 425, w: 390, h: 740, most: 780, low: 560 }
/** How far behind the glass the picture is: so much it moves as you do. */
const FAR = 400
/** How wide the picture outside is, as it is seen on the wall. */
const WIDE = 3150
export type Weather = 'petals' | 'rain' | 'embers' | 'snow'
/** What is outside: a picture (its address, or one that has been drawn), how bright the night there is, and what falls. */
export interface View { id: string; src: string | (() => HTMLCanvasElement); gain: number; falls?: Weather; flecks?: string;
  /** The place of the picture that is in the middle of the window, whether it is turned round, and how much larger it is than it need be. */ at?: [number, number]; flip?: boolean; large?: number;
  /** Which piece of it the pump's screen has: its left, its top, how wide and how high, as parts of the picture. */ pump?: [number, number, number, number] }

/** For every shader that has to know where the window is and what comes in by it. */
export const THROUGH = /* glsl */ `
uniform vec4 win; uniform vec3 slant; uniform vec3 beam;
const float WALL = ${WALL}.;
/** 1 where there is glass, 0 on a bar or beside the window; p from its middle. */
float glass(vec2 p, float s) {
  vec2 a = smoothstep(vec2(s), vec2(-s), abs(p) - win.zw + 22.);
  float bars = smoothstep(-s, s, abs(p.x) - 7.) * smoothstep(-s, s, abs(p.y - win.w * .44) - 7.);
  return a.x * a.y * bars;
}
/** What of the light outside reaches a place in the room: through the window, and not where the case stands before it. */
float reaches(vec3 p, vec2 size) {
  float dz = p.z - WALL; if (dz < 0.) return 0.;
  float open = glass(p.xy - slant.xy * dz - win.xy, 5. + dz * .035);
  vec2 q = abs(p.xy - slant.xy * (p.z + 20.)) - size * .5;
  float past = p.z < -20. ? 1. : smoothstep(-10., 14. + dz * .03, max(q.x, q.y));
  return open * past;
}`
const VERT = /* glsl */ `
in vec3 position; uniform mat4 modelMatrix; uniform mat4 viewMatrix; uniform mat4 projectionMatrix; uniform vec4 win; out vec3 P;
void main() { P = vec3(position.xy * win.zw * 2. + win.xy, ${WALL - 1}.); gl_Position = projectionMatrix * viewMatrix * modelMatrix * vec4(P, 1.); }`
const FRAG = /* glsl */ `
precision highp float;
${FIELD}
${THROUGH}
uniform vec3 eye; uniform vec3 ground; uniform sampler2D va; uniform sampler2D vb; uniform float vm; uniform vec2 vg; uniform vec4 ma; uniform vec4 mb; uniform sampler2D cloud;
uniform vec4 falls; uniform vec3 fleck; uniform float time; uniform vec2 sky; uniform vec3 outside;
in vec3 P; out vec4 colour;
const float DEEP = 78.;
vec3 lin(vec3 c) { return pow(c, vec3(2.2)); }
float soft(vec2 p) { return texture(cloud, p).b; }

vec3 seen(sampler2D t, vec2 q, vec4 m) { return lin(texture(t, vec2(q.x * m.z, q.y) * m.w + m.xy).rgb); }
/** The sky by the clock: x how light it is, y how far the day has gone. */
vec3 bySun(vec2 p) {
  float v = sky.x, low = smoothstep(.45, 1., abs(sky.y - .5) * 2.), h = clamp(p.y / win.w * .5 + .5, 0., 1.2);
  vec3 top = mix(vec3(.004, .006, .018), mix(vec3(.085, .20, .46), vec3(.085, .075, .20), low), v), foot = mix(vec3(.014, .016, .036), mix(vec3(.50, .66, .82), vec3(1.15, .40, .12), low), v);
  vec3 c = mix(foot, top, pow(h, mix(.62, .5, low)));
  vec2 s = p - vec2((sky.y - .5) * win.z * 1.5, win.w * (-.42 + 1.35 * sin(sky.y * 3.1416)));
  c += (mix(vec3(1., .92, .75), vec3(1.4, .46, .12), low) * (exp(-dot(s, s) / 90000.) * .55 + smoothstep(46., 40., length(s)) * 2.2)) * v;
  float cl = soft(vec2(p.x / 2600. + time * .0011, p.y / 760.)) * .62 + soft(vec2(p.x / 900. - time * .0016, p.y / 300.)) * .38;
  c = mix(c, foot * 1.25 + .06 * v, smoothstep(.46, .78, cl) * .55 * v);
  for (int i = 0; i < 4; i++) {
    float f = float(i), y = -win.w * (.34 + f * .15) + (soft(vec2(p.x / (2900. - f * 420.) + f * .31, f * .17 + .1)) - .45) * win.w * (.95 - f * .14);
    c = mix(c, mix(foot * .62, vec3(.012, .02, .03) + foot * .035, (f + .6) / 3.6), smoothstep(2.5, -2.5, p.y - y));
  }
  return c * .62;
}
/** A place among things that are strewn about: every row of them has a start of its own, so that nobody sees the rows. */
vec4 strewn(vec2 q, float cell, float seed, float share, out vec2 f) {
  float row = floor(q.x / cell); q.y += hash(vec2(row, seed)) * cell * 9.;
  vec2 id = vec2(row, floor(q.y / cell)); f = (fract(q / cell) - .5) * cell;
  vec4 r = vec4(hash(id + seed), hash(id.yx + seed * 3.1), hash(id * 1.7 + seed + 4.), hash(id.yx * 2.3 + seed));
  f -= (r.yz - .5) * cell * .5;
  return vec4(r.xyz, step(r.w, share));
}
/** A few petals, one sheet of them some way behind the glass: they sway down, turn over, and take the light on one side. */
vec4 petals(vec2 g, vec3 d, float far, float cell, float size, float seed) {
  float t = time, gust = sin(t * .19 + seed) * 46. + sin(t * .43 + seed * 2.) * 14.; vec2 f;
  vec4 r = strewn(g + d.xy * far + vec2(t * 15. + gust, t * (30. + size)), cell, seed, .44, f);
  if (r.w < .5) return vec4(0.);
  f.x -= sin(t * (.5 + r.x * .5) + r.y * 6.3) * cell * .10; size *= .75 + .5 * r.z;
  float a = r.y * 6.3 + sin(t * (.4 + r.x * .4) + r.z * 6.3) * .9 + t * (r.x - .5) * .7, turn = sin(t * (.5 + r.y * .7) + r.x * 6.3), thin = .22 + .78 * abs(turn);
  vec2 v = mat2(cos(a), -sin(a), sin(a), cos(a)) * f / size; v.x /= thin;
  // Slim where it grew, round at the other end, with the small notch of a cherry's.
  float up = clamp(v.y * .5 + .5, 0., 1.), half_w = .74 * sqrt(max(0., sin(3.1416 * pow(up, 1.45)))), e = max(abs(v.x) - half_w, max(-v.y - .97, v.y - 1. + .24 * exp(-v.x * v.x * 30.)));
  float soft_ = max(fwidth(g.x) * 1.2 / size / thin, .10), k = smoothstep(soft_, -soft_, e);
  return vec4(fleck * (.30 + .34 * up) * (turn > 0. ? 1. : .62) * (.7 + .5 * r.z), k * .92);
}
/** Snow, or sparks on their way up: small, and never many. */
vec3 flecks(vec2 g, vec3 d, float far, float cell, float seed, bool spark) {
  float t = time; vec2 f;
  vec4 r = strewn(g + d.xy * far + (spark ? vec2(sin(t * .3 + seed) * 24., -t * 38.) : vec2(t * 9. + sin(t * .23 + seed) * 30., t * 24.)), cell, seed, spark ? .5 : .62, f);
  if (r.w < .5) return vec3(0.);
  f.x -= sin(t * (.6 + r.x) + r.y * 6.3) * cell * .10;
  float size = spark ? 2.2 + r.y * 2.6 : 3. + r.y * 3.4, k = exp(-dot(f, f) / size / size);
  return fleck * k * (spark ? .9 + .7 * sin(t * (2. + r.x * 3.) + r.z * 40.) : .55 + .3 * r.z);
}
/** Drops on the glass: how each bends what is behind it. */
vec3 wet(vec2 g) {
  vec3 n = vec3(0.);
  for (int i = 0; i < 2; i++) {
    float c = i == 0 ? 62. : 31.; vec2 id = floor(g / c + float(i) * 9.7), f = (fract(g / c + float(i) * 9.7) - .5) * c;
    float r = hash(id), life = fract(time * (.03 + .05 * hash(id + 5.)) + r); f -= (vec2(hash(id + 1.), hash(id + 2.)) - .5) * c * .5;
    float R = c * (.08 + .13 * r) * smoothstep(0., .2, life) * smoothstep(1., .8, life), l = length(f * vec2(1., .86)) / max(R, .01);
    if (l < 1. && r > .5) n += vec3(f / max(R, .01), 1.) * smoothstep(1., .7, l);
  }
  // Now and then one runs down and leaves a trail.
  float w = 78., col = floor(g.x / w), h = hash(vec2(col, 3.)), y = g.y / 560. + time * (.035 + .10 * h) + h * 7., id = floor(y), fy = fract(y);
  float x = (fract(g.x / w) - .5) * w - (hash(vec2(col, id)) - .5) * w * .6 - sin(fy * 11. + id) * 5.;
  float head = length(vec2(x, (fy - .1) * 560.)) / (4. + 3. * h), lone = step(.72, hash(vec2(col * 1.3, 8.)));
  if (head < 1. && lone > .5) n += vec3(x / 7., (fy - .1) * 70., 1.) * smoothstep(1., .7, head);
  float trail = smoothstep(3.4, 1.4, abs(x)) * step(.1, fy) * smoothstep(.85, .1, fy); n += vec3(x / 6., 0., .35) * trail * lone;
  return n;
}
void main() {
  vec3 d = P - eye; d /= -d.z;
  vec2 lo = win.xy - win.zw, hi = win.xy + win.zw, G = P.xy + d.xy * DEEP;
  // Past the edge of the opening: the wall is as thick as a hand, and takes the light of both sides.
  vec2 past = max(lo - G, G - hi); float px = max(fwidth(P.x), fwidth(P.y)), rim = smoothstep(-.2 * px, 1.1 * px, max(past.x, past.y));
  if (rim > .999) {
    vec2 s = vec2(d.x < 0. ? lo.x - P.x : hi.x - P.x, d.y < 0. ? lo.y - P.y : hi.y - P.y) / (d.xy + sign(d.xy) * 1e-5); float k = min(s.x, s.y); vec2 H = P.xy + d.xy * k; float in_ = clamp(k / DEEP, 0., 1.);
    bool sill = s.y <= s.x && d.y < 0., head = s.y <= s.x && d.y >= 0.;
    colour = vec4(farOf(H * .55) * (sill ? .62 : head ? .16 : .30) * (1. - .55 * in_) + ground * .10 + outside * (.10 + .55 * in_ * in_) * (head ? .5 : 1.), 1.); return;
  }
  vec2 p = G - win.xy; vec3 room = farOf(G * .55);
  float g = glass(p, max(.8, fwidth(P.x) * .75));
  vec3 c = vec3(0.);
  if (g > .001) {
    vec3 n = falls.y > .01 ? wet(G) * falls.y : vec3(0.);
    // It slides past as you move, but never so far that you would see where it ends.
    // The picture stands where it does behind a low window too.
    vec2 mid_ = (vec2(win.x, ${WINDOW.y}.) - eye.xy) / (eye.z - WALL), q = G - vec2(win.x, ${WINDOW.y}.) + (d.xy - mid_ + vec2(.30 * tanh(mid_.x * 1.83), 0.)) * ${FAR}., wh = vec2(${WIDE}., ${WIDE}. / 1.7778), uv = q / wh - n.xy * n.z * .05;
    vec3 far_ = mix(seen(va, uv, ma) * vg.x, seen(vb, uv, mb) * vg.y, vm);
    // Nothing out there stands quite still: the lights of it swell and sink.
    float m = max(far_.r, max(far_.g, far_.b)), alive = soft(q / 1300. + vec2(time * .010, time * .006)) - .5;
    far_ *= 1. + alive * 1.1 * smoothstep(.03, .3, m);
    if (sky.x > .002) far_ = mix(far_, bySun(p + d.xy * 220.), smoothstep(0., .22, sky.x));
    c = far_;
    if (falls.y > .01) { for (int i = 0; i < 2; i++) { float s = i == 0 ? 7. : 13.; vec2 r = vec2((G.x + G.y * .10) / s, 0.); float col = floor(r.x), h = hash(vec2(col, 2.)); r.y = G.y / (260. + 200. * h) + time * (2.6 + h * 1.2) + h * 9.; float k = hash(vec2(col, floor(r.y))); c += vec3(.017, .021, .030) * falls.y * step(.80, k) * smoothstep(.5, .1, abs(fract(r.x) - .5)) * smoothstep(0., .05, fract(r.y)) * smoothstep(.45, .1, fract(r.y)); } }
    if (falls.x + falls.z + falls.w > .01) {
      if (falls.x > .01) for (int i = 0; i < 3; i++) { float f = float(i); vec4 s = petals(G, d, 560. - f * 240., 270. + f * 110., 8. + f * 5.5, 3. + f * 17.3); c = mix(c, s.rgb, s.a * falls.x); }
      if (falls.z > .01) for (int i = 0; i < 2; i++) c += flecks(G, d, 420. - float(i) * 300., 190. + float(i) * 90., 5. + float(i) * 11.7, true) * falls.z;
      if (falls.w > .01) for (int i = 0; i < 3; i++) c += flecks(G, d, 560. - float(i) * 230., 120. + float(i) * 50., 9. + float(i) * 13.1, false) * falls.w;
    }
    // The glass has the room in it, faintly.
    c += room * .035 + n.z * room * .12 * max(0., n.y + .3);
  }
  // Black steel, with an edge that takes the light of the case.
  // The case stands on the right of it.
  float side = p.x / 7.; vec3 steel = room * (.10 + .16 * (abs(side) < 1.2 ? max(0., side) : 0.)) + ground * .06 + outside * .05;
  colour = vec4(mix(mix(steel, c, g), room * .22 + ground * .10 + outside * .12, rim), 1.);
}`

type U = Record<string, IUniform>
const hex = (h: string) => new Vector3(...[0, 2, 4].map((i) => (parseInt(h.replace('#', '').slice(i, i + 2), 16) / 255) ** 2.2) as [number, number, number])
const KINDS: Weather[] = ['petals', 'rain', 'embers', 'snow']

export class Window {
  readonly uniforms: U
  private pane = new PlaneGeometry(1, 1)
  private material: RawShaderMaterial
  private views = new Map<string, Promise<{ tex: Texture; mean: Vector3 }>>()
  private shown = ''
  private mixing = 1
  private want = { falls: new Vector4(), fleck: new Vector3(1, .6, .7), mean: new Vector3() }
  /** The colour that comes from outside, on the whole. */
  readonly outside = new Vector3()
  /** Where its middle is on the wall, and half its width. */
  readonly x = new Spring(-1000, -1000, 60, 16); w = WINDOW.w; h = WINDOW.h
  private middle: [number, number][] = [[.5, 1], [.5, 1]]
  changed = () => {}

  constructor(shared: U, light: U) {
    const none = new Texture()
    this.uniforms = { ...shared, ...light, va: { value: none }, vb: { value: none }, vm: { value: 1 }, vg: { value: new Vector2(0, 0) }, ma: { value: new Vector4(.5, .5, 1, 1) }, mb: { value: new Vector4(.5, .5, 1, 1) }, falls: { value: new Vector4() }, fleck: { value: new Vector3(1, .6, .7) }, sky: { value: new Vector2(0, .5) }, outside: { value: this.outside } }
    this.material = new RawShaderMaterial({ glslVersion: GLSL3, vertexShader: VERT, fragmentShader: FRAG, uniforms: this.uniforms })
  }
  mesh() { const m = new Mesh(this.pane, this.material); m.frustumCulled = false; return m }
  private load(v: View) {
    let p = this.views.get(v.id)
    if (!p) {
      p = (async () => {
        let i: HTMLCanvasElement | HTMLImageElement
        if (typeof v.src === 'string') { i = new Image(); i.src = v.src; await i.decode() } else i = v.src()
        const tex = new Texture(i); tex.wrapS = MirroredRepeatWrapping; tex.wrapT = MirroredRepeatWrapping; tex.generateMipmaps = true; tex.minFilter = LinearMipmapLinearFilter; tex.magFilter = LinearFilter; tex.anisotropy = 4; tex.needsUpdate = true
        const c = document.createElement('canvas'); c.width = 16; c.height = 9; const g = c.getContext('2d', { willReadFrequently: true })!; g.drawImage(i, 0, 0, 16, 9)
        const d = g.getImageData(0, 0, 16, 9).data, mean = new Vector3()
        for (let k = 0; k < d.length; k += 4) mean.add(new Vector3((d[k] / 255) ** 2.2, (d[k + 1] / 255) ** 2.2, (d[k + 2] / 255) ** 2.2))
        return { tex, mean: mean.multiplyScalar(4 / d.length) }
      })()
      this.views.set(v.id, p); p.catch(() => this.views.delete(v.id))
    }
    return p
  }
  /** Where its middle has to be for the case to stand clear of it, from an eye that turns round the case so far, and a little to both sides of that. */
  beside(p: { yaw: number; pitch: number; near?: number; px?: number; aside?: number }, case_: { w: number }) {
    const far = 1650 * (p.near ?? 1), ax = p.px ?? 0; let edge = Infinity
    for (const yaw of [p.yaw - .09, p.yaw + .09]) for (const z of [-40, 45]) { const ex = ax + far * Math.sin(yaw) * Math.cos(p.pitch), ez = far * Math.cos(yaw) * Math.cos(p.pitch), t = (WALL - ez) / (z - ez); edge = Math.min(edge, ex + (-case_.w / 2 - ex) * t) }
    return edge - 34 - (p.aside ?? 0) - this.w
  }
  /** What of the picture is seen from an eye at a place on the wall (as the shader has it): from its middle, in the picture's own measure. */
  seen(eye: Vector3, on: { x: number; y: number }) {
    const far = eye.z - WALL, dx = (on.x - eye.x) / far, dy = (on.y - eye.y) / far, mx = (this.x.x - eye.x) / far, my = (WINDOW.y - eye.y) / far
    return { x: (on.x + dx * 78 - this.x.x + (dx - mx + .30 * Math.tanh(mx * 1.83)) * FAR) / WIDE, y: (on.y + dy * 78 - WINDOW.y + (dy - my) * FAR) / (WIDE / 1.7778) }
  }
  private piece: [number, number, number, number] = [.3, .3, .42, .35]
  /** What the pump shows of the picture: from the picture's middle in the window, in its own measure. */
  pumpHas() { const m = this.uniforms.mb.value as Vector4, [x, y, w, h] = this.piece; return [((x + w / 2 - m.x) * m.z) / m.w, (1 - (y + h / 2) - m.y) / m.w, w / 1.06 / m.w, h / 1.06 / m.w] }
  /** Fetched before it is needed. */
  soon(v: View | undefined) { if (v) void this.load(v).catch(() => {}) }
  async show(v: View | undefined) {
    if (!v || v.id === this.shown) return
    this.shown = v.id
    const got = await this.load(v).catch(() => null)
    if (!got || this.shown !== v.id) return
    const u = this.uniforms
    u.va.value = u.vb.value; (u.vg.value as Vector2).set((u.vg.value as Vector2).y, v.gain); u.vb.value = got.tex; (u.ma.value as Vector4).copy(u.mb.value as Vector4); (u.mb.value as Vector4).set(...(v.at ?? [.5, .5]), v.flip ? -1 : 1, 1 / (v.large ?? 1)); this.middle = [this.middle[1], [(v.at ?? [.5])[0], v.large ?? 1]]; u.vm.value = this.mixing = 0
    this.piece = v.pump ?? [.3, .3, .42, .35]
    this.want.falls.set(...KINDS.map((k) => (k === v.falls ? 1 : 0)) as [number, number, number, number]); if (v.flecks) this.want.fleck.copy(hex(v.flecks))
    this.want.mean.copy(got.mean).multiplyScalar(v.gain); this.changed()
  }
  /** False once the view stands. */
  step(dt: number, still: boolean) {
    const u = this.uniforms, k = still ? 1 : 1 - Math.exp(-dt * 3.4)
    this.mixing = still ? 1 : Math.min(1, this.mixing + dt / 1.1); u.vm.value = this.mixing * this.mixing * (3 - 2 * this.mixing)
    ;(u.falls.value as Vector4).lerp(this.want.falls, k); (u.fleck.value as Vector3).lerp(this.want.fleck, k); this.outside.lerp(this.want.mean, k)
    if (still) this.x.jump(); else this.x.step(dt)
    // A wide window sees more of the picture, but never past its end.
    for (const [i, m] of [u.ma.value as Vector4, u.mb.value as Vector4].entries()) { const [at, large] = this.middle[i], half = Math.min(.5, (this.w * 1.3 + 90) / WIDE / large); m.x = Math.max(half, Math.min(1 - half, at)) }
    return this.mixing < 1 || !this.x.still
  }
  dispose() { this.pane.dispose(); this.material.dispose(); for (const v of this.views.values()) void v.then((x) => x.tex.dispose()).catch(() => {}) }
}
