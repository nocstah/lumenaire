import * as Format from '@js/Format.js'
import { reply } from './api'
import type { App } from './app'
import { now, Timer } from './store'
import { ended, type Sun } from './sun'
import type { Json } from './types'

/** A time of the day as the engine has it, with a theme of its own. `wake`: lights that are off come on for it. An end that
 *  goes by the sun has its rule in `start_sun` or `end_sun` ("sunset+30"), and `start` and `end` are today's. `today` is
 *  false when it has no hours today: the sun is past its other end. */
export interface Time { id: string; name: string; icon: string; theme: string; start: string; end: string; enabled: boolean; wake: boolean; start_sun?: string; end_sun?: string; today?: boolean }
/** `from` and `to` are HH:MM, or a rule of the sun. */
export interface Change { theme?: string; from?: string; to?: string; wake?: 'on' | 'off'; name?: string; icon?: string }
/** The ones that have a name already. The engine knows their hours. */
export const PRESETS = [
  { id: 'morning', name: 'Morning', text: 'One to wake up to, with the lights on.' },
  { id: 'midday', name: 'Midday', text: 'Something bright for the middle of the day.' },
  { id: 'afternoon', name: 'Afternoon', text: 'For the hours after lunch.' },
  { id: 'twilight', name: 'Twilight', text: 'For the evening, when it gets dark outside.' },
  { id: 'night', name: 'Night', text: 'A darker or dimmer one, for when the case should be quiet.' },
] as const
/** The engine takes no more of them. */
export const MOST = 6

const preset = (t: { id: string; name: string }) => PRESETS.find((p) => p.id === t.id && p.name === t.name)
/** "your night theme", but "your Game night theme". */
export const word = (t: { id: string; name: string }) => (preset(t) ? t.id : t.name)
/** "for the night", "for twilight", "for Game night". */
export const spoken = (t: { id: string; name: string }) => (preset(t) && ['night', 'morning', 'afternoon'].includes(t.id) ? `the ${t.id}` : word(t))

const cap = (s: string) => s.charAt(0).toUpperCase() + s.slice(1)
const flags = (o: Change) => Object.entries(o).flatMap(([k, v]) => (v ? [`--${k}`, v] : []))
const BUSY = 'A change is running. This is saved when it finishes.'
const SAME = "It can't start and end at the same time."
const why = (err: string) => (/same time/.test(err) ? SAME : /say where you are/.test(err) ? "That isn't saved. The sun isn't the same everywhere: say where you are first." : `That isn't saved. ${cap(Format.cleanError(err).replace(/^(pc-lights|lumenaire): /, ''))}.`)

/** The day itself, which has every hour that is nobody else's: only its theme can be chosen. */
export const DAY = 'day'
/** One time of the day, or the day, from here to the engine. It is only written down: the case changes when its hours begin. */
class Hours {
  error = ''
  private waiting: Change = {}
  /** What was chosen here, until a look at the engine that began after it was written down. */
  private want: Change = {}
  private at = 0
  private sending = 0
  private soon = new Timer(500, () => this.send())
  /** Whoever wants to know when it is written down. */
  private told: ((ok: boolean) => void) | null = null
  constructor(private app: App, readonly id: string) {}

