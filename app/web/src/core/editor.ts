import * as Format from '@js/Format.js'
import * as LedColor from '@js/LedColor.js'
import type { App } from './app'
import { noJq, reply, type Answer } from './api'
import { now, Timer } from './store'
import type { Json, View } from './types'

export interface LightJob { where: string; choice: string; bar: string }
export interface PatchOp { op: string; path: string; value?: Json }
interface SaveOptions { apply?: boolean | null; asName?: string | null; force?: boolean }
/** A Save that somebody asked for and didn't wait for comes last. */
interface Drain { name: string; ops: PatchOp[]; lights: LightJob[]; media: { role: string; words: string[] }[]; save?: SaveOptions | null }
/** The server is away, or something else holds the drafts: the same again will do, a little later. */
export const later = (a: Answer) => a.code === -1 || a.code === 75
/** There is no draft of that name any more. */
export const gone = (a: Answer) => a.code === 2 && reply(a.out)?.code === 'not-found'
const AGAIN = 2000
const pause = (ms: number) => new Promise((f) => setTimeout(f, ms))

const LIVE = ['queued', 'applying', 'live', 'blocked']
/** The parts of a theme that undo puts back. */
const UNDOABLE = ['palette', 'roles', 'scene', 'motion', 'led', 'screens']
const same = (a: unknown, b: unknown) => a === b || JSON.stringify(a) === JSON.stringify(b)
/** A draft that holds something: one that was only opened is still at its first revision. */
export const edited = (d: Json) => !!d && (d.mode !== 'edit' || Number(d.rev) > 1)
export const IDLE_MINUTES = 10

/** The theme that is open: a draft the engine keeps, changed by patches that are
 *  gathered here for a moment. The same order of things as the panel's
 *  service/EditorService.qml; undo is the app's own. */
export class Editor {
  view: View | null = null
  /** The draft as it will be once everything here has reached the engine. */
  draft: Json = null
  state: 'closed' | 'opening' | 'idle' | 'syncing' | 'saving' | 'failed' = 'closed'
  error = ''
  errorCode = ''
  errorDetail = ''
  name = ''
  pendingOps: PatchOp[] = []
  inflightOps: PatchOp[] = []
  flushBusy = false
  lightQueue: LightJob[] = []
  lightNow: LightJob | null = null
  lightNote: { where: string; text: string; level: string; tip: string } | null = null
  variations: Json[] | null = null
  variationsWanted = false
  private variationsBusy = false
  private variationsFrom = ''
  saveRetry: SaveOptions | null = null
  saveAfterFlush: SaveOptions | null = null
  /** What themes that were left still have to get. */
  private drains = new Map<string, Drain>()
  private draining = false
  private staleRetries = 0
  private past: Json[] = []
  private future: Json[] = []
  private burst = { key: '', at: 0 }
  /** Steps back (or forward) that were asked for while something was on its way to the engine. */
  private steps = 0
  /** The themes that were changed in this window: what is in their drafts is no surprise. */
  readonly touched = new Set<string>()

  preview: Json = null
  previewEnabled = true
  /** The agent works on this draft: the case follows only once somebody asks for that. */
  private held = false
  /** Somebody asked for it, for this theme: then it follows the agent too. */
  private asked = false
  private stale = ''
  countdown = -1
  private dueAt = 0
  previewWanted = false
  private previewSent = false
  private refusedUnmeasured = false
  private methodKnown = false
  private checkCommand = ''
  method = ''

  private flushTimer = new Timer(250, () => this.flush())
  private debounce = new Timer(1000, () => {
    this.countdown = -1
    if (!this.flushBusy && !this.pendingOps.length && !this.lightNow && !this.lightQueue.length) this.sendPreview()
    this.app.changed()
  })
  private lightAgain = new Timer(AGAIN, () => this.resume())
  private saveAgain = new Timer(AGAIN, () => { if (this.saveRetry) { void this.app.engine.refreshStatus(); this.saveAgain.restart() } })

  constructor(private app: App) {
    // Somebody is still at it: a preview that nobody looks after ends by itself.
    setInterval(() => { if (this.open && this.previewLive) void this.run(['theme', 'preview', '--keepalive']) }, 30_000)
  }

