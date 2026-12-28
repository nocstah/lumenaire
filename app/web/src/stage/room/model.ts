import { BoxGeometry, BufferAttribute, BufferGeometry, CatmullRomCurve3, CylinderGeometry, ExtrudeGeometry, Path, Shape, ShapeGeometry, TubeGeometry, Vector3 } from 'three'
import { mergeGeometries } from 'three/addons/utils/BufferGeometryUtils.js'
import type { Box, CasePlan, Line } from '../plan'

/* The plan (../plan.ts) with depth: every part gets a body, in the plan's own units,
   its middle at 0, y up and z towards you. */

export const Z = { wall: -66, board: -50, back: -72, front: 32, glass: 33, fan: 13, lcd: 16, pump: 24, strip: 18 }

/** How a surface takes light: how much it throws back, how much of a mirror it is, how deep the shadows on it are, how coarse it is. */
export type Skin = [back: number, gloss: number, shade: number, grain: number]
const SKIN = {
  wall: [0.34, 0.1, 1, 0.5], frame: [0.6, 1, 0, 1], board: [0.17, 0.25, 1, -1], block: [0.52, 0.75, 0.35, 1], dark: [0.24, 0.4, 0.4, 0], fan: [0.46, 0.6, 0.25, 0],
  shroud: [0.44, 0.9, 0.1, 1], fin: [0.8, 0.6, 0.2, 0], rubber: [0.3, 0.7, 0.3, 0], sleeve: [0.3, 0.2, 0.2, 0], bezel: [0.3, 1, 0.1, 0],
} satisfies Record<string, Skin>

function skinned(g: BufferGeometry, s: Skin) {
  const f = g.index ? g.toNonIndexed() : g, n = f.getAttribute('position').count, a = new Float32Array(n * 4)
  for (let i = 0; i < n; i++) a.set(s, i * 4)
  f.setAttribute('skin', new BufferAttribute(a, 4))
  for (const k of Object.keys(f.attributes)) if (!['position', 'normal', 'skin'].includes(k)) f.deleteAttribute(k)
  return f
}
export function rounded(x: number, y: number, w: number, h: number, r: number, into: Shape | Path = new Shape()) {
  const q = Math.min(r, w / 2, h / 2)
  into.moveTo(x + q, y); into.lineTo(x + w - q, y); into.absarc(x + w - q, y + q, q, -Math.PI / 2, 0, false)
  into.lineTo(x + w, y + h - q); into.absarc(x + w - q, y + h - q, q, 0, Math.PI / 2, false)
  into.lineTo(x + q, y + h); into.absarc(x + q, y + h - q, q, Math.PI / 2, Math.PI, false)
  into.lineTo(x, y + q); into.absarc(x + q, y + q, q, Math.PI, Math.PI * 1.5, false)
  return into
}
const deep = (s: Shape, z0: number, z1: number, bevel: number, curve = 8) => {
  const g = new ExtrudeGeometry(s, { depth: Math.max(0.1, z1 - z0 - bevel * 2), bevelEnabled: bevel > 0, bevelThickness: bevel, bevelSize: bevel, bevelOffset: -bevel, bevelSegments: 2, curveSegments: curve })
  g.translate(0, 0, z0 + bevel)
  return g
}

