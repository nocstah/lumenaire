import { Leds, WAVE } from '@stage/leds'
import type { Look } from '@stage/look'
import { Painter } from '@stage/paint'
import { planCase, type CasePlan } from '@stage/plan'
import { Spring } from '@stage/room/rig'
import { hand, type Art } from './art'
import { WINDOW, type View } from './window'
import { ROLES, SCREENS } from './looks'
import { SiteScene } from './scene'
import { Screens } from './screens'
import { Words } from './words'

/** Where the case stands in the window (its middle, as parts of it), how tall it is, and from where it is seen.
    `px`, `py`: the point of the case that is in that middle, from its own middle. */
export interface Pose { x: number; y: number; s: number; yaw: number; pitch: number; px?: number; py?: number;
  /** Where the middle of the window is on the wall. Without it: beside the case, and clear of it. How much further off it is than it need be. How near the eye is to what it looks at. */ win?: number; aside?: number; near?: number;
  /** How dark the side with the words gets, when the case fills the page behind them; whether the plant is at its right, and the books at its left. */ hush?: number; plant?: number; books?: number }
/** What the case wears while a section is read. */
export interface Wear { look: Look; art: Art | null; /** What is outside the window. */ view?: View; spot?: string[] | null; /** How far the case is apart, 0 to 1. */ apart?: number; /** What time it is there, in minutes; without it the room is dark. */ clock?: number; /** Its light on what is read below it, in a small window. */ tint?: string; on?: boolean }
/** What a way has besides: `fix` is the point of the case that it goes straight at. `cut` tells apart two places that it goes between
    without passing what lies in the middle; `into` is how much of the page is the picture outside then, and `wide` how much of it is seen: 0 what the pump shows, 1 the whole window. */
interface Trip { fix?: [number, number]; cut?: number; into?: number; wide?: number }
/** The way of the eye through a section that stands still for a while: from 0 to 1. `beside` tells where the window is with a pose. */
export type Way = (t: number, beside: (p: Pose) => number) => Pose & Trip
interface Part { el: HTMLElement; top: number; h: number; wide: Pose; narrow: Pose; way?: Way; wear: Wear | null }

export const plan: CasePlan = planCase(ROLES as never, SCREENS as never)
export const NARROW = 900
/** How much of a small window the case keeps for itself. */
export const KEEPS = 0.44
/** Where the room ends there: a little lower, since it goes out softly. */
const FOOT = 0.485
const smooth = (t: number) => { const x = Math.max(0, Math.min(1, t)); return x * x * (3 - 2 * x) }
const between = (a: Pose, b: Pose, t: number): Required<Pose> => { const m = (p: number, q: number) => p + (q - p) * t; return { x: m(a.x, b.x), y: m(a.y, b.y), s: Math.exp(m(Math.log(a.s), Math.log(b.s))), yaw: m(a.yaw, b.yaw), pitch: m(a.pitch, b.pitch), px: m(a.px ?? 0, b.px ?? 0), py: m(a.py ?? 0, b.py ?? 0), win: m(a.win ?? 0, b.win ?? 0), near: m(a.near ?? 1, b.near ?? 1), hush: m(a.hush ?? 0, b.hush ?? 0), plant: m(a.plant ?? 1, b.plant ?? 1), books: m(a.books ?? 0, b.books ?? 0), aside: 0 } }

/** How light it is at a time of day, and how far the day has gone from sunrise to sunset. */
export function daylight(minutes: number) {
  const h = (minutes / 60) % 24, up = 6.6, down = 19.6, edge = (x: number) => smooth(x / 2.4)
  return { v: Math.min(edge(h - up), edge(down - h)), along: Math.max(0, Math.min(1, (h - up) / (down - up))) }
}
/** Whether this browser can draw the room. Without a graphics card it could, but far too slowly.
    It asks with the canvas that will be used, so that one context is made and not two. */
