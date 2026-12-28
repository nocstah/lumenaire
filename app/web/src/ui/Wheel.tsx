import { useEffect, useMemo, useRef, useState, type KeyboardEvent, type PointerEvent, type ReactNode } from 'react'
import * as LedColor from '@js/LedColor.js'
import * as Palette from '@js/Palette.js'
import { app } from '../core/app'
import { luminance } from '../core/palette'
import type { Hex } from '../core/types'
import { cx } from './kit'

/** One colour on the wheel. `follows`: worked out from the main one, until it is moved. */
export interface Spot { key: string; label: string; hex: Hex; follows?: boolean }
interface At { h: number; s: number; vh: number; vs: number }
const RINGS = 7, still = () => matchMedia('(prefers-reduced-motion: reduce)').matches
const wrap = (h: number) => ((h % 360) + 360) % 360

/** Where a hue and a strength are on a wheel of radius 1: red at the top, and on with the clock. */
export const place = (h: number, s: number) => { const a = ((h - 90) * Math.PI) / 180; return { x: Math.cos(a) * s, y: Math.sin(a) * s } }
export const hueAt = (x: number, y: number) => ({ h: wrap((Math.atan2(y, x) * 180) / Math.PI + 90), s: Math.min(1, Math.hypot(x, y)) })

