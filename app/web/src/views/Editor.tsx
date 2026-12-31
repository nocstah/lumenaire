import { ArrowLeft, ArrowUUpLeft, CaretRight, ChatCircleText, Circuitry, CopySimple, DotsThree, Fan, FloppyDiskBack, GraphicsCard, Lightbulb, Memory, PlugsConnected, TextT, Trash, CircleDashed } from '@phosphor-icons/react'
import { AnimatePresence, motion } from 'motion/react'
import { useEffect, useMemo, useRef, useState, type FocusEvent, type PointerEvent, type ReactNode } from 'react'
import * as Effects from '@js/Effects.js'
import * as Format from '@js/Format.js'
import * as LedColor from '@js/LedColor.js'
import * as Light from '@js/Light.js'
import { app, useApp } from '../core/app'
import type { Parts, Unit } from '../core/parts'
import { alike } from '../core/store'
import type { Json, Slot } from '../core/types'
import type { Trying } from '../core/ui'
import { Swatch } from '../ui/ColorPicker'
import { Button, cx, Dots, IconButton, Menu, Row, Say, Switch, Tip, type MenuItem } from '../ui/kit'
import { Glide } from '../ui/Glide'
import { blocks, DARK, Strip } from '../ui/Strip'
import { Trio } from '../ui/Wheel'
import { Controls, LightBox, lightOf, paletteOf } from './Lights'
import { savedLine, SaveButton, UndoRedo, useSaving } from './Saving'
import { ScreensRow } from './Screen'

const ICON: Record<string, typeof Fan> = { fan: Fan, strimer: PlugsConnected, ring: CircleDashed, gpu: GraphicsCard, board: Circuitry, ram: Memory }

export function Editor() {
  const p = useApp((a) => a.parts), v = useApp((a) => ({ state: a.editor.state, name: a.editor.name, error: a.editor.error, code: a.editor.errorCode }), alike)
  return (
    <section tabIndex={-1} className="pane" aria-label="Theme editor">
      <Bar p={p} />
      <div className="scroll">
        {p ? <Body p={p} /> : v.state === 'failed' ? (
          <div className="nothing"><p>{v.error || "This theme couldn't be opened."}</p><div className="acts"><Button onClick={() => app.ui.again()}>{v.code === 'exists' ? 'Choose another name' : 'Try again'}</Button><Button kind="quiet" onClick={() => app.ui.closeEditor(true)}>Back to themes</Button></div></div>
        ) : <div className="opening" aria-label="Opening the theme">{[84, 150, 200].map((h) => <div key={h} className="ghost" style={{ height: h, aspectRatio: 'auto' }} />)}</div>}
      </div>
    </section>
  )
}

function Bar({ p }: { p: Parts | null }) {
  const s = useSaving(), n = useApp((a) => a.editor.name), asked = useApp((a) => a.ui.cameFrom === 'ask')
  const items = (): MenuItem[] => [
    ...(s.mode === 'edit' ? [
      ...(s.conflict ? [{ key: 'over', label: 'Overwrite the saved theme', icon: FloppyDiskBack, run: () => void app.editor.save({ force: true }) }] : []),
      { key: 'as', label: 'Save as a copy…', icon: CopySimple, off: !s.open, run: () => app.ui.askSaveAs() },
      { key: 'rename', label: 'Rename…', icon: TextT, off: s.auto, note: s.auto ? 'Themes made from Omarchy keep their name' : undefined, run: () => app.ui.askRename(n) },
      { key: 'back', label: 'Discard changes…', icon: ArrowUUpLeft, off: !s.dirty, line: true, run: () => app.ui.askDiscard() },
      { key: 'delete', label: 'Delete the theme…', icon: Trash, danger: true, run: () => app.ui.askDelete(n, true) },
    ] : [{ key: 'drop', label: 'Discard this theme…', icon: Trash, danger: true, run: () => app.ui.askDiscard() }]),
  ]
  return (
    <div className="bar edit-bar">
      <IconButton icon={ArrowLeft} label={asked ? 'Back to the conversation' : 'Back to themes'} tip={asked ? 'Back to the conversation  Esc' : 'Back  Esc'} onClick={() => app.ui.leaveEditor()} />
      <p className="bar-state">{p ? savedLine(s) : ''}</p>
      <IconButton icon={ChatCircleText} size={20} label="Ask for a change" disabled={!p} onClick={() => app.ui.go('ask')} />
      <UndoRedo s={s} />
      <Menu items={items}><IconButton icon={DotsThree} size={22} label="More" /></Menu>
      <SaveButton s={s} />
    </div>
  )
}

