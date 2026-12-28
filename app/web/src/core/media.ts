import * as Format from '@js/Format.js'
import type { App } from './app'
import { reply } from './api'
import { now, Timer } from './store'
import { gone, later } from './editor'
import { waits } from './looks'
import type { Job, Json, Screen, ScreensView, View } from './types'

export type Source = 'theme' | 'library' | 'files'
export interface PrepareOptions { then?: 'set' | 'clip-add'; at?: number | null; crop?: number[] | null; time?: number | null; thumb?: string }
/** `sent`: it may have arrived though no answer came back. */
interface Change { role: string; words: string[]; sent?: boolean }
/** The clips as they will be after this: the next click then means the clip that is seen. */
const clipsAfter = (s: Screen, words: string[]): Screen => {
  const c = s.clips, [what, verb, i, to] = words
  if (what === 'rotate' && c) return { ...s, clips: { ...c, rotate: verb === 'off' ? 0 : Number(verb), shuffle: words[3] === 'on' } }
  if (what !== 'clips' || !Array.isArray(c?.items) || !['remove', 'move'].includes(verb)) return s
  const items = [...c.items], [one] = items.splice(Number(i), 1)
  if (verb === 'move' && one) items.splice(Number(to), 0, one)
  return { ...s, clips: { ...c, items } }
}

/** The screens of the theme that is open, the pictures and videos to choose from, and
 *  the jobs that make one fit (the panel's service/MediaService.qml). */
export class Media {
  view: ScreensView | null = null
  state: 'closed' | 'loading' | 'idle' | 'failed' = 'closed'
  error = ''
  role = ''
  list: Json = null
  listState: 'idle' | 'loading' | 'failed' = 'idle'
  listError = ''
  query: { source: Source; role: string; query: string; offset: number } = { source: 'theme', role: '', query: '', offset: 0 }
  jobs: Job[] = []
  frame: Json = null
  frameState: 'idle' | 'loading' | 'failed' = 'idle'
  note: { role: string; text: string; level: string; tip?: string } | null = null
  thumbs: Record<string, string> = {}
  draftQueue: Change[] = []
  draftBusy = false
  pendingReload = false
  private gone: Record<string, boolean> = {}
  private openedAt = 0
  private busy = false
  private again = false
  private jobsBusy = false
  private listSeq = 0
  private frameSeq = 0
  private frameWant: { path: string; time: number } | null = null
  private seen: Record<string, boolean> = {}
  private staleRetries = 0
  private screensSoon = new Timer(300, () => this.loadScreens())
  private listSoon = new Timer(200, () => this.runList(false))
  private frameSoon = new Timer(150, () => this.runFrame())
  private draftAgain = new Timer(2000, () => this.pumpDraft())
  readonly jobsSoon = new Timer(250, () => this.readJobs())
  readonly indexSoon = new Timer(1000, () => {
    if (this.role && this.query.role && this.list) void this.runList(false, Math.max(60, this.list.items?.length ?? 60))
    if (this.view?.screens.some(waits)) void this.loadScreens()
  })

  constructor(private app: App) {}
  private get editor() { return this.app.editor }
  get available() { return this.app.engine.minor >= 3 }
  screen(role: string): Screen | null { return this.view?.screens.find((s) => s.role === role) ?? null }

