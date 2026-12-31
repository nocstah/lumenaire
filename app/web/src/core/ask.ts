import type { App } from './app'

export interface Said { id: string; who: 'you' | 'agent' | 'did' | 'note' | 'trouble'; text: string }
/** Which time of the day an offer is about. */
export const hourOf = (o: Offer) => (o.what === 'time' ? o.time ?? '' : o.what === 'night' || o.what === 'morning' ? o.what : '')
export interface Offer { id: string; who: 'offer'; state: 'open' | 'done'; what: 'put_on' | 'save' | 'show_live' | 'lights' | 'screens' | 'time' | 'night' | 'morning' | 'pair'; theme?: string;
  /** time: a preset's id, or the name of one that is there or is to be made. (An older talk has `what` night or morning.) */
  time?: string; on?: boolean; from?: string; to?: string; wake?: boolean }
export type Item = Said | Offer
export interface TalkState { agent: string; busy: boolean; theme: string; items: Item[] }
export interface Agent { id: string; name: string }

const KEPT = 'lumenaire.agent'

/** The conversation with an AI agent (app/ask.py). It works on the draft that is open here;
 *  what reaches the case is an offer, and goes the same way as every other button. */
export class Talk {
  agents: Agent[] | null = null
  busy = false
  theme = ''
  items: Item[] = []
  /** What is being written, kept while another page is open. */
  text = ''
  error = ''
  private chosen = ''
  private used = ''
  /** An offer that waits for its theme to be saved. */
  private waits: Offer | null = null
  /** The offers that were pressed and are not done yet: a second click is not a second time. */
  private pressed = new Set<string>()
  /** What was said before the local server was started again: it doesn't know of it any more, the person does. */
  private before: Item[] = []
  /** Drafts of the agent that were thrown away here. */
  private thrown = new Set<string>()

  constructor(private app: App) {
    try { this.chosen = localStorage.getItem(KEPT) ?? '' } catch { /* it asks again next time */ }
  }
  get agent(): Agent | null {
    const l = this.agents ?? []
    return l.find((a) => a.id === (this.chosen || this.used)) ?? l[0] ?? null
  }
  choose(id: string) {
    this.chosen = id
    try { localStorage.setItem(KEPT, id) } catch { /* as above */ }
    this.app.changed()
  }

  // ---- what the server says
  async load() {
    const r = await this.app.link.asked()
    if (!r) return
    this.agents = r.agents
    if (!r.talk.items.length && this.items.some((i) => i.who === 'you'))
      this.before = [...this.items, { id: `anew-${this.items.length}`, who: 'note', text: "Lumenaire's server was started again, so the agent doesn't remember this. What you say next starts anew." }]
    this.take(r.talk)
    this.app.changed()
  }
  take(t: TalkState) {
    this.busy = t.busy; this.theme = t.theme; this.items = [...this.before, ...t.items]; this.used = t.agent
  }
  /** Somebody threw this draft away. */
  dropped(name: string) { this.thrown.add(name); if (this.theme === name) this.theme = '' }
  /** The draft changed: read it again, or open it when this is the page that shows it. */
  draft(name: string) {
    const ed = this.app.editor
    if (!name) return
    this.theme = name
    this.thrown.delete(name)
    if (ed.open && ed.name === name) void ed.retake(`ask:${this.items.findLast((i) => i.who === 'you')?.id ?? ''}`)
    else if (this.app.ui.page === 'ask') void this.app.ui.openDraft(name)
    else this.app.soon.status.restart()            // it stands with the drafts, wherever somebody is
  }

  /** The page opens: with the draft that was being worked on, unless another theme is open. */
  async open() {
    await this.load()
    const ed = this.app.editor, there = () => ed.drafts.some((d) => d?.name === this.theme)
    if (this.app.ui.page !== 'ask' || ed.open || !this.theme) return
    if (!there()) await this.app.engine.freshStatus()
    if (this.app.ui.page === 'ask' && !ed.open && this.theme && there()) void this.app.ui.openDraft(this.theme)
  }
  async say(text = this.text) {
    const a = this.app, ed = a.editor, words = text.trim()
    if (!words || this.busy || !this.agent) return
    // Its first change would come between: the theme is saved, and closed, any moment now.
    if (this.saving) { this.text = words; this.error = 'The theme is still being saved. Send it when that is done.'; a.changed(); return }
    this.text = ''; this.error = ''
    this.busy = true
    if (ed.open) ed.hold()
    a.changed()
    if (ed.pendingOps.length) await ed.flush()
    const r = await a.link.ask({ do: 'say', text: words, agent: this.agent.id, theme: ed.open ? ed.name : '', look: a.ui.selected })
    if (!r.ok) { this.busy = false; this.error = r.error || "That didn't get through."; this.text = this.text || words }
    a.changed()
  }
  stop() { void this.app.link.ask({ do: 'stop' }) }
  /** A new conversation. The theme stays open. */
  clear() { this.error = ''; this.before = []; this.items = []; this.app.changed(); void this.app.link.ask({ do: 'clear' }) }

