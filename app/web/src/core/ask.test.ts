import { describe, expect, it } from 'vitest'
import { made, until, wait } from '../fake/engine'
import type { Offer } from './ask'

const offer = (o: Partial<Offer>): Offer => ({ id: 'o1', who: 'offer', state: 'open', what: 'put_on', ...o })
/** The Ask page, with a theme the agent has just made. */
const asking = async () => {
  const m = await made()
  m.app.ui.go('ask')
  await until(() => m.app.ask.agents)
  m.engine.draft('tokyo-rain', 'new')
  m.engine.talk = { agent: 'claude', busy: false, theme: 'tokyo-rain', items: [{ id: 'y', who: 'you', text: 'rain' }, offer({ theme: 'tokyo-rain' })] }
  await m.app.engine.refreshStatus()
  m.app.start()
  m.engine.send({ type: 'ask', talk: m.engine.talk })
  m.engine.send({ type: 'draft', theme: 'tokyo-rain' })
  await until(() => m.app.editor.state === 'idle')
  m.engine.ran = []
  return m
}
const answered = (m: Awaited<ReturnType<typeof asking>>) => m.engine.asked_.filter((b) => b.do === 'answered').length

describe('what the agent changes', () => {
  it('opens in the drawing, without leaving the page', async () => {
    const m = await asking()
    expect(m.app.ui.page).toBe('ask')
    expect(m.app.editor.name).toBe('tokyo-rain')
    expect(m.app.ui.selected).toBe('tokyo-rain')
  })
  it('is one step back, however many changes it took', async () => {
    const m = await asking(), ed = m.app.editor, was = structuredClone(ed.draft)
    for (const v of ['111111', '222222', '333333']) {
      m.engine.elsewhere('tokyo-rain', [{ op: 'add', path: '/palette/primary', value: v }])
      await ed.retake('ask:1')
    }
    expect(ed.draft.palette.primary).toBe('333333')
    ed.undo()
    expect(ed.draft).toEqual(was)
    expect(ed.canUndo).toBe(false)
  })
  it('is a step of its own in a new conversation', async () => {
    const m = await asking(), ed = m.app.editor
    const change = async (you: string, v: string) => {
      m.engine.talk = { ...m.engine.talk, items: [{ id: you, who: 'you', text: 'x' }] }
      m.engine.send({ type: 'ask', talk: m.engine.talk })
      m.engine.elsewhere('tokyo-rain', [{ op: 'add', path: '/palette/primary', value: v }])
      m.engine.send({ type: 'draft', theme: 'tokyo-rain' })
      await until(() => ed.draft.palette.primary === v)
    }
    await change('a', '111111')
    await change('b', '222222')
    ed.undo()
    expect(ed.draft.palette.primary).toBe('111111')
  })
  it('stays off the case from the moment it is asked', async () => {
    const m = await asking(), ed = m.app.editor
    ed.previewEnabled = true
    ed.set('/palette/accent', 'abcdef')
    m.app.ask.text = 'calmer'
    await m.app.ask.say()
    expect(ed.previewEnabled).toBe(false)
    await wait(1300)
    expect(m.engine.changes.some((c) => c.startsWith('theme preview'))).toBe(false)
    expect(m.engine.drafts['tokyo-rain'].theme.palette.accent).toBe('abcdef')
  })
  it('waits for a theme that is being saved', async () => {
    const m = await asking()
    m.engine.next['theme save'] = { code: 75, out: '', err: 'busy' }
    m.app.ui.save()
    await until(() => m.app.editor.saveRetry)
    m.app.ask.text = 'calmer'
    await m.app.ask.say()
    expect(m.engine.asked_).toHaveLength(0)
    expect(m.app.ask).toMatchObject({ text: 'calmer', busy: false, error: 'The theme is still being saved. Send it when that is done.' })
  })
  it('an empty name opens nothing', async () => {
    const m = await asking()
    m.app.ui.closeEditor(true)
    m.engine.send({ type: 'draft', theme: '' })
    await wait(20)
    expect(m.app.editor.open).toBe(false)
  })
  it('keeps what the person changes meanwhile', async () => {
    const m = await asking(), ed = m.app.editor
    m.engine.elsewhere('tokyo-rain', [{ op: 'add', path: '/scene', value: { effect: 'sea' } }])
    ed.set('/palette/accent', 'abcdef')
    m.engine.send({ type: 'draft', theme: 'tokyo-rain' })
    await until(() => !ed.pending && ed.draft.scene)
    expect(m.engine.drafts['tokyo-rain'].theme).toMatchObject({ scene: { effect: 'sea' }, palette: { accent: 'abcdef' } })
  })
  it('does not pull somebody out of another theme', async () => {
    const m = await asking()
    m.app.ui.go('themes')
    m.app.ui.edit('sakura')
    await until(() => m.app.editor.state === 'idle')
    m.engine.send({ type: 'draft', theme: 'tokyo-rain' })
    await wait(40)
    expect(m.app.editor.name).toBe('sakura')
    m.app.ui.leaveEditor()
    m.app.ui.go('ask')
    await until(() => m.app.editor.name === 'tokyo-rain')
  })
})

