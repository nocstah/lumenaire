import {
  AdditiveBlending, BoxGeometry, CanvasTexture, DoubleSide, DynamicDrawUsage, GLSL3, Group, HalfFloatType, InstancedBufferAttribute, InstancedBufferGeometry, InstancedMesh, LinearFilter, LinearMipmapLinearFilter,
  Matrix4, Mesh, NoBlending, OrthographicCamera, PerspectiveCamera, PlaneGeometry, RawShaderMaterial, Scene, Vector2, Vector3, Vector4, WebGLRenderer, WebGLRenderTarget, BufferGeometry, Float32BufferAttribute, type IUniform,
} from 'three'
import type { Leds } from '../leds'
import type { Tones } from '../paint'
import type { CasePlan, Line } from '../plan'
import { body, depth, plate, rotor, screenDepth, shadows, Z } from './model'
import { Rig } from './rig'
import { Feed } from './screens'
import * as Glsl from './shaders'

type U = Record<string, IUniform>
const linear = (v: number) => (v / 255) ** 2.2
const EYE = 1650, MARGIN = 460, LEVELS = 6
export interface Frame { w: number; h: number; ratio: number; box: { x: number; y: number; w: number; h: number }; head: number; foot: number }
const UP = new Vector3(0, 1, 0)

/** The case as a thing in a dark room, lit by nothing but its own lights. */
export class CaseScene {
  readonly rig: Rig
  readonly feeds = new Map<string, Feed>()
  /** Turns a minute of each fan, in the plan's order; what is not known turns slowly. */
  rpm: (number | null)[] = []
  private gl: WebGLRenderer
  private field = new Scene(); protected world = new Scene(); protected group = new Group(); /** What the floor mirrors: it stands upside down below it. */ protected mirrored = new Group(); private quad = new Scene()
  protected camera = new PerspectiveCamera(); private flat: OrthographicCamera; private none = new OrthographicCamera(-1, 1, 1, -1, 0, 1)
  private full: Mesh<BufferGeometry, RawShaderMaterial>
  /** What every surface needs to look up its light: for a surface that is added to the room (the website does). */
  protected shared: U
  private seed: WebGLRenderTarget; private pools: [WebGLRenderTarget, WebGLRenderTarget][] = []
  protected view: WebGLRenderTarget | null = null; private mirror: WebGLRenderTarget; protected down: WebGLRenderTarget[] = []
  private blur: RawShaderMaterial; private shrink: RawShaderMaterial; private grow: RawShaderMaterial; protected last: RawShaderMaterial
  private tints: InstancedBufferAttribute; private tails: InstancedBufferAttribute; private lamps: Float32Array;
  /** Each piece of a bar: its LED, the one before and after it, and which stretch of the LED it is. */
  private runs: [number, number, number, number, number][] = []; private rotors: { mesh: InstancedMesh; fans: number[] }[] = []; private angle: number[]
  private lcds: { feed: Feed; uniforms: U }[] = []
  protected frame: Frame | null = null
  /** How far the eye is from what it looks at. Nearer, and near things grow faster than far ones; how large the case is stays the same. */
  protected far = EYE
  private toCss = new Matrix4()
  private made: { dispose(): void }[] = []
  private m4 = new Matrix4(); private lost = false