  jobFor(role: string): Job | null {
    const name = this.editor.name
    for (const j of this.jobs) {
      if (j.role !== role || (j.draft && j.draft !== name)) continue
      const st = String(j.state || ''), code = Format.jobErrorCode(j), ended = Number(j.ended || j.updated || 0)
      if (this.gone[j.id] || st === 'done' || st === 'cancelled') return null
      if (st === 'failed' && (code === 'superseded' || code === 'no-draft' || (ended > 0 && ended < this.openedAt - 5))) return null
      return j
    }
    const p = this.screen(role)?.pending
    return p && Format.jobRunning(p) && !this.gone[String(p.job || '')] ? { id: String(p.job || ''), role, draft: name, ...p } : null
  }
  onCase(role: string): Json {
    const p = this.editor.previewLive ? this.editor.preview : null
    return p?.screens?.roles?.[role] ?? null
  }
  onView(v: View & { screens_view?: ScreensView }, first: boolean) {
    if (Array.isArray(v.screens_view?.screens)) { this.view = this.ahead(v.screens_view!); this.state = 'idle' }
    else if (first && v.screens?.editable) { void this.loadScreens(); void this.readJobs() }
  }
  /** The engine's word on the screens, with what is still on its way there. */
  private ahead(v: ScreensView, changes = this.draftQueue): ScreensView {
    return changes.length ? { ...v, screens: v.screens.map((s) => changes.filter((c) => c.role === s.role).reduce((x, c) => clipsAfter(x, c.words), s)) } : v
  }
  /** How bright a screen is, or will be: null is as bright as usual, undefined is what the engine says. */
  brightnessOf(role: string): number | null | undefined {
    const ed = this.editor, op = [...ed.inflightOps, ...ed.pendingOps].findLast((o) => o.path === `/screens/@${role}/brightness`)
    return op ? (op.op === 'remove' ? null : (op.value ?? null)) : undefined
  }
  reset() {
    for (const t of [this.screensSoon, this.listSoon, this.frameSoon, this.jobsSoon, this.indexSoon, this.draftAgain]) t.stop()
    Object.assign(this, { view: null, state: 'closed', error: '', jobs: [], thumbs: {}, gone: {}, seen: {}, draftQueue: [], draftBusy: false, again: false, pendingReload: false, staleRetries: 0 })
    this.closeScreen()
    this.openedAt = now()
  }
  async loadScreens() {
    const name = this.editor.name
    if (!this.editor.open || !name || !this.available) return
    if (this.busy) { this.again = true; return }
    if (!this.view) this.state = 'loading'
    this.busy = true
    const a = await this.app.link.run(['theme', 'screens', name, '--json']), r = reply(a.out)
    this.busy = false
    if (this.editor.name !== name) { if (this.again) { this.again = false; void this.loadScreens() } return }
    // A change is with the engine: was this read before it or after?
    if (this.draftBusy) { this.again = false; this.screensSoon.restart(); return }
    if (a.code === 0 && Array.isArray(r?.screens)) { this.view = this.ahead(r); this.state = 'idle'; this.error = '' }
    else {
      this.state = this.view ? 'idle' : 'failed'
      this.error = r?.code === 'no-profile' || r?.code === 'not-v3' ? Format.mediaEditError(r.code).text : "Couldn't read the screens."
    }
    if (this.again) { this.again = false; this.screensSoon.restart() }
    this.app.changed()
  }
  openScreen(role: string) {
    this.role = role
    this.note = null
    if (!this.view) void this.loadScreens()
    void this.readJobs()
  }
  closeScreen() {
    this.role = ''; this.list = null; this.listState = 'idle'; this.listError = ''
    this.query = { source: 'theme', role: '', query: '', offset: 0 }
    this.frame = null; this.frameState = 'idle'; this.frameWant = null; this.note = null
    this.listSeq += 1; this.frameSeq += 1
  }

  // ---- what to choose from
  find(source: Source, role: string, query = '') {
    const was = this.query
    this.query = { source, role, query, offset: 0 }
    if (was.source !== source || was.role !== role) { this.list = null; this.listSeq += 1 }
    this.listState = 'loading'
    this.listSoon.restart()
    this.app.changed()
  }
  more() {
    const have = this.list?.items?.length ?? 0
    if (!this.list || this.listState === 'loading' || have >= Number(this.list.total)) return
    this.query = { ...this.query, offset: have }
    void this.runList(true)
  }
  private async runList(append: boolean, limit = 60) {
    const q = this.query, name = this.editor.name
    if (!name || !q.role) return
    const seq = ++this.listSeq
    this.listState = 'loading'
    this.app.changed()
    const a = await this.app.link.run(['media', 'list', '--for', q.role, '--source', q.source === 'theme' ? `theme:${name}` : q.source, '--draft', name,
      ...(q.query.trim() ? ['--query', q.query.trim()] : []), ...(append && q.offset ? ['--offset', String(q.offset)] : []), '--limit', String(limit), '--json'])
    if (seq !== this.listSeq) return
    const r = reply(a.out)
    if (a.code === 0 && Array.isArray(r?.items)) {
      if (append && q.offset && this.list) r.items = this.list.items.concat(r.items)
      this.list = r
      this.listState = 'idle'
      this.listError = ''
    } else {
      this.listState = 'failed'
      this.listError = r?.code === 'missing-tool' ? 'Screen editing needs ffmpeg and ImageMagick.' : r?.code === 'no-profile' ? 'Screen editing needs a hardware profile.' : "This folder can't be read"
    }
    this.app.changed()
  }
  frameAt(path: string, time: number) { this.frameWant = { path, time }; this.frameSoon.restart() }
  private async runFrame() {
    const w = this.frameWant
    if (!w?.path) return
    const seq = ++this.frameSeq
    this.frameState = 'loading'
    this.app.changed()
    const a = await this.app.link.run(['media', 'frame', w.path, ...(isFinite(w.time) && w.time >= 0 ? ['--time', String(Math.round(w.time * 10) / 10)] : []), '--max', '1280', '--json'])
    if (seq !== this.frameSeq) return
    const r = reply(a.out)
    if (a.code === 0 && r?.path) { this.frame = { ...r, for: w.path }; this.frameState = 'idle' }
    else this.frameState = 'failed'
    this.app.changed()
  }

