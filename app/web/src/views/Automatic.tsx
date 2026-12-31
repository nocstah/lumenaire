import { Menu as M } from '@base-ui/react/menu'
import { ArrowRight, CaretDown, Check, Plus, Sparkle, Trash, X } from '@phosphor-icons/react'
import { useEffect, useMemo, useRef, useState, type ReactNode } from 'react'
import * as Format from '@js/Format.js'
import * as LedColor from '@js/LedColor.js'
import * as Light from '@js/Light.js'
import * as Palette from '@js/Palette.js'
import { app, useApp } from '../core/app'
import { DAY, MOST, PRESETS, spoken, type Change } from '../core/hours'
import { begun, follows, ruleOf } from '../core/sun'
import { alike } from '../core/store'
import type { Json, Theme } from '../core/types'
import { Button, CopyButton, cx, IconButton, Menu, Row, Say, Segmented, Slider, Switch, Tip, type MenuItem } from '../ui/kit'
import { DARK, Strip } from '../ui/Strip'
import { ThemePicker } from '../ui/ThemePicker'
import { along, clock, DayBand, iconOf, ICONS, joints, minutes, start, type Stretch } from './DayBand'
import { AppMenu, Tabs } from './Shell'
import { Ends } from './When'

/** What changes by itself: at a time of the day, with the desktop's theme, and on the desktop. And what is told while no window is open. */
export function Automatic() {
  return (
    <section tabIndex={-1} className="pane" aria-label="Automatic">
      <div className="bar"><Tabs /><AppMenu /></div>
      <div className="scroll"><div className="body two"><Hours /><div className="col"><Pairing /></div><div className="col"><Wallpaper /><Notices /></div></div></div>
    </section>
  )
}
function Part({ id, title, text, children, end }: { id: string; title: string; text?: ReactNode; children?: ReactNode; end?: ReactNode }) {
  return <section className="section" id={`at-${id}`}><header className={end ? 'with-end' : ''}><div><h2>{title}</h2>{text && <p>{text}</p>}</div>{end}</header>{children}</section>
}

const colours = (t?: Theme) => (t?.swatch ?? []).slice(0, 4).map((c) => c.replace('#', ''))
/** One that is being added: a preset, or one with a name of its own. */
interface Fresh { id: string; name: string; text: string }
const OWN: Fresh = { id: '', name: '', text: 'Give it a name, then choose its theme.' }