  constructor(canvas: HTMLCanvasElement, readonly plan: CasePlan, readonly leds: Leds, private onLost: () => void) {
    const gl = (this.gl = new WebGLRenderer({ canvas, antialias: false, alpha: false, depth: false, stencil: false, powerPreference: 'default' }))
    gl.autoClear = false
    canvas.addEventListener('webglcontextlost', this.gone)
    const p = plan, size = new Vector2(p.w, p.h), half = new Vector2(p.w / 2 + MARGIN, p.h / 2 + MARGIN)
    this.rig = new Rig({ w: p.w, h: p.h })
    const rt = (w: number, h: number, o: object = {}) => this.keep(new WebGLRenderTarget(Math.max(1, Math.round(w)), Math.max(1, Math.round(h)), { type: HalfFloatType, depthBuffer: false, minFilter: LinearFilter, magFilter: LinearFilter, ...o }))
    const fw = half.x * 2, fh = half.y * 2
    this.seed = rt(fw / 5, fh / 5)
    for (const k of [5, 10, 22]) this.pools.push([rt(fw / k, fh / k), rt(fw / k, fh / k)])
    this.mirror = rt(4, 4, { depthBuffer: true, generateMipmaps: true, minFilter: LinearMipmapLinearFilter })
    const shade = this.keep(new CanvasTexture(shadows(p))); shade.generateMipmaps = true; shade.minFilter = LinearMipmapLinearFilter; shade.anisotropy = 8
    this.shared = {
      near: { value: this.pools[0][1].texture }, mid: { value: this.pools[1][1].texture }, far: { value: this.pools[2][1].texture }, half_: { value: half }, size: { value: size }, shade: { value: shade },
      eye: { value: new Vector3() }, ground: { value: new Vector3(.02, .02, .025) }, edge: { value: new Vector3(.8, .8, .8) }, dim: { value: 0 }, spot: { value: new Vector4(0, 0, 9e3, 9e3) },
      mirror: { value: this.mirror.texture }, screen: { value: new Vector2(1, 1) },
    }
    this.full = new Mesh(this.keep(new BufferGeometry()), undefined as never)
    this.full.geometry.setAttribute('position', new Float32BufferAttribute(new Float32Array(9), 3)); this.full.frustumCulled = false
    this.quad.add(this.full)
    const pass = (fragmentShader: string, uniforms: U, more = {}) => this.keep(new RawShaderMaterial({ glslVersion: GLSL3, vertexShader: Glsl.FULL, fragmentShader, uniforms, depthTest: false, depthWrite: false, blending: NoBlending, ...more }))
    this.blur = pass(Glsl.BLUR_FRAG, { from: { value: null }, by: { value: new Vector2() } })
    this.shrink = pass(Glsl.DOWN_FRAG, { from: { value: null }, by: { value: new Vector2() }, first: { value: 0 } })
    this.grow = pass(Glsl.UP_FRAG, { from: { value: null }, by: { value: new Vector2() }, k: { value: 1 } }, { blending: AdditiveBlending, transparent: true })
    this.last = pass(Glsl.LAST_FRAG, { from: { value: null }, glow: { value: null }, bloom: { value: 0.22 }, screen: this.shared.screen, words: { value: new Vector4(90, 120, 0.72, 0) }, time: { value: 0 } })

    // ---- the lights
    const count = (l: Line) => (l.fine ? l.fine.length / 4 : l.n), n = p.lines.reduce((a, l) => a + count(l), 0), seg = new Float32Array(n * 4), more = new Float32Array(n * 4)
    let i = 0, first = 0
    for (const l of p.lines) {
      const cable = l.role.startsWith('strimer'), all = count(l), per = all / l.n, near = (a: number, b: number) => !cable && Math.hypot(l.at[a * 4 + 2] - l.at[b * 4], l.at[a * 4 + 3] - l.at[b * 4 + 1]) < l.width * 2.4
      for (let q = 0; q < all; q++, i++) {
        // The bars of a fan and a ring glow in one piece: a light reaches to the next one, and takes on its colour there.
        const j = Math.floor(q / per), next = (j + 1) % l.n, prev = (j + l.n - 1) % l.n, on = !!l.fine || near(j, next), back = !!l.fine || near(prev, j)
        if (l.fine) seg.set([l.fine[q * 4] - p.w / 2, p.h / 2 - l.fine[q * 4 + 1], l.fine[q * 4 + 2] - p.w / 2, p.h / 2 - l.fine[q * 4 + 3]], i * 4)
        else {
          const at = l.at, x1 = back ? (at[prev * 4 + 2] + at[j * 4]) / 2 : at[j * 4], y1 = back ? (at[prev * 4 + 3] + at[j * 4 + 1]) / 2 : at[j * 4 + 1]
          const x2 = on ? (at[j * 4 + 2] + at[next * 4]) / 2 : at[j * 4 + 2], y2 = on ? (at[j * 4 + 3] + at[next * 4 + 1]) / 2 : at[j * 4 + 3]
          seg.set([x1 - p.w / 2, p.h / 2 - y1, x2 - p.w / 2, p.h / 2 - y2], i * 4)
        }
        const u = (q % per) / per, v = u + 1 / per
        this.runs.push([first + j, first + (back ? prev : j), first + (on ? next : j), u, v])
        more.set([depth(p, l, cable ? j - 0.5 : j), depth(p, l, cable ? j + 0.5 : j), l.width, (cable ? 0.42 : 1)], i * 4)
      }
      first += l.n
    }
    this.lamps = new Float32Array(first * 3)
    const box = this.keep(new BoxGeometry(1, 1, 1)), lights = this.keep(new InstancedBufferGeometry())
    lights.index = box.index; lights.setAttribute('position', box.getAttribute('position')); lights.instanceCount = n
    this.tints = new InstancedBufferAttribute(new Float32Array(n * 3), 3); this.tints.setUsage(DynamicDrawUsage)
    lights.setAttribute('seg', new InstancedBufferAttribute(seg, 4)); lights.setAttribute('more', new InstancedBufferAttribute(more, 4)); lights.setAttribute('tint', this.tints)
    this.tails = new InstancedBufferAttribute(new Float32Array(n * 3), 3); this.tails.setUsage(DynamicDrawUsage); lights.setAttribute('tail', this.tails)
    const raw = (vertexShader: string, fragmentShader: string, uniforms: U, o: object = {}) => this.keep(new RawShaderMaterial({ glslVersion: GLSL3, vertexShader, fragmentShader, uniforms, ...o }))
    const add = (scene: Scene | Group, m: Mesh) => { m.frustumCulled = false; scene.add(m); return m }
    const s = this.shared
    add(this.field, new Mesh(lights, raw(Glsl.LED_VERT, Glsl.LED_FRAG, { gain: { value: 2.6 }, dim: s.dim, spot: s.spot }, { defines: { FLAT: 1 }, blending: AdditiveBlending, transparent: true, depthTest: false, depthWrite: false })))
    add(this.group, new Mesh(lights, raw(Glsl.LED_VERT, Glsl.LED_FRAG, { gain: { value: 1.9 }, dim: s.dim, spot: s.spot })))

    // ---- the case, its fans and screens
    const solid = raw(Glsl.SOLID_VERT, Glsl.SOLID_FRAG, s, { side: DoubleSide }), turns = raw(Glsl.SOLID_VERT, Glsl.SOLID_FRAG, s, { side: DoubleSide, defines: { TURNS: 1 } })
    add(this.group, new Mesh(this.keep(body(p)), solid))
    this.angle = p.fans.map((f) => f.index * 0.21)
    for (const lcd of [true, false]) {
      const fans = p.fans.flatMap((f, k) => (f.lcd === lcd ? [k] : []))
      if (!fans.length) continue
      const mesh = new InstancedMesh(this.keep(rotor(lcd)), turns, fans.length)
      mesh.instanceMatrix.setUsage(DynamicDrawUsage); add(this.group, mesh); this.rotors.push({ mesh, fans })
    }
    for (const q of p.screens) {
      const feed = new Feed(q.w / q.h, () => { this.dirty = true }), z = screenDepth(p, q.role) + 0.6, geo = this.keep(plate(q.w, q.h, q.r))
      const own = (gain: number): U => ({ ...s, a: { value: feed.a.tex }, b: { value: feed.b.tex }, fitA: { value: new Vector2(1, 1) }, fitB: { value: new Vector2(1, 1) }, mix_: { value: 1 }, on: { value: new Vector2() }, gain: { value: gain }, place: { value: new Vector3(q.x + q.w / 2 - p.w / 2, p.h / 2 - q.y - q.h / 2, z) }, wh: { value: new Vector2(q.w, q.h) } })
      const seen = own(1.05), thrown = { ...seen, gain: { value: 0.3 } }
      add(this.group, new Mesh(geo, raw(Glsl.LCD_VERT, Glsl.LCD_FRAG, seen)))
      add(this.field, new Mesh(geo, raw(Glsl.LCD_VERT, Glsl.LCD_FRAG, thrown, { defines: { FLAT: 1 }, blending: AdditiveBlending, transparent: true, depthTest: false, depthWrite: false })))
      this.feeds.set(q.role, feed); this.lcds.push({ feed, uniforms: seen })
    }
    const pane = plate(p.w - 22, p.h - 22, 28)
    const glass = add(this.group, new Mesh(this.keep(pane), raw(Glsl.LCD_VERT, Glsl.GLASS_FRAG, { ...s, place: { value: new Vector3(0, 0, Z.glass) }, wh: { value: size } }, { blending: AdditiveBlending, transparent: true, depthWrite: false })))
    glass.renderOrder = 5
    // ---- the room
    const plane = (w: number, h: number) => { const g = this.keep(new PlaneGeometry(w, h)); return g }
    const room = (floor: number) => raw(Glsl.LCD_VERT, Glsl.ROOM_FRAG, { ...s, floor_: { value: floor }, place: { value: new Vector3(0, 0, 0) }, wh: { value: size } })
    const foot = -p.h / 2 - 9, wall = plane(9000, 6000); wall.translate(0, foot + 3000, -520)
    const ground = plane(9000, 3000); ground.rotateX(-Math.PI / 2); ground.translate(0, foot, -520 + 1500)
    this.world.add(this.group); add(this.world, new Mesh(wall, room(0))); add(this.world, new Mesh(ground, room(1)))
    this.mirrored.matrixAutoUpdate = false
    this.flat = new OrthographicCamera(-half.x, half.x, half.y, -half.y, -200, 200); this.flat.position.z = 5
    this.camera.matrixAutoUpdate = false
  }
  dirty = true
  protected keep<T extends { dispose(): void }>(x: T) { this.made.push(x); return x }
  private gone = (e: Event) => { e.preventDefault(); this.lost = true; this.onLost() }

