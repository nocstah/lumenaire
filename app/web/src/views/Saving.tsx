import { ArrowUUpLeft, ArrowUUpRight } from '@phosphor-icons/react'
import * as Format from '@js/Format.js'
import { app, useApp } from '../core/app'
import { alike } from '../core/store'
import { Button, IconButton } from '../ui/kit'

/** What there is to save of the open theme, and whether it can be. */
export const useSaving = () => useApp((a) => {
  const e = a.editor, v = e.view, dirty = e.pending || v?.dirty === true, mode = v?.mode ?? 'edit', run = a.media.jobs.find((j) => Format.jobRunning(j))
  const s = run && a.media.screen(run.role)
  const block = a.parts?.errors.length ? 'Fix what stops a save first' : run ? `Waiting for the ${Format.screenMediaNoun(run.role, run.source?.kind ?? '', s?.short ?? '')} to finish preparing` : ''
  const unsaved = dirty || mode !== 'edit'
  return { unsaved, dirty, mode, block, saving: e.state === 'saving' || e.saveWaiting, can: !!v && unsaved && !block && e.state !== 'saving', applies: mode === 'edit' && v?.saved?.active === true && a.engine.power('lights') === 'on', undo: e.canUndo, redo: e.canRedo, auto: v?.auto === true, conflict: v?.conflict === true, open: !!v }
}, alike)
export type Saving = ReturnType<typeof useSaving>

export const savedLine = (s: Saving) => (!s.open ? '' : s.saving ? 'Saving…' : s.unsaved ? (s.mode === 'edit' ? 'Changed, not saved yet' : 'New, not saved yet') : 'Saved')
export const UndoRedo = ({ s }: { s: Saving }) => (
  <>
    <IconButton icon={ArrowUUpLeft} label="Undo" tip="Undo  Ctrl Z" disabled={!s.undo} onClick={() => app.editor.undo()} />
    <IconButton icon={ArrowUUpRight} label="Redo" tip="Redo  Ctrl Shift Z" disabled={!s.redo} onClick={() => app.editor.redo()} />
  </>
)
export const SaveButton = ({ s }: { s: Saving }) => <Button kind="primary" disabled={!s.can} tip={s.block || (s.applies ? 'Saves it and puts it on the case' : '')} onClick={() => app.ui.save()}>{s.applies ? 'Save and apply' : 'Save'}</Button>