/** The day on a band, and the themes that come and go on it by themselves. */
function Hours() {
  const v = useApp((a) => {
    const e = a.engine
    return { ready: !!e.status && e.minor >= 11, now: Math.floor(((e.now - new Date().getTimezoneOffset() * 60) % 86400) / 60), day: colours(e.byName[a.times.theme(DAY)]), sun: a.times.sun, away: a.times.list.filter((t) => t.today === false).map((t) => t.id),
      times: a.times.list.map((t): Stretch => ({ id: t.id, name: t.name, icon: t.icon, from: minutes(t.start), to: minutes(t.end), fromSun: ruleOf(t.start_sun), toSun: ruleOf(t.end_sun), colours: colours(e.byName[t.theme]), on: e.opBusy(`time:${t.id}`) ? e.ops[`time:${t.id}`]?.desired === true : t.enabled })) }
  }, alike)
  const [open, setOpen] = useState(''), [fresh, setFresh] = useState<Fresh | null>(null), was = useRef(-1)
  if (!v.ready) return null
  // One that the sun leaves no hours today is not on the band.
  const seen = v.times.filter((t) => !v.away.includes(t.id)), begins = (was.current = start(seen.filter((t) => t.on), was.current, seen.filter((t) => !t.on))), left = PRESETS.filter((p) => !v.times.some((t) => t.id === p.id)), none = !v.times.length
  // Without any there are two to begin with.
  const offered: Fresh[] = fresh ? [fresh] : none ? [PRESETS[4], PRESETS[0]] : [], full = v.times.length >= MOST
  // Where one is cut short by another: when, and by which.
  const lit = seen.filter((t) => t.on), sun = v.sun?.sunrise && v.sun.sunset && seen.some((t) => t.on && (t.fromSun || t.toSun)) ? { rise: minutes(v.sun.sunrise), set: minutes(v.sun.sunset) } : null, ends = joints(lit), then = (t: Stretch) => { const n = lit.find((x) => x.id === ends.find((j) => j.from === t.id)?.to); return n && n.from !== t.to ? { at: clock(n.from), name: n.name } : null }
  const add = (f: Fresh | null) => { app.times.error = ''; setFresh(f); setOpen('') }
  // What is opened is what the case in the drawing wears.
  const show = (id: string) => { setOpen(id); if (id) app.ui.settleOn(app.times.theme(id)); if (id === DAY) document.getElementById('at-day')?.scrollIntoView({ block: 'nearest' }) }
  const more = (): MenuItem[] => [...left.map((p) => ({ key: p.id, label: p.name, icon: iconOf(p.id), note: p.text, run: () => add(p) })), { key: 'own', label: 'Another time…', icon: iconOf('clock'), line: left.length > 0, run: () => add(OWN) }]
  // The button that was pressed may be gone with what it removed: the keyboard goes on from here.
  const take = (what: string) => setTimeout(() => { if (document.activeElement === document.body) document.querySelector<HTMLElement>(what)?.focus({ preventScroll: true }) }, 60)
  useEffect(() => { take(open ? '.hour.open .hour-name' : '#at-hours header button') }, [v.times.length, open, fresh])
  return (
    <Part id="hours" title="Times of day" text={none ? 'A theme can come on by itself, and go again when its hours are over.' : 'Each has a theme of its own. The day has all other hours.'}
      end={full ? <Button icon={Plus} disabled tip={`${MOST} is the most. Remove one first.`}>Add a time</Button> : <Menu items={more}><Button icon={Plus}>Add a time</Button></Menu>}>
      {!none && <DayBand now={v.now} day={v.day} times={seen} begins={begins} sun={sun} onOpen={show} onRest={(id) => app.ui.peek(id && app.times.theme(id))} onChange={(o) => { for (const { id, ...h } of o) app.times.one(id).set(h) }} />}
      <div className="hours">
        {[...v.times].sort((a, b) => along(a.from, begins) - along(b.from, begins)).map((t) => <Hour key={t.id} id={t.id} then={then(t)} open={open === t.id} onOpen={(o) => show(o ? t.id : '')} />)}
        {offered.map((f) => <Adding key={f.id || 'own'} f={f} now={!!fresh} onDone={(id) => { setFresh(null); setOpen(id) }} onDrop={fresh ? () => add(null) : undefined} />)}
        {!none && <Day any={lit.length > 0} />}
      </div>
    </Part>
  )
}
/** One of them: its hours in words, its theme and its switch. It opens for everything else. */
function Hour({ id, then, open, onOpen }: { id: string; then: { at: string; name: string } | null; open: boolean; onOpen: (o: boolean) => void }) {
  const kind = `time:${id}` as const, box = useRef<HTMLElement>(null)
  const v = useApp((a) => {
    const e = a.engine, s = e.status?.schedule
    return { t: a.times.find(id), want: e.opBusy(kind) ? e.ops[kind]?.desired === true : a.times.find(id)?.enabled === true, busy: e.opBusy(kind), can: e.canChange(kind), why: e.waitReason, error: a.times.one(id).error,
      mine: s?.period === id, until: s?.next_boundary, override: s?.override === true, active: a.activeTheme, going: ['applying', 'queued'].includes(e.themeState(a.times.theme(id))) }
  }, alike), t = v.t
  // Opened from the band it may be out of sight.
  useEffect(() => { if (open) box.current?.scrollIntoView({ block: 'nearest' }) }, [open])
  if (!t) return null
  const set = (o: Change) => app.times.one(id).set(o), I = iconOf(t.icon), instead = v.want && v.mine && v.override && v.active !== t.theme && !v.going, sun = follows(t)
  const away = t.today === false, hours = away ? 'Not today: the sun leaves it no hours' : `${Format.clock(t.start)} to ${Format.clock((v.want && then?.at) || t.end)}${sun && ` with ${sun}`}`
  const text = !v.want ? `Off. ${hours}` : instead ? `${Format.themeName(v.active)} is on instead, until ${Format.clock(v.until)}` : v.mine && v.going ? 'Going on the case…' : v.mine ? `On now, until ${Format.clock(v.until)}` : `${hours}${then ? `, then ${then.name}` : ''}${!t.wake || away ? '' : then ? '. Turns the lights on' : ', turns the lights on'}`
  return (
    <section ref={box} className={cx('hour', open && 'open', !v.want && 'off')} aria-label={t.name}>
      <header>
        <button type="button" className="hour-name" aria-expanded={open} onClick={() => onOpen(!open)}><I size={20} weight="fill" aria-hidden /><span><strong>{t.name}<CaretDown size={12} weight="bold" aria-hidden /></strong><small>{text}</small></span></button>
        <ThemePicker value={t.theme} label={`Theme for ${spoken(t)}`} onPick={(n) => void app.times.choose(id, n)} />
        <Tip text={v.can ? '' : v.why}><span><Switch label={t.name} on={v.want} busy={v.busy} disabled={!v.can} onChange={(on) => void app.turn(id, on)} /></span></Tip>
      </header>
      {instead && <Button small onClick={() => app.ui.apply(t.theme)}>Put {Format.themeName(t.theme)} on now</Button>}
      <Say text={v.error} level="urgent" />
      {open && (
        <div className="hour-in">
          <div className="ctl"><span className="ctl-name">Hours</span><Ends t={t} onFrom={(at) => set(begun(t, at))} onTo={(at) => set({ from: t.start_sun ?? t.start, to: at })} /></div>
          <div className="ctl"><span className="ctl-name">Lights</span><label className="wake"><Switch label={`Turn the lights on for ${spoken(t)}`} on={t.wake} onChange={(on) => set({ wake: on ? 'on' : 'off' })} />Turn them on when they are off</label></div>
          <div className="ctl"><span className="ctl-name">Name</span><NameField value={t.name} label="Name" onChange={(name) => set({ name })} /></div>
          <div className="ctl"><span className="ctl-name">Icon</span><Segmented label="Icon" value={t.icon} options={Object.entries(ICONS).map(([value, i]) => ({ value, label: '', icon: i.icon, tip: i.name }))} onChange={(icon) => set({ icon })} /></div>
          <Button small kind="quiet" icon={Trash} onClick={() => void app.times.remove(id)}>Remove {t.name}</Button>
        </div>
      )}
    </section>
  )
}
/** The day: what is left when the others have their hours. Its theme is always there, so there is nothing to switch. */
function Day({ any }: { any: boolean }) {
  const v = useApp((a) => { const theme = a.times.theme(DAY); return { theme, now: a.times.holds(DAY), active: a.activeTheme, until: a.engine.status?.schedule?.next_boundary, going: ['applying', 'queued'].includes(a.engine.themeState(theme)), error: a.times.one(DAY).error, follows: a.omarchy.available && a.omarchy.detail?.hook_installed === true } }, alike)
  const I = iconOf(DAY), instead = v.now && v.active !== v.theme && !v.going
  const text = instead ? `${Format.themeName(v.active)} is on instead` : v.now && v.going ? 'Going on the case…' : v.now ? `On now${any ? `, until ${Format.clock(v.until)}` : ''}` : 'All other hours'
  return (
    <section className="hour" id="at-day" aria-label="Day">
      <header>
        <div className="hour-name"><I size={20} weight="fill" aria-hidden /><span><strong>Day</strong><small>{text}{v.follows && `. A new desktop theme changes it too`}</small></span></div>
        <ThemePicker value={v.theme} label="Theme for the day" onPick={(n) => void app.times.choose(DAY, n)} />
      </header>
      {instead && <Button small onClick={() => app.ui.apply(v.theme)}>Put {Format.themeName(v.theme)} on now</Button>}
      <Say text={v.error} level="urgent" />
    </section>
  )
}
/** One more. It is there, and on, once it has a theme, and on the case when it is its hour. `now`: asked for just now, so its themes are open. */
function Adding({ f, now, onDone, onDrop }: { f: Fresh; now: boolean; onDone: (id: string) => void; onDrop?: () => void }) {
  const [name, setName] = useState(''), error = useApp((a) => a.times.error), [sent, setSent] = useState(false), I = iconOf(f.id || 'clock'), own = !f.id, [open, setOpen] = useState(false)
  useEffect(() => { if (!now || own) return; const t = setTimeout(() => setOpen(true), 60); return () => clearTimeout(t) }, [])
  const pick = async (theme: string) => { setSent(true); const id = await app.times.add(own ? name.trim() || 'My time' : f.id, { theme }); setSent(false); if (id) { onDone(id); void app.times.begin(id) } }
  return (
    <section className="hour fresh" aria-label={own ? 'Another time' : f.name}>
      <header>
        <div className="hour-name"><I size={20} weight="fill" aria-hidden /><span>{own ? <span className="field"><input autoFocus value={name} maxLength={24} placeholder="Name, such as Gaming" aria-label="Name" spellCheck={false} onChange={(e) => setName(e.target.value)} onKeyDown={(e) => { if (e.key === 'Enter' && name.trim()) { e.preventDefault(); setOpen(true) } }} /></span> : <><strong>{f.name}</strong><small>{f.text}</small></>}</span></div>
        <ThemePicker value="" label={own ? 'Theme for it' : `Theme for ${spoken(f)}`} disabled={sent} open={open} onOpen={setOpen} onPick={(n) => void pick(n)} />
        {onDrop && <IconButton icon={X} label="Don't add it" onClick={onDrop} />}
      </header>
      {(onDrop || sent) && <Say text={error} level="urgent" />}
    </section>
  )
}
/** A name that is kept with Enter, or by going on. Esc takes it back. */
function NameField({ value, label, onChange }: { value: string; label: string; onChange: (v: string) => void }) {
  const [typed, setTyped] = useState<string | null>(null), done = () => { const v = typed?.trim(); setTyped(null); if (v && v !== value) onChange(v) }
  return <span className="field"><input value={typed ?? value} maxLength={24} aria-label={label} spellCheck={false} onChange={(e) => setTyped(e.target.value)} onBlur={done} onKeyDown={(e) => { if (e.key === 'Enter') done(); else if (e.key === 'Escape' && typed !== null) { e.stopPropagation(); setTyped(null) } }} /></span>
}

