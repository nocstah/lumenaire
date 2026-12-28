import * as Effects from '@js/Effects.js'
import { STILL, type Glow, type Look } from './look'
import type { CasePlan, Line } from './plan'

type RGB = [number, number, number]
const byte = (h: string, i: number) => parseInt(h.slice(i, i + 2), 16) || 0
const rgb = (h: string): RGB => { const s = h[0] === '#' ? h.slice(1) : h; return [byte(s, 0), byte(s, 2), byte(s, 4)] }
const ease = (t: number) => (t <= 0 ? 0 : t >= 1 ? 1 : t * t * (3 - 2 * t))
const frac = (t: number) => t - Math.floor(t)

// ---- colours of the LEDs
/** LEDs are bright in a dark case, and a drawing is not: dim colours are lifted, their hue kept. */
function lift(out: Float32Array, i: number, r: number, g: number, b: number, k = 1) {
  const m = Math.max(r, g, b) / 255
  const f = m > 0 ? (Math.pow(m, 0.72) / m) * k : 0
  out[i] = r * f; out[i + 1] = g * f; out[i + 2] = b * f
}
/** What a light built into the device does roughly look like: pulses that run along it. */
function mode(out: Float32Array, l: Line, colors: string[], name: string, speed: number, reverse: boolean, t: number) {
  const s = t * (0.12 + speed * 0.09) * (reverse ? -1 : 1)
  if (/^Rainbow/.test(name) || !colors.length) {
    for (let i = 0; i < l.n; i++) {
      const h = frac((l.from + i) / l.of - s * 0.5) * 6, x = 255 * (1 - Math.abs((h % 2) - 1)), k = Math.floor(h)
      const c: RGB = [[255, x, 0], [x, 255, 0], [0, 255, x], [0, x, 255], [x, 0, 255], [255, 0, x]][k] as RGB
      lift(out, i * 3, c[0], c[1], c[2], name === 'Off' ? 0 : 1)
    }
    return
  }
  const own = rgb(colors[l.copy % colors.length]), next = rgb(colors[(l.copy + 1) % colors.length]), still = STILL.has(name)
  for (let i = 0; i < l.n; i++) {
    const x = (l.from + i) / l.of
    const wave = still ? 1 : frac(x * 1.5 - s + l.copy * 0.381)                      // a soft tail behind a bright head
    const v = still ? 1 : 0.22 + 0.78 * wave * wave * ease((1 - wave) / 0.08), f = still ? 0 : 0.35 * (0.5 + 0.5 * Math.sin((x + s * 0.4) * 6.283))
    lift(out, i * 3, own[0] + (next[0] - own[0]) * f, own[1] + (next[1] - own[1]) * f, own[2] + (next[2] - own[2]) * f, name === 'Off' ? 0 : v)
  }
}
function fill(out: Float32Array, l: Line, g: Glow, t: number, perStick: boolean) {
  const flat = (h: string | undefined) => { const c = rgb(h ?? '000000'); for (let i = 0; i < l.n; i++) lift(out, i * 3, c[0], c[1], c[2]) }
  const row = (cs: string[], at: number) => { for (let i = 0; i < l.n; i++) { const c = rgb(cs[(at + i) % cs.length]); lift(out, i * 3, c[0], c[1], c[2]) } }
  if (g.type === 'still' || (g.type === 'gradient' && g.colors.length < 2)) flat(g.colors[0])
  else if (g.type === 'fans') flat(g.colors[Math.floor(l.from / 13) % g.colors.length])
  else if (g.type === 'gradient') {
    // Still, a fan shows all of it, and so does a stick that stands alone.
    const fan = g.bar !== 'all' || l.bar !== 'all', n = fan ? 13 : perStick ? l.n : l.of, closed = l.role.endsWith('ring') || l.role === 'pump.ring'
    row(Effects.gradient(g.colors, n, closed, g.reverse, g.blend), fan ? l.from % 13 : perStick ? 0 : l.from)
  } else if (g.type === 'effect') {
    const turn = g.effect === 'ember' || g.effect === 'rain' ? 8 * l.copy : l.of === l.n && (g.effect === 'drift' || g.effect === 'sea') && Number(g.spread) > 0 ? l.copy : 0
    row(Effects.strip(g, l.of, frac(t / Math.max(1, g.period))), l.from + (l.role === 'ram' ? 0 : turn))
  } else if (g.type === 'strands') { const s = g.strands?.[l.copy % Math.max(1, g.strands.length)]; mode(out, { ...l, copy: 0 }, s?.colors ?? [], s?.mode ?? 'Off', s?.speed ?? 2, !!s?.reverse, t) }
  else mode(out, l, g.colors, g.mode ?? 'Static', g.speed ?? 2, !!g.reverse, t)
}

