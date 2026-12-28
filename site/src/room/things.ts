import { BufferAttribute, BoxGeometry, BufferGeometry, CatmullRomCurve3, ConeGeometry, DoubleSide, GLSL3, LatheGeometry, Mesh, RawShaderMaterial, SphereGeometry, TorusGeometry, TubeGeometry, Vector2, Vector3, type IUniform } from 'three'
import { mergeGeometries } from 'three/addons/utils/BufferGeometryUtils.js'
import { FIELD } from '@stage/room/shaders'
import { FOOT, THROUGH, WALL, WINDOW } from './window'

/* What else is in the room: a plant, a few books with a mug on them, and somebody on the window sill, looking out.
   None of it has light of its own. You see it where the case or the window catches an edge of it. */

const VERT = /* glsl */ `
in vec3 position; in vec3 normal; in vec4 own; uniform mat4 modelMatrix; uniform mat4 viewMatrix; uniform mat4 projectionMatrix; uniform float time; uniform vec3 place; uniform float across;
out vec3 P; out vec3 N; out vec4 S;
void main() {
  vec3 p = position; p.x *= across; S = own;
  // The tail goes slowly to and fro, the leaves hardly; now and then an ear turns.
  float w = own.z; if (own.w < .5) p.x += sin(time * .55 + w * 2.2) * w * w * 15.; else if (own.w < 1.5) { p.x += sin(time * .31 + p.y * .006 + p.z * .02) * w * w * 9.; p.y += sin(time * .23 + p.x * .01) * w * w * 4.; }
  if (own.w > 1.5 && own.w < 2.5) { float k = fract(time / 7.3); p.x -= w * 7. * exp(-pow((k - .5) * 90., 2.)) + w * 6. * exp(-pow((k - .53) * 90., 2.)); }
  P = p + place; N = normal; gl_Position = projectionMatrix * viewMatrix * modelMatrix * vec4(P, 1.);
}`
const FRAG = /* glsl */ `
precision highp float;
${FIELD}
${THROUGH}
uniform vec3 eye; uniform vec3 ground; uniform vec3 outside; uniform vec2 size; uniform float lit; uniform float time; uniform float there; uniform sampler2D cloud;
in vec3 P; in vec3 N; in vec4 S; out vec4 colour;
void main() {
  vec3 n = normalize(N), v = normalize(eye - P); if (dot(n, v) < 0.) n = -n;
  // The nearest of the case's lights, how far off they are, and from which side they come.
  vec2 lim = size * .5 - 70., q = clamp(P.xy, -lim, lim); vec3 to = vec3(q, 40.) - P; float d = length(to); to /= d;
  vec3 near_ = farOf(q) * 1.5 + midOf(q) * .5; float reach = 1. / (1. + d * d / 34000.);
  vec3 c = near_ * reach * (pow(max(0., dot(n, to) * .8 + .2), 1.4) + .02) * S.x;
  float facing = max(dot(n, v), 0.);
  c += near_ * reach * pow(max(0., dot(reflect(-v, n), to)), 18.) * S.y;
  // From behind, the window draws a line round it.
  if (S.w > 8. || (S.w > .5 && S.w < 1.5)) c += outside * smoothstep(.70, 1., 1. - facing) * (.6 + max(0., n.y)) * step(${WINDOW.y - WINDOW.h + 2}., P.y);
  // By day they stay dark against the window.
  c += ground * S.x * (.06 + .10 * max(0., n.y)) + beam * reaches(P, size) * max(0., dot(n, normalize(vec3(-slant.xy, -1.)))) * S.x * .45;
  float a = there;
  if (S.w > 2.5 && S.w < 3.5) {
    // In the dark it has turned round to see who did that.
    float open = smoothstep(.55, .05, lit) * (1. - exp(-pow((fract(time / 4.7) - .5) * 70., 2.)));
    if (open < .02) discard;
    c = vec3(.62, .74, .20) * open * (.35 + .65 * facing) * step(abs(S.z), 1.);
  }
  colour = vec4(c, a);
}`

