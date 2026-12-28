import { ArrowRight, Sparkle } from '@phosphor-icons/react'
import { useMemo, type ReactNode } from 'react'
import * as Format from '@js/Format.js'
import * as LedColor from '@js/LedColor.js'
import * as Light from '@js/Light.js'
import * as Palette from '@js/Palette.js'
import { app, useApp } from '../core/app'
import { alike } from '../core/store'
import type { Json, Theme } from '../core/types'
import { Button, CopyButton, Row, Say, Segmented, Slider, Switch, TimeField, Tip } from '../ui/kit'
import { Glide } from '../ui/Glide'
import { DARK, Strip } from '../ui/Strip'
import { ThemePicker } from '../ui/ThemePicker'
import { clock, minutes, NightBand } from './NightBand'
import { AppMenu, Tabs } from './Shell'

/** What changes by itself: at night, with the desktop's theme, and on the desktop. And what is told while no window is open. */
export function Automatic() {
  return (
    <section tabIndex={-1} className="pane" aria-label="Automatic">
      <div className="bar"><Tabs /><AppMenu /></div>
      <div className="scroll"><div className="body"><Night /><Pairing /><Wallpaper /><Notices /></div></div>
    </section>
  )
}
function Part({ id, title, text, children, end }: { id: string; title: string; text?: ReactNode; children?: ReactNode; end?: ReactNode }) {
  return <section className="section" id={`at-${id}`}><header className={end ? 'with-end' : ''}><div><h2>{title}</h2>{text && <p>{text}</p>}</div>{end}</header>{children}</section>
}

const colours = (t?: Theme) => (t?.swatch ?? []).slice(0, 4).map((c) => c.replace('#', ''))
const clockOf = (t: Json) => clock(minutes(String(t ?? '')))