  // ---- offers
  get saving() { const ed = this.app.editor; return ed.saveWaiting || ed.state === 'saving' }
  /** Is there a theme by that name: saved, or a draft? */
  knows(name: string) { const a = this.app; return !!a.engine.byName[name] || a.editor.name === name || (name === this.theme && !this.thrown.has(name)) || a.editor.drafts.some((d) => d?.name === name) }
  private done(o: Offer) {
    const mark = (l: Item[]) => l.map((i) => (i.id === o.id ? { ...o, state: 'done' as const } : i))
    this.items = mark(this.items)
    this.before = mark(this.before)
    void this.app.link.ask({ do: 'answered', id: o.id, state: 'done' })
    this.app.changed()
  }
  async accept(o: Offer) {
    if (this.saving || this.pressed.has(o.id) || this.items.some((i) => i.id === o.id && i.who === 'offer' && i.state === 'done')) return
    this.pressed.add(o.id)
    this.error = ''
    await this.carryOut(o)
    this.pressed.delete(o.id)
    this.app.changed()
  }
  private async carryOut(o: Offer) {
    const a = this.app, ed = a.editor, name = o.theme ?? ''
    if (o.what === 'lights' || o.what === 'screens') {
      if (await a.power(o.what, o.on === true)) this.done(o)
      else this.error = `The ${o.what} couldn't be turned ${o.on ? 'on' : 'off'}.`
      return
    }
    if (!this.knows(name)) { this.error = "That theme isn't there any more."; return }
    // What is shown live is a draft; what is put on, saved or used needs one only when there is something to save.
    if (ed.name !== name && (o.what === 'show_live' || !a.engine.byName[name] || ed.drafts.some((d) => d?.name === name))) await a.ui.openDraft(name)
    const v = ed.open && ed.name === name ? ed.view : null, unsaved = !!v && (v.mode !== 'edit' || v.dirty === true || ed.pending)
    if (o.what === 'show_live') {
      if (v) { ed.setPreviewEnabled(true); this.done(o) }
      else this.error = ed.error || "That theme couldn't be opened."
    } else if (unsaved && o.what === 'put_on') a.ui.putOpen(() => { this.waits = o })
    else if (unsaved) { this.waits = o; void ed.save({ apply: false }) }
    else if (o.what === 'put_on') {
      const now: Promise<void>[] = []
      a.ui.apply(name, (sent) => now.push(sent.then((ok) => { if (ok) this.done(o) })))
      await now[0]                                 // behind a question it goes by itself
    }
    else if (o.what === 'save') this.done(o)
    else await this.after(o)
  }
  private async after(o: Offer) {
    if (hourOf(o)) { if (!(await this.app.times.use(hourOf(o), { theme: o.theme, from: o.from, to: o.to, wake: o.wake === undefined ? undefined : o.wake ? 'on' : 'off' }))) return }
    else if (o.what === 'pair') {
      if (!this.app.omarchy.current) { this.error = "Your desktop's theme isn't known, so there is nothing to pair with."; this.app.changed(); return }
      if (!(await this.app.omarchy.map(o.theme!))) { this.error = "They couldn't be paired."; this.app.changed(); return }
    }
    this.done(o)
  }
  /** It couldn't be, or somebody left the theme: whoever saves later didn't press this button. */
  unsaved() { this.waits = null }
  /** A theme was saved, here or in the editor. */
  saved(name: string) {
    const o = this.waits
    this.waits = null
    if (o?.theme === name) void this.after(o)
  }
}

export type AskBody = { do: 'say'; text: string; agent: string; theme: string; look: string } | { do: 'stop' | 'clear' } | { do: 'answered'; id: string; state: 'open' | 'done' }
export type Asked = { agents: Agent[]; talk: TalkState }
