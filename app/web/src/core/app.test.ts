import { describe, expect, it } from 'vitest'
import { made, until, wait } from '../fake/engine'

describe('a theme that is deleted', () => {
  it('can be brought back for a moment', async () => {
    const m = await made()
    m.engine.status = { ...m.engine.status, day_theme: 'sakura', schedule: { enabled: false } }
    m.engine.themes = m.engine.themes.map((t) => ({ ...t, omarchy_slugs: [] }))
    await m.app.engine.refreshStatus(); await m.app.engine.refreshThemes()
    m.app.ui.askDelete('abyss')
    expect(m.app.ui.ask!.title).toBe('Delete Abyss?')
    m.app.ui.ask!.done('')
    await until(() => m.app.engine.notice.actions.includes('undelete'))
    await until(() => !m.app.engine.byName.abyss)
    m.app.notice('undelete')
    await until(() => m.app.engine.byName.abyss)
    expect(m.engine.changes).toContain('theme undelete abyss')
    expect(m.app.ui.selected).toBe('abyss')
  })
})

describe('putting on a theme with unsaved changes', () => {
  const changed = async () => {
    const m = await made()
    m.engine.draft('abyss'); m.engine.elsewhere('abyss', [{ op: 'add', path: '/scene', value: { effect: 'rain' } }])
    await m.app.engine.refreshStatus()
    m.app.ui.apply('abyss')
    return m
  }
  it('asks whether they go along, and saves them', async () => {
    const m = await changed()
    expect(m.app.ui.ask!.title).toBe('With your latest changes?')
    expect(m.engine.changes.some((c) => c.includes('pick'))).toBe(false)
    m.app.ui.ask!.done('')
    await until(() => m.engine.changes.includes('theme save abyss --apply'))
    expect(m.app.ui.page).toBe('themes')
  })
  it('… or puts on the saved one, and keeps them', async () => {
    const m = await changed()
    m.app.ui.ask!.other!.done()
    await until(() => m.engine.changes.includes('--detach pick abyss'))
    expect(m.engine.drafts.abyss).toBeTruthy()
  })
  it('opens the editor when it can not be saved', async () => {
    const m = await changed()
    m.engine.next['theme save'] = { code: 2, out: '{"error":"no","code":"invalid","problems":[]}', err: '' }
    m.app.ui.ask!.done('')
    await until(() => m.app.ui.page === 'editor' && m.app.editor.view)
  })
})

describe('reading', () => {
  it('reads the list of themes again when it fails, and says so when it keeps failing', async () => {
    const m = await made(), e = m.app.engine, no = { code: 1, out: '', err: 'no' }
    for (let i = 0; i < 2; i++) e.acceptThemes(no)
    expect(e.themesFailed).toBe(false)
    e.acceptThemes(no)
    expect(e.themesFailed).toBe(true)
    await e.refreshThemes()
    expect(e.themesFailed).toBe(false)
  })
  it('does not read every theme that somebody runs past', async () => {
    const m = await made(), names = m.app.engine.themes.map((t) => t.name).slice(0, 8)
    await until(() => m.engine.ran.length > 0)
    for (const n of names) m.app.ui.look(n)
    await until(() => m.app.looks.views[names[7]] !== undefined)
    await wait(40)
    expect(m.engine.ran.filter((a) => a[1] === 'show').length).toBeLessThan(5)
  })
})

describe('an update of the app', () => {
  it('shows the new page, but not under somebody who is at work', async () => {
    const m = await made(), up = (m.app as unknown as { connection(on: boolean): void })
    up.connection.call(m.app, true)
    await wait(20)
    expect(m.engine.reloads).toBe(0)
    m.engine.version_ = 'two'
    up.connection.call(m.app, false); up.connection.call(m.app, true)
    await until(() => m.engine.reloads === 1)
    m.app.ui.edit('sakura')
    up.connection.call(m.app, false); up.connection.call(m.app, true)
    await until(() => m.app.outdated)
    expect(m.engine.reloads).toBe(1)
  })
})
