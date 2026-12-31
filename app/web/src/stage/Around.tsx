import { ArrowsClockwise, Clock, CopySimple, DotsThree, Image, PencilSimple, Pause, Play, Palette, SkipForward, TextT, Trash, Monitor } from '@phosphor-icons/react'
import { useState } from 'react'
import * as Format from '@js/Format.js'
import * as Light from '@js/Light.js'
import { app, useApp, type App } from '../core/app'
import { spoken, word } from '../core/hours'
import { alike } from '../core/store'
import type { Json, Notice } from '../core/types'
import { Button, CopyButton, cx, IconButton, Menu, Roll, Switch, Tip, type MenuItem } from '../ui/kit'
import { iconOf } from '../views/DayBand'
import { fitOf, lightOnly } from '../views/Gallery'
import { useSaving } from '../views/Saving'

/** What can be done with a saved theme, beside putting it on: the same list on its card and above the drawing. */
export function themeMenu(a: App, name: string): MenuItem[] {
  const t = a.engine.byName[name], block = a.editor.blockOf(name), make = a.editor.blockOf(), why = (b: string) => (b ? Format.editBlockText(b) : undefined)
  if (!t) return []
  const o = a.omarchy, times = a.ui.timesFor(name), again = name === a.activeTheme && a.engine.themeState(name) === 'active' && !block, pair = o.available && o.current && o.state.maps_to !== name
  return [
    { key: 'edit', label: 'Edit', icon: PencilSimple, off: !!block, note: why(block), run: () => a.ui.edit(name) },
    { key: 'copy', label: 'Duplicate…', icon: CopySimple, off: !!make, note: why(make), run: () => a.ui.duplicate(name) },
    ...(a.editor.available && !block ? [{ key: 'vary', label: 'Variations…', icon: Palette, off: !!make, run: () => a.ui.variations(name) }] : []),
    ...(times.length ? [{ key: 'time', label: 'For a time of day', icon: Clock, line: true, more: () => times.map((x, i): MenuItem => ({ key: x.id, label: x.name, note: x.note, icon: iconOf(x.icon), on: x.has, off: x.has, line: i > 0 && !x.set && times[i - 1].set, run: () => void a.ui.giveTime(name, x.id) })) }] : []),
    ...(pair ? [{ key: 'pair', label: `Pair with desktop theme ${Format.themeName(o.current)}`, icon: Monitor, off: !!o.busy, note: name === a.activeTheme ? undefined : 'Puts it on the case too', run: () => o.map(name) }] : []),
    ...(a.desktop.available ? [{ key: 'wall', label: 'Wallpaper…', icon: Image, run: () => { a.ui.go('automatic'); a.desktop.open(name) } }] : []),
    ...(again ? [{ key: 'again', label: 'Apply again…', icon: ArrowsClockwise, note: 'When a light or a screen looks wrong', run: () => a.ui.apply(name) }] : []),
    { key: 'rename', label: 'Rename…', icon: TextT, off: t.auto || !!block, note: t.auto ? 'Themes made from Omarchy keep their name' : undefined, line: true, run: () => a.ui.askRename(name) },
    { key: 'delete', label: 'Delete…', icon: Trash, danger: true, run: () => a.ui.askDelete(name) },
  ]
}
/** Which parts hold still while the rest moves, and why (the engine's lights_scene). */
const stillness = (a: App): { word: string; line: string; tip: string } => Light.caseNow(a.engine.status?.lights_scene, (r: string) => a.roles.find((x) => x.role === r)?.label ?? Format.roleName(r))
/** The line under the theme's name, and more about it for whoever rests on it. */
const about = (a: App): { line: string; tip: string } => {
  const n = a.ui.selected, line = stateLine(a), still = stillness(a), fit = fitOf(a.engine.byName[n])
  if (n === a.activeTheme && a.engine.themeState(n) === 'active' && !a.engine.daemonDown && a.engine.power('lights') !== 'off' && still.line) return { line: `${line}. ${still.line}`, tip: still.tip }
  return n !== a.activeTheme && fit ? { line: `${line}. ${fit.text}.`, tip: fit.tip } : { line, tip: String(a.engine.byName[n]?.about ?? '').split(/(?<=[.!?])\s/)[0] }
}
const stateLine = (a: App): string => {
  const s = a.engine.status, n = a.ui.selected, st = a.engine.themeState(n), sc = s?.schedule, now = a.times.now
  if (!s) return ''
  if (st === 'applying') return `Going on the case… ${Format.mmss(a.engine.busyElapsed, true)}`
  if (st === 'queued') return 'Goes on after the running change'
  if (st === 'failed') return "Didn't go on the case"
  if (a.editor.waiting(n)) return st === 'active' ? "With changes that aren't saved, or on the case yet" : "With changes you haven't saved"
  if (n === a.activeTheme) {
    if (a.engine.daemonDown) return 'On the case, as far as Lumenaire knows'
    const l = a.engine.power('lights'), scr = a.engine.power('screens')
    if (l === 'off') return scr === 'on' && a.hasScreens ? 'The lights are off, the screens are on' : 'The case is dark'
    const still = stillness(a)
    const why = s.omarchy?.paired && s.omarchy.current && s.omarchy.maps_to === n ? `paired with ${Format.themeName(s.omarchy.current)}`
      : now?.theme === n ? `for ${spoken(now)}, until ${Format.clock(sc.next_boundary)}` : ''
    return ['On the case', why, still.word && `${still.word.toLowerCase()} light`].filter(Boolean).join(', ')
  }
  if (st === 'timed') { const [t, ...more] = a.times.of(n); return `Your ${word(t)} theme, ${t.today === false ? 'but not today' : `from ${Format.clock(t.start)}`}${more.length ? `, and ${Format.listWords(more.map(word))}` : ''}` }
  if (n === s.day_theme) return 'Your day theme'
  const t = a.engine.byName[n]
  return t?.auto ? 'Made from your Omarchy theme' : a.hasScreens && lightOnly(t) ? 'Lights only: the screens stay as they are' : t?.moving ? `${Light.title(t.moving)}, a moving light` : 'Not on the case'
}

