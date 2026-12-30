import { describe, expect, it } from 'vitest'
import { made, until, wait } from '../fake/engine'
import type { Json, Screen } from './types'

type Made = Awaited<ReturnType<typeof made>>
const open = async (name = 'sakura') => {
  const m = await made()
  m.app.editor.previewEnabled = false
  m.app.ui.edit(name)
  await until(() => m.app.editor.state === 'idle')
  return m
}
const away = { code: -1, out: '', err: 'away' }, busy = { code: 75, out: '', err: 'busy' }
const primary = (m: Made, name = 'sakura') => m.engine.drafts[name]?.theme.palette.primary

describe('when the server or the engine is away for a moment', () => {
  it('keeps an edit and sends it again', async () => {
    const m = await open(), ed = m.app.editor
    m.engine.next['theme set'] = away
    ed.set('/palette/primary', '445566')
    await until(() => m.engine.changes.length === 1 && !ed.flushBusy)
    expect([ed.error, ed.draft.palette.primary, ed.pending]).toEqual(['', '445566', true])
    await until(() => primary(m) === '445566')
    await until(() => !ed.pending)
  })
  it('… and a light, and a picture', async () => {
    const m = await open(), ed = m.app.editor
    m.engine.next['theme light'] = busy
    ed.light('scene', 'rain')
    await until(() => m.engine.drafts.sakura.theme.scene?.effect === 'rain')
    m.engine.next['theme media'] = away
    m.app.media.set('screen.pump', 'media/other.mp4')
    await until(() => m.engine.drafts.sakura.theme.screens['screen.pump']?.path === 'media/other.mp4')
    await until(() => !ed.pending)
    expect([ed.error, ed.lightNote, m.app.media.note]).toEqual(['', null, null])
  })
  it('… also for a theme that somebody has left', async () => {
    const m = await open()
    m.engine.next['theme set'] = away
    m.app.editor.set('/palette/primary', '445566')
    m.app.ui.leaveEditor()
    await until(() => primary(m) === '445566')
  })
  it('sends what is left when the window closes', async () => {
    const m = await open()
    m.app.editor.set('/palette/primary', '445566')
    m.app.editor.last()
    expect(m.engine.ran.at(-1)!.slice(0, 4)).toEqual(['theme', 'set', 'sakura', '--patch-json'])
  })
  it('reads the status again when nothing was heard for a while', async () => {
    const m = await made(), n = () => m.engine.ran.filter((a) => a[0] === 'status').length, was = n()
    m.app.poll()
    expect(n()).toBe(was)
    m.app.engine.readAt -= 100
    m.app.poll()
    expect(n()).toBe(was + 1)
  })
})

describe('a change that was on its way when the PC slept', () => {
  const slept = async () => {
    const m = await made(), was = m.app.activeTheme, other = m.app.engine.themes.find((t) => t.name !== was)!.name, e = m.app.engine
    m.app.ui.apply(other)
    await until(() => e.ops.theme?.goneSince)
    e.ops = { theme: { ...e.ops.theme!, goneSince: e.ops.theme!.goneSince - 60 } }
    e.readFrom -= 60
    return { m, e, was, other }
  }
  it('is not called failed before the engine was asked', async () => {
    const { m, e, was, other } = await slept(), t = Date.now() / 1000
    m.engine.status = { ...m.engine.status, theme: other, last_run: { op: 'pick', theme: other, unit: e.ops.theme!.unit, rc: 0, started: t - 1, ended: t } }
    e.tick()
    expect(e.ops.theme!.phase).toBe('queued')
    await until(() => e.ops.theme?.phase === 'done')
    expect(e.notice).toMatchObject({ key: 'put-on', about: was })
  })
  it('… nor when another one has run since, and it is on', async () => {
    const { m, e, other } = await slept()
    m.engine.status = { ...m.engine.status, theme: other }
    e.tick()
    await until(() => e.ops.theme?.phase === 'done')
  })
  it('is, when the engine knows nothing of it', async () => {
    const { e } = await slept()
    e.tick()
    await until(() => e.ops.theme?.phase === 'failed')
    expect(e.notice.text).toContain('without a result')
  })
})

