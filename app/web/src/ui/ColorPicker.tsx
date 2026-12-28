import { Popover } from '@base-ui/react/popover'
import { ArrowRight, CaretDown, WarningCircle } from '@phosphor-icons/react'
import { useEffect, useMemo, useRef, useState, type KeyboardEvent, type PointerEvent, type ReactNode } from 'react'
import * as Format from '@js/Format.js'
import * as LedColor from '@js/LedColor.js'
import * as Palette from '@js/Palette.js'
import { app, useApp } from '../core/app'
import type { Hex, Hint } from '../core/types'
import { Button, cx, Tip } from './kit'
import { Strip } from './Strip'

export interface Named { hex: Hex; label: string }
const clamp = (v: number) => Math.max(0, Math.min(1, v))

/** Hue, and the two of it that a plane shows. The hue is remembered here: grey has none. */
export function ColorPicker({ hex, onPick, shows, hints = [], swatches = [], foot }: { hex: Hex; onPick: (h: Hex) => void; shows?: Hex; hints?: Hint[]; swatches?: Named[]; foot?: ReactNode }) {
  const [c, setC] = useState<[number, number, number]>(() => LedColor.hexToHsv(hex)), sent = useRef(hex), first = useRef(hex)
  const [typed, setTyped] = useState<string | null>(null), recent = useApp((a) => a.ui.recent)
  useEffect(() => { if (hex !== sent.current) { sent.current = hex; setC(LedColor.hexToHsv(hex)) } }, [hex])
  useEffect(() => () => { if (sent.current !== first.current) app.ui.remember(sent.current) }, [])
  const put = (h: number, s: number, v: number) => {
    setC([h, s, v]); setTyped(null)
    const x = LedColor.hsvToHex(h, s, v)
    if (x !== sent.current) { sent.current = x; onPick(x) }
  }
  const use = (x: string) => { const n = LedColor.norm(x); sent.current = n; setC(LedColor.hexToHsv(n)); setTyped(null); onPick(n) }
  const drag = (at: (x: number, y: number) => void) => ({
    onPointerDown: (e: PointerEvent<HTMLDivElement>) => { e.currentTarget.setPointerCapture(e.pointerId); move(e, at) },
    onPointerMove: (e: PointerEvent<HTMLDivElement>) => { if (e.buttons & 1) move(e, at) },
  })
  const move = (e: PointerEvent<HTMLDivElement>, at: (x: number, y: number) => void) => { const r = e.currentTarget.getBoundingClientRect(); at(clamp((e.clientX - r.left) / r.width), clamp((e.clientY - r.top) / r.height)) }
  const plane = (e: KeyboardEvent) => {
    const d = e.shiftKey ? 0.1 : 0.02, m: Record<string, [number, number]> = { ArrowLeft: [-d, 0], ArrowRight: [d, 0], ArrowUp: [0, d], ArrowDown: [0, -d] }
    if (m[e.key]) { e.preventDefault(); put(c[0], clamp(c[1] + m[e.key][0]), clamp(c[2] + m[e.key][1])) }
  }
  const hue = (e: KeyboardEvent) => { const d = { ArrowLeft: -1, ArrowDown: -1, ArrowRight: 1, ArrowUp: 1 }[e.key]; if (d) { e.preventDefault(); put((c[0] + d * (e.shiftKey ? 15 : 3) + 360) % 360, c[1], c[2]) } }
  const warn = hints.find((h) => h?.level === 'warn'), warnText = warn ? Format.ledHintShort(warn.code) || warn.text : ''
  const row = (title: string, list: Named[]) => list.length > 0 && (
    <div className="pick-row"><span>{title}</span><div>{list.map((s) => <Tip key={s.hex + s.label} text={s.label}><button type="button" className={cx('pick-chip', s.hex === hex && 'on')} style={{ background: `#${s.hex}` }} aria-label={`${s.label}, ${s.hex}`} onClick={() => use(s.hex)} /></Tip>)}</div></div>
  )
  return (
    <div className="picker">
      <div className="plane" role="slider" tabIndex={0} aria-label="Strength and brightness" aria-valuenow={Math.round(c[1] * 100)} aria-valuetext={`${Math.round(c[1] * 100)} % strong, ${Math.round(c[2] * 100)} % bright`} onKeyDown={plane}
        style={{ background: `linear-gradient(to top, #000, transparent), linear-gradient(to right, #fff, #${LedColor.hsvToHex(c[0], 1, 1)})` }} {...drag((x, y) => put(c[0], x, 1 - y))}>
        <i style={{ left: `${c[1] * 100}%`, top: `${(1 - c[2]) * 100}%`, background: `#${hex}` }} />
      </div>
      <div className="hue" role="slider" tabIndex={0} aria-label="Hue" aria-valuemin={0} aria-valuemax={360} aria-valuenow={Math.round(c[0])} aria-valuetext={Palette.colourName(LedColor.hsvToHex(c[0], 1, 1))} onKeyDown={hue} {...drag((x) => put(Math.min(359.9, x * 360), c[1], c[2]))}>
        <i style={{ left: `${(c[0] / 360) * 100}%`, background: `#${LedColor.hsvToHex(c[0], 1, 1)}` }} />
      </div>
      <div className="pick-hex">
        <label className={cx('field', typed !== null && !LedColor.isHex(typed) && 'bad')}>#<input value={typed ?? hex} aria-label="Colour code" spellCheck={false} maxLength={7} onFocus={(e) => e.currentTarget.select()} onBlur={() => setTyped(null)}
          onChange={(e) => { const v = e.target.value.trim(); if (LedColor.isHex(v)) { use(v); setTyped(v.replace('#', '')) } else setTyped(v) }} onKeyDown={(e) => { if (e.key !== 'Escape') e.stopPropagation() }} /></label>
        <span>{Palette.colourName(hex)}</span>
        {hex !== first.current && <Button small kind="quiet" onClick={() => use(first.current)} tip="Back to the colour it had">Undo</Button>}
      </div>
      {row('Theme', swatches)}
      {row('Right on LEDs', Palette.PRESETS.map((h: Hex) => ({ hex: h, label: Palette.colourName(h) })))}
      {row('Recent', recent.map((h) => ({ hex: h, label: Palette.colourName(h) })))}
      {shows && shows !== hex && <p className="pick-led">On the LEDs <i style={{ background: `#${hex}` }} /><ArrowRight size={13} aria-label="becomes" /><i style={{ background: `#${shows}` }} /></p>}
      {warn && <p className="pick-warn"><WarningCircle size={17} weight="bold" aria-hidden /><span>{warnText}</span>{warn.fix && warn.fix !== hex && <Button small onClick={() => use(warn.fix!)} tip="The nearest colour that looks right on LEDs"><i className="pick-dot" style={{ background: `#${warn.fix}` }} />Use this</Button>}</p>}
      {foot && <footer>{foot}</footer>}
    </div>
  )
}

