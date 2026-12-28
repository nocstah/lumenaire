import * as Format from '@js/Format.js'
import { Talk, type TalkState } from './ask'
import { server, type Link, type Message } from './api'
import { Desktop, Omarchy } from './desktop'
import { Editor } from './editor'
import { Engine } from './engine'
import { Looks } from './looks'
import { Media } from './media'
import { Parts } from './parts'
import { Readings } from './readings'
import { Emitter, now, Timer, useRead } from './store'
import type { Json, Notices, Role, ScreensView, View } from './types'
import { Ui } from './ui'

// Which of the engine's files means what.
const STATUS = new Set(['scheme', 'day-scheme', 'lights', 'screens', 'clips', 'schedule.json', 'omarchy-map.json', 'busy.json', 'last-run.json', 'clips.json',
  'ui-requested', 'schedule-boundary', 'omarchy-requested', 'theme.name', 'profile.json', 'preview.json', 'notices.json'])
const THEMES = new Set(['scheme', 'day-scheme', 'schedule.json', 'omarchy-map.json', 'profile.json'])

/** The app's state: one object, one signal. Readings tick every second, so what
 *  draws them reads only the numbers it shows. */
export class App extends Emitter {
  readonly engine = new Engine(this)
  readonly readings = new Readings(this)
  readonly editor = new Editor(this)
  readonly media = new Media(this)
  readonly desktop = new Desktop(this)
  readonly omarchy = new Omarchy(this)
  readonly looks = new Looks(this)
  readonly ui = new Ui(this)
  readonly ask = new Talk(this)
  /** The local server's stream is there. */
  connected = true
  /** The app was updated while this window was open. */
  outdated = false
  private build = ''
  palette: { name: string; colors: string } | null = null
  private clipsWant: { paused: boolean; until: number } | null = null
  /** The theme that was on the case before the last one that was put on here. */
  private before = ''
  private previewsAt = 0
  private autoPreviewsAt = 0
  private clipSig = ''
  readonly soon = {
    status: new Timer(250, () => this.engine.refreshStatus()),
    themes: new Timer(300, () => this.engine.refreshThemes()),
    late: new Timer(2000, () => this.engine.refreshThemes()),
  }

  constructor(readonly link: Link = server) { super() }