describe('saving, and going on', () => {
  it('saves what somebody saved and left at once', async () => {
    const m = await open()
    m.app.editor.set('/palette/primary', '445566')
    m.app.ui.save()
    m.app.ui.leaveEditor()
    await until(() => m.engine.saved.sakura?.palette.primary === '445566')
    await until(() => m.app.engine.notice.text === 'Saved Sakura.')
    expect(m.app.ui.page).toBe('themes')
  })
  it('… also behind a change that is running', async () => {
    const m = await open()
    m.engine.next['theme save'] = busy
    m.app.editor.set('/palette/primary', '445566')
    m.app.ui.save()
    await until(() => m.app.editor.saveRetry)
    m.app.ui.leaveEditor()
    await until(() => m.engine.saved.sakura?.palette.primary === '445566')
  })
  it('… and shows it when they come back before that', async () => {
    const m = await open(), ed = m.app.editor
    m.engine.next['theme save'] = busy
    ed.set('/palette/primary', '445566')
    m.app.ui.save()
    await until(() => ed.saveRetry)
    m.app.ui.leaveEditor()
    m.app.ui.edit('sakura')
    await until(() => ed.state !== 'opening')
    expect(ed.draft.palette.primary).toBe('445566')
    await until(() => m.engine.saved.sakura && ed.state === 'idle' && !ed.unsaved)
    expect(m.app.ui.page).toBe('editor')
  })
  it('says so when another window saved it already', async () => {
    const m = await open(), ed = m.app.editor
    ed.set('/palette/primary', '445566')
    await until(() => !ed.pending)
    m.engine.saved.sakura = structuredClone(m.engine.drafts.sakura.theme)
    delete m.engine.drafts.sakura
    m.app.ui.save()
    await until(() => m.app.engine.notice.text === 'Sakura was saved in another window already.')
    expect([m.app.ui.page, ed.unsaved, ed.draft.palette.primary]).toEqual(['editor', false, '445566'])
  })
  it('closes a theme that another window renamed', async () => {
    const m = await open(), ed = m.app.editor
    delete m.engine.drafts.sakura
    m.engine.themes = m.engine.themes.filter((t) => t.name !== 'sakura')
    ed.set('/palette/primary', '445566')
    await until(() => !ed.open)
    expect(m.app.ui.page).toBe('themes')
    expect(m.app.engine.notice.text).toContain("isn't there any more")
  })
})

describe('a new theme', () => {
  it('that is a copy asks only for its name', async () => {
    const m = await made()
    m.app.ui.duplicate('abyss')
    expect(m.app.ui.ask).toMatchObject({ title: 'Duplicate Abyss', name: { value: 'Abyss copy' } })
    expect(m.app.ui.page).toBe('themes')
    m.app.ui.ask!.done('abyss-copy')
    await until(() => m.app.editor.view)
    expect(m.engine.changes[0]).toBe('theme new abyss-copy --from abyss')
  })
  it('that was only made to look at variations goes again, unless one was chosen', async () => {
    const m = await made()
    m.app.editor.previewEnabled = false
    m.app.ui.look('abyss')
    m.app.ui.variations('abyss')
    await until(() => m.app.editor.view)
    const { name } = m.app.editor
    m.app.ui.leaveEditor()
    await until(() => !m.engine.drafts[name])
    expect([m.app.ui.page, m.app.ui.selected]).toEqual(['themes', 'abyss'])
    m.app.ui.variations('abyss')
    await until(() => m.app.editor.view)
    m.app.editor.light('variation', 'warmer')
    m.app.ui.leaveEditor()
    await wait(80)
    expect(m.engine.drafts[name]).toBeTruthy()
  })
})