/** Everything that stands still, in one piece. */
export function body(p: CasePlan) {
  const X = (x: number) => x - p.w / 2, Y = (y: number) => p.h / 2 - y, all: BufferGeometry[] = []
  const flat = (b: Box, r: number, hole?: (s: Shape) => void) => { const s = rounded(X(b.x), Y(b.y + b.h), b.w, b.h, r) as Shape; hole?.(s); return s }
  const slab = (b: Box, r: number, z0: number, z1: number, bevel: number, skin: Skin, hole?: (s: Shape) => void, curve = 8) => all.push(skinned(deep(flat(b, r, hole), z0, z1, bevel, curve), skin))
  const bar = (x: number, y: number, w: number, h: number, z0: number, z1: number, skin: Skin, turn = 0) => { const g = new BoxGeometry(w, h, z1 - z0); if (turn) g.rotateZ(turn); g.translate(X(x + w / 2), Y(y + h / 2), (z0 + z1) / 2); all.push(skinned(g, skin)) }
  const tube = (pts: Vector3[], r: number, skin: Skin, seg = 40, round = 10) => all.push(skinned(new TubeGeometry(new CatmullRomCurve3(pts), seg, r, round), skin))

  // The case: a frame you look into, and its back wall.
  const out: Box = { x: 2, y: 2, w: p.w - 4, h: p.h - 4 }, t = 11
  slab(out, 36, Z.back - 8, Z.front, 3, SKIN.frame, (s) => s.holes.push(rounded(X(out.x + t), Y(out.y + out.h - t), out.w - t * 2, out.h - t * 2, 26, new Path()) as Path), 14)
  slab({ x: 8, y: 8, w: p.w - 16, h: p.h - 16 }, 30, Z.back - 6, Z.wall, 0, SKIN.wall, undefined, 10)
  for (const x of [p.w * 0.16, p.w * 0.84]) slab({ x: x - 46, y: p.h - 4, w: 92, h: 13 }, 6, -58, 18, 2, SKIN.rubber)

  if (p.board) {
    const q = p.board, z = Z.board, at = (x: number, y: number, w: number, h: number): Box => ({ x: q.x + x, y: q.y + y, w, h })
    slab(q, 8, Z.wall, z, 1.5, SKIN.board)
    // Coolers and covers, the slots, and rows of small parts.
    slab(at(12, 12, 38, 162), 7, z, -20, 3, SKIN.block)
    for (let i = 0; i < 9; i++) bar(q.x + 15, q.y + 24 + i * 16, 32, 3, -21, -16, SKIN.fin, 0.12)
    slab(at(60, 6, 232, 18), 5, z, -26, 2.5, SKIN.block)
    for (let i = 0; i < 21; i++) bar(q.x + 68 + i * 10.6, q.y + 7, 2.4, 16, -27, -23, SKIN.fin)
    slab(at(60, 172, 250, 13), 4, z, -36, 2, SKIN.block)
    slab(at(414, 200, 140, 54), 8, z, -34, 3, SKIN.block)
    for (let i = 0; i < 5; i++) bar(q.x + 428, q.y + 212 + i * 7.4, 104 - i * 9, 1.8, -34.5, -32, SKIN.fin)
    bar(q.x + 326, q.y + 14, 62, 160, z, -45, SKIN.dark)
    for (let i = 0; i < 15; i++) { const g = new CylinderGeometry(3.4, 3.4, 9, 12); g.rotateX(Math.PI / 2); g.translate(X(q.x + 66 + (i % 15) * 7.6 + (i > 7 ? 116 : 0)), Y(q.y + 34 + (i % 2) * 2), z + 4.5); all.push(skinned(g, SKIN.fin)) }
    for (let i = 0; i < 16; i++) bar(q.x + 70 + ((i * 53) % 300), q.y + 158 + ((i * 7) % 3) * 4, 6 + (i % 3) * 3, 4, z, z + 3, SKIN.dark)
    bar(q.x + 398, q.y + 20, 9, 96, z, -40, SKIN.dark)
  }
  for (const s of p.sticks) {
    slab({ x: s.x - 1, y: s.y - 3, w: s.w + 2, h: s.h + 6 }, 3, Z.board, 3, 1.5, SKIN.shroud)
    slab({ x: s.x + 2, y: s.y, w: s.w - 4, h: s.h }, 3, 3, 6, 1, SKIN.dark)
  }
  if (p.gpu) {
    const g = p.gpu
    slab(g, 9, Z.board, 8, 4, SKIN.shroud)
    slab({ x: g.x + 146, y: g.y + 9, w: g.w - 158, h: 12 }, 5, 8, 10, 1, SKIN.dark)
    for (let i = 0; i < 40; i++) bar(g.x + 150 + i * 5.7, g.y + 29, 2.2, g.h - 41, 6, 12, SKIN.fin, 0.12)
    const plate = new Shape([[12, 10], [138, 10], [118, g.h - 10], [12, g.h - 10]].map(([x, y]) => ({ x: X(g.x + x), y: Y(g.y + y) })) as never)
    all.push(skinned(deep(plate, 8, 15, 2.5), SKIN.shroud))
    bar(g.x + 26, g.y + 22, 62, 3, 15, 16, SKIN.fin); bar(g.x + 26, g.y + 30, 38, 3, 15, 16, SKIN.fin)
  }
  for (const c of p.cables) for (const path of c.paths) {
    const n = path.length / 2, pts: Vector3[] = []
    for (let i = 0; i < n; i += 4) pts.push(new Vector3(X(path[i * 2]), Y(path[i * 2 + 1]), arch(i / (n - 1)) - 5))
    tube(pts, 4.6, SKIN.sleeve, 32, 7)
  }
  // Where it goes through there is a slot with a rubber lip, and a plug where it starts.
  for (const c of p.cables) {
    const a = c.paths[0], b = c.paths[c.paths.length - 1], e = a.length, y0 = a[e - 1], y1 = b[b.length - 1], s0 = a[1], s1 = b[1]
    slab({ x: a[e - 2] - 16, y: y0 - 12, w: 26, h: y1 - y0 + 24 }, 12, Z.wall, Z.wall + 4, 1.5, SKIN.rubber)
    slab({ x: a[0] - 7, y: s0 - 7, w: 15, h: s1 - s0 + 14 }, 2, Z.board, -24, 1.5, SKIN.dark)
  }
  if (p.pump) {
    const q = p.pump
    slab(q, q.r + 4, Z.board, 14, 5, SKIN.block, undefined, 16)
    slab({ x: q.x + 4, y: q.y + 4, w: q.w - 8, h: q.h - 8 }, q.r, 14, Z.pump - 1, 3, SKIN.bezel, undefined, 16)
    // Its two hoses, out to the radiator behind the fans.
    for (const k of [0, 1]) tube([[q.x + 22, q.cy + 14 - k * 30, -14], [q.x - 26, q.cy + 12 - k * 34, -10], [q.x - 58, q.cy - 26 - k * 30, -22], [q.x - 34 + k * 8, q.y - 46 - k * 8, -42], [q.x + 60 + k * 26, q.y - 74, -50]].map(([x, y, z]) => new Vector3(X(x), Y(y), z)), 8.5, SKIN.rubber, 56, 14)
  }
  for (const f of p.fans) {
    const cx = f.x + f.size / 2, cy = f.y + f.size / 2
    slab({ x: f.x, y: f.y, w: f.size, h: f.size }, 15, -14, 11, 3, SKIN.fan, (s) => { const h = new Path(); h.absarc(X(cx), Y(cy), 56.5, 0, Math.PI * 2, true); s.holes.push(h) }, 20)
    for (let i = 0; i < 4; i++) { const g = new BoxGeometry(50, 5, 4); g.translate(34, 0, 0); g.rotateZ(0.6 + (i * Math.PI) / 2); g.translate(X(cx), Y(cy), -15); all.push(skinned(g, SKIN.dark)) }
    if (f.lcd) slab({ x: cx - 43, y: cy - 43, w: 86, h: 86 }, 15, -10, Z.lcd - 1, 3, SKIN.bezel, undefined, 10)
    for (const [a, b] of [[1, 1], [1, -1], [-1, 1], [-1, -1]]) { const g = new CylinderGeometry(3.6, 3.6, 2, 14); g.rotateX(Math.PI / 2); g.translate(X(cx + a * 64), Y(cy + b * 64), 11.4); all.push(skinned(g, SKIN.dark)) }
  }
  if (p.strip) { slab(p.strip, 24, -30, Z.strip - 2, 4, SKIN.bezel, undefined, 12); bar(p.strip.x + p.strip.w * 0.3, p.strip.y - 14, p.strip.w * 0.4, 20, Z.wall, -30, SKIN.dark) }
  const g = mergeGeometries(all)!
  for (const x of all) x.dispose()
  return g
}

