import * as Format from '@js/Format.js'
import { Talk, type TalkState } from './ask'
import { server, type Link, type Message } from './api'
import { Desktop, Omarchy } from './desktop'
import { Editor } from './editor'
import { Engine } from './engine'
import { DAY, Times, word } from './hours'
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

interface Before { theme: string; of?: { id: string; had: string } }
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
  /** The theme that was on the case before the last one that was put on here. When a time of the day got the new one
   *  with it, that one and what it had. */
  private before: Before | null = null
  /** The same once it is on, for as long as nothing else went on the case: the way back. */
  back: (Before & { to: string }) | null = null
  /** The theme on the case, and the one before it while nobody has said yet that it is on. */
  private lastOn = ''
  private moved = ''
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
    const s = this.engine.status = this.times.over(read)
    if (!this.ui.selected && s.theme) this.ui.selected = String(s.theme)
    for (const n of [this.ui.selected, this.screensTheme]) this.looks.want(n)
    this.follow(s)
    this.editor.onStatus(s)
    this.desktop.onStatus(s)
    this.omarchy.onStatus()
    if (this.clipsWant && s.clips && (s.clips.state === 'off') === this.clipsWant.paused) this.clipsWant = null
    const sig = JSON.stringify((s.rotation ?? []).map((r: Json) => [r.serial, r.index, r.clip])) + s.last_run?.ended
    if (this.clipSig && sig !== this.clipSig) this.link.wakeDaemon(false)
    this.clipSig = sig
    if (ended) this.soon.themes.restart()
  }
  /** A theme that came on the case by another way than Put on the case, such as a save or a pairing, is told and can be
   *  taken back like any. Not one that came because its hours began: that is nobody's change. */
  private follow(s: Json) {
    const is = String(s.theme || ''), r = s.last_run
    if (is !== this.lastOn) {
      if (this.back && is !== this.back.to) this.back = null
      this.moved = this.lastOn; this.lastOn = is
    }
    // One that was put on here says so by itself.
    if (this.engine.ops.theme) { if (!this.engine.opBusy('theme')) this.moved = ''; return }
    if (!this.moved || s.busy || r?.theme !== is) return
    if (r.op !== 'schedule-tick' && Number(r.rc) === 0 && !r.missed_devices?.length && !r.fallback && this.engine.kindOf(r.op, r.target) === 'theme') { this.before = this.engine.byName[this.moved] ? { theme: this.moved } : null; this.onPicked(is) }
    this.moved = ''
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
  /** `of`: the time of the day that has it from now on, and the theme it had; none when it was just made. */
  async pick(name: string, of?: { id: string; had: string }): Promise<boolean> {
    const was = this.activeTheme, a = await this.launch('theme', name, ['--detach', 'pick', name])
    if (!this.editor.open && this.ui.page !== 'new') this.ui.settleOn(name)                  // what goes on the case is what the drawing shows
    if (a.code === 0) this.before = was !== name && this.engine.byName[was] ? { theme: was, of } : null
    this.engine.launched('theme', a)
    return a.code === 0
  }
  /** What was asked for here is on: the way back is one press, for a moment. */
  onPicked(name: string) {
    const on = this.engine.power('lights') !== 'off', b = this.before, n = Format.themeName(name), t = b?.of && (b.of.id === DAY ? 'day' : word(this.times.find(b.of.id) ?? { id: b.of.id, name: b.of.id }))
    this.engine.say('put-on', t ? `${n} is your ${t} theme now${on ? ', and on the case' : '. It goes on with the lights'}.` : `${n} is ${on ? 'on the case' : 'chosen. It goes on with the lights'}.`, false, b ? { action: 'before', about: b.theme } : {})
    this.back = b && { ...b, to: name }
    this.before = null
    this.moved = ''
  }
  async power(kind: 'lights' | 'screens', on: boolean): Promise<boolean> {
    if (kind === 'lights') this.engine.say('put-on', '')                                      // "It goes on with the lights"
    const a = await this.launch(kind, on, ['--detach', on ? 'on' : 'off', kind])
    this.engine.launched(kind, a)
    return a.code === 0
  }
  readonly times = new Times(this)
  /** The switch of a time of the day. */
  async turn(id: string, on: boolean) {
    this.engine.launched(`time:${id}`, await this.launch(`time:${id}`, on, ['--detach', 'schedule', id, on ? 'on' : 'off']))
  }
  statusSoon() { this.soon.status.restart() }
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
    else if (r.kind === 'clips') void this.skipClip()
    else if (r.kind === 'detect') void this.detect()
    else void this.turn(r.kind.slice(5), !!r.desired)
  }
  /** The case as it was before the last theme went on it: its theme, the day's theme and every screen, as the engine wrote
   *  them down. The time of the day gets back what it had first; one that was only made for it goes. */
  async goBack() {
    const b = this.back
    if (!b) return
    this.back = null
    this.engine.say('put-on', '')
    const now = b.of && this.times.theme(b.of.id)
    if (b.of?.had) { if (!(await this.times.one(b.of.id).write({ theme: b.of.had }))) return } else if (b.of) await this.times.remove(b.of.id, true)
    const was = this.activeTheme
    if (!this.editor.open && this.ui.page !== 'new') this.ui.settleOn(b.theme)               // the drawing goes back with it
    const a = await this.launch('theme', b.theme, ['--detach', 'undo'])
    if (a.code === 0) this.before = { theme: was, of: b.of?.had ? { id: b.of.id, had: now! } : undefined }
    this.engine.launched('theme', a)
  }
  notice(action: string) {
    if (action === 'retry') this.retry()
    else if (action === 'refresh') this.refresh()
    else if (action === 'detect') void this.detect()
    else if (action === 'log') void this.link.open('log')
    else if (action === 'edit') this.ui.edit(String(this.editor.preview?.theme ?? ''))
    else if (action === 'endpreview') this.editor.endPreview('closed')
    else if (action === 'reload') this.link.reload()
    else if (action === 'before') void this.goBack()
    else if (action === 'undelete') { const n = this.engine.flash?.about; if (n) { this.engine.say(this.engine.flash!.key, ''); void this.editor.undelete(n) } }
    else if (action === 'copy') this.ui.duplicate(this.engine.flash?.about ?? '')
    else if (action === 'untime') { this.engine.say(this.engine.flash?.key ?? '', ''); void this.ui.untime() }
    else if (action === 'putback') { this.engine.say(this.engine.flash?.key ?? '', ''); void this.times.putBack() }
    else if (action === 'dismiss') this.engine.dismiss()
  }
}

export const app = new App((globalThis as { lumenaireLink?: Link }).lumenaireLink)
/** Reads something from the app's state. */
export function useApp<T>(read: (a: App) => T, same?: (a: T, b: T) => boolean): T { return useRead(app, read, same) }