  start() {
    const stop = this.link.listen((m) => this.take(m), (on) => this.connection(on))
    const tick = setInterval(() => { if (this.engine.ticking || this.editor.open || this.engine.status?.rotation?.length) this.engine.tick() }, 1000)
    // The files say when something changes; this is for what they don't say.
    const poll = setInterval(() => { if (!document.hidden) this.poll() }, 5000)
    this.readAll()
    return () => { stop(); clearInterval(tick); clearInterval(poll) }
  }
  poll() { if (now() - this.engine.readAt > (this.engine.inFlight ? 14 : 59)) void this.engine.refreshStatus() }
  private readAll() { void this.engine.refreshStatus(); void this.engine.refreshThemes() }
  private connection(on: boolean) {
    if (on && !this.connected) { this.readAll(); if (this.ask.agents) void this.ask.load() }
    if (on) void this.compare()
    this.connected = on
    this.changed()
  }
  /** After an update the server is another one: so should this page be, once nothing here waits for it. */
  private async compare() {
    const v = await this.link.version()
    if (!v || v === this.build) return
    if (!this.build) { this.build = v; return }
    if (this.editor.open || this.ask.text || this.ui.page === 'new') { this.outdated = true; this.changed() }
    else this.link.reload()
  }
  take(m: Message) {
    if (m.type === 'files') this.files(m.changed as string[])
    else if (m.type === 'preview') { this.editor.takePreview(m.preview, String(m.method ?? '')); this.soon.status.restart() }
    else if (m.type === 'ask') this.ask.take(m.talk as TalkState)
    else if (m.type === 'draft') this.ask.draft(String(m.theme ?? ''))
    else if (m.type === 'palette') this.palette = { name: String(m.name ?? ''), colors: String(m.colors ?? '') }
    else this.readings.take(m)
    this.changed()
  }
  private files(changed: string[]) {
    for (const c of changed) {
      const at = c.indexOf('/'), dir = c.slice(0, at), base = c.slice(at + 1)
      if (dir === 'poll') { this.readAll(); this.media.jobsSoon.start(); this.media.indexSoon.start() }
      else if (dir === 'pending') this.soon.status.start()
      else if (dir === 'themes') { this.soon.themes.restart(); this.soon.late.restart(); this.looks.stale() }
      else if (dir === 'previews') { if (base.endsWith('.webp')) { this.soon.themes.start(); this.soon.status.start() } }
      else if (dir === 'jobs') { if (base.endsWith('.json')) { if (this.editor.open) this.media.jobsSoon.start(); this.soon.status.start() } }
      else if (dir === 'media') { if (base === 'index.stamp') { if (this.editor.open) this.media.indexSoon.start(); this.looks.pictures() } }
      else if (dir === 'desktop') { if (base === 'state.json') { this.soon.status.start(); this.desktop.soon.restart() } }
      else if (STATUS.has(base)) {
        this.soon.status.start()
        if (THEMES.has(base)) this.soon.themes.start()
        if (base === 'profile.json') { this.link.wakeDaemon(); this.looks.stale() }
      }
    }
  }
  private noticesWant: Partial<Notices> = {}
  private noticesAt = 0
  /** As they were chosen here, until a look at the engine that began after it was written down. An older engine has none. */
  get notices(): Notices | null { const n = this.engine.status?.notices; return n ? { ...n, ...this.noticesWant } : null }
  /** From here a reading is shown as hot: the person's limit, or 40 °C with an engine that has none. */
  get coolantLimit(): number | null { const n = this.notices; return n ? n.coolant : 40 }
  async setNotices(o: Partial<Notices>) {
    Object.assign(this.noticesWant, o)
    this.noticesAt = Infinity
    this.changed()
    const a = await this.link.run('enabled' in o ? ['notices', o.enabled ? 'on' : 'off'] : ['notices', 'coolant', o.coolant ? String(o.coolant) : 'off'])
    this.noticesAt = now()
    if (a.code !== 0) { this.noticesWant = {}; this.engine.say('notices-failed', "That isn't saved. Try again.", true) }
    this.soon.status.restart()
  }
  onStatus(read: Json, ended: boolean) {
    if (this.engine.readFrom > this.noticesAt) this.noticesWant = {}
    const s = this.engine.status = this.nightOver(read)
    if (!this.ui.selected && s.theme) this.ui.selected = String(s.theme)
    for (const n of [this.ui.selected, this.screensTheme]) this.looks.want(n)
    this.editor.onStatus(s)
    this.desktop.onStatus(s)
    this.omarchy.onStatus()
    if (this.clipsWant && s.clips && (s.clips.state === 'off') === this.clipsWant.paused) this.clipsWant = null
    const sig = JSON.stringify((s.rotation ?? []).map((r: Json) => [r.serial, r.index, r.clip])) + s.last_run?.ended
    if (this.clipSig && sig !== this.clipSig) this.link.wakeDaemon(false)
    this.clipSig = sig
    if (ended) this.soon.themes.restart()
  }
  /** Pictures of the themes that are missing or old are made once the list is known. */
  onThemes() {
    const e = this.engine
    if (this.ui.selected && !e.byName[this.ui.selected] && !this.editor.open && this.ui.page !== 'new') this.ui.selected = this.activeTheme
    if (now() - this.autoPreviewsAt > 60 && !this.previewsBuilding && e.ready && e.themes.some((t) => t.preview_stale)) { this.autoPreviewsAt = now(); void this.buildPreviews(false) }
  }
  themesDirty() { this.autoPreviewsAt = 0; this.soon.themes.restart(); this.soon.status.restart(); this.looks.stale() }
  renamed(from: string, to: string) { if (this.ui.selected === from) this.ui.selected = to }
  /** `here`: nobody has gone on to another theme since. */
  saved(name: string, queued: boolean, here: boolean) {
    if (here) this.ui.selected = name
    this.ui.resumed = false
    this.engine.say('saved', `Saved ${Format.themeName(name)}.${queued ? ' Applying it to the case…' : ''}`)
    this.ask.saved(name)
    this.themesDirty()
    this.changed()
  }

  // ---- the theme that is open, and the one that is looked at
  private made: Parts | null = null
  private split: Record<string, boolean> = {}
  /** The parts of the open theme, with the edits on their way. */
  get parts(): Parts | null {
    const { view, draft, pending } = this.editor, m = this.made
    if (!view) return (this.made = null)
    if (m && m.view === view && m.draft === draft && m.pending === pending && m.split === this.split) return m
    return (this.made = new Parts(this, view, draft ?? view.theme, pending, this.split))
  }
  setSplit(id: string, on: boolean) {
    this.split = { ...this.split, [id]: on }
    this.changed()
  }
  private seen = new WeakMap<View, Parts>()
  /** The parts of a saved theme. */
  partsOf(name: string): Parts | null {
    const v = this.looks.views[name]
    if (!v) return null
    let p = this.seen.get(v)
    if (!p) this.seen.set(v, (p = new Parts(this, v, v.theme, false, {})))
    return p
  }