  get open() { return this.state !== 'closed' }
  get pending() {
    const m = this.app.media
    return this.pendingOps.length > 0 || this.inflightOps.length > 0 || !!this.lightNow || this.lightQueue.length > 0 || m.draftBusy || m.draftQueue.length > 0
  }
  /** A Save on its way: behind the edits it waits for, or behind a running change. */
  get saveWaiting() { return this.saveAfterFlush !== null || this.saveRetry !== null }
  get available() { return this.app.engine.minor >= 2 || Array.isArray(this.app.engine.status?.drafts) }
  get variationsAvailable() { return this.view?.vary !== undefined }
  /** What isn't saved of a theme that isn't open here. */
  waiting(name: string): boolean { return !(this.open && this.name === name) && edited(this.drafts.find((d) => d?.name === name)) }
  get unsaved(): boolean { const v = this.view; return !!v && (v.mode !== 'edit' || v.dirty === true || this.pending) }
  get drafts(): Json[] { return Array.isArray(this.app.engine.status?.drafts) ? this.app.engine.status.drafts : [] }
  get previewLive() { return !!this.preview && LIVE.includes(String(this.preview.state)) }
  /** The case shows this theme live, or is about to: a preview that another window or the command line put there is not ours to end. */
  private get showing() { return this.previewSent || (this.previewLive && this.preview.theme === this.name) }
  /** This PC hasn't had the check that the live view needs. */
  get unmeasured() { return this.method === '' && (this.refusedUnmeasured || this.methodKnown) }
  get previewCommand() { return this.checkCommand || 'lumenaire theme preview --measure' }
  get idleLeft() {
    const e = this.previewLive ? Number(this.preview.idle_ends) : NaN
    const left = isFinite(e) ? Math.max(0, e - this.app.engine.now) : 99
    return left <= 60 ? left : -1
  }
  /** Why this theme (or, without a name, any) can't be edited; "" when it can. */
  blockOf(name = ''): string {
    if (!this.available) return 'engine'
    if (!Format.profileUsable(this.app.engine.profile)) return 'no-profile'
    const t = name ? this.app.engine.byName[name] : null
    return t?.editable === false && t.edit_block !== 'auto' ? String(t.edit_block || 'v2') : ''
  }

  private run(args: string[]): Promise<Answer> { return this.app.link.run(args) }
  /** The drafts that a command is changing right now: whoever opens one of them again waits for it. */
  private atWork: Record<string, number> = {}
  async work(name: string, args: string[]): Promise<Answer> {
    this.atWork[name] = (this.atWork[name] ?? 0) + 1
    try { return await this.run(args) } finally { this.atWork[name] -= 1 }
  }
  /** Until nothing changes that theme's draft any more. */
  async settled(name: string) { while (this.atWork[name]) await pause(20) }
  /** Goes up whenever the editor lets go of a theme: an answer to somebody who has left is known by it. */
  private seat = 0
  /** Another command may go now. */
  private resume() {
    if (this.pendingOps.length) this.flushTimer.restart()
    else this.afterFlush()
  }
  private clearError() { this.error = ''; this.errorCode = ''; this.errorDetail = '' }