const HOOK = 'lumenaire install --hook'
function Pairing() {
  const v = useApp((a) => { const o = a.omarchy; return { on: o.available, any: !!o.current, state: o.state, current: o.current, busy: o.busy, error: o.error, tip: o.errorTip, done: o.done, entry: o.entry, detail: o.detail?.current === o.current ? o.detail : null, scene: o.scene, effects: o.effects, agent: o.agent, added: o.added[o.current] ?? '',
    toml: a.palette?.colors ?? '', now: Format.omarchyNow(a.engine.status), themes: a.engine.byName } }, (x, y) => (Object.keys(x) as (keyof typeof x)[]).every((k) => (k === 'now' ? alike(x.now, y.now) : x[k] === y[k])))
  const desk = useMemo(() => [...new Set(Object.entries(Palette.tomlColours(v.toml)).filter(([k]) => /^(accent|red|green|yellow|blue|magenta|cyan|orange)$/.test(k)).map(([, c]) => String(c)))], [v.toml])
  const link = useMemo(() => ({ effect: 'drift', colors: desk.length > 1 ? desk.slice(0, 4) : ['8fa8ff', '101015'], period: 6, spread: 1 }), [desk])
  if (!v.any) return null
  const o = v.state, src = Format.omarchySource(o), name = Format.themeName(v.current), to = String(o.maps_to ?? ''), wears: Json = v.now, theme = v.themes[to]
  const inTheme = o.bundled === true, ours = inTheme && !!to && v.added === to, can = v.on && Format.omarchyCanBundle(v.entry, theme) && !(v.done?.verb === 'bundle' && v.done.theme === to)
  const how = v.busy === 'map' ? 'Changing…' : v.busy === 'unmap' ? 'Getting its look ready…' : ({ map: 'Your choice', bundled: 'The look this theme brings', default: 'Your default', auto: "Made from the theme's colours", none: 'Nothing goes with it yet' } as Record<string, string>)[src]
  const hookless = v.on && v.detail?.hook_installed === false
  const b = v.detail?.bundled, choices = Light.effectOptions(v.effects?.effects ?? [], 'Off', 'They hold still') as Json[]
  const autoOn = Object.values(v.themes).find((t) => t.auto && t.palette), dance = (theme?.auto && theme.palette) || autoOn?.palette
  return (
      <Part id="omarchy" title="With your Omarchy theme" text={hookless ? "The case can change with the desktop's theme. That has to be set up once." : "When you change the desktop's theme, the case changes with it."}>
        {hookless && <Hook />}
        <div className="pairing">
          <div className="desk"><small>Desktop</small><span className="desk-dots" aria-hidden>{desk.slice(0, 7).map((c) => <i key={c} style={{ background: `#${c}` }} />)}</span><strong>{name}</strong></div>
          <span className="link-run" aria-hidden>{v.on && !hookless ? <Strip lit light={link} n={14} quick /> : <ArrowRight size={18} weight="bold" />}</span>
          <div className="goes"><small>Case</small><ThemePicker value={to} like={desk.slice(0, 6).map((c) => `#${c}`)} label={`Case theme for ${name}`} disabled={!v.on || !!v.busy} onPick={(n) => app.omarchy.map(n)} first={src === 'map' ? { text: 'Back to automatic', note: 'The look the theme brings, or one made from its colours', run: () => app.omarchy.unmap() } : undefined} />
            <small className="how">{how}{v.busy || !to ? '' : wears.on ? ', on the case now' : wears.again ? `, on again at ${wears.again}` : ', not on the case now'}</small></div>
        </div>
        {v.error ? <Say text={v.error} level="urgent" tip={v.tip} /> : v.done ? <Say text={v.done.text} level={v.done.caution ? 'warn' : ''} />
          : !v.on ? <Say text="Update the Lumenaire engine to change this here." />
          : b?.present && b.ok === false && src !== 'map' ? <Say level="warn" text={`The look this theme brings can't be used. ${Format.cleanError(b.reason)}.`} /> : null}
        <div className="acts">
          {v.on && wears.offer && <Button disabled={!!v.busy} onClick={() => app.omarchy.map(wears.offer)} tip={wears.held ? 'Your day theme' : 'The theme on the case now'}>Use {Format.themeName(wears.offer)} for this desktop theme</Button>}
          {src === 'map' && <Button kind="quiet" disabled={!!v.busy} onClick={() => app.omarchy.unmap()} tip="The look the theme brings, or one made from its colours">Back to automatic</Button>}
          {can && <Button kind="quiet" disabled={!!v.busy} onClick={() => (inTheme && !ours ? app.ui.askReplace(to) : app.omarchy.bundle(to, ours))} tip="The look then travels with the Omarchy theme, to anyone who installs it">{ours ? "Update the theme's copy" : inTheme ? "Replace the theme's own look" : 'Add it to the Omarchy theme'}</Button>}
          {v.agent && <Button kind="quiet" icon={Sparkle} onClick={() => void app.link.open('design').then((ok) => { if (!ok) app.engine.say('design-failed', "Your agent didn't open. In a terminal: lumenaire omarchy design", true) })} tip={`Opens Omarchy's agent in a terminal, with ${name}'s colours and wallpaper and what your case has`}>Design a look with your agent</Button>}
        </div>
        {v.scene !== '' && <Row title="Moving light" text={v.busy === 'scene' ? 'Making the looks again…' : 'For every look that is made from an Omarchy theme'}><Scenes value={v.scene} choices={choices} effects={v.effects?.effects ?? []} colours={dance ? LedColor.moving(dance) : ['7a6cff', '00c2ff', 'ff5ea8']} /></Row>}
      </Part>
  )
}
/** Setting it up writes one small file for Omarchy, in a terminal where it can be seen. Where none opens, there is the command. */
function Hook() {
  const [sent, setSent] = useState(false), [none, setNone] = useState(false)
  // Back from that terminal: is it there now?
  useEffect(() => { if (!sent) return; const look = () => app.omarchy.open(); addEventListener('focus', look); return () => removeEventListener('focus', look) }, [sent])
  return none ? <div className="strip-row"><code>{HOOK}</code><CopyButton small text={HOOK}>Copy</CopyButton></div>
    : <Button className="own-line" onClick={() => { setSent(true); void app.link.open('hook').then((ok) => setNone(!ok)) }} tip="Opens a terminal, and adds a small file to Omarchy that tells Lumenaire when the theme changes">Set it up…</Button>
}
/** The moving light of the looks that are made from an Omarchy theme, chosen from strips that move. */
function Scenes({ value, choices, effects, colours }: { value: string; choices: Json[]; effects: Json[]; colours: string[] }) {
  const of = (name: string) => { const e = effects.find((x) => x.name === name); return e ? { ...e.defaults, effect: e.name, colors: colours } : DARK }, now = choices.find((c) => c.value === value)
  return (
    <M.Root modal={false}>
      <M.Trigger className="select wide" aria-label={`Moving light: ${now?.label ?? ''}`}><Strip lit light={of(value)} n={18} /><span>{now?.label ?? ''}</span><CaretDown size={13} weight="bold" aria-hidden /></M.Trigger>
      <M.Portal><M.Positioner align="end" sideOffset={6} collisionPadding={12} className="layer"><M.Popup className="menu kinds"><M.RadioGroup value={value} onValueChange={(x) => app.omarchy.setScene(String(x))}>
        {choices.map((c) => <M.RadioItem key={c.value} value={c.value} className="menu-item kind" closeOnClick><span className="kind-mark"><M.RadioItemIndicator><Check size={15} weight="bold" /></M.RadioItemIndicator></span><span>{c.label}<small>{effects.find((x) => x.name === c.value)?.text ?? 'They hold still'}</small></span><Strip lit light={of(c.value)} n={14} quick /></M.RadioItem>)}
      </M.RadioGroup></M.Popup></M.Positioner></M.Portal>
    </M.Root>
  )
}