function Night() {
  const v = useApp((a) => { const e = a.engine, op = e.ops.schedule; return { s: e.status?.schedule ?? null, ready: !!e.status, set: e.minor >= 8, want: e.opBusy('schedule') ? op?.desired === true : e.status?.schedule?.enabled === true, busy: e.opBusy('schedule'), can: e.canChange('schedule'), why: e.waitReason, error: a.nightError, on: a.activeTheme, day: colours(a.engine.byName[a.engine.status?.day_theme ?? a.activeTheme]), dark: colours(a.engine.byName[e.status?.schedule?.night_theme ?? '']), now: Math.floor(((e.now - new Date().getTimezoneOffset() * 60) % 86400) / 60) } }, alike), s: Json = v.s
  if (!v.ready) return null
  const instead = s && v.want && s.override && s.period === 'night', night = Format.themeName(s?.night_theme ?? '')
  const text = !s ? 'Another theme for the night, darker or dimmer, that comes and goes by itself.'
    : !v.want ? 'Off. The case keeps its theme all night.'
    : instead ? `Not tonight: ${Format.themeName(v.on)} is on. ${night} comes on at ${Format.clock(s.night_start)}.`
    : s.override ? `You picked another theme. The day theme is back at ${Format.clock(s.next_boundary)}.`
    : s.period === 'night' ? `On now, until ${Format.clock(s.night_end)}.` : `Comes on at ${Format.clock(s.night_start)}.`
  const time = (k: 'from' | 'to', at: string, label: string) => <TimeField label={label} value={Format.clock(at)} onChange={(t) => app.setNight({ [k]: t })} />
  return (
    <Part id="night" title="Night theme" text={text} end={s && <Tip text={v.can ? '' : v.why}><span><Switch label="Night theme" on={v.want} busy={v.busy} disabled={!v.can} onChange={(on) => void app.schedule(on)} /></span></Tip>}>
      {v.set ? <div className="night">
        <ThemePicker value={s?.night_theme ?? ''} label="Theme for the night" onPick={(n) => app.setNight({ night: n })} />
        {s && <>{time('from', s.night_start, 'From')}{time('to', s.night_end, 'to')}</>}
        {instead && <Button onClick={() => app.ui.apply(s.night_theme)}>Put it on now</Button>}
        {s && <NightBand from={clockOf(s.night_start)} to={clockOf(s.night_end)} now={v.now} day={v.day} night={v.dark} off={!v.want} onChange={(o) => app.setNight(o)} />}
      </div> : s && <p>{Format.themeName(s.night_theme)}, {Format.clock(s.night_start)} to {Format.clock(s.night_end)}</p>}
      <Say text={v.error} level="urgent" />
    </Part>
  )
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
  const b = v.detail?.bundled, choices = Light.effectOptions(v.effects?.effects ?? [], 'Off', 'They hold still') as Json[], usual = v.effects?.effects?.find((e: Json) => e.name === v.scene)
  const autoOn = Object.values(v.themes).find((t) => t.auto && t.palette), dance = (theme?.auto && theme.palette) || autoOn?.palette
  return (
    <>
      <Part id="omarchy" title="With your Omarchy theme" text={hookless ? "The case can follow the desktop's theme. To turn that on, run this once in a terminal." : "When you change the desktop's theme, the case changes with it."}>
        {hookless && <div className="strip-row"><code>{HOOK}</code><CopyButton small text={HOOK}>Copy</CopyButton></div>}
        <div className="pairing">
          <div className="desk"><small>Desktop</small><span className="desk-dots" aria-hidden>{desk.slice(0, 7).map((c) => <i key={c} style={{ background: `#${c}` }} />)}</span><strong>{name}</strong></div>
          <span className="link-run" aria-hidden>{v.on && !hookless ? <Strip lit light={link} n={14} quick /> : <ArrowRight size={18} weight="bold" />}</span>
          <div className="goes"><small>Case</small><ThemePicker value={to} like={desk.slice(0, 6).map((c) => `#${c}`)} label={`Case theme for ${name}`} disabled={!v.on || !!v.busy} onPick={(n) => app.omarchy.map(n)} first={src === 'map' ? { text: 'Back to automatic', note: 'The look the theme brings, or one made from its colours', run: () => app.omarchy.unmap() } : undefined} />
            <small className="how">{how}{wears.on && !v.busy ? ', on the case now' : wears.again ? `, on again at ${wears.again}` : ''}</small></div>
        </div>
        {v.error ? <Say text={v.error} level="urgent" tip={v.tip} /> : v.done ? <Say text={v.done.text} level={v.done.caution ? 'warn' : ''} />
          : !v.on ? <Say text="Update the Lumenaire engine to change this here." />
          : b?.present && b.ok === false && src !== 'map' ? <Say level="warn" text={`The look this theme brings can't be used. ${Format.cleanError(b.reason)}.`} /> : null}
        <div className="acts">
          {v.on && wears.offer && <Button disabled={!!v.busy} onClick={() => app.omarchy.map(wears.offer)} tip={wears.night ? 'Your day theme' : 'The theme on the case now'}>Pair with {Format.themeName(wears.offer)}</Button>}
          {src === 'map' && <Button kind="quiet" disabled={!!v.busy} onClick={() => app.omarchy.unmap()} tip="The look the theme brings, or one made from its colours">Back to automatic</Button>}
          {can && <Button kind="quiet" disabled={!!v.busy} onClick={() => (inTheme && !ours ? app.ui.askReplace(to) : app.omarchy.bundle(to, ours))} tip="The look then travels with the Omarchy theme, to anyone who installs it">{ours ? "Update the theme's copy" : inTheme ? "Replace the theme's own look" : 'Add it to the Omarchy theme'}</Button>}
          {v.agent && <Button kind="quiet" icon={Sparkle} onClick={() => void app.link.open('design').then((ok) => { if (!ok) app.engine.say('design-failed', "Your agent didn't open. In a terminal: lumenaire omarchy design", true) })} tip={`Opens Omarchy's agent in a terminal, with ${name}'s colours and wallpaper and what your case has`}>Design a look with your agent</Button>}
        </div>
      </Part>
      {(v.scene !== '' || (v.on && !v.effects)) && (
        <Part id="auto-scene" title="Moving light for themes made from Omarchy" text={v.busy === 'scene' ? 'Making the looks again…' : 'All of them get it.'}>
          <div className="tiles wide" role="radiogroup" aria-label="Moving light for themes made from Omarchy">
            <Glide on="[aria-checked=true]" at={v.scene} className="tile-on" />
            {!v.effects && Array.from({ length: 7 }, (_, i) => <div key={i} className="tile"><Strip lit light={DARK} n={22} /><strong>&nbsp;</strong><small>&nbsp;<br />&nbsp;<br />&nbsp;</small></div>)}
            {v.scene !== '' && choices.map((c) => { const e = v.effects.effects.find((x: Json) => x.name === c.value); return (
              <button key={c.value} type="button" role="radio" aria-checked={v.scene === c.value} className="tile" onClick={() => app.omarchy.setScene(c.value)}>
                {e ? <Strip lit light={{ ...e.defaults, effect: e.name, colors: dance ? LedColor.moving(dance) : ['7a6cff', '00c2ff', 'ff5ea8'] }} n={22} quick /> : <Strip lit light={DARK} n={22} />}<strong>{c.label}</strong><small>{e?.text ?? 'They hold still'}</small></button>) })}
          </div>
          {usual && v.busy === 'scene' && <Say text="The case follows in a moment, when it wears one of them." />}
        </Part>
      )}
    </>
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
