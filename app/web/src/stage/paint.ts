import { Leds } from './leds'
import type { Box, CasePlan } from './plan'

type Ctx = CanvasRenderingContext2D | OffscreenCanvasRenderingContext2D
type RGB = [number, number, number]
const canvas = (w: number, h: number) => { const c = document.createElement('canvas'); c.width = Math.max(1, Math.round(w)); c.height = Math.max(1, Math.round(h)); return c }

// ---- the still picture
export interface Tones { ground: RGB; edge: RGB }
const css = (c: RGB, k = 1, a = 1) => `rgba(${c.map((v) => Math.round(Math.min(255, v * k))).join(',')},${a})`
function rr(c: Ctx, b: Box, r: number) { c.beginPath(); c.roundRect(b.x, b.y, b.w, b.h, r) }

/** The case without light: `paint` is what is seen in the dark, `takes` how much light each place throws back. */
function still(p: CasePlan, k: number, tone: Tones) {
  const paint = canvas(p.w * k, p.h * k), takes = canvas(p.w * k, p.h * k), a = paint.getContext('2d')!, b = takes.getContext('2d')!
  for (const c of [a, b]) c.scale(k, k)
  const G = tone.ground
  const both = (shape: (c: Ctx) => void, dark: string | CanvasGradient, back: string | CanvasGradient) => { a.fillStyle = dark; shape(a); a.fill(); b.fillStyle = back; shape(b); b.fill() }
  const grey = (v: number, o = 1) => `rgba(${v},${v},${v},${o})`
  const line = (shape: (c: Ctx) => void, w: number, dark: string, back: string) => { a.lineWidth = b.lineWidth = w; a.strokeStyle = dark; b.strokeStyle = back; shape(a); a.stroke(); shape(b); b.stroke() }

  // The case: a dark room with a back wall, and a frame of brushed metal.
  const body = { x: 4, y: 4, w: p.w - 8, h: p.h - 8 }
  const wall = a.createLinearGradient(0, 0, 0, p.h)
  wall.addColorStop(0, css(G, 0.82)); wall.addColorStop(1, css(G, 0.5))
  b.fillStyle = '#000'; b.fillRect(0, 0, p.w, p.h)
  both((c) => rr(c, body, 34), wall, grey(66))
  // The wall catches less towards the edges, so the light seems to stand in the middle of a room.
  const vig = b.createRadialGradient(p.centre.x, p.centre.y, 80, p.w / 2, p.h / 2, Math.max(p.w, p.h) * 0.62)
  vig.addColorStop(0, grey(0, 0)); vig.addColorStop(1, grey(0, 0.62))
  b.fillStyle = vig; rr(b, body, 34); b.fill()

  if (p.board) {
    const q = p.board
    both((c) => rr(c, q, 10), css(G, 0.42), grey(34))
    line((c) => rr(c, { x: q.x + 0.5, y: q.y + 0.5, w: q.w - 1, h: q.h - 1 }, 10), 1, css(tone.edge, 1, 0.1), grey(120, 0.5))
    // Heat sinks, slots and traces: enough to catch the light, not enough to read.
    const block = (x: number, y: number, w: number, h: number, r = 5) => {
      both((c) => rr(c, { x: q.x + x, y: q.y + y, w, h }, r), css(G, 0.66), grey(78))
      line((c) => { c.beginPath(); c.moveTo(q.x + x + r, q.y + y + 0.5); c.lineTo(q.x + x + w - r, q.y + y + 0.5) }, 1, css(tone.edge, 1, 0.12), grey(190, 0.8))
    }
    block(12, 12, 38, 162, 8)
    for (let i = 0; i < 7; i++) line((c) => { c.beginPath(); c.moveTo(q.x + 18, q.y + 34 + i * 20); c.lineTo(q.x + 44, q.y + 28 + i * 20) }, 1, css(tone.edge, 1, 0.06), grey(130, 0.7))
    block(60, 8, 226, 14); block(414, 206, 140, 44, 8); block(60, 172, 250, 10)
    for (let i = 0; i < 4; i++) line((c) => { c.beginPath(); c.moveTo(q.x + 428, q.y + 216 + i * 8); c.lineTo(q.x + 540, q.y + 216 + i * 8) }, 1, css(tone.edge, 1, 0.05), grey(110, 0.7))
  }
  for (const s of p.sticks) {
    both((c) => rr(c, { x: s.x - 2, y: s.y - 3, w: s.w + 4, h: s.h + 6 }, 4), css(G, 0.3), grey(24))
    line((c) => rr(c, { x: s.x - 1.5, y: s.y - 2.5, w: s.w + 3, h: s.h + 5 }, 4), 1, css(tone.edge, 1, 0.16), grey(170))
  }
  if (p.gpu) {
    const g = p.gpu, shade = a.createLinearGradient(0, g.y, 0, g.y + g.h)
    shade.addColorStop(0, css(G, 1.05)); shade.addColorStop(0.35, css(G, 0.62)); shade.addColorStop(1, css(G, 0.36))
    both((c) => rr(c, g, 12), shade, grey(74))
    line((c) => rr(c, { x: g.x + 0.5, y: g.y + 0.5, w: g.w - 1, h: g.h - 1 }, 12), 1, css(tone.edge, 1, 0.17), grey(205))
    // Fins, and a plate over the front third.
    for (let i = 0; i < 38; i++) line((c) => { c.beginPath(); c.moveTo(g.x + 152 + i * 6, g.y + 30); c.lineTo(g.x + 144 + i * 6, g.y + g.h - 12) }, 1.6, css(G, 0.24), grey(i % 2 ? 60 : 118))
    both((c) => { c.beginPath(); c.moveTo(g.x + 12, g.y + 12); c.lineTo(g.x + 140, g.y + 12); c.lineTo(g.x + 122, g.y + g.h - 12); c.lineTo(g.x + 12, g.y + g.h - 12); c.closePath() }, css(G, 0.5), grey(56))
  }
  for (const c of p.cables) for (const path of c.paths) {
    const draw = (x: Ctx) => { x.beginPath(); for (let i = 0; i < path.length; i += 2) x.lineTo(path[i], path[i + 1]) }
    a.lineCap = b.lineCap = 'round'
    line(draw, 9, css(G, 0.3), grey(40))
    line(draw, 7, css(G, 0.52), grey(62))
  }
  if (p.pump) {
    const q = p.pump
    both((c) => rr(c, q, q.r + 6), css(G, 0.34), grey(40))
    line((c) => rr(c, { x: q.x + 0.5, y: q.y + 0.5, w: q.w - 1, h: q.h - 1 }, q.r + 6), 1.2, css(tone.edge, 1, 0.16), grey(185))
  }
  for (const f of p.fans) {
    const cx = f.x + f.size / 2, cy = f.y + f.size / 2
    both((c) => rr(c, { x: f.x, y: f.y, w: f.size, h: f.size }, 16), css(G, 0.52), grey(58))
    line((c) => rr(c, { x: f.x + 0.5, y: f.y + 0.5, w: f.size - 1, h: f.size - 1 }, 16), 1, css(tone.edge, 1, 0.14), grey(165))
    both((c) => { c.beginPath(); c.arc(cx, cy, 57, 0, 7) }, css(G, 0.24), grey(20))
    // Nine swept blades, each brighter towards its leading edge.
    for (let i = 0; i < 9; i++) {
      const t = (i / 9) * Math.PI * 2 + f.index * 0.21
      const blade = (c: Ctx) => {
        c.beginPath()
        c.arc(cx, cy, 24, t, t + 0.34)
        c.quadraticCurveTo(cx + 45 * Math.cos(t + 0.62), cy + 45 * Math.sin(t + 0.62), cx + 55 * Math.cos(t + 0.92), cy + 55 * Math.sin(t + 0.92))
        c.arc(cx, cy, 55, t + 0.92, t + 0.46, true)
        c.quadraticCurveTo(cx + 40 * Math.cos(t + 0.2), cy + 40 * Math.sin(t + 0.2), cx + 24 * Math.cos(t), cy + 24 * Math.sin(t))
      }
      const s = b.createRadialGradient(cx, cy, 20, cx, cy, 56)
      s.addColorStop(0, grey(40)); s.addColorStop(0.7, grey(96)); s.addColorStop(1, grey(170))
      both(blade, css(G, 0.44), s)
      line((c) => { c.beginPath(); c.moveTo(cx + 24 * Math.cos(t + 0.34), cy + 24 * Math.sin(t + 0.34)); c.quadraticCurveTo(cx + 45 * Math.cos(t + 0.62), cy + 45 * Math.sin(t + 0.62), cx + 55 * Math.cos(t + 0.92), cy + 55 * Math.sin(t + 0.92)) }, 1, css(tone.edge, 1, 0.1), grey(225, 0.8))
    }
    both((c) => { if (f.lcd) rr(c, { x: cx - 42, y: cy - 42, w: 84, h: 84 }, 15); else { c.beginPath(); c.arc(cx, cy, 27, 0, 7) } }, css(G, 0.3), grey(52))
    line((c) => { if (f.lcd) rr(c, { x: cx - 41.5, y: cy - 41.5, w: 83, h: 83 }, 15); else { c.beginPath(); c.arc(cx, cy, 26.5, 0, 7) } }, 1, css(tone.edge, 1, 0.16), grey(150))
    for (const [sx, sy] of [[1, 1], [1, -1], [-1, 1], [-1, -1]]) both((c) => { c.beginPath(); c.arc(cx + sx * 64, cy + sy * 64, 3, 0, 7) }, css(G, 0.2), grey(18))
  }
  if (p.strip) {
    both((c) => rr(c, p.strip!, 24), css(G, 0.34), grey(44))
    line((c) => rr(c, { x: p.strip!.x + 0.5, y: p.strip!.y + 0.5, w: p.strip!.w - 1, h: p.strip!.h - 1 }, 24), 1.2, css(tone.edge, 1, 0.15), grey(180))
  }
  for (const s of p.screens) both((c) => rr(c, s, s.r), '#050506', '#000')
  line((c) => rr(c, body, 34), 2, css(tone.edge, 1, 0.2), grey(150))
  line((c) => rr(c, { x: body.x + 5, y: body.y + 5, w: body.w - 10, h: body.h - 10 }, 29), 1, css(G, 0.3), grey(60))
  return { paint, takes }
}

