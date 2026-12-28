import type { Role, ScreensView } from '../core/types'

/* Where everything sits: a drawing of this PC's own case, made from what the
   engine knows of it. Nobody tells us where a fan group really is, so its name and
   the place of its screens decide; the numbers are a plan, not millimetres. */

export type Bar = 'all' | 'inner' | 'outer'
/** A run of LEDs, one piece of a line that may go on elsewhere (through the fans of a group). */
export interface Line {
  role: string; bar: Bar
  /** Which of several alike: a strand, a stick, a fan. */
  copy: number
  from: number; n: number; of: number
  /** x1, y1, x2, y2 of each LED. */
  at: Float32Array
  /** The same path in more and shorter pieces, without the gaps: how a bent bar really runs. */
  fine?: Float32Array
  width: number
}
export interface Fan { role: string; x: number; y: number; size: number; index: number; of: number; upright: boolean; lcd: boolean }
export interface ScreenAt { role: string; x: number; y: number; w: number; h: number; shape: string; r: number }
export interface Hit { id: string; label: string; x: number; y: number; w: number; h: number; r: number }
export interface Box { x: number; y: number; w: number; h: number }
export interface CasePlan {
  w: number; h: number; inner: Box; board: Box | null; gpu: Box | null; sticks: Box[]; pump: (Box & { cx: number; cy: number; r: number }) | null
  strip: Box | null; cables: { role: string; paths: Float32Array[] }[]
  fans: Fan[]; lines: Line[]; screens: ScreenAt[]; hits: Hit[]; centre: { x: number; y: number }
}

const FINE = 5, FAN = 150, GAP = 14, PAD = 30, STRANDS: Record<string, [number, number]> = { atx24: [6, 22], gpu: [4, 22] }

type P = [number, number]
/** `n` equal pieces along a path of points. */
function pieces(path: P[], n: number, closed = false, gap = 0.16): Float32Array {
  const pts = closed ? [...path, path[0]] : path, len = [0]
  for (let i = 1; i < pts.length; i++) len.push(len[i - 1] + Math.hypot(pts[i][0] - pts[i - 1][0], pts[i][1] - pts[i - 1][1]))
  const all = len[len.length - 1], out = new Float32Array(n * 4)
  let k = 1
  const at = (d: number): P => {
    while (k > 1 && len[k - 1] > d) k--
    while (k < pts.length - 1 && len[k] < d) k++
    const f = (d - len[k - 1]) / Math.max(1e-6, len[k] - len[k - 1])
    return [pts[k - 1][0] + (pts[k][0] - pts[k - 1][0]) * f, pts[k - 1][1] + (pts[k][1] - pts[k - 1][1]) * f]
  }
  for (let i = 0; i < n; i++) {
    const a = at((i + gap / 2) / n * all), b = at((i + 1 - gap / 2) / n * all)
    out.set([a[0], a[1], b[0], b[1]], i * 4)
  }
  return out
}
function rounded(x: number, y: number, w: number, h: number, r: number): P[] {
  const out: P[] = [], arc = (cx: number, cy: number, a: number) => { for (let i = 0; i <= 10; i++) { const t = a + (i / 10) * (Math.PI / 2); out.push([cx + r * Math.cos(t), cy + r * Math.sin(t)]) } }
  arc(x + w - r, y + r, -Math.PI / 2); arc(x + w - r, y + h - r, 0); arc(x + r, y + h - r, Math.PI / 2); arc(x + r, y + r, Math.PI)
  return out
}
function octagon(cx: number, cy: number, r: number): P[] {
  return Array.from({ length: 8 }, (_, i) => { const a = -Math.PI * 5 / 8 + (i * Math.PI) / 4; return [cx + r * Math.cos(a), cy + r * Math.sin(a)] })
}
/** A closed path with its corners taken off. */
function soft(p: P[], r: number): P[] {
  return p.flatMap((c, i) => {
    const to = (q: P): P => { const d = Math.hypot(q[0] - c[0], q[1] - c[1]), k = Math.min(0.5, r / d); return [c[0] + (q[0] - c[0]) * k, c[1] + (q[1] - c[1]) * k] }
    const a = to(p[(i + p.length - 1) % p.length]), b = to(p[(i + 1) % p.length])
    return [0, 0.25, 0.5, 0.75, 1].map((t) => { const u = 1 - t; return [u * u * a[0] + 2 * u * t * c[0] + t * t * b[0], u * u * a[1] + 2 * u * t * c[1] + t * t * b[1]] as P })
  })
}
function bezier(a: P, b: P, c: P, d: P): P[] {
  return Array.from({ length: 41 }, (_, i) => { const t = i / 40, u = 1 - t; return [0, 1].map((k) => u * u * u * a[k] + 3 * u * u * t * b[k] + 3 * u * t * t * c[k] + t * t * t * d[k]) as P })
}
const flat = (p: P[]) => new Float32Array(p.flat())