  // ---- opening and closing
  edit(name: string) { return this.openWith(name, ['theme', 'edit', name, '--json']) }
  create(name: string, from: string, palette: Record<string, string> | null) {
    const pal = Object.entries(palette ?? {}).filter(([, v]) => v).map(([k, v]) => `${k}=${v}`).join(',')
    return this.openWith(name, ['theme', 'new', name, ...(from ? ['--from', from] : []), ...(pal ? ['--palette', pal] : []), '--json'])
  }
  private async openWith(name: string, args: string[]) {
    this.app.ask.unsaved()
    this.reset('opening')
    this.name = name
    this.app.changed()
    // Left a moment ago: what was still on its way then goes first.
    let save: SaveOptions | null = null
    while (this.name === name && (this.drains.has(name) || this.atWork[name])) {
      const d = this.drains.get(name)
      // Only its Save still waits: that one can go on waiting here, where it is seen.
      if (d?.save && !this.atWork[name] && !d.ops.length && !d.lights.length && !d.media.length) { save = d.save; this.drains.delete(name) }
      else await pause(20)
    }
    if (this.name !== name || this.state !== 'opening') { if (save) this.leave({ name, ops: [], lights: [], media: [], save }); return }
    const a = await this.run(args), r = reply(a.out)
    if (this.name !== name || this.state !== 'opening') { if (save) this.leave({ name, ops: [], lights: [], media: [], save }); else if (a.code === 0) this.letGo(name); return }
    if (a.code === 0 && r?.theme) { this.accept(r); this.state = 'idle' }
    else this.fail(a, r)
    if (save && this.view) void this.save(save)
    if (this.stale) void this.retake(this.stale)
    this.app.changed()
  }
  /** Somebody left before it was open: a draft with nothing in it stays behind for nobody. */
  private letGo(name: string) {
    if (this.name !== name && !this.drains.has(name)) void this.drop(name, true)
  }
  private async drop(name: string, ifClean: boolean) {
    await this.work(name, ['theme', 'discard', name, ...(ifClean ? ['--if-clean'] : [])])
    this.app.soon.status.restart()
  }
  private reset(next: Editor['state'] = 'closed') {
    this.flushTimer.stop(); this.debounce.stop(); this.saveAgain.stop(); this.lightAgain.stop()
    this.seat += 1
    this.view = null; this.draft = null; this.name = ''; this.state = next
    this.clearError()
    this.pendingOps = []; this.inflightOps = []; this.staleRetries = 0; this.saveAfterFlush = null; this.saveRetry = null
    this.lightQueue = []; this.lightNow = null; this.lightNote = null
    this.variations = null; this.variationsFrom = ''; this.variationsWanted = false
    this.countdown = -1; this.previewWanted = false; this.previewSent = false
    this.past = []; this.future = []; this.burst = { key: '', at: 0 }; this.steps = 0
    this.stale = ''
    this.asked = false
    if (this.held) { this.held = false; this.previewEnabled = true }
    this.app.media.reset()
  }
  accept(v: View) {
    const first = !this.view
    this.clearError()
    // Without a draft, because another window let go of it, it is the saved theme: nothing is new about it.
    this.view = v.mode === 'saved' ? { ...v, mode: 'edit' } : v
    this.draft = Format.applyOps(v.theme ?? {}, this.pendingOps)
    this.app.media.onView(v, first)
    queueMicrotask(() => this.loadVariations())
  }
  /** `what`: what didn't happen, for a theme that is open; the reason is then the line under it. */
  private fail(a: Answer, r: Json, what = '') {
    const code = r?.code ? String(r.code) : ''
    this.errorCode = code
    this.errorDetail = ''
    if (a.code === 5) this.error = Format.editBlockText(code === 'no-profile' ? 'no-profile' : 'v2')
    else if (noJq(a)) this.error = 'Lumenaire needs jq, and it isn\'t installed.'
    else if (a.code === 127 || a.code === 126) this.error = "The Lumenaire engine can't be started."
    else if (a.code === 2 && code === 'exists') this.error = 'That name is taken.'
    else if (a.code === 1 && /usage:|unknown/.test(a.err)) { this.error = Format.editBlockText('engine'); this.errorCode = 'engine' }
    else this.error = `${Format.cleanError(r?.error || a.err) || `the engine exited ${a.code}`}.`
    if (!this.view) this.state = 'failed'
    else if (what && !['engine', 'not-v3', 'no-profile'].includes(this.errorCode)) { this.errorDetail = this.error; this.error = what }
  }
  /** Leaves the theme. With `keep` what isn't sent yet still reaches the draft, so closing quickly drops nothing. */
  close(keep: boolean) {
    const name = this.name, media = this.app.media
    const drain: Drain = { name, ops: this.pendingOps, lights: this.lightQueue, media: media.draftQueue, save: this.saveAfterFlush ?? this.saveRetry }
    const busy = this.flushBusy || !!this.lightNow || media.draftBusy || this.sending
    // One that was only looked at: another window, or the agent, may have changed the same draft since.
    const looked = !keep && this.view?.mode === 'edit' && this.view.dirty !== true && !this.pending
    if (this.showing) this.endPreview('closed')
    if (name && !keep) { this.drains.delete(name); this.touched.delete(name); this.app.ask.dropped(name); void this.drop(name, looked) }
    this.reset()
    if (name && keep && (drain.ops.length || drain.lights.length || drain.media.length || drain.save)) this.leave(drain, busy)
    this.app.soon.status.restart()
    this.app.changed()
  }
  private leave(d: Drain, busy = false) {
    this.drains.set(d.name, d)
    if (!busy) void this.drain()
  }
  /** The window goes away: what isn't sent yet goes without waiting for an answer. */
  last() {
    const set = (name: string, ops: PatchOp[]) => { if (name && ops.length) this.app.link.last(['theme', 'set', name, '--patch-json', JSON.stringify(ops), '--json']) }
    for (const d of this.drains.values()) set(d.name, d.ops)
    set(this.name, this.pendingOps)
  }
  async drain() {
    if (this.draining) return
    this.draining = true
    while (this.drains.size) {
      const d = [...this.drains.values()].find((x) => !this.atWork[x.name])
      if (!d) { await pause(50); continue }
      const { name } = d, light = d.lights[0], m = d.media[0]
      let a: Answer, back = () => {}, what = `The last change to ${Format.themeName(name)} didn't go through.`
      if (d.ops.length) {
        const ops = d.ops, set = ['theme', 'set', name, '--patch-json', JSON.stringify(ops), '--json']
        d.ops = []
        back = () => { d.ops = ops.concat(d.ops) }
        a = await this.work(name, set)
        // It was saved while these waited: they are the first of a new draft.
        if (gone(a) && (await this.work(name, ['theme', 'edit', name, '--json'])).code === 0) a = await this.work(name, set)
      } else if (light) {
        d.lights = d.lights.slice(1)
        back = () => { d.lights = [light, ...d.lights] }
        a = await this.work(name, this.lightArgs(name, light))
      } else if (m) {
        d.media = d.media.slice(1)
        back = () => { d.media = [m, ...d.media] }
        a = await this.work(name, ['theme', 'media', m.words[0], name, m.role, ...m.words.slice(1), '--json'])
      } else if (d.save) {
        const o = d.save
        a = await this.work(name, this.saveArgs(name, o))
        d.save = null
        back = () => { d.save = o }
        what = this.notSaved(name, a)
        if (a.code === 0) { this.touched.delete(name); this.app.saved(o.asName || name, reply(a.out)?.apply?.queued === true, false) }
      } else { this.drains.delete(name); this.app.soon.status.restart(); continue }
      if (!this.drains.has(name)) continue                                                       // thrown away meanwhile
      if (later(a)) { back(); await pause(AGAIN) }
      else if (a.code !== 0) { d.save = null; this.app.engine.say('undrained', what, true) }
    }
    this.draining = false
  }
  private notSaved(name: string, a: Answer) { return `${Format.themeName(name)} isn't saved yet: ${Format.cleanError(reply(a.out)?.error || a.err) || `the engine exited ${a.code}`}. Your changes are kept.` }