/** The nine blades of a fan and its hub, round 0. */
export function rotor(lcd: boolean) {
  const parts: BufferGeometry[] = [], U = 7, V = 4, N = 9
  for (let b = 0; b < N; b++) {
    const g = new BufferGeometry(), pos: number[] = [], idx: number[] = []
    for (let u = 0; u <= U; u++) for (let v = 0; v <= V; v++) {
      const s = u / U, c = v / V - 0.5, r = 22 + 33 * s, a = (b / N) * Math.PI * 2 + 0.78 * s ** 1.15 + c * (0.62 - 0.1 * s)
      pos.push(r * Math.cos(a), r * Math.sin(a), -2 - c * 17 * (1 - 0.35 * s) - 2.4 * Math.cos(c * Math.PI))
    }
    for (let u = 0; u < U; u++) for (let v = 0; v < V; v++) { const i = u * (V + 1) + v, j = i + V + 1; idx.push(i, j, i + 1, i + 1, j, j + 1) }
    g.setAttribute('position', new BufferAttribute(new Float32Array(pos), 3)); g.setIndex(idx); g.computeVertexNormals()
    const f = skinned(g, [0.95, 0.9, 0, 0]), at = f.getAttribute('position'), skin = f.getAttribute('skin')
    for (let i = 0; i < at.count; i++) { const e = Math.min(1, Math.max(0, (6 - at.getZ(i)) / 17)), r = Math.hypot(at.getX(i), at.getY(i)); skin.setX(i, (0.16 + 0.84 * e ** 1.6) * (0.35 + 0.65 * ((r - 22) / 33))) }
    parts.push(f)
  }
  if (!lcd) {
    const hub = new CylinderGeometry(25, 27, 20, 40); hub.rotateX(Math.PI / 2); hub.translate(0, 0, -1); parts.push(skinned(hub, SKIN.bezel))
    const cap = new CylinderGeometry(17, 17, 1.4, 36); cap.rotateX(Math.PI / 2); cap.translate(0, 0, 9.6); parts.push(skinned(cap, SKIN.shroud))
  }
  const g = mergeGeometries(parts)!
  for (const x of parts) x.dispose()
  return g
}

