import * as Format from '@js/Format.js'
import type { Time } from './hours'

/** Today's sun where this PC is, as the engine has it (`status --json`, "sun"). There is none where nobody knows the place, and no hours on a day when it stays up or down. */
export interface Sun { place: { name: string; from: 'own' | 'omarchy' | 'zone' }; sunrise: string | null; sunset: string | null }
/** An end of a time that goes by the sun: so many minutes after it rises or sets, or before when it is less than none. */
export interface Rule { what: 'sunrise' | 'sunset'; by: number }

const DAY = 1440
/** The engine takes no more minutes than these, on either side. */
export const FAR = 720
const round = (m: number) => ((m % DAY) + DAY) % DAY
export const minutes = (t: string) => { const [h, m] = t.split(':').map(Number); return round((h || 0) * 60 + (m || 0)) }
export const clock = (m: number) => { const t = round(m); return `${String(Math.floor(t / 60)).padStart(2, '0')}:${String(t % 60).padStart(2, '0')}` }
export const lasts = (from: number, to: number) => round(to - from)

/** "sunset+30", as the engine writes it. */
export function ruleOf(t?: string | null): Rule | null {
  const m = /^(sunrise|sunset)([+-]\d{1,3})?$/.exec(t ?? '')
  return m && { what: m[1] as Rule['what'], by: Number(m[2] ?? 0) }
}
export const written = (r: Rule) => `${r.what}${r.by > 0 ? '+' : ''}${r.by || ''}`
/** When that is today, or nothing when the sun doesn't do it. */
export const today = (r: Rule, sun?: Sun | null) => { const at = sun?.[r.what]; return at ? clock(minutes(at) + r.by) : '' }
export const long = (m: number) => [Math.floor(m / 60) && `${Math.floor(m / 60)} h`, m % 60 && `${m % 60} min`].filter(Boolean).join(' ') || '0 min'
/** "At sunset", "30 min after sunrise". */
export const spelled = (r: Rule) => (r.by ? `${long(Math.abs(r.by))} ${r.by > 0 ? 'after' : 'before'} ${r.what}` : `At ${r.what}`)
/** What a time goes with, when one of its ends does. */
export function follows(t: Pick<Time, 'start_sun' | 'end_sun'>): string {
  const all = [...new Set([ruleOf(t.start_sun)?.what, ruleOf(t.end_sun)?.what].filter(Boolean))]
  return all.length > 1 ? 'the sun' : all.length ? `the ${all[0]}` : ''
}
/** Where the sun is looked up for, in the middle of a sentence. */
export const whereabouts = (p: Sun['place']) => `${p.name ? `in ${p.name}` : 'where you are'}${p.from === 'zone' ? ', the city of your time zone' : p.from === 'omarchy' ? ", as in Omarchy's weather" : ''}`

/** The hours after a new beginning, as the engine makes them too: it lasts as long as before, and by the same rule. A night
 *  keeps its end, and so does one that ends by the sun for itself. */
export function begun(t: Time, from: string): { from: string; to: string } {
  const now = ruleOf(from), was = ruleOf(t.start_sun), ends = ruleOf(t.end_sun)
  if (t.id === 'night' || t.today === false || (ends && ends.what !== was?.what)) return { from, to: t.end_sun ?? t.end }
  const more = lasts(minutes(t.start), minutes(t.end))
  if (!now) return { from, to: clock(minutes(from) + more) }
  const by = now.by + more
  return { from, to: written({ ...now, by: by > FAR ? by - DAY : by }) }
}
/** One end of a time with a new hour or rule in it. A rule on a day without that sun has the hour it had. */
export function ended(t: Time, end: 'start' | 'end', to: string, sun?: Sun | null): Time {
  const r = ruleOf(to)
  return { ...t, today: undefined, [end]: r ? today(r, sun) || t[end] : to, [`${end}_sun`]: r ? to : undefined }
}
/** "from 18:00 to 20:00", with what it goes with. */
export const fromTo = (t: Time) => `from ${Format.clock(t.start)} to ${Format.clock(t.end)}${follows(t) && ` with ${follows(t)}`}`