function hasDepth(c: HTMLCanvasElement) {
  const g = c.getContext('webgl2', { antialias: false, alpha: false, depth: false, stencil: false, powerPreference: 'default' }), x = g?.getExtension('WEBGL_debug_renderer_info')
  return !!g && !!(g.getExtension('EXT_color_buffer_float') || g.getExtension('EXT_color_buffer_half_float')) && !/swiftshader|llvmpipe|software|basic render/i.test(String(g.getParameter(x ? x.UNMASKED_RENDERER_WEBGL : g.RENDERER)))
}
const QUIET = '(prefers-reduced-motion: reduce)'
/** The one moment that is drawn for somebody who wants nothing to move. */
const STILL = 3

/** The one case of the page. Every section says what it wears and where it stands; this brings it there. */
export class Stage {
  readonly leds = new Leds(plan)
  readonly screens: Screens
  /** Whether there is a room to go through. Without it the case is a flat drawing, and stands still. */
  deep: boolean
  /** The lights, as the switch on the wall has them. */
  on = false
  active = ''
  narrow = false
  private scene: SiteScene | null = null
  private painter: Painter | null = null
  private canvas: HTMLCanvasElement
  private parts = new Map<string, Part>()
  private walls = new Map<HTMLElement, Words>()
  private at = { x: new Spring(.68, .68, 70, 17), y: new Spring(.5, .5, 70, 17), s: new Spring(0, 0, 70, 17), near: new Spring(1, 1, 70, 17), hush: new Spring(0, 0, 70, 17),
    /** What the eye looks at, from the point it goes straight at, in points of the page: so that point never slips away on the way in. */ px: new Spring(0, 0, 70, 17), py: new Spring(0, 0, 70, 17) }
  private fix: [number, number] = [0, 0]
  private day = new Spring(0, 0, 40, 13); private along = new Spring(.5, .5, 40, 13); private lit = new Spring(0, 0, 60, 16)
  private drag = { yaw: 0, pitch: 0, id: -1, x: 0, y: 0, t: 0, vx: 0, vy: 0 }
  private touch = { x: 0, y: 0, t: -1e9 }
  private worn: { look: Look | null; on: boolean; art: Art | null | undefined } = { look: null, on: false, art: undefined }
  private frame = { w: 1, h: 1, vh: 1 }
  private ratio = Math.min(1.5, devicePixelRatio || 1)
  private used = 0; private last = 0; private slow = 0; private seen = 0; private id = 0
  private darkAt = 0
  private tinted = ''
  private glued = false
  private into = new Spring(0, 0, 120, 22); private wide = new Spring(0, 0, 60, 16)
  private cutAt = 0
  private foot = -1
  private eased = false
  private still = matchMedia(QUIET)
  private heard = new Set<() => void>()
  private first = true
  private laidOut = 0
  private ends: (() => void)[] = []

  constructor(private host: HTMLElement, private probe: HTMLElement, private edge: HTMLElement) {
    this.canvas = this.sheet()
    let deep = hasDepth(this.canvas)
    if (deep) try { this.scene = new SiteScene(this.canvas, plan, this.leds, () => this.flat(), host.clientWidth < NARROW) } catch (e) { console.warn('The case is drawn flat:', e); deep = false }
    // What has been asked for depth can't be drawn on flat.
    if (!deep) { this.canvas.remove(); this.canvas = this.sheet() }
    this.deep = deep
    if (!deep) this.painter = new Painter(plan, this.leds)
    this.screens = new Screens(plan, this.scene?.feeds ?? null, () => { if (this.scene) this.scene.dirty = true })
    // The fans of a case are never quite at one speed.
    if (this.scene) this.scene.rpm = plan.fans.map((f, i) => 520 + ((i * 97) % 160) + (f.upright ? 60 : 0))
    const eyes = new ResizeObserver(() => this.measure()); eyes.observe(host); eyes.observe(document.body); this.ends.push(() => eyes.disconnect())
    this.listen(window, 'pointerdown', this.press, { capture: true }); this.listen(window, 'pointermove', this.move, { passive: true }); this.listen(window, 'pointerup', this.let); this.listen(window, 'pointercancel', this.let)
    for (const e of ['scroll', 'keydown'] as const) this.listen(window, e, this.use, { passive: true })
    this.listen(document, 'visibilitychange', () => { this.last = 0 })
    this.still.addEventListener('change', this.use); this.ends.push(() => this.still.removeEventListener('change', this.use))
    document.documentElement.classList.toggle('deep', deep); document.documentElement.classList.toggle('level', !deep)
    this.id = requestAnimationFrame(this.step)
  }
  private listen(on: EventTarget, name: string, f: (e: never) => void, o?: AddEventListenerOptions) { on.addEventListener(name, f as EventListener, o); this.ends.push(() => on.removeEventListener(name, f as EventListener, o)) }
  private sheet() { const c = document.createElement('canvas'); c.setAttribute('aria-hidden', 'true'); this.host.prepend(c); return c }
  private flat() {
    // The graphics card went away: the drawing without depth goes on where the room was.
    this.scene = null; this.canvas.remove(); this.canvas = this.sheet(); this.painter = new Painter(plan, this.leds)
    this.deep = false; document.documentElement.classList.remove('deep'); document.documentElement.classList.add('level'); this.canvas.className = 'flat'; this.measure(); this.say()
  }
  dispose() { cancelAnimationFrame(this.id); for (const f of this.ends) f(); for (const w of this.walls.values()) w.drop(); this.scene?.dispose(); this.canvas.remove() }

