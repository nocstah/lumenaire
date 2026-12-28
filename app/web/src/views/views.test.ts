import { describe, expect, it } from 'vitest'
import { made, until, wait } from '../fake/engine'
import { hueAt, place } from '../ui/Wheel'
import { blocks } from '../ui/Strip'
import { finds, rank } from './Finder'
import { along, bandRow, clock, inNight, minutes } from './NightBand'

describe('the colour wheel', () => {
  it('finds the hue and strength of every place, and back', () => {
    for (let h = 0; h < 360; h += 17) for (const s of [0.1, 0.5, 1]) { const p = place(h, s), c = hueAt(p.x, p.y); expect([c.h, c.s].map((v) => Math.round(v * 1e6) / 1e6)).toEqual([h, s]) }
  })
  it('has red at the top, goes with the clock, and holds what is past the edge', () => {
    expect([place(0, 1).y < -0.99, place(90, 1).x > 0.99, hueAt(3, 0)]).toEqual([true, true, { h: 90, s: 1 }])
  })
})

describe('the night on a band from noon to noon', () => {
  it('reads and writes the time', () => {
    expect([minutes('21:30'), minutes('00:00'), clock(1290), clock(-15), clock(1455)]).toEqual([1290, 0, '21:30', '23:45', '00:15'])
  })
  it('starts and ends at noon', () => { expect([along(720), along(0), along(1080), along(705)]).toEqual([0, 0.5, 0.25, 1425 / 1440]) })
  it('knows a night that goes past midnight, and one that does not', () => {
    expect([inNight(0, 1290, 420), inNight(720, 1290, 420), inNight(420, 1290, 420), inNight(100, 60, 300), inNight(400, 60, 300)]).toEqual([true, false, false, true, false])
  })
  it('gives each quarter of an hour its theme', () => {
    const row = bandRow(minutes('21:00'), minutes('07:00'), ['ff0000'], ['0000ff'])
    expect([row.length, row.filter((c) => c === '0000ff').length, row[35], row[36], row[75], row[76]]).toEqual([96, 40, 'ff0000', '0000ff', '0000ff', 'ff0000'])
    expect(bandRow(600, 840, [], []).every(Boolean)).toBe(true)
  })
})

it('spreads a few colours over a strip', () => { expect(blocks(['a', 'b', 'c'], 6)).toEqual(['a', 'a', 'b', 'b', 'c', 'c']) })

describe('finding by name', () => {
  it('has every theme, and what can be done now', async () => {
    const { app } = await made(), all = finds(app)
    expect(all.filter((f) => f.theme).length).toBe(app.engine.themes.length)
    expect(all.map((f) => f.key)).toEqual(expect.arrayContaining(['new', 'edit', 'ask', 'automatic']))
    expect(all.some((f) => f.key === 'themes')).toBe(false)     // that is where we are
  })
  it('puts what starts with the words first, and takes a few letters for a name', () => {
    const f = (label: string, words = '') => ({ key: label, label, hint: '', words, run: () => {} }), list = [f('Gilded Noir'), f('Neon Noir'), f('Noir'), f('Turn the lights off', 'dark')]
    expect(rank(list, 'noir').map((x) => x.label)).toEqual(['Noir', 'Gilded Noir', 'Neon Noir'])
    expect(rank(list, 'dark').map((x) => x.label)).toEqual(['Turn the lights off'])
    expect(rank(list, 'gdn').map((x) => x.label)).toEqual(['Gilded Noir'])
    expect(rank(list, 'zz')).toEqual([])
  })
  it('puts back the theme that was looked at, unless one was chosen', async () => {
    const { app } = await made(), [a, b] = app.engine.themes.map((t) => t.name)
    app.ui.look(a); app.ui.find(); app.ui.look(b); app.ui.endFind(false)
    expect([app.ui.finding, app.ui.selected]).toEqual([false, a])
    app.ui.find(); app.ui.look(b); app.ui.endFind(true)
    expect(app.ui.selected).toBe(b)
  })
})

describe('resting on a choice', () => {
  const t = { what: 'variation' as const, name: 'split', title: 'Split', lights: { palette: {} } }
  it('shows it after a moment, and takes it off when the pointer goes', async () => {
    const { app } = await made()
    app.editor.previewEnabled = false; app.ui.edit('sakura'); await until(() => app.editor.state === 'idle')
    app.ui.tryOn(t); expect(app.ui.trying).toBe(null)
    await wait(180); expect(app.ui.trying).toEqual(t)
    app.ui.tryOn(null); await wait(140); expect(app.ui.trying).toBe(null)
  })
  it('passing over it shows nothing, and what was chosen stays until the theme has it', async () => {
    const { app } = await made()
    app.editor.previewEnabled = false; app.ui.edit('sakura'); await until(() => app.editor.state === 'idle')
    app.ui.tryOn(t); app.ui.tryOn(null); await wait(180); expect(app.ui.trying).toBe(null)
    app.ui.keepTrying(t); app.ui.tryOn(null); await wait(140); expect(app.ui.trying?.kept).toBe(true)
    app.ui.tried(); expect(app.ui.trying).toBe(null)
  })
  it('is over with the page it was on', async () => {
    const { app } = await made()
    app.editor.previewEnabled = false; app.ui.edit('sakura'); await until(() => app.editor.state === 'idle')
    app.ui.tryOn(t); app.ui.leaveEditor(); await wait(180); expect([app.ui.page, app.ui.trying]).toEqual(['themes', null])
  })
})