  // ---- edits
  set(path: string, value: Json) { this.patch([Format.setOp(path, value === undefined ? null : value)]) }
  unset(path: string) { this.patch([{ op: 'remove', path }]) }
  patch(ops: PatchOp[]) {
    if (!this.open || !this.name || !ops.length) return
    this.remember(ops[0].path)
    this.touched.add(this.name)
    for (const op of ops) this.pendingOps = Format.queueOp(this.pendingOps, op)
    this.draft = Format.applyOps(this.draft ?? {}, ops)
    this.lightNote = null
    this.flushTimer.restart()
    this.armPreview()
    this.app.changed()
  }
  /** `where`: a role, a group, "scene" or "variation". The engine carries the colours over, so these wait for its answer. */
  light(where: string, choice: string, bar = '') {
    if (!this.open || !this.name || !where || !choice) return
    this.remember(`light:${where}:${choice}`)
    this.touched.add(this.name)
    this.lightQueue = this.lightQueue.filter((x) => x.where !== where || x.bar !== bar).concat([{ where, choice, bar }])
    this.lightNote = null
    this.armPreview()
    void this.pumpLight()
    this.app.changed()
  }
  private lightArgs(name: string, j: LightJob) {
    return [...(j.where === 'variation' ? ['theme', 'vary', name, j.choice] : ['theme', 'light', name, j.where, j.choice]), ...(j.bar ? ['--bar', j.bar] : []), '--json']
  }
  async pumpLight() {
    if (this.lightNow || !this.lightQueue.length || !this.name || this.flushBusy || this.app.media.draftBusy || this.sending) return
    if (this.pendingOps.length) { this.flushTimer.stop(); void this.flush(); return }
    const [job, ...rest] = this.lightQueue, name = this.name
    this.lightQueue = rest
    this.lightNow = job
    if (this.state === 'idle') this.state = 'syncing'
    this.app.changed()
    const a = await this.change(name, this.lightArgs(name, job)), r = reply(a.out)
    if (this.lightNow !== job) {                    // closed, or thrown away and opened again meanwhile
      this.elsewhere()
      return
    }
    this.lightNow = null
    if (later(a)) {
      if (!this.lightQueue.some((x) => x.where === job.where && x.bar === job.bar)) this.lightQueue = [job, ...this.lightQueue]
      if ((this.state as string) === 'syncing') this.state = 'idle'
      this.lightAgain.restart()
      this.app.changed()
      return
    }
    if (gone(a)) { this.lost(name); return }
    if (a.code === 0 && r?.theme) {
      this.accept(r)
      const notes = (Array.isArray(r.notes) ? r.notes : []).filter(Boolean).map((n: Json) => String(n.text || n))
      if (notes.length) this.lightNote = { where: job.where, text: notes[0], level: '', tip: notes.slice(1).join('\n') }
    } else {
      const tip = Format.cleanError(r?.error || a.err) || `The engine exited ${a.code}`
      this.lightNote = { where: job.where, text: `That ${job.where === 'variation' ? 'variation' : 'light'} didn't go through.`, level: 'urgent', tip }
      this.stopSave(tip)
    }
    if ((this.state as string) === 'syncing') this.state = 'idle'
    this.resume()
    this.app.changed()
  }
  /** An edit. Another window with this theme may have let go of the draft, which had nothing in it yet: then it is made again. */
  async change(name: string, args: string[]): Promise<Answer> {
    const a = await this.work(name, args)
    if (!gone(a) || this.name !== name) return a
    const again = await this.work(name, ['theme', 'edit', name, '--json'])
    return again.code === 0 ? this.work(name, args.filter((x, i) => x !== '--base-rev' && args[i - 1] !== '--base-rev')) : a
  }
  /** Neither the draft nor the theme is there: another window renamed or deleted it. */
  lost(name: string) {
    if (this.name !== name) return
    this.app.engine.say('elsewhere', `${Format.themeName(name)} isn't there any more: it was renamed or deleted in another window.`, true)
    this.app.ask.unsaved()
    this.app.ask.dropped(name)
    this.reset()
    this.app.ui.closed(this.app.activeTheme)
    this.app.themesDirty()
  }
  scheduleFlush() { this.flushTimer.restart() }
  async flush() {
    this.flushTimer.stop()
    if (this.lightNow || this.app.media.draftBusy || this.flushBusy || this.sending) return
    if (!this.pendingOps.length || !this.name) { this.afterFlush(); return }
    const name = this.name, seat = this.seat, ops = this.pendingOps
    this.pendingOps = []; this.inflightOps = ops; this.flushBusy = true
    if (this.state === 'idle') this.state = 'syncing'
    this.app.changed()
    const rev = Number(this.view?.rev)
    const a = await this.change(name, ['theme', 'set', name, '--patch-json', JSON.stringify(ops), ...(isFinite(rev) ? ['--base-rev', String(rev)] : []),
      ...(ops.some((o) => o.path.startsWith('/screens')) ? ['--with-screens'] : []), '--json'])
    this.flushBusy = false
    if (this.seat !== seat) { this.elsewhere(); return }
    this.inflightOps = []
    const r = reply(a.out)
    if (a.code === 0 && r?.theme) {
      this.staleRetries = 0
      this.accept(r)
      if ((this.state as string) === 'syncing') this.state = 'idle'
    } else if (a.code === 2 && r?.code === 'stale-rev' && this.staleRetries < 2) {
      this.staleRetries += 1
      this.pendingOps = ops.concat(this.pendingOps)
      const v = await this.reread(name)
      if (this.seat !== seat) return
      if (v) {
        this.between(v)
        this.flushTimer.restart()
        this.app.changed()
        return
      }
      this.pendingOps = []
      this.loseEdits(a, r)
    } else if (later(a)) {
      this.pendingOps = ops.concat(this.pendingOps)
      if ((this.state as string) === 'syncing') this.state = 'idle'
      this.flushTimer.restart(AGAIN)
      this.app.changed()
      return
    } else if (gone(a)) { this.lost(name); return }
    else this.loseEdits(a, r)
    this.resume()
    this.app.changed()
  }
  /** A command came back for a theme that somebody has left. What waited for it goes on. */
  elsewhere() {
    void this.drain()
    if (this.open) this.resume()
  }
  /** The draft was changed by something else while an edit was on its way: that is a step of its own, under this one. */
  between(v: View) {
    const had = this.past.at(-1), came = this.shape(v.theme)
    if (had && !same(had, came)) this.past = [...this.past.slice(-49), came]
    this.accept(v)
  }
  /** The draft changed elsewhere: the agent works on it too. All it does in one `step` is one step back. */
  async retake(step: string) {
    this.hold()
    if (this.state === 'opening' || this.state === 'saving' || this.pending || this.flushBusy) { this.stale = step; return }
    this.stale = ''
    const name = this.name, screens = JSON.stringify(this.draft?.screens), v = await this.reread(name)
    if (this.name !== name) return
    if (v) {
      this.arrived(v, step)
      if (JSON.stringify(v.theme?.screens) !== screens) void this.app.media.loadScreens()
      if (this.asked && this.previewLive) this.armPreview()
    }
    this.resume()
    this.app.changed()
  }
  /** Takes in a draft that something else than an edit here has changed. All of one `step` is undone together;
   *  a picture that an agent chose and that was made to fit afterwards belongs to what the agent did. */
  arrived(v: View, step: string) {
    const before = this.draft && this.shape(), key = step === 'job' && this.burst.key.startsWith('ask:') ? this.burst.key : step
    this.accept(v)
    if (!before || (this.burst.key === key && key !== 'job') || same(before, this.shape())) return
    this.past = [...this.past.slice(-49), before]
    this.future = []
    this.burst = { key, at: now() }
  }
  /** What the agent does stays in the drawing. A preview that only followed an edit by hand ends with it;
   *  one that somebody asked for goes on. */
  hold() {
    if (this.asked || !this.previewEnabled) return
    this.debounce.stop(); this.countdown = -1; this.previewWanted = false
    if (this.showing) this.endPreview('reverted')
    this.previewSent = false
    this.previewEnabled = false
    this.held = true
  }
  private async reread(name: string): Promise<View | null> {
    const seat = this.seat
    this.flushBusy = true
    const a = await this.run(['theme', 'show', name, '--json']), v = reply(a.out)
    this.flushBusy = false
    if (this.seat !== seat) { this.elsewhere(); return null }
    return a.code === 0 && v?.theme ? v : null
  }
  /** The engine didn't take the last edits: back to what the draft holds, with only what was changed since on top. */
  private loseEdits(a: Answer, r: Json) {
    this.staleRetries = 0
    this.fail(a, r, "That change didn't go through.")
    this.stopSave(this.errorDetail)
    this.draft = Format.applyOps(this.view?.theme ?? {}, this.pendingOps)
    if (this.state === 'syncing') this.state = 'idle'
  }
  afterFlush() {
    const m = this.app.media
    if (this.lightNow || this.sending) return
    if (this.lightQueue.length) { void this.pumpLight(); return }
    if (m.draftQueue.length) { void m.pumpDraft(); return }
    if (m.pendingReload) void m.readJobs()
    if (this.stale) { void this.retake(this.stale); return }
    if (this.steps) {
      for (; this.steps < 0 && this.past.length; this.steps += 1) this.travel(this.past, this.future)
      for (; this.steps > 0 && this.future.length; this.steps -= 1) this.travel(this.future, this.past)
      this.steps = 0
      if (this.pendingOps.length) { void this.flush(); return }
    }
    while (this.past.length && same(this.past.at(-1), this.shape())) this.past = this.past.slice(0, -1)     // an edit that didn't go through
    if (this.saveAfterFlush) { const o = this.saveAfterFlush; this.saveAfterFlush = null; void this.save(o); return }
    if (this.previewWanted && this.countdown < 0) this.sendPreview()
  }

