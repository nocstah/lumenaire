import { ArrowUp, CaretDown, Check, PencilSimple, Stop } from '@phosphor-icons/react'
import { useEffect, useLayoutEffect, useMemo, useRef, type ReactNode } from 'react'
import * as Format from '@js/Format.js'
import * as LedColor from '@js/LedColor.js'
import * as Palette from '@js/Palette.js'
import { app, useApp } from '../core/app'
import { hourOf, type Item, type Offer, type Said } from '../core/ask'
import { PRESETS, spoken } from '../core/hours'
import { ruleOf, spelled } from '../core/sun'
import { alike } from '../core/store'
import { Button, cx, IconButton, Menu, Say } from '../ui/kit'
import { DARK, Strip, type StripLight } from '../ui/Strip'
import { useSaving } from './Saving'
import { AppMenu, Tabs } from './Shell'

/** Say it in words: an agent on this PC works on the theme, and the drawing follows. */
export function Ask() {
  const v = useApp((a) => ({ any: a.ask.items.length > 0, none: a.ask.agents?.length === 0, busy: a.ask.busy }), alike)
  return (
    <section tabIndex={-1} className="pane ask" aria-label="Ask">
      <div className="bar"><Tabs />{v.any && <Button kind="quiet" small disabled={v.busy} onClick={() => app.ask.clear()}>New conversation</Button>}<AppMenu /></div>
      {v.none ? <NoAgent /> : v.any ? <Lines /> : <Start />}
      {!v.none && <div className="ask-foot"><Draft /><Composer /></div>}
    </section>
  )
}

/** Words to begin with, and one way that each could look: the drawing wears it while you look at the words. */
const three = (primary: string, secondary: string, accent: string) => ({ primary, secondary, accent })
const IDEAS: { text: string; palette: Record<string, string> | null; effect?: { name: string; period: number; floor?: number; spread?: number } }[] = [
  { text: 'A rainy night in Tokyo', palette: three('0a7dff', 'ff2f9e', '12d6ff'), effect: { name: 'rain', period: 9, floor: 0.12 } },
  { text: 'Embers in a dark room', palette: three('ff4a00', 'c21400', 'ff8a1f'), effect: { name: 'ember', period: 9, floor: 0.14 } },
  { text: 'Something calm to read by', palette: three('ff9b4a', 'ffb673', 'ff7f3a'), effect: { name: 'breathe', period: 16, floor: 0.55 } },
  { text: 'Like my desktop theme, but softer', palette: null, effect: { name: 'drift', period: 14, spread: 1 } },
  { text: 'Lights out at eleven', palette: three('000000', '000000', '000000') },
]
function Idea({ i }: { i: (typeof IDEAS)[number] }) {
  const toml = useApp((a) => a.palette?.colors ?? '')
  const c = useMemo(() => {
    const d = i.palette ?? (Palette.fromDesktop(toml) as Record<string, string> | null)
    return d && !i.palette ? Object.fromEntries(Object.entries(d).map(([k, h]) => [k, LedColor.mix(h, 'ffffff', 0.28)])) : d
  }, [toml])
  const light = useMemo<StripLight>(() => (!c ? DARK : i.effect ? { effect: i.effect.name, period: i.effect.period, floor: i.effect.floor, spread: i.effect.spread, colors: [c.primary, c.secondary, c.accent] } : DARK), [c])
  const look = c && { what: 'idea' as const, name: i.text, title: i.text, palette: c, effect: i.effect }
  return <li><button type="button" onClick={() => { app.ui.tried(); void app.ask.say(i.text) }} onPointerEnter={(e) => { if (e.pointerType !== 'touch') app.ui.tryOn(look) }} onPointerLeave={() => app.ui.tryOn(null)} onFocus={(e) => { if (e.currentTarget.matches(':focus-visible')) app.ui.tryOn(look) }} onBlur={() => app.ui.tryOn(null)}><Strip lit light={light} n={18} quick />{i.text}</button></li>
}
function Start() {
  const v = useApp((a) => ({ agent: a.ask.agent?.name ?? '', open: a.editor.open ? Format.themeName(a.editor.name) : '' }), alike)
  return (
    <div className="scroll"><div className="ask-start">
      <h1>{v.open ? `What should ${v.open} be like?` : 'What should it feel like?'}</h1>
      <p>Say it in your own words and watch the case here. The real one stays as it is until you put it on.</p>
      {!v.open && <ul>{IDEAS.map((i) => <Idea key={i.text} i={i} />)}</ul>}
      {v.agent && <p className="ask-note">{v.agent} on this PC does the work, with your own account. It sees your themes, the parts in your case, and the pictures and videos you can choose from for its screens. Nothing else on this PC.</p>}
    </div></div>
  )
}
function NoAgent() {
  return <div className="scroll"><div className="nothing"><p>This works with an AI agent on this PC, and none is here yet. Install Claude Code or Codex, sign in to it once in a terminal, and it shows up here.</p><Button onClick={() => void app.ask.load()}>Look again</Button></div></div>
}