describe('the way back', () => {
  it('leads from the editor to the conversation it came from', async () => {
    const m = await made()
    m.app.ui.go('ask')
    m.engine.draft('tokyo-rain', 'new')
    await m.app.engine.refreshStatus()
    await m.app.ui.openDraft('tokyo-rain')
    m.app.ui.byHand()
    expect([m.app.ui.page, m.app.ui.cameFrom]).toEqual(['editor', 'ask'])
    m.app.ui.leaveEditor()
    expect([m.app.ui.page, m.app.editor.name]).toEqual(['ask', 'tokyo-rain'])
    m.app.ui.go('themes')
    expect([m.app.ui.page, m.app.editor.open]).toEqual(['themes', false])
  })
  it('puts the theme before this one on again', async () => {
    const m = await made(), was = m.app.activeTheme, other = m.app.engine.themes.find((t) => t.name !== was)!.name
    m.app.ui.apply(other)
    await until(() => m.app.engine.ops.theme?.phase === 'queued')
    const t = Date.now() / 1000
    m.engine.status = { ...m.engine.status, theme: other, last_run: { op: 'pick', theme: other, unit: 'pc-lights-ui-test', rc: 0, started: t - 1, ended: t } }
    await m.app.engine.refreshStatus()
    expect(m.app.engine.notice).toMatchObject({ actions: ['before'], about: was })
    m.app.notice('before')
    await until(() => m.engine.changes.includes(`--detach pick ${was}`))
  })
})

describe('the night', () => {
  it('shows new hours at once, and an older look at the engine does not take them back', async () => {
    const m = await made(), hours = () => m.app.engine.status.schedule.night_start
    m.engine.status = { ...m.engine.status, schedule: { enabled: true, night_theme: 'abyss', night_start: '23:00', night_end: '07:00', period: 'day' } }
    await m.app.engine.refreshStatus()
    m.app.night.set({ from: '22:00' })
    expect(hours()).toBe('22:00')
    await m.app.engine.refreshStatus()
    expect(hours()).toBe('22:00')
    await until(() => m.engine.changes.includes('schedule set --from 22:00'))
    m.engine.status = { ...m.engine.status, schedule: { ...m.engine.status.schedule, night_start: '22:00' } }
    await wait(300)
    expect(hours()).toBe('22:00')
  })
})

describe('the morning', () => {
  const both = { enabled: true, night_theme: 'abyss', night_start: '23:00', night_end: '07:00', period: 'morning', theme: 'sakura', next_boundary: '2026-12-30T09:00', override: false,
    morning: { enabled: true, theme: 'sakura', start: '07:00', end: '09:00', wake: true } }
  const morning = async (more = {}, status = {}) => {
    const m = await made()
    m.engine.status = { ...m.engine.status, theme: 'sakura', day_theme: 'abyss', ...status, schedule: { ...both, ...more } }
    await m.app.engine.refreshStatus()
    return m
  }
  it('is written down with its own command, and leaves the night alone', async () => {
    const m = await morning()
    m.app.morning.set({ from: '06:30', to: '08:30' })
    m.app.morning.set({ wake: 'off' })
    expect(m.app.engine.status.schedule).toMatchObject({ night_start: '23:00', night_end: '07:00', morning: { theme: 'sakura', start: '06:30', end: '08:30', wake: false } })
    await until(() => m.engine.changes.length)
    expect(m.engine.changes).toEqual(['schedule morning set --from 06:30 --to 08:30 --wake off'])
  })
  it('a first one is chosen and turned on in one go', async () => {
    const m = await morning({ morning: null, period: 'day', theme: null })
    await m.app.morning.use({ theme: 'sakura' })
    expect(m.engine.changes).toEqual(['schedule morning set --theme sakura', '--detach schedule morning on'])
  })
  it('too long a one is refused in plain words, and goes back to what it was', async () => {
    const m = await morning()
    m.engine.next['schedule morning set'] = { code: 1, out: '', err: 'pc-lights: a morning from 07:00 to 21:00 is longer than 12 hours; the day theme is for the rest of the day' }
    m.app.morning.set({ to: '21:00' })
    await until(() => m.app.morning.error)
    expect(m.app.morning.error).toBe("That isn't saved. A morning can last 12 hours at most.")
    await until(() => m.app.engine.status.schedule.morning.end === '09:00')
  })
  it('another theme takes its place only after a question', async () => {
    const m = await morning()
    m.app.ui.apply('abyss')
    expect([m.app.ui.ask?.title, m.app.ui.ask?.text]).toEqual(['Override the morning theme?', 'Sakura is on until 09:00. Put Abyss on now?'])
    expect(m.engine.changes).toEqual([])
  })
  it('says which theme it is, and keeps it from being deleted', async () => {
    const m = await morning({ period: 'day', theme: null }, { theme: 'abyss' })
    expect([m.app.engine.themeState('sakura'), m.app.ui.inUse('sakura')]).toEqual(['morning', 'your morning theme. Choose another one for the morning first'])
  })
  it('tells what became of an Omarchy theme that came in its hours', async () => {
    const m = await morning({}, { last_run: { op: 'switch', theme: 'abyss', rc: 0, skipped: true, error: 'morning: kept sakura', started: Date.now() / 1000 - 9, ended: Date.now() / 1000 - 8 } })
    expect(m.app.engine.notice.text).toBe("Omarchy's Abyss was saved for daytime; the morning theme stays until 09:00.")
  })
})

