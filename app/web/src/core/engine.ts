import * as Format from '@js/Format.js'
import type { App } from './app'
import { word } from './hours'
import { noJq, reply, type Answer } from './api'
import { now, Timer } from './store'
import type { Json, Notice, Theme } from './types'

/** `time:` and an id: the switch of a time of the day. */
export type Kind = 'theme' | 'lights' | 'screens' | 'clips' | 'detect' | `time:${string}`
const KINDS: Kind[] = ['theme', 'lights', 'screens', 'clips', 'detect']
/** A change asked for here, followed until the engine says how it went. */
export interface Op {
  desired: Json; phase: 'launching' | 'queued' | 'applying' | 'done' | 'partial' | 'failed'
  unit: string; requestedAt: number; error: string | null; goneSince: number; doneAt: number; launchFailed?: boolean; noResult?: boolean
}

const RUNNING = ['launching', 'queued', 'applying']
const timed = (kind: string) => kind.startsWith('time:')
/** What a switch was told to do: "on" for the night and the morning, "twilight on" for the others. */
const turnedOn = (target: Json) => /(^| )on$/.test(String(target))
const none: Notice = { key: '', text: '', level: '', actions: [] }

/** What the engine is doing, and what to tell the person about it. */
export class Engine {
  ready = false
  error: '' | 'no-jq' | 'missing' | 'too-old' | 'too-new' | 'unreadable' = ''
  status: Json = null
  themes: Theme[] = []
  byName: Record<string, Theme> = {}
  themesReady = false
  ops: Partial<Record<Kind, Op | null>> = {}
  failureUnseen = false
  now = now()
  /** When the status was last heard, and when that look at it began. */
  readAt = 0
  readFrom = 0
  flash: { key: string; text: string; failed: boolean; until: number; action?: string; about?: string } | null = null
  /** The list of themes couldn't be read, several times over. */
  themesFailed = false
  private themesFailures = 0
  private failures = 0
  private lastRunKey = ''
  private dismissed: Record<string, boolean> = {}
  private adopted = false
  private startedAt = now()
  private reading = { status: false, themes: false }
  private again = { status: false, themes: false }
  private retry = new Timer(1000, () => this.refreshStatus())
  private retryThemes = new Timer(1500, () => this.refreshThemes())
  /** A change of the day: what a picture shows may be another one by now. */
  pictures = 0

  constructor(private app: App) {}

  get busy(): Json { return this.status?.busy ?? null }
  get pending(): Json[] { return Array.isArray(this.status?.pending) ? this.status.pending : [] }
  get lastRun(): Json { return this.status?.last_run ?? null }
  get minor() { return Number(this.status?.v_minor) || 0 }
  get profile(): Json { return Format.profileOf(this.status) }
  /** The kinds of change there are or were. */
  private get kinds(): Kind[] { return [...KINDS, ...(Object.keys(this.ops) as Kind[]).filter(timed)] }
  /** The name of a time of the day, by the kind of its switch. */
  private timeName(kind: string) { const id = kind.slice(5), t = this.app.times.find(id); return t ? `the ${word(t)} theme` : Format.timeName(id) }
  get opsInFlight() { return this.kinds.some((k) => RUNNING.includes(this.ops[k]?.phase ?? '')) }
  get inFlight() { return this.busy !== null || this.pending.length > 0 || this.opsInFlight }
  get busyElapsed() { return this.busy ? Math.max(0, Math.floor(this.now - Number(this.busy.since || this.now))) : 0 }
  /** Something on the page counts the seconds. */
  get ticking() {
    return this.inFlight || KINDS.some((k) => ['done', 'partial'].includes(this.ops[k]?.phase ?? '')) || (this.flash !== null && !this.flash.failed)
      || (this.lastRun && this.now - Number(this.lastRun.ended) < 8)
  }