/** A cable leaves the board, comes towards you, and goes through the back wall. */
const arch = (t: number) => { const u = Math.min(1, Math.max(0, t)); return u < 0.55 ? -32 + 48 * Math.sin((Math.PI / 2) * (u / 0.55)) ** 0.8 : 16 - 84 * (1 - Math.cos((Math.PI / 2) * ((u - 0.55) / 0.45))) ** 1.25 }
/** How far forward LED `j` of a line sits. */
export function depth(p: CasePlan, l: Line, j: number) {
  if (l.role.startsWith('strimer')) return arch((j + 0.5) / l.n)
  if (l.role === 'pump.ring' || (p.pump && l.role.startsWith('pump'))) return Z.pump
  if (p.fans.some((f) => f.role === l.role)) return Z.fan
  if (l.role === 'ram') return 8
  if (l.role === 'gpu') return 11
  if (p.strip && l.at[1] > p.strip.y - 2 && l.at[0] > p.strip.x - 2 && l.width === 4.4) return Z.strip
  return l.role === 'board' ? -14 : -30
}
const inside = (b: Box, s?: Box) => !!s && s.x >= b.x - 1 && s.y >= b.y - 1 && s.x + s.w <= b.x + b.w + 1 && s.y + s.h <= b.y + b.h + 1
export const screenDepth = (p: CasePlan, role: string) => (p.pump && inside(p.pump, p.screens.find((s) => s.role === role)) ? Z.pump : p.strip && inside(p.strip, p.screens.find((s) => s.role === role)) ? Z.strip : Z.lcd)
export const plate = (w: number, h: number, r: number) => new ShapeGeometry(rounded(-w / 2, -h / 2, w, h, r) as Shape, 14)

