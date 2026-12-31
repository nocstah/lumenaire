import * as Format from '@js/Format.js'
import * as Light from '@js/Light.js'
import type { App } from './app'
import { reply } from './api'
import { now, Timer } from './store'
import type { Json } from './types'

/** The desktop's animated wallpaper for each theme. A switch moves at once; the engine follows. */
export class Desktop {
  theme = ''
  state: 'closed' | 'loading' | 'idle' | 'failed' = 'closed'
  error = ''
  errorTip = ''
  private reads: Record<string, Json> = {}
  private local: Record<string, Record<string, Json>> = {}
  private queue: { theme: string; reset?: boolean; keys: string[]; value?: Json }[] = []
  private busy = false
  private rev = 0
  private sig = ''
  readonly soon = new Timer(300, () => this.refresh())

  constructor(private app: App) {}
  get status(): Json { const d = this.app.engine.status?.desktop; return d && typeof d === 'object' ? d : null }
  get home(): string { return String(this.status?.theme || this.app.activeTheme) }
  get available() { return !!this.status && (this.status.available === true || this.reads[this.home]?.available === true) }
  view(theme: string): Json {
    const base = this.reads[theme] ?? (theme === this.home && this.status ? Format.desktopStub(this.status, theme) : null)
    return Format.desktopWith(base, this.local[theme])
  }
  open(theme: string) {
    if (!theme || !this.status) return
    this.theme = theme
    this.error = ''; this.errorTip = ''
    this.state = this.reads[theme] ? 'idle' : 'loading'
    void this.read(theme)
    this.app.changed()
  }
  close() { this.theme = ''; this.state = 'closed'; this.error = ''; this.errorTip = '' }
  set(key: string, value: Json, theme = this.theme || this.home) {
    const k = Format.desktopKey(key), v = Format.desktopValue(k, value)
    if (!k || !theme || v === null) return
    this.local = { ...this.local, [theme]: { ...this.local[theme], [k]: v } }
    this.queue.push({ theme, keys: [k], value: v })
    this.error = ''; this.errorTip = ''
    void this.pump()
    this.app.changed()
  }
  useDefaults(theme: string) {
    const v = this.view(theme), keys = Object.keys(v?.stored ?? {}).filter((k) => Format.desktopKey(k) && v.defaults?.[k] !== undefined)
    if (!keys.length) return
    this.local = { ...this.local, [theme]: { ...this.local[theme], ...Object.fromEntries(keys.map((k) => [k, v.defaults[k]])) } }
    this.queue.push({ theme, reset: true, keys })
    void this.pump()
    this.app.changed()
  }
  private async pump() {
    if (this.busy) return
    this.busy = true
    for (let op = this.queue.shift(); op; op = this.queue.shift()) {
      const a = await this.app.link.run(op.reset ? ['desktop', 'reset', '--theme', op.theme, '--json'] : ['desktop', 'set', '--theme', op.theme, Format.desktopVerb(op.keys[0]), Format.desktopArg(op.value)])
      this.rev += 1
      const r = reply(a.out), waiting = (k: string) => this.queue.some((q) => q.theme === op.theme && q.keys.includes(k))
      this.local = { ...this.local, [op.theme]: Object.fromEntries(Object.entries(this.local[op.theme] ?? {}).filter(([k]) => !op.keys.includes(k) || waiting(k))) }
      if (a.code === 0 && r?.settings) this.accept(r)
      else {
        this.error = Format.desktopError(r?.code ?? '')
        this.errorTip = Format.cleanError(r?.error || a.err)
        if (op.theme !== this.theme) this.app.engine.say('desktop-failed', "Couldn't change the wallpaper.")
        void this.read(op.theme)
      }
      this.app.soon.status.restart()
      this.app.changed()
    }
    this.busy = false
  }
  private accept(r: Json) {
    if (!r.theme) return
    this.reads = { ...this.reads, [r.theme]: r }
    if (r.theme === this.theme) this.state = 'idle'
  }
  private async read(theme: string) {
    const rev = this.rev
    const a = await this.app.link.run(['desktop', '--theme', theme, '--json']), r = reply(a.out)
    if (a.code === 0 && r?.theme !== undefined) {
      if (rev === this.rev) this.accept(r)
      else void this.read(theme)
    } else if (theme === this.theme && !this.reads[theme]) {
      this.state = 'failed'
      this.error = ['not-found', 'busy'].includes(r?.code) ? Format.desktopError(r.code) : "Couldn't read the wallpaper settings."
      this.errorTip = Format.cleanError(r?.error || a.err)
    }
    this.app.changed()
  }
  private refresh() {
    if (!this.status) return
    if (this.home) void this.read(this.home)
    if (this.theme && this.theme !== this.home) void this.read(this.theme)
  }
  onStatus(s: Json) {
    const d = this.status, sig = d ? JSON.stringify([d.available, d.theme, d.settings, s.omarchy?.current]) : ''
    if (sig !== this.sig) { if (sig) this.soon.restart(); this.sig = sig }
  }
}

