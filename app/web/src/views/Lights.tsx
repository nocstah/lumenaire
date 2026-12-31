import { Menu as M } from '@base-ui/react/menu'
import { ArrowClockwise, ArrowCounterClockwise, ArrowLeft, ArrowRight, CaretDown, CaretRight, Check, Plus } from '@phosphor-icons/react'
import { useState } from 'react'
import * as Effects from '@js/Effects.js'
import * as Light from '@js/Light.js'
import type { Parts, Unit } from '../core/parts'
import type { Json, Slot } from '../core/types'
import { Swatch, type Named } from '../ui/ColorPicker'
import { Button, IconButton, Say, Segmented, Slider } from '../ui/kit'
import { Strip, type StripLight } from '../ui/Strip'

const ICONS: Record<string, typeof ArrowLeft> = { left: ArrowLeft, right: ArrowRight, clockwise: ArrowClockwise, anticlockwise: ArrowCounterClockwise }
export const lightOf = (s: Slot): StripLight => {
  const v = (k: string) => s.settings?.[k]?.value
  return { effect: s.kind === 'effect' ? s.name ?? undefined : undefined, colors: s.colours.value, floor: v('floor'), spread: s.part === 'one' ? 0 : v('spread'), reverse: v('reverse') === true, blend: v('blend'), offset: Number(s.offset) || 0, period: v('period') }
}
export const paletteOf = (p: Parts): Named[] => (['primary', 'secondary', 'accent'] as const).map((k, i) => ({ hex: p.colour(k).value, label: ['Main', 'Second', 'Accent'][i] })).filter((c) => c.hex)

/** All about the light of one part: what kind it is, its colours and how it moves. */
export function LightBox({ p, u }: { p: Parts; u: Unit }) {
  const slots = p.slots(u), note = p.note(u)
  if (u.form === 'readonly') return (
    <div className="light"><Say text={u.reason ?? 'This theme gives every fan or LED here a colour of its own, which has no controls here.'} /><Button small onClick={() => p.replaceWithOne(u)} tip="The first of its colours, for the whole part">Use one colour instead</Button></div>
  )
  return (
    <div className="light">
      {p.canSplit(u) && <div className="ctl"><span className="ctl-name">Bars</span><Segmented label="The two bars of each fan" value={slots.length > 1 ? 'two' : 'one'} onChange={(v) => p.setSplit(u, v === 'two')}
        options={[{ value: 'one', label: 'Together', tip: 'The inner and the outer bar have the same light' }, { value: 'two', label: 'Separate', tip: 'The inner and the outer bar each have their own' }]} /></div>}
      {slots.map((s) => <SlotBox key={s.slot} p={p} u={u} s={s} />)}
      {note && <Say {...note} />}
    </div>
  )
}
function SlotBox({ p, u, s }: { p: Parts; u: Unit; s: Slot }) {
  const tag = s.slot, wait = p.waiting(u, tag), follows = s.source === 'scene' && !u.isScene
  return (
    <div className="slot">
      <div className="ctl">
        <span className="ctl-name">{tag === 'inner' ? 'Inner' : tag === 'outer' ? 'Outer' : 'Light'}</span>
        <Kinds p={p} u={u} tag={tag} s={s} />
        {s.kind === 'colour' && !wait && <OneColour p={p} u={u} s={s} />}
      </div>
      {follows ? <Say text="Follows the moving light of the whole case. Pick a light here to give it its own." />
        : s.kind === 'list' ? <Say text="Each fan has a colour of its own. Pick a light to change that." />
        : s.kind === 'strands' ? <Strands p={p} u={u} s={s} /> : !wait && s.kind !== 'colour' && <Controls p={p} u={u} s={s} tag={tag} />}
    </div>
  )
}
function OneColour({ p, u, s }: { p: Parts; u: Unit; s: Slot }) {
  const c = s.colours
  return <Swatch hex={c.value[0]} label={`${p.title(u)}, colour`} shows={c.shows?.[0]} hints={c.hints?.[0]} swatches={paletteOf(p)} onPick={(h) => p.setColourAt(u, s.slot, 0, h)} />
}
/** The choice of light. The device's own ones are many and have only a name: they wait in a list of their own. */
function Kinds({ p, u, tag, s }: { p: Parts; u: Unit; tag: string; s: Slot }) {
  const wait = p.waiting(u, tag), now = wait || p.choice(u, tag)
  const own = s.colours.value.length > 1 ? s.colours.value.slice(0, 8) : p.moving()
  const item = (o: Json) => {
    const e = (p.limits.effects ?? []).find((x: Json) => x.name === o.effect)
    return (
      <M.RadioItem key={o.value} value={o.value} className="menu-item kind" closeOnClick>
        <span className="kind-mark"><M.RadioItemIndicator><Check size={15} weight="bold" /></M.RadioItemIndicator></span>
        <span>{o.label}{o.text && <small>{o.text}</small>}</span>
        {o.effect && <Strip lit light={{ ...e?.defaults, effect: o.effect, colors: own }} n={14} quick />}
      </M.RadioItem>
    )
  }
  const list = () => {
    const all = p.choices(u, tag), plain = all.filter((o) => !o.fold), more = all.filter((o) => o.fold), head = plain.findIndex((o) => o.group)
    return (
      <M.RadioGroup value={now} onValueChange={(v) => p.pick(u, tag, String(v))}>
        {plain.map((o, i) => <div key={o.value}>{i === head && i > 0 && <M.Separator className="menu-line" />}{item(o)}</div>)}
        {more.length > 0 && <><M.Separator className="menu-line" /><M.SubmenuRoot>
          <M.SubmenuTrigger className="menu-item kind"><span className="kind-mark">{more.some((o) => o.value === now) && <Check size={15} weight="bold" />}</span><span>{more[0].group}</span><CaretRight size={14} weight="bold" /></M.SubmenuTrigger>
          <M.Portal><M.Positioner className="layer" sideOffset={2} collisionPadding={12}><M.Popup className="menu"><M.RadioGroup value={now} onValueChange={(v) => p.pick(u, tag, String(v))}>{more.map(item)}</M.RadioGroup></M.Popup></M.Positioner></M.Portal>
        </M.SubmenuRoot></>}
      </M.RadioGroup>
    )
  }
  return (
    <M.Root modal={false}>
      <M.Trigger className="select" aria-label={`Kind of light: ${wait ? Light.choiceTitle(wait) : Light.kindTitle(s.kind, s.name)}`}><span>{wait ? Light.choiceTitle(wait) : Light.kindTitle(s.kind, s.name)}</span><CaretDown size={13} weight="bold" aria-hidden /></M.Trigger>
      <M.Portal><M.Positioner align="start" sideOffset={6} collisionPadding={12} className="layer"><M.Popup className="menu kinds"><List make={list} /></M.Popup></M.Positioner></M.Portal>
    </M.Root>
  )
}
const List = ({ make }: { make: () => React.ReactNode }) => make()

