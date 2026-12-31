import * as Format from '@js/Format.js'
import type { App } from './app'
import { DAY, MOST, PRESETS, spoken, word, type Time } from './hours'
import { fromTo } from './sun'
import type { Json, Theme } from './types'

export type Page = 'themes' | 'ask' | 'automatic' | 'editor' | 'new' | 'screen'
export interface Ask {
  title: string; text: string; confirm: string; cancel?: string; danger?: boolean
  /** Asks for a name too: the ones that are taken, and the one it has. */
  name?: { value: string; taken: string[]; current: string }
  done: (slug: string) => void
  /** Another way to go on. */
  other?: { label: string; done: () => void }
}
/** Something the pointer rests on, shown on the drawing until it leaves. `kept`: chosen, so it stays until the theme itself has it. */
export interface Trying { what: 'variation' | 'scene' | 'idea'; name: string; title: string; text?: string; lights?: Json; effect?: Json; palette?: Record<string, string>; kept?: boolean }
export type Filter = 'all' | 'saved' | 'omarchy'

const FLAT = 'lumenaire.flat'
const cap = (s: string) => s.charAt(0).toUpperCase() + s.slice(1)

/** Where the person is, and the questions the app asks. */
export class Ui {
  page: Page = 'themes'
  /** The theme the case drawing shows. */
  selected = ''
  /** The part being edited, to light up in the drawing: a unit's id. */
  part = ''
  search = ''
  filter: Filter = 'all'
  ask: Ask | null = null
  newFrom = ''
  newName = ''
  /** The theme that was looked at before a new one was started. */
  private before = ''
  /** What was chosen for a new theme, kept for whoever leaves that page and comes back. */
  start: Json = null
  /** A copy that was only made to try something on, and what it is a copy of: untouched, it goes again. */
  private trial = { name: '', from: '' }
  /** The page that led to the editor, or from there to the conversation: Back goes there again. */
  cameFrom: '' | 'ask' | 'editor' = ''
  /** The colours of a new theme while it is being chosen, for the drawing. */
  draftPalette: Record<string, string> | null = null
  trying: Trying | null = null
  variationsOpen = false
  resumed = false
  /** A part or screen clicked in the drawing before the editor was open. */
  goTo = ''
  recent: string[] = []
  /** How far down the themes were, for when somebody comes back to them. */
  scrolled = 0
  /** The list of keys. */
  help = false
  /** Finding by name (Ctrl K), and the theme that was looked at before it. */
  finding = false
  private found = ''
  find() { if (this.ask || this.finding) return; this.found = this.selected; this.set({ finding: true }) }
  /** Closed without choosing, the case shows what it showed. */
  endFind(chosen: boolean) { if (!this.finding) return; this.set({ finding: false }); if (!chosen && !this.app.editor.open && this.page !== 'new') this.look(this.found) }
  /** The theme that was looked at before one is only rested on: in a list of themes, or on the band of the day. */
  private rested: string | null = null
  private rest: ReturnType<typeof setTimeout> | null = null
  /** What the pointer is at, also before it is shown: moving on within it is no news. */
  private at = ''
  /** Shown on the case for as long as the pointer or the arrow keys are at it; without one, what was there before. */
  peek(name: string) {
    if (name === this.at) return
    this.at = name
    if (this.rest) clearTimeout(this.rest)
    this.rest = setTimeout(() => {
      this.rest = null
      if (this.app.editor.open || this.page === 'new') { this.rested = null; return }
      if (name) { this.rested ??= this.selected; this.look(name) } else if (this.rested !== null) { this.look(this.rested); this.rested = null }
    }, name ? 130 : 90)
  }
  /** It was chosen, or gone to by a click: it stays. */
  settleOn(name: string) { if (this.rest) clearTimeout(this.rest); this.rest = null; this.at = ''; this.rested = null; if (name && !this.app.editor.open && this.page !== 'new') this.look(name) }
  /** What didn't open, once more. */
  again: () => void = () => {}
  /** A step within a page takes Esc and says so; without one the page itself closes. */
  onBack: (() => boolean) | null = null
  /** The case drawn without depth: chosen in the menu, or because this PC can't do the other one. */
  flat = false
  constructor(private app: App) {
    try { this.flat = typeof document !== 'undefined' && localStorage.getItem(FLAT) === '1' } catch { /* with depth, then */ }
  }
  /** Chosen, so it is kept. */
  drawFlat(on: boolean) {
    try { if (on) localStorage.setItem(FLAT, '1'); else localStorage.removeItem(FLAT) } catch { /* for as long as the window is open */ }
    this.set({ flat: on })
  }
  set(o: Partial<Ui>) { Object.assign(this, o); this.app.changed() }