function Wallpaper() {
  const v = useApp((a) => { const d = a.desktop, t = d.theme || d.home; return { has: !!d.status, theme: t, home: t === d.home, view: d.view(t), state: d.state, error: d.error, tip: d.errorTip } }, (x, y) => x.theme === y.theme && x.home === y.home && x.state === y.state && x.error === y.error && x.has === y.has && JSON.stringify(x.view) === JSON.stringify(y.view))
  if (!v.has || !v.theme) return null
  const d = app.desktop, s = v.view?.settings ?? {}, on = s.animated !== false, pause = s.pause_while_active === true, ok = v.view?.available === true
  return (
    <Part id="wallpaper" title="Desktop wallpaper" text="Each case theme can treat the desktop's animated wallpaper in its own way."
      end={(ok || v.view?.reason !== 'no-plugin') && <ThemePicker value={v.theme} label="Settings for" onPick={(n) => d.open(n)} />}>
      {!ok ? <Say text={v.state === 'loading' ? 'Reading the settings…' : v.error || Format.desktopUnavailable(v.view?.reason)} tip={v.tip} /> : <>
        <Row title="Animated wallpaper" text={Format.desktopAnimatedLine(v.view, v.home)}><Switch label="Animated wallpaper" on={on} onChange={(x) => d.set('animated', x, v.theme)} /></Row>
        {on && <Row title="Pause while you work" text="Holds still while you use the keyboard or mouse"><Switch label="Pause while you work" on={pause} onChange={(x) => d.set('pause', x, v.theme)} /></Row>}
        {on && pause && <>
          <div className="ctl"><span className="ctl-name">Go on after</span><Segmented label="Go on after" value={String(Number(s.resume_after_idle) || 5)} options={Format.resumeOptions(Number(s.resume_after_idle) || 5)} onChange={(x) => d.set('resume', Number(x), v.theme)} /></div>
          <div className="ctl"><span className="ctl-name">Meanwhile</span><Segmented label="While you work" value={s.while_active === 'still' ? 'still' : 'freeze'} onChange={(x) => d.set('while', x, v.theme)} options={[{ value: 'freeze', label: 'Freeze', tip: 'Keeps the frame it was on' }, { value: 'still', label: 'Still picture', tip: 'Fades to the still wallpaper' }]} /></div></>}
        {v.error && <Say text={v.error} level="urgent" tip={v.tip} />}
        {Format.desktopCustom(v.view) && <Button small kind="quiet" onClick={() => d.useDefaults(v.theme)} tip="Back to the settings every theme starts with">Use the usual settings</Button>}
      </>}
    </Part>
  )
}

const NEVER = 61
function Notices() {
  const v = useApp((a) => ({ n: a.notices, warm: a.hasPump || a.readings.coolant !== null }), alike), n = v.n
  if (!n) return null
  return (
    <Part id="notices" title="When something goes wrong" text="With this window closed, a message on your desktop says so: a change that didn't go through, a stopped Lian Li daemon, a screen that stands still."
      end={<Switch label="Messages on the desktop" on={n.enabled} onChange={(on) => void app.setNotices({ enabled: on })} />}>
      {v.warm && <Slider label="Hot coolant" tip={n.enabled ? 'From here the reading turns red, and you get a message when it lasts for a minute' : 'From here the reading turns red'} value={n.coolant ?? NEVER} min={30} max={NEVER} step={1}
        text={(x) => (x >= NEVER ? 'Never' : `From ${x} °C`)} onChange={() => {}} onDone={(x) => void app.setNotices({ coolant: x >= NEVER ? null : x })} />}
    </Part>
  )
}