type Own = [back: number, gloss: number, sway: number, kind: number]
/** `own` for every point; `sway` may depend on where it is. */
function made(g: BufferGeometry, own: Own, sway?: (p: Vector3, i: number) => number) {
  const p = g.getAttribute('position'), n = p.count, a = new Float32Array(n * 4), at = new Vector3()
  for (let i = 0; i < n; i++) a.set([own[0], own[1], sway ? sway(at.fromBufferAttribute(p, i), i) : own[2], own[3]], i * 4)
  g.setAttribute('own', new BufferAttribute(a, 4)); g.deleteAttribute('uv')
  return g.index ? g.toNonIndexed() : g
}
const turned = (pts: [number, number][], round = 28) => new LatheGeometry(pts.map(([r, y]) => new Vector2(r, y)), round)
const ball = (x: number, y: number, z: number, rx: number, ry: number, rz: number) => new SphereGeometry(1, 28, 20).scale(rx, ry, rz).translate(x, y, z)

/** It sits with its back to you and looks out. */
function cat() {
  const fur: Own = [.42, .05, 0, 9], all: BufferGeometry[] = []
  all.push(made(turned([[0, 0], [44, 0], [54, 7], [57, 22], [54, 42], [46, 64], [38, 84], [32, 101], [29, 113], [25, 124], [0, 130]]).scale(1, 1, .84), fur))
  for (const x of [-1, 1]) all.push(made(ball(x * 33, 21, 6, 29, 23, 32), fur))
  const head = [made(ball(0, 0, 0, 33, 26, 28), fur), made(ball(0, -7, -14, 21, 16, 20), fur)]
  for (const x of [-1, 1]) {
    head.push(made(new ConeGeometry(14, 34, 14).scale(1, 1, .5).rotateZ(-x * .24).translate(x * 20, 28, 0), [.42, .05, 0, 2], x > 0 ? (p) => Math.max(0, (p.y - 14) / 28) : undefined))
    head.push(made(new SphereGeometry(1, 16, 12).scale(5.4, 4.2, 2.4).rotateZ(x * .2).translate(x * 12.5, 1, 26), [1, 0, 0, 3]))
  }
  for (const g of head) all.push(g.rotateZ(-.13).rotateY(.22).translate(3, 134, -5))
  // The tail lies round it and hangs over the edge.
  const way = new CatmullRomCurve3([[-20, 10, 30], [6, 7, 44], [36, 8, 47], [58, 5, 50], [68, -10, 56], [70, -40, 57], [64, -72, 56], [67, -100, 57], [84, -114, 58], [99, -108, 59]].map((p) => new Vector3(...p as [number, number, number])))
  const seg = 70, round = 12, tail = new TubeGeometry(way, seg, 7.4, round), p = tail.getAttribute('position'), c = new Vector3(), v = new Vector3()
  for (let i = 0; i <= seg; i++) { way.getPointAt(i / seg, c); const k = i / seg > .9 ? Math.sqrt(Math.max(0, 1 - ((i / seg - .9) / .1) ** 2)) : 1.05 - .28 * (i / seg); for (let j = 0; j <= round; j++) { const q = i * (round + 1) + j; v.fromBufferAttribute(p, q).sub(c).multiplyScalar(k).add(c); p.setXYZ(q, v.x, v.y, v.z) } }
  all.push(made(tail, [.42, .05, 0, 0], (_, i) => Math.max(0, (Math.floor(i / (round + 1)) / seg - .42) / .58)))
  return mergeGeometries(all)!.scale(.92, .92, .92)
}
/** A pot with long leaves that bend over. */
function plant() {
  const all = [made(turned([[0, 0], [50, 0], [54, 4], [66, 118], [66, 126], [60, 126], [58, 112], [0, 110]], 40), [.8, .25, 0, 9])]
  let s = 11; const r = () => { s = (s * 16807) % 2147483647; return s / 2147483647 }
  for (let k = 0; k < 24; k++) {
    const turn = k * 2.399 + r() * .5, long = 330 + r() * 300, lean = .16 + r() * .55, droop = .30 + r() * .55, wide = 11 + r() * 8, seg = 18, at: number[] = [], idx: number[] = [], ux = Math.cos(turn), uz = Math.sin(turn)
    for (let i = 0; i <= seg; i++) {
      const u = i / seg, out = long * (lean * u + droop * .62 * u ** 2.4), up = long * (u * (1 - lean * .3) - droop * .62 * u ** 2.8), w = wide * Math.sin(Math.PI * Math.min(1, .10 + u * .9)) ** .8 * (u > .7 ? 1 - ((u - .7) / .3) ** 2 : 1)
      const x = ux * (12 + out), z = uz * (12 + out) * .7, y = 106 + up
      at.push(x - uz * w, y + w * .34, z + ux * w, x, y, z, x + uz * w, y + w * .34, z - ux * w)
      if (i < seg) { const b = i * 3; idx.push(b, b + 3, b + 1, b + 1, b + 3, b + 4, b + 1, b + 4, b + 2, b + 2, b + 4, b + 5) }
    }
    const g = new BufferGeometry(); g.setAttribute('position', new BufferAttribute(new Float32Array(at), 3)); g.setAttribute('uv', new BufferAttribute(new Float32Array((at.length / 3) * 2), 2)); g.setIndex(idx); g.computeVertexNormals()
    all.push(made(g, [.5, .22, 0, 1], (_, i) => Math.floor(i / 3) / seg))
  }
  return mergeGeometries(all)!
}
/** Three books, not quite in line, and a mug. */
function books() {
  const all: BufferGeometry[] = []; let y = 0
  for (const [w, h, d, turn, x, back] of [[300, 40, 210, .10, 0, .5], [262, 30, 190, -.16, 8, .8], [236, 36, 172, .22, -10, .4]] as const) {
    const put = (g: BufferGeometry, own: Own) => all.push(made(g.rotateY(turn).translate(x, y, 0), own))
    put(new BoxGeometry(w, 4, d).translate(0, 2, 0), [back, .3, 0, 9]); put(new BoxGeometry(w, 4, d).translate(0, h - 2, 0), [back, .3, 0, 9])
    // The back of the book is on your side, a little round.
    put(new BoxGeometry(w, h - 4, 4).translate(0, h / 2, d / 2 - 2), [back, .3, 0, 9]); put(new BoxGeometry(w - 10, h - 8, d - 14).translate(0, h / 2, -4), [.8, .02, 0, 9])
    y += h
  }
  const mug = turned([[0, 0], [32, 0], [37, 4], [38, 82], [36, 84], [33, 82], [33, 10], [0, 9]], 36), ear = new TorusGeometry(23, 5.5, 12, 26, Math.PI).rotateZ(-Math.PI / 2).translate(37, 42, 0)
  for (const g of [mug, ear]) all.push(made(g.rotateY(-.5).translate(34, y, 8), [1, .5, 0, 9]))
  return mergeGeometries(all)!
}