  // ---- making one fit
  async prepare(role: string, path: string, o: PrepareOptions = {}) {
    const name = this.editor.name
    if (!this.editor.open || !name || !role || !path) return
    const then = o.then ?? 'set'
    this.note = null
    const a = await this.app.link.run(['media', 'prepare', path, '--for', role, '--draft', name, '--then', then,
      ...(then === 'clip-add' && o.at != null ? ['--at', String(Math.round(o.at))] : []), ...(o.crop?.length === 4 ? ['--crop', o.crop.map((n) => Math.max(0, Math.round(n))).join(',')] : []),
      ...(o.time ? ['--time', String(Math.round(o.time * 10) / 10)] : []), '--json'])
    if (this.editor.name !== name) return
    const r = reply(a.out), t = now()
    if (a.code === 0 && r?.job?.id) {
      if (o.thumb) this.thumbs = { ...this.thumbs, [r.job.id]: o.thumb }
      this.noteJob(r.job)
      this.jobsSoon.restart()
    } else this.noteJob({ id: `local-${Math.round(t * 1000)}`, draft: name, role, state: 'failed', then, at: o.at ?? null, source: { path }, recipe: { crop: o.crop ?? null, time: o.time ?? null },
      error: { code: r?.code ? String(r.code) : a.code === 127 || a.code === 126 ? 'missing-tool' : 'broken', text: String(r?.error || Format.cleanError(a.err)) }, started: t, updated: t, ended: t })
    this.app.changed()
  }
  private noteJob(j: Job) { this.jobs = [j, ...this.jobs.filter((x) => x.id !== j.id)].sort((a, b) => Number(b.started || 0) - Number(a.started || 0)) }
  async cancel(id: string) {
    this.gone = { ...this.gone, [id]: true }
    this.app.changed()
    if (id.startsWith('local-') || !this.editor.name) return
    await this.app.link.run(['media', 'cancel', id, '--json'])
    this.jobsSoon.restart()
    this.screensSoon.restart()
  }
  retry(id: string) {
    const j = this.jobs.find((x) => x.id === id)
    if (!j?.source?.path) return
    this.gone = { ...this.gone, [id]: true }
    void this.prepare(j.role, j.source.path, { then: j.then as 'set', at: j.at, crop: j.recipe?.crop, time: j.recipe?.time, thumb: this.thumbs[id] })
  }
  async readJobs() {
    const name = this.editor.name
    if (!this.editor.open || !name || !this.available) return
    if (this.jobsBusy) { this.jobsSoon.restart(); return }
    this.jobsBusy = true
    const a = await this.app.link.run(['media', 'jobs', '--draft', name, '--json']), r = reply(a.out)
    this.jobsBusy = false
    const list: Job[] | null = Array.isArray(r) ? r : Array.isArray(r?.jobs) ? r.jobs : null
    if (this.editor.name !== name || a.code !== 0 || !list) return
    const was = Object.fromEntries(this.jobs.map((j) => [j.id, j]))
    this.jobs = list.filter((j) => j?.id).concat(this.jobs.filter((j) => j.id.startsWith('local-'))).sort((x, y) => Number(y.started || 0) - Number(x.started || 0))
    let applied = false, ended = false, later = false
    for (const j of this.jobs) {
      if (j.applied && !this.seen[j.id]) {
        const newer = Number(j.applied.rev) > Number(this.editor.view?.rev)
        if (newer && this.editor.pending) later = true               // once the edits have landed
        else {
          this.seen[j.id] = true
          applied ||= newer
          if (j.warnings?.length && Number(j.ended || 0) >= this.openedAt - 5) this.note = { role: j.role, text: String(j.warnings[0].text || ''), level: '' }
        }
      }
      if (Format.jobRunning(was[j.id]) && !Format.jobRunning(j)) ended = true
    }
    this.pendingReload = later
    if (applied) void this.reloadDraft()
    else if (ended || later) this.screensSoon.restart()
    this.app.changed()
  }
  private async reloadDraft() {
    const name = this.editor.name
    if (!name || this.editor.pending) { this.pendingReload = true; this.screensSoon.restart(); return }
    this.pendingReload = false
    const a = await this.app.link.run(['theme', 'show', name, '--json']), v = reply(a.out)
    if (this.editor.name !== name) return
    if (a.code === 0 && v?.theme) { this.editor.arrived(v, 'job'); this.editor.armPreview() }
    void this.loadScreens()
    this.app.changed()
  }

