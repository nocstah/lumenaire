import { Dialog } from '@base-ui/react/dialog'
import { CaretDown, Clock, MapPin, Moon, SunHorizon } from '@phosphor-icons/react'
import { useEffect, useRef, useState } from 'react'
import * as Format from '@js/Format.js'
import { app, useApp } from '../core/app'
import type { Time } from '../core/hours'
import { clock, follows, long, minutes, ruleOf, spelled, today, whereabouts, written, type Rule } from '../core/sun'
import { alike } from '../core/store'
import { Button, IconButton, Menu, Say, TimeField, type MenuItem } from '../ui/kit'

const OFFSETS = [-120, -60, -30, 0, 30, 60, 120, 180]
/** When a time begins or ends: at an hour of the clock, or by the sun. `value` is when that is today, `rule` what it goes by,
 *  and `after` the rule of its other end when this one has to come later. */
export function When({ label, of, value, rule, after, onChange, onPlace }: { label: string; of: string; value: string; rule?: string; after?: string; onChange: (v: string) => void; onPlace: () => void }) {
  const v = useApp((a) => ({ sun: a.times.sun, sunny: a.times.sunny }), alike), r = ruleOf(rule), first = ruleOf(after)
  // The control is another one now: the keyboard goes on from there.
  const box = useRef<HTMLSpanElement>(null), chose = useRef(false), choose = (to: string) => { chose.current = true; onChange(to) }
  useEffect(() => { if (!chose.current) return; chose.current = false; const t = setTimeout(() => box.current?.querySelector<HTMLElement>('button, input')?.focus({ preventScroll: true }), 40); return () => clearTimeout(t) }, [!r])
  const by = (what: Rule['what']): MenuItem[] => [...new Set([...OFFSETS, ...(r?.what === what ? [r.by] : [])])].sort((a, b) => a - b).map((m) => ({
    key: String(m), label: m ? `${long(Math.abs(m))} ${m > 0 ? 'after' : 'before'}` : `At ${what}`, end: Format.clock(today({ what, by: m }, v.sun)), on: r?.what === what && r.by === m, off: first?.what === what && m <= first.by, run: () => choose(written({ what, by: m })) }))
  const items = (): MenuItem[] => [
    ...(v.sun ? (['sunrise', 'sunset'] as const).map((what) => ({ key: what, label: what === 'sunrise' ? 'Sunrise' : 'Sunset', icon: what === 'sunrise' ? SunHorizon : Moon, end: v.sun?.[what] ? Format.clock(v.sun[what]) : '', more: () => by(what) }))
      : [{ key: 'where', label: 'Sunrise or sunset…', icon: MapPin, note: 'Say first where you are', run: onPlace }]),
    // From there it is a time like any other: the quarter of an hour nearest to it.
    ...(r ? [{ key: 'clock', label: 'At a time of the clock', icon: Clock, line: true, run: () => choose(clock(Math.round(minutes(value) / 15) * 15)) }] : [])]
  if (!r) return <span ref={box} className="when"><TimeField label={label} value={Format.clock(value)} onChange={onChange} />{v.sunny && <Menu items={items} align="start"><IconButton icon={SunHorizon} label={`${of} with the sun`} /></Menu>}</span>
  return (
    <span ref={box} className="when time"><span>{label}</span>
      <Menu items={items} align="start"><button type="button" className="select sun" aria-label={`${of}: ${spelled(r).toLowerCase()}, ${Format.clock(value)} today`}><SunHorizon size={17} weight="bold" aria-hidden /><span>{spelled(r)}</span><small>{Format.clock(value)}</small><CaretDown size={13} weight="bold" aria-hidden /></button></Menu>
    </span>
  )
}
/** Both ends of a time, and where the sun is looked up for when one of them goes by it. */
export function Ends({ t, onFrom, onTo }: { t: Time; onFrom: (v: string) => void; onTo: (v: string) => void }) {
  const sun = useApp((a) => a.times.sun, alike), [asks, setAsks] = useState(false), link = useRef<HTMLButtonElement>(null), where = sun && whereabouts(sun.place), ask = () => setAsks(true)
  return (
    <div className="ends">
      <div className="times"><When label="From" of="Begins" value={t.start} rule={t.start_sun} onChange={onFrom} onPlace={ask} /><When label="to" of="Ends" value={t.end} rule={t.end_sun} after={t.start_sun} onChange={onTo} onPlace={ask} /></div>
      {follows(t) && <p className="by-sun">{!where ? "Your time zone names no city, so these hours don't follow the sun yet."
        : sun.sunrise && sun.sunset ? `The sun rises at ${Format.clock(sun.sunrise)} and sets at ${Format.clock(sun.sunset)} today ${where}.`
          : `The sun doesn't rise or set today ${where}, so these are the hours of the day you chose them.`}{t.today === false && ' That leaves this one no hours today.'} <button ref={link} type="button" className="link" onClick={ask}>{where ? 'Change the place' : 'Say where you are'}</button></p>}
      <Dialog.Root open={asks} onOpenChange={setAsks}><Dialog.Portal><Dialog.Backdrop className="backdrop" /><Dialog.Popup className="dialog" finalFocus={link}><Place onDone={() => setAsks(false)} /></Dialog.Popup></Dialog.Portal></Dialog.Root>
    </div>
  )
}
function Place({ onDone }: { onDone: () => void }) {
  const from = useApp((a) => a.times.sun?.place, alike), own = from?.from === 'own', [text, setText] = useState(''), [error, setError] = useState(''), [busy, setBusy] = useState(false)
  const send = async (what: string) => { setBusy(true); const no = await app.times.place(what); setBusy(false); setError(no); if (!no) onDone() }
  return (
    <form onSubmit={(e) => { e.preventDefault(); if (text.trim() && !busy) void send(text) }}>
      <Dialog.Title>Where are you?</Dialog.Title>
      <Dialog.Description>The sun rises and sets by this. A city near you is close enough. It stays on this PC.</Dialog.Description>
      <label className="field"><input autoFocus value={text} placeholder={own && from.name ? from.name : 'Oslo, or 59.91, 10.75'} aria-label="City or coordinates" spellCheck={false} maxLength={60} onChange={(e) => { setText(e.target.value); setError('') }} /></label>
      <Say text={error} level="urgent" />
      <footer>
        {own && <Button type="button" kind="quiet" className="first" onClick={() => void send('auto')}>Find it by itself</Button>}
        <Button type="button" onClick={onDone}>Cancel</Button>
        <Button type="submit" kind="primary" disabled={!text.trim() || busy}>{busy ? 'Saving…' : 'Use it'}</Button>
      </footer>
    </form>
  )
}