  setTone(t: Tones) {
    const [a, b] = [this.shared.ground.value as Vector3, this.shared.edge.value as Vector3]
    a.set(linear(t.ground[0]), linear(t.ground[1]), linear(t.ground[2])); b.set(linear(t.edge[0]), linear(t.edge[1]), linear(t.edge[2]))
    this.dirty = true
  }
  resize(f: Frame) {
    this.frame = f
    const w = Math.max(2, Math.round(f.w * f.ratio)), h = Math.max(2, Math.round(f.h * f.ratio)), v = this.view
    if (!v || v.width !== w || v.height !== h) {
      this.gl.setPixelRatio(1); this.gl.setSize(w, h, false)
      for (const t of [v, ...this.down]) t?.dispose()
      const make = (x: number, y: number, o = {}) => new WebGLRenderTarget(Math.max(1, Math.round(x)), Math.max(1, Math.round(y)), { type: HalfFloatType, depthBuffer: false, ...o })
      this.view = make(w, h, { depthBuffer: true, samples: 4 }); this.down = []
      for (let i = 1; i <= LEVELS; i++) this.down.push(make(w / 2 ** i, h / 2 ** i))
      this.mirror.setSize(Math.max(2, w >> 1), Math.max(2, h >> 1))
    }
    ;(this.shared.screen.value as Vector2).set(w, h)
    ;(this.last.uniforms.words.value as Vector4).set(f.head * f.ratio, f.foot * f.ratio, 0.72, 0)
    this.dirty = true
  }
  /** Points the camera, and works out where the plan lands on the page for the buttons over it. */
  protected aim() {
    const f = this.frame!, p = this.plan, r = this.rig, e = r.eye, k = Math.min(f.box.w / (p.w * 1.07), f.box.h / (p.h * 1.07)) * r.zoom.x, c = this.camera, away = this.far
    const at = new Vector3(r.x.x, -r.y.x, -8)
    c.position.set(at.x + away * Math.sin(e.yaw) * Math.cos(e.pitch), at.y + away * Math.sin(e.pitch), at.z + away * Math.cos(e.yaw) * Math.cos(e.pitch))
    // Not by the camera's own lookAt(): that looks from where it stood a frame ago, and in the first one it stood nowhere.
    c.matrix.lookAt(c.position, at, UP).setPosition(c.position); c.matrixWorld.copy(c.matrix); c.matrixWorldInverse.copy(c.matrix).invert()
    const near = Math.min(200, away * 0.12), far = 9000, sx = (2 * k * away) / f.w, sy = (2 * k * away) / f.h, ox = ((f.box.x + f.box.w / 2) / f.w) * 2 - 1, oy = 1 - ((f.box.y + f.box.h / 2) / f.h) * 2
    c.projectionMatrix.set(sx, 0, -ox, 0, 0, sy, -oy, 0, 0, 0, -(far + near) / (far - near), (-2 * far * near) / (far - near), 0, 0, -1, 0)
    c.projectionMatrixInverse.copy(c.projectionMatrix).invert()
    ;(this.shared.eye.value as Vector3).copy(c.position)
    this.toCss.set(f.w / 2, 0, 0, f.w / 2, 0, -f.h / 2, 0, f.h / 2, 0, 0, 1, 0, 0, 0, 0, 1).multiply(c.projectionMatrix).multiply(c.matrixWorldInverse).multiply(this.m4.set(1, 0, 0, -p.w / 2, 0, -1, 0, p.h / 2, 0, 0, 1, 0, 0, 0, 0, 1))
  }
  /** The plan, laid over the drawing: CSS takes the same matrix the camera does. */
  get css() { const e = this.toCss.elements, w = e[15] || 1; return `matrix3d(${Array.from(e, (v) => +(v / w).toPrecision(9)).join(',')})` }
  /** Where a point of the page lies in the plan, from its middle. */
  under(x: number, y: number) {
    const f = this.frame!, c = this.camera, d = new Vector3((x / f.w) * 2 - 1, 1 - (y / f.h) * 2, 0.5).unproject(c).sub(c.position)
    const t = -c.position.z / d.z
    return { x: c.position.x + d.x * t, y: -(c.position.y + d.y * t) }
  }
  /** A last chance to add to the picture before it is shown. */
  protected also(_t: number) {}
  protected pass(m: RawShaderMaterial, to: WebGLRenderTarget | null) { this.full.material = m; this.gl.setRenderTarget(to); this.gl.render(this.quad, this.none) }