const placeOf = (role: string, given?: string) => {
  const s = `${given ?? ''} ${role}`
  return /right|side|front/.test(s) ? 'right' : /left|rear|back/.test(s) ? 'left' : /top|roof/.test(s) ? 'top' : 'bottom'
}

export function planCase(roles: Role[], view: ScreensView | null, rpms: Record<string, number> = {}): CasePlan {
  const map: Record<string, { place: string; roles: string[] }> = {}
  for (const g of view?.map?.groups ?? []) map[g.group] = g
  const screens = view?.screens ?? []
  const group = roles.filter((r) => r.kind === 'fan').map((r) => {
    const m = map[r.role], said = /(\d+)-fan/.exec(r.label ?? '')
    return { role: r, place: placeOf(r.role.replace(/^fans\./, ''), m?.place), lcds: m?.roles ?? [], n: Math.max(1, Number(said?.[1]) || m?.roles.length || rpms[r.role] || 3) }
  })
  const side = (p: string) => group.filter((g) => g.place === p), span = (n: number) => (n ? n * FAN + (n - 1) * GAP : 0)
  const count = (p: string) => side(p).reduce((a, g) => a + g.n, 0)
  const other = roles.filter((r) => r.kind !== 'fan')
  const has = (id: string) => other.find((r) => r.role === id), pumpScreen = screens.find((s) => s.kind === 'pump')
  const ring = other.find((r) => r.kind === 'ring' && r.role.startsWith('pump'))
  const mains = screens.filter((s) => s.kind === 'main'), mainRing = other.find((r) => r.kind === 'ring' && !r.role.startsWith('pump'))
  const withBoard = other.some((r) => ['gpu', 'ram', 'board', 'strimer'].includes(r.kind)) || !!ring || !!pumpScreen || !other.length

  const zone = Math.max(withBoard ? 566 : 0, span(count('top')), span(count('bottom')), 320)
  const lw = count('left') ? FAN + 22 : 0, rw = count('right') ? FAN + 22 : 0
  const top = count('top') ? FAN + 18 : 0, mid = withBoard ? 306 : 0, bottom = count('bottom') ? FAN + (withBoard || top ? 18 : 0) : 0
  const tall = Math.max(top + mid + bottom, span(count('right')), span(count('left')))
  const x0 = PAD + lw, y0 = PAD, w = PAD * 2 + lw + zone + rw
  const stripH = mains.length || mainRing ? Math.round((w - PAD * 2 - 40) / 4.2) : 0
  const h = PAD * 2 + tall + (stripH ? stripH + 34 : 0)
  const plan: CasePlan = { w, h, inner: { x: x0, y: y0, w: zone, h: tall }, board: null, gpu: null, sticks: [], pump: null, strip: null, cables: [], fans: [], lines: [], screens: [], hits: [], centre: { x: w / 2, y: h / 2 } }
  const line = (role: string, bar: Bar, at: Float32Array, width: number, copy = 0, from = 0, of = at.length / 4, fine?: Float32Array) => plan.lines.push({ role, bar, copy, from, n: at.length / 4, of, at, width, fine })
  const hit = (id: string, label: string, b: Box, r = 14) => plan.hits.push({ id, label, ...b, r })
  const name = (r: Role) => r.label || r.role

  // ---- fans
  const spare = tall - top - mid - bottom, yTop = y0 + spare / 2
  const put = (p: 'top' | 'bottom' | 'left' | 'right') => {
    const upright = p === 'left' || p === 'right', all = span(count(p))
    let at = upright ? y0 + (tall - all) / 2 : x0 + (zone - all) / 2
    for (const g of side(p)) {
      const x = p === 'left' ? PAD : p === 'right' ? w - PAD - FAN : at, y = p === 'top' ? yTop : p === 'bottom' ? yTop + top + mid + bottom - FAN : at
      hit(g.role.role, name(g.role), upright ? { x, y, w: FAN, h: span(g.n) } : { x, y, w: span(g.n), h: FAN })
      for (let i = 0; i < g.n; i++) {
        const fx = upright ? x : x + i * (FAN + GAP), fy = upright ? y + i * (FAN + GAP) : y, cx = fx + FAN / 2, cy = fy + FAN / 2, e = 7
        plan.fans.push({ role: g.role.role, x: fx, y: fy, size: FAN, index: i, of: g.n, upright, lcd: !!g.lcds[i] })
        line(g.role.role, 'inner', pieces(octagon(cx, cy, 60), 13, true), 3.4, 0, i * 13, g.n * 13, pieces(soft(octagon(cx, cy, 60), 10), 13 * FINE, true, 0))
        // The outer bars: one along each of two sides, the middle LED in both.
        const a: P[] = upright ? [[fx + e, fy + 16], [fx + e, fy + FAN - 16]] : [[fx + 16, fy + e], [fx + FAN - 16, fy + e]]
        const b: P[] = upright ? [[fx + FAN - e, fy + 16], [fx + FAN - e, fy + FAN - 16]] : [[fx + 16, fy + FAN - e], [fx + FAN - 16, fy + FAN - e]]
        line(g.role.role, 'outer', pieces(a, 7), 4.2, 1, i * 13, g.n * 13)
        line(g.role.role, 'outer', pieces(b, 6), 4.2, 1, i * 13 + 7, g.n * 13)
        const s = screens.find((x) => x.role === g.lcds[i])
        if (s) plan.screens.push({ role: s.role, x: cx - 38, y: cy - 38, w: 76, h: 76, shape: s.shape, r: s.shape === 'round' ? 38 : 12 })
      }
      at += span(g.n) + GAP
    }
  }
  put('top'); put('bottom'); put('left'); put('right')

  // ---- the board and what is on it
  if (withBoard) {
    const bx = x0 + (zone - 566) / 2, by = yTop + top, at = (x: number, y: number, bw: number, bh: number): Box => ({ x: bx + x, y: by + y, w: bw, h: bh })
    plan.board = at(0, 0, 566, 288)
    const cx = bx + 186, cy = by + 94
    plan.centre = { x: cx, y: cy }
    if (ring || pumpScreen) {
      const wide = pumpScreen ? pumpScreen.shape !== 'round' && pumpScreen.shape !== 'square' : false
      const sw = wide ? 214 : 104, sh = wide ? 101 : 104, rr = pumpScreen?.shape === 'round' || !pumpScreen ? sh / 2 : wide ? 30 : 16
      plan.pump = { x: cx - sw / 2 - 16, y: cy - sh / 2 - 16, w: sw + 32, h: sh + 32, cx, cy, r: rr + 16 }
      if (pumpScreen) plan.screens.push({ role: pumpScreen.role, x: cx - sw / 2, y: cy - sh / 2, w: sw, h: sh, shape: pumpScreen.shape, r: rr })
      if (ring) { const way = rounded(cx - sw / 2 - 9, cy - sh / 2 - 9, sw + 18, sh + 18, rr + 9); line(ring.role, 'all', pieces(way, 35, true, 0.1), 4.6, 0, 0, 35, pieces(way, 35 * 4, true, 0)); hit(ring.role, name(ring), plan.pump, rr + 18) }
    }
    const ram = has('ram')
    if (ram) {
      plan.sticks = [at(336, 28, 17, 132), at(361, 28, 17, 132)]
      plan.sticks.forEach((b, i) => line('ram', 'all', pieces([[b.x + b.w / 2, b.y + 6], [b.x + b.w / 2, b.y + b.h - 6]], 8, false, 0.08), 8, i, i * 8, 16))
      hit('ram', name(ram), at(328, 20, 58, 148), 10)
    }
    const gpu = has('gpu')
    if (gpu || other.some((r) => r.kind === 'board')) plan.gpu = at(16, 196, 392, 84)
    if (gpu) { const g = plan.gpu!; line('gpu', 'all', pieces([[g.x + 150, g.y + 15], [g.x + g.w - 18, g.y + 15]], 30, false, 0.1), 4.4); hit('gpu', name(gpu), g, 10) }
    const free: P = [430, 252]
    let extra = 0
    for (const r of other) {
      if (r === ring || r === mainRing || r.kind === 'ram' || r.kind === 'gpu') continue
      if (r.kind === 'strimer') {
        const isGpu = /gpu|vga|pcie/.test(r.role), [k, n] = STRANDS[isGpu ? 'gpu' : 'atx24'], paths: P[][] = []
        for (let i = 0; i < k; i++) {
          const a: P = isGpu ? [bx + 404, by + 214 + i * 10] : [bx + 402, by + 34 + i * 11]
          const d: P = isGpu ? [bx + 566, by + 168 + i * 10] : [bx + 566, by + 74 + i * 11]
          paths.push(bezier(a, [a[0] + 70, a[1]], [d[0] - 84, d[1]], d))
        }
        paths.forEach((p, i) => line(r.role, 'all', pieces(p, n, false, 0.05), 6.6, i))
        plan.cables.push({ role: r.role, paths: paths.map(flat) })
        hit(r.role, name(r), isGpu ? at(404, 162, 158, 90) : at(396, 26, 166, 112), 12)
      } else if (r.kind === 'board') {
        const io = r.role === 'board'
        const b = io ? at(18, 18, 26, 150) : at(430, 262, 118, 12)
        line(r.role, 'all', io ? pieces([[b.x + 13, b.y + 10], [b.x + 13, b.y + b.h - 10]], 12, false, 0.1) : pieces([[b.x, b.y + 6], [b.x + b.w, b.y + 6]], 10, false, 0.1), 4)
        hit(r.role, name(r), io ? b : { ...b, y: b.y - 6, h: 24 }, 8)
      } else {
        const b = at(free[0], free[1] - 14 - extra++ * 18, 118, 12)
        line(r.role, 'all', pieces([[b.x, b.y + 6], [b.x + b.w, b.y + 6]], 12, false, 0.1), 4)
        hit(r.role, name(r), b, 6)
      }
    }
  }

  // ---- the long screen under it all
  if (stripH) {
    const b = { x: PAD + 20, y: PAD + tall + 26, w: w - PAD * 2 - 40, h: stripH }
    plan.strip = b
    if (mainRing) { const way = rounded(b.x + 4, b.y + 4, b.w - 8, b.h - 8, 20); line(mainRing.role, 'all', pieces(way, 60, true, 0.1), 4.4, 0, 0, 60, pieces(way, 60 * 6, true, 0)); hit(mainRing.role, name(mainRing), b, 24) }
    mains.forEach((s, i) => { const sw = (b.w - 28) / mains.length; plan.screens.push({ role: s.role, x: b.x + 14 + i * sw, y: b.y + 14, w: sw, h: b.h - 28, shape: s.shape, r: 10 }) })
  }
  return plan
}