  // ---- what the page tells it
  subscribe = (f: () => void) => { this.heard.add(f); return () => { this.heard.delete(f) } }
  private say() { for (const f of this.heard) f() }
  section(id: string, el: HTMLElement, wide: Pose, narrow: Pose, way?: Way) {
    this.parts.set(id, { wear: null, ...this.parts.get(id), el, wide, narrow, way, top: 0, h: 0 }); this.measure()
    return () => { this.parts.delete(id) }
  }
  wear(id: string, w: Wear) { const p = this.parts.get(id); if (p) p.wear = w; this.used = performance.now() }
  /** A heading that is painted on the wall. */
  wall(el: HTMLElement) { this.walls.set(el, new Words(el)); this.measure(); return () => { const w = this.walls.get(el); if (w) { this.scene?.unhang(w); w.drop(); this.walls.delete(el) } } }
  light(on: boolean) {
    if (on === this.on) return
    this.on = on; this.darkAt = scrollY; this.used = performance.now()
    document.documentElement.classList.toggle('dark', !on); this.say()
  }
  /** The screens take their scene again, after a picture of the visitor's own. */
  again() { this.worn.art = undefined }
  get quiet() { return this.still.matches }
  pulse() { if (!this.quiet && this.on) this.leds.pulse(performance.now() / 1000, .5) }

  private use = () => { this.used = performance.now() }
  private press = (e: PointerEvent) => {
    this.use(); this.touch = { x: e.clientX, y: e.clientY, t: performance.now() }
    if (e.pointerType === 'touch' || e.button !== 0 || !this.holds(e)) return
    Object.assign(this.drag, { id: e.pointerId, x: e.clientX, y: e.clientY, t: e.timeStamp, vx: 0, vy: 0 }); e.preventDefault()
    document.documentElement.classList.add('turning')
  }
  /** Whether the pointer is on the case itself, and not on something to press or read in front of it. */
  private holds(e: PointerEvent) {
    if (!this.scene || !(e.target as HTMLElement).closest?.('main') || (e.target as HTMLElement).closest('a, button, input, p, li, h1, h2, h3, pre, label, dl, figure, [data-solid]')) return false
    const p = this.scene.under(e.clientX, e.clientY)
    return Math.abs(p.x) < plan.w * .52 && Math.abs(p.y) < plan.h * .52
  }
  private move = (e: PointerEvent) => {
    this.use()
    const d = this.drag, r = this.scene?.rig
    if (!r || e.pointerType === 'touch') return
    if (d.id !== e.pointerId) { r.lean((e.clientX / this.frame.w) * 2 - 1, (e.clientY / this.frame.vh) * 2 - 1); document.documentElement.classList.toggle('hold', this.holds(e)); return }
    const dx = e.clientX - d.x, dy = e.clientY - d.y, dt = Math.max(1, e.timeStamp - d.t) / 1000
    d.yaw = Math.max(-1.1, Math.min(1.1, d.yaw - dx * .0052)); d.pitch = Math.max(-.1, Math.min(.5, d.pitch + dy * .0042))
    Object.assign(d, { x: e.clientX, y: e.clientY, t: e.timeStamp, vx: (dx * .0052) / dt, vy: (dy * .0042) / dt })
  }
  private let = (e: PointerEvent) => {
    const d = this.drag
    if (d.id !== e.pointerId) return
    if (e.timeStamp - d.t < 80) { d.yaw = Math.max(-1, Math.min(1, d.yaw - d.vx * .16)); d.pitch = Math.max(-.08, Math.min(.45, d.pitch + d.vy * .16)) }
    d.id = -1; document.documentElement.classList.remove('turning')
  }