describe('offers', () => {
  it('do nothing until they are pressed', async () => {
    const m = await asking()
    await wait(60)
    expect(m.engine.changes).toEqual([])
  })
  it('put on: saves the draft and applies it', async () => {
    const m = await asking()
    await m.app.ask.accept(offer({ theme: 'tokyo-rain' }))
    await until(() => answered(m))
    expect(m.engine.changes).toEqual(['theme save tokyo-rain --apply'])
    expect(m.app.ui.page).toBe('ask')
  })
  it('put on, for a saved theme: the same as its button in the gallery', async () => {
    const m = await asking(), other = m.app.engine.themes.find((t) => t.name !== m.app.activeTheme)!.name
    await m.app.ask.accept(offer({ theme: other }))
    await until(() => answered(m))
    expect(m.engine.changes).toEqual([`--detach pick ${other}`])
  })
  it('night: saved first, then the hours, then on', async () => {
    const m = await asking()
    await m.app.ask.accept(offer({ what: 'time', time: 'night', theme: 'tokyo-rain', from: '23:00', to: '07:00' }))
    await until(() => answered(m))
    expect(m.engine.changes).toEqual(['theme save tokyo-rain --no-apply', 'schedule add night --theme tokyo-rain --from 23:00 --to 07:00'])
  })
  it('one that is there already: its hours, then on', async () => {
    const m = await asking()
    await m.engine.run(['schedule', 'add', 'Gaming', '--theme', 'abyss', '--off'])
    await m.app.engine.refreshStatus()
    m.engine.ran = []
    await m.app.ask.accept(offer({ what: 'time', time: 'gaming', theme: 'tokyo-rain', from: '19:00', to: '22:00', wake: true }))
    await until(() => answered(m))
    expect(m.engine.changes).toEqual(['theme save tokyo-rain --no-apply', 'schedule gaming set --theme tokyo-rain --from 19:00 --to 22:00 --wake on', '--detach schedule gaming on'])
  })
  it('a time of the day: not there when the engine does not take it, and it says why', async () => {
    const m = await asking()
    m.engine.next['schedule add'] = { code: 1, out: '', err: 'pc-lights: it starts and ends at the same time' }
    await m.app.ask.accept(offer({ what: 'time', time: 'twilight', theme: 'tokyo-rain', from: '18:00', to: '18:00' }))
    await until(() => m.app.times.problem('twilight'))
    expect(m.app.times.problem('twilight')).toBe("It can't start and end at the same time.")
    expect(m.app.times.list).toEqual([])
    expect(answered(m)).toBe(0)
  })
  it('a time of the day: waits for a change that is running', async () => {
    const m = await asking()
    m.engine.next['schedule add'] = { code: 75, out: '', err: 'busy' }
    const pressed = m.app.ask.accept(offer({ what: 'time', time: 'night', theme: 'tokyo-rain' }))
    await until(() => m.app.times.problem('night'))
    expect(answered(m)).toBe(0)
    await pressed
    await until(() => answered(m))
    expect(m.app.times.problem('night')).toBe('')
    expect(m.app.times.list.map((t) => t.id)).toEqual(['night'])
  })
  it('one from an older talk still says which time it is', async () => {
    const m = await asking()
    await m.app.ask.accept(offer({ what: 'morning', theme: 'tokyo-rain', from: '07:00', to: '09:00' }))
    await until(() => answered(m))
    expect(m.engine.changes).toEqual(['theme save tokyo-rain --no-apply', 'schedule add morning --theme tokyo-rain --from 07:00 --to 09:00'])
  })
  it('save: never puts it on the case', async () => {
    const m = await asking()
    await m.app.ask.accept(offer({ what: 'save', theme: 'tokyo-rain' }))
    await until(() => answered(m))
    expect(m.engine.changes).toEqual(['theme save tokyo-rain --no-apply'])
  })
  it('pressed twice is once', async () => {
    const m = await asking(), other = m.app.engine.themes.find((t) => t.name !== m.app.activeTheme)!.name, o = offer({ theme: other })
    await Promise.all([m.app.ask.accept(o), m.app.ask.accept(o)])
    await m.app.ask.accept(o)
    await wait(40)
    expect(m.engine.changes).toEqual([`--detach pick ${other}`])
    m.engine.ran = []
    const night = offer({ id: 'o2', what: 'time', time: 'night', theme: other })
    await Promise.all([m.app.ask.accept(night), m.app.ask.accept(night)])
    expect(m.engine.changes).toEqual([`schedule add night --theme ${other}`])
  })
  it('of a theme that is gone do nothing, and say so', async () => {
    const m = await asking()
    for (const what of ['put_on', 'show_live', 'night'] as const) {
      m.app.ask.error = ''
      await m.app.ask.accept(offer({ what, theme: 'gone' }))
      expect(m.app.ask.error).toBe("That theme isn't there any more.")
    }
    expect(m.engine.changes).toEqual([])
    expect(answered(m)).toBe(0)
  })
  it('show: opens the theme it is about first', async () => {
    const m = await asking()
    m.app.ui.closeEditor(true)
    m.app.ui.edit('sakura')
    await until(() => m.app.editor.state === 'idle')
    m.app.ui.leaveEditor()
    m.app.ui.edit('sakura')
    await until(() => m.app.editor.state === 'idle')
    await m.app.ask.accept(offer({ what: 'show_live', theme: 'tokyo-rain' }))
    await until(() => m.engine.changes.some((c) => c.startsWith('theme preview tokyo-rain')))
    expect(m.engine.changes.some((c) => c.startsWith('theme preview sakura'))).toBe(false)
    expect(answered(m)).toBe(1)
  })
  it('pair: not without a desktop theme to pair with', async () => {
    const m = await asking()
    m.engine.status = { ...m.engine.status, omarchy: { ...m.engine.status.omarchy, current: null } }
    await m.app.engine.refreshStatus()
    const saved = m.app.engine.themes[0].name
    await m.app.ask.accept(offer({ what: 'pair', theme: saved }))
    expect(m.app.ask.error).toContain("isn't known")
    expect(m.engine.changes).toEqual([])
    expect(answered(m)).toBe(0)
  })
  it('one that waited for a theme that was left does not come back with the next save', async () => {
    const m = await asking()
    m.engine.next['theme save'] = { code: 75, out: '', err: 'busy' }
    await m.app.ask.accept(offer({ what: 'night', theme: 'tokyo-rain', from: '23:00', to: '07:00' }))
    await until(() => m.app.editor.saveRetry)
    m.app.ui.closeEditor(true)
    await m.app.ui.openDraft('tokyo-rain')
    m.app.ui.save()
    await until(() => !m.app.editor.open)
    await wait(40)
    expect(m.engine.changes.some((c) => c.startsWith('schedule'))).toBe(false)
  })
  it('show: only then does the real case follow', async () => {
    const m = await asking()
    expect(m.app.editor.previewEnabled).toBe(false)
    await m.app.ask.accept(offer({ what: 'show_live', theme: 'tokyo-rain' }))
    await until(() => m.engine.changes.some((c) => c.startsWith('theme preview tokyo-rain')))
  })
  it('lights: the switch of the window', async () => {
    const m = await asking()
    await m.app.ask.accept(offer({ what: 'lights', on: false }))
    await until(() => answered(m))
    expect(m.engine.changes).toEqual(['--detach off lights'])
  })
  it('one that failed to save stays open, and does not come back later', async () => {
    const m = await asking()
    m.engine.next['theme save'] = { code: 1, out: '{"error":"disk full"}', err: '' }
    await m.app.ask.accept(offer({ what: 'night', theme: 'tokyo-rain', from: '23:00', to: '07:00' }))
    await until(() => m.app.editor.error)
    expect(answered(m)).toBe(0)
    m.app.ui.save()
    await until(() => !m.app.editor.open)
    await wait(40)
    expect(m.engine.changes.some((c) => c.startsWith('schedule'))).toBe(false)
  })
})
