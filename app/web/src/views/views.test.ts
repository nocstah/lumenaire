import { describe, expect, it } from 'vitest'
import { made, until, wait } from '../fake/engine'
import { hueAt, place } from '../ui/Wheel'
import { blocks } from '../ui/Strip'
import { finds, rank } from './Finder'
import { along, bandRow, clock, cut, joints, minutes, moved, start, whose, within, type Span } from './DayBand'

describe('the colour wheel', () => {
  it('finds the hue and strength of every place, and back', () => {
    for (let h = 0; h < 360; h += 17) for (const s of [0.1, 0.5, 1]) { const p = place(h, s), c = hueAt(p.x, p.y); expect([c.h, c.s].map((v) => Math.round(v * 1e6) / 1e6)).toEqual([h, s]) }
  })
  it('has red at the top, goes with the clock, and holds what is past the edge', () => {
    expect([place(0, 1).y < -0.99, place(90, 1).x > 0.99, hueAt(3, 0)]).toEqual([true, true, { h: 90, s: 1 }])
  })
})

describe('the day on a band', () => {
  const at = (row: string[], t: string, begins = 720) => row[((minutes(t) - begins + 1440) % 1440) / 15]?.replace('#', '')
  const span = (id: string, from: string, to: string): Span => ({ id, from: minutes(from), to: minutes(to) }), said = (s: Span[] | null) => s?.map((x) => `${x.id} ${clock(x.from)}-${clock(x.to)}`)
  const night = span('night', '23:00', '07:00'), morning = span('morning', '07:00', '09:00')
  it('reads and writes the time', () => {
    expect([minutes('21:30'), minutes('00:00'), clock(1290), clock(-15), clock(1455)]).toEqual([1290, 0, '21:30', '23:45', '00:15'])
  })
  it('knows how far along a time is, and what goes past midnight', () => {
    expect([along(720, 720), along(0, 720), along(1080, 720), along(705, 720), along(60, 0)]).toEqual([0, 0.5, 0.25, 1425 / 1440, 60 / 1440])
    expect([within(0, 1290, 420), within(720, 1290, 420), within(420, 1290, 420), within(100, 60, 300), within(400, 60, 300)]).toEqual([true, false, false, true, false])
  })
  it('begins at noon, or at the nearest hour that goes through nothing', () => {
    expect([start([]), start([night, morning]), start([night, span('midday', '11:00', '14:00')]), start([span('a', '06:00', '18:00'), span('b', '18:00', '06:00')])].map(clock)).toEqual(['12:00', '12:00', '10:00', '06:00'])
    expect(clock(start([span('a', '07:30', '18:30'), span('b', '18:30', '07:30')]))).toBe('12:00')      // there is none
  })
  it('stays where it began for as long as that goes through nothing', () => {
    expect([start([night], 600), start([night, span('midday', '09:30', '14:00')], 600)].map(clock)).toEqual(['10:00', '14:00'].map((t, i) => (i ? clock(start([night, span('midday', '09:30', '14:00')])) : t)))
  })
  it('gives each quarter of an hour its theme', () => {
    const row = bandRow(['ff0000'], [{ ...span('night', '21:00', '07:00'), colours: ['0000ff'] }], 720)
    expect([row.length, row.filter((c) => c === '0000ff').length, row[35], row[36], row[75], row[76]]).toEqual([96, 40, 'ff0000', '0000ff', '0000ff', 'ff0000'])
    expect(bandRow([], [{ id: 'x', from: 600, to: 840, colours: [] }], 720).every(Boolean)).toBe(true)
    expect(bandRow(['ff0000'], [], 720).every((c) => c === 'ff0000')).toBe(true)
  })
  it('has the morning after the night, and the day in one run from there', () => {
    const row = bandRow(['ff0000', '00ff00'], [{ ...morning, colours: ['ffaa00'] }, { ...night, colours: ['0000ff'] }], 720)
    expect(['22:45', '23:00', '06:45', '07:00', '08:45', '09:00'].map((t) => at(row, t))).toEqual(['00ff00', '0000ff', '0000ff', 'ffaa00', 'ffaa00', 'ff0000'])
    expect(row.every(Boolean)).toBe(true)
  })
  it('gives the hour to the one that began last, and goes on with the other after it', () => {
    const work = span('work', '09:00', '17:00'), lunch = span('lunch', '12:00', '13:00'), late = span('late', '16:00', '18:00'), all = [work, lunch, late]
    expect(['08:00', '09:00', '12:00', '12:45', '13:00', '16:00', '17:30', '18:00'].map((t) => all[whose(minutes(t), all)]?.id)).toEqual([undefined, 'work', 'lunch', 'lunch', 'work', 'late', 'late', undefined])
    expect(whose(minutes('12:00'), [span('long', '12:00', '15:00'), lunch])).toBe(1)
    expect([joints(all), said(cut(all))]).toEqual([[{ from: 'work', to: 'late' }], ['work 09:00-16:00', 'lunch 12:00-13:00', 'late 16:00-18:00']])
  })
  it('ends the night where a morning begins before it is over', () => {
    const ends = (a: string, b: string) => clock(cut([night, span('morning', a, b)])[0].to)
    expect([ends('05:30', '06:00'), ends('07:00', '09:00'), ends('08:00', '10:00'), clock(cut([night])[0].to)]).toEqual(['05:30', '07:00', '07:00', '07:00'])
  })
  it('moves an end that two share for both, and no end past the other', () => {
    expect(said(moved([night, morning], 'morning', 'from', -60))).toEqual(['night 23:00-06:00', 'morning 06:00-09:00'])
    expect(said(moved([night, morning], 'morning', 'to', 30))).toEqual(['night 23:00-07:00', 'morning 07:00-09:30'])
    expect(said(moved([night], 'night', 'both', -90))).toEqual(['night 21:30-05:30'])
    expect([moved([night, morning], 'morning', 'from', 120), moved([night, morning], 'morning', 'from', -480), moved([night], 'night', 'to', 960)]).toEqual([null, null, null])
  })
  it('moves an end that goes by the sun away from it, and takes the one before along by the same rule', () => {
    const dawn = { ...span('morning', '06:41', '08:41'), fromSun: { what: 'sunrise' as const, by: 0 }, toSun: { what: 'sunrise' as const, by: 120 } }, all = [night, dawn]
    const later = moved(all, 'morning', 'from', 30)!
    expect([said(later), later.map((s) => [s.fromSun?.by, s.toSun?.by])]).toEqual([['night 23:00-07:11', 'morning 07:11-08:41'], [[undefined, 30], [30, 120]]])
    const whole = moved(all, 'morning', 'both', -15)!
    expect([said(whole)![1], whole[1].fromSun, whole[1].toSun]).toEqual(['morning 06:26-08:26', { what: 'sunrise', by: -15 }, { what: 'sunrise', by: 105 }])
    expect(moved([{ ...dawn, toSun: { what: 'sunset', by: 720 } }], 'morning', 'to', 15)).toBeNull()       // the engine takes no more
  })
  it('has a colour for every quarter, whatever the minutes, and whether a theme has one colour or more', () => {
    for (const [a, b] of [['06:41', '08:43'], ['18:07', '18:20'], ['23:59', '00:14']]) for (const colours of [['111111'], ['111111', '222222']]) {
      const row = bandRow(['ffffff'], [{ ...span('x', a, b), colours }], 720)
      expect([row.length, row.filter((c) => !c).length]).toEqual([96, 0])
    }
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

describe('resting on a theme', () => {
  it('shows it on the case, and what was there before when the pointer goes', async () => {
    const { app } = await made(), [a, b, c] = app.engine.themes.map((t) => t.name)
    app.ui.look(a); app.ui.peek(b); expect(app.ui.selected).toBe(a)
    await wait(180); app.ui.peek(c); await wait(180); expect(app.ui.selected).toBe(c)
    app.ui.peek(''); await wait(140); expect(app.ui.selected).toBe(a)
  })
  it('one that is chosen stays, and another page takes a rested one off', async () => {
    const { app } = await made(), [a, b] = app.engine.themes.map((t) => t.name)
    app.ui.look(a); app.ui.peek(b); await wait(180); app.ui.settleOn(b); app.ui.peek(''); await wait(140); expect(app.ui.selected).toBe(b)
    app.ui.go('automatic'); app.ui.peek(a); await wait(180); app.ui.go('themes'); expect(app.ui.selected).toBe(b)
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