/** The board under the window. */
const sill = () => made(new BoxGeometry(1, 24, 118).translate(0, -12, 59), [.55, .12, 0, 9])

const SILL = WINDOW.y - WINDOW.h
/** On the sill, beside the case on both sides, and the sill itself. */
const AT: [number, number, number][] = [[0, SILL, WALL + 56], [640, FOOT, -190], [-640, FOOT, -110], [0, SILL, WALL]]

export class Things {
  private shapes = [cat().scale(1.25, 1.25, 1.05), plant(), books(), sill()]
  private skins: RawShaderMaterial[]
  /** How far the plant and the books are there: each on its side of the case, when there are no words on it. */
  readonly there = [{ value: 1 }, { value: 1 }, { value: 0 }, { value: 1 }]
  constructor(all: Record<string, IUniform>) {
    this.skins = this.shapes.map((_, i) => new RawShaderMaterial({ glslVersion: GLSL3, vertexShader: VERT, fragmentShader: FRAG, side: DoubleSide, uniforms: { ...all, there: this.there[i], place: { value: new Vector3(...AT[i]) }, across: { value: 1 } } }))
  }
  /** `floor`: only what stands on it, for the mirror in it. */
  meshes(floor = false) {
    return this.shapes.map((g, i) => {
      const m = new Mesh(g, this.skins[i]); m.frustumCulled = false
      return m
    }).slice(floor ? 1 : 0, floor ? 3 : 4)
  }
  /** The window is there now: its middle, and half its width. */
  by(middle: number, half: number) {
    const [c, , , s] = this.skins; (c.uniforms.place.value as Vector3).x = middle + 190; (s.uniforms.place.value as Vector3).x = middle; s.uniforms.across.value = half * 2 + 90
  }
  /** What is on its way in or out is drawn as glass is; the rest is solid. */
  show(plant: number, books: number) {
    this.there[1].value = plant; this.there[2].value = books
    this.skins.forEach((s, i) => { const v = this.there[i].value; s.visible = v > .01; if (s.transparent !== v < .99) { s.transparent = v < .99; s.needsUpdate = true } })
  }
  dispose() { for (const g of [...this.shapes, ...this.skins]) g.dispose() }
}
