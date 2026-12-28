import { AlertDialog } from '@base-ui/react/alert-dialog'
import { Dialog } from '@base-ui/react/dialog'
import { ArrowsClockwise, Cube, DotsThree, FileText, ImagesSquare, Keyboard, MagnifyingGlass, MagnifyingGlassPlus } from '@phosphor-icons/react'
import { useEffect, useRef, useState } from 'react'
import * as Format from '@js/Format.js'
import { app, useApp } from '../core/app'
import type { Ask } from '../core/ui'
import { Glide } from '../ui/Glide'
import { Button, cx, IconButton, Menu } from '../ui/kit'

export function Tabs() {
  const page = useApp((a) => a.ui.page)
  const tab = (p: 'themes' | 'ask' | 'automatic', label: string) => <button type="button" className="tab" aria-current={page === p ? 'page' : undefined} onClick={() => app.ui.go(p)}>{label}</button>
  return <nav className="tabs"><Glide keep="tabs" on="[aria-current]" at={page} className="tab-on" />{tab('themes', 'Themes')}{tab('ask', 'Ask')}{tab('automatic', 'Automatic')}</nav>
}
export function AppMenu() {
  const v = useApp((a) => ({ building: a.previewsBuilding, detect: a.engine.canChange('detect'), last: a.ui.lastRun, flat: a.ui.flat }), (x, y) => x.flat === y.flat && x.building === y.building && x.detect === y.detect && x.last === y.last)
  return (
    <Menu items={() => [
      { key: 'find', label: 'Find…', icon: MagnifyingGlass, note: 'Ctrl K', run: () => app.ui.find() },
      { key: 'refresh', label: 'Read everything again', icon: ArrowsClockwise, run: () => app.refresh() },
      { key: 'previews', label: v.building ? 'Making new pictures…' : 'Make new pictures', icon: ImagesSquare, off: v.building, run: () => void app.buildPreviews(true) },
      { key: 'detect', label: 'Detect hardware', icon: MagnifyingGlassPlus, note: 'After you change something in the case', off: !v.detect, run: () => void app.detect() },
      { key: 'flat', label: v.flat ? 'Draw the case in depth' : 'Draw the case flat', icon: Cube, note: v.flat ? undefined : 'Takes less of the graphics card', run: () => app.ui.drawFlat(!v.flat) },
      { key: 'log', label: 'Show log', icon: FileText, note: v.last || undefined, line: true, run: () => void app.link.open('log') },
      { key: 'keys', label: 'Keyboard shortcuts', icon: Keyboard, run: () => app.ui.set({ help: true }) },
    ]}><IconButton icon={DotsThree} size={22} label="More" /></Menu>
  )
}

/** Questions that come before something is changed. */
export function Asking() {
  const ask = useApp((a) => a.ui.ask), last = useRef<Ask | null>(null)
  if (ask) last.current = ask
  const q = ask ?? last.current
  return (
    <AlertDialog.Root open={!!ask} onOpenChange={(o) => { if (!o) app.ui.close() }}>
      <AlertDialog.Portal><AlertDialog.Backdrop className="backdrop" /><AlertDialog.Popup className="dialog">{q && <Question key={q.title} q={q} />}</AlertDialog.Popup></AlertDialog.Portal>
    </AlertDialog.Root>
  )
}
const KEYS: [string, [string, string][]][] = [
  ['Themes', [['Arrows', 'Look at the next one'], ['Enter', 'Put it on the case'], ['E', 'Edit'], ['D', 'Duplicate'], ['N', 'New theme'], ['A', 'Ask'], ['/', 'Search'], ['Ctrl K', 'Find a theme, or something to do']]],
  ['Editing', [['Ctrl S', 'Save'], ['Ctrl Z', 'Undo'], ['Ctrl Shift Z', 'Redo'], ['Esc', 'Back']]],
]
export function Keys() {
  const open = useApp((a) => a.ui.help)
  return (
    <Dialog.Root open={open} onOpenChange={(o) => app.ui.set({ help: o })}>
      <Dialog.Portal><Dialog.Backdrop className="backdrop" /><Dialog.Popup className="dialog keys">
        <Dialog.Title>Keyboard shortcuts</Dialog.Title>
        {KEYS.map(([name, list]) => <section key={name}><h3>{name}</h3><dl>{list.map(([k, what]) => <div key={k}><dt>{k.split(' ').map((x) => <kbd key={x}>{x}</kbd>)}</dt><dd>{what}</dd></div>)}</dl></section>)}
        <footer><Dialog.Close render={<Button />}>Close</Dialog.Close></footer>
      </Dialog.Popup></Dialog.Portal>
    </Dialog.Root>
  )
}
function Question({ q }: { q: Ask }) {
  const [name, setName] = useState(q.name?.value ?? ''), box = useRef<HTMLInputElement>(null)
  const issue = q.name ? Format.nameIssue(name, q.name.taken, q.name.current) : null, bad = !!issue
  useEffect(() => { box.current?.select() }, [])
  const go = () => { if (bad) return; app.ui.close(); q.done(q.name ? Format.slugify(name) : '') }
  return (
    <form onSubmit={(e) => { e.preventDefault(); go() }}>
      <AlertDialog.Title>{q.title}</AlertDialog.Title>
      <AlertDialog.Description>{q.text}</AlertDialog.Description>
      {q.name && <><label className={cx('field', bad && name !== '' && 'bad')}><input ref={box} value={name} aria-label="Name" spellCheck={false} maxLength={60} onChange={(e) => setName(e.target.value)} /></label>
        <p className="say urgent">{issue && name !== '' ? <>{issue.text} {issue.fix && <button type="button" className="link" onClick={() => setName(issue.fix)}>Use “{issue.fix}”</button>}</> : ''}</p></>}
      <footer>
        <Button type="button" onClick={() => app.ui.close()} autoFocus={!q.confirm || q.danger}>{q.cancel ?? 'Cancel'}</Button>
        {q.other && <Button type="button" onClick={() => { app.ui.close(); q.other!.done() }}>{q.other.label}</Button>}
        {q.confirm && <Button type="submit" kind="primary" className={q.danger ? 'danger-fill' : ''} disabled={bad} autoFocus={!q.name && !q.danger}>{q.confirm}</Button>}
      </footer>
    </form>
  )
}
