import { describe, expect, it } from 'vitest'
import { made, until, wait } from '../fake/engine'

const open = async (name = 'sakura') => {
  const m = await made()
  m.app.editor.previewEnabled = false             // the live preview has tests of its own below
  m.app.ui.edit(name)
  await until(() => m.app.editor.state === 'idle')
  return m
}
const theme = (m: Awaited<ReturnType<typeof open>>, name = 'sakura') => m.engine.drafts[name].theme

describe('edits', () => {
  it('shows an edit at once, and sends what belongs together in one command', async () => {
    const m = await open(), ed = m.app.editor
    ed.set('/palette/primary', '112233'); ed.set('/palette/primary', '445566'); ed.set('/palette/accent', '00ff00')
    expect(ed.draft.palette.primary).toBe('445566')
    await until(() => !ed.pending)
    const sets = m.engine.changes.filter((c) => c.startsWith('theme set'))
    expect(sets).toHaveLength(1)
    expect(theme(m).palette).toMatchObject({ primary: '445566', accent: '00ff00' })
  })
  it('puts an edit on top when the draft changed elsewhere, and loses neither', async () => {
    const m = await open(), ed = m.app.editor
    m.engine.elsewhere('sakura', [{ op: 'add', path: '/scene', value: { effect: 'rain' } }])
    ed.set('/palette/primary', '445566')
    await until(() => !ed.pending)
    expect(theme(m).scene).toEqual({ effect: 'rain' })
    expect(theme(m).palette.primary).toBe('445566')
    expect(ed.draft).toEqual(theme(m))
  })
  it('goes back to what the draft holds when the engine refuses, and says so', async () => {
    const m = await open(), ed = m.app.editor, was = ed.draft.palette.primary
    m.engine.next['theme set'] = { code: 1, out: '{"error":"not a colour"}', err: '' }
    ed.set('/palette/primary', 'nonsense')
    await until(() => ed.error)
    expect(ed.error).toBe("That change didn't go through.")
    expect(ed.draft.palette.primary).toBe(was)
  })
  it('leaves alone what another window did to a theme that was only looked at here', async () => {
    const m = await open()
    m.engine.elsewhere('sakura', [{ op: 'add', path: '/palette/primary', value: '112233' }])
    m.app.ui.leaveEditor()
    await until(() => m.engine.changes.some((c) => c.startsWith('theme discard')))
    await wait(20)
    expect(theme(m).palette.primary).toBe('112233')
  })
  it('… and lets go of the draft when nobody changed it', async () => {
    const m = await open()
    m.app.ui.leaveEditor()
    await until(() => !m.engine.drafts.sakura)
  })
  it('makes the draft again when another window let go of it', async () => {
    const m = await open(), ed = m.app.editor
    delete m.engine.drafts.sakura
    ed.set('/palette/primary', '445566')
    await until(() => !ed.pending)
    expect(ed.error).toBe('')
    expect(theme(m).palette.primary).toBe('445566')
    delete m.engine.drafts.sakura
    ed.light('scene', 'rain')
    await until(() => !ed.pending)
    expect(theme(m).scene).toEqual({ effect: 'rain' })
  })
  it('does not call a saved theme new when another window let go of its draft', async () => {
    const m = await open(), ed = m.app.editor
    ed.accept({ ...ed.view!, mode: 'saved', rev: 0 })
    expect([ed.view!.mode, ed.unsaved]).toEqual(['edit', false])
  })
  it('really discards what somebody discards', async () => {
    const m = await open()
    m.app.editor.set('/palette/primary', '445566')
    await until(() => !m.app.editor.pending)
    m.app.ui.closeEditor(false)
    await until(() => !m.engine.drafts.sakura)
  })
  it('drops nothing when the editor closes right after an edit', async () => {
    const m = await open()
    m.app.editor.set('/palette/primary', '445566')
    m.app.ui.leaveEditor()
    expect(m.app.ui.page).toBe('themes')
    await until(() => theme(m).palette.primary === '445566')
  })
  it('shows them when somebody comes straight back', async () => {
    const m = await open(), ed = m.app.editor
    ed.set('/palette/primary', '445566')
    m.app.ui.leaveEditor()
    m.app.ui.edit('sakura')
    await until(() => ed.state === 'idle')
    expect(ed.draft.palette.primary).toBe('445566')
    expect(m.app.ui.resumed).toBe(false)
  })
  it('drops nothing of two themes that are left one after the other', async () => {
    const m = await open(), ed = m.app.editor
    ed.set('/palette/primary', '445566')
    m.app.ui.leaveEditor()
    m.app.ui.edit('abyss')
    await until(() => ed.state === 'idle')
    ed.set('/palette/primary', '112233')
    ed.light('scene', 'rain')
    m.app.ui.leaveEditor()
    await until(() => m.engine.drafts.sakura?.theme.palette.primary === '445566' && m.engine.drafts.abyss?.theme.palette.primary === '112233' && theme(m, 'abyss').scene?.effect === 'rain')
  })
  it('leaves no draft behind of a theme that was left before it was open', async () => {
    const m = await made()
    m.app.ui.edit('sakura')
    m.app.ui.leaveEditor()
    await until(() => m.engine.ran.some((a) => a[1] === 'discard'))
    await wait(20)
    expect(m.engine.drafts.sakura).toBeUndefined()
  })
  it('says what is kept, and only then calls it old when it is', async () => {
    const m = await open()
    m.app.editor.set('/palette/primary', '445566')
    await until(() => !m.app.editor.pending)
    m.app.ui.leaveEditor()
    expect(m.app.engine.notice.text).toBe('Your changes to Sakura are kept, but not saved yet.')
    await m.app.engine.refreshStatus()
    expect(m.app.editor.waiting('sakura')).toBe(true)
    m.app.ui.edit('sakura')
    expect(m.app.ui.resumed).toBe(false)
    m.engine.draft('abyss'); m.engine.elsewhere('abyss', [{ op: 'add', path: '/scene', value: { effect: 'rain' } }])
    await m.app.engine.refreshStatus()
    m.app.ui.edit('abyss')
    expect(m.app.ui.resumed).toBe(true)
  })
})