  // ---- the page, measured
  measure = () => {
    const w = this.host.clientWidth, h = this.host.clientHeight, vh = this.probe.clientHeight || h
    this.frame = { w, h, vh }; this.narrow = w < NARROW
    // No more points than a middling graphics card can light in time.
    if (!this.eased) this.ratio = Math.min(1.5, devicePixelRatio || 1, Math.sqrt(3.1e6 / Math.max(1, w * h)))
    // A page that is wide for its height has room for a wide window.
    if (this.scene) this.scene.window.h = this.narrow ? WINDOW.low : WINDOW.h
    if (this.scene) this.scene.window.w = Math.min(WINDOW.most, WINDOW.w + Math.max(0, w / this.unit - (this.narrow ? 1.1 : 1.62)) * 540)
    for (const p of this.parts.values()) { const r = p.el.getBoundingClientRect(); p.top = r.top + scrollY; p.h = r.height }
    // Painting letters takes a moment: once, when the page has come to rest.
    clearTimeout(this.laidOut); this.laidOut = window.setTimeout(this.paint, this.first ? 0 : 120)
  }
  private paint = () => {
    if (!this.scene) return
    const sharp = Math.min(3, Math.max(2, devicePixelRatio * 1.5))
    for (const [el, w] of this.walls) {
      const only = this.narrow && !el.closest('[data-tall]')
      if (only || !w.paint(sharp)) { this.scene.unhang(w); el.classList.remove('painted'); continue }
      this.scene.hang(w, w.tex!); el.classList.add('painted')
    }
    this.scene.dirty = true
  }
  repaint() { this.paint() }