type Line = Item | { id: string; who: 'steps'; texts: string[] }
const lines = (items: Item[]): Line[] => {
  const out: Line[] = []
  let offers: Line[] = []           // a button comes after the words about it
  for (const i of items) {
    const last = out[out.length - 1]
    if (i.who === 'you') { out.push(...offers, i); offers = [] }
    else if (i.who === 'offer') offers.push(i)
    else if (i.who !== 'did') out.push(i)
    else if (last?.who === 'steps') last.texts.push(i.text)
    else out.push({ id: i.id, who: 'steps', texts: [i.text] })
  }
  return [...out, ...offers]
}
function Lines() {
  const items = useApp((a) => a.ask.items), busy = useApp((a) => a.ask.busy), box = useRef<HTMLDivElement>(null), stay = useRef(true)
  // It stays at the end, unless somebody has scrolled back to read.
  useLayoutEffect(() => { const e = box.current; if (e && stay.current) e.scrollTop = e.scrollHeight }, [items, busy])
  const list = lines(items), last = list.findLast((l) => l.who !== 'offer')
  // It stopped before it was done: the same words again, without typing them.
  const asked = busy || (last?.who !== 'trouble' && last?.who !== 'note') ? '' : items.findLast((i): i is Said => i.who === 'you')?.text ?? ''
  return (
    <div className="scroll" ref={box} onScroll={(e) => { const t = e.currentTarget; stay.current = t.scrollHeight - t.scrollTop - t.clientHeight < 60 }}>
      <div className="talk" role="log" aria-label="Conversation">
        {list.map((l) => l.who === 'steps' ? <Steps key={l.id} texts={l.texts} on={busy && l === last} /> : l.who === 'offer' ? <Card key={l.id} o={l} /> : <Words key={l.id} l={l} />)}
        {asked && <Button small className="again" onClick={() => void app.ask.say(asked)}>Try again</Button>}
        {busy && last?.who !== 'steps' && <p className="steps on"><span>{last?.who === 'you' ? 'Thinking' : 'Working'}</span></p>}
      </div>
    </div>
  )
}
const Steps = ({ texts, on }: { texts: string[]; on: boolean }) => <p className={cx('steps', on && 'on')}>{texts.map((t, i) => <span key={i}>{t}</span>)}</p>
function Words({ l }: { l: Said }) {
  if (l.who === 'note' || l.who === 'trouble') return <Say text={l.text} level={l.who === 'trouble' ? 'urgent' : ''} />
  return <div className={l.who}>{l.text.replace(/\*\*|`/g, '').split(/\n{2,}/).map((t, i) => <p key={i}>{t}</p>)}</div>
}

const at = (v: string) => { const r = ruleOf(v); return r ? (r.by ? spelled(r) : r.what) : Format.clock(v) }
const HOURS = (o: Offer) => [o.from && `from ${at(o.from)}`, o.to && `until ${at(o.to)}`].filter(Boolean).join(' ')
function offerWords(o: Offer, desk: string): { text: ReactNode; button: string; done: string } {
  const n = Format.themeName(o.theme ?? ''), thing = o.what === 'screens' ? 'screens' : 'lights'
  switch (o.what) {
    case 'put_on': return { text: <><strong>{n}</strong> is ready.</>, button: 'Put on the case', done: 'Sent to the case' }
    case 'save': return { text: <>Keep <strong>{n}</strong> with your themes.</>, button: 'Save', done: 'Saved' }
    case 'show_live': return { text: <>See <strong>{n}</strong> on the real case. Nothing is saved.</>, button: 'Show it live', done: 'Shown' }
    case 'night': case 'morning': case 'time': {
      const id = hourOf(o).trim().toLowerCase(), is = PRESETS.find((p) => p.id === id), t = is ?? { id: '', name: hourOf(o) }
      return { text: <><strong>{n}</strong> {id === 'night' || id === 'morning' ? `every ${id}` : `for ${spoken(t)} every day`}{HOURS(o) && `, ${HOURS(o)}`}.{(o.wake ?? id === 'morning') && ' Lights that are off come on for it.'}</>,
        button: id === 'night' || id === 'twilight' ? `Use at ${id}` : is ? `Use ${id === 'midday' ? 'at' : 'in the'} ${id}` : `Use for ${t.name}`, done: `${is?.name ?? t.name} theme set` }
    }
    case 'pair': return { text: <><strong>{n}</strong> whenever your desktop is {desk || 'this theme'}.</>, button: 'Pair them', done: 'Paired' }
    default: return { text: `Turn the ${thing} ${o.on ? 'on' : 'off'}.`, button: o.on ? 'Turn on' : 'Turn off', done: o.on ? 'Turned on' : 'Turned off' }
  }
}
function Card({ o }: { o: Offer }) {
  const v = useApp((a) => {
    const e = a.engine, kind = o.what === 'screens' ? 'screens' : 'lights', known = !o.theme || a.ask.knows(o.theme)
    const why = !known ? "That theme isn't there any more." : a.ask.busy ? 'It is still working on it.' : (o.what === 'lights' || o.what === 'screens') && !e.canChange(kind) ? e.waitReason
      : o.what === 'show_live' && e.power('lights') !== 'on' ? 'The lights are off.' : a.ask.saving ? 'Saving…' : o.what === 'pair' && !a.omarchy.current ? "Your desktop's theme isn't known." : ''
    return { why, desk: Format.themeName(a.omarchy.current), hours: hourOf(o) ? a.times.problem(hourOf(o)) : '' }
  }, alike)
  const w = offerWords(o, v.desk)
  return (
    <div className={cx('offer', o.state)}>
      <p>{w.text}</p>
      {o.state === 'done' ? <span className="offer-done"><Check size={16} weight="bold" aria-hidden />{w.done}</span> : <Button kind="primary" disabled={!!v.why} tip={v.why} onClick={() => void app.ask.accept(o)}>{w.button}</Button>}
      {o.state === 'open' && <Say text={v.hours} level="urgent" />}
    </div>
  )
}

/** The theme that is open, and what can be done with what was made of it. */
function Draft() {
  const s = useSaving(), e = useApp((a) => ({ name: a.editor.name, view: !!a.editor.view, error: a.editor.error, detail: a.editor.errorDetail, busy: a.ask.busy }), alike)
  if (!e.view) return null
  return (
    <div className="ask-draft">
      <p><strong>{Format.themeName(e.name)}</strong> <span>{s.saving ? 'Saving…' : s.unsaved ? (s.mode === 'edit' ? 'changed, not saved yet' : 'new, not saved yet') : 'open, nothing changed'}</span></p>
      <Button small kind="quiet" icon={PencilSimple} tip="Every colour and light, one by one" onClick={() => app.ui.byHand()}>Edit by hand</Button>
      <Button small kind="quiet" disabled={!s.undo || e.busy} tip="As it was before the last answer or change" onClick={() => app.editor.undo()}>Undo</Button>
      {s.unsaved && <Button small kind="quiet" disabled={e.busy} onClick={() => app.ui.askDiscard()}>Discard</Button>}
      {s.unsaved && <Button small disabled={!s.can || e.busy} tip={s.block} onClick={() => app.ui.save()}>{s.applies ? 'Save and apply' : 'Save'}</Button>}
      <Say text={e.error} level="urgent" tip={e.detail} />
    </div>
  )
}

/** The light of the theme in the drawing, along the lower edge while the agent works. */
function Working({ busy }: { busy: boolean }) {
  const colors = useApp((a) => (a.parts?.moving() ?? (a.engine.byName[a.ui.selected]?.swatch ?? []).slice(0, 4).map((c) => c.replace('#', ''))), alike)
  const light = useMemo(() => ({ colors: colors.length ? colors : ['8fa8ff'], ...(busy && colors.length > 1 ? { effect: 'drift', period: 5, spread: 1 } : {}) }), [colors, busy])
  return <Strip edge light={light} n={64} className={cx('working', busy && 'on')} />
}
function Composer() {
  const v = useApp((a) => ({ text: a.ask.text, busy: a.ask.busy, error: a.ask.error, agent: a.ask.agent, all: a.ask.agents ?? [], any: a.ask.items.length > 0, saving: a.ask.saving }), alike), box = useRef<HTMLTextAreaElement>(null)
  useEffect(() => { box.current?.focus({ preventScroll: true }) }, [])
  const ready = !!v.text.trim() && !v.busy && !v.saving && !!v.agent
  return (
    <form className="composer" onSubmit={(e) => { e.preventDefault(); if (ready) void app.ask.say() }}>
      <textarea ref={box} rows={1} value={v.text} maxLength={4000} aria-label="What you would like" placeholder={v.any ? 'Calmer, less red…' : 'Warm light behind frosted glass…'}
        onChange={(e) => { app.ask.text = e.target.value; app.changed() }} onKeyDown={(e) => { if (e.key === 'Enter' && !e.shiftKey && !e.nativeEvent.isComposing) { e.preventDefault(); if (ready) void app.ask.say() } }} />
      <Working busy={v.busy} />
      <div className="composer-row">
        {v.all.length > 1 && v.agent ? <Menu align="start" items={() => v.all.map((a) => ({ key: a.id, label: a.name, icon: a.id === v.agent!.id ? Check : undefined, run: () => app.ask.choose(a.id) }))}><button type="button" className="agent-pick" aria-label={`Agent: ${v.agent.name}`}>{v.agent.name}<CaretDown size={13} weight="bold" aria-hidden /></button></Menu> : <span className="agent-one">{v.agent?.name ?? '\u00a0'}</span>}
        <Say text={v.error} level="urgent" />
        {v.busy ? <IconButton className="send" icon={Stop} weight="fill" size={16} label="Stop" onClick={() => app.ask.stop()} /> : <IconButton type="submit" className={cx('send', ready && 'ready')} icon={ArrowUp} label="Send" tip="Send  Enter" disabled={!ready} onClick={() => box.current?.form?.requestSubmit()} />}
      </div>
    </form>
  )
}
