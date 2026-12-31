import { Dialog } from '@base-ui/react/dialog'
import { ArrowUUpLeft, ChatCircleText, Lightbulb, MagnifyingGlass, MoonStars, Monitor, PencilSimple, Plus, SquaresFour, type Icon } from '@phosphor-icons/react'
import { useEffect, useMemo, useRef, useState, type KeyboardEvent } from 'react'
import * as Format from '@js/Format.js'
import { app, useApp, type App } from '../core/app'
import { alike } from '../core/store'
import { cx } from '../ui/kit'
import { Thumb } from '../ui/ThemePicker'

export interface Find { key: string; label: string; hint: string; words: string; icon?: Icon; theme?: string; run: () => void }
/** Everything that can be reached by name: what the app can do, and every theme. */
export function finds(a: App): Find[] {
  const e = a.engine, power = (kind: 'lights' | 'screens', icon: Icon): Find[] => {
    if ((kind === 'screens' && !a.hasScreens) || !e.canChange(kind) || e.opBusy(kind)) return []
    const on = e.power(kind) === 'on', what = kind === 'lights' ? 'lights' : 'screens'
    return [{ key: kind, label: `Turn the ${what} ${on ? 'off' : 'on'}`, hint: '', words: `${what} power dark`, icon, run: () => void a.power(kind, !on) }]
  }
  const go = (page: 'themes' | 'ask' | 'automatic', label: string, words: string, icon: Icon): Find[] => (a.ui.page === page ? [] : [{ key: page, label, hint: '', words, icon, run: () => a.ui.go(page) }])
  return [
    ...a.engine.themes.map((t): Find => ({ key: `theme:${t.name}`, label: Format.themeName(t.name), hint: t.name === a.activeTheme ? 'On the case' : 'Put on the case', words: `${t.name} ${t.auto ? 'omarchy' : ''}`, theme: t.name, run: () => a.ui.apply(t.name) })),
    ...(a.back && !e.opBusy('theme') ? [{ key: 'back', label: `Back to ${Format.themeName(a.back.theme)}`, hint: 'What the case had before', words: 'undo before last', icon: ArrowUUpLeft, run: () => void a.goBack() }] : []),
    ...power('lights', Lightbulb), ...power('screens', Monitor),
    ...(a.editor.blockOf() ? [] : [{ key: 'new', label: 'New theme', hint: '', words: 'make create colour', icon: Plus, run: () => a.ui.startNew() }]),
    ...(a.editor.open || a.editor.blockOf(a.ui.selected) ? [] : [{ key: 'edit', label: `Edit ${Format.themeName(a.ui.selected)}`, hint: '', words: 'change colours', icon: PencilSimple, run: () => a.ui.edit(a.ui.selected) }]),
    ...go('themes', 'Go to Themes', 'gallery', SquaresFour), ...go('ask', 'Ask for a look', 'agent claude talk', ChatCircleText), ...go('automatic', 'Go to Automatic', 'times of day night morning midday afternoon twilight evening theme schedule hours wake omarchy pair wallpaper', MoonStars),
  ]
}
/** The best first: what starts with the words, then what has them somewhere, then what has all their letters in order. */
export function rank(list: Find[], q: string): Find[] {
  const w = q.trim().toLowerCase()
  if (!w) return [...list.filter((f) => !f.theme), ...list.filter((f) => f.theme)]
  const score = (f: Find) => {
    const l = f.label.toLowerCase(), at = l.indexOf(w)
    if (at === 0) return 0
    if (at > 0) return l[at - 1] === ' ' ? 1 : 2
    if (f.words.includes(w)) return 3
    let i = 0
    for (const c of l) if (c === w[i]) i += 1
    return i === w.length && w.length > 1 ? 4 : 9
  }
  return list.map((f, i) => ({ f, i, s: score(f) })).filter((x) => x.s < 9).sort((a, b) => a.s - b.s || a.i - b.i).map((x) => x.f)
}

/** Ctrl K: a few letters, and the case wears the theme they find. */
export function Finder() {
  const open = useApp((a) => a.ui.finding), was = useRef<HTMLElement | null>(null)
  if (open && !was.current) was.current = document.activeElement as HTMLElement | null
  // Gone to another page from here, what had the keyboard before is no longer there.
  const back = () => { const e = was.current; was.current = null; return e?.isConnected && e !== document.body ? e : document.querySelector<HTMLElement>('.card.on .card-main, .pane') }
  return (
    <Dialog.Root open={open} onOpenChange={(o) => { if (!o) app.ui.endFind(false) }}>
      <Dialog.Portal><Dialog.Backdrop className="backdrop clear" /><Dialog.Popup className="dialog finder-box" finalFocus={back} aria-label="Find a theme or something to do"><Results /></Dialog.Popup></Dialog.Portal>
    </Dialog.Root>
  )
}
function Results() {
  // Nothing is chosen until a letter, an arrow or the pointer chooses it: Enter alone must not turn the lights off.
  const all = useApp((a) => finds(a), (x, y) => alike(x.map((f) => [f.key, f.label, f.hint]), y.map((f) => [f.key, f.label, f.hint]))), [q, setQ] = useState(''), [at, setAt] = useState(-1), list = useRef<HTMLDivElement>(null)
  const found = useMemo(() => rank(all, q), [all, q]), now = Math.min(at, found.length - 1), here = found[now] as Find | undefined, looks = useApp((a) => !a.editor.open && a.ui.page !== 'new')
  useEffect(() => { if (here?.theme && looks) { const t = setTimeout(() => app.ui.look(here.theme!), 90); return () => clearTimeout(t) } }, [here?.key, looks])
  useEffect(() => { list.current?.querySelector('.on')?.scrollIntoView({ block: 'nearest' }) }, [now, q])
  const go = (f?: Find) => { if (f) { app.ui.endFind(true); f.run() } }
  const keys = (e: KeyboardEvent) => {
    const d = { ArrowDown: 1, ArrowUp: -1 }[e.key]
    if (d && found.length) { e.preventDefault(); setAt(now < 0 ? (d > 0 ? 0 : found.length - 1) : (now + d + found.length) % found.length) }
    if (e.key === 'Enter') { e.preventDefault(); go(here) }
  }
  return (
    <>
      <label className="finder-field"><MagnifyingGlass size={19} aria-hidden /><input value={q} autoFocus placeholder="A theme, or something to do" aria-label="Find" role="combobox" aria-expanded aria-controls="finds" aria-activedescendant={here ? `find-${now}` : undefined} spellCheck={false} onChange={(e) => { setQ(e.target.value); setAt(e.target.value.trim() ? 0 : -1) }} onKeyDown={keys} /><kbd>Esc</kbd></label>
      <div className="finds" id="finds" role="listbox" aria-label="Found" ref={list}>
        {found.map((f, i) => (
          <div key={f.key} id={`find-${i}`} role="option" aria-selected={i === now} className={cx('find', i === now && 'on')} onPointerMove={() => { if (i !== now) setAt(i) }} onClick={() => go(f)}>
            {f.icon ? <span className="find-icon"><f.icon size={18} aria-hidden /></span> : <Thumb t={app.engine.byName[f.theme!]} />}<span>{f.label}</span>{f.hint && <small>{f.hint}</small>}
          </div>))}
        {!found.length && <p className="say">Nothing here is called that.</p>}
      </div>
    </>
  )
}
