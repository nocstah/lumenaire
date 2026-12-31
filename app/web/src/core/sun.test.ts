import { describe, expect, it } from 'vitest'
import { made, until } from '../fake/engine'
import type { Time } from './hours'
import { begun, ended, follows, fromTo, ruleOf, spelled, today, whereabouts, written, type Sun } from './sun'

const sun: Sun = { place: { name: 'Oslo', from: 'zone' }, sunrise: '09:19', sunset: '15:20' }
const time = (o: Partial<Time>): Time => ({ id: 'twilight', name: 'Twilight', icon: 'twilight', theme: 'sakura', start: '18:00', end: '20:00', enabled: true, wake: false, ...o })
const dusk = time({ start: '15:20', end: '17:20', start_sun: 'sunset', end_sun: 'sunset+120' }), night = time({ id: 'night', name: 'Night', start: '23:00', end: '09:19', end_sun: 'sunrise' })

describe('the rules of the sun', () => {
  it('reads and writes them as the engine does', () => {
    expect(['sunset', 'sunrise-15', 'sunset+120'].map((r) => written(ruleOf(r)!))).toEqual(['sunset', 'sunrise-15', 'sunset+120'])
    expect(['18:00', '', undefined, 'sunset+', 'moonrise', 'sunset+1h'].map(ruleOf)).toEqual(Array(6).fill(null))
    expect(['sunset', 'sunrise-15', 'sunset+90', 'sunset+120'].map((r) => spelled(ruleOf(r)!))).toEqual(['At sunset', '15 min before sunrise', '1 h 30 min after sunset', '2 h after sunset'])
  })
  it('knows when one is today, and that it is not where the sun stays down', () => {
    expect([today({ what: 'sunset', by: 30 }, sun), today({ what: 'sunrise', by: -600 }, sun), today({ what: 'sunset', by: 0 }, { ...sun, sunset: null }), today({ what: 'sunset', by: 0 }, null)]).toEqual(['15:50', '23:19', '', ''])
  })
  it('says what a time goes with, and where that is looked up for', () => {
    expect([time({}), dusk, night, time({ start_sun: 'sunset', end_sun: 'sunrise' })].map(follows)).toEqual(['', 'the sunset', 'the sunrise', 'the sun'])
    expect([fromTo(time({})), fromTo(dusk)]).toEqual(['from 18:00 to 20:00', 'from 15:20 to 17:20 with the sunset'])
    expect([whereabouts(sun.place), whereabouts({ name: '', from: 'own' }), whereabouts({ name: 'Bergen', from: 'omarchy' })]).toEqual(['in Oslo, the city of your time zone', 'where you are', "in Bergen, as in Omarchy's weather"])
  })
  it('takes the end along with a new beginning, by the same rule, and leaves one that is a choice of its own', () => {
    expect(begun(time({}), '19:00')).toEqual({ from: '19:00', to: '21:00' })
    expect(begun(time({}), 'sunset-30')).toEqual({ from: 'sunset-30', to: 'sunset+90' })
    expect(begun(dusk, 'sunset+30')).toEqual({ from: 'sunset+30', to: 'sunset+150' })
    expect(begun(dusk, '18:00')).toEqual({ from: '18:00', to: '20:00' })
    expect(begun(night, '22:00')).toEqual({ from: '22:00', to: 'sunrise' })
    expect(begun(time({ id: 'late', end: '09:19', end_sun: 'sunrise' }), '22:00')).toEqual({ from: '22:00', to: 'sunrise' })
    // No hours today: how long it lasts can't be told from them.
    expect(begun(time({ start: '09:19', end: '07:00', start_sun: 'sunrise', today: false }), '06:00')).toEqual({ from: '06:00', to: '07:00' })
  })
  it('shows a new end as it is today, and an old rule is gone with an hour of the clock', () => {
    expect(ended(time({}), 'end', 'sunset+30', sun)).toMatchObject({ end: '15:50', end_sun: 'sunset+30' })
    expect(ended(dusk, 'end', '21:00', sun)).toMatchObject({ start_sun: 'sunset', end: '21:00', end_sun: undefined })
    expect(ended(time({}), 'start', 'sunset', { ...sun, sunset: null })).toMatchObject({ start: '18:00', start_sun: 'sunset' })
  })
})

describe('times that go by the sun', () => {
  const with_ = async (...times: Time[]) => { const m = await made(); m.engine.status = { ...m.engine.status, schedule: { ...m.engine.status.schedule, times } }; await m.app.engine.freshStatus(); return m }
  it('are there at once and are sent as rules', async () => {
    const m = await with_(time({}))
    m.app.times.one('twilight').set({ from: 'sunset', to: 'sunset+90' })
    expect(m.app.times.find('twilight')).toMatchObject({ start: '15:20', end: '16:50', start_sun: 'sunset', end_sun: 'sunset+90' })
    await until(() => m.engine.changes.length)
    expect(m.engine.changes).toEqual(['schedule twilight set --from sunset --to sunset+90'])
  })
  it("can't begin and end by the same rule", async () => {
    const m = await with_(dusk)
    m.app.times.one('twilight').set({ to: 'sunset' })
    expect(m.app.times.one('twilight').error).toBe("It can't start and end at the same time.")
  })
  it('come back with their rules when one was removed', async () => {
    const m = await with_(dusk)
    await m.app.times.remove('twilight'); await m.app.times.putBack()
    expect(m.engine.changes.at(-1)).toBe('schedule add twilight --name Twilight --icon twilight --theme sakura --from sunset --to sunset+120 --wake off')
  })
  it('have a place that can be changed, and it says why when it is not one', async () => {
    const m = await with_(dusk)
    expect(await m.app.times.place(' Bergen ')).toBe('')
    expect(m.app.times.sun!.place).toEqual({ name: 'Bergen', from: 'own' })
    expect(await m.app.times.place('Atlantis')).toBe("Atlantis isn't on the list. Take a bigger city near it, or its coordinates, such as 59.91, 10.75.")
    m.engine.next['schedule place'] = { code: 75, out: '', err: 'busy' }
    expect(await m.app.times.place('Bergen')).toBe('A change is running. Try again when it finishes.')
  })
})