  private settle: ReturnType<typeof setTimeout> | null = null
  /** Shown once the pointer has rested on it for a moment, and gone a moment after it left; what is chosen stays. */
  tryOn(t: Trying | null) {
    if (this.settle) clearTimeout(this.settle)
    this.settle = setTimeout(() => { this.settle = null; if (!this.trying?.kept && (t || this.trying)) this.set({ trying: this.page === 'editor' || (this.page === 'ask' && t?.what === 'idea') ? t : null }) }, t ? 130 : 90)
  }
  keepTrying(t: Trying) { if (this.settle) clearTimeout(this.settle); this.settle = null; this.set({ trying: { ...t, kept: true } }) }
  tried() { if (this.settle) clearTimeout(this.settle); this.settle = null; if (this.trying) this.set({ trying: null }) }
  remember(hex: string) { this.set({ recent: [hex, ...this.recent.filter((c) => c !== hex)].slice(0, 8) }) }
  look(name: string) { if (name !== this.selected) { this.set({ selected: name }); this.app.looks.want(name) } }
  names() { return [...this.app.engine.themes.map((t) => t.name), ...this.app.editor.drafts.map((d) => d?.name).filter(Boolean)] as string[] }
  inUse(name: string) {
    const a = this.app, s = a.engine.status, slugs = a.engine.byName[name]?.omarchy_slugs
    if (name === a.activeTheme) return 'on the case. Put another theme on first'
    if (name === s?.day_theme) return 'your day theme. Choose another one for the day first'
    const t = a.times.list.find((x) => x.theme === name)
    if (t) return `your ${word(t)} theme. Choose another one for ${spoken(t)} first`
    return slugs?.length ? `paired with ${Format.listWords(slugs.map((x: string) => Format.themeName(x)))}. Pair another theme with ${slugs.length > 1 ? 'them' : 'it'} first` : ''
  }

  /** A theme is open to be changed by hand, and stays so after a save. */
  get editing() { return this.page === 'editor' || this.page === 'screen' }