  /** This one, with what was chosen here in it. */
  over(t: Time, sun?: Sun | null): Time {
    const w = this.want
    if (!Object.keys(w).length) return t
    if (!this.soon.running && !this.sending && this.app.engine.readFrom > this.at) { this.want = {}; return t }
    if (w.from) t = ended(t, 'start', w.from, sun)
    if (w.to) t = ended(t, 'end', w.to, sun)
    return { ...t, ...(w.theme && { theme: w.theme }), ...(w.wake && { wake: w.wake === 'on' }), ...(w.name && { name: w.name }), ...(w.icon && { icon: w.icon }) }
  }
  /** The day's theme, with the one that was chosen here. */
  day(theme: string): string { return this.over({ theme } as Time).theme }
  /** False when that can't be. */
  set(o: Change): boolean {
    const t = this.app.times.find(this.id)
    if (t && (o.from ?? t.start_sun ?? t.start) === (o.to ?? t.end_sun ?? t.end)) { this.error = SAME; this.app.changed(); return false }
    Object.assign(this.waiting, o)
    Object.assign(this.want, o)
    this.error = ''
    this.soon.restart()
    if (this.app.engine.status) this.app.engine.status = this.app.times.over(this.app.engine.status)
    this.app.changed()
    return true
  }
  /** The same, and true once it is written down, which waits for a change that is running. */
  async write(o: Change): Promise<boolean> {
    if (!this.set(o)) return false
    this.soon.stop()
    this.told?.(false)
    const written = new Promise<boolean>((told) => { this.told = told })
    void this.send()
    return written
  }
  private async send() {
    const o = this.waiting, told = this.told
    this.waiting = {}; this.told = null
    this.sending += 1
    const a = await this.app.link.run(['schedule', this.id, 'set', ...flags(o), '--json'])
    this.sending -= 1
    this.at = now()
    if (a.code !== 0 && a.code !== 75) this.want = { ...this.waiting }
    if (a.code === 75) { this.waiting = { ...o, ...this.waiting }; this.error = BUSY; this.soon.restart() }
    else this.error = a.code === 0 ? '' : why(a.err)
    if (!this.soon.running) this.app.statusSoon()
    this.app.changed()
    if (a.code !== 75) told?.(a.code === 0)
    else if (this.told) told?.(false)
    else this.told = told
  }
}

/** The times of the day: which there are, one more, one less. */
export class Times {
  /** Why one couldn't be added. */
  error = ''
  private each: Record<string, Hours> = {}
  /** What was removed last, to be put back. */
  private gone: Time | null = null
  constructor(private app: App) {}

