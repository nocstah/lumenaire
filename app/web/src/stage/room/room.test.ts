import { describe, expect, it } from 'vitest'
import { made } from '../../fake/engine'
import { Leds, WAVE } from '../leds'
import { ideaLook, lookOf, paletteLook, tryLook, type Look } from '../look'
import { planCase, type CasePlan } from '../plan'
import { REST, Rig } from './rig'
import { reach, ROWS } from './spill'

const settle = (r: Rig, s = 3) => { for (let i = 0; i < s * 60; i++) r.step(1 / 60, false) }
const opened = async () => { const { app } = await made(); app.editor.previewEnabled = false; await app.editor.edit('sakura'); return app }
const plan = async (): Promise<CasePlan> => { const app = await opened(); return planCase(app.roles, app.screensView)! }

describe('turning the case', () => {
  it('stops at its ends, comes back to them, and goes home', () => {
    const r = new Rig({ w: 700, h: 780 })
    r.turn(-9, 0)
    expect(r.yaw.to).toBeGreaterThan(0.95)
    r.release(); settle(r)
    expect(r.eye.yaw).toBeCloseTo(0.95, 2)
    expect(r.away).toBe(true)
    r.home(); settle(r)
    expect([r.away, Math.abs(r.eye.yaw - REST.yaw) < 0.01, Math.abs(r.eye.pitch - REST.pitch) < 0.01]).toEqual([false, true, true])
  })
  it('goes closer, but not through it, and never smaller than whole', () => {
    const r = new Rig({ w: 700, h: 780 })
    for (let i = 0; i < 30; i++) r.closer(1.3, { x: 100, y: 0 })
    expect(r.zoom.to).toBeCloseTo(3.2)
    for (let i = 0; i < 40; i++) r.closer(0.7, { x: 0, y: 0 })
    expect([r.zoom.to, r.x.to, r.y.to]).toEqual([1, 0, 0])
  })
  it('comes to rest, and is there at once where nothing should move', () => {
    const r = new Rig({ w: 700, h: 780 })
    r.lean(1, 1); settle(r)
    expect(r.step(1 / 60, false)).toBe(false)
    r.focus({ x: 200, y: 100, w: 120, h: 120 })
    expect(r.step(1 / 60, true)).toBe(false)
    expect([r.zoom.x, r.leanX.x]).toEqual([r.zoom.to, 0])
    r.focus(null)
  })
})

describe('the light of the case', () => {
  const look = (p: CasePlan, c: string): Look => Object.fromEntries(p.lines.map((l) => [l.role, { glows: [{ bar: 'all', type: 'still', colors: [c], period: 30, offset: 0 }] }]))
  const lit = (l: Leds) => l.now.reduce((n, a) => n + a.reduce((x, y) => x + y, 0), 0)
  it('comes in as a wave from where it was chosen', async () => {
    const p = await plan(), l = new Leds(p)
    l.set(look(p, 'ff0000'), 1, 0, 0); l.step(5)
    l.set(look(p, '0000ff'), 1, WAVE, 10, { x: p.w + 60, y: p.h / 2 }); l.step(10 + WAVE * 0.5)
    // The nearest and the farthest LED from where it came in: [how far, red, blue].
    const at = (far: boolean) => { let best = [far ? -1 : 1e9, 0, 0]; p.lines.forEach((q, i) => { for (let j = 0; j < q.n; j++) { const d = Math.hypot(q.at[j * 4] - p.w - 60, q.at[j * 4 + 1] - p.h / 2); if (far ? d > best[0] : d < best[0]) best = [d, l.now[i][j * 3], l.now[i][j * 3 + 2]] } }); return best }
    expect(at(false)[2]).toBeGreaterThan(at(false)[1])     // near where it came from: the new one
    expect(at(true)[1]).toBeGreaterThan(at(true)[2])       // far from it: still the old one
    l.step(13)
    expect([l.changing(13), at(true)[1]]).toEqual([false, 0])
  })
  it('is dark when it is off, and a ring passes through what is lit', async () => {
    const p = await plan(), l = new Leds(p)
    l.set(look(p, 'ffffff'), 1, 0, 0); l.step(5)
    expect(lit(l)).toBeGreaterThan(0)
    l.pulse(5); l.step(5.4)
    expect(Math.max(...l.crest.map((c) => Math.max(...c)))).toBeGreaterThan(1.5)
    l.set(look(p, 'ffffff'), 0, 0, 10); l.step(12)
    expect([lit(l), l.dark]).toEqual([0, true])
  })
  it('falls on the edge of the page, most where the lights are nearest', async () => {
    const p = await plan(), w = reach(p)
    p.lines.forEach((l, i) => { for (let j = 0; j < l.n; j += 7) {
      const r = Array.from(w[i].slice(j * ROWS, (j + 1) * ROWS)), top = r.indexOf(Math.max(...r)), y = p.h * (-0.14 + (1.32 * (top + 0.5)) / ROWS)
      expect(Math.abs(y - l.at[j * 4 + 1])).toBeLessThan((p.h * 1.32) / ROWS)
    } })
  })
})

describe('trying something on', () => {
  it('shows a variation as the engine wrote it, and leaves the draft alone', async () => {
    const app = await opened(), p = app.parts!, before = JSON.stringify(p.draft), was = lookOf(p), { palette, roles, scene } = JSON.parse(before)
    // The same lights with every colour turned round: what each of them shows is turned round too.
    const turn = (h: string) => h.slice(2) + h.slice(0, 2), all = JSON.parse(JSON.stringify({ palette: { ...palette, led_safe: false }, roles, scene }).replace(/"#?([0-9a-f]{6})"/gi, (_, h) => `"${turn(h.toLowerCase())}"`))
    const l = tryLook(p, { what: 'variation', name: 'x', title: 'X', lights: all }), own = Object.keys(was).filter((k) => roles?.[k] && was[k].glows[0].colors.length)
    expect(own.length).toBeGreaterThan(0)
    for (const k of own) expect(l[k].glows[0].colors).toEqual(was[k].glows[0].colors.map(turn))
    expect([JSON.stringify(p.draft), app.parts === p]).toEqual([before, true])
  })
  it('puts a movement on what follows it, and not on what has a light of its own', async () => {
    const app = await opened(), p = app.parts!, own = new Set<string>(p.scene?.own ?? []), was = lookOf(p), l = tryLook(p, { what: 'scene', name: 'rain', title: 'Rain', effect: { name: 'rain', defaults: { period: 20, floor: 0.2 } } })
    const moved = Object.keys(l).filter((k) => l[k].glows[0]?.effect === 'rain')
    expect(moved.some((k) => own.has(k))).toBe(false)
    for (const k of own) expect(l[k]).toEqual(was[k])
    expect(moved.length + own.size).toBeGreaterThan(0)
  })
  it('gives words a light of their own', async () => {
    const app = await opened(), c = { primary: 'ff4a00', secondary: 'c21400', accent: 'ff8a1f' }, l = ideaLook({ what: 'idea', name: 'Embers', title: 'Embers', palette: c, effect: { name: 'ember', period: 9 } }, app.roles)
    const fan = app.roles.find((r) => r.kind === 'fan')!, gpu = app.roles.find((r) => r.kind === 'gpu')
    expect(l[fan.role].glows[0]).toMatchObject({ type: 'effect', effect: 'ember', colors: Object.values(c) })
    if (gpu) expect(l[gpu.role]).toEqual(paletteLook(c, app.roles)[gpu.role])
  })
})