  // ---- going somewhere
  go(page: 'themes' | 'automatic' | 'ask') {
    if (page === this.page) return
    if (this.page === 'screen') this.app.media.closeScreen()
    const from = this.editing && page === 'ask' ? 'editor' : ''
    if (page !== 'ask' && this.app.editor.open) { this.cameFrom = ''; this.leaveEditor() }
    this.leave()
    this.cameFrom = from
    if (page === 'automatic') { this.app.omarchy.open(); this.app.desktop.open(this.app.desktop.home) }
    this.set({ page })
    if (page === 'ask') void this.app.ask.open()
  }
  /** A draft that somebody else works on: shown in the drawing, without leaving the page. */
  async openDraft(name: string) {
    const ed = this.app.editor, v = ed.view
    if (ed.open) ed.close(!v || v.mode !== 'edit' || v.dirty === true || ed.pending)
    this.leave()
    this.set({ selected: name, resumed: false })
    const opened = ed.edit(name)
    ed.hold()
    await opened
  }
  /** From the conversation to every colour and light of its theme, one by one. */
  byHand() { this.cameFrom = this.cameFrom === 'editor' ? '' : 'ask'; this.set({ page: 'editor' }) }
  private leave() {
    if (this.rested !== null) this.settleOn(this.rested)
    if (this.page === 'automatic') { this.app.omarchy.close(); this.app.desktop.close() }
    this.draftPalette = null
    this.trying = null
    this.part = ''
    this.goTo = ''
  }
  edit(name: string, part = '') {
    const block = name && this.app.editor.blockOf(name)
    if (block) this.app.engine.say('no-edit', Format.editBlockText(block), false, block === 'v2' ? { action: 'copy', about: name } : block === 'no-profile' ? { action: 'detect' } : {})
    if (!name || block) return
    this.leave()
    const ed = this.app.editor
    this.again = () => this.edit(name, part)
    this.app.engine.say('kept', '')
    this.cameFrom = ''
    this.set({ page: 'editor', selected: name, resumed: ed.waiting(name) && !ed.touched.has(name), variationsOpen: false, goTo: part, part })
    void this.app.editor.edit(name)
  }
  startNew(from = '') {
    if (this.app.editor.blockOf()) return
    this.leave()
    this.before = this.selected
    this.set({ page: 'new', newFrom: from, newName: '' })
  }
  closeNew() { this.leave(); this.look(this.before || this.app.activeTheme); this.set({ page: 'themes' }) }
  /** A copy needs only a name. */
  duplicate(name: string) {
    if (!name || this.app.editor.blockOf()) return
    this.set({ ask: { title: `Duplicate ${Format.themeName(name)}`, text: 'Choose a name for the copy. It opens for you to change.', confirm: 'Duplicate',
      name: { value: Format.freeDisplay(`${Format.themeName(name)} copy`, this.names()), taken: this.names(), current: '' }, done: (slug) => void this.create(slug, name, null) } })
  }
  async create(name: string, from: string, palette: Record<string, string> | null, variations = false) {
    this.leave()
    this.cameFrom = ''
    this.trial = variations ? { name, from } : { name: '', from: '' }
    this.set({ page: 'editor', selected: name, resumed: false, variationsOpen: variations })
    this.again = () => { if (this.app.editor.errorCode === 'exists') this.startNew(from); else void this.create(name, from, palette, variations) }
    await this.app.editor.create(name, from, palette)
    if (this.app.editor.view && this.app.editor.name === name) {
      this.start = null
      if (variations) this.app.editor.wantVariations(true)
      if (this.app.engine.power('lights') === 'on') this.app.editor.previewNow()
    }
  }
  /** The theme's variations, tried on a copy: the theme itself stays as it is. */
  variations(name: string) {
    if (this.app.editor.blockOf()) return
    const n = Format.themeName(name), issue = Format.nameIssue(n, this.names())
    void this.create(Format.slugify(issue?.fix || n), name, null, true)
  }
  /** Unsaved changes stay in the draft; one that was only looked at leaves nothing behind. */
  leaveEditor() {
    const e = this.app.editor, name = e.name, unsaved = e.unsaved, saving = e.sending || e.saveWaiting
    if (this.cameFrom === 'ask') { this.cameFrom = ''; this.leave(); this.set({ page: 'ask' }); return }
    if (this.trial.name === name && e.view && !e.touched.has(name) && !saving) { const { from } = this.trial; this.closeEditor(false); this.look(from); return }
    this.closeEditor(!e.view || unsaved)
    if (unsaved && !saving) this.app.engine.say('kept', `Your changes to ${Format.themeName(name)} are kept, but not saved yet.`)
  }
  save() { void this.app.editor.save({ apply: null }) }
  closeEditor(keep: boolean) {
    const name = this.app.editor.name, from = String(this.app.editor.view?.from ?? ''), known = this.app.engine.byName
    this.app.editor.close(keep)
    this.leave()
    this.set({ page: this.page === 'ask' || this.cameFrom === 'ask' ? 'ask' : 'themes', selected: known[name] ? name : known[from] ? from : this.app.activeTheme })
    this.cameFrom = ''
    this.app.looks.stale()
  }
  /** Out of a page that broke, whatever was on it. What isn't saved stays in the draft. */
  home() {
    if (this.app.editor.open) this.app.editor.close(!this.app.editor.view || this.app.editor.unsaved)
    this.leave()
    this.set({ page: 'themes' })
  }
  /** The editor closed by itself: the theme is saved, and couldn't be opened again. */
  closed(name: string) { this.leave(); this.cameFrom = ''; this.set({ page: this.page === 'ask' ? 'ask' : 'themes', selected: name }) }
  openScreen(role: string) {
    if (this.page !== 'editor' && this.page !== 'screen') return
    this.app.media.closeScreen()
    this.app.media.openScreen(role)
    this.set({ page: 'screen', part: role, goTo: '', trying: null })
  }
  closeScreen() { this.app.media.closeScreen(); this.set({ page: 'editor', part: '' }) }
  /** A click in the drawing: what is under the pointer opens where it is edited. */
  pick(id: string) {
    if (this.page === 'new') return
    const screen = id.startsWith('screen.') && !id.endsWith('.ring')
    if (this.page === 'editor' || this.page === 'screen' || (this.page === 'ask' && this.app.editor.open)) {
      if (this.page === 'ask') this.byHand()
      if (screen) { if (this.app.media.screen(id)) this.openScreen(id) }
      else { if (this.page === 'screen') this.app.media.closeScreen(); this.set({ page: 'editor' }); this.aim(id) }
    } else this.edit(this.selected, id)
  }
  /** A fan is first all fans, as long as it looks like them, and with another click the group it is in. */
  aim(id: string) {
    const p = this.app.parts, u = p?.byId[id]
    if (!u) return
    const up = p!.byId[u.parent], inside = !!up && (this.part === up.id || p!.byId[this.part]?.parent === up.id)
    const to = up && !inside && !p!.own(u) ? up.id : id
    this.set({ part: to, goTo: to })
  }

