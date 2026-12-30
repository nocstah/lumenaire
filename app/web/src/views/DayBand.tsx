import { MoonStars, SunHorizon } from '@phosphor-icons/react'
import { useMemo, useRef, useState, type KeyboardEvent, type PointerEvent } from 'react'
import * as Effects from '@js/Effects.js'
import * as Format from '@js/Format.js'
import type { Which } from '../core/hours'
import type { Hex } from '../core/types'
import { cx } from '../ui/kit'
import { Strip } from '../ui/Strip'

const DAY = 1440, NOON = 720, STEP = 15, N = DAY / STEP
const round = (m: number) => ((m % DAY) + DAY) % DAY
export const minutes = (t: string) => { const [h, m] = t.split(':').map(Number); return round((h || 0) * 60 + (m || 0)) }
export const clock = (m: number) => { const t = round(m); return `${String(Math.floor(t / 60)).padStart(2, '0')}:${String(t % 60).padStart(2, '0')}` }
/** How far along the band a time is: it runs from noon to noon, so that a night lies in one piece. */
export const along = (m: number) => round(m - NOON) / DAY
export const within = (m: number, from: number, to: number) => (from < to ? m >= from && m < to : m >= from || m < to)
export const lasts = (from: number, to: number) => round(to - from)
/** A morning may last half a day: the engine takes no longer one. */
export const MOST: Record<Which, number> = { night: DAY - STEP, morning: 720 }

/** From when to when, in minutes. */
export interface Span { from: number; to: number }
/** The night where the morning has not begun yet: a morning that begins before it is over ends it. */
export const cut = (night: Span, morning: Span | null): Span => (morning && within(morning.from, night.from, night.to) ? { from: night.from, to: morning.from } : night)
/** The LEDs of the band: a quarter of an hour each, in the colours of the theme that is on then.
 *  `over`: the hours that aren't the day's; the first one there has them. */
export function bandRow(day: Hex[], over: (Span & { colours: Hex[] })[]): Hex[] {
  const run = (c: Hex[], n: number): string[] => (c.length > 1 ? Effects.gradient(c, Math.max(2, n), false) : Array(Math.max(2, n)).fill(c[0] ?? '2a2932'))
  const whose = Array.from({ length: N }, (_, i) => over.findIndex((o) => within(round(NOON + i * STEP), o.from, o.to)))
  // The day goes on after a night in the middle of it: its colours run from where the last of the others ends.
  const start = whose.findIndex((w, i) => w < 0 && whose[(i + N - 1) % N] >= 0), rows = [run(day, whose.filter((w) => w < 0).length), ...over.map((o) => run(o.colours, lasts(o.from, o.to) / STEP))]
  let light = 0
  const row = Array<Hex>(N)
  for (let k = 0; k < N; k++) {
    const i = (Math.max(0, start) + k) % N, w = whose[i]
    row[i] = w < 0 ? rows[0][light++] ?? rows[0][0] : rows[w + 1][Math.floor(lasts(over[w].from, round(NOON + i * STEP)) / STEP)] ?? rows[w + 1][0]
  }
  return row
}

type Held = 'from' | 'to' | 'both'
type Spans = Record<Which, Span | null>
export type Moved = Partial<Record<Which, { from?: string; to?: string }>>
export interface Stretch extends Span { colours: Hex[]; on: boolean }
const ICON = { night: MoonStars, morning: SunHorizon }, KINDS: Which[] = ['night', 'morning']

/** A day from noon to noon, with the night and the morning in it to drag: an end of one, or all of it. Where the
 *  night runs into the morning they share one end. */
