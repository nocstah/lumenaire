import * as Format from '@js/Format.js'
import type { App } from './app'
import { now, Timer } from './store'
import type { Json } from './types'

export type Which = 'night' | 'morning'
/** `wake`: lights that are off come on for the morning. */
export interface Change { theme?: string; from?: string; to?: string; wake?: 'on' | 'off' }

/** The night theme or the morning theme and its hours, from here to the engine. They are only
 *  written down: the case changes when the hours begin. */
export class Hours {
  error = ''
  private waiting: Change = {}
  /** What was chosen here, until a look at the engine that began after it was written down. */
  private want: Change = {}
  private at = 0
  private sending = 0
  private soon = new Timer(500, () => this.send())
  /** Whoever wants to know when it is written down. */
  private told: ((ok: boolean) => void) | null = null
  constructor(private app: App, readonly which: Which) {}

  /** The status, with what was chosen here in it. */
  over(s: Json): Json {
    const w = this.want
    if (!Object.keys(w).length) return s
    if (!this.soon.running && !this.sending && this.app.engine.readFrom > this.at) { this.want = {}; return s }
    if (this.which === 'morning')
      return { ...s, schedule: { enabled: false, ...s.schedule, morning: { enabled: false, wake: true, ...s.schedule?.morning, ...(w.theme && { theme: w.theme }), ...(w.from && { start: w.from }), ...(w.to && { end: w.to }), ...(w.wake && { wake: w.wake === 'on' }) } } }
    return { ...s, schedule: { enabled: false, night_start: '23:00', night_end: '07:00', ...s.schedule, ...(w.theme && { night_theme: w.theme }), ...(w.from && { night_start: w.from }), ...(w.to && { night_end: w.to }) } }
  }
  set(o: Change) {
    Object.assign(this.waiting, o)
    Object.assign(this.want, o)
    this.error = ''
    this.soon.restart()
    if (this.app.engine.status) this.app.engine.status = this.over(this.app.engine.status)
    this.app.changed()
  }
  /** The same, and turned on: only once it is written down, which waits for a change that is running. */
  async use(o: Change): Promise<boolean> {
    this.set(Object.fromEntries(Object.entries(o).filter(([, v]) => v)))
    this.soon.stop()
    this.told?.(false)
    const written = new Promise<boolean>((told) => { this.told = told })
    void this.send()
    if (!(await written)) return false
    await this.app.schedule(true, this.which)
    return true
  }
  private async send() {
    const o = this.waiting, told = this.told, night = this.which === 'night'
    this.waiting = {}; this.told = null
    this.sending += 1
    const a = await this.app.link.run(['schedule', ...(night ? ['set'] : ['morning', 'set']), ...Object.entries(o).flatMap(([k, v]) => [night && k === 'theme' ? '--night' : `--${k}`, v]), '--json'])
    this.sending -= 1
    this.at = now()
    if (a.code !== 0 && a.code !== 75) this.want = { ...this.waiting }
    if (a.code === 75) { this.waiting = { ...o, ...this.waiting }; this.error = 'A change is running. This is saved when it finishes.'; this.soon.restart() }
    else this.error = a.code === 0 ? '' : /same time/.test(a.err) ? `The ${this.which} can't start and end at the same time.` : /longer than 12 hours/.test(a.err) ? "That isn't saved. A morning can last 12 hours at most."
      : `That isn't saved. ${Format.cleanError(a.err).replace(/^(pc-lights|lumenaire): /, '')}.`
    if (!this.soon.running) this.app.statusSoon()
    this.app.changed()
    if (a.code !== 75) told?.(a.code === 0)
    else if (this.told) told?.(false)
    else this.told = told
  }
}
