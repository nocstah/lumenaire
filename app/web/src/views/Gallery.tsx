import { CopySimple, DotsThree, MagnifyingGlass, PencilSimple, Plus, X } from '@phosphor-icons/react'
import { memo, useEffect, useLayoutEffect, useMemo, useRef, useState, type KeyboardEvent, type ReactNode } from 'react'
import * as Format from '@js/Format.js'
import * as Light from '@js/Light.js'
import { app, useApp } from '../core/app'
import { alike } from '../core/store'
import type { Filter } from '../core/ui'
import type { Theme } from '../core/types'
import { themeMenu } from '../stage/Around'
import { Button, cx, Dots, IconButton, Menu, Segmented, Tip } from '../ui/kit'
import { Glide, useSettle } from '../ui/Glide'
import { Strip } from '../ui/Strip'
import { AppMenu, Tabs } from './Shell'

const CHIP: Record<string, string> = { active: 'On the case', applying: 'Going on…', queued: 'Queued', saved: 'Goes on with the lights', failed: 'Failed' }

export function Gallery() {
  const { saved, omarchy, total } = useApp((a) => a.ui.groups, (x, y) => x.shown.length === y.shown.length && x.shown.every((t, i) => t === y.shown[i]) && alike(x.total, y.total))
  const v = useApp((a) => ({ q: a.ui.search, filter: a.ui.filter, ready: a.engine.themesReady, failed: a.engine.themesFailed || !!a.engine.error, block: a.editor.blockOf(), detecting: a.engine.opBusy('detect') || a.engine.busy?.op === 'detect', drafts: a.editor.drafts.filter((d) => d?.name && d.mode !== 'edit' && !a.engine.byName[d.name]).map((d) => String(d.name)) }), alike)
  const both = total.saved > 0 && total.omarchy > 0, none = !saved.length && !omarchy.length
  const grid = useRef<HTMLDivElement>(null)
  // Whoever comes back finds the themes where they left them, and the keyboard on the theme they were at.
  useLayoutEffect(() => {
    const e = grid.current!
    e.scrollTop = app.ui.scrolled
  }, [])
  const here = useApp((a) => a.engine.themesReady && !!a.ui.selected)
  // The arrows work from the start: the first cards come a moment after the page.
  useEffect(() => { const f = document.activeElement; if (here && (!f || f === document.body || f.classList.contains('pane'))) grid.current!.querySelector<HTMLElement>('.card.on .card-main')?.focus({ preventScroll: true }) }, [here])
  const there = [v.block, v.drafts.join(), saved.map((t) => t.name).join(), omarchy.map((t) => t.name).join()].join('|'), at = useApp((a) => a.ui.selected)
  useSettle(grid, '.card, .group', there)
  // The arrows go the way they point, however wide the window is.
  const keys = (e: KeyboardEvent) => {
    const all = [...grid.current!.querySelectorAll<HTMLElement>('.card-main')], at = all.indexOf(document.activeElement as HTMLElement)
    const d = { ArrowRight: 1, ArrowLeft: -1, ArrowDown: 'down', ArrowUp: 'up' }[e.key]
    if (at < 0 || !d) return
    e.preventDefault()
    let to = all[at + (d as number)]
    if (typeof d === 'string') {
      const a = all[at].getBoundingClientRect(), way = d === 'down' ? 1 : -1
      const rows = all.map((x) => ({ x, r: x.getBoundingClientRect() })).filter(({ r }) => (r.top - a.top) * way > 8)
      const near = Math.min(...rows.map(({ r }) => Math.abs(r.top - a.top)))
      to = rows.filter(({ r }) => Math.abs(r.top - a.top) < near + 8).sort((p, q) => Math.abs(p.r.left - a.left) - Math.abs(q.r.left - a.left))[0]?.x
    }
    to?.focus()
  }
  return (
    <section tabIndex={-1} className="pane themes" aria-label="Themes">
      <div className="bar"><Tabs /><Button icon={Plus} disabled={!!v.block} tip={v.block ? Format.editBlockText(v.block) : 'New theme  N'} onClick={() => app.ui.startNew()}>New</Button><AppMenu /></div>
      <div className="finder">
        <label className="field"><MagnifyingGlass size={16} aria-hidden /><input id="search" value={v.q} placeholder="Search" aria-label="Search your themes" spellCheck={false} onChange={(e) => app.ui.set({ search: e.target.value })}
          onKeyDown={(e) => { if (e.key === 'Escape') { if (v.q) app.ui.set({ search: '' }); else e.currentTarget.blur(); e.stopPropagation() } if (e.key === 'ArrowDown') grid.current?.querySelector<HTMLElement>('.card-main')?.focus() }} />
          {v.q && <button type="button" aria-label="Clear the search" onClick={() => app.ui.set({ search: '' })}><X size={14} weight="bold" /></button>}</label>
        {both && <Segmented label="Which themes" value={v.filter} onChange={(f) => app.ui.set({ filter: f as Filter })} options={[{ value: 'all', label: 'All' }, { value: 'saved', label: 'Yours' }, { value: 'omarchy', label: 'Omarchy' }]} />}
      </div>
      <div className="scroll" ref={grid} onKeyDown={keys} onScroll={(e) => { app.ui.scrolled = e.currentTarget.scrollTop }}>
        <Glide on=".card.on .shot" at={at} also={there} className="shot-on" />
        {v.block === 'no-profile' && <div className="strip-row first"><p><strong>Lumenaire doesn't know your case yet.</strong> It looks once for the fans, cables, screens and other lights in it. The lights stay as they are.</p><Button kind="primary" disabled={v.detecting} onClick={() => void app.detect()}>{v.detecting ? 'Looking…' : 'Detect hardware'}</Button></div>}
        {v.drafts.length > 0 && <div className="drafts">{v.drafts.map((d) => <div className="strip-row" key={d}><p>{Format.themeName(d)} isn't saved yet</p><Button small kind="quiet" onClick={() => app.ui.askDrop(d)}>Discard…</Button><Button small onClick={() => app.ui.edit(d)}>Continue</Button></div>)}</div>}
        {!v.ready && none && v.failed && <div className="nothing"><p>Your themes can't be read right now.</p><Button onClick={() => app.refresh()}>Try again</Button></div>}
        {!v.ready && none && !v.failed && <div className="grid">{Array.from({ length: 9 }, (_, i) => <div key={i} className="ghost" style={{ animationDelay: `${i * 90}ms` }} />)}</div>}
        {v.ready && none && <div className="nothing">{v.q.trim() ? <><p>No theme is called “{v.q.trim()}”.</p><Button onClick={() => app.ui.set({ search: '', filter: 'all' })}>Show all themes</Button></>
          : <><p>There are no themes yet. Start with one colour you like, or with the colours of your desktop.</p>{!v.block && <Button kind="primary" onClick={() => app.ui.startNew()}>Make a theme</Button>}</>}</div>}
        {saved.length > 0 && <div className="grid">{saved.map((t) => <Card key={t.name} t={t} />)}</div>}
        {omarchy.length > 0 && <>{(saved.length > 0 || v.filter === 'all') && <h2 className="group">Made from Omarchy themes</h2>}<div className="grid">{omarchy.map((t) => <Card key={t.name} t={t} />)}</div></>}
      </div>
    </section>
  )
}

/** A theme that sets no screen has no picture to show, only its light. */
export const lightOnly = (t?: Theme) => { const s = Object.entries((t?.coverage?.roles ?? {}) as Record<string, string>).filter(([r]) => r.startsWith('screen.') && !r.endsWith('.ring')); return s.length > 0 && s.every(([, v]) => v === 'none' || v === 'unmanaged') }
/** What of a theme doesn't fit this PC. That it has no pictures for the screens is plain to see on its card. */
export const fitOf = (t?: Theme) => (t?.coverage?.summary === 'leds-only' && lightOnly(t) ? null : Format.coverageChip(t?.coverage))
/** Any other card shows its colours already. */
const pictured = (t: Theme) => (t.preview && !lightOnly(t) ? t.preview : '')
export function Tubes({ colours }: { colours: string[] }) { return <span className="tubes" aria-hidden>{colours.slice(0, 6).map((c, i) => <i key={i} style={{ background: c, color: c }} />)}</span> }

export function Shot({ t, children }: { t: Theme; children?: ReactNode }) {
  const [bad, setBad] = useState(''), src = pictured(t) ? `${app.link.file(pictured(t))}&v=${t.preview_mtime ?? ''}` : ''
  return (
    <div className="shot">
      {src && bad !== src ? <img src={src} alt="" loading="lazy" decoding="async" onError={() => setBad(src)} /> : <Tubes colours={t.swatch ?? []} />}
      {children}
    </div>
  )
}
/** The theme's light along the lower edge of its picture, as it moves on the case. */
function Run({ t }: { t: Theme }) {
  const key = [t.moving, ...(t.swatch ?? [])].join(), light = useMemo(() => ({ effect: t.moving ?? undefined, colors: (t.swatch ?? []).slice(0, t.moving ? 4 : 6).map((c) => c.replace('#', '')), period: 16, spread: 1, floor: 0.35 }), [key])
  return light.colors.length ? <Strip edge light={light.colors.length > 1 ? light : { ...light, effect: undefined }} n={44} className="run" /> : null
}
const Card = memo(function Card({ t }: { t: Theme }) {
  const v = useApp((a) => ({ on: a.ui.selected === t.name, st: a.engine.themeState(t.name), draft: a.editor.waiting(t.name), block: a.editor.blockOf(t.name), make: a.editor.blockOf(), day: a.engine.status?.day_theme === t.name, times: a.times.of(t.name).map((x) => x.name).join(', ') }), alike)
  const name = Format.themeName(t.name)
  const chip = v.st === 'timed' || !v.st ? v.times || (v.day ? 'Day' : v.draft ? 'Not saved' : '') : CHIP[v.st], also = v.draft && chip !== 'Not saved', fit = chip ? null : fitOf(t)
  return (
    <article className={cx('card', v.on && 'on')}>
      <button type="button" className="card-main" aria-pressed={v.on} aria-label={[name, chip || fit?.text, also && "has changes that aren't saved"].filter(Boolean).join(', ')} onClick={() => app.ui.look(t.name)} onFocus={(e) => { if (e.currentTarget.matches(':focus-visible')) app.ui.look(t.name) }}
        onDoubleClick={() => app.ui.edit(t.name)} onKeyDown={(e) => { if (e.key === 'Enter') { e.preventDefault(); app.ui.apply(t.name) } }}>
        <Shot t={t}><Run t={t} /></Shot>
        <div className="card-foot"><strong>{name}</strong>{also && <Tip text="Has changes you haven't saved"><span className="also"><PencilSimple size={14} weight="bold" aria-hidden /></span></Tip>}{chip ? <span className={cx('chip', v.st)}>{chip}</span> : fit ? <Tip text={fit.tip}><span className="chip">{fit.text}</span></Tip> : pictured(t) && <Tip text={t.moving ? `Moving light: ${Light.title(t.moving)}` : ''}><span><Dots colours={t.swatch ?? []} /></span></Tip>}</div>
      </button>
      <div className="card-acts">
        <IconButton icon={PencilSimple} size={16} label={`Edit ${name}`} tip={v.block ? Format.editBlockText(v.block) : 'Edit'} disabled={!!v.block} onClick={() => app.ui.edit(t.name)} />
        <IconButton icon={CopySimple} size={16} label={`Duplicate ${name}`} tip={v.make ? Format.editBlockText(v.make) : 'Duplicate'} disabled={!!v.make} onClick={() => app.ui.duplicate(t.name)} />
        <Menu items={() => themeMenu(app, t.name)}><IconButton icon={DotsThree} size={19} label={`More for ${name}`} tip="" /></Menu>
      </div>
    </article>
  )
})
