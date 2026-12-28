/** A number on a spring: it goes where it should, and can be sent elsewhere on the way. */
export class Spring {
  v = 0
  constructor(public x: number, public to = x, private stiff = 90, private damp = 19) {}
  step(dt: number) { for (let left = Math.min(dt, 0.1); left > 0; left -= 0.008) { const h = Math.min(left, 0.008); this.v += ((this.to - this.x) * this.stiff - this.v * this.damp) * h; this.x += this.v * h } return this.x }
  jump(x = this.to) { this.x = this.to = x; this.v = 0 }
  get still() { return Math.abs(this.to - this.x) < 1e-3 * Math.max(1, Math.abs(this.to)) && Math.abs(this.v) < 1e-3 * Math.max(1, Math.abs(this.to)) }
}
export interface Spot { x: number; y: number; w: number; h: number }

export const REST = { yaw: -0.15, pitch: 0.065 }
const MOST = { yaw: 0.95, low: -0.06, high: 0.62 }
/** The eye: where it stands round the case, how close, and what it looks at. */
export class Rig {
  yaw = new Spring(REST.yaw); pitch = new Spring(REST.pitch); zoom = new Spring(1); x = new Spring(0); y = new Spring(0)
  /** The pointer, -1 to 1 over the stage: the case leans a little towards it. */
  leanX = new Spring(0, 0, 40, 13); leanY = new Spring(0, 0, 40, 13)
  dim = new Spring(0, 0, 70, 17)
  spot: Spot | null = null
  private turned = { yaw: REST.yaw, pitch: REST.pitch }
  private own = 1
  private near = false
  private wait: ReturnType<typeof setTimeout> | null = null
  private pan = { x: 0, y: 0 }

  constructor(private size: { w: number; h: number }) {}
  lean(x: number, y: number) { this.leanX.to = x; this.leanY.to = y }
  turn(dx: number, dy: number) {
    // Past the end it gets heavier, and comes back when you let go.
    const t = this.turned, over = (v: number, lo: number, hi: number) => (v < lo ? lo - (lo - v) * 0.35 : v > hi ? hi + (v - hi) * 0.35 : v)
    t.yaw -= dx; t.pitch += dy
    this.yaw.to = over(t.yaw, -MOST.yaw, MOST.yaw); this.pitch.to = over(t.pitch, MOST.low, MOST.high)
  }
  /** Let go, with the speed it had. */
  release(vx = 0, vy = 0) {
    const t = this.turned
    t.yaw = Math.max(-MOST.yaw, Math.min(MOST.yaw, t.yaw - vx * 0.16)); t.pitch = Math.max(MOST.low, Math.min(MOST.high, t.pitch + vy * 0.16))
    this.yaw.to = t.yaw; this.pitch.to = t.pitch
  }
  /** Closer to the place under the pointer (in the plan, from its middle). */
  closer(by: number, at: { x: number; y: number }) {
    const z = Math.max(1, Math.min(3.2, this.own * by)), k = 1 - this.own / z
    if (z === 1) this.pan = { x: 0, y: 0 }
    else { this.pan.x += (at.x - this.pan.x) * k; this.pan.y += (at.y - this.pan.y) * k }
    this.own = z; this.aim()
  }
  /** The rest goes dark for a moment, so that you see which part it is, and then comes back as far as you need it to judge the whole. */
  focus(s: Spot | null) {
    if (this.wait) clearTimeout(this.wait)
    if (s) { this.own = 1; this.pan = { x: 0, y: 0 }; this.spot = s; this.wait = setTimeout(() => { this.dim.to = 0.4 }, 1300) }
    this.dim.to = s ? 1 : 0; this.near = !!s; this.aim()
  }
  private aim() {
    const s = this.spot, w = this.size
    if (!s || !this.near || this.own > 1) { this.zoom.to = this.own; this.x.to = this.pan.x; this.y.to = this.pan.y; return }
    // Near enough to work on it, with what is around it still in view.
    const z = Math.max(1, Math.min(1.16, 0.62 * Math.min(w.w / s.w, w.h / s.h)))
    this.zoom.to = z; this.x.to = s.x * (1 - 1 / z) * 0.8; this.y.to = s.y * (1 - 1 / z) * 0.8
  }
  get away() { return Math.abs(this.yaw.to - REST.yaw) > 0.05 || Math.abs(this.pitch.to - REST.pitch) > 0.05 || this.own > 1.02 }
  home() { this.turned = { ...REST }; this.yaw.to = REST.yaw; this.pitch.to = REST.pitch; this.own = 1; this.pan = { x: 0, y: 0 }; this.aim() }
  private get all() { return [this.yaw, this.pitch, this.zoom, this.x, this.y, this.leanX, this.leanY, this.dim] }
  /** False once everything has come to rest. */
  step(dt: number, still: boolean) {
    if (still) { this.leanX.jump(0); this.leanY.jump(0); for (const s of [this.zoom, this.x, this.y, this.dim, this.yaw, this.pitch]) s.jump(); return false }
    let on = false
    for (const s of this.all) if (!s.still) { s.step(dt); on = true } else if (s.x !== s.to) s.jump()
    return on
  }
  get eye() { return { yaw: this.yaw.x + this.leanX.x * 0.085, pitch: this.pitch.x + this.leanY.x * 0.05 } }
}
