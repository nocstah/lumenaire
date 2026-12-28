import { CanvasTexture, LinearFilter, LinearMipmapLinearFilter } from 'three'
import type { CasePlan } from '@stage/plan'
import type { Feed } from '@stage/room/screens'
import { play, type Art, type Glass, type Play } from './art'

const SIZE = { fan: [176, 176], pump: [642, 303], main: [1340, 276] } as const
const kindOf = (role: string): Glass['kind'] => (role === 'screen.main' ? 'main' : role === 'screen.pump' ? 'pump' : 'fan')
type Side = Feed['a']

/** The seven screens. Each has a canvas that is drawn a few times a second and handed to the case as its picture. */
export class Screens {
  private all: { q: Glass; canvas: HTMLCanvasElement; play: Play | null; side: Side | null; own: string }[]
  private shown = ''
  private turn = 0
  private last = 0
  constructor(plan: CasePlan, private feeds: Map<string, Feed> | null, private changed: () => void) {
    this.all = plan.screens.map((s, i) => { const kind = kindOf(s.role), [w, h] = SIZE[kind]; return { q: { role: s.role, kind, w, h, seed: i + 1 }, canvas: this.blank(w, h), play: null, side: null, own: '' } })
  }
  private blank(w: number, h: number) { const c = document.createElement('canvas'); c.width = w; c.height = h; return c }
  picture(role: string) { return this.all.find((s) => s.q.role === role)?.canvas ?? null }

  /** Another scene on all of them; null is black. */
  async show(a: Art | null, now: number) {
    const key = a ? `${a.kind} ${a.id} ${a.colours.join()}` : ''
    if (key === this.shown) return
    this.shown = key
    const turn = ++this.turn, made = await Promise.all(this.all.map((s) => (a ? play(a, s.q).catch(() => null) : null)))
    if (turn !== this.turn) return
    this.all.forEach((s, i) => {
      if (s.own) return
      // On a canvas of its own, so that it can fade over from the one before.
      s.canvas = this.blank(s.q.w, s.q.h); s.play = made[i]
      s.play?.(s.canvas.getContext('2d')!, now)
      this.hand(s, !!a)
    })
    this.changed()
  }
  private hand(s: (typeof this.all)[number], lit: boolean) {
    const f = this.feeds?.get(s.q.role)
    if (!f) return
    const t = new CanvasTexture(s.canvas); t.generateMipmaps = true; t.minFilter = LinearMipmapLinearFilter; t.magFilter = LinearFilter; t.anisotropy = 4
    if (f.a !== f.b) f.a.end?.()
    f.a = f.b; f.b = s.side = { tex: t, aspect: s.q.w / s.q.h, lit: lit ? 1 : 0, end: () => t.dispose() }; f.mix = 0
  }
  /** A picture or video of the visitor's own, on one screen. It never leaves the browser. */
  mine(role: string, src: string, video: boolean) {
    const s = this.all.find((x) => x.q.role === role), f = this.feeds?.get(role)
    if (!s || !f) return
    s.own = src; s.side = null; s.play = null
    f.show({ src, poster: '', video }, true); this.changed()
  }
  get hasMine() { return this.all.some((s) => s.own) }
  back() { for (const s of this.all) s.own = ''; this.shown = '-' }
  /** `each`: how long a picture stands, in seconds. */
  step(t: number, each = .05) {
    if (t - this.last < each) return
    this.last = t
    for (const s of this.all) if (s.play) { s.play(s.canvas.getContext('2d')!, t); if (s.side) s.side.tex.needsUpdate = true }
  }
}