  private rolesSeen: Role[] = []
  private screensSeen: ScreensView | null = null
  /** The lit parts of this PC, from whichever theme was read last: they are the same for all of them. */
  get roles(): Role[] {
    const r = (this.editor.view ?? this.looks.views[this.ui.selected])?.roles
    if (r?.length) this.rolesSeen = r
    return this.rolesSeen
  }
  /** The screens of the theme that is shown, else those of another one, for where they are. */
  get screensView(): ScreensView | null {
    const v = this.editor.open ? this.media.view : this.looks.screens[this.ui.selected]
    if (v) this.screensSeen = v
    return this.screensSeen
  }
  get hasScreensEditor() { return !this.editor.open || !!this.media.view }
  /** Is the drawing lit? A theme that is only looked at always is; the one on the case is when the case is. */
  private lit(kind: 'lights' | 'screens') { return this.ui.page === 'new' || this.editor.open || this.ui.selected !== this.activeTheme || this.engine.power(kind) !== 'off' }
  get caseLit() { return this.lit('lights') }
  get screensLit() { return !(this.ui.page === 'new' && this.ui.draftPalette) && this.lit('screens') }

  // ---- what is known about the case
  get activeTheme(): string { return String(this.engine.status?.theme || '') }
  /** Whose pictures the screens show: a theme without any leaves those of the one before. */
  get screensTheme(): string { return String(this.engine.status?.screens_show || this.activeTheme) }
  private get profilePending() { return !!this.engine.profile && !Format.profileUsable(this.engine.profile) }
  get hasLianli() { return !Format.backendOff(this.engine.profile, 'lianli') && !(this.profilePending && Format.noLianliGear(this.readings.sources)) }
  get lianliQuiet() { return this.profilePending && !this.readings.everOnline }
  get hasPump() { return this.hasLianli && !this.lianliQuiet && Format.hasPump(this.engine.profile, this.readings.devices, this.readings.sources) }
  get hasScreens() { const n = Format.screensWant(this.engine.status, this.readings.lcds); return n === null || Number(n) > 0 }
  get clipsPaused() {
    const c = this.engine.status?.clips
    return this.clipsWant && now() < this.clipsWant.until ? this.clipsWant.paused : !!c && (c.state === 'off' || c.paused_at != null)
  }
  get previewsBuilding() { return !!this.engine.status?.previews_building || now() - this.previewsAt < 5 }
  get screensOnUsb(): Json { return this.engine.status?.screens_on_usb ?? this.readings.lcds }