// ---- all of them, over time
/** Seconds a new look takes to run through the whole case. */
export const WAVE = 0.75
/** What every LED shows now: the look, the way to it from the one before, and the wave that brings it. */
export class Leds {
  /** 0 to 255 for red, green and blue of each LED of each line, and how much brighter it is while a wave passes it. */
  readonly now: Float32Array[] = []
  readonly crest: Float32Array[] = []
  private was: Float32Array[] = []
  private gap: Float32Array[] = []
  private far = 1
  private from = -9
  private wave = 0
  private beat = -9
  private loud = 1
  private look: Look = {}
  private level = 1

  constructor(readonly plan: CasePlan) {
    for (const l of plan.lines) {
      this.now.push(new Float32Array(l.n * 3)); this.was.push(new Float32Array(l.n * 3)); this.crest.push(new Float32Array(l.n)); this.gap.push(new Float32Array(l.n))
    }
    this.start(plan.centre)
  }
  private start(o: { x: number; y: number }) {
    this.far = 1
    this.plan.lines.forEach((l, i) => { for (let j = 0; j < l.n; j++) { const d = Math.hypot(l.at[j * 4] - o.x, l.at[j * 4 + 1] - o.y); this.gap[i][j] = d; if (d > this.far) this.far = d } })
  }
  /** A new look: a wave from `origin` for another theme (`wave`, in seconds), a short fade for an edit. */
  set(l: Look, level: number, wave: number, t: number, origin = this.plan.centre) {
    this.was.forEach((w, i) => w.set(this.now[i]))
    if (wave) this.start(origin)
    this.look = l; this.level = level; this.from = t; this.wave = wave
  }
  /** One bright ring through what is there: quiet while a change is under way, full when the case has taken it on. */
  pulse(t: number, loud = 1) { this.start(this.plan.centre); this.beat = t; this.loud = loud }
  changing(t: number) { return t - this.from < this.wave * 1.25 + 0.4 || t - this.beat < 1.9 }
  get dark() { return this.level === 0 }

  step(t: number) {
    const age = t - this.from, beat = t - this.beat, rides = this.wave > 0 && this.level > 0 && age < this.wave * 1.25 + 0.4, beats = beat < 1.9
    this.plan.lines.forEach((l, i) => {
      const o = this.now[i], w = this.was[i], c = this.crest[i], d = this.gap[i], r = this.look[l.role], g = r?.glows.find((x) => x.bar === l.bar) ?? r?.glows.find((x) => x.bar === 'all') ?? r?.glows[0]
      if (!g || this.level === 0) o.fill(0)
      else fill(o, l, g, t, !!r.perStick)
      for (let j = 0; j < l.n; j++) {
        const late = age - (this.wave * d[j]) / this.far, f = ease(late / (this.wave ? 0.22 : 0.3)), k = j * 3
        // Two far colours would meet in white: the wave goes through a dimmer moment instead.
        if (f < 1) { const dim = this.wave ? 1 - 2.2 * f * (1 - f) : 1; for (let q = k; q < k + 3; q++) o[q] = (w[q] + (o[q] - w[q]) * f) * dim }
        c[j] = 1 + (rides && late > 0 ? 1.5 * Math.exp(-(((late - 0.2) / 0.11) ** 2)) : 0) + (beats ? 1.9 * this.loud * Math.exp(-(((beat - 0.15 - (1.1 * d[j]) / this.far) / 0.13) ** 2)) : 0)
      }
    })
  }
}
