import { ArrowDown, ArrowUp, Briefcase, Clock, CloudSun, FilmSlate, GameController, Moon, MoonStars, Sun, SunDim, SunHorizon, type Icon } from '@phosphor-icons/react'
import { useLayoutEffect, useMemo, useRef, useState, type KeyboardEvent, type PointerEvent } from 'react'
import * as Effects from '@js/Effects.js'
import * as Format from '@js/Format.js'
import { clock, FAR, lasts, minutes, spelled, written, type Rule } from '../core/sun'
import type { Hex } from '../core/types'
import { cx } from '../ui/kit'
import { Strip } from '../ui/Strip'

const DAY = 1440, STEP = 15, N = DAY / STEP
const round = (m: number) => ((m % DAY) + DAY) % DAY
export { clock, lasts, minutes }
/** How far along the band a time is, when the band begins at `start`. */
export const along = (m: number, start: number) => round(m - start) / DAY
export const within = (m: number, from: number, to: number) => (from < to ? m >= from && m < to : m >= from || m < to)

/** What a time of the day is drawn with: the engine keeps the name of it. */
export const ICONS: Record<string, { icon: Icon; name: string }> = {
  morning: { icon: SunHorizon, name: 'Sunrise' }, midday: { icon: Sun, name: 'Sun' }, afternoon: { icon: CloudSun, name: 'Sun and cloud' }, twilight: { icon: Moon, name: 'Moon' }, night: { icon: MoonStars, name: 'Moon and stars' },
  clock: { icon: Clock, name: 'Clock' }, game: { icon: GameController, name: 'Game' }, film: { icon: FilmSlate, name: 'Film' }, work: { icon: Briefcase, name: 'Work' },
}
export const iconOf = (name: string): Icon => (name === 'day' ? SunDim : (ICONS[name] ?? ICONS.clock).icon)

/** From when to when, in minutes, and the rule of an end that goes by the sun. */
export interface Span { id: string; from: number; to: number; fromSun?: Rule | null; toSun?: Rule | null }
/** As the engine has it: where two overlap the one that began last has the hour, and of two that began together the shorter one. */
export function whose(m: number, spans: Span[]): number {
  let at = -1, best = [DAY, DAY]
  spans.forEach((s, i) => {
    const ago = lasts(s.from, m), long = lasts(s.from, s.to)
    if (ago < long && (ago < best[0] || (ago === best[0] && long < best[1]))) { at = i; best = [ago, long] }
  })
  return at
}
/** Where each begins that another one runs into: `from` ends as `to` begins, there or because it is over before that one is. */
export function joints(spans: Span[]): { from: string; to: string }[] {
  return spans.flatMap((a) => {
    const next = spans.filter((b) => b.id !== a.id && b.from !== a.from && lasts(a.from, b.from) <= lasts(a.from, a.to)
      && (lasts(b.from, a.to) <= lasts(b.from, b.to) || (a.id === 'night' && b.id === 'morning'))).sort((x, y) => lasts(a.from, x.from) - lasts(a.from, y.from))[0]
    return next ? [{ from: a.id, to: next.id }] : []
  })
}
/** The same hours, with each that runs into another one ending there. */
export const cut = (spans: Span[]): Span[] => { const j = joints(spans); return spans.map((s) => { const to = j.find((x) => x.from === s.id)?.to; return to ? { ...s, to: spans.find((x) => x.id === to)!.from } : s }) }
/** Where the band begins: at noon, so that a night lies in one piece, or else at the hour nearest to it that goes
 *  through none of them. One that is off is left whole too, where that is possible. `was` is kept as long as it is one of
 *  those: the band stays where it is. */