  // ---- changes to the draft's screens, one after the other
  set(role: string, src: string, allFans = false) { this.edit(role, ['set', src || 'none', ...(allFans ? ['--all-fans'] : [])]) }
  clipAdd(role: string, src: string, at: number | null) { this.edit(role, ['clips', 'add', src, ...(at === null ? [] : ['--at', String(Math.round(at))])]) }
  clipRemove(role: string, i: number) { this.edit(role, ['clips', 'remove', String(i)]) }
  clipMove(role: string, from: number, to: number) { this.edit(role, ['clips', 'move', String(from), String(to)]) }
  rotation(role: string, seconds: number, shuffle: boolean) { this.edit(role, ['rotate', seconds > 0 ? String(Math.round(seconds)) : 'off', '--shuffle', shuffle ? 'on' : 'off']) }
  mode(role: string, mode: string) { this.edit(role, ['mode', mode === 'media' ? 'media' : 'template']) }
  brightness(role: string, v: number | null) { this.editor.set(`/screens/@${role}/brightness`, v === null ? null : Math.max(0, Math.min(100, Math.round(v)))) }
  private edit(role: string, words: string[]) {
    const ed = this.editor
    if (!ed.open || !ed.name || !role) return
    ed.remember(`media:${role}:${words[0]}`)
    ed.touched.add(ed.name)
    const c: Change = { role, words }
    this.draftQueue = this.draftQueue.concat([c])
    if (this.view) this.view = this.ahead(this.view, [c])
    this.note = null
    if (ed.pendingOps.length && !ed.flushBusy) void ed.flush()
    else void this.pumpDraft()
    this.app.changed()
  }
  async pumpDraft() {
    const ed = this.editor
    if (this.draftBusy || ed.flushBusy || ed.lightNow || ed.sending || !this.draftQueue.length || !ed.name) return
    if (ed.pendingOps.length) { void ed.flush(); return }
    const [op, ...rest] = this.draftQueue, name = ed.name, rev = Number(ed.view?.rev)
    this.draftQueue = rest
    this.draftBusy = true
    if (ed.state === 'idle') ed.state = 'syncing'
    this.app.changed()
    const left = () => { if (ed.name === name) return false; ed.elsewhere(); return true }
    const a = await ed.change(name, ['theme', 'media', op.words[0], name, op.role, ...op.words.slice(1), ...(isFinite(rev) ? ['--base-rev', String(rev)] : []), '--with-screens', '--json'])
    this.draftBusy = false
    if (left()) return
    if (later(a)) {
      this.draftQueue = [{ ...op, sent: op.sent || a.code === -1 }, ...this.draftQueue]
      if ((ed.state as string) === 'syncing') ed.state = 'idle'
      this.draftAgain.restart()
      this.app.changed()
      return
    }
    if (gone(a)) { ed.lost(name); return }
    const refuse = (code: string, err: string) => {
      const w = Format.mediaEditError(code)
      this.staleRetries = 0
      // The clips after it were counted with this one done.
      if (op.words[0] === 'clips') this.draftQueue = this.draftQueue.filter((x) => x.role !== op.role || x.words[0] !== 'clips')
      this.note = { role: op.role, text: w.text, level: w.level, tip: Format.cleanError(err) }
      ed.stopSave(this.note.tip ?? '')
      this.screensSoon.restart()
    }
    const r = reply(a.out)
    if (a.code === 0 && r?.theme) {
      this.staleRetries = 0
      ed.accept(r)
      const n = Array.isArray(r.notes) ? r.notes.find(Boolean) : null
      if (n) this.note = { role: op.role, text: String(n.text || n), level: '' }
      ed.armPreview()
    } else if (a.code === 2 && r?.code === 'stale-rev' && this.staleRetries < 2) {
      this.staleRetries += 1
      this.draftBusy = true
      const b = await this.app.link.run(['theme', 'show', name, '--json']), v = reply(b.out)
      this.draftBusy = false
      if (left()) return
      // No answer came for it before, and the draft is another one since: it did arrive.
      if (b.code === 0 && v?.theme && op.sent) { ed.accept(v); this.screensSoon.restart() }
      else if (b.code === 0 && v?.theme) { this.draftQueue = [op, ...this.draftQueue]; ed.between(v) }
      else refuse(v?.code ?? '', v?.error || b.err)
    } else refuse(r?.code ?? '', r?.error || a.err)
    if ((ed.state as string) === 'syncing') ed.state = 'idle'
    if (ed.pendingOps.length) ed.scheduleFlush()
    else if (ed.lightQueue.length) void ed.pumpLight()
    else if (this.draftQueue.length) void this.pumpDraft()
    else ed.afterFlush()
    this.app.changed()
  }
}