/** Which case theme goes with the desktop's Omarchy theme. The engine decides; this asks and words it. */
export class Omarchy {
  entry: Json = null
  detail: Json = null
  busy: '' | 'map' | 'unmap' | 'bundle' | 'scene' = ''
  error = ''
  errorTip = ''
  /** `goes`: it is on its way to the case. */
  done: { verb: string; theme: string; text: string; caution: boolean; goes?: boolean } | null = null
  added: Record<string, string> = {}
  effects: Json = null
  private sceneWant = ''
  private askedAt = 0
  private shown = false
  private about = ''
  private sceneSoon = new Timer(600, () => this.sendScene())

  constructor(private app: App) {}
  get state(): Json { const o = this.app.engine.status?.omarchy; return o && typeof o === 'object' ? o : null }
  get current(): string { return String(this.state?.current || '') }
  get available() { return this.current !== '' && !!this.state.source }
  get agent() { return this.available && this.state.agent === true }
  get scene(): string {
    return this.sceneWant || (this.detail?.scene !== undefined && this.effects ? String(this.detail.scene || 'off') : '')
  }
  private forget() { this.error = ''; this.errorTip = ''; this.done = null }
  open() { this.shown = true; void this.read() }
  close() { if (this.sceneSoon.running) { this.sceneSoon.stop(); this.sendScene() } this.shown = false; this.forget() }