  // ---- undo
  private shape(theme: Json = this.draft): Json { return Object.fromEntries(UNDOABLE.map((k) => [k, structuredClone(theme?.[k])])) }
  /** Before an edit: what undo goes back to. One drag is one step. */
  remember(key: string) {
    const t = now(), drag = key === this.burst.key && t - this.burst.at < 0.8
    this.burst = { key, at: t }
    if (drag || !this.draft) return
    const was = this.shape()
    if (!same(this.past.at(-1), was)) this.past = [...this.past.slice(-49), was]
    this.future = []
  }
  /** On its way is something of which only the engine knows how it comes out. */
  private get unsettled() {
    const m = this.app.media
    return !!this.lightNow || this.lightQueue.length > 0 || m.draftBusy || m.draftQueue.length > 0 || this.sending || [...this.pendingOps, ...this.inflightOps].some((o) => Format.isAliasPtr(o.path))
  }
  get canUndo() { return this.past.length + this.steps > 0 }
  get canRedo() { return this.future.length - this.steps > 0 }
  undo() { this.step(-1) }
  redo() { this.step(1) }
  private step(by: -1 | 1) {
    if (!this.draft || !(by < 0 ? this.canUndo : this.canRedo)) return
    if (this.unsettled || this.steps) { this.steps += by; if (this.pendingOps.length) void this.flush() }
    else if (by < 0) this.travel(this.past, this.future)
    else this.travel(this.future, this.past)
    this.app.changed()
  }
  private travel(from: Json[], to: Json[]) {
    const here = this.shape(), ops: PatchOp[] = []
    let there = from.pop()
    while (there && same(there, here)) there = from.pop()
    if (!there) return
    for (const k of UNDOABLE) {
      if (same(there[k], here[k])) continue
      ops.push(there[k] === undefined ? { op: 'remove', path: `/${k}` } : { op: here[k] === undefined ? 'add' : 'replace', path: `/${k}`, value: there[k] })
    }
    to.push(here)
    const past = this.past, future = this.future
    this.burst = { key: '', at: 0 }
    this.patch(ops)
    this.burst = { key: '', at: 0 }
    this.past = past; this.future = future
  }