describe('undo', () => {
  it('takes one drag back in one step, and again forward', async () => {
    const m = await open(), ed = m.app.editor, was = ed.draft.palette.primary
    for (const c of ['100000', '200000', '300000']) ed.set('/palette/primary', c)
    await until(() => !ed.pending)
    ed.undo()
    expect(ed.draft.palette.primary).toBe(was)
    expect(ed.canUndo).toBe(false)
    ed.redo()
    expect(ed.draft.palette.primary).toBe('300000')
    await until(() => !ed.pending)
    expect(theme(m).palette.primary).toBe('300000')
  })
  it('removes what was not there before', async () => {
    const m = await open(), ed = m.app.editor
    ed.light('scene', 'rain')
    await until(() => !ed.pending)
    expect(theme(m).scene).toEqual({ effect: 'rain' })
    ed.undo()
    await until(() => !ed.pending)
    expect(theme(m).scene).toBeUndefined()
  })
  it('puts a screen back too, brightness and picture', async () => {
    const m = await open(), ed = m.app.editor, was = structuredClone(ed.draft.screens)
    m.app.media.set('screen.pump', 'media/other.mp4')
    await until(() => !ed.pending)
    expect(theme(m).screens).not.toEqual(was)
    ed.set('/palette/primary', '445566')
    await until(() => !ed.pending)
    ed.undo(); ed.undo()
    await until(() => !ed.pending)
    expect(theme(m).screens).toEqual(was)
    ed.redo()
    await until(() => !ed.pending)
    expect(theme(m).screens).not.toEqual(was)
  })
  it('waits for a change that only the engine can work out, and then takes it back', async () => {
    const m = await open(), ed = m.app.editor
    ed.light('scene', 'rain')
    expect(ed.canUndo).toBe(true)
    ed.undo()
    expect([ed.canUndo, ed.canRedo]).toEqual([false, true])
    await until(() => !ed.pending && !ed.canUndo && theme(m).rev !== 1 && m.engine.changes.some((c) => c.startsWith('theme set')))
    expect(theme(m).scene).toBeUndefined()
    ed.redo()
    await until(() => !ed.pending)
    expect(theme(m).scene).toEqual({ effect: 'rain' })
  })
  it('takes back only the edit, not what came in from elsewhere while it was on its way', async () => {
    const m = await open(), ed = m.app.editor, was = ed.draft.palette.primary
    m.engine.elsewhere('sakura', [{ op: 'add', path: '/scene', value: { effect: 'rain' } }])
    ed.set('/palette/primary', '445566')
    await until(() => !ed.pending)
    ed.undo()
    await until(() => !ed.pending)
    expect(theme(m)).toMatchObject({ scene: { effect: 'rain' }, palette: { primary: was } })
    ed.undo()
    await until(() => !ed.pending)
    expect(theme(m).scene).toBeUndefined()
  })
  it('has nothing to take back after an edit that was refused', async () => {
    const m = await open(), ed = m.app.editor
    m.engine.next['theme set'] = { code: 1, out: '{"error":"no"}', err: '' }
    ed.set('/palette/primary', 'x')
    await until(() => ed.error && !ed.pending)
    expect(ed.canUndo).toBe(false)
  })
})