  /** Pairing the theme that is on needs no --now, which would put the whole look on
   *  again, but only when it stays on: with a change on its way --now stops that. */
  private staysOn(theme: string) {
    const s = this.app.engine.status ?? {}
    return theme === this.app.activeTheme && theme === s.day_theme && !this.app.engine.inFlight && this.state.generating !== true && Number(s.ts || 0) > this.askedAt
  }
  /** Will the case change with it, right away? Not while the lights are off, or in the hours of another theme. */
  private get follows() {
    const s = this.app.engine.status ?? {}
    return this.app.engine.power('lights') !== 'off' && !(s.schedule && (s.schedule.period ?? 'day') !== 'day' && !s.schedule.override)
  }
  /** Whether they are a pair now. */
  async map(theme: string): Promise<boolean> {
    if (!theme || !this.available) return false
    const stays = this.staysOn(theme)
    const goes = !stays && this.follows && theme !== this.app.activeTheme
    if (goes) this.app.ui.settleOn(theme)
    return this.change('map', ['omarchy', 'map', this.current, theme, ...(stays ? [] : ['--now'])], theme, `${Format.themeName(theme)} now goes with ${Format.themeName(this.current)}${goes ? ', and is going on the case' : ''}.`, goes)
  }
  unmap() { void this.change('unmap', ['omarchy', 'unmap', this.current, '--now'], '', `${Format.themeName(this.current)} is back to its automatic look${this.follows ? ', and the case follows' : ''}.`) }
  /** `replace`: the look already in the theme goes to the engine's trash first. */
  bundle(theme: string, replace: boolean) {
    void this.change('bundle', ['omarchy', 'bundle', theme, this.current, ...(replace ? ['--force'] : [])], theme, `${Format.themeName(theme)} is in ${Format.themeName(this.current)} now.`)
  }
  /** Making the looks again puts one on the case, so stepping through the choices waits until the last one stands. */
  setScene(name: string) {
    if (!this.available || !this.scene || name === this.scene) return
    this.sceneWant = name
    this.sceneSoon.restart()
    this.app.changed()
  }
  private sendScene() {
    const want = this.sceneWant
    if (!want) return
    if (this.busy) { this.sceneSoon.restart(); return }
    if (this.detail && want === String(this.detail.scene || 'off')) { this.sceneWant = ''; this.app.changed(); return }
    void this.change('scene', ['omarchy', 'scene', want], '', want === 'off' ? 'Themes made from Omarchy hold still now.' : `Themes made from Omarchy have ${Light.title(want)} now.`)
  }
  private async change(verb: Exclude<Omarchy['busy'], ''>, args: string[], theme: string, done: string, goes = false): Promise<boolean> {
    if (!this.available || this.busy) return false
    const slug = this.current
    this.busy = verb
    this.forget()
    this.app.engine.say('omarchy-failed', '')
    this.app.changed()
    const a = await this.app.link.run([...args, '--json']), r = reply(a.out)
    this.busy = ''
    if (args.includes('--now')) this.askedAt = Math.floor(now())
    if (verb === 'scene') {
      if (a.code === 0 && r && this.detail) this.detail = { ...this.detail, scene: r.scene ?? null }
      if (!this.sceneSoon.running) this.sceneWant = ''
    }
    if (a.code === 0) {
      const caution = verb === 'bundle' && r ? Format.omarchyCaution(r.notes) : ''
      const text = done + (caution ? ` ${caution}` : '')
      if (verb === 'bundle') this.added = { ...this.added, [slug]: theme }
      if (this.shown) this.done = { verb, theme, text, caution: caution !== '', goes }
      else this.app.engine.say(`omarchy-${verb}`, text)
    } else if (r?.error === 'exists') this.app.ui.askReplace(theme)
    else {
      const why = Format.omarchyError(r, a.err, verb, theme, slug)
      if (this.shown) { this.error = why.text; this.errorTip = why.tip }
      else this.app.engine.say('omarchy-failed', why.text, true)
    }
    void this.read()
    this.app.themesDirty()
    return a.code === 0
  }
  private async read() {
    const slug = this.current
    if (!this.shown || !slug) return
    this.about = slug
    const ask = async (args: string[], take: (r: Json) => void) => {
      const a = await this.app.link.run(args), r = reply(a.out)
      if (slug === this.current && a.code === 0 && r) { take(r); this.app.changed() }
    }
    void ask(['omarchy', 'list', '--json'], (r) => { this.entry = (r.themes ?? []).find((t: Json) => t?.slug === slug) ?? null })
    void ask(['omarchy', 'status', '--json'], (r) => {
      this.detail = r
      if (r.scene !== undefined && !this.effects) void ask(['effects', '--json'], (e) => { if (Array.isArray(e.effects)) this.effects = e })
    })
  }
  /** Omarchy switched: this is about the new theme now. */
  onStatus() {
    // It is there now, which the line under the case says.
    if (this.done?.goes && this.done.theme === this.app.activeTheme) this.done = { ...this.done, goes: false, text: `${Format.themeName(this.done.theme)} now goes with ${Format.themeName(this.current)}.` }
    if (this.current === this.about) return
    this.entry = null; this.detail = null
    this.forget()
    void this.read()
  }
}
