import { useMemo, useRef, useState, type KeyboardEvent, type PointerEvent } from 'react'
import * as Effects from '@js/Effects.js'
import * as Format from '@js/Format.js'
import type { Hex } from '../core/types'
import { cx } from '../ui/kit'
import { Strip } from '../ui/Strip'

const DAY = 1440, NOON = 720, STEP = 15, N = DAY / STEP
export const minutes = (t: string) => { const [h, m] = t.split(':').map(Number); return (((h || 0) * 60 + (m || 0)) % DAY + DAY) % DAY }
export const clock = (m: number) => { const t = ((m % DAY) + DAY) % DAY; return `${String(Math.floor(t / 60)).padStart(2, '0')}:${String(t % 60).padStart(2, '0')}` }
/** How far along the band a time is: it runs from noon to noon, so that a night lies in one piece. */
export const along = (m: number) => ((m - NOON + DAY) % DAY) / DAY
export const inNight = (m: number, from: number, to: number) => (from < to ? m >= from && m < to : m >= from || m < to)
/** The LEDs of the band: a quarter of an hour each, the day theme's colours by day and the night theme's by night. */
export function bandRow(from: number, to: number, day: Hex[], night: Hex[]): Hex[] {
  const long = ((to - from + DAY) % DAY) / STEP, run = (c: Hex[], n: number): string[] => (c.length > 1 ? Effects.gradient(c, Math.max(2, n), false) : Array(Math.max(2, n)).fill(c[0] ?? '2a2932'))
  const dark = run(night, long), light = run(day, N - long)
  return Array.from({ length: N }, (_, i) => {
    const m = (NOON + i * STEP) % DAY
    return inNight(m, from, to) ? dark[Math.floor(((m - from + DAY) % DAY) / STEP)] ?? dark[0] : light[Math.floor(((m - to + DAY) % DAY) / STEP)] ?? light[0]
  })
}

type Held = 'from' | 'to' | 'both'
/** A day from noon to noon, with the night in it to drag: an end of it, or all of it. */
export function NightBand({ from, to, now, day, night, off, onChange }: { from: string; to: string; now: number; day: Hex[]; night: Hex[]; off?: boolean; onChange: (o: { from?: string; to?: string }) => void }) {
  const band = useRef<HTMLDivElement>(null), [own, setOwn] = useState<{ a: number; b: number } | null>(null), grip = useRef({ what: null as Held | null, x: 0, a: 0, b: 0 })
  const a = own?.a ?? minutes(from), b = own?.b ?? minutes(to), row = useMemo(() => bandRow(a, b, day, night), [a, b, day.join(), night.join()])
  const light = useMemo(() => ({ colors: [], row }), [row]), long = (b - a + DAY) % DAY
  const down = (what: Held) => (e: PointerEvent) => {
    if (e.button) return
    e.stopPropagation(); band.current!.setPointerCapture(e.pointerId)
    grip.current = { what, x: e.clientX, a, b }; setOwn({ a, b })
  }
  const move = (e: PointerEvent) => {
    const g = grip.current
    if (!g.what) return
    const by = Math.round((((e.clientX - g.x) / band.current!.clientWidth) * DAY) / STEP) * STEP, m = (t: number) => (((Math.round(t / STEP) * STEP + by) % DAY) + DAY) % DAY
    const na = g.what === 'to' ? g.a : m(g.a), nb = g.what === 'from' ? g.b : m(g.b)
    if ((nb - na + DAY) % DAY >= STEP) setOwn({ a: na, b: nb })
  }
  const up = () => {
    if (!grip.current.what) return
    grip.current.what = null
    if (own && (own.a !== minutes(from) || own.b !== minutes(to))) onChange({ ...(own.a !== minutes(from) && { from: clock(own.a) }), ...(own.b !== minutes(to) && { to: clock(own.b) }) })
    setOwn(null)
  }
  const keys = (what: 'from' | 'to') => (e: KeyboardEvent) => {
    const d = { ArrowRight: 1, ArrowUp: 1, ArrowLeft: -1, ArrowDown: -1 }[e.key]
    if (!d) return
    e.preventDefault()
    const by = d * STEP * (e.shiftKey ? 4 : 1), t = (((Math.round((what === 'from' ? a : b) / STEP) * STEP + by) % DAY) + DAY) % DAY, l = what === 'from' ? (b - t + DAY) % DAY : (t - a + DAY) % DAY
    if (l >= STEP) onChange({ [what]: clock(t) })
  }
  const x = along(a), end = x + long / DAY, pieces = end > 1.0001 ? [[x, 1], [0, end - 1]] : [[x, end]], pc = (v: number) => `${v * 100}%`
  const knob = (what: 'from' | 'to', at: number, m: number, label: string) => (
    <span role="slider" tabIndex={0} aria-label={label} aria-valuemin={0} aria-valuemax={DAY - 1} aria-valuenow={m} aria-valuetext={Format.clock(clock(m))} className={cx('night-grip', what)} style={{ left: pc(at) }} onPointerDown={down(what)} onKeyDown={keys(what)}><b>{Format.clock(clock(m))}</b></span>)
  return (
    <div className={cx('night-band', off && 'off', own && 'held')}>
      <div className="night-track" ref={band} onPointerMove={move} onPointerUp={up} onPointerCancel={up}>
        <Strip lit light={light} n={N} />
        {pieces.map(([p, q], i) => <span key={i} className={cx('night-span', pieces.length > 1 && (i ? 'last' : 'first'))} style={{ left: pc(p), width: pc(q - p) }} onPointerDown={down('both')} />)}
        {knob('from', x, a, 'The night starts at')}{knob('to', end > 1.0001 ? end - 1 : end, b, 'The night ends at')}
        <i className="night-now" style={{ left: pc(along(now)) }} aria-hidden />
      </div>
      <div className="night-hours" aria-hidden>{[0, 6, 12, 18, 24].map((h) => <span key={h} style={{ left: pc(h / 24) }}>{Format.clock(clock(NOON + h * 60))}</span>)}</div>
    </div>
  )
}