  /** Today's sun, once the engine knows of it and of where this PC is. */
  get sun(): Sun | null { return this.app.engine.status?.sun ?? null }
  get sunny(): boolean { return this.app.engine.minor >= 12 }
  /** Where the sun is looked up for: a city, coordinates, or `auto` for what the PC knows by itself. Why not, when that can't be. */
  async place(what: string): Promise<string> {
    const a = await this.app.link.run(['schedule', 'place', what.trim(), '--json'])
    if (a.code !== 0) return a.code === 75 ? 'A change is running. Try again when it finishes.' : /list of cities/.test(a.err) ? `${what.trim()} isn't on the list. Take a bigger city near it, or its coordinates, such as 59.91, 10.75.`
      : /latitude/.test(a.err) ? 'The first number goes from -90 to 90, the second from -180 to 180.' : why(a.err)
    await this.app.engine.freshStatus()
    return ''
  }
  get list(): Time[] { const t = this.app.engine.status?.schedule?.times; return Array.isArray(t) ? t : [] }
  one(id: string): Hours { return (this.each[id] ??= new Hours(this.app, id)) }
  find(id: string): Time | undefined { return this.list.find((t) => t.id === id) }
  /** By its name too, however it is written. */
  known(what: string): Time | undefined { const w = what.trim().toLowerCase(); return this.find(w) ?? this.list.find((t) => t.name.toLowerCase() === w) }
  /** The one that has the hour now, when it isn't the day theme's. */
  get now(): Time | undefined { return this.find(String(this.app.engine.status?.schedule?.period ?? '')) }
  /** The ones a theme is for, that are switched on. */
  of(theme: string): Time[] { return this.list.filter((t) => t.enabled && t.theme === theme) }
  /** The theme of a time, or of the day. */
  theme(id: string): string { return id === DAY ? String(this.app.engine.status?.day_theme || this.app.activeTheme) : this.find(id)?.theme ?? '' }
  /** Has it the hour now, and does the case go by it? Not when another theme was put on in its hours. */
  holds(id: string): boolean {
    const sc = this.app.engine.status?.schedule, going = ['applying', 'queued'].includes(this.app.engine.themeState(this.theme(id)))
    return id === DAY ? !this.now : sc?.period === id && (!sc.override || going) && this.find(id)?.enabled === true
  }
  over(s: Json): Json {
    const list = s?.schedule?.times, day = this.each[DAY]
    if (day && s?.day_theme) s = { ...s, day_theme: day.day(String(s.day_theme)) }
    return Array.isArray(list) ? { ...s, schedule: { ...s.schedule, times: list.map((t: Time) => this.each[t.id]?.over(t, s.sun) ?? t) } } : s
  }
  /** A theme for one of them. For the hour it is now it goes on the case too: what is chosen is what there is to see. */
  async choose(id: string, theme: string): Promise<boolean> {
    const had = this.theme(id), now = this.holds(id)
    if (!(await this.one(id).write({ theme }))) return false
    if (now && theme !== this.app.activeTheme) void this.app.pick(theme, { id, had })
    return true
  }
  /** One that was just made goes on the case when it is its hour, and is gone again with the way back. Which hour it is,
   *  is the engine's to say. */
  async begin(id: string): Promise<boolean> {
    await this.app.engine.freshStatus()
    const theme = this.theme(id)
    if (this.app.engine.status?.schedule?.period !== id || !theme || theme === this.app.activeTheme) return false
    void this.app.pick(theme, { id, had: '' })
    return true
  }
  /** Shown at once; the engine's own word follows. */
  private put(times: Time[]) {
    const e = this.app.engine
    if (e.status) e.status = { ...e.status, schedule: { period: 'day', ...e.status.schedule, times } }
    this.app.statusSoon()
  }
  /** One more, and it is on: `what` is a preset's id or a name. Its id, or nothing when it couldn't be. */
  async add(what: string, o: Change, off = false): Promise<string> {
    this.error = ''
    for (;;) {
      const a = await this.app.link.run(['schedule', 'add', what.trim(), ...flags(o), ...(off ? ['--off'] : []), '--json'])
      if (a.code === 75) { this.error = BUSY; this.app.changed(); await new Promise((r) => setTimeout(r, 1000)); continue }
      const { v: _, ...t }: Json = (a.code === 0 && reply(a.out)) || {}
      this.error = t.id ? '' : why(a.err)
      if (t.id) this.put([...this.list.filter((x) => x.id !== t.id), t as Time])
      this.app.changed()
      return String(t.id ?? '')
    }
  }
  /** A theme for a time of the day, there already or not, and turned on. */
  async use(what: string, o: Change): Promise<boolean> {
    const t = this.known(what)
    if (!t) return !!(await this.add(what, o))
    if (!(await this.one(t.id).write(o))) return false
    await this.app.turn(t.id, true)
    return true
  }
  /** Why that couldn't be, or what it waits for. */
  problem(what: string) { const t = this.known(what); return t ? this.each[t.id]?.error ?? '' : this.error }
  async remove(id: string, quiet = false) {
    const t = this.find(id), a = await this.app.link.run(['schedule', id, 'remove', '--json'])
    if (a.code !== 0) { this.one(id).error = a.code === 75 ? 'A change is running. Try again when it finishes.' : why(a.err); this.app.changed(); return }
    this.gone = reply(a.out)?.removed ?? t ?? null
    delete this.each[id]
    this.put(this.list.filter((x) => x.id !== id))
    if (this.gone && !quiet) this.app.engine.say('time-gone', `${this.gone.name} is removed.`, false, { action: 'putback', about: this.gone.name })
  }
  async putBack() {
    const t = this.gone
    this.gone = null
    if (t && !(await this.add(PRESETS.some((p) => p.id === t.id) ? t.id : t.name, { name: t.name, icon: t.icon, theme: t.theme, from: t.start_sun ?? t.start, to: t.end_sun ?? t.end, wake: t.wake ? 'on' : 'off' }, !t.enabled)))
      this.app.engine.say('time-back', `${t.name} couldn't be put back. ${this.error}`, true)
  }
}
