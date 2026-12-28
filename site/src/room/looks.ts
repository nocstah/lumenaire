import type { Look } from '@stage/look'
import data from '../data/looks.json'
import { hillside, type Art } from './art'
import type { View } from './window'

export interface Own { id: string; name: string; leds: string[]; look: Look }
export interface Desk { bg: string; up: string; line: string; ink: string; dim: string; accent: string; red: string; green: string; yellow: string; blue: string; magenta: string; cyan: string }
export interface Omarchy extends Own { light: boolean; desk: Desk }

export const OWN = data.own as unknown as Own[]
export const OMARCHY = data.omarchy as unknown as Omarchy[]
export const ROLES = data.roles
export const SCREENS = data.screens
export const own = (id: string) => OWN.find((o) => o.id === id)!

/** What the screens play with each theme: a painting it was made with, or a scene in its own colours. */
const ART: Record<string, Omit<Art, 'colours' | 'id'> & { colours?: string[] }> = {
  'sakura-moonrise': { kind: 'painting', bg: '1a1020', falls: 'petals' }, 'red-cathedral': { kind: 'painting', bg: '14060a', falls: 'ash' }, 'tiger-river': { kind: 'painting', bg: '0c1416', falls: 'petals' },
  aurora: { kind: 'curtains', bg: '04101a' }, ember: { kind: 'embers', bg: '120604' }, glacier: { kind: 'ridges', bg: '06142a' },
  'rainy-night': { kind: 'rain', bg: '0a0a1e' }, 'banked-fire': { kind: 'embers', bg: '120604' }, 'quiet-water': { kind: 'swell', bg: '04141e' }, 'deep-night': { kind: 'ridges', bg: '060a26', colours: ['3a4a9c', '23308a', '8ea0ff'] },
}
const SHORT: Record<string, string> = { 'sakura-moonrise': 'sakura', 'red-cathedral': 'cathedral', 'tiger-river': 'tiger' }
export const artOf = (id: string): Art => ({ colours: own(id).leds, ...ART[id], id: SHORT[id] ?? id })
/** What is outside the window with each: paintings of Kaze's, which are live wallpapers themselves. */
const VIEW: Record<string, Omit<View, 'id' | 'src'> & { of: string }> = {
  'sakura-moonrise': { of: 'moonrise', at: [.61, .56], large: 1.2, gain: .62, falls: 'petals', flecks: 'd98aa8', pump: [.443, .139, .364, .302] }, 'red-cathedral': { of: 'cathedral', at: [.64, .5], gain: .42, falls: 'embers', flecks: 'ff6a3c', pump: [.469, .406, .377, .316] }, 'tiger-river': { of: 'river', at: [.68, .5], gain: .20, falls: 'petals', flecks: '9c4a5a', pump: [.156, .396, .377, .316] },
  aurora: { of: 'fjord', at: [.82, .5], gain: .85, falls: 'snow', flecks: '56707c' }, ember: { of: 'lake', at: [.64, .5], gain: .42 }, glacier: { of: 'peaks', at: [.64, .5], gain: .42, falls: 'snow', flecks: '6a7fa6' },
  'rainy-night': { of: 'alley', at: [.47, .5], gain: .95, falls: 'rain' }, 'banked-fire': { of: 'volcano', gain: 1.7, at: [.66, .5], falls: 'embers', flecks: 'ff7a2c' }, 'quiet-water': { of: 'bay', at: [.55, .5], gain: 1.25 }, 'deep-night': { of: 'milkyway', at: [.68, .5], gain: .85 },
}
export const viewOf = (id: string): View | undefined => { const v = VIEW[id]; return v && { ...v, id: v.of, src: `/views/${v.of}.webp` } }
/** For one of Omarchy's themes: its hills again, wide, and by night. */
const hillsOf = new Map<string, View>()
export const viewOfDesk = (o: Omarchy): View => { let v = hillsOf.get(o.id); if (!v) hillsOf.set(o.id, (v = { id: `desk ${o.id}`, src: () => hillside(artOfDesk(o), 1280, 720), at: [.68, .5], gain: o.light ? .20 : .5 })); return v }

/** For one of Omarchy's themes: hills in the colours of the desktop, since its own wallpapers are not ours to show. */
export const artOfDesk = (o: Omarchy): Art => ({ kind: 'ridges', id: o.id, bg: o.desk.bg, colours: [o.desk.accent, o.desk.magenta, o.desk.blue] })

const cache = new Map<string, Look>()
/** A look with its light moved by one of the effects, on the parts a moving light runs through. */
export function moving(id: string, colours: string[], effect: { name: string; period: number; floor?: number; spread?: number }): Look {
  const key = `${id} ${effect.name}`, was = cache.get(key)
  if (was) return was
  const base = own(id).look, on = ROLES.filter((r) => ['fan', 'strimer', 'ring', 'ram'].includes(r.kind)), out: Look = { ...base }
  on.forEach((r, i) => { out[r.role] = { glows: [{ bar: 'all', type: 'effect', effect: effect.name, colors: colours, period: effect.period, floor: effect.floor, spread: effect.spread, offset: i / on.length }] } })
  cache.set(key, out)
  return out
}
