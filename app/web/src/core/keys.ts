import type { App } from './app'

const typing = (e: EventTarget | null) => e instanceof HTMLElement && (e.isContentEditable || (e instanceof HTMLInputElement && !['checkbox', 'range'].includes(e.type)) || e instanceof HTMLTextAreaElement)
/** An open menu or question has its own keys, and so has an open colour picker; but a colour can be taken back there. */
const open = (what: string) => !!document.querySelector(what)

/** The keys that work anywhere in the window. */
export function keys(app: App) {
  const go = (e: KeyboardEvent) => {
    const { ui, editor } = app, k = e.key.toLowerCase(), ctrl = (e.ctrlKey || e.metaKey) && !e.altKey, writes = typing(e.target), did = (f: () => void) => { e.preventDefault(); f() }
    if (e.defaultPrevented) return
    if (ctrl && k === 's') { did(() => { if (editor.open && !ui.ask && !e.repeat) ui.save() }); return }
    if (ctrl && k === 'k') { did(() => { if (ui.finding) ui.endFind(false); else if (!open('.dialog')) ui.find() }); return }
    if (open('.menu, .dialog')) return
    if (ctrl && editor.open && !writes && (k === 'z' || k === 'y')) { did(() => (k === 'y' || e.shiftKey ? editor.redo() : editor.undo())); return }
    if (open('.popover')) return
    if (e.key === 'Escape') {
      const box = e.target as HTMLInputElement
      // An empty search box has nothing to leave: one Esc goes back.
      if (writes && !(box.id === 'search' && !box.value && ui.onBack)) { box.blur(); return }
      if (ui.onBack?.()) return
      if (ui.page === 'screen') ui.closeScreen()
      else if (ui.page === 'editor') { if (ui.part) ui.set({ part: '' }); else ui.leaveEditor() }
      else if (ui.page === 'new') ui.closeNew()
      else if (ui.page === 'ask' && editor.open && ui.cameFrom === 'editor') ui.byHand()
      return
    }
    if (writes || ctrl || e.altKey || e.metaKey) return
    // The button that was pressed last went with what it did: the arrows go on from the theme that is looked at.
    if (e.key.startsWith('Arrow') && e.target === document.body) { const card = document.querySelector<HTMLElement>('.card.on .card-main'); if (card) did(() => card.focus()) }
    if (e.key === '?') { did(() => ui.set({ help: true })); return }
    if (e.key === '/') { const s = document.getElementById('search'); if (s) did(() => s.focus()) }
    else if (ui.page === 'themes' && !e.repeat) {
      if (k === 'a') did(() => ui.go('ask'))
      else if (k === 'n') did(() => ui.startNew())
      else if (k === 'e') did(() => ui.edit(ui.selected))
      else if (k === 'd') did(() => ui.duplicate(ui.selected))
    }
  }
  addEventListener('keydown', go)
  return () => removeEventListener('keydown', go)
}