  // ---- asking first
  close() { this.set({ ask: null }) }
  /** Puts a theme on the case; again, over the theme of a time of the day, or without what was changed since, only after a question. */
  /** `then` hears the moment it goes to the engine: at once, or after a question. */
  apply(name: string, then?: (sent: Promise<boolean>) => void) {
    const ed = this.app.editor
    if (!name) return
    if (!ed.waiting(name)) { this.put(name, then); return }
    this.set({ ask: { title: 'With your latest changes?', text: `${Format.themeName(name)} has changes that aren't saved yet.`, confirm: 'Save and put on', done: () => this.over(name, () => void ed.saveDraft(name, true)),
      ...(this.app.engine.byName[name] && { other: { label: 'Without them', done: () => this.put(name, then, true) } }) } })
  }
  /** The open theme: what isn't saved yet is saved with it. */
  putOpen(before?: () => void) {
    const ed = this.app.editor
    if (ed.unsaved) this.over(ed.name, () => { before?.(); void ed.save({ apply: true }) })
    else this.put(ed.name)
  }
  private put(name: string, then?: (sent: Promise<boolean>) => void, sure = false) {
    const n = Format.themeName(name), go = (of?: { id: string; had: string }) => { const sent = this.app.pick(name, of); then?.(sent) }, now = this.app.times.now, had = String(this.app.activeTheme)
    if (!sure && name === this.app.activeTheme && this.app.engine.themeState(name) === 'active')
      this.set({ ask: { title: 'Apply again?', text: `Put ${n} on the case again?`, confirm: 'Apply again', done: () => go() } })
    else this.over(name, () => go(), () => go(now && { id: now.id, had }))
  }
  /** In the hours of a time of the day another theme takes its place only on purpose: until they are over and as the day's,
   *  or as the theme of that time. `mine` does the same after that time has it. */
  private over(name: string, go: () => void, mine = go) {
    const sc = this.app.engine.status?.schedule, held = sc?.period && sc.period !== DAY && !sc.override ? String(sc.theme) : '', n = Format.themeName(name), t = this.app.times.now
    if (!held || name === held || this.app.activeTheme !== held) { go(); return }
    const w = t ? word(t) : sc.period
    this.set({ ask: { title: `${n} instead of the ${w} theme?`, text: `${Format.themeName(held)} is on until ${Format.clock(sc.next_boundary)}. If you put ${n} on now, it stays after that too: it becomes your day theme.`, confirm: 'Put it on now', done: go,
      // Only a theme that is there already can be given to a time.
      ...(t && this.app.engine.byName[name] && { other: { label: `Make it the ${w} theme`, done: () => void this.app.times.one(t.id).write({ theme: name }).then((ok) => { if (ok) mine() }) } }) } })
  }
  /** What a theme can be on for: the day, the times there are, and the ones that could be. */
  timesFor(name: string): { id: string; name: string; icon: string; note: string; has: boolean; set: boolean }[] {
    const a = this.app, { times } = a, is = (t: string) => (t === name ? 'This one' : Format.themeName(t)), any = times.list.length > 0
    if (!a.engine.status || a.engine.minor < 11) return []
    return [...times.list.map((t) => ({ id: t.id, name: t.name, icon: t.icon, note: `${is(t.theme)}, ${t.today === false ? 'not today' : `${Format.clock(t.start)} to ${Format.clock(t.end)}`}${t.enabled ? '' : ', off'}`, has: t.theme === name && t.enabled, set: true })),
      ...(any ? [{ id: DAY, name: 'Day', icon: DAY, note: `${is(times.theme(DAY))}, all other hours`, has: times.theme(DAY) === name, set: true }] : []),
      ...(times.list.length < MOST ? PRESETS.filter((p) => !times.find(p.id)).map((p) => ({ id: p.id, name: `Add ${p.name.toLowerCase()}`, icon: p.id, note: '', has: false, set: false })) : [])]
  }
  /** A theme gets a time of the day, from wherever the theme is seen, and can lose it again. */
  async giveTime(name: string, id: string) {
    const a = this.app, { times } = a, was: Time | undefined = times.find(id), had = times.theme(id), now = times.holds(id), n = Format.themeName(name)
    const ok = id === DAY || was ? await times.choose(id, name) : !!(await times.add(id, { theme: name }))
    if (!ok) { a.engine.say('time-given', times.problem(id) || "That isn't saved. Try again.", true); return }
    if (was && !was.enabled) await a.turn(id, true)
    if (now || (!was && id !== DAY && (await times.begin(id)))) return     // it goes on the case, and that is told with its own way back
    const t = times.find(id)
    a.engine.say('time-given', `${n} is your ${t ? word(t) : 'day'} theme${t ? `, ${fromTo(t)}` : ' now'}.`, false, { action: 'untime', about: name })
    this.untime = async () => {
      if (!was && id !== DAY) { await times.remove(id, true); return }
      await times.one(id).write({ theme: had })
      if (was && !was.enabled) await a.turn(id, false)
    }
  }
  untime: () => Promise<void> = async () => {}
  askRename(name: string, done = (slug: string) => void this.app.editor.rename(name, slug)) {
    const n = Format.themeName(name)
    this.set({ ask: { title: `Rename ${n}`, text: 'Choose a new name for this theme.', confirm: 'Rename', name: { value: n, taken: this.names(), current: name }, done } })
  }
  askDelete(name: string, open = false) {
    const use = this.inUse(name), n = Format.themeName(name)
    this.set({ ask: use ? { title: `Can't delete ${n}`, text: `${n} is ${use}.`, confirm: '', cancel: 'OK', done: () => {} }
      : { title: `Delete ${n}?`, text: `It moves to a trash folder, and you can undo it.${this.app.editor.waiting(name) || (open && this.app.editor.unsaved) ? " The changes you haven't saved go for good." : ''}`, confirm: 'Delete', danger: true, done: () => {
          if (open) this.closeEditor(false)
          if (this.selected === name) this.look(this.app.activeTheme)
          void this.app.editor.delete(name)
        } } })
  }
  askDiscard() {
    const ed = this.app.editor, n = Format.themeName(ed.name), edit = ed.view?.mode === 'edit'
    this.set({ ask: { title: 'Discard changes?', text: edit ? `Discard your changes to ${n}? It goes back to how it was saved.` : `Discard ${n}? It was never saved.`, confirm: 'Discard', danger: true,
      done: () => { this.resumed = false; if (edit) void ed.revert(); else this.closeEditor(false) } } })
  }
  /** The same for one that isn't open. */
  askDrop(name: string) {
    const n = Format.themeName(name), saved = !!this.app.engine.byName[name]
    this.set({ ask: { title: 'Discard changes?', text: saved ? `Discard your changes to ${n}? It goes back to how it was saved.` : `Discard ${n}? It was never saved.`, confirm: 'Discard', danger: true, done: () => void this.app.editor.discard(name) } })
  }
  askSaveAs() {
    const ed = this.app.editor, n = Format.themeName(ed.name)
    this.set({ ask: { title: 'Save as a copy', text: `Save your changes as a new theme. ${n} stays as it was.`, confirm: 'Save copy',
      name: { value: Format.freeDisplay(`${n} copy`, this.names()), taken: this.names(), current: '' }, done: (slug) => void ed.save({ apply: false, asName: slug }) } })
  }
  askReplace(theme: string) {
    const cur = Format.themeName(this.app.omarchy.current)
    this.set({ ask: { title: "Replace the theme's look?", text: `${cur} has a look already. ${Format.themeName(theme)} takes its place; the old one is kept as a backup.`, confirm: 'Replace', done: () => this.app.omarchy.bundle(theme, true) } })
  }

