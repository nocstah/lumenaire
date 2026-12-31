import { Popover } from '@base-ui/react/popover'
import { CaretDown, MagnifyingGlass } from '@phosphor-icons/react'
import { useEffect, useState } from 'react'
import * as Format from '@js/Format.js'
import { app, useApp } from '../core/app'
import type { Theme } from '../core/types'
import { lightOnly, Tubes } from '../views/Gallery'
import { cx } from './kit'

const UNLIT = Array<string>(6).fill('#2b2a34')
/** A small picture of a theme, from its saved preview or else its colours. `like`: the colours of one that isn't made yet. */
export function Thumb({ t, like = UNLIT }: { t?: Theme; like?: string[] }) {
  const src = t?.preview && !lightOnly(t) ? `${app.link.file(t.preview)}&v=${t.preview_mtime ?? ''}` : ''
  return <span className="thumb">{src ? <img src={src} alt="" loading="lazy" decoding="async" /> : <Tubes colours={t?.swatch ?? like} />}</span>
}
/** One of the themes, found by name. The case in the drawing wears the one that the pointer or the arrow keys are at.
 *  `first`: more to choose, above them. `open` and `onOpen`: for whoever opens it from elsewhere. */
export function ThemePicker({ value, label, onPick, disabled, first, like, ...by }: { value: string; like?: string[]; label: string; onPick: (name: string) => void; disabled?: boolean; first?: { text: string; note: string; run: () => void }; open?: boolean; onOpen?: (o: boolean) => void }) {
  const [own, setOwn] = useState(false), t = useApp((a) => a.engine.byName[value]), open = by.open ?? own
  const setOpen = (o: boolean) => { setOwn(o); by.onOpen?.(o); if (!o) app.ui.peek('') }
  return (
    <Popover.Root open={open} onOpenChange={setOpen}>
      <Popover.Trigger disabled={disabled} className="theme-pick" aria-label={`${label}: ${value ? Format.themeName(value) : 'none'}`}><Thumb t={t} like={value ? like : undefined} /><strong>{value ? Format.themeName(value) : 'Choose a theme'}</strong><CaretDown size={13} weight="bold" aria-hidden /></Popover.Trigger>
      <Popover.Portal><Popover.Positioner side="bottom" align="start" sideOffset={6} collisionPadding={12} className="layer"><Popover.Popup className="popover chooser" aria-label={label}><List value={value} first={first && { ...first, run: () => { setOpen(false); first.run() } }} onPick={(n) => { setOpen(false); app.ui.settleOn(n); if (n !== value) onPick(n) }} /></Popover.Popup></Popover.Positioner></Popover.Portal>
    </Popover.Root>
  )
}
function List({ value, onPick, first }: { value: string; onPick: (n: string) => void; first?: { text: string; note: string; run: () => void } }) {
  const all = useApp((a) => a.engine.themes), [q, setQ] = useState(''), w = q.trim().toLowerCase()
  const list = all.filter((t) => !w || Format.themeName(t.name).toLowerCase().includes(w)).sort((a, b) => Number(!!a.auto) - Number(!!b.auto) || (a.name < b.name ? -1 : 1))
  // The themes that are found while somebody writes: Enter takes the first one, so that is the one to see.
  const top = w ? list[0]?.name : ''
  useEffect(() => { if (top) app.ui.peek(top) }, [top])
  const step = (e: React.KeyboardEvent) => {
    const d = { ArrowDown: 1, ArrowUp: -1 }[e.key]
    if (!d) return
    e.preventDefault()
    const rows = [...e.currentTarget.querySelectorAll<HTMLElement>('input, .choose')], to = rows[rows.indexOf(document.activeElement as HTMLElement) + d]
    to?.focus()
  }
  return (
    <div onKeyDown={step}>
      <label className="field"><MagnifyingGlass size={16} aria-hidden /><input value={q} placeholder="Search" aria-label="Search themes" spellCheck={false} onChange={(e) => setQ(e.target.value)} onKeyDown={(e) => { if (e.key === 'Enter' && list[0]) onPick(list[0].name) }} /></label>
      <div className="choose-list" onPointerLeave={() => app.ui.peek('')}>
        {first && !w && <button type="button" className="choose" onClick={first.run}><span className="menu-gap" /><span>{first.text}<small>{first.note}</small></span></button>}
        {list.map((t) => <button type="button" key={t.name} className={cx('choose', t.name === value && 'on')} onPointerMove={(e) => { if (e.pointerType !== 'touch') app.ui.peek(t.name) }} onFocus={() => app.ui.peek(t.name)} onClick={() => onPick(t.name)}><Thumb t={t} /><span>{Format.themeName(t.name)}{t.auto && <small>From Omarchy</small>}</span></button>)}
        {!list.length && <p className="say">No theme is called that.</p>}
      </div>
    </div>
  )
}