/** What stands on the back wall and the board keeps light off them: soft shadows, drawn once. */
export function shadows(p: CasePlan) {
  const k = 2, c = document.createElement('canvas'); c.width = Math.ceil(p.w * k); c.height = Math.ceil(p.h * k)
  const g = c.getContext('2d')!
  g.fillStyle = '#f00'; g.fillRect(0, 0, c.width, c.height); g.scale(k, k)
  const put = (b: Box, r: number, blur: number, a: number) => { g.filter = `blur(${blur * k}px)`; g.fillStyle = `rgba(0,0,0,${a})`; g.beginPath(); g.roundRect(b.x - 3, b.y - 1, b.w + 6, b.h + 10, r); g.fill() }
  for (const f of p.fans) put({ x: f.x, y: f.y, w: f.size, h: f.size }, 18, 16, 0.5)
  if (p.board) put(p.board, 10, 20, 0.35)
  if (p.gpu) put(p.gpu, 10, 14, 0.75)
  if (p.pump) put(p.pump, 40, 14, 0.7)
  for (const s of p.sticks) put(s, 4, 7, 0.55)
  if (p.board) { const q = p.board; put({ x: q.x + 12, y: q.y + 12, w: 38, h: 162 }, 6, 7, 0.5); put({ x: q.x + 60, y: q.y + 6, w: 232, h: 18 }, 6, 6, 0.4); put({ x: q.x + 414, y: q.y + 200, w: 140, h: 54 }, 8, 7, 0.4) }
  if (p.strip) put(p.strip, 24, 18, 0.6)
  g.filter = 'none'
  // Copper on the board (in green, so that both fit in one picture): it only shows where light falls on it.
  if (p.board) {
    const q = p.board, some = (n: number) => { const v = Math.sin(n * 127.1 + 3.7) * 43758.5453; return v - Math.floor(v) }
    g.save(); g.beginPath(); g.roundRect(q.x + 3, q.y + 3, q.w - 6, q.h - 6, 8); g.clip()
    g.globalCompositeOperation = 'lighter'; g.strokeStyle = 'rgb(0,150,0)'; g.fillStyle = 'rgb(0,200,0)'; g.lineWidth = 0.9; g.lineJoin = 'round'
    for (let b = 0; b < 15; b++) {
      // A bundle of lines runs together, turns by 45 degrees, and ends in dots.
      const x = q.x + some(b) * q.w, y = q.y + some(b + 40) * q.h, n = 3 + Math.floor(some(b + 80) * 6), l1 = 30 + some(b + 120) * 90, d = 14 + some(b + 160) * 40, l2 = 20 + some(b + 200) * 110, up = some(b + 240) > 0.5 ? 1 : -1, flat = some(b + 280) > 0.35
      for (let i = 0; i < n; i++) {
        const o = i * 3.4, pts: [number, number][] = flat ? [[x, y + o], [x + l1 - o * up * 0.41, y + o], [x + l1 + d - o * up * 0.41, y + o + d * up], [x + l1 + d + l2, y + o + d * up]] : [[x + o, y], [x + o, y + l1 - o * 0.41], [x + o + d, y + l1 + d - o * 0.41], [x + o + d, y + l1 + d + l2]]
        g.beginPath(); pts.forEach(([a, b], k) => (k ? g.lineTo(a, b) : g.moveTo(a, b))); g.stroke()
        for (const [a, b] of [pts[0], pts[3]]) { g.beginPath(); g.arc(a, b, 1.5, 0, 7); g.fill() }
      }
    }
    g.restore()
  }
  return c
}
