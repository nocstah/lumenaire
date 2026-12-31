import * as Format from '@js/Format.js'
import { readFileSync } from 'node:fs'
import { App } from '../core/app'
import type { Answer, Link, Message } from '../core/api'
import type { AskBody, TalkState } from '../core/ask'
import type { PatchOp } from '../core/editor'
import { ended, type Sun } from '../core/sun'
import type { Time } from '../core/hours'
import type { Json } from '../core/types'

const read = (name: string): Json => JSON.parse(readFileSync(new URL(`../../../../tests/fixtures/${name}.json`, import.meta.url), 'utf8'))
const good = (v: Json): Answer => ({ code: 0, out: JSON.stringify(v), err: '' })
const bad = (code: number, why: string, more: Json = {}): Answer => ({ code, out: JSON.stringify({ error: why, ...more }), err: `pc-lights: ${why}` })

/** An engine for the tests: it keeps drafts and answers like the real one, a moment later. */
export class FakeEngine implements Link {
  ran: string[][] = []
  asked_: AskBody[] = []
  status: Json = { ...read('normal').status, v_minor: 12, sun: { place: { name: 'Oslo', from: 'zone' }, sunrise: '09:19', sunset: '15:20' }, notices: { enabled: true, coolant: 45 }, drafts: [], profile: read('profile.example-desktop') }
  themes: Json[] = read('themes')
  drafts: Record<string, Json> = {}
  /** What was saved, for when it is opened again. */
  saved: Record<string, Json> = {}
  /** The next answer to a command that starts like this, instead of the usual one. */
  next: Record<string, Answer> = {}
  talk: TalkState = { agent: 'claude', busy: false, theme: '', items: [] }
  send: (m: Message) => void = () => {}
  private sample = read('editor.sakura')