function Run({ hex }: { hex: Hex }) { const light = useMemo(() => ({ colors: [hex || '000000'] }), [hex]); return <Strip lit light={light} n={36} /> }
/** A colour that opens its picker. `big`: a run of LEDs in it. */
export function Swatch({ hex, label, onPick, shows, hints, swatches, foot, big, open, onOpen, disabled }: { hex: Hex; label: string; onPick: (h: Hex) => void; shows?: Hex; hints?: Hint[]; swatches?: Named[]; foot?: ReactNode; big?: boolean; open?: boolean; onOpen?: (o: boolean) => void; disabled?: boolean }) {
  return (
    <Popover.Root open={open} onOpenChange={onOpen}>
      <Popover.Trigger disabled={disabled} className={cx('swatch', big && 'big')} style={big ? undefined : { backgroundColor: `#${hex || '000000'}` }} aria-label={`${label}, ${Palette.colourName(hex)}`}>
        {big && <Run hex={hex} />}
        {hints?.some((h) => h?.level === 'warn') && <WarningCircle size={big ? 17 : 15} weight="fill" aria-label="May look different on LEDs" />}
        {big && <CaretDown size={13} weight="bold" aria-hidden />}
      </Popover.Trigger>
      <Popover.Portal><Popover.Positioner side="bottom" align="start" sideOffset={8} collisionPadding={12} className="layer"><Popover.Popup className="popover" aria-label={label}>
        <ColorPicker hex={hex} onPick={onPick} shows={shows} hints={hints} swatches={swatches} foot={foot} />
      </Popover.Popup></Popover.Positioner></Popover.Portal>
    </Popover.Root>
  )
}