describe('saving', () => {
  it('waits for the edits that are on their way', async () => {
    const m = await open()
    m.app.editor.set('/palette/primary', '445566')
    m.app.ui.save()
    await until(() => m.app.editor.state === 'idle' && !m.app.editor.unsaved)
    const order = m.engine.changes.map((c) => c.split(' ')[1])
    expect(order.slice(-2)).toEqual(['set', 'save'])
  })
  const saved = async (m: Awaited<ReturnType<typeof open>>) => { m.app.ui.save(); await until(() => m.app.editor.state === 'saving'); await until(() => m.app.editor.state === 'idle') }
  it('stays in the editor, with the steps back that there were', async () => {
    const m = await open(), ed = m.app.editor, was = ed.draft.palette.primary
    m.app.ui.set({ part: 'fans' })
    ed.set('/palette/primary', '445566')
    await saved(m)
    expect([m.app.ui.page, m.app.ui.part, ed.name, ed.unsaved]).toEqual(['editor', 'fans', 'sakura', false])
    expect(m.app.engine.notice.text).toBe('Saved Sakura.')
    ed.undo()
    await until(() => !ed.pending)
    expect(theme(m).palette.primary).toBe(was)
    expect(ed.unsaved).toBe(true)
  })
  it('keeps what is changed while it saves, on top of what was saved', async () => {
    const m = await open(), ed = m.app.editor
    ed.set('/palette/primary', '445566')
    await until(() => !ed.pending)
    m.app.ui.save()
    ed.set('/palette/accent', '00ff00')
    ed.light('scene', 'rain')
    await until(() => m.engine.saved.sakura)
    await until(() => !ed.pending && ed.state === 'idle')
    expect(m.engine.saved.sakura.palette).toMatchObject({ primary: '445566' })
    expect(m.engine.saved.sakura.palette.accent).not.toBe('00ff00')
    expect(theme(m).palette).toMatchObject({ primary: '445566', accent: '00ff00' })
    expect(theme(m).scene).toEqual({ effect: 'rain' })
  })
  it('… also when somebody leaves meanwhile', async () => {
    const m = await open(), ed = m.app.editor
    ed.set('/palette/primary', '445566')
    await until(() => !ed.pending)
    m.app.ui.save()
    ed.set('/palette/accent', '00ff00')
    m.app.ui.leaveEditor()
    await until(() => m.engine.drafts.sakura?.theme.palette.accent === '00ff00' && m.engine.saved.sakura)
    expect(m.app.ui.page).toBe('themes')
    expect(m.engine.saved.sakura.palette.primary).toBe('445566')
  })
  it('leaves no empty draft behind when somebody leaves while it saves', async () => {
    const m = await open(), ed = m.app.editor
    ed.set('/palette/primary', '445566')
    await until(() => !ed.pending)
    m.app.ui.save()
    m.app.ui.leaveEditor()
    await until(() => m.engine.saved.sakura)
    await wait(60)
    expect(m.engine.drafts.sakura).toBeUndefined()
    expect(m.app.engine.notice.text).toBe('Saved Sakura.')
  })
  it('goes on in the copy after "Save as a copy"', async () => {
    const m = await open(), ed = m.app.editor
    ed.set('/palette/primary', '445566')
    await until(() => !ed.pending)
    void ed.save({ apply: false, asName: 'dusk' })
    await until(() => ed.name === 'dusk' && ed.state === 'idle')
    expect(m.app.ui.selected).toBe('dusk')
    expect(theme(m, 'dusk').palette.primary).toBe('445566')
    expect(m.engine.drafts.sakura).toBeUndefined()
  })
  it('closes the theme on the page of the agent, where a button puts it on', async () => {
    const m = await open(), ed = m.app.editor
    m.app.ui.go('ask')
    ed.set('/palette/primary', '445566')
    m.app.ui.save()
    await until(() => !ed.open)
    expect(m.app.ui.page).toBe('ask')
  })
  it('does not save something else when an edit was refused', async () => {
    const m = await open()
    m.engine.next['theme set'] = { code: 1, out: '{"error":"no"}', err: '' }
    m.app.editor.set('/palette/primary', 'x')
    m.app.ui.save()
    await until(() => m.app.editor.error)
    await wait(60)
    expect(m.engine.changes.some((c) => c.startsWith('theme save'))).toBe(false)
    expect(m.app.editor.error).toBe("A change didn't go through, so nothing is saved yet.")
  })
  it('tries again by itself after a change that was running', async () => {
    const m = await open()
    m.engine.next['theme save'] = { code: 75, out: '', err: 'busy' }
    m.app.editor.set('/palette/primary', '445566')
    m.app.ui.save()
    await until(() => m.app.editor.saveRetry)
    m.app.editor.set('/palette/accent', '00ff00')        // while it waits
    await m.app.engine.refreshStatus()
    await until(() => m.engine.saved.sakura)
    expect(m.engine.saved.sakura.palette).toMatchObject({ primary: '445566', accent: '00ff00' })
    expect(m.engine.changes.filter((c) => c.startsWith('theme save'))).toHaveLength(2)
  })
})