  // ---- variations
  wantVariations(on: boolean) { this.variationsWanted = on; void this.loadVariations() }
  private async loadVariations() {
    if (!this.variationsWanted || !this.variationsAvailable || !this.name || this.pending || this.variationsBusy) return
    // In one of them, the others are still made from what was there before it.
    const v = this.view!, at = v.vary?.name && v.vary.name !== 'original', t = v.theme ?? {}
    const from = at ? 'variation' : JSON.stringify([t.palette, t.roles, t.scene, t.motion])
    if (from === this.variationsFrom || (at && this.variations !== null)) return
    const name = this.name
    this.variationsBusy = true
    const a = await this.run(['theme', 'vary', name, '--json']), r = reply(a.out)
    this.variationsBusy = false
    if (this.name !== name) { void this.loadVariations(); return }
    this.variationsFrom = from
    this.variations = a.code === 0 && Array.isArray(r?.variations) ? r.variations : []
    this.app.changed()
    void this.loadVariations()
  }

  // ---- live preview
  setPreviewEnabled(on: boolean) {
    this.held = false
    this.asked = on
    this.previewEnabled = on
    if (on) { if (this.open) this.previewNow() }
    else {
      this.debounce.stop(); this.countdown = -1; this.previewWanted = false
      if (this.showing) this.endPreview('reverted')
      this.previewSent = false
    }
    this.app.changed()
  }
  previewNow() {
    if (!this.open || !this.previewEnabled) return
    this.debounce.stop()
    this.countdown = -1
    this.previewWanted = true
    this.sendPreview()
  }
  keepPreviewing() { void this.run(['theme', 'preview', '--keepalive', '--edited']) }
  endPreview(reason: string) {
    this.debounce.stop(); this.countdown = -1; this.previewWanted = false
    void this.run(['theme', 'preview', '--end', '--reason', reason, '--json'])
  }
  armPreview() {
    if (!this.previewEnabled || this.unmeasured || this.app.engine.power('lights') !== 'on') return
    this.previewWanted = true
    this.dueAt = now() + 1
    this.countdown = 1
    this.debounce.restart()
  }
  get previewDue() { return this.dueAt }
  private async sendPreview() {
    const v = this.view
    if (!this.previewWanted || !this.open || !this.name || this.pending || !v || this.app.engine.power('lights') !== 'on' || this.unmeasured) return
    if ((v.problems ?? []).some((p) => p && p.level !== 'warn')) return
    this.previewWanted = false
    const args = ['theme', 'preview', this.name, '--rev', String(v.rev), ...(this.previewSent ? [] : ['--idle', String(IDLE_MINUTES * 60)]), '--json']
    this.previewSent = true
    const seat = this.seat, a = await this.run(args), r = reply(a.out)
    // Turned off, or left, before it was on: the end came too early then.
    if (a.code === 0 && !this.previewSent && (this.seat !== seat || !this.previewEnabled)) { this.endPreview('reverted'); return }
    if (a.code !== 0 && r?.code === 'unmeasured') {
      this.checkCommand = /run (lumenaire .+?)\.?$/.exec(String(r.error || ''))?.[1] ?? ''
      this.refusedUnmeasured = true
      this.previewSent = false
    }
    this.app.changed()
  }
  takePreview(p: Json, method: string) {
    const missed = this.unmeasured
    this.preview = p
    this.method = method
    this.methodKnown = true
    if (method) { this.refusedUnmeasured = false; if (missed && this.open) this.previewNow() }
  }