  /** Where the page is: which section is read, and how the case stands on the way from one to the next. */
  private read(): Required<Pose> & Required<Trip> {
    const y = scrollY, vh = this.frame.vh, all = [...this.parts.entries()].sort((a, b) => a[1].top - b[1].top)
    const none: Required<Trip> = { fix: [0, 0], cut: 0, into: 0, wide: 0 }; let trip = none
    const beside = (q: Pose) => this.scene?.window.beside(q, plan) ?? 0, clear = (q: Pose): Pose => (q.win === undefined ? { ...q, win: beside(q) } : q)
    const pose = (p: Part): Pose => {
      const room = p.h - vh
      if (!p.way || this.narrow || !this.scene || this.still.matches || room < vh * .3) { if (p.way) p.el.style.removeProperty('--along'); return clear(this.narrow ? p.narrow : p.wide) }
      const t = Math.max(0, Math.min(1, (y - p.top) / room)), at = p.way(t, beside); trip = { ...none, fix: at.fix ?? none.fix, cut: at.cut ?? 0, into: at.into ?? 0, wide: at.wide ?? 0 }
      p.el.style.setProperty('--along', t.toFixed(3))
      return clear(at)
    }
    if (!all.length) return { ...between({ x: .5, y: .5, s: .8, yaw: 0, pitch: .06 }, { x: .5, y: .5, s: .8, yaw: 0, pitch: .06 }, 0), ...none }
    let now = all[0], out = between(pose(all[0][1]), pose(all[0][1]), 0)
    for (let i = 1; i < all.length; i++) {
      // In a small window the first look stays for as long as its strips are there to be pressed.
      const p = all[i][1], line = y + vh * (this.narrow ? (i === 1 ? .53 : .66) : .56)
      if (line >= p.top) now = all[i]
      // It moves while the edge between two sections goes up through the window, and stands still in between.
      const t = this.still.matches ? (line >= p.top ? 1 : 0) : smooth((y - (p.top - vh * .94)) / (vh * .72))
      if (t > 0) { trip = none; const to = pose(p); out = between(out, to, t) }
    }
    // The smallest of the large windows: a smaller case, clear of the words and of the switch.
    const tight = this.narrow ? 0 : Math.max(0, Math.min(1, (1240 - this.frame.w) / 300))
    if (tight) out = { ...out, s: out.s * (1 - .09 * tight), x: out.x - (out.x > .6 ? .014 * tight : 0) }
    // The flat drawing has no window, so the case has its room too.
    if (!this.scene && out.s < .7) out = { ...out, s: out.s * 1.22, x: this.narrow ? .5 : out.x > .6 ? out.x - .05 : out.x }
    // In a small window the case goes up with the first page, from the place that page has for it, until it is at the top.
    const spot = this.narrow ? this.parts.get('hero')?.el.querySelector<HTMLElement>('[data-spot]') : null
    this.glued = false
    if (spot) {
      const r = spot.getBoundingClientRect(), mid = (r.top + r.height / 2) / vh
      if (mid > out.y) { const k = Math.min(1, (mid - out.y) / Math.max(.01, mid + y / vh - out.y)); out = { ...out, y: mid, s: out.s + (Math.min(.92, (r.height / this.unit) * .82, this.fits()) - out.s) * k }; this.glued = true }
    }
    if (now[0] !== this.active) {
      this.active = now[0]; this.drag.yaw = this.drag.pitch = 0; this.say()
      // What is outside in the next section is there before you are.
      const next = all[all.indexOf(now) + 1]?.[1].wear?.view; if (next) setTimeout(() => this.scene?.window.soon(next), 900)
    }
    return { ...out, ...trip }
  }
  private spotOf(ids: string[]) {
    const all = [...plan.hits.filter((h) => ids.includes(h.id)), ...plan.screens.filter((s) => ids.includes(s.role))]
    if (!all.length) return null
    const x0 = Math.min(...all.map((b) => b.x)), y0 = Math.min(...all.map((b) => b.y)), x1 = Math.max(...all.map((b) => b.x + b.w)), y1 = Math.max(...all.map((b) => b.y + b.h))
    return { x: (x0 + x1) / 2 - plan.w / 2, y: (y0 + y1) / 2 - plan.h / 2, w: x1 - x0, h: y1 - y0 }
  }

  /** How tall the case may be, so that there is room for the window beside it. */
  private fits() { return ((this.frame.w * .98) / this.unit) * ((plan.h * 1.07) / (plan.w + (this.scene?.window.w ?? 0) * 1.52 + 90)) }
  /** What a height of 1 is, in points of the window. */
  private get unit() { const f = this.frame; return this.narrow ? Math.min(f.vh * KEEPS, f.w * 1.06) : Math.min(f.vh, f.w * .625) }

