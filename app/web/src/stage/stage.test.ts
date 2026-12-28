import { describe, expect, it } from 'vitest'
import { made, until } from '../fake/engine'
import type { Json, ScreensView } from '../core/types'
import { mediaOf } from './Stage'

const clip = (n: string, thumb_state = 'pending'): Json => ({ rel: `media/pump/${n}.mp4`, abs: `/t/${n}.mp4`, thumb: `/thumbs/${n}.webp`, thumb_state })
const view = (name: string, ...items: Json[]) => ({ name, screens: [{ role: 'screen.pump', entry: { type: 'video' }, media: items[0] ?? null, clips: { items } }] }) as unknown as ScreensView
/** The theme `other` is looked at, while the case has another one on. */
const looked = async () => {
  const m = await made(), a = m.app, other = a.engine.themes.find((t) => t.name !== a.activeTheme && t.editable !== false)!.name
  a.ui.selected = other
  return { ...m, other }
}

describe('what the pump shows in the drawing', () => {
  it('is the video of the theme that is looked at, also before its small picture is made', async () => {
    const { app, other } = await looked()
    expect(mediaOf(app, view(other, clip('a'), clip('b')), 'screen.pump')).toEqual({ src: '/t/a.mp4', poster: '', video: true })
    expect(mediaOf(app, view(other, clip('a', 'ready')), 'screen.pump')).toEqual({ src: '/t/a.mp4', poster: '/thumbs/a.webp', video: true })
  })
  it('… and black when there is nothing to show, never the picture of the theme before it', async () => {
    const { app, other } = await looked()
    expect(mediaOf(app, view(other, { ...clip('a'), abs: null }), 'screen.pump')).toBe(null)
  })
  it('waits for a theme that is still read, and is black for one that has no answer', async () => {
    const { app, engine, other } = await looked(), old = view(app.activeTheme, clip('old', 'ready'))
    app.looks.stale(); app.looks.noScreens.clear()
    expect(mediaOf(app, old, 'screen.pump')).toBe(undefined)
    engine.next[`theme screens ${other}`] = { code: 1, out: '{"error":"broken"}', err: '' }
    app.looks.stale()
    await until(() => app.looks.noScreens.has(other))
    expect(mediaOf(app, old, 'screen.pump')).toBe(null)
  })
  it('is read again until the picture of every clip is there', async () => {
    const { app, engine, other } = await looked(), asked = () => engine.ran.filter((r) => r.join(' ').startsWith(`theme screens ${other}`)).length
    app.looks.screens[other] = view(other, clip('a', 'ready'), clip('b'))
    const was = asked(); app.looks.pictures()
    await until(() => asked() === was + 1)
    app.looks.screens[other] = view(other, clip('a', 'ready'), clip('b', 'ready'))
    app.looks.pictures(); await new Promise((r) => setTimeout(r, 30))
    expect(asked()).toBe(was + 1)
  })
})