/** A disc of LEDs, lit where the theme's colours are. Drag one, or press anywhere: the nearest comes to you. */
export function Wheel({ spots, onPick, hot = '' }: { spots: Spot[]; onPick: (key: string, hex: Hex) => void; hot?: string }) {
  const canvas = useRef<HTMLCanvasElement>(null), disc = useRef<HTMLDivElement>(null), knobs = useRef<Record<string, HTMLElement | null>>({})
  const [held, setHeld] = useState(''), top = useRef('')
  const st = useRef({ at: new Map<string, At>(), id: 0, last: 0, over: null as { x: number; y: number } | null, spots, held: '', sent: '' })
  st.current.spots = spots
  const beads = useMemo(() => Array.from({ length: RINGS + 1 }, (_, k) => Array.from({ length: Math.max(1, k * 6) }, (_, i) => {
    const h = k ? (i / (k * 6)) * 360 : 0, s = k / RINGS, c = LedColor.hsvToHex(h, s, 1) as string
    const lum = luminance(`#${c}`)
    // At rest every hue is as easy to see as the next: blue needs nearly all it has, yellow a third.
    return { ...place(h, s), c: [0, 2, 4].map((j) => parseInt(c.slice(j, j + 2), 16)), rest: Math.max(0.3, Math.min(0.92, (0.075 / lum) ** 0.45)) }
  })).flat(), [])

  const run = useRef(() => {})
  run.current = () => {
    const s = st.current, c = canvas.current
    if (s.id || !c) return
    s.last = 0
    const step = (ms: number) => {
      s.id = 0
      const dt = s.last ? Math.min(0.032, (ms - s.last) / 1000) : 0.016
      s.last = ms
      let moving = false
      for (const p of s.spots) {
        const [h, q] = LedColor.hexToHsv(p.hex) as number[], a = s.at.get(p.key)
        if (!a) { s.at.set(p.key, { h, s: q, vh: 0, vs: 0 }); continue }
        const to = q < 0.02 ? a.h : a.h + ((((h - a.h) % 360) + 540) % 360) - 180     // the short way round; grey has no hue
        if (s.held === p.key || still()) { Object.assign(a, { h: to, s: q, vh: 0, vs: 0 }); continue }
        for (let i = 0; i < 2; i++) {
          a.vh += (190 * (to - a.h) - 21 * a.vh) * (dt / 2); a.h += a.vh * (dt / 2)
          a.vs += (190 * (q - a.s) - 21 * a.vs) * (dt / 2); a.s += a.vs * (dt / 2)
        }
        if (Math.abs(to - a.h) + Math.abs(a.vh) * 0.1 < 0.2 && Math.abs(q - a.s) + Math.abs(a.vs) * 0.1 < 0.002) { Object.assign(a, { h: to, s: q, vh: 0, vs: 0 }) } else moving = true
      }
      paint()
      if (moving) s.id = requestAnimationFrame(step)
    }
    s.id = requestAnimationFrame(step)
  }
  const paint = () => {
    const s = st.current, c = canvas.current!, size = c.clientWidth
    if (!size) return
    const r = Math.min(2, devicePixelRatio || 1), w = Math.round(size * r)
    if (c.width !== w) c.width = c.height = w
    const x = c.getContext('2d')!, mid = w / 2, R = mid * 0.88, gap = R / RINGS
    const on = s.spots.map((p) => { const a = s.at.get(p.key)!, q = place(a.h, a.s); return { ...q, key: p.key } })
    x.clearRect(0, 0, w, w)
    for (const b of beads) {
      let near = 0
      for (const p of on) near = Math.max(near, Math.exp(-(((b.x - p.x) ** 2 + (b.y - p.y) ** 2) * RINGS * RINGS) / 2.6))
      if (s.over) near = Math.max(near, 0.6 * Math.exp(-(((b.x - s.over.x) ** 2 + (b.y - s.over.y) ** 2) * RINGS * RINGS) / 2))
      const k = b.rest + (1 - b.rest) * near, [cr, cg, cb] = b.c, bx = mid + b.x * R, by = mid + b.y * R
      if (near > 0.08) { x.fillStyle = `rgb(${cr} ${cg} ${cb} / ${0.2 * near})`; x.beginPath(); x.arc(bx, by, gap * 0.92, 0, 7); x.fill() }
      x.fillStyle = `rgb(${cr * k} ${cg * k} ${cb * k})`; x.beginPath(); x.arc(bx, by, gap * (0.25 + 0.11 * near), 0, 7); x.fill()
    }
    x.strokeStyle = 'rgb(255 255 255 / .3)'; x.lineWidth = r; x.lineJoin = 'round'; x.beginPath()
    on.forEach((p, i) => x[i ? 'lineTo' : 'moveTo'](mid + p.x * R, mid + p.y * R)); x.closePath(); x.stroke()
    for (const p of on) { const e = knobs.current[p.key]; if (e) e.style.translate = `${(p.x * R) / r}px ${(p.y * R) / r}px` }
  }
  useEffect(() => { run.current() }, [spots])
  useEffect(() => {
    const again = () => { if (st.current.at.size) paint() }, c = canvas.current!, o = new ResizeObserver(again)
    o.observe(c); c.addEventListener('contextrestored', again) // as in Strip: a graphics card that starts over empties it
    return () => { o.disconnect(); c.removeEventListener('contextrestored', again); cancelAnimationFrame(st.current.id); st.current.id = 0 }
  }, [])

  const spot = (e: PointerEvent) => { const r = disc.current!.getBoundingClientRect(), R = (r.width / 2) * 0.88; return { x: (e.clientX - r.x - r.width / 2) / R, y: (e.clientY - r.y - r.height / 2) / R } }
  const send = (key: string, h: number, q: number) => {
    const s = st.current, v = Math.max(0.3, (LedColor.hexToHsv(s.spots.find((p) => p.key === key)!.hex) as number[])[2])
    const x = LedColor.hsvToHex(wrap(h), q, v) as Hex
    if (x === s.sent) return
    s.sent = x; onPick(key, x)
    const a = s.at.get(key); if (a) a.h += ((((h - a.h) % 360) + 540) % 360) - 180
  }
  const down = (e: PointerEvent<HTMLDivElement>) => {
    if (e.button) return
    const p = spot(e), s = st.current
    if (Math.hypot(p.x, p.y) > 1.14) return
    const far = (k: string) => { const a = s.at.get(k)!, q = place(a.h, a.s); return Math.hypot(q.x - p.x, q.y - p.y) - (k === top.current ? 0.02 : 0) }
    const key = s.spots.map((x) => x.key).sort((a, b) => far(a) - far(b))[0]
    e.currentTarget.setPointerCapture(e.pointerId)
    s.held = top.current = key; s.sent = ''; setHeld(key)
    if (far(key) > 0.09) { const c = hueAt(p.x, p.y); send(key, c.h, c.s) }
  }
  const move = (e: PointerEvent) => {
    const p = spot(e), s = st.current
    s.over = Math.hypot(p.x, p.y) < 1.1 ? p : null
    if (s.held) { const c = hueAt(p.x, p.y); send(s.held, c.h, c.s < 0.05 ? 0 : c.s) }
    run.current()
  }
  const up = () => { const s = st.current; if (!s.held) return; if (s.sent) app.ui.remember(s.sent); s.held = ''; setHeld('') }
  const keys = (e: KeyboardEvent, p: Spot) => {
    const d = e.shiftKey ? 5 : 1, m: Record<string, [number, number]> = { ArrowRight: [3 * d, 0], ArrowLeft: [-3 * d, 0], ArrowUp: [0, 0.03 * d], ArrowDown: [0, -0.03 * d] }, by = m[e.key]
    if (!by) return
    e.preventDefault()
    const a = st.current.at.get(p.key)!, q = (LedColor.hexToHsv(p.hex) as number[])[1]
    st.current.sent = ''; send(p.key, a.h + by[0], Math.max(0, Math.min(1, q + by[1])))
  }
  return (
    <div ref={disc} className={cx('wheel', held && 'held')} onPointerDown={down} onPointerMove={move} onPointerUp={up} onPointerCancel={up} onPointerLeave={() => { st.current.over = null; run.current() }}>
      <canvas ref={canvas} aria-hidden />
      {spots.map((p) => <span key={p.key} ref={(e) => { knobs.current[p.key] = e }} role="slider" tabIndex={0} aria-label={`${p.label}, on the colour wheel`} aria-valuemin={0} aria-valuemax={360} aria-valuenow={Math.round((LedColor.hexToHsv(p.hex) as number[])[0])} aria-valuetext={Palette.colourName(p.hex)}
        className={cx('knob', p.key === spots[0].key && 'main', p.follows && 'follows', (hot === p.key || held === p.key) && 'hot')} style={{ background: `#${p.hex}`, zIndex: held === p.key || top.current === p.key ? 3 : 2 }} onKeyDown={(e) => keys(e, p)} />)}
    </div>
  )
}

export interface TrioRow extends Spot { note?: string; swatch: ReactNode }
/** The theme's three colours: on the wheel, and one by one beside it. `off`: nothing on the case goes by them. */
export function Trio({ rows, onPick, large, off, children }: { rows: TrioRow[]; onPick: (key: string, hex: Hex) => void; large?: boolean; off?: boolean; children?: ReactNode }) {
  const [hot, setHot] = useState('')
  const spots = useMemo(() => rows.map(({ key, label, hex, follows }) => ({ key, label, hex, follows })), [JSON.stringify(rows.map((r) => [r.key, r.hex, r.follows]))])
  return (
    <div className={cx('trio', large && 'large', off && 'off')}>
      <Wheel spots={spots} onPick={onPick} hot={hot} />
      <div className="trio-side">
        <ul onPointerLeave={() => setHot('')}>
          {rows.map((r) => <li key={r.key} className="trio-row" onPointerEnter={() => setHot(r.key)}><p><strong>{r.label}</strong><span>{Palette.colourName(r.hex)}</span>{r.note && <small>{r.note}</small>}</p>{r.swatch}</li>)}
        </ul>
        {children}
      </div>
    </div>
  )
}