  // ---- reading
  async refreshStatus() {
    if (this.reading.status) { this.again.status = true; return }
    this.reading.status = true
    const from = now(), a = await this.app.link.run(['status', '--json'])
    this.reading.status = false
    this.readAt = now()
    this.acceptStatus(a, from)
    this.app.changed()
    if (this.again.status) { this.again.status = false; void this.refreshStatus() }
  }
  /** The status as it is now, and not as a look that is already under way saw it. */
  async freshStatus() {
    while (this.reading.status) await new Promise((f) => setTimeout(f, 20))
    await this.refreshStatus()
  }
  async refreshThemes() {
    if (this.reading.themes) { this.again.themes = true; return }
    this.reading.themes = true
    const a = await this.app.link.run(['themes', '--json'])
    this.reading.themes = false
    this.acceptThemes(a)
    this.app.changed()
    if (this.again.themes) { this.again.themes = false; void this.refreshThemes() }
  }
  private contractError(a: Answer): typeof this.error {
    if (noJq(a)) return 'no-jq'
    if (a.code === 127 || a.code === 126) return 'missing'
    if (a.code !== 0 && /usage:/.test(a.err)) return 'too-old'
    const t = a.out.trim()
    return a.code === 0 && t && t[0] !== '{' && t[0] !== '[' ? 'too-old' : ''
  }
  private statusFailed(why: string) {
    this.failures += 1
    console.warn(`status: ${why} (${this.failures} in a row)`)
    if (this.failures < 3) this.retry.restart(this.failures === 1 ? 1000 : 3000)
    else if (this.error === '') this.error = 'unreadable'
  }
  acceptStatus(a: Answer, from = now()) {
    if (a.code === -1) return                       // the server is away: the page says so by itself
    const ce = this.contractError(a)
    if (ce) { this.error = ce; return }
    if (a.code !== 0) { this.statusFailed(`exit ${a.code}: ${a.err}`); return }
    const s = reply(a.out)
    if (!s || Array.isArray(s)) { this.statusFailed('not an object'); return }
    if (Number(s.v) > 1) { this.error = 'too-new'; return }
    if (Number(s.v) !== 1) { this.statusFailed(`contract v${s.v}`); return }
    this.failures = 0
    this.error = ''
    const wasBusy = this.busy
    this.now = now()
    this.readFrom = from
    this.status = s
    this.ready = true
    if (!this.adopted) { this.adopted = true; this.adopt(s) }
    this.noteLastRun(s.last_run ?? null)
    this.evaluate()
    this.app.onStatus(s, !!wasBusy && !s.busy)
  }
  acceptThemes(a: Answer) {
    const ce = a.code === -1 ? '' : this.contractError(a)
    if (ce) { if (!this.error || this.error === 'unreadable') this.error = ce; return }
    const list = a.code === 0 ? reply(a.out) : null
    if (!Array.isArray(list)) {
      if (a.code === -1) return
      this.themesFailures += 1
      console.warn(`themes: exit ${a.code}: ${a.err} (${this.themesFailures} in a row)`)
      if (this.themesFailures < 3) this.retryThemes.restart(this.themesFailures * 1500)
      else this.themesFailed = true
      return
    }
    this.themesFailures = 0
    this.themesFailed = false
    this.themes = list.filter((t) => t?.name)
    this.byName = Object.fromEntries(this.themes.map((t) => [t.name, t]))
    this.themesReady = true
    this.app.onThemes()
  }