/** Draws the case: a still picture, the light it throws back, and the LEDs on top. */
export class Painter {
  private k = 0
  private base: { paint: HTMLCanvasElement; takes: HTMLCanvasElement } | null = null
  private tone: Tones = { ground: [29, 23, 32], edge: [235, 225, 240] }
  private seed: HTMLCanvasElement; private near: HTMLCanvasElement; private far: HTMLCanvasElement; private sum: HTMLCanvasElement; private lit: HTMLCanvasElement | null = null

  constructor(readonly plan: CasePlan, readonly leds: Leds) {
    const s = 1 / 5
    this.seed = canvas(plan.w * s, plan.h * s); this.near = canvas(plan.w * s, plan.h * s); this.far = canvas(plan.w * s / 2, plan.h * s / 2); this.sum = canvas(plan.w * s, plan.h * s)
  }
  setTone(t: Tones) { this.tone = t; this.base = null }

  draw(out: HTMLCanvasElement, k: number, t: number) {
    const p = this.plan, W = Math.round(p.w * k), H = Math.round(p.h * k)
    if (out.width !== W || out.height !== H) { out.width = W; out.height = H }
    if (!this.base || this.k !== k) { this.base = still(p, k, this.tone); this.lit = canvas(W, H); this.k = k }
    this.leds.step(t)
    // The light around them, small and blurred.
    const s = this.seed.getContext('2d')!, z = this.seed.width / p.w
    s.setTransform(1, 0, 0, 1, 0, 0); s.globalCompositeOperation = 'source-over'; s.fillStyle = '#000'; s.fillRect(0, 0, this.seed.width, this.seed.height)
    s.setTransform(z, 0, 0, z, 0, 0); s.globalCompositeOperation = 'lighter'; s.lineCap = 'butt'
    this.lines(s, 7, 1)
    const blur = (to: HTMLCanvasElement, src: HTMLCanvasElement, px: number) => { const c = to.getContext('2d')!; c.globalCompositeOperation = 'copy'; c.filter = `blur(${px}px)`; c.drawImage(src, 0, 0, to.width, to.height); c.filter = 'none' }
    blur(this.near, this.seed, 2.2)
    blur(this.far, this.seed, 9)
    // The two together, the far one four times over: added up while small, since a copy at full size is what costs time.
    const u = this.sum.getContext('2d')!
    u.imageSmoothingQuality = 'high'
    u.globalCompositeOperation = 'copy'; u.drawImage(this.near, 0, 0)
    u.globalCompositeOperation = 'lighter'; for (let i = 0; i < 4; i++) u.drawImage(this.far, 0, 0, this.sum.width, this.sum.height)
    // What the parts throw back of it, over the still picture.
    const q = this.lit!.getContext('2d')!
    q.imageSmoothingQuality = 'high'
    q.globalCompositeOperation = 'copy'; q.drawImage(this.sum, 0, 0, W, H)
    q.globalCompositeOperation = 'multiply'; q.drawImage(this.base.takes, 0, 0)
    const c = out.getContext('2d')!
    c.setTransform(1, 0, 0, 1, 0, 0); c.globalCompositeOperation = 'copy'; c.drawImage(this.base.paint, 0, 0)
    // Only inside the case: its corners are round, and what is outside them stays clear.
    c.save(); c.scale(k, k); rr(c, { x: 4, y: 4, w: p.w - 8, h: p.h - 8 }, 34); c.clip(); c.setTransform(1, 0, 0, 1, 0, 0)
    c.globalCompositeOperation = 'lighter'; c.drawImage(this.lit!, 0, 0)
    c.globalAlpha = 0.5; c.drawImage(this.near, 0, 0, W, H)
    c.restore(); c.globalCompositeOperation = 'lighter'
    // The LEDs themselves.
    c.setTransform(k, 0, 0, k, 0, 0); c.lineCap = 'round'
    this.lines(c, 1, 1)
    c.globalAlpha = 0.5
    this.lines(c, 0.4, 1.5)
    c.globalAlpha = 1; c.globalCompositeOperation = 'source-over'
  }
  private lines(c: Ctx, wide: number, full: number) {
    this.plan.lines.forEach((l, i) => {
      // The strands of a cable lie so close that their glows would add up to white.
      const o = this.leds.now[i], k = full * (wide === 1 || !l.role.startsWith('strimer.') ? 1 : wide > 1 ? 0.25 : 0.55)
      c.lineWidth = l.width * wide + (wide > 1 ? -l.width * 3 : 0)
      let last = ''
      c.beginPath()
      for (let j = 0; j < l.n; j++) {
        const r = o[j * 3] * k, g = o[j * 3 + 1] * k, b = o[j * 3 + 2] * k
        if (r + g + b < 3) { if (last) { c.stroke(); c.beginPath(); last = '' } continue }
        const s = `rgb(${r | 0},${g | 0},${b | 0})`
        if (s !== last) { if (last) { c.stroke(); c.beginPath() } c.strokeStyle = s; last = s }
        c.moveTo(l.at[j * 4], l.at[j * 4 + 1]); c.lineTo(l.at[j * 4 + 2], l.at[j * 4 + 3])
      }
      if (last) c.stroke()
    })
  }
}