  // ---- saving
  /** A save is with the engine: what is changed meanwhile waits here for it. */
  sending = false
  async save(o: SaveOptions = {}) {
    if (!this.view || !this.name || this.sending) return
    this.saveRetry = null
    this.saveAgain.stop()
    if (this.pending) { if (this.state === 'saving') this.state = 'idle'; this.saveAfterFlush = o; void this.flush(); this.app.changed(); return }
    const name = this.name, seat = this.seat
    this.state = 'saving'
    this.sending = true
    this.clearError(); this.lightNote = null
    this.app.changed()
    const a = await this.work(name, this.saveArgs(name, o)), r = reply(a.out)
    if (a.code === 0) { await this.kept(name, o.asName || name, r?.apply?.queued === true, seat); return }
    this.sending = false
    if (this.seat !== seat) {                      // somebody left: it is saved without them
      const d = this.drains.get(name) ?? { name, ops: [], lights: [], media: [] }
      if (later(a)) this.drains.set(name, { ...d, save: d.save ?? o })
      else this.app.engine.say('undrained', this.notSaved(name, a), true)
      this.elsewhere()
      return
    }
    this.state = 'idle'
    if (later(a)) {
      this.saveRetry = o
      this.state = 'saving'
      this.error = a.code === 75 ? 'Waiting for the running change to finish, then saving…' : "Waiting for Lumenaire's local server, then saving…"
      this.saveAgain.restart()
    } else if (gone(a)) {
      const again = await this.work(name, ['theme', 'edit', name, '--json']), v = reply(again.out)
      if (this.seat !== seat) { this.elsewhere(); return }
      if (again.code !== 0 || !v?.theme) { this.lost(name); return }
      this.app.engine.say('elsewhere', `${Format.themeName(name)} was saved in another window already.`)
      this.touched.delete(name)
      this.accept(v)
      void this.app.media.loadScreens()
    } else if (a.code === 4) {
      this.errorCode = 'conflict'
      this.error = `${Format.themeName(name)} was changed on disk since you started editing.`
      this.view = { ...this.view!, conflict: true }
    } else if (a.code === 2 && r?.code === 'media-pending') {
      this.errorCode = 'media-pending'
      this.error = Format.mediaEditError('media-pending').text
      this.app.media.jobsSoon.restart()
    } else if (a.code === 2 && Array.isArray(r?.problems)) {
      this.errorCode = String(r.code || 'invalid')
      this.error = r.error ? String(r.error) : 'Fix the problems below to save.'
      this.view = { ...this.view!, problems: r.problems }
    } else this.fail(a, r, "It couldn't be saved.")
    if (!this.saveRetry) {
      this.app.ask.unsaved()
      this.resume()
    }
    this.app.changed()
  }
  private saveArgs(name: string, o: SaveOptions) {
    return ['theme', 'save', name, ...(o.asName && o.asName !== name ? ['--as', o.asName] : []),
      ...(o.apply === true ? ['--apply'] : o.apply === false ? ['--no-apply'] : []), ...(o.force ? ['--force'] : []), '--json']
  }
  /** It is saved. The editor stays where it is, with the saved theme in it and the steps back that there were. */
  private async kept(name: string, saved: string, queued: boolean, seat: number) {
    const here = this.seat === seat
    this.touched.delete(name)
    this.app.saved(saved, queued, here)
    if (here && !this.app.ui.editing) { this.sending = false; this.reset(); this.app.changed(); return }
    if (here) {
      this.debounce.stop(); this.countdown = -1; this.previewWanted = false; this.previewSent = false
      this.name = saved
    }
    const a = here ? await this.work(saved, ['theme', 'edit', saved, '--json']) : null, v = a && reply(a.out)
    this.sending = false
    if (!here || this.seat !== seat) {             // somebody left meanwhile
      const d = this.drains.get(name)
      if (d && saved !== name) { this.drains.delete(name); this.drains.set(saved, { ...d, name: saved }) }
      if (here) this.letGo(saved)
      this.elsewhere()
      return
    }
    if (a?.code !== 0 || !v?.theme) { this.reset(); this.app.ui.closed(saved); return }
    this.state = 'idle'
    this.accept(v)
    void this.app.media.loadScreens()
    this.resume()
    this.app.changed()
  }
  /** Saves the draft of a theme that isn't open. Where that doesn't go by itself, the editor opens and says why. */
  async saveDraft(name: string, apply: boolean) {
    if (this.open && this.name === name) { void this.save({ apply }); return }
    const a = await this.run(this.saveArgs(name, { apply })), r = reply(a.out)
    if (a.code === 0) { this.touched.delete(name); this.app.saved(name, r?.apply?.queued === true, true); return }
    this.app.ui.edit(name)
    await this.opened()
    if (this.name === name && this.view) void this.save({ apply })
  }
  private async opened() { while (this.state === 'opening') await new Promise((f) => setTimeout(f, 30)) }
  /** Throws away the draft of a theme that isn't open. */
  async discard(name: string) {
    this.app.ask.dropped(name)
    await this.work(name, ['theme', 'discard', name])
    this.touched.delete(name)
    this.app.themesDirty()
  }
  /** A Save that waited for a change that failed would save something else than was asked for. */
  stopSave(why: string) {
    if (!this.saveAfterFlush) return
    this.saveAfterFlush = null
    this.app.ask.unsaved()
    this.error = "A change didn't go through, so nothing is saved yet."
    this.errorDetail = why
  }
  async revert() {
    if (!this.open || !this.name) return
    const name = this.name, mode = this.view?.mode ?? 'edit', from = this.view?.from ?? ''
    if (this.showing) this.endPreview('reverted')
    this.touched.delete(name)
    this.pendingOps = []; this.lightQueue = []; this.lightNow = null
    if (mode === 'edit') { void this.openWith(name, ['theme', 'edit', name, '--fresh', '--json']); return }
    await this.run(['theme', 'discard', name])
    void this.create(name, from, null)
  }
  async delete(name: string) {
    const a = await this.run(['theme', 'delete', name, '--json']), r = reply(a.out), n = Format.themeName(name)
    if (a.code === 0) { this.app.engine.say('deleted', `${n} is deleted.`, false, { action: 'undelete', about: name }); this.touched.delete(name) }
    else this.app.engine.say('delete-failed', a.code === 75 ? `A change is running; delete ${n} when it finishes.`
      : r?.code === 'in-use' ? `${n} is in use (${Format.cleanError(r.error)}). Pick another theme first.` : `Deleting ${n} failed: ${Format.cleanError(r?.error || a.err) || `exit ${a.code}`}.`, a.code !== 75)
    this.app.themesDirty()
  }
  /** Brings back a theme that was deleted. */
  async undelete(name: string) {
    const a = await this.run(['theme', 'undelete', name, '--json']), r = reply(a.out), n = Format.themeName(name)
    if (a.code === 0) { this.app.engine.say('undeleted', `${n} is back.`); this.app.ui.selected = name }
    else this.app.engine.say('undelete-failed', `${n} couldn't be brought back: ${a.code === 75 ? 'a change is running; try again when it finishes' : Format.cleanError(r?.error || a.err) || `exit ${a.code}`}.`, true)
    this.app.themesDirty()
  }
  async rename(from: string, to: string) {
    if (!from || !to || from === to) return
    const a = await this.run(['theme', 'rename', from, to, '--json']), r = reply(a.out)
    if (a.code === 0) {
      this.app.engine.say('renamed', `${Format.themeName(from)} is now ${Format.themeName(to)}.`)
      this.app.renamed(from, to)
      if (this.name === from) void this.edit(to)
    } else this.app.engine.say('rename-failed', `Renaming ${Format.themeName(from)} failed: ${a.code === 75 ? 'a change is running; try again when it finishes' : Format.cleanError(r?.error || a.err) || `exit ${a.code}`}.`, a.code !== 75)
    this.app.themesDirty()
  }
  onStatus(s: Json) {
    if (this.saveRetry && !s.busy) void this.save(this.saveRetry)
  }
  shows(hex: string, cls: string): string { return LedColor.shows(hex, cls, this.view?.calibration ?? null) }
}