export function start(spans: Span[], was = -1, faint: Span[] = []): number {
  const cuts = (m: number) => faint.some((s) => s.from !== m && within(m, s.from, s.to)), through = (m: number) => spans.some((s) => s.from !== m && within(m, s.from, s.to)), touches = (m: number) => spans.some((s) => s.from === m || s.to === m)
  if (was >= 0 && !through(was)) return was
  const cost = (h: number) => Math.abs(h - 12) + (h !== 12 && touches(h * 60) ? 1.5 : 0) + (cuts(h * 60) ? 24 : 0)
  return ([...Array(24).keys()].filter((h) => !through(h * 60)).sort((a, b) => cost(a) - cost(b))[0] ?? 12) * 60
}
/** The LEDs of the band: a quarter of an hour each, in the colours of the theme that is on then. */
export function bandRow(day: Hex[], over: (Span & { colours: Hex[] })[], begins: number): Hex[] {
  // Hours needn't be on a quarter: the LED that one ends in is its own too.
  const run = (c: Hex[], of: number): string[] => { const n = Math.max(2, Math.ceil(of)); return c.length > 1 ? Effects.gradient(c, n, false) : Array(n).fill(c[0] ?? '2a2932') }
  const has = Array.from({ length: N }, (_, i) => whose(round(begins + i * STEP), over))
  // The day goes on after what is in the middle of it: its colours run from where the last of the others ends.
  const first = has.findIndex((w, i) => w < 0 && has[(i + N - 1) % N] >= 0), rows = over.map((o) => run(o.colours, lasts(o.from, o.to) / STEP)), light = run(day, has.filter((w) => w < 0).length)
  let k = 0
  const row = Array<Hex>(N)
  for (let j = 0; j < N; j++) {
    const i = (Math.max(0, first) + j) % N, w = has[i]
    row[i] = w < 0 ? light[k++] ?? light[0] : rows[w][Math.floor(lasts(over[w].from, round(begins + i * STEP)) / STEP)] ?? rows[w][0]
  }
  return row
}

type Held = 'from' | 'to' | 'both'
/** The hours after `by` minutes at one end of a time, or at all of it. One that ran into it goes along with its beginning,
 *  and by the same rule. An end that goes by the sun still does: only how long before or after it is another.
 *  Nothing when one of them would last less than a quarter of an hour, or all day. */
export function moved(was: Span[], id: string, what: Held, by: number): Span[] | null {
  const s = was.find((x) => x.id === id)!, fits = (long: number) => long >= STEP && long <= DAY - STEP
  if (what !== 'both' && !fits(lasts(s.from, s.to) + (what === 'to' ? by : -by))) return null
  // The steps are those of the clock, or of the time from sunrise or sunset.
  const m = (t: number, r?: Rule | null) => { const on = Math.round((r ? r.by : t) / STEP) * STEP + by - (r ? r.by : t); return { at: round(t + on), sun: r && { ...r, by: r.by + on } } }
  const a = what === 'to' ? { at: s.from, sun: s.fromSun } : m(s.from, s.fromSun), b = what === 'from' ? { at: s.to, sun: s.toSun } : m(s.to, s.toSun)
  if ([a, b].some((x) => x.sun && Math.abs(x.sun.by) > FAR)) return null
  const next: Span = { ...s, from: a.at, fromSun: a.sun, to: b.at, toSun: b.sun }, tied = what === 'from' ? joints(was).filter((j) => j.to === id).map((j) => j.from) : []
  if (tied.some((t) => !fits(lasts(was.find((x) => x.id === t)!.from, s.from) + by))) return null
  return was.map((x) => (x.id === id ? next : tied.includes(x.id) ? { ...x, to: next.from, toSun: next.fromSun } : x))
}

export interface Stretch extends Span { name: string; icon: string; colours: Hex[]; on: boolean }
/** A whole day, with its times on it to drag: an end of one, or all of it. Where one runs into the next they share
 *  an end. One that is off is only an outline. A click on one opens it in the list, and so does one on the day beside
 *  them. The case wears the theme of the hour that the pointer is at. `sun`: when it rises and sets, if one of them goes by it. */