  /** `turn`: whether the fans go round. */
  draw(t: number, dt: number, turn: boolean) {
    if (this.lost || !this.frame) return
    const gl = this.gl, p = this.plan, s = this.shared
    this.dirty = false
    // The colours of the lights.
    this.leds.step(t)
    const c = this.lamps, o = this.tints.array as Float32Array, e = this.tails.array as Float32Array
    let i = 0
    p.lines.forEach((l, q) => { const now = this.leds.now[q], b = this.leds.crest[q]; for (let j = 0; j < l.n; j++, i += 3) { const k = b[j]; c[i] = linear(now[j * 3]) * k; c[i + 1] = linear(now[j * 3 + 1]) * k; c[i + 2] = linear(now[j * 3 + 2]) * k } })
    // Where two lights meet, each has half of the other: the bar is one glow, not a row of them.
    for (let q = 0; q < this.runs.length; q++) {
      const [own, prev, next, u, v] = this.runs[q]
      for (let x = 0; x < 3; x++) {
        const at = c[own * 3 + x], a = (c[prev * 3 + x] + at) / 2, b = (c[next * 3 + x] + at) / 2
        o[q * 3 + x] = u < 0.5 ? a + (at - a) * u * 2 : at + (b - at) * (u * 2 - 1); e[q * 3 + x] = v <= 0.5 ? a + (at - a) * v * 2 : at + (b - at) * (v * 2 - 1)
      }
    }
    this.tints.needsUpdate = this.tails.needsUpdate = true
    // The fans, as fast as the real ones beside each other, slowed down so that you can see it.
    for (const r of this.rotors) {
      r.fans.forEach((n, k) => {
        const f = p.fans[n]
        if (turn) this.angle[n] = (this.angle[n] - (((this.rpm[n] ?? 500) / 60) * Math.PI * 2 * dt) / 22) % (Math.PI * 2)
        r.mesh.setMatrixAt(k, this.m4.makeRotationZ(this.angle[n]).setPosition(f.x + f.size / 2 - p.w / 2, p.h / 2 - f.y - f.size / 2, 0))
      })
      r.mesh.instanceMatrix.needsUpdate = true
    }
    for (const { feed, uniforms: u } of this.lcds) {
      feed.step(dt)
      u.a.value = feed.a.tex; u.b.value = feed.b.tex; u.mix_.value = feed.mix; (u.on.value as Vector2).set(feed.a.lit, feed.b.lit); (u.fitA.value as Vector2).set(...feed.fit(feed.a)); (u.fitB.value as Vector2).set(...feed.fit(feed.b))
    }
    const q = this.rig.spot
    if (q) (s.spot.value as Vector4).set(q.x, -q.y, q.w / 2, q.h / 2)
    s.dim.value = this.rig.dim.x
    this.aim()

    // What the lights throw around them: one small picture, blurred three times.
    gl.setRenderTarget(this.seed); gl.setClearColor(0, 1); gl.clear(); gl.render(this.field, this.flat)
    let from = this.seed
    for (const [a, b] of this.pools) {
      const u = this.blur.uniforms
      u.from.value = from.texture; (u.by.value as Vector2).set(1 / a.width, 0); this.pass(this.blur, a)
      u.from.value = a.texture; (u.by.value as Vector2).set(0, 1 / b.height); this.pass(this.blur, b)
      from = b
    }
    // The floor's mirror: the case upside down, below it.
    const foot = -p.h / 2 - 9, eye = s.eye.value as Vector3, y = eye.y
    this.mirrored.matrix.set(1, 0, 0, 0, 0, -1, 0, 2 * foot, 0, 0, 1, 0, 0, 0, 0, 1); this.mirrored.matrixWorld.copy(this.mirrored.matrix); this.mirrored.matrixWorldNeedsUpdate = true
    this.mirrored.add(this.group); eye.y = 2 * foot - y
    gl.setRenderTarget(this.mirror); gl.clear(); gl.render(this.mirrored, this.camera)
    this.world.add(this.group); eye.y = y
    gl.setRenderTarget(this.view!); gl.clear(); gl.render(this.world, this.camera)
    // Bright things glow.
    let src = this.view!
    this.down.forEach((d, n) => { const u = this.shrink.uniforms; u.from.value = src.texture; (u.by.value as Vector2).set(1 / src.width, 1 / src.height); u.first.value = n ? 0 : 1; this.pass(this.shrink, d); src = d })
    for (let n = LEVELS - 2; n >= 0; n--) {
      const to = this.down[n], u = this.grow.uniforms
      u.from.value = src.texture; (u.by.value as Vector2).set(1 / src.width, 1 / src.height); u.k.value = 0.85; this.pass(this.grow, to); src = to
    }
    this.also(t)
    const u = this.last.uniforms
    u.from.value = this.view!.texture; u.glow.value = this.down[0].texture; u.time.value = t % 7
    this.pass(this.last, null)
  }
  get films() { return this.lcds.some((l) => l.feed.films) }
  get fading() { return this.lcds.some((l) => l.feed.mix < 1) }
  run(on: boolean) { for (const l of this.lcds) l.feed.run(on) }
  dispose() {
    this.gl.domElement.removeEventListener('webglcontextlost', this.gone)
    for (const f of this.feeds.values()) f.end()
    for (const t of [this.view, ...this.down]) t?.dispose()
    for (const m of this.made) m.dispose()
    for (const r of this.rotors) r.mesh.dispose()
    this.gl.dispose(); this.gl.forceContextLoss()
  }
}