export function DayBand({ now, day, night, morning, onChange }: { now: number; day: Hex[]; night: Stretch | null; morning: Stretch | null; onChange: (o: Moved) => void }) {
  const band = useRef<HTMLDivElement>(null), [own, setOwn] = useState<Spans | null>(null)
  const grip = useRef<{ who: Which; what: Held; x: number; was: Spans; joined: boolean } | null>(null)
  const is: Spans = { night: night && { from: night.from, to: night.to }, morning: morning && { from: morning.from, to: morning.to } }, at = own ?? is
  const joins = ({ night: n, morning: m }: Spans) => !!n && !!m && m.from !== n.from && (m.from === n.to || (!!night?.on && !!morning?.on && within(m.from, n.from, n.to)))
  const joined = joins(at), shown: Spans = { night: at.night && joined ? { from: at.night.from, to: at.morning!.from } : at.night, morning: at.morning }
  const over = [morning?.on && at.morning && { ...at.morning, colours: morning.colours }, night?.on && at.night && { ...cut(at.night, morning?.on ? at.morning : null), colours: night.colours }].filter((o) => !!o)
  const key = JSON.stringify([day, over]), light = useMemo(() => ({ colors: [], row: bandRow(day, over) }), [key])

  /** The hours after `by` minutes at one end or at all of it; nothing when they would be too short or too long. */
  const moved = (was: Spans, who: Which, what: Held, by: number, tied: boolean): Spans | null => {
    const s = was[who]!, m = (t: number) => round(Math.round(t / STEP) * STEP + by)
    const next: Spans = { ...was, [who]: { from: what === 'to' ? s.from : m(s.from), to: what === 'from' ? s.to : m(s.to) } }
    if (tied && who === 'morning' && what === 'from') next.night = { ...was.night!, to: next.morning!.from }
    return KINDS.every((k) => { const n = next[k], long = n ? lasts(n.from, n.to) : STEP; return long >= STEP && long <= MOST[k] }) ? next : null
  }
  const tell = (to: Spans) => {
    const o: Moved = {}
    for (const k of KINDS) {
      const a = is[k], b = to[k]
      if (!a || !b || (a.from === b.from && a.to === b.to)) continue
      // A morning is told whole: by itself, a later start takes its end along.
      o[k] = k === 'morning' ? { from: clock(b.from), to: clock(b.to) } : { ...(a.from !== b.from && { from: clock(b.from) }), ...(a.to !== b.to && { to: clock(b.to) }) }
    }
    if (Object.keys(o).length) onChange(o)
  }
  const down = (who: Which, what: Held) => (e: PointerEvent) => {
    if (e.button) return
    e.stopPropagation(); band.current!.setPointerCapture(e.pointerId)
    grip.current = { who, what, x: e.clientX, was: at, joined }; setOwn(at)
  }
  const move = (e: PointerEvent) => {
    const g = grip.current
    if (!g) return
    const next = moved(g.was, g.who, g.what, Math.round((((e.clientX - g.x) / band.current!.clientWidth) * DAY) / STEP) * STEP, g.joined)
    if (next) setOwn(next)
  }
  const up = () => {
    if (!grip.current) return
    grip.current = null
    if (own) tell(own)
    setOwn(null)
  }
  const keys = (who: Which, what: Held) => (e: KeyboardEvent) => {
    const d = { ArrowRight: 1, ArrowUp: 1, ArrowLeft: -1, ArrowDown: -1 }[e.key]
    if (!d) return
    e.preventDefault()
    const next = moved(at, who, what, d * STEP * (e.shiftKey ? 4 : 1), joined)
    if (next) tell(next)
  }
  const pc = (v: number) => `${v * 100}%`
  const knob = (who: Which, what: 'from' | 'to', label: string) => {
    const m = shown[who]![what], lit = who === 'night' || (joined && what === 'from' && night!.on) ? night!.on : morning!.on
    // An end at noon is at the end of the band, not at its beginning.
    return <span key={`${who}-${what}`} role="slider" tabIndex={0} aria-label={label} aria-valuemin={0} aria-valuemax={DAY - 1} aria-valuenow={m} aria-valuetext={Format.clock(clock(m))} className={cx('day-grip', !lit && 'off')} style={{ left: pc(what === 'to' ? along(m) || 1 : along(m)) }} onPointerDown={down(who, what)} onKeyDown={keys(who, what)}><b>{Format.clock(clock(m))}</b></span>
  }
  const stretch = (who: Which) => {
    const s = shown[who], on = (who === 'night' ? night : morning)?.on, I = ICON[who]
    if (!s) return null
    const x = along(s.from), long = lasts(s.from, s.to) / DAY, end = x + long, pieces = end > 1.0001 ? [[x, 1], [0, end - 1]] : [[x, end]], wide = pieces[0][1] - pieces[0][0] >= (pieces[1]?.[1] ?? 0) ? 0 : 1
    return pieces.map(([p, q], i) => (
      <span key={`${who}-${i}`} className={cx('day-span', !on && 'off', pieces.length > 1 && (i ? 'last' : 'first'))} style={{ left: pc(p), width: pc(q - p) }} onPointerDown={down(who, 'both')}>
        {i === wide && q - p > 0.045 && <i className="day-mark" aria-hidden><I size={16} weight="fill" /></i>}
      </span>))
  }
  return (
    <div className={cx('day-band', own && 'held')}>
      <div className="day-track" ref={band} onPointerMove={move} onPointerUp={up} onPointerCancel={up}>
        <Strip lit light={light} n={N} />
        {stretch('night')}{stretch('morning')}
        {at.night && knob('night', 'from', 'The night starts at')}{at.night && !joined && knob('night', 'to', 'The night ends at')}
        {at.morning && knob('morning', 'from', joined ? 'The night ends and the morning starts at' : 'The morning starts at')}{at.morning && knob('morning', 'to', 'The morning ends at')}
        <i className="day-now" style={{ left: pc(along(now)) }} aria-hidden />
      </div>
      <div className="day-hours" aria-hidden>{[0, 6, 12, 18, 24].map((h) => <span key={h} style={{ left: pc(h / 24) }}>{Format.clock(clock(NOON + h * 60))}</span>)}</div>
    </div>
  )
}