  // ---- changes
  private async launch(kind: Parameters<Engine['begin']>[0], desired: Json, args: string[]) {
    this.engine.begin(kind, desired)
    this.soon.status.restart()
    return this.link.run(args)
  }
  async pick(name: string): Promise<boolean> {
    const was = this.activeTheme, a = await this.launch('theme', name, ['--detach', 'pick', name])
    if (a.code === 0) this.before = was !== name && this.engine.byName[was] ? was : ''
    this.engine.launched('theme', a)
    return a.code === 0
  }
  /** What was asked for here is on: the way back is one press, for a moment. */
  onPicked(name: string) {
    const on = this.engine.power('lights') !== 'off'
    this.engine.say('put-on', `${Format.themeName(name)} is ${on ? 'on the case' : 'chosen. It goes on with the lights'}.`, false, this.before ? { action: 'before', about: this.before } : {})
    this.before = ''
  }
  async power(kind: 'lights' | 'screens', on: boolean): Promise<boolean> {
    const a = await this.launch(kind, on, ['--detach', on ? 'on' : 'off', kind])
    this.engine.launched(kind, a)
    return a.code === 0
  }
  async schedule(on: boolean) { this.engine.launched('schedule', await this.launch('schedule', on, ['--detach', 'schedule', on ? 'on' : 'off'])) }
  nightError = ''
  private nightSet: Record<string, string> = {}
  /** What was chosen here, until a look at the engine that began after it was written down. */
  private nightWant: Record<string, string> = {}
  private nightAt = 0
  private nightSending = 0
  private nightOver(s: Json): Json {
    const w = this.nightWant
    if (!Object.keys(w).length) return s
    if (!this.nightSoon.running && !this.nightSending && this.engine.readFrom > this.nightAt) { this.nightWant = {}; return s }
    return { ...s, schedule: { enabled: false, night_start: '23:00', night_end: '07:00', ...s.schedule, ...(w.night && { night_theme: w.night }), ...(w.from && { night_start: w.from }), ...(w.to && { night_end: w.to }) } }
  }
  private nightSoon = new Timer(500, () => this.sendNight())
  /** Whoever wants to know when it is written down. */
  private nightTold: ((ok: boolean) => void) | null = null
  /** The night theme and its hours. They are only written down: the case changes when the night starts. */
  setNight(o: { night?: string; from?: string; to?: string }) {
    Object.assign(this.nightSet, o)
    Object.assign(this.nightWant, o)
    this.nightError = ''
    this.nightSoon.restart()
    if (this.engine.status) this.engine.status = this.nightOver(this.engine.status)
    this.changed()
  }
  /** The same, and turned on: only once it is written down, which waits for a change that is running. */
  async night(o: { night?: string; from?: string; to?: string }): Promise<boolean> {
    this.setNight(Object.fromEntries(Object.entries(o).filter(([, v]) => v)))
    this.nightSoon.stop()
    this.nightTold?.(false)
    const written = new Promise<boolean>((told) => { this.nightTold = told })
    void this.sendNight()
    if (!(await written)) return false
    await this.schedule(true)
    return true
  }
  private async sendNight() {
    const o = this.nightSet, told = this.nightTold
    this.nightSet = {}; this.nightTold = null
    this.nightSending += 1
    const a = await this.link.run(['schedule', 'set', ...Object.entries(o).flatMap(([k, v]) => [`--${k}`, v]), '--json'])
    this.nightSending -= 1
    this.nightAt = now()
    if (a.code !== 0 && a.code !== 75) this.nightWant = { ...this.nightSet }
    if (a.code === 75) { this.nightSet = { ...o, ...this.nightSet }; this.nightError = 'A change is running. This is saved when it finishes.'; this.nightSoon.restart() }
    else this.nightError = a.code === 0 ? '' : /same time/.test(a.err) ? "The night can't start and end at the same time." : `That isn't saved. ${Format.cleanError(a.err).replace(/^(pc-lights|lumenaire): /, '')}.`
    if (!this.nightSoon.running) this.soon.status.restart()
    this.changed()
    if (a.code !== 75) told?.(a.code === 0)
    else if (this.nightTold) told?.(false)
    else this.nightTold = told
  }
  async detect() { if (this.engine.canChange('detect')) this.engine.launched('detect', await this.launch('detect', true, ['--detach', 'detect'])) }
  async skipClip() {
    const e = this.engine
    const why = e.busy ? 'A theme change is running; skip again when it finishes.' : e.power('screens') !== 'on' ? 'Nothing to skip: screens are off.'
      : this.clipsPaused ? 'Nothing to skip: the videos are paused.' : e.canChange('clips') ? '' : "Nothing to skip: the Lian Li daemon isn't answering."
    if (why) { e.say('skip-refused', why); return }
    const a = await this.launch('clips', 'next', ['--detach', 'clips', 'next', '--nowait'])
    if (a.code !== 75) { e.launched('clips', a); return }
    e.drop('clips')
    e.say('skip-busy', 'A theme change is running; skip again when it finishes.')
  }
  async pauseClips(paused: boolean) {
    this.clipsWant = { paused, until: now() + 5 }
    this.changed()
    const a = await this.link.run(['clips', paused ? 'pause' : 'resume'])
    if (a.code !== 0) this.clipsWant = null
    void this.engine.refreshStatus()
  }
  async buildPreviews(force: boolean) {
    if (this.previewsBuilding) return
    this.previewsAt = now()
    this.changed()
    await this.link.run(['--detach', 'previews', ...(force ? ['--force'] : [])])
    void this.engine.refreshStatus()
  }
  refresh() { this.engine.themesFailed = false; this.readAll(); this.link.wakeDaemon(); this.looks.stale(); this.changed() }
  retry() {
    const r = this.engine.retryTarget()
    if (!r) return
    if (r.kind === 'theme') void this.pick(r.desired)
    else if (r.kind === 'lights' || r.kind === 'screens') void this.power(r.kind, !!r.desired)
    else if (r.kind === 'schedule') void this.schedule(!!r.desired)
    else if (r.kind === 'clips') void this.skipClip()
    else void this.detect()
  }
  notice(action: string) {
    if (action === 'retry') this.retry()
    else if (action === 'refresh') this.refresh()
    else if (action === 'detect') void this.detect()
    else if (action === 'log') void this.link.open('log')
    else if (action === 'edit') this.ui.edit(String(this.editor.preview?.theme ?? ''))
    else if (action === 'endpreview') this.editor.endPreview('closed')
    else if (action === 'reload') this.link.reload()
    else if (action === 'before') {
      const n = this.engine.flash?.about
      if (!n) return
      this.engine.say(this.engine.flash!.key, '')
      if (!this.editor.open && this.ui.page !== 'new') this.ui.look(n)                       // the drawing goes back with it
      void this.pick(n)
    }
    else if (action === 'undelete') { const n = this.engine.flash?.about; if (n) { this.engine.say(this.engine.flash!.key, ''); void this.editor.undelete(n) } }
    else if (action === 'dismiss') this.engine.dismiss()
  }
}

export const app = new App((globalThis as { lumenaireLink?: Link }).lumenaireLink)
/** Reads something from the app's state. */
export function useApp<T>(read: (a: App) => T, same?: (a: T, b: T) => boolean): T { return useRead(app, read, same) }