  /** The last change that was asked for is on the case, as the engine tells it. */
  arrive(theme: string, op = 'pick', more: Json = {}) {
    const sc = this.status.schedule, held = sc?.times?.find((t: Json) => t.id === sc.period)?.theme
    this.status = { ...this.status, theme, ...more, ...(sc && { schedule: { ...sc, theme: held ?? null, override: !!held && held !== theme } }),
      last_run: { op, target: null, theme, rc: 0, unit: op === 'pick' ? 'pc-lights-ui-test' : `pc-lights-${op}`, started: Date.now() / 1000 - 2, ended: Date.now() / 1000 } }
  }
  /** The commands that change something, in the order they came. */
  get changes() { return this.ran.filter((a) => !['status', 'themes', 'effects'].includes(a[0]) && !(a[0] === 'theme' && ['show', 'screens', 'edit'].includes(a[1])) && !(a[0] === 'theme' && a[1] === 'vary' && a.length < 5) && a[0] !== 'media').map((a) => a.filter((x) => x !== '--json').join(' ')) }
  draft(name: string, mode = 'edit', theme: Json = this.sample.theme): Json {
    const v = { ...structuredClone(this.sample), name, mode, theme: structuredClone(theme), rev: 1, dirty: mode !== 'edit', problems: [], conflict: false, vary: undefined }
    this.drafts[name] = v
    this.status = { ...this.status, drafts: Object.values(this.drafts).map((d) => ({ name: d.name, mode: d.mode, rev: d.rev })) }
    return v
  }
  /** Somebody else changes the draft: the agent, or another window. */
  elsewhere(name: string, ops: PatchOp[]) {
    const d = this.drafts[name]
    Object.assign(d, { theme: Format.applyOps(d.theme, ops), rev: d.rev + 1, dirty: true })
    this.draftsChanged()
  }
  async run(args: string[]): Promise<Answer> {
    this.ran.push(args)
    await new Promise((r) => setTimeout(r, 5))
    const key = Object.keys(this.next).find((k) => args.join(' ').startsWith(k))
    if (key) { const a = this.next[key]; delete this.next[key]; return a }
    const [cmd, verb, name] = args
    if (cmd === 'status') return good(this.status)
    if (cmd === 'themes') return good(this.themes)
    if (cmd === 'notices') { const n = this.status.notices; this.status = { ...this.status, notices: verb === 'coolant' ? { ...n, coolant: name === 'off' ? null : Number(name) } : { ...n, enabled: verb === 'on' } }; return good({}) }
    if (cmd === '--detach') return good({ queued: true, unit: 'pc-lights-ui-test' })
    if (cmd === 'schedule') return this.schedule(args)
    if (cmd !== 'theme') return good({})
    const d = this.drafts[name], at = (k: string) => { const i = args.indexOf(k); return i < 0 ? '' : args[i + 1] }
    if (verb === 'edit' && !d && !this.themes.some((t) => t.name === name)) return bad(2, `there is no theme ${name}`, { code: 'not-found' })
    if (verb === 'edit') return good(d ?? this.draft(name, 'edit', this.saved[name]))
    if (verb === 'undelete') { this.themes = [...this.themes, { name, editable: true }]; return good({ undeleted: true, name }) }
    if (verb === 'delete') { this.themes = this.themes.filter((t) => t.name !== name); return good({ deleted: true, name }) }
    if (verb === 'media') {
      const [, , , of, role, what] = args, m = this.drafts[of]
      if (!m) return bad(2, 'gone', { code: 'not-found' })
      this.elsewhere(of, [{ op: 'replace', path: '/screens', value: { ...m.theme.screens, [role]: { path: what } } }])
      return good(m)
    }
    if (verb === 'new') return good(this.draft(name, 'new'))
    if (verb === 'screens') return bad(1, 'no screens here')
    if (verb === 'preview') return good({})
    if (verb === 'show' && !d && this.themes.some((t) => t.name === name)) return good({ ...structuredClone(this.sample), name })
    if (!d) return bad(2, `no unsaved edits for ${name}`, { code: 'not-found' })
    if (verb === 'show') return good(d)
    if (verb === 'discard' && args.includes('--if-clean') && d.dirty) return good({ discarded: false, name })
    if (verb === 'discard') { delete this.drafts[name]; this.draftsChanged(); return good({}) }
    if (verb === 'set') {
      const rev = at('--base-rev')
      if (rev && Number(rev) !== d.rev) return bad(2, 'the draft changed', { code: 'stale-rev' })
      this.elsewhere(name, JSON.parse(at('--patch-json')))
      return good(d)
    }
    if (verb === 'light') { this.elsewhere(name, [{ op: 'add', path: args[3] === 'scene' ? '/scene' : `/roles/${args[3]}`, value: { effect: args[4] } }]); return good(d) }
    if (verb === 'save') {
      const as = at('--as') || name
      this.saved[as] = structuredClone(d.theme)
      delete this.drafts[name]
      this.draftsChanged()
      if (!this.themes.some((t) => t.name === as)) this.themes = [...this.themes, { name: as, editable: true }]
      return good({ saved: as, apply: { queued: args.includes('--apply') } })
    }
    return good({})
  }
  /** Its times of the day, as `schedule add` and `schedule <time> set|remove` answer and leave them. */
  private schedule([, a, b, ...more]: string[]): Answer {
    if (a === 'day') { this.status = { ...this.status, day_theme: more[0] }; return good({ v: 1, id: 'day', theme: more[0] }) }
    if (a === 'place') {
      if (b === 'Atlantis') return bad(1, "'Atlantis' is not in the system's list of cities. Give its coordinates")
      this.status = { ...this.status, sun: { ...this.status.sun, place: b === 'auto' ? { name: 'Oslo', from: 'zone' } : { name: b, from: 'own' } } satisfies Sun }
      return good({ v: 1 })
    }
    const add = a === 'add', what = add ? b : a, id = what.toLowerCase().replace(/[^a-z0-9]+/g, '-'), sc = this.status.schedule ?? {}, times: Json[] = sc.times ?? [], is = times.find((t) => t.id === id)
    const at = (k: string, or: unknown) => { const i = more.indexOf(k); return i < 0 ? or : more[i + 1] }, put = (t: Json[]) => { this.status = { ...this.status, schedule: { ...sc, times: t } } }
    if (!add && !is) return bad(1, `there is no time of the day "${a}"`)
    if (b === 'remove') { put(times.filter((t) => t !== is)); return good({ v: 1, removed: is }) }
    const own = !['morning', 'midday', 'afternoon', 'twilight', 'night'].includes(id), t = is ?? { id, name: own ? what : what[0].toUpperCase() + what.slice(1), icon: own ? 'clock' : id, theme: '', start: '20:00', end: '22:00', enabled: !more.includes('--off'), wake: id === 'morning' }
    let next = { ...t, theme: at('--theme', t.theme), name: at('--name', t.name), icon: at('--icon', t.icon), wake: at('--wake', t.wake ? 'on' : 'off') === 'on' } as Time
    for (const [k, end] of [['--from', 'start'], ['--to', 'end']] as const) if (more.includes(k)) next = ended(next, end, String(at(k, '')), this.status.sun)
    put([...times.filter((x) => x !== is), next])
    return good({ v: 1, ...next })
  }
  last(args: string[]) { this.ran.push(args) }
  private draftsChanged() { this.status = { ...this.status, drafts: Object.values(this.drafts).map((d) => ({ name: d.name, mode: d.mode, rev: d.rev })) } }
  listen(take: (m: Message) => void, up: (on: boolean) => void) { this.send = take; up(true); return () => {} }
  version_ = 'one'
  reloads = 0
  async version() { return this.version_ }
  reload() { this.reloads += 1 }
  async open() { return true }
  wakeDaemon() {}
  file(path: string) { return path }
  async asked() { return { agents: [{ id: 'claude', name: 'Claude Code' }, { id: 'codex', name: 'Codex' }], talk: this.talk } }
  async ask(body: AskBody) { this.asked_.push(body); return { ok: true } }
}

export const wait = (ms: number) => new Promise((r) => setTimeout(r, ms))
export async function until(f: () => unknown, ms = 3000) {
  for (const end = Date.now() + ms; Date.now() < end; await wait(5)) if (f()) return
  throw new Error(`it never came to: ${f}`)
}
/** The app on a made-up engine, with what it knows after its first look. */
export async function made() {
  const engine = new FakeEngine(), app = new App(engine)
  await Promise.all([app.engine.refreshStatus(), app.engine.refreshThemes()])
  return { engine, app }
}