describe('clips', () => {
  const clip = (rel: string) => ({ rel })
  const withClips = async () => {
    const m = await open()
    m.app.media.view = { screens: [{ role: 'screen.pump', clips: { items: ['a', 'b', 'c', 'd'].map(clip), rotate: 300, shuffle: false } } as unknown as Screen] }
    return m
  }
  const list = (m: Made) => m.app.media.screen('screen.pump')!.clips.items.map((c: Json) => c.rel).join('')
  it('are gone at once: two clicks on the same spot are two clips', async () => {
    const m = await withClips()
    m.app.media.clipRemove('screen.pump', 1); m.app.media.clipRemove('screen.pump', 1)
    expect(list(m)).toBe('ad')
    m.app.media.clipMove('screen.pump', 0, 1)
    expect(list(m)).toBe('da')
  })
  it('after one that is refused are not counted wrong', async () => {
    const m = await withClips()
    m.engine.next['theme media clips'] = { code: 2, out: '{"error":"no","code":"bad-index"}', err: '' }
    m.app.media.clipRemove('screen.pump', 1); m.app.media.clipRemove('screen.pump', 1)
    await until(() => m.app.media.note)
    await until(() => !m.app.editor.pending)
    expect(m.engine.ran.filter((a) => a[2] === 'clips')).toHaveLength(1)
  })
})

describe('the conversation', () => {
  it('is still there after the server was started again, and says that the agent forgot it', async () => {
    const m = await made()
    m.engine.talk = { agent: 'claude', busy: false, theme: '', items: [{ id: 'a', who: 'you', text: 'rain' }, { id: 'b', who: 'agent', text: 'Here it is.' }] }
    await m.app.ask.load()
    m.engine.talk = { agent: '', busy: false, theme: '', items: [] }
    await m.app.ask.load()
    expect(m.app.ask.items.map((i) => i.who)).toEqual(['you', 'agent', 'note'])
    m.app.ask.clear()
    expect(m.app.ask.items).toEqual([])
  })
})

describe("the theme's colours", () => {
  it('say which lights they are for, and let every part follow them', async () => {
    const m = await open(), p = m.app.parts!, used = p.followers, roles = structuredClone(p.view.theme.roles)
    expect(Object.keys(roles).length).toBeGreaterThan(0)
    for (const k of ['primary', 'secondary', 'accent'] as const) expect(Array.isArray(used[k])).toBe(true)
    p.followAll()
    await until(() => !m.app.editor.pending)
    expect(Object.keys(m.engine.drafts.sakura.theme.roles ?? {})).toEqual([])
    m.app.editor.undo()
    await until(() => !m.app.editor.pending)
    expect(m.engine.drafts.sakura.theme.roles).toEqual(roles)
  })
})