  // ---- changes on their way
  kindOf(op: string, target: string): Kind | '' { return Format.kindOf(op, target) }
  private flavour(r: Json) {
    if (!r) return 'idle'
    if (Number(r.rc) !== 0) return 'failed'
    if (r.skipped) return 'skipped'
    return r.missed_devices?.length || r.fallback ? 'partial' : 'done'
  }
  private runKey(r: Json) { return r ? `${r.unit || ''}@${r.started || ''}-${r.ended || ''}` : '' }
  /** Changes another window or an earlier visit asked for. */
  private adopt(s: Json) {
    const take = (e: Json, phase: Op['phase']) => {
      if (!String(e?.unit ?? '').startsWith('pc-lights-ui-')) return
      const kind = this.kindOf(e.op, e.target)
      if (!kind) return
      const desired = kind === 'theme' ? e.theme : kind === 'lights' || kind === 'screens' ? e.op === 'on' : timed(kind) ? turnedOn(e.target) : kind === 'detect' ? true : 'next'
      this.ops[kind] = { desired, phase, unit: e.unit, requestedAt: Number(e.queued || e.since || this.now), error: null, goneSince: 0, doneAt: 0 }
    }
    for (const p of this.pending) take(p, 'queued')
    if (s.busy) take(s.busy, 'applying')
    const r = s.last_run
    if (!(r && Number(r.rc) !== 0 && Number(r.ended || 0) >= this.startedAt - 60)) this.lastRunKey = this.runKey(r)
  }
  private noteLastRun(r: Json) {
    const key = this.runKey(r)
    if (!r || key === this.lastRunKey) return
    this.lastRunKey = key
    if (Number(r.rc) !== 0 && Number(r.ended || 0) >= this.startedAt - 60) this.failureUnseen = true
  }
  begin(kind: Kind, desired: Json) {
    this.now = now()
    this.ops = { ...this.ops, [kind]: { desired, phase: 'launching', unit: '', requestedAt: this.now, error: null, goneSince: 0, doneAt: 0 } }
    this.app.changed()
  }
  drop(kind: Kind) { this.ops = { ...this.ops, [kind]: null }; this.app.changed() }
  launched(kind: Kind, a: Answer) {
    const op = this.ops[kind]
    if (!op || op.phase !== 'launching') return
    const r = reply(a.out)
    if (a.code === 0 && r?.queued) {
      this.ops = { ...this.ops, [kind]: { ...op, phase: 'queued', unit: String(r.unit || '') } }
      this.evaluate()
    } else {
      const why = noJq(a) ? "jq isn't installed" : a.code === 127 || a.code === 126 ? "the Lumenaire engine isn't installed"
        : a.code === 1 && /usage:/.test(a.err) ? 'this engine has no --detach; update it' : r?.error || Format.cleanError(a.err) || `the engine exited ${a.code}`
      this.ops = { ...this.ops, [kind]: { ...op, phase: 'failed', error: Format.cleanError(why), launchFailed: true } }
      this.failureUnseen = true
    }
    this.app.changed()
  }
  evaluate() {
    const s = this.status
    if (!s) return
    const lr = this.lastRun, pend = this.pending, t = this.now
    for (const kind of this.kinds) {
      const op = this.ops[kind]
      if (!op) continue
      let n: Op | null = op
      if (op.phase === 'done' || op.phase === 'partial') {
        if (t - op.doneAt >= 5) n = null
      } else if (op.phase === 'queued' || op.phase === 'applying') {
        if (lr && op.unit && lr.unit === op.unit) {
          const f = this.flavour(lr)
          if (f === 'failed') {
            n = { ...op, phase: 'failed', error: Format.cleanError(lr.error) || (Number(lr.rc) === 143 ? 'it was stopped' : `exit ${lr.rc}`) }
            this.failureUnseen = true
          } else {
            n = { ...op, phase: f === 'partial' ? 'partial' : 'done', doneAt: t }
            if (kind === 'theme' && f === 'done') this.app.onPicked(String(op.desired))
          }
        } else if (s.busy && s.busy.unit === op.unit) {
          if (op.phase !== 'applying' || op.goneSince) n = { ...op, phase: 'applying', goneSince: 0 }
        } else if (kind === 'theme' && this.superseded(s, op, pend)) n = null
        else if (pend.some((p) => p?.unit === op.unit)) {
          if (op.goneSince) n = { ...op, goneSince: 0 }
        } else if (!op.goneSince) n = { ...op, goneSince: t }
        else if (t - op.goneSince >= 10) {
          // The clock alone doesn't tell: the PC may have slept, or the server been away. A look that began since then does.
          if (this.readFrom < op.goneSince + 10) { if (!this.reading.status) void this.refreshStatus() }
          else if (this.came(kind, op, s)) { n = { ...op, phase: 'done', doneAt: t }; if (kind === 'theme') this.app.onPicked(String(op.desired)) }
          else if (kind === 'clips') { this.say('skip-busy', 'A theme change is running; skip again when it finishes.'); n = null }
          else { n = { ...op, phase: 'failed', error: 'the request ended without a result, see the log', noResult: true }; this.failureUnseen = true }
        }
      }
      if (n !== op) this.ops = { ...this.ops, [kind]: n }
    }
  }
  /** Nobody said how it went, as another change has been since; but it is as it was asked for. */
  private came(kind: Kind, op: Op, s: Json) {
    return kind === 'theme' ? s.theme === op.desired : kind === 'lights' || kind === 'screens' ? s[kind] === (op.desired ? 'on' : 'off') : timed(kind) && s.schedule?.times?.find((x: Json) => x.id === kind.slice(5))?.enabled === op.desired
  }
  /** Of several picks the last one counts. Nanosecond stamps don't fit a number: compared as text. */
  private superseded(s: Json, op: Op, pend: Json[]) {
    if (s.ui_requested_ns !== undefined) {
      const a = String(s.ui_requested_ns || ''), b = /-(\d+)$/.exec(op.unit)?.[1] ?? ''
      return /^\d+$/.test(a) && /^\d+$/.test(b) && (a.length !== b.length ? a.length > b.length : a > b)
    }
    return !!s.ui_requested && s.ui_requested !== op.desired && !pend.some((p) => p?.unit === op.unit)
  }
  tick() {
    this.now = now()
    this.evaluate()
    if (this.flash && !this.flash.failed && this.now >= this.flash.until) this.flash = null
    this.app.changed()
  }
  /** A line that goes by itself, or with `failed` stays until it is dismissed. Without text it takes back the one
   *  with this key. With something to press it stays long enough to get there,
   *  and the way back to the theme before stays for a minute: a theme takes its time, and people look away. */
  say(key: string, text: string, failed = false, more: { action?: string; about?: string } = {}) {
    if (!text) { if (this.flash?.key === key) this.flash = null }
    else this.flash = { key, text, failed, until: now() + (more.action === 'before' ? 60 : more.action ? 12 : 6), ...more }
    this.app.changed()
  }
  dismiss() {
    const k = this.notice.key
    if (k) this.dismissed[k] = true
    if (this.lastRun && Number(this.lastRun.rc) !== 0) this.dismissed[`run:${this.runKey(this.lastRun)}`] = true
    const ops = { ...this.ops }
    for (const kind of this.kinds) if (ops[kind]?.phase === 'failed') ops[kind] = null
    this.ops = ops
    this.flash = null
    this.failureUnseen = false
    this.app.changed()
  }
  retryTarget(): { kind: Kind; desired: Json } | null {
    for (const kind of this.kinds) if (this.ops[kind]?.phase === 'failed') return { kind, desired: this.ops[kind]!.desired }
    const r = this.lastRun
    const kind = r ? this.kindOf(r.op, r.target) : ''
    if (!kind) return null
    return { kind, desired: kind === 'theme' ? r.theme || this.status?.theme : timed(kind) ? turnedOn(r.target) : kind === 'clips' ? 'next' : kind === 'detect' ? true : r.op === 'apply-openrgb' || r.op === 'on' }
  }