export function DayBand({ now, day, times, begins, sun, onChange, onOpen, onRest }: { now: number; day: Hex[]; times: Stretch[]; begins: number; sun?: { rise: number; set: number } | null; onRest: (id: string) => void; onChange: (o: { id: string; from: string; to: string }[]) => void; onOpen: (id: string) => void }) {
  const band = useRef<HTMLDivElement>(null), [own, setOwn] = useState<Span[] | null>(null), [held, setHeld] = useState<{ id: string; what: Held } | null>(null)
  const [wide, setWide] = useState(800)
  useLayoutEffect(() => { const o = new ResizeObserver(([e]) => setWide(e.contentRect.width)); o.observe(band.current!); return () => o.disconnect() }, [])
  const grip = useRef<{ id: string; what: Held; x: number; was: Span[] } | null>(null), dragged = useRef(false)
  const lit = times.filter((t) => t.on), is: Span[] = lit.map(({ id, from, to, fromSun, toSun }) => ({ id, from, to, fromSun, toSun })), at = own ?? is, seen = cut(at), ties = joints(at)
  const over = seen.map((s) => ({ ...s, colours: lit.find((t) => t.id === s.id)!.colours }))
  const key = JSON.stringify([day, over, begins]), light = useMemo(() => ({ colors: [], row: bandRow(day, over, begins) }), [key])

  const tell = (to: Span[]) => {
    const o = to.filter((b) => { const a = is.find((x) => x.id === b.id); return a && (a.from !== b.from || a.to !== b.to) })
    if (o.length) onChange(o.map((b) => ({ id: b.id, from: b.fromSun ? written(b.fromSun) : clock(b.from), to: b.toSun ? written(b.toSun) : clock(b.to) })))
  }
  const down = (id: string, what: Held) => (e: PointerEvent) => {
    if (e.button) return
    e.stopPropagation(); band.current!.setPointerCapture(e.pointerId)
    grip.current = { id, what, x: e.clientX, was: at }; dragged.current = false; setOwn(at); setHeld({ id, what })
  }
  const at_ = (e: PointerEvent) => { const b = band.current!.getBoundingClientRect(), i = whose(round(begins + ((e.clientX - b.left) / b.width) * DAY), at); return i < 0 ? 'day' : at[i].id }
  const rests = useRef(''), rest = (id: string) => { if (id !== rests.current) { rests.current = id; onRest(id) } }
  const move = (e: PointerEvent) => {
    const g = grip.current
    if (!g) { if (e.pointerType !== 'touch') rest(at_(e)); return }
    if (Math.abs(e.clientX - g.x) > 3) dragged.current = true
    const next = moved(g.was, g.id, g.what, Math.round((((e.clientX - g.x) / band.current!.clientWidth) * DAY) / STEP) * STEP)
    if (next) setOwn(next)
  }
  const up = () => {
    const g = grip.current
    if (!g) return
    grip.current = null
    if (own && dragged.current) tell(own)
    else if (g.what === 'both') onOpen(g.id)
    setOwn(null); setHeld(null)
  }
  const keys = (id: string, what: Held) => (e: KeyboardEvent) => {
    const d = { ArrowRight: 1, ArrowUp: 1, ArrowLeft: -1, ArrowDown: -1 }[e.key]
    if (!d) return
    e.preventDefault()
    const next = moved(at, id, what, d * STEP * (e.shiftKey ? 4 : 1))
    if (next) tell(next)
  }
  const pc = (v: number) => `${v * 100}%`, name = (id: string) => times.find((t) => t.id === id)!.name
  const knob = (s: Span, what: 'from' | 'to') => {
    // An end where the band begins is at the end of it. One that runs into the next one has its handle there.
    if (what === 'to' && ties.some((j) => j.from === s.id)) return null
    const m = s[what], rule = what === 'from' ? s.fromSun : s.toSun, x = along(m, begins), before = what === 'from' ? ties.filter((j) => j.to === s.id).map((j) => name(j.from)) : []
    const label = before.length ? `${Format.listWords(before)} ${before.length > 1 ? 'end' : 'ends'} and ${name(s.id)} starts at` : `${name(s.id)} ${what === 'from' ? 'starts' : 'ends'} at`
    // The one that is held tells its time. Of a whole one both ends do, each to its own side.
    const end = what === 'to' || (what === 'from' && ties.some((j) => j.to === s.id && j.from === held?.id)), its = held?.id === s.id || (end && what === 'from')
    const tells = its && (held!.what === 'both' ? `tells ${end ? 'to' : 'from'}` : held!.what === (end ? 'to' : 'from') && 'tells')
    return <span key={`${s.id}-${what}`} role="slider" tabIndex={0} aria-label={label} aria-valuemin={0} aria-valuemax={DAY - 1} aria-valuenow={m} aria-valuetext={`${Format.clock(clock(m))}${rule ? `, ${spelled(rule).toLowerCase()}` : ''}`} className={cx('day-grip', tells)} style={{ left: pc(what === 'to' ? x || 1 : x) }} onPointerDown={down(s.id, what)} onKeyDown={keys(s.id, what)}><b>{Format.clock(clock(m))}{rule && <small>{spelled(rule)}</small>}</b></span>
  }
  const stretch = (s: Span, on: boolean) => {
    const I = iconOf(times.find((t) => t.id === s.id)!.icon), x = along(s.from, begins), end = x + lasts(s.from, s.to) / DAY, pieces = end > 1.0001 ? [[x, 1], [0, end - 1]] : [[x, end]], main = pieces[0][1] - pieces[0][0] >= (pieces[1]?.[1] ?? 0) ? 0 : 1
    return pieces.map(([p, q], i) => (
      <span key={`${s.id}-${i}`} className={cx('day-span', !on && 'off', pieces.length > 1 && (i ? 'last' : 'first'))} style={{ left: pc(p), width: pc(q - p) }} onPointerDown={on ? down(s.id, 'both') : undefined} onClick={on ? undefined : () => onOpen(s.id)}>
        {i === main && (q - p) * wide > 36 && <i className="day-mark" aria-hidden><I size={16} weight="fill" />{(q - p) * wide > 52 + 7.4 * name(s.id).length && <b>{name(s.id)}</b>}</i>}
      </span>))
  }
  // The shorter ones lie on top, so that each can be reached.
  const long = (a: Span, b: Span) => lasts(b.from, b.to) - lasts(a.from, a.to)
  return (
    <div className={cx('day-band', own && 'held', sun && 'sunny')}>
      {sun && <div className="day-sun" aria-hidden>{([['Sunrise', sun.rise, ArrowUp], ['Sunset', sun.set, ArrowDown]] as const).map(([word, m, I]) => <span key={word} style={{ left: pc(along(m, begins)) }}><Sun size={13} weight="fill" /><I size={10} weight="bold" /></span>)}</div>}
      <div className="day-track" ref={band} onPointerMove={move} onPointerUp={up} onPointerCancel={up} onPointerLeave={() => { if (!grip.current) rest('') }} onClick={(e) => { if (e.target instanceof HTMLElement && e.target.closest('.strip')) onOpen('day') }}>
        <Strip lit light={light} n={N} />
        <i className="day-now" style={{ left: pc(along(now, begins)) }} aria-hidden />
        {times.filter((t) => !t.on).sort(long).map((t) => stretch(t, false))}
        {[...seen].sort(long).map((s) => stretch(s, true))}
        {[...seen].sort((a, b) => along(a.from, begins) - along(b.from, begins)).map((s) => [knob(s, 'from'), knob(s, 'to')])}
      </div>
      <div className="day-hours" aria-hidden>{[0, 6, 12, 18, 24].map((h) => <span key={h} style={{ left: pc(h / 24) }}>{Format.clock(clock(begins + h * 60))}</span>)}</div>
    </div>
  )
}
