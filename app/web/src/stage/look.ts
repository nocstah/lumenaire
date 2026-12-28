import type { Parts } from '../core/parts'
import type { Trying } from '../core/ui'
import type { Hex, Json, Role, Slot, Theme } from '../core/types'
import type { Bar } from './plan'

/** What one light shows, ready to be drawn. */
export interface Glow {
  bar: Bar
  type: 'still' | 'fans' | 'gradient' | 'effect' | 'strands' | 'mode'
  colors: Hex[]
  effect?: string; mode?: string; period: number; floor?: number; spread?: number; reverse?: boolean; blend?: string; offset: number
  speed?: number
  strands?: { colors: Hex[]; mode: string; speed: number; reverse: boolean }[]
}
export type Look = Record<string, { glows: Glow[]; perStick?: boolean }>

const turned = (d: Json) => d === 'CounterClockwise' || d === 'Up' || d === 'Left'
function glow(s: Slot): Glow {
  const v = (k: string) => s.settings?.[k]?.value
  const g: Glow = { bar: s.slot === 'inner' || s.slot === 'outer' ? s.slot : 'all', type: 'still', colors: s.colours?.value ?? [], period: Number(v('period')) || 30, offset: Number(s.offset) || 0 }
  if (s.kind === 'effect') return { ...g, type: 'effect', effect: s.name ?? '', floor: v('floor'), spread: v('spread'), reverse: v('reverse') === true, blend: v('blend') }
  if (s.kind === 'gradient') return { ...g, type: 'gradient', reverse: v('reverse') === true, blend: v('blend') }
  if (s.kind === 'mode') return { ...g, type: 'mode', mode: s.name ?? '', speed: Number(v('speed') ?? 2), reverse: turned(v('direction')) }
  if (s.kind === 'strands') return { ...g, type: 'strands', strands: (s.strands ?? []).map((t) => ({ colors: t.colors ?? [], mode: t.mode ?? 'Static', speed: Number(t.speed ?? 2), reverse: turned(t.direction) })) }
  return s.kind === 'list' ? { ...g, type: 'fans' } : g
}
export function lookOf(p: Parts): Look {
  const out: Look = {}
  for (const u of p.units) {
    if (u.isGroup) continue
    const slots = u.form === 'readonly' ? [] : p.slots(u)
    out[u.id] = { glows: slots.length ? slots.map(glow) : p.colours(u).slice(0, 1).map((c) => ({ bar: 'all', type: 'still', colors: [c], period: 30, offset: 0 })),
      ...(slots.some((s) => s.settings?.span?.value === 'stick') ? { perStick: true } : {}) }
  }
  return out
}
/** Colours and a movement that are no theme yet. */
export function ideaLook(t: Trying, roles: Role[]): Look {
  const c = t.palette!, out = paletteLook(c, roles), on = roles.filter((r) => WHOLE.has(r.kind)), d = t.effect ?? {}
  if (d.name) on.forEach((r, i) => { out[r.role] = { glows: [{ bar: 'all', type: 'effect', effect: d.name, colors: [c.primary, c.secondary, c.accent], period: d.period ?? 12, floor: d.floor, spread: d.spread, offset: i / on.length }] } })
  return out
}
/** The open theme as it would be with what the pointer rests on. */
export function tryLook(p: Parts, t: Trying): Look {
  if (t.lights) return lookOf(p.wearing(t.lights))
  const out = { ...lookOf(p) }, own = new Set<string>(p.scene?.own ?? []), on = p.units.filter((u) => !u.isGroup && u.light && WHOLE.has(u.kind) && !own.has(u.id))
  const plain = t.effect ? {} : paletteLook(p.drawn(), p.view.roles)
  on.forEach((u, i) => {
    if (!t.effect) { out[u.id] = plain[u.id]; return }
    const d = t.effect.defaults ?? {}, at = p.scene?.effect ? out[u.id]?.glows[0]?.offset : undefined
    out[u.id] = { glows: [{ bar: 'all', type: 'effect', effect: t.effect.name, colors: p.moving(), period: Number(d.period) || 30, floor: d.floor, spread: d.spread, reverse: d.reverse === true, blend: d.blend, offset: at ?? i / on.length }] }
  })
  return out
}
const WHOLE = new Set(['fan', 'strimer', 'ring', 'ram'])
const norm = (l: Json): Hex[] => (Array.isArray(l) ? l : [l]).filter((c) => typeof c === 'string').map((c: string) => c.replace('#', '').toLowerCase())
const still = (colors: Hex[], bar: Bar = 'all'): Glow => ({ bar, type: 'still', colors, period: 30, offset: 0 })

/** Before a theme has been read, and for one from before parts could differ: the few colours the list of themes has. */
export function roughLook(t: Pick<Theme, 'colors' | 'moving' | 'swatch'> | null, roles: Role[]): Look {
  const c = t?.colors ?? {}, out: Look = {}, sw = norm(t?.swatch ?? [])
  const or = (v: Json, i: number) => { const n = norm(v ?? []); return n.length ? n : sw.length ? [sw[i % sw.length]] : [] }
  roles.forEach((r, i) => {
    let g: Glow[]
    if (r.kind === 'fan') g = [still(or(c.fans_top, 0).slice(0, 1), 'inner'), still(or(c.fans_bottom, 1).slice(0, 1), 'outer')]
    else if (r.kind === 'strimer') g = [{ ...still(or(c.strimers?.colors, 0)), type: 'mode', mode: c.strimers?.mode ?? 'Static', speed: Number(c.strimers?.speed ?? 2), reverse: turned(c.strimers?.direction) }]
    else { const list = or(r.kind === 'ring' ? c.rings : r.kind === 'gpu' ? c.gpu : r.kind === 'ram' ? c.ram : c.board, 0); g = [{ ...still(list), type: list.length > 1 ? 'gradient' : 'still' }] }
    if (t?.moving) g = g.map((x) => ({ ...x, type: 'effect', effect: t.moving!, colors: sw.slice(0, 4).length > 1 ? sw.slice(0, 4) : [...x.colors, ...x.colors], offset: i / roles.length }))
    out[r.role] = { glows: g }
  })
  return out
}
/** The colours of a palette on every part, for a theme that is only being chosen. */
export function paletteLook(p: Record<string, Hex>, roles: Role[]): Look {
  return roughLook({ colors: { fans_top: [p.primary], fans_bottom: [p.secondary], rings: [p.accent], board: [p.accent], gpu: [p.primary, p.secondary], ram: [p.primary, p.accent, p.secondary],
    strimers: { mode: 'Drizzling', colors: [p.primary, p.secondary, p.accent, p.primary, p.secondary, p.accent] } } }, roles)
}
export const moves = (l: Look) => Object.values(l).some((r) => r.glows.some((g) => g.type === 'effect' || ((g.type === 'mode' || g.type === 'strands') && !STILL.has(g.mode ?? ''))))
export const STILL = new Set(['Static', 'Direct', 'Off'])