/** The engine's word on the live view, where the window has more room for it. */
const LIVE: Record<string, string> = { On: 'Click a part to change it', Live: 'Live on the case, not saved yet' }

export function StageHead() {
  const v = useApp((a) => {
    const n = a.ui.selected, e = a.engine, st = e.themeState(n), open = a.editor.open
    return { page: a.ui.page, fresh: a.ui.newName, name: n, open, idea: a.ui.trying?.palette ? a.ui.trying.title : '', ...(open || a.ui.page === 'new' ? { line: '', tip: '' } : about(a)), st, known: !!e.byName[n], draft: a.editor.name, block: a.editor.blockOf(n), waiting: a.editor.waiting(n), power: e.canChange('lights') && !e.opBusy('lights') }
  }, alike)
  if (v.page === 'new') return <header className="stage-head"><div><h1>{v.fresh || 'A new theme'}</h1><p>The case as it will look</p></div></header>
  if (v.open) return <EditingHead name={v.draft} />
  const on = v.st === 'active', wait = v.st === 'applying' || v.st === 'queued'
  return (
    <header className="stage-head">
      <div><h1>{v.idea || (v.name ? Format.themeName(v.name) : '\u00a0')}</h1><Tip text={v.idea ? '' : v.tip}><p>{v.idea ? 'One way it could look. Click to ask for it.' : v.line}</p></Tip></div>
      {v.known && (
        <div className={cx('stage-acts', !!v.idea && 'away')} inert={!!v.idea}>
          {v.st === 'saved' && !v.waiting ? <Button kind="primary" disabled={!v.power} onClick={() => void app.power('lights', true)}>Turn on the lights</Button>
            : (!on || v.block) && <Button kind={on ? 'plain' : 'primary'} className={cx(v.st === 'applying' && 'going')} disabled={wait} onClick={() => app.ui.apply(v.name)} tip={on ? 'Puts it on again' : undefined}>
              {on ? 'Apply again' : v.st === 'applying' ? 'Going on…' : v.st === 'queued' ? 'Queued' : v.st === 'failed' ? 'Try again' : 'Put on the case'}
            </Button>}
          {(v.waiting || on) && !v.block ? <Button icon={PencilSimple} tip="Edit  E" onClick={() => app.ui.edit(v.name)}>{v.waiting ? 'Keep editing' : 'Edit'}</Button>
            : <IconButton icon={PencilSimple} label="Edit this theme" tip={v.block ? Format.editBlockText(v.block) : 'Edit  E'} disabled={!!v.block} onClick={() => app.ui.edit(v.name)} />}
          <Menu items={() => themeMenu(app, v.name)}><IconButton icon={DotsThree} label="More for this theme" size={22} /></Menu>
        </div>
      )}
    </header>
  )
}
function EditingHead({ name }: { name: string }) {
  const saving = useSaving()
  const p = useApp((a) => {
    const e = a.editor, mine = e.previewLive || e.preview?.theme === e.name, st = a.engine.themeState(e.name)
    return { st, trying: a.ui.trying && !a.ui.trying.kept ? (a.ui.trying.text ? `${a.ui.trying.title}: ${a.ui.trying.text[0].toLowerCase()}${a.ui.trying.text.slice(1)} Click to use it.` : `${a.ui.trying.title}, just to look. Click to use it.`) : '', page: a.ui.page, there: st === 'active' || st === 'saved', line: Format.previewStatus(mine ? e.preview : null, { enabled: e.previewEnabled, lightsOn: a.engine.power('lights') === 'on', countdown: e.countdown >= 0 ? Math.max(0, Math.ceil(e.previewDue - Date.now() / 1000)) : -1,
      idleLeft: e.idleLeft, unmeasured: e.unmeasured, command: e.previewCommand, now: a.engine.now, wanted: e.previewWanted, theme: e.name, method: e.method }), unmeasured: e.unmeasured, on: e.previewEnabled && !e.unmeasured && a.engine.power('lights') === 'on', lights: a.engine.power('lights') === 'on' }
  }, alike)
  const l: Json = p.line ?? {}
  const words = p.trying || (l.text === 'Off' || l.action === 'copy' ? (saving.applies ? 'Your changes show on the case after you save' : 'Your changes show here only, not on the real case') : LIVE[l.text] ?? (l.text || LIVE.On))
  return (
    <header className="stage-head">
      <div><h1>{Format.themeName(name)}</h1><p className={cx(!p.trying && l.level === 'urgent' && 'urgent', !!p.trying && 'one-line')}>{words}{' '}
        {!p.trying && l.action === 'keep' && <button type="button" className="link" onClick={() => app.editor.keepPreviewing()}>Keep showing</button>}
        {!p.trying && l.action === 'again' && <button type="button" className="link" onClick={() => app.editor.previewNow()}>{l.level === 'urgent' ? 'Try again' : 'Show again'}</button>}</p></div>
      <div className="stage-acts">
        {l.action === 'copy' ? <Check /> : <Tip text={p.lights ? 'Your changes appear on the real case as you make them. Nothing is saved until you save.' : 'The lights are off.'}><label className="power"><span>Live on the case</span><Switch on={p.on} disabled={!p.lights || p.unmeasured} label="Live on the case" onChange={(v) => app.editor.setPreviewEnabled(v)} /></label></Tip>}
        {!p.there && saving.open && <Button kind={saving.unsaved || p.page === 'screen' ? 'plain' : 'primary'} disabled={!!saving.block || saving.saving || ['applying', 'queued'].includes(p.st)} tip={saving.block || (saving.unsaved ? 'Saves it, and puts it on' : '')} onClick={() => app.ui.putOpen()}>
          {p.st === 'applying' ? 'Going on…' : p.st === 'queued' ? 'Queued' : 'Put on the case'}</Button>}
      </div>
    </header>
  )
}