  // ---- what the page shows of it
  /** active, applying, queued, saved (goes on with the lights), timed (for a time of the day), failed or nothing. */
  themeState(name: string): '' | 'active' | 'applying' | 'queued' | 'saved' | 'timed' | 'failed' {
    if (!name) return ''
    const s = this.status ?? {}, b = this.busy, op = this.ops.theme
    if (b && this.kindOf(b.op, b.target) === 'theme' && b.theme === name) return 'applying'
    if (op?.desired === name) {
      if (op.phase === 'applying') return 'applying'
      if (op.phase === 'launching' || op.phase === 'queued') return 'queued'
      if (op.phase === 'failed') return 'failed'
    }
    if (this.pending.some((p) => p && this.kindOf(p.op, p.target) === 'theme' && p.theme === name)) return 'queued'
    const r = this.lastRun
    if (r && Number(r.rc) !== 0 && r.theme === name && this.kindOf(r.op, r.target) === 'theme' && !this.dismissed[`run:${this.runKey(r)}`] && s.theme !== name) return 'failed'
    if (s.theme === name) return s.lights === 'off' ? 'saved' : 'active'
    return this.app.times.of(name).length ? 'timed' : ''
  }
  opBusy(kind: Kind) { return RUNNING.includes(this.ops[kind]?.phase ?? '') }
  /** On or off as it will be: a switch moves when it is pressed, not when the case answers. */
  power(kind: 'lights' | 'screens') {
    if (this.opBusy(kind)) return this.ops[kind]!.desired ? 'on' : 'off'
    return String(this.status?.[kind] || '')
  }
  get daemonDown() { return this.app.readings.state === 'offline' && !this.app.lianliQuiet && this.app.hasLianli }
  get daemonStopped() { return this.daemonDown && !!this.status && !['active', 'activating'].includes(this.status.daemon_unit) }
  canChange(kind: Kind) {
    if (kind === 'theme') return true
    if (kind === 'lights' || kind === 'screens') return !this.daemonStopped
    return this.busy === null && !(kind === 'clips' && this.daemonDown)
  }
  get waitReason() {
    const b = this.busy
    if (b) return this.kindOf(b.op, b.target) === 'theme' ? 'Waits for the theme to finish applying.' : b.op === 'detect' ? 'Waits for hardware detection.' : 'Waits for the running change.'
    return this.daemonDown ? 'Waits for the Lian Li daemon.' : 'Waits for the running change.'
  }
  get busyLabel(): string { return this.busy ? Format.opPhrase(this.busy.op, this.busy.target, this.busy.theme, true) : '' }
  private failText(kind: string, desired: Json, err: Json, launchFailed?: boolean) {
    const e = Format.cleanError(err) || 'unknown error', active = this.status?.theme ?? ''
    if (kind === 'theme')
      return launchFailed || !active || active === desired ? `${Format.themeName(desired)} failed to apply: ${e}.`
        : `${Format.themeName(desired)} failed to apply: ${e}. Fans may already show it; the rest kept ${Format.themeName(active)}.`
    if (kind === 'lights' || kind === 'screens') return `Turning ${kind} ${desired ? 'on' : 'off'} failed: ${e}.`
    if (timed(kind)) return `Turning ${this.timeName(kind)} ${desired ? 'on' : 'off'} failed: ${e}.`
    if (kind === 'clips') return `Skipping the video failed: ${e}.`
    if (kind === 'detect') return `Detecting hardware failed: ${e}. The lights keep their current look.`
    return `The last change failed: ${e}.`
  }
  get notice(): Notice {
    const n = this.computeNotice()
    return n.actions.includes('retry') && !this.retryTarget() ? { ...n, actions: n.actions.filter((a) => a !== 'retry') } : n
  }
  private computeNotice(): Notice {
    const s = this.status, t = this.now, dn = Format.themeName
    if (this.error === 'no-jq') return { key: 'engine', level: 'urgent', actions: ['refresh'], text: "Lumenaire needs jq, and it isn't installed. Install it, then refresh." }
    if (this.error === 'missing') return { key: 'engine', level: 'urgent', actions: [], text: "The Lumenaire engine can't be started. Install it again from its folder: bin/lumenaire install" }
    if (this.error === 'too-old') return { key: 'engine', level: 'urgent', actions: [], text: 'The Lumenaire engine is too old for this app. Update it.' }
    if (this.error === 'too-new') return { key: 'engine', level: 'urgent', actions: [], text: 'The engine is newer than this app understands. Update the app.' }
    if (this.error === 'unreadable') return { key: 'engine', level: 'urgent', actions: ['refresh', 'log'], text: "The engine's status can't be read right now. Refresh, or check the log." }
    if (this.daemonStopped) return { key: 'daemon', level: 'urgent', actions: ['log'], text: "Lian Li daemon isn't running. Lights, screens and videos can't change until it's back." }
    if (this.daemonDown) return { key: 'daemon', level: 'urgent', actions: ['log'], text: "Lian Li daemon isn't answering. Readings are paused; a theme or power change restarts it." }
    for (const kind of this.kinds) {
      const op = this.ops[kind]
      if (op?.phase !== 'failed') continue
      const what = kind === 'theme' ? 'pick' : kind === 'clips' ? 'clips-next' : kind === 'detect' ? 'detect' : op.desired ? 'on' : 'off'
      return { key: `op:${kind}:${op.requestedAt}`, level: 'urgent', actions: ['retry', 'log', 'dismiss'],
        text: op.noResult ? `${timed(kind) ? `Turn ${this.timeName(kind)} ${op.desired ? 'on' : 'off'}` : Format.opPhrase(what, kind, op.desired, false)}: the request ended without a result, see the log.`
          : this.failText(kind, op.desired, op.error, op.launchFailed) }
    }
    const r = this.lastRun, rk = `run:${this.runKey(r)}`
    if (r && Number(r.rc) !== 0 && t - Number(r.ended || 0) < 3600 && !this.dismissed[rk] && !s?.busy) {
      const kind = this.kindOf(r.op, r.target), why = r.error || (Number(r.rc) === 143 ? 'it was stopped' : `exit ${r.rc}`)
      return { key: rk, level: 'urgent', actions: ['retry', 'log', 'dismiss'],
        text: r.op === 'apply-openrgb' ? `Applying OpenRGB failed: ${Format.cleanError(why)}.` : this.failText(kind, kind === 'theme' ? r.theme : timed(kind) ? turnedOn(r.target) : r.op === 'on', why) }
    }
    if (this.flash?.failed) return { key: this.flash.key, text: this.flash.text, level: 'urgent', actions: ['dismiss'] }
    const b = this.busy, op = this.ops.theme
    const fromOmarchy = this.pending.find((p) => p?.source === 'omarchy')
    const waiting = op && (op.phase === 'queued' || op.phase === 'launching') && !(b?.unit && b.unit === op.unit)
    if (waiting && (fromOmarchy || (b && /^pc-lights-(apply|omarchy)-/.test(String(b.unit || '')))))
      return { key: 'queued', level: 'info', actions: [], text: `${dn(op.desired)} is queued behind an Omarchy theme apply.` }
    if (b) {
      const el = this.busyElapsed, tail = waiting ? ' Queued, the last pick wins.' : ' Other changes wait until it finishes.'
      if (el >= 240) return { key: 'busy', level: 'info', actions: [], text: `Still applying (${Format.mmss(el, true)}). The daemon may be restarting.${waiting ? tail : ''}` }
      return { key: 'busy', level: 'info', actions: [], text: `${Format.opPhrase(b.op, b.target, b.theme, true)}… ${Format.mmss(el, true)} (${Format.stepLabel(b.step) || 'starting'}).${tail}` }
    }
    // What was just done here comes before what is so for longer.
    if (this.flash && t < this.flash.until) return { key: this.flash.key, text: this.flash.text, level: 'info', actions: this.flash.action ? [this.flash.action] : [], about: this.flash.about }
    const ed = this.app.editor
    if (ed.previewLive && !ed.open && ed.preview?.theme)
      return { key: `preview:${ed.preview.id || ''}`, level: 'info', actions: ['edit', 'endpreview'], text: `Previewing ${dn(ed.preview.theme)} on the case, not saved.` }
    const mn = s && this.minor >= 3 && s.media ? Format.mediaNotice(s.media, ed.open ? ed.name : '', this.dismissed, t) : null
    if (mn) return mn
    if (fromOmarchy) {
      const due = Number(fromOmarchy.due)
      return { key: 'omarchy', level: 'info', actions: [], text: Format.omarchyApplying(fromOmarchy.theme, fromOmarchy.slug, isFinite(due) ? Math.ceil(due - t) : -1) }
    }
    if (r && t - Number(r.ended) < 600 && !this.dismissed[rk]) {
      if (r.skipped && r.op === 'clips-next') return { key: rk, level: 'info', actions: ['dismiss'], text: `Nothing to skip: ${Format.cleanError(r.error) || "the rotation isn't running"}.` }
      if (r.skipped) {
        // "twilight: kept sakura": whose hours it was.
        const id = String(r.error).split(':')[0], sc = s.schedule
        return { key: rk, level: 'info', actions: ['dismiss'], text: `Omarchy's ${dn(r.theme)} was saved for daytime; ${this.timeName(`time:${id}`)} stays${sc?.period === id && sc.next_boundary ? ` until ${Format.clock(sc.next_boundary)}` : ' for now'}.` }
      }
      if (r.missed_devices?.length) {
        const many = r.missed_devices.length > 1, lead = this.kindOf(r.op, r.target) === 'theme' ? `Applied ${dn(r.theme)}` : 'Done'
        const names = Format.listWords(r.missed_devices.map((m: string) => this.app.readings.label(m)))
        return { key: rk, level: 'info', actions: ['retry', 'dismiss'], text: `${lead}, but ${names} ${many ? 'missed it and keep their old look.' : 'missed it and keeps its old look.'}` }
      }
      if (r.fallback) return { key: rk, level: 'info', actions: ['log', 'dismiss'], text: 'Applied through a daemon restart (live writes refused). Check the daemon version.' }
    }
    const pn = Format.profileNotice(this.profile)
    if (pn && !this.opBusy('detect') && !this.pending.some((p) => p?.op === 'detect') && !this.dismissed[pn.key]) return pn
    if (s?.lights === 'off' && s.screens_show && s.theme && s.screens_show !== s.theme)
      return { key: 'gap', level: 'info', actions: [], text: `Lights are off. ${dn(s.theme)} goes on with them; the screens still show ${dn(s.screens_show)}.` }
    return none
  }
}
