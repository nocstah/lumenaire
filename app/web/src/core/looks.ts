import type { App } from './app'
import { reply } from './api'
import type { Screen, ScreensView, View } from './types'

/** No answer: busy, too late, or nobody there. */
const AWAY = [-1, 75, 124, 125, 126, 127]
/** Is a small picture of this screen still being made? */
export const waits = (s: Screen) => [s.media, ...(s.clips?.items ?? [])].some((m) => m?.thumb_state === 'pending')

/** How saved themes look: read when somebody looks at one, and kept. */
export class Looks {
  views: Record<string, View | null> = {}
  screens: Record<string, ScreensView> = {}
  /** The engine can't say what these have on their screens. */
  readonly noScreens = new Set<string>()
  private asked = new Set<string>()
  private line: string[] = []
  private must = new Set<string>()
  private reading = 0
  constructor(private app: App) {}

  /** Two at a time, the last one asked for first: whoever runs through the gallery with the arrow keys
   *  doesn't wait for every theme on the way. `must`: also when nobody looks at it. */
  want(name: string, must = false) {
    if (!name || this.asked.has(name) || this.app.engine.minor < 2) return
    this.line = [...this.line.filter((n) => n !== name), name]
    if (must) this.must.add(name)
    void this.next()
  }
  private async next() {
    if (this.reading >= 2) return
    const name = this.line.pop()
    if (!name) return
    if (!this.must.delete(name) && ![this.app.ui.selected, this.app.screensTheme].includes(name)) { void this.next(); return }
    this.asked.add(name)
    this.reading += 1
    await Promise.all([this.read(name), ...(this.app.engine.minor >= 3 ? [this.readScreens(name)] : [])])
    this.reading -= 1
    void this.next()
  }
  private async read(name: string) {
    await this.app.editor.settled(name)            // the editor let go of it a moment ago: not as it is halfway
    const a = await this.app.link.run(['theme', 'show', name, '--json']), v = reply(a.out)
    // No answer says nothing about the theme: it stays as it was seen last, and is asked for again.
    if (AWAY.includes(a.code)) { this.asked.delete(name); return }
    this.views = { ...this.views, [name]: a.code === 0 && v?.theme ? v : null }
    // One the engine can't show in parts says nothing about the case either: any other does.
    if (!this.views[name] && !this.app.roles.length) { const other = this.app.engine.themes.find((t) => this.views[t.name] === undefined && t.editable !== false); if (other) this.want(other.name, true) }
    this.app.changed()
  }
  private async readScreens(name: string) {
    await this.app.editor.settled(name)
    const a = await this.app.link.run(['theme', 'screens', name, '--json']), v = reply(a.out)
    if (AWAY.includes(a.code)) { this.asked.delete(name); return }
    if (a.code !== 0 || !Array.isArray(v?.screens)) this.noScreens.add(name)
    else { this.noScreens.delete(name); this.screens = { ...this.screens, [name]: v } }
    this.app.changed()
  }
  /** The themes may have changed: what is on show is read again, the rest when it is next looked at. */
  stale() {
    this.asked.clear()
    if (this.app.ui.selected) this.want(this.app.ui.selected)
  }
  /** New small pictures are there. */
  pictures() {
    const n = this.app.ui.selected, v = this.screens[n]
    if (v?.screens.some(waits)) void this.readScreens(n)
  }
}
