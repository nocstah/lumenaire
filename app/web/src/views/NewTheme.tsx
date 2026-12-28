import { ArrowLeft, DiceFive, MagnifyingGlass } from '@phosphor-icons/react'
import { useEffect, useMemo, useState } from 'react'
import * as Format from '@js/Format.js'
import * as Palette from '@js/Palette.js'
import { app, useApp } from '../core/app'
import type { Theme } from '../core/types'
import { Swatch } from '../ui/ColorPicker'
import { Button, cx, IconButton, Segmented, Tip } from '../ui/kit'
import { Trio } from '../ui/Wheel'
import { Shot } from './Gallery'

type Start = 'colour' | 'desktop' | 'copy' | 'surprise'
type Three = { primary: string; secondary: string; accent: string }
const seed = () => 1 + Math.floor(Math.random() * 2147483646)
/** What was chosen here, for whoever goes to look at something else and comes back (Ui.start). */
interface Kept { start: Start; colour: string; copy: string; roll: number; own: Partial<Three>; typed: string | null }

/** A theme from one colour, the desktop, another theme or by chance. The drawing wears it while you choose. */
export function NewTheme() {
  const from = useApp((a) => a.ui.newFrom), toml = useApp((a) => a.palette?.colors ?? ''), desk = useApp((a) => a.palette?.name || a.omarchy.current), names = useApp((a) => a.ui.names(), (x, y) => x.join() === y.join())
  const [was] = useState<Partial<Kept>>(() => (from ? {} : app.ui.start ?? {}))
  const [start, setStart] = useState<Start>(from ? 'copy' : was.start ?? 'colour'), [colour, setColour] = useState(was.colour ?? '00a0ff'), [copy, setCopy] = useState(from || was.copy || app.ui.selected), [roll, setRoll] = useState(() => was.roll ?? seed()), [own, setOwn] = useState<Partial<Three>>(was.own ?? {}), [typed, setTyped] = useState<string | null>(was.typed ?? null)
  useEffect(() => { app.ui.start = { start, colour, copy, roll, own, typed } satisfies Kept }, [start, colour, copy, roll, own, typed])
  const desktop = useMemo(() => Palette.fromDesktop(toml) as Three | null, [toml])
  const made = useMemo<Three | null>(() => { const p = start === 'colour' ? Palette.fromMain(colour) : start === 'desktop' ? desktop : start === 'surprise' ? Palette.surprise(roll) : null; return p && { ...p, ...own } }, [start, colour, desktop, roll, own])
  const idea = start === 'copy' ? (copy ? `${Format.themeName(copy)} copy` : 'New theme') : start === 'desktop' ? Format.themeName(desk) || 'Desktop' : made ? Palette.colourName(made.primary) : 'New theme'
  const name = typed ?? Format.freeDisplay(idea, names), issue = Format.nameIssue(name, names, ''), ready = !issue && (start === 'copy' ? !!copy : !!made)
  useEffect(() => { if (start === 'copy' && copy) app.looks.want(copy, true); app.ui.set({ draftPalette: start === 'copy' ? null : (made as Record<string, string> | null), newName: name, ...(start === 'copy' && copy ? { selected: copy } : {}) }) }, [made, start, copy, name])
  const go = () => { if (ready) void app.ui.create(Format.slugify(name), start === 'copy' ? copy : '', start === 'copy' ? null : (made as Record<string, string>)) }
  const set = (k: string, h: string) => (k === 'primary' && start === 'colour' ? setColour(h) : setOwn((o) => ({ ...o, [k]: h })))
  const pick = (s: Start) => { setOwn({}); setStart(s) }
  return (
    <section tabIndex={-1} className="pane new" aria-label="New theme">
      <div className="bar edit-bar"><IconButton icon={ArrowLeft} label="Back to themes" tip="Back  Esc" onClick={() => app.ui.closeNew()} /><h1>New theme</h1></div>
      <div className="scroll"><div className="body">
        <Segmented label="Start from" value={start} onChange={(s) => pick(s as Start)} options={[{ value: 'colour', label: 'One colour' }, ...(desktop ? [{ value: 'desktop', label: 'Your desktop' }] : []), { value: 'copy', label: 'Another theme' }, { value: 'surprise', label: 'Surprise me' }]} />
        {start === 'copy' && <Copies value={copy} onPick={setCopy} />}
        {made && <section className="section"><header className={start === 'surprise' ? 'with-end' : ''}><div><h2>The colours</h2><p>{start === 'desktop' ? `From ${Format.themeName(desk) || 'your desktop'}, as strong as LEDs need them.` : start === 'colour' ? 'Drag the large one to the colour you want. The others go along until you move them.' : 'Drag one on the wheel, or click its LEDs for more.'}</p></div>{start === 'surprise' && <Button icon={DiceFive} onClick={() => { setOwn({}); setRoll(seed()) }}>Another</Button>}</header>
          <Trio large onPick={set} rows={([['primary', 'Main'], ['secondary', 'Second'], ['accent', 'Accent']] as const).map(([k, label]) => ({ key: k, label, hex: made[k], follows: k !== 'primary' && start === 'colour' && !own[k], swatch: <Swatch big hex={made[k]} label={label} onPick={(h) => set(k, h)} /> }))}>
            {start === 'colour' && <div className="pick-row"><span>Colours that look right on LEDs</span><div>{(Palette.PRESETS as string[]).map((h) => <Tip key={h} text={Palette.colourName(h)}><button type="button" className={cx('pick-chip', h === colour && 'on')} style={{ background: `#${h}` }} aria-label={`${Palette.colourName(h)}, ${h}`} onClick={() => { setOwn({}); setColour(h) }} /></Tip>)}</div></div>}
          </Trio></section>}
      </div></div>
      <form className="foot" onSubmit={(e) => { e.preventDefault(); go() }}>
        <label className={cx('field', !!issue && name !== '' && 'bad')}>Name<input value={name} spellCheck={false} maxLength={60} onChange={(e) => setTyped(e.target.value)} onFocus={(e) => e.currentTarget.select()} /></label>
        <Button type="submit" kind="primary" disabled={!ready} tip={issue?.text ?? (start === 'copy' && !copy ? 'Choose a theme first' : '')}>{start === 'copy' ? 'Duplicate and edit' : 'Make it and edit'}</Button>
        {issue && name !== '' && <p className="say urgent">{issue.text} {issue.fix && <button type="button" className="link" onClick={() => setTyped(issue.fix)}>Use “{issue.fix}”</button>}</p>}
      </form>
    </section>
  )
}
function Copies({ value, onPick }: { value: string; onPick: (n: string) => void }) {
  const all = useApp((a) => a.engine.themes), [q, setQ] = useState(''), w = q.trim().toLowerCase()
  const list = all.filter((t: Theme) => !w || Format.themeName(t.name).toLowerCase().includes(w)).sort((a, b) => Number(b.name === app.ui.newFrom) - Number(a.name === app.ui.newFrom) || Number(!!a.auto) - Number(!!b.auto) || (a.name < b.name ? -1 : 1))
  return (
    <>
      <label className="field narrow"><MagnifyingGlass size={16} aria-hidden /><input id="search" value={q} placeholder="Search" aria-label="Search themes" spellCheck={false} onChange={(e) => setQ(e.target.value)} /></label>
      <div className="grid small" role="radiogroup" aria-label="Theme to copy">{list.map((t) => <button key={t.name} type="button" role="radio" aria-checked={t.name === value} className={cx('card card-main', t.name === value && 'on')} onClick={() => onPick(t.name)}><Shot t={t} /><div className="card-foot"><strong>{Format.themeName(t.name)}</strong></div></button>)}</div>
      {!list.length && <p className="say">No theme is called that.</p>}
    </>
  )
}