/** The one-time check runs in a terminal and asks before each step. Where none opens, there is the command. */
function Check() {
  const [none, setNone] = useState(false)
  return none ? <CopyButton kind="quiet" tip={app.editor.previewCommand} text={app.editor.previewCommand}>Copy the command for it</CopyButton>
    : <Button kind="quiet" tip="Your changes can appear on the real case as you make them. That needs a check, once: it opens a terminal, takes a few minutes, asks before each step, and puts your look back." onClick={() => void app.link.open('check').then((ok) => setNone(!ok))}>Set up live changes…</Button>
}

const NOTICE: Record<string, string> = { undelete: 'Undo', putback: 'Undo', untime: 'Undo', copy: 'Duplicate…', reload: 'Update now', retry: 'Try again', log: 'Show log', edit: 'Edit', endpreview: 'End preview', detect: 'Detect hardware', refresh: 'Refresh' }
export function Console() {
  return <footer className="console"><div className="line"><Now /><Clips /></div><div className="console-row"><Power kind="lights" /><Power kind="screens" /><Values /></div></footer>
}
function Now() {
  const n = useApp<Notice | null>((a) => {
    if (!a.connected) return { key: 'server', text: "The app lost its local server. Start it again with “lumenaire app”.", level: 'urgent', actions: [] }
    const x = a.engine.notice
    if (x.text) return x
    if (a.outdated) return { key: 'outdated', text: 'Lumenaire was updated. This window still shows the version before.', level: '', actions: ['reload'] }
    const m = a.hasLianli ? a.readings.missing : [], u = a.screensOnUsb
    if (m.length) return { key: 'missing', text: `${Format.listWords(m)} ${m.length === 1 ? 'is' : 'are'} out of range and ${m.length === 1 ? 'keeps its' : 'keep their'} last look.`, level: '', actions: [] }
    if (u?.want > 0 && u.have < u.want && !a.engine.daemonDown && a.hasLianli) return { key: 'usb', text: `${u.have} of ${u.want} screens answer. Restarting the Lian Li daemon wakes the rest.`, level: '', actions: [] }
    return null
  }, alike)
  if (!n) return null
  return (
    <div className={cx('now', n.level)} role={n.level === 'urgent' ? 'alert' : 'status'}>
      <Tip text={n.text.length > 90 ? n.text : ''}><p>{n.text}</p></Tip>
      <div className="acts">
        {n.actions.filter((k) => k !== 'dismiss').map((k) => <Button key={k} small onClick={() => app.notice(k)}>{k === 'before' ? `Back to ${Format.themeName(n.about ?? '')}` : NOTICE[k] ?? k}</Button>)}
        {(n.actions as string[]).includes('dismiss') && <Button small kind="quiet" onClick={() => app.notice('dismiss')}>Dismiss</Button>}
      </div>
    </div>
  )
}
function Power({ kind }: { kind: 'lights' | 'screens' }) {
  const v = useApp((a) => {
    const e = a.engine, on = e.power(kind) === 'on', busy = e.opBusy(kind), can = e.canChange(kind)
    return { show: kind === 'lights' || a.hasScreens, on, busy, can, text: !can ? 'Waiting…' : busy ? (on ? 'Turning on…' : 'Turning off…') : on ? 'On' : 'Off', tip: !can ? e.waitReason : kind === 'lights' && on && warns(a.readings.alert?.cpu) ? 'Off, they stay dark in the heat too: the heat warning goes off with them' : '' }
  }, alike)
  if (!v.show) return null
  const name = kind === 'lights' ? 'Lights' : 'Screens'
  return <Tip text={v.tip}><label className="power"><Switch on={v.on} busy={v.busy} disabled={!v.can || v.busy} label={name} onChange={(on) => void app.power(kind, on)} /><span><strong>{name}</strong><small>{v.text}</small></span></label></Tip>
}
/** The Lian Li daemon colours its lights in the theme's warning colour from here on. */
const warns = (al: Json) => (al && al.enabled !== false && Number(al.threshold) > 0 ? `From ${Number(al.threshold)} °C the Lian Li lights change to the heat warning` : '')
function Values() {
  const list = useApp((a) => {
    const r = a.readings, al = a.engine.power('lights') === 'off' ? null : r.alert, warm = a.coolantLimit, hot = warm !== null && r.coolant !== null && r.coolant >= warm, out: { name: string; text: string; tip: string; state?: string }[] = [], old = r.coolantAge !== null && r.coolantAge > 15
    if (r.coolant !== null) out.push({ name: 'Coolant', text: Format.tempC(r.coolant, 1), state: old ? 'old' : hot ? 'hot' : '', tip: old ? `No fresh reading for ${Format.mmss(r.coolantAge)}` : hot ? `Coolant, over your limit of ${warm} °C` : ['Coolant temperature', warm !== null && `Hot from ${warm} °C, which you can change under Automatic`].filter(Boolean).join('\n') })
    if (r.cpu !== null) out.push({ name: 'CPU', text: Format.tempC(r.cpu, 0), state: Format.overAlert(r.cpu, al?.cpu) ? 'hot' : '', tip: ['CPU temperature', warns(al?.cpu)].filter(Boolean).join('\n') })
    if (r.gpu !== null) out.push({ name: 'GPU', text: Format.tempC(r.gpu, 0), state: Format.overAlert(r.gpu, al?.gpu) ? 'hot' : '', tip: ['GPU temperature', r.gpuLoad !== null && `${Math.round(r.gpuLoad)} % load`, r.gpuWatts !== null && `${Math.round(r.gpuWatts)} W`, warns(al?.gpu)].filter(Boolean).join('\n') })
    if (r.pumpRpm !== null) out.push({ name: 'Pump', text: Format.group(r.pumpRpm), tip: `Pump speed, ${Format.rpm(r.pumpRpm)}` })
    const fans = r.fans, avg = Format.fanAverage(fans)
    if (avg !== null) out.push({ name: 'Fans', text: Format.group(avg), tip: `Average speed, in turns a minute\n${fans.map((f) => `${f.label}: ${f.rpms.map((n) => Format.group(n)).join(', ')}`).join('\n')}` })
    return out
  }, alike)
  return <dl className="readings">{list.map((v) => <Tip key={v.name} text={v.tip}><div className={cx('reading', v.state)}><dt>{v.name}</dt><dd><Roll text={v.text} /></dd></div></Tip>)}</dl>
}
/** The pump's videos take turns: which one is on, the next, and a pause. */
function Clips() {
  const v = useApp((a) => {
    const list: Json[] = a.engine.status?.rotation ?? [], r = [...list].sort((x, y) => Number(x.next_in ?? 1e9) - Number(y.next_in ?? 1e9))[0]
    if (!r) return null
    const on = a.engine.power('screens') === 'on', paused = a.clipsPaused || r.paused, left = r.next_in == null ? null : Math.max(0, r.next_in - Math.max(0, a.engine.now - (a.engine.status.ts || a.engine.now)))
    return { on, paused, can: a.engine.canChange('clips') && !a.engine.opBusy('clips'), title: list.length === 1 ? `${Format.screenName(r.where)} video` : 'Screen videos',
      text: `${(r.index ?? 0) + 1} of ${r.count ?? 0}${!on ? ', screens off' : paused ? ', paused' : left !== null ? `, next in ${Format.mmss(left)}` : ''}` }
  }, alike)
  if (!v) return null
  return (
    <div className="clips">
      <p>{v.title}: {v.text}</p>
      <IconButton icon={v.paused ? Play : Pause} weight="fill" label={v.paused ? 'Let the videos take turns' : 'Stay on this video'} disabled={!v.on} onClick={() => void app.pauseClips(!v.paused)} />
      <IconButton icon={SkipForward} weight="fill" label="Next video" disabled={!v.on || v.paused || !v.can} onClick={() => void app.skipClip()} />
    </div>
  )
}