function Section({ title, text, id, children }: { title: string; text?: ReactNode; id: string; children: ReactNode }) {
  return <section className="section" id={`at-${id}`}><header><h2>{title}</h2>{text && <p>{text}</p>}</header>{children}</section>
}
function Body({ p }: { p: Parts }) {
  const e = useApp((a) => ({ error: a.editor.error, detail: a.editor.errorDetail, code: a.editor.errorCode, name: a.editor.name, resumed: a.ui.resumed && a.editor.view?.dirty === true, auto: a.editor.view?.auto === true, conflict: a.editor.view?.conflict === true }), alike)
  const goTo = useApp((a) => a.ui.goTo)
  // A part that was clicked in the drawing: once the theme is open, it comes into view.
  useEffect(() => {
    if (!goTo) return
    if (app.media.screen(goTo) && !p.byId[goTo]) { app.ui.openScreen(goTo); return }
    if (p.byId[goTo] && app.ui.part === goTo && !goTo.startsWith('@') && p.byId[goTo].parent && !p.own(p.byId[goTo])) app.ui.aim(goTo)
    const id = app.ui.part || goTo, t = setTimeout(() => { document.getElementById(`at-${id}`)?.scrollIntoView({ block: 'nearest', behavior: matchMedia('(prefers-reduced-motion: reduce)').matches ? 'auto' : 'smooth' }); app.ui.set({ goTo: '' }) }, 60)
    return () => clearTimeout(t)
  }, [goTo, p])
  // Where every part has a light of its own, the theme's colours do nothing: what does something comes first, and keeps
  // its place for as long as the theme is open.
  const none = !(['primary', 'secondary', 'accent'] as const).some((k) => p.followers[k].length), was = useRef({ name: '', partsFirst: false })
  if (was.current.name !== e.name) was.current = { name: e.name, partsFirst: none }
  const { partsFirst } = was.current
  const parts = <><Section id="parts" title="Parts" text={none ? 'Each has a light of its own in this theme. Click a part of the case to come straight to it.' : "Every light follows the theme's colours until you give it its own. Click a part of the case to come straight to it."}>
        <ul className="parts">{p.tops.map((u) => <Part key={u.id} p={p} u={u} />)}</ul>
      </Section>
      <ScreensRow />
      <Section id="more" title="On this PC"><Advanced p={p} /></Section></>
  const colours = <><Colours p={p} none={none} />{p.hasScene && <Scene p={p} />}</>
  return (
    <div className="body two">
      {e.resumed && <div className="strip-row"><p>These changes are from last time and aren't saved yet.</p><Button small kind="quiet" onClick={() => app.ui.set({ resumed: false })}>Keep editing</Button><Button small onClick={() => app.ui.askDiscard()}>Discard…</Button></div>}
      {e.conflict ? <div className="strip-row warn"><p>{Format.themeName(e.name)} was changed outside the editor.</p><Button small onClick={() => app.ui.askSaveAs()}>Save as a copy…</Button><Button small onClick={() => void app.editor.save({ force: true })}>Overwrite it</Button></div>
        : e.auto && <div className="strip-row"><p>This look is made from your Omarchy theme. Saving it stops it following Omarchy.</p><Button small onClick={() => app.ui.askSaveAs()}>Save as a copy…</Button></div>}
      {p.errors.length > 0 && <div className="strip-row warn"><p>Can't save yet. {p.problemText(p.errors[0])}{p.errors.length > 1 && ` And ${p.errors.length - 1} more.`}</p>
        <Button small onClick={() => { const at = p.unitAt(String(p.errors[0].path ?? '')); app.ui.set({ part: p.byId[at] ? at : '', goTo: at }) }}>Show</Button></div>}
      {e.error && !e.conflict && !p.errors.length && <Say text={e.error} level="urgent" tip={e.detail} />}
      <div className="col">{partsFirst ? parts : colours}</div>
      <div className="col">{partsFirst ? colours : parts}</div>
    </div>
  )
}

function Colours({ p, none }: { p: Parts; none: boolean }) {
  const names = [['primary', 'Main'], ['secondary', 'Second'], ['accent', 'Accent']] as const, used = p.followers
  return (
    <Section id="palette" title="Colours">
      {none ? <div className="strip-row"><p>No part follows the theme's three colours now. Letting them follow replaces the lights that were made for each part. Undo brings those back.</p><Button small onClick={() => p.followAll()}>Let every part follow</Button></div>
        : <Trio onPick={(k, h) => p.setColour(k, h)} rows={names.map(([k, label]) => {
        const c = p.colour(k), who = used[k].join(', '), what = who ? who[0].toUpperCase() + who.slice(1) : 'No light uses it now'
        return { key: k, label, hex: c.value, follows: !c.set, note: c.set ? what : 'Follows the main colour', swatch: <Swatch big hex={c.value} label={label} shows={c.shows} hints={c.hints} swatches={paletteOf(p)} onPick={(h) => p.setColour(k, h)}
          foot={k !== 'primary' && c.set && <Button small onClick={() => p.setColour(k, null)} tip="Works it out from your other colours again">Follow the main colour</Button>} /> }
      })} />}
      <Variations p={p} />
    </Section>
  )
}
/** Resting on a choice shows it on the drawing; leaving takes it off again, and choosing it leaves it there. */
function trial(t: Trying | null, on: boolean, choose: () => void) {
  if (on || !t) return { onClick: choose, onPointerEnter: () => app.ui.tryOn(null) }
  return {
    onPointerEnter: (e: PointerEvent) => { if (e.pointerType !== 'touch') app.ui.tryOn(t) }, onPointerLeave: () => app.ui.tryOn(null),
    onFocus: (e: FocusEvent<HTMLElement>) => { if (e.currentTarget.matches(':focus-visible')) app.ui.tryOn(t) }, onBlur: () => app.ui.tryOn(null),
    onClick: () => { app.ui.keepTrying(t); choose() },
  }
}
/** Once the theme itself has what was chosen, the drawing goes by the theme again. */
function useTried(what: Trying['what'], waits: boolean) {
  const kept = useApp((a) => a.ui.trying?.kept === true && a.ui.trying.what === what), was = useRef(false)
  useEffect(() => { if (kept && was.current && !waits) app.ui.tried(); was.current = kept && waits }, [kept, waits])
}
function Variations({ p }: { p: Parts }) {
  const v = useApp((a) => ({ can: a.editor.variationsAvailable, list: a.editor.variations, wanted: a.editor.variationsWanted, note: a.editor.lightNote?.where === 'variation' ? a.editor.lightNote : null, open: a.ui.variationsOpen }), alike), now = p.variationNow
  useEffect(() => { if (v.can && !v.wanted) app.editor.wantVariations(true) }, [v.can, v.wanted])
  useTried('variation', useApp((a) => [a.editor.lightNow, ...a.editor.lightQueue].some((x) => x?.where === 'variation')))
  const scene = p.scene?.effect ? p.slot(p.sceneUnit, 'all') : null
  if (!v.can || (v.list && v.list.length < 2)) return null
  return (
    <div className="sub">
      <h3>Variations</h3>
      <div className="tiles wide" role="radiogroup" aria-label="Variations">
        <Glide on="[aria-checked=true]" at={now} also={String(v.list?.length)} className="tile-on" />
        {v.list ? v.list.map((x) => (
          <button key={x.name} type="button" role="radio" aria-checked={x.name === now} aria-description={x.text} className="tile" {...trial(x.lights ? { what: 'variation', name: x.name, title: x.title, text: x.text, lights: x.lights } : null, x.name === now, () => p.setVariation(x.name))}>
            <Shades x={x} scene={scene} /><strong>{x.title}</strong></button>
        )) : Array.from({ length: 8 }, (_, i) => <div key={i} className="tile"><Strip lit light={DARK} n={18} /><strong>&nbsp;</strong></div>)}
      </div>
      {v.note && <Say {...v.note} />}
    </div>
  )
}

/** What a variation makes of the lights: moving, when the theme does. */
function Shades({ x, scene }: { x: Json; scene: Slot | null }) {
  const key = JSON.stringify([x.palette, x.colors, scene && lightOf(scene)])
  const light = useMemo(() => {
    const colors = ((x.colors ?? []) as string[]).slice(0, 6).map((c) => c.replace('#', ''))
    return scene ? { ...lightOf(scene), colors: LedColor.moving({ ...x.palette, led_safe: false }) } : { colors, row: blocks(colors, 18) }
  }, [key])
  return <Strip lit light={light} n={18} quick />
}

function Scene({ p }: { p: Parts }) {
  const now = p.sceneNow, u = p.sceneUnit, s = p.slot(u, 'all'), wait = p.waiting(u, 'all'), note = p.note(u), own = p.scene?.own ?? [], all = p.view.roles
  const words = Light.sceneWords(p.scene, all), colours = s ? s.colours.value : p.moving(), [open, setOpen] = useState(false)
  useTried('scene', !!wait)
  const none = own.length > 0 && !(p.scene?.covers?.length) && p.units.every((x) => x.isGroup || !x.light || own.includes(x.id))     // every part has a light of its own
  const trying = (name: string, title: string, effect?: Json): Trying | null => (none ? null : { what: 'scene', name, title, effect })
  return (
    <Section id="scene" title="Moving light" text="One slow movement that runs through the whole case.">
      <div className="tiles wide" role="radiogroup" aria-label="Moving light">
        <Glide on="[aria-checked=true]" at={now} className="tile-on" />
        <button type="button" role="radio" aria-checked={now === 'off'} className="tile" {...trial(trying('off', 'No moving light'), now === 'off', () => p.setScene('off'))}><Strip lit light={DARK} n={22} /><strong>Off</strong><small>The lights hold still</small></button>
        {(p.limits.effects as Json[]).map((e) => (
          <button key={e.name} type="button" role="radio" aria-checked={now === e.name} className="tile" {...trial(trying(e.name, Light.title(e.name), e), now === e.name, () => p.setScene(e.name))}>
            <Strip lit light={now === e.name && s && !wait ? lightOf(s) : { ...e.defaults, effect: e.name, colors: colours }} n={22} quick={now !== e.name} /><strong>{Light.title(e.name)}</strong><small>{e.text}</small></button>
        ))}
      </div>
      {none && now === 'off' && <Say text="Nothing would move now: every part has its own light." />}
      {!wait && now !== 'off' && s && <>
        <div className={cx('scene-line', Light.unheard(p.scene, all) && 'strip-row')}><Say text={Effects.faint(lightOf(s)) ? `${Light.title(now)} hardly shows here: the colours are nearly alike.` : words.text} tip={words.tip} />
          {own.length > 0 && <Button small onClick={() => p.followScene()} tip={`Drops the lights this theme sets on ${Light.listed(Light.partWords(own, all))}`}>Let every part follow</Button>}
          <Button small kind="quiet" aria-expanded={open} onClick={() => setOpen(!open)}>{open ? 'Done' : 'Adjust'}</Button></div>
        <Fold open={open}><Controls p={p} u={u} s={s} tag="all" /></Fold>
      </>}
      {note && <Say {...note} />}
    </Section>
  )
}
export function Fold({ open, children }: { open: boolean; children: ReactNode }) {
  return <AnimatePresence initial={false}>{open && <motion.div className="fold" initial={{ height: 0, opacity: 0 }} animate={{ height: 'auto', opacity: 1 }} exit={{ height: 0, opacity: 0 }} transition={{ type: 'spring', duration: 0.32, bounce: 0 }}>{children}</motion.div>}</AnimatePresence>
}

function Part({ p, u }: { p: Parts; u: Unit }) {
  const part = useApp((a) => a.ui.part), kids = p.children(u.id), on = part === u.id, within = kids.some((k) => k.id === part), open = on || within
  const st = p.state(u), I = ICON[u.kind] ?? Lightbulb, custom = p.custom(u), ref = useRef<HTMLLIElement>(null)
  return (
    <li className={cx('part', open && 'open')} id={`at-${u.id}`} ref={ref}>
      <button type="button" className="part-head" aria-expanded={open} onClick={() => app.ui.set({ part: open && !within ? '' : u.id })}>
        <I size={20} aria-hidden /><strong>{p.title(u)}</strong><Tip text={st.tip}><span className={cx('part-state', st.accent && 'own')}>{st.text}</span></Tip><Dots colours={p.colours(u)} most={5} /><CaretRight size={14} weight="bold" className="turn" aria-hidden />
      </button>
      <Fold open={open}>
        <div className="part-in">
          {on || !within ? <LightBox p={p} u={u} /> : null}
          {kids.length > 0 && <div className="kids">
            <h4>{u.isGroup ? 'One by one' : 'Also'}</h4>
            {kids.map((k) => { const s = p.state(k), sel = part === k.id; return (
              <div key={k.id} id={`at-${k.id}`} className={cx('kid', sel && 'open')}>
                <button type="button" className="kid-head" aria-expanded={sel} onClick={() => app.ui.set({ part: sel ? u.id : k.id })}><span>{p.title(k)}</span>{s.text && <span className={cx('part-state', s.accent && 'own')}>{s.text}</span>}<Dots colours={p.colours(k)} most={4} /><CaretRight size={13} weight="bold" className="turn" aria-hidden /></button>
                <Fold open={sel}><div className="kid-in"><LightBox p={p} u={k} />{p.own(k) && k.form !== 'readonly' && <Button small kind="quiet" onClick={() => p.reset(k)}>{p.resetLabel(k)}</Button>}</div></Fold>
              </div>) })}
          </div>}
          {custom && u.form !== 'readonly' && !within && <Button small kind="quiet" className="reset" onClick={() => p.reset(u)}>{p.resetLabel(u)}</Button>}
        </div>
      </Fold>
    </li>
  )
}
function Advanced({ p }: { p: Parts }) {
  const cal = p.view.calibration, here = cal?.enabled && p.draft.led?.calibrated_for === (cal.machine || p.view.machine), heat = p.colour('alert')
  return (
    <>
      <Row title="Keep colours vivid on LEDs" text="Pale colours look white on LEDs. This pushes the theme's three colours to full strength."><Switch label="Keep colours vivid on LEDs" on={p.draft.palette?.led_safe !== false} onChange={(on) => app.editor.set('/palette/led_safe', on ? null : false)} /></Row>
      {cal?.enabled && <Row title="Colour correction for this PC" text={here ? 'Off: this theme was made for these LEDs, so its colours go out as they are.' : 'On: colours that come out wrong on these LEDs are corrected.'}><Switch label="Colour correction for this PC" on={!here} onChange={(on) => app.editor.set(cal.path || '/led/calibrated_for', on ? null : String(cal.machine || p.view.machine || ''))} /></Row>}
      <Row title="Heat warning colour" text="The Lian Li lights turn this colour when something gets too hot."><Swatch hex={heat.value} label="Heat warning colour" swatches={paletteOf(p)} onPick={(h) => p.setColour('alert', h)} foot={heat.set && <Button small onClick={() => p.setColour('alert', null)}>Use the usual one</Button>} /></Row>
    </>
  )
}