/** Colours, their order, and the settings of a light. */
export function Controls({ p, u, s, tag, strip = true }: { p: Parts; u: Unit; s: Slot; tag: string; strip?: boolean }) {
  const [open, setOpen] = useState(-1), list = s.colours.value, [lo, hi] = Light.colourRange(s) as [number, number], names: string[] = Light.settingsOf(s)
  const l = lightOf(s), faint = s.kind === 'effect' && Effects.faint(l)
  const move = (i: number, d: number) => { const to = [...list]; to.splice(i + d, 0, to.splice(i, 1)[0]); p.change(u, tag, { colours: to }); setOpen(i + d) }
  return (
    <div className="controls">
      {strip && (s.kind === 'effect' || s.kind === 'gradient') && <Strip lit light={l} n={u.kind === 'ram' ? 16 : 39} />}
      {faint && <Say text={`${Light.title(s.name)} hardly shows here: the colours are nearly alike.`} />}
      {hi > 0 && list.length > 0 && (
        <div className="ctl">
          <span className="ctl-name">{hi === 1 ? 'Colour' : 'Colours'}</span>
          <div className="colours">
            {list.map((c, i) => (
              <Swatch key={i} hex={c} label={list.length > 1 ? `Colour ${i + 1}` : 'Colour'} shows={s.colours.shows?.[i]} hints={s.colours.hints?.[i]} swatches={paletteOf(p)} open={open === i} onOpen={(o) => setOpen(o ? i : -1)} onPick={(h) => p.setColourAt(u, tag, i, h)}
                foot={list.length > 1 && <>
                  <Button small disabled={i === 0} icon={ArrowLeft} onClick={() => move(i, -1)}>Earlier</Button><Button small disabled={i === list.length - 1} icon={ArrowRight} onClick={() => move(i, 1)}>Later</Button>
                  {hi > lo && <Button small kind="danger" disabled={list.length <= lo} tip={list.length <= lo ? `It needs at least ${lo} ${lo === 1 ? 'colour' : 'colours'}` : ''} onClick={() => { setOpen(-1); p.setColours(u, tag, list.filter((_, j) => j !== i)) }}>Remove</Button>}
                </>} />
            ))}
            {hi > lo && <IconButton icon={Plus} label="Add a colour" tip={list.length < hi ? 'Add a colour' : `At most ${hi} colours`} disabled={list.length >= hi} onClick={() => { p.setColours(u, tag, [...list, list[list.length - 1]]); setOpen(list.length) }} />}
            {p.canFollowPalette(u, tag) && <Button small kind="quiet" onClick={() => p.followPalette(u, tag)} tip="Drops the colours picked here and follows Main, Second and Accent">Use theme colours</Button>}
          </div>
        </div>
      )}
      {names.map((k) => <Setting key={k} p={p} u={u} s={s} tag={tag} name={k} />)}
    </div>
  )
}
function Setting({ p, u, s, tag, name }: { p: Parts; u: Unit; s: Slot; tag: string; name: string }) {
  const set = s.settings[name], v = set.value, put = (x: Json) => { if (x !== v) p.setSetting(u, tag, name, x) }
  const title = Light.settingTitle(name), tip = Light.settingTip(name)
  if (!Light.isSlider(name)) {
    const o: Json[] = Light.settingOptions(name, set)
    return <div className="ctl"><span className="ctl-name">{title}</span><Segmented label={title} value={String(v)} options={o.map((x) => ({ value: x.value, label: x.label, tip: x.tooltip, icon: ICONS[x.icon] }))} onChange={(x) => put(name === 'reverse' ? x === 'true' : x)} /></div>
  }
  const [lo, hi] = (set.range ?? [0, 1]).map(Number)
  if (name === 'period') {
    // One step is one of the rounds there are, so an arrow key always gets somewhere. They grow with their length:
    // from 8 to 16 seconds is about as far as from 5 to 10 minutes.
    const all: number[] = Light.rounds([Light.shortestRound(s, p.limits, s.colours.value.length), hi]), far = (x: number) => Math.abs(Math.log(x / Number(v)))
    const at = all.reduce((best, x, i) => (far(x) < far(all[best]) ? i : best), 0)
    return <Slider label={title} tip={tip} value={at} min={0} max={Math.max(1, all.length - 1)} step={1} text={(i) => Light.roundText(i === at ? v : all[i] ?? v)} onChange={(i) => { if (i !== at && all[i]) put(all[i]) }} />
  }
  if (name === 'floor') return <Slider label={title} tip={tip} value={Math.round((1 - Number(v)) * 100)} min={0} max={100} step={5} text={(x) => Light.darkText(1 - x / 100)} onChange={(x) => put(Math.round(100 - x) / 100)} />
  if (name === 'spread') return <Slider label={title} tip={tip} value={Math.round(Number(v) * 100)} min={0} max={100} step={5} text={(x) => Light.spreadText(x / 100)} onChange={(x) => put(x / 100)} />
  return <Slider label={title} tip={tip} value={Number(v)} min={lo} max={hi} step={1} text={(x) => Light.settingText(name, x, set.range)} onChange={put} />
}
/** A cable, strand by strand. */
function Strands({ p, u, s }: { p: Parts; u: Unit; s: Slot }) {
  const [open, setOpen] = useState(-1)
  return (
    <ul className="strands">
      {(s.strands ?? []).map((_, i) => {
        const one = p.slot(u, `s${i}`)
        if (!one) return null
        return (
          <li key={i}>
            <button type="button" className="strand" aria-expanded={open === i} onClick={() => setOpen(open === i ? -1 : i)}><span>Strand {i + 1}</span><small>{Light.modeTitle(one.name)}</small><Strip lit light={{ colors: one.colours.value }} n={18} /><CaretDown size={13} weight="bold" aria-hidden /></button>
            {open === i && <div className="strand-in"><div className="ctl"><span className="ctl-name">Light</span><Kinds p={p} u={u} tag={`s${i}`} s={one} /></div><Controls p={p} u={u} s={one} tag={`s${i}`} strip={false} /></div>}
          </li>
        )
      })}
    </ul>
  )
}