  // ---- lists
  get groups(): { saved: Theme[]; omarchy: Theme[]; shown: Theme[]; total: { saved: number; omarchy: number } } {
    const a = this.app, s = a.engine.status, q = this.search.trim().toLowerCase()
    // One that is still going on keeps its place until it is there, so that the cards move once.
    const day = s?.day_theme && a.engine.themeState(s.day_theme) !== 'applying' ? s.day_theme : ''
    const rank = (n: string) => (n === a.activeTheme ? 0 : n === day ? 1 : a.times.of(n).length ? 2 : 3)
    const by = (x: Theme, y: Theme) => rank(x.name) - rank(y.name) || (x.name < y.name ? -1 : 1)
    const auto = (t: Theme) => t.auto === true
    const hit = (t: Theme) => !q || t.name.includes(q) || Format.themeName(t.name).toLowerCase().includes(q)
    const all = [...a.engine.themes].sort(by), saved = all.filter((t) => !auto(t)), omarchy = all.filter(auto)
    const one = this.filter === 'omarchy' ? [] : saved.filter(hit), two = this.filter === 'saved' ? [] : omarchy.filter(hit)
    return { saved: one, omarchy: two, shown: [...one, ...two], total: { saved: saved.length, omarchy: omarchy.length } }
  }
  /** "Last change: Sakura applied at 14:02 · 21 s" */
  get lastRun(): string {
    const r: Json = this.app.engine.lastRun
    if (!r?.op) return ''
    const kind = Format.kindOf(r.op, r.target), failed = r.rc !== 0, f = failed ? ' failed' : ''
    const what = kind === 'theme' ? Format.themeName(r.theme) + (failed ? ' failed' : r.skipped ? ' skipped' : r.missed_devices?.length ? ' partly applied' : ' applied')
      : r.op === 'on' || r.op === 'off' ? `${cap(Format.powerWhat(r.target))} ${r.op}${f}` : r.op === 'clips-next' ? `Next video${f}`
      : r.op === 'detect' ? (failed ? 'Hardware detection failed' : 'Hardware detected') : Format.opShort(r.op, r.target, r.theme) + f
    const took = r.ended && r.started ? r.ended - r.started : null
    return `Last change: ${what} at ${Format.hhmm(r.ended)}${took !== null && !failed ? ` · ${took < 60 ? `${took} s` : Format.mmss(took)}` : ''}`
  }
}