describe('the live preview', () => {
  const previews = (m: Awaited<ReturnType<typeof open>>) => m.engine.ran.filter((a) => a[1] === 'preview' && a[2] && !a[2].startsWith('--'))
  it('follows an edit by hand, once it has landed', async () => {
    const m = await made()
    m.app.ui.edit('sakura')
    await until(() => m.app.editor.state === 'idle')
    expect(previews(m)).toHaveLength(0)
    m.app.editor.set('/palette/primary', '445566')
    await until(() => previews(m).length === 1, 2500)
    expect(previews(m)[0]).toContain('--rev')
  })
  it('does not start by itself for what an agent does, and is on again for the next theme', async () => {
    const m = await made(), ed = m.app.editor
    m.app.ui.edit('sakura')
    await until(() => ed.state === 'idle')
    m.engine.elsewhere('sakura', [{ op: 'add', path: '/scene', value: { effect: 'rain' } }])
    await ed.retake('ask:1')
    expect(ed.previewEnabled).toBe(false)
    await wait(1300)
    expect(previews(m)).toHaveLength(0)
    ed.close(true)
    expect(ed.previewEnabled).toBe(true)
  })
  const live = (m: Awaited<ReturnType<typeof open>>, name = 'sakura') => m.engine.send({ type: 'preview', preview: { state: 'live', theme: name }, method: 'x' })
  const ended = (m: Awaited<ReturnType<typeof open>>) => m.engine.ran.filter((a) => a[1] === 'preview' && a.includes('--end')).length
  it('ends when an agent goes on with what was changed by hand', async () => {
    const m = await made(), ed = m.app.editor
    m.app.start()
    m.app.ui.edit('sakura')
    await until(() => ed.state === 'idle')
    ed.set('/palette/primary', '445566')
    await until(() => previews(m).length === 1, 2500)
    await wait(30)
    live(m)
    m.engine.elsewhere('sakura', [{ op: 'add', path: '/scene', value: { effect: 'rain' } }])
    await ed.retake('ask:1')
    expect(ended(m)).toBe(1)
    await wait(1300)
    expect(previews(m)).toHaveLength(1)
  })
  it('ends for one that another window shows, too', async () => {
    const m = await made(), ed = m.app.editor
    m.app.start()
    m.app.ui.edit('sakura')
    await until(() => ed.state === 'idle')
    live(m)
    await ed.retake('ask:1')
    expect(ended(m)).toBe(1)
    expect(ed.previewEnabled).toBe(false)
  })
  it('is not carried over from the theme before to the draft of an agent', async () => {
    const m = await made(), ed = m.app.editor
    m.app.start()
    m.app.ui.edit('sakura')
    await until(() => ed.state === 'idle')
    live(m)
    m.engine.draft('tokyo-rain', 'new')
    await m.app.ui.openDraft('tokyo-rain')
    expect(ed.previewEnabled).toBe(false)
    m.engine.elsewhere('tokyo-rain', [{ op: 'add', path: '/scene', value: { effect: 'rain' } }])
    await ed.retake('ask:1')
    await wait(1300)
    expect(previews(m)).toHaveLength(0)
  })
  it('follows the agent once somebody asked for it', async () => {
    const m = await made(), ed = m.app.editor
    m.app.start()
    m.app.ui.edit('sakura')
    await until(() => ed.state === 'idle')
    ed.setPreviewEnabled(true)
    await until(() => previews(m).length === 1)
    live(m)
    m.engine.elsewhere('sakura', [{ op: 'add', path: '/scene', value: { effect: 'rain' } }])
    await ed.retake('ask:1')
    expect(ended(m)).toBe(0)
    await until(() => previews(m).length === 2, 2500)
  })
})