  private step = (ms: number) => {
    this.id = requestAnimationFrame(this.step)
    const still = this.still.matches, t = ms / 1000, s = this.scene, busy = this.leds.changing(t) || !!s?.dirty || !!s?.fading
    // Nobody at it: half the frames will do.
    const calm = !busy && ms - this.used > 6000, dt = this.last ? Math.min(.1, (ms - this.last) / 1000) : 0
    if (this.last && ms - this.last < (this.painter ? 45 : calm ? 30 : 7)) return
    if (still && !busy && ms - this.used > 500) return
    const f = this.frame, y = scrollY, p = this.read(), wear = this.parts.get(this.active)?.wear ?? null
    if (this.first && f.w > 1) { this.first = false; this.at.x.jump(p.x); this.at.y.jump(p.y); this.at.s.jump(Math.log(p.s)); this.at.near.jump(p.near); this.at.px.jump(p.px * p.s); this.at.py.jump(p.py * p.s); if (s) { s.rig.yaw.jump(p.yaw - .5); s.rig.pitch.jump(p.pitch); s.window.x.jump(p.win) } }
    // Reading on puts the lights back on.
    if (!this.on && this.worn.on === false && this.worn.look && Math.abs(y - this.darkAt) > f.vh * .3) this.light(true)
    const on = this.on && (wear?.on ?? true)
    if (wear && (wear.look !== this.worn.look || on !== this.worn.on)) {
      const from = ms - this.touch.t < 1200 && s ? s.under(this.touch.x, this.touch.y) : null
      const o = from ? { x: Math.max(-40, Math.min(plan.w + 40, from.x + plan.w / 2)), y: Math.max(0, Math.min(plan.h, from.y + plan.h / 2)) } : undefined
      this.leds.set(wear.look, on ? 1 : 0, still || !this.worn.look ? 0 : WAVE * (on === this.worn.on ? 1 : .55), still ? STILL - 1 : t, o)
      if (s) s.dirty = true
    }
    if (wear?.tint && wear.tint !== this.tinted) document.documentElement.style.setProperty('--glow', (this.tinted = wear.tint))
    const art = on ? (wear?.art ?? null) : null
    if (wear && art !== this.worn.art) void this.screens.show(art, t)
    if (wear) this.worn = { look: wear.look, on, art }
    void s?.window.show(wear?.view)
    // For somebody who wants nothing to move they stand still, but for the time they show.
    const hour = wear?.clock ?? null, told = still && hour !== hand.at; hand.at = hour
    this.screens.step(t, told ? 0 : still ? 1e9 : this.narrow ? .07 : .045)
    if (told && s) s.dirty = true

    // ---- the eye
    const a = this.at, move = (q: Spring, to: number) => { q.to = to; if (still) q.jump(); else q.step(dt) }
    this.through(p, s, still, dt)
    // It waits before a cut until there is only the picture to see.
    if (!this.held) { this.straight(p.fix); move(a.x, p.x); move(a.near, p.near); move(a.hush, p.hush); move(a.px, (p.px - p.fix[0]) * p.s); move(a.py, (p.py - p.fix[1]) * p.s); move(a.s, Math.log(p.s)); if (this.glued) a.y.jump(p.y); else move(a.y, p.y) }
    move(this.lit, on ? 1 : 0)
    const sky = wear?.clock === undefined ? null : daylight(wear.clock)
    move(this.day, sky?.v ?? 0); if (sky) move(this.along, sky.along)
    // In a small window the case has the top, and what is read goes by under it.
    const stick = f.vh * FOOT, hero = this.parts.get('hero'), foot = this.narrow && hero ? Math.max(stick, hero.top + hero.h - y) : f.h
    if (this.narrow && foot !== this.foot) { this.foot = foot; this.host.style.setProperty('--foot', `${foot}px`); this.edge.style.transform = `translateY(${foot}px)` }
    const high = Math.exp(a.s.x) * this.unit
    const cx = a.x.x * f.w, cy = a.y.x * f.vh
    if (this.painter) { this.draw2(t, cx, cy, high, p, still, dt); this.last = ms; return }
    if (!s) return
    const r = s.rig, spot = wear?.spot ? this.spotOf(wear.spot) : null
    if (!this.held) { r.yaw.to = p.yaw + this.drag.yaw; r.pitch.to = p.pitch + this.drag.pitch }
    r.x.jump(this.fix[0] + a.px.x / Math.exp(a.s.x)); r.y.jump(this.fix[1] + a.py.x / Math.exp(a.s.x))
    if (spot) r.spot = spot
    r.dim.to = spot && on ? 1 : 0
    const moving = r.step(dt, still)
    s.apart.step(this.narrow && !spot ? 0 : wear?.apart ?? 0, wear?.spot ?? null, dt, still)
    if (!this.held) s.window.x.to = p.win
    s.near = a.near.x; s.hush(Math.max(0, a.hush.x), p.x < .5); s.things.show(p.plant, p.books)
    s.day(Math.max(0, this.day.x), this.along.x); s.lit(this.lit.x); s.room(dt, still)
    s.resize({ w: f.w, h: f.h, ratio: this.ratio, box: { x: cx - f.w * 2, y: cy - high / 2, w: f.w * 4, h: high }, head: 0, foot: 0 })
    // The pump is only measured while the eye goes straight at it.
    if (this.into.x > .001) { if (!this.cutAt) { if (this.fix[0]) s.enter() } else s.look(Math.max(0, Math.min(1, this.wide.x))) }
    this.pace(ms, busy || moving)
    this.last = ms
    s.draw(still ? STILL : t, dt, !still && dt > 0)
  }
  /** The point that the eye goes straight at is another one: the eye itself stays where it is. */
  private straight(to: [number, number]) {
    const { px, py, s } = this.at, z = Math.exp(s.x), was = this.fix
    if (to[0] === was[0] && to[1] === was[1]) return
    this.fix = to
    for (const [q, i] of [[px, 0], [py, 1]] as const) { const d = (was[i] - to[i]) * z; q.x += d; q.v += d * s.v }
  }
  private held = false
  /** Into a screen and out of the window. The eye goes from one to the other while there is only the picture to see. */
  private through(p: Required<Pose> & Required<Trip>, s: SiteScene | null, still: boolean, dt: number) {
    this.held = false
    if (!s) return
    const { into, wide } = this, cut = p.cut !== this.cutAt, pass = cut && p.into > .05
    into.to = pass ? 1 : p.into; if (still) into.jump(0); else into.step(dt)
    if (cut && (!pass || into.x > .97)) {
      this.cutAt = p.cut
      if (pass) { const a = this.at, r = s.rig; this.straight(p.fix); a.x.jump(p.x); a.y.jump(p.y); a.s.jump(Math.log(p.s)); a.near.jump(p.near); a.hush.jump(p.hush); a.px.jump((p.px - p.fix[0]) * p.s); a.py.jump((p.py - p.fix[1]) * p.s); r.yaw.jump(p.yaw); r.pitch.jump(p.pitch); s.window.x.jump(p.win) }
    } else this.held = pass
    wide.to = this.cutAt ? p.wide : 0; if (still || !this.cutAt) wide.jump(); else wide.step(dt)
    s.into.value = Math.max(0, Math.min(1, into.x)); s.glare.value = (1 - Math.max(0, Math.min(1, wide.x * 1.25))) * Math.max(0, Math.min(1, this.lit.x))
  }
  /** Too much for this graphics card: fewer points. */
  private pace(ms: number, busy: boolean) {
    if (!this.last || ms - this.last > 200 || ms - this.used > 5000 || document.hidden) return
    this.slow += ms - this.last; this.seen++
    if (this.seen < 50) return
    const each = this.slow / this.seen
    this.slow = this.seen = 0
    if (each > 24 && this.ratio > .55 && !(busy && each < 28)) { this.ratio = Math.max(.5, this.ratio * .8); this.eased = true }
  }
  private draw2(t: number, cx: number, cy: number, high: number, p: Required<Pose>, still: boolean, dt: number) {
    const k = high / (plan.h * 1.07), sharp = Math.min(2, devicePixelRatio || 1) * Math.min(1, 1000 / high), c = this.canvas
    void dt
    this.painter!.draw(c, Math.max(.2, Math.round(k * sharp * 20) / 20), still ? STILL : t)
    const g = c.getContext('2d')!, z = c.width / plan.w
    g.setTransform(z, 0, 0, z, 0, 0)
    for (const q of plan.screens) { const i = this.screens.picture(q.role); if (!i || !this.worn.on) continue; g.save(); g.beginPath(); g.roundRect(q.x, q.y, q.w, q.h, q.r); g.clip(); const m = Math.max(q.w / i.width, q.h / i.height); g.drawImage(i, q.x + q.w / 2 - (i.width * m) / 2, q.y + q.h / 2 - (i.height * m) / 2, i.width * m, i.height * m); g.restore() }
    c.className = 'flat'; c.style.width = `${plan.w * k}px`; c.style.height = `${plan.h * k}px`; c.style.transform = `translate(${cx - (plan.w / 2 + p.px) * k}px, ${cy - (plan.h / 2 + p.py) * k}px)`
  }
}
