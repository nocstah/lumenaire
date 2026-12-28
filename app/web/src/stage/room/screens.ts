import { LinearFilter, LinearMipmapLinearFilter, Texture, VideoTexture } from 'three'

export interface Shows { src: string; poster: string; video: boolean }
const black = () => { const c = document.createElement('canvas'); c.width = c.height = 2; const t = new Texture(c); t.needsUpdate = true; return t }
const same = (a: Shows | null, b: Shows | null) => (a && (a.src || a.poster)) === (b && (b.src || b.poster))
interface Side { tex: Texture; aspect: number; lit: number; end?: () => void; film?: HTMLVideoElement }

/** One screen's picture. What it shows stays until the next one has loaded, and then fades over to it. */
export class Feed {
  a: Side = { tex: black(), aspect: 1, lit: 0 }
  b: Side = this.a
  /** 0 is `a`, 1 is `b`. */
  mix = 1
  private wants: Shows | null | undefined
  private turn = 0
  private play = true

  constructor(readonly aspect: number, private changed: () => void) {}
  show(m: Shows | null | undefined, film: boolean) {
    if (m === undefined || (this.wants !== undefined && same(this.wants ?? null, m))) return
    this.wants = m
    const id = ++this.turn, done = (s: Side) => { if (id !== this.turn) { s.end?.(); return } this.take(s) }
    if (!m) { done({ tex: black(), aspect: 1, lit: 0 }); return }
    if (m.video && film) {
      if (m.poster) this.image(m.poster, done)
      const v = document.createElement('video')
      Object.assign(v, { muted: true, loop: true, playsInline: true, preload: 'auto', src: m.src })
      v.addEventListener('loadeddata', () => {
        const t = this.soft(new VideoTexture(v))
        done({ tex: t, aspect: v.videoWidth / v.videoHeight || 1, lit: 1, film: v, end: () => { v.pause(); v.removeAttribute('src'); v.load(); t.dispose() } })
        if (this.play) void v.play().catch(() => {})
      }, { once: true })
      v.addEventListener('error', () => { if (id === this.turn && !m.poster) this.image('', done) })
    } else this.image(m.poster || (m.video ? '' : m.src), done)
  }
  private soft<T extends Texture>(t: T) { t.generateMipmaps = true; t.minFilter = LinearMipmapLinearFilter; t.magFilter = LinearFilter; t.anisotropy = 4; return t }
  private image(src: string, done: (s: Side) => void) {
    const none = () => done({ tex: black(), aspect: 1, lit: 0 })
    if (!src) { none(); return }
    const i = new Image()
    i.onload = () => { const t = this.soft(new Texture(i)); t.needsUpdate = true; done({ tex: t, aspect: i.naturalWidth / i.naturalHeight || 1, lit: 1, end: () => t.dispose() }) }
    i.onerror = none
    i.src = src
  }
  private take(s: Side) {
    if (this.a !== this.b) this.a.end?.()
    this.a = this.b; this.b = s; this.mix = 0
    this.changed()
  }
  /** True while it fades. */
  step(dt: number) {
    if (this.mix >= 1) return false
    this.mix = Math.min(1, this.mix + dt / 0.45)
    if (this.mix === 1 && this.a !== this.b) { this.a.end?.(); this.a = this.b }
    return true
  }
  run(on: boolean) { this.play = on; const v = this.b.film; if (v) { if (on) void v.play().catch(() => {}); else v.pause() } }
  get films() { return !!this.b.film && this.play }
  end() { this.turn++; for (const s of new Set([this.a, this.b])) { s.end?.(); s.tex.dispose() } }
  /** How much of the picture fits, as `object-fit: cover` does. */
  fit(s: Side): [number, number] { return s.aspect > this.aspect ? [this.aspect / s.aspect, 1] : [1, s.aspect / this.aspect] }
}
