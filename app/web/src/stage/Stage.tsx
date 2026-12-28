import { useReducedMotion } from 'motion/react'
import { lazy, Suspense, useEffect, useLayoutEffect, useMemo, useRef, useState, type KeyboardEvent } from 'react'
import * as Format from '@js/Format.js'
import { app, useApp, type App } from '../core/app'
import { alike } from '../core/store'
import type { Json, Role, Screen, ScreensView } from '../core/types'
import { cx } from '../ui/kit'
import { ideaLook, lookOf, moves, paletteLook, roughLook, tryLook, type Look } from './look'
import { Leds, WAVE } from './leds'
import { Painter, type Tones } from './paint'
import { planCase, type CasePlan, type Hit, type ScreenAt } from './plan'

/** Whether there is a graphics card for the drawing in depth. One that only pretends to be there would take the whole processor. */
let deep: boolean | null = null
function hasDepth() {
  if (deep !== null) return deep
  const g = document.createElement('canvas').getContext('webgl2'), x = g?.getExtension('WEBGL_debug_renderer_info')
  deep = !!g && !!g.getExtension('EXT_color_buffer_float') && !/swiftshader|llvmpipe|software|basic render/i.test(String(g.getParameter(x ? x.UNMASKED_RENDERER_WEBGL : g.RENDERER)))
  g?.getExtension('WEBGL_lose_context')?.loseContext()
  return deep
}
const Room = lazy(() => import('./room/Room'))

const LOOKS = new WeakMap<object, Look>()
/** What the drawing shows: the open theme with its edits, a palette being chosen, or the theme that is looked at. */
export function shown(a: App, roles: Role[]): Look {
  const { ui, editor } = a
  if (ui.page === 'new' && ui.draftPalette) return cached(ui.draftPalette, () => paletteLook(ui.draftPalette!, roles))
  if (ui.trying?.palette) return cached(ui.trying, () => ideaLook(ui.trying!, roles))
  const p = editor.view ? a.parts : a.partsOf(ui.selected)
  if (p && ui.trying && editor.view) return cached(ui.trying, () => tryLook(p, ui.trying!))
  if (p) return cached(p, () => lookOf(p))
  const t = a.engine.byName[ui.selected]
  return t ? cached(t, () => roughLook(t, roles)) : EMPTY
}
export const EMPTY: Look = {}
const cached = (key: object, make: () => Look) => { let l = LOOKS.get(key); if (!l) LOOKS.set(key, (l = make())); return l }

export const useFocused = () => {
  const [on, set] = useState(() => document.hasFocus() && !document.hidden)
  useEffect(() => {
    const f = () => set(document.hasFocus() && !document.hidden)
    for (const e of ['focus', 'blur']) window.addEventListener(e, f)
    document.addEventListener('visibilitychange', f)
    return () => { for (const e of ['focus', 'blur']) window.removeEventListener(e, f); document.removeEventListener('visibilitychange', f) }
  }, [])
  return on
}

export function Stage({ tone }: { tone: Tones }) {
  const roles = useApp((a) => a.roles), screens = useApp((a) => a.screensView)
  const layout = JSON.stringify([roles.map((r) => [r.role, r.label]), (screens?.screens ?? []).map((s) => [s.role, s.shape]), screens?.map?.groups])
  // eslint-disable-next-line react-hooks/exhaustive-deps -- the drawing follows the parts there are, not each new answer
  const plan = useMemo(() => (roles.length ? planCase(roles, screens) : null), [layout])
  const flat = useApp((a) => a.ui.flat), box = useRef<HTMLDivElement>(null)
  return (
    <div className="case-box" ref={box}>
      {plan && (flat || !hasDepth() ? <Flat plan={plan} tone={tone} view={screens} box={box} /> : <Suspense fallback={null}><Room plan={plan} tone={tone} view={screens} box={box} /></Suspense>)}
    </div>
  )
}
/** The drawing without depth, for a PC that has no graphics card for the other one, and for who likes it better. */
function Flat({ plan, tone, view, box }: { plan: CasePlan; tone: Tones; view: ScreensView | null; box: { current: HTMLDivElement | null } }) {
  const [size, setSize] = useState({ w: 0, h: 0 })
  useLayoutEffect(() => {
    const e = box.current!, see = () => setSize({ w: e.clientWidth, h: e.clientHeight }), r = new ResizeObserver(see)
    see(); r.observe(e)
    return () => r.disconnect()
  }, [box])
  const k = size.w ? Math.min(size.w / plan.w, size.h / plan.h) : 0
  return k > 0 && (
    <div className="case" style={{ width: plan.w * k, height: plan.h * k }}>
      <Light plan={plan} k={k} tone={tone} />
      {plan.screens.map((s) => <LcdView key={s.role} at={s} k={k} view={view} />)}
      <Hits plan={plan} k={k} />
    </div>
  )
}

function Light({ plan, k, tone }: { plan: CasePlan; k: number; tone: Tones }) {
  const canvas = useRef<HTMLCanvasElement>(null), painter = useMemo(() => new Painter(plan, new Leds(plan)), [plan])
  const focused = useFocused(), still = useReducedMotion() === true
  const loop = useRef({ look: EMPTY as Look, on: true, key: '', id: 0, last: 0, dirty: true })
  const ratio = Math.min(2, window.devicePixelRatio || 1)
  useEffect(() => { painter.setTone(tone); loop.current.dirty = true }, [painter, tone])
  useEffect(() => {
    const l = loop.current
    Object.assign(l, { look: EMPTY, key: '', dirty: true })
    const step = (ms: number) => {
      l.id = requestAnimationFrame(step)
      const a = app, look = shown(a, a.roles), on = a.caseLit, key = a.ui.page === 'new' && a.ui.draftPalette ? 'new' : a.editor.name || a.ui.selected
      if (look !== l.look || on !== l.on) {
        const other = key !== l.key || on !== l.on
        painter.leds.set(look, on ? 1 : 0, l.key === '' || still || !other ? 0 : WAVE, ms / 1000)
        Object.assign(l, { look, on, key, dirty: true })
      }
      const busy = painter.leds.changing(ms / 1000), rate = busy ? 16 : focused ? 41 : 82
      if (!(l.dirty || busy || (!still && on && moves(look))) || ms - l.last < rate - 4) return
      l.last = ms; l.dirty = false
      painter.draw(canvas.current!, k * ratio, still && !busy ? 0 : ms / 1000)
    }
    l.id = requestAnimationFrame(step)
    return () => cancelAnimationFrame(l.id)
  }, [painter, k, ratio, focused, still])
  return <canvas ref={canvas} className="case-light" aria-hidden />
}

export interface Shows { src: string; poster: string; video: boolean }
const file = (a: App, p?: string | null) => (p ? a.link.file(p) : '')
const ready = (a: App, m: Json) => (m.thumb_state && m.thumb_state !== 'ready' ? '' : file(a, m.thumb))
/** What a screen of the shown theme plays; null is black, undefined is not known yet. */
export function mediaOf(a: App, view: ScreensView | null, role: string): Shows | null | undefined {
  if (a.ui.page === 'new' && a.ui.draftPalette) return null
  const name = a.editor.name || a.ui.selected
  if (view?.name !== name) return a.looks.noScreens.has(name) ? null : undefined
  const s = view?.screens.find((x: Screen) => x.role === role)
  if (!s) return null
  const job = a.editor.open ? a.media.jobFor(role) : null, thumb = job ? a.media.thumbs[job.id] : ''
  if (thumb) return { src: '', poster: file(a, thumb), video: false }
  const onCase = a.ui.selected === a.activeTheme && !a.editor.open
  // Chosen while the lights are off, it is not on the screens yet: they go on with the theme before it.
  const before = onCase && a.screensTheme !== a.activeTheme && a.engine.power('lights') === 'off'
  if (s.entry !== null && !before) return plays(a, s, onCase)
  // A theme that says nothing about a screen leaves on it what is there.
  if (a.engine.power('screens') === 'off') return null
  const there = a.looks.screens[a.screensTheme]
  if (!there) return undefined
  const now = there.screens.find((x) => x.role === role && x.entry !== null)
  return now ? plays(a, now, true) : null
}
function plays(a: App, s: Screen, live: boolean): Shows | null {
  if (s.modes?.current === 'template' && s.template) return picture('', ready(a, s.template), false)
  const m = clipOf(a, s, live) ?? s.media
  if (!m?.abs && !m?.thumb) return null
  const video = (m.probe?.kind ?? m.type ?? m.kind) !== 'image' && /\.(mp4|webm|mkv|mov|gif)$/i.test(m.abs ?? '')
  return picture(file(a, m.abs), ready(a, m), video)
}
/** With nothing to show yet it is black: what was there may be another theme's. */
const picture = (src: string, poster: string, video: boolean): Shows | null => (src || poster ? { src, poster, video } : null)
/** The pump takes turns: the clip that is on now, when this is what the case shows. */
function clipOf(a: App, s: Screen, live: boolean): Json {
  const items: Json[] = s.clips?.items ?? []
  if (!items.length) return null
  const now = a.engine.status?.rotation?.find((r: Json) => /pump/i.test(r.where ?? '')) ?? null
  return items[live && now ? Math.max(0, items.findIndex((c) => c.rel?.endsWith(now.clip))) : 0]
}
const same = (a: Shows | null, b: Shows | null) => (a && (a.src || a.poster)) === (b && (b.src || b.poster))
/** One screen. What it shows stays until the next picture has loaded, and then fades over to it. */
function LcdView({ at, k, view }: { at: ScreenAt; k: number; view: ScreensView | null }) {
  const m = useApp((a) => (a.screensLit ? mediaOf(a, view, at.role) : null), alike)
  const [all, setAll] = useState<{ id: number; m: Shows | null; on: boolean }[]>([]), last = all[all.length - 1]
  if (m !== undefined && (!last || !same(last.m, m))) setAll([...all.filter((l) => l.on).slice(-1), { id: (last?.id ?? 0) + 1, m, on: !m }])
  const old = all.length > 1 && last.on
  useEffect(() => { if (old) { const t = setTimeout(() => setAll((l) => l.slice(-1)), 450); return () => clearTimeout(t) } }, [old, last?.id])
  return (
    <div className="lcd" style={{ left: at.x * k, top: at.y * k, width: at.w * k, height: at.h * k, borderRadius: at.r * k }}>
      {all.map((l) => <LcdPicture key={l.id} m={l.m} on={l.on} ready={() => setAll((x) => x.map((y) => (y.id === l.id ? { ...y, on: true } : y)))} />)}
    </div>
  )
}
function LcdPicture({ m, on, ready }: { m: Shows | null; on: boolean; ready: () => void }) {
  const focused = useFocused(), still = useReducedMotion(), ref = useRef<HTMLVideoElement>(null), [bad, setBad] = useState(false)
  // Where nothing should move, the picture of a video, or else its first frame.
  const film = !!m?.video && !bad && (!still || !m.poster), moving = film && !still
  useEffect(() => { const v = ref.current; if (v) { if (focused && moving) void v.play().catch(() => {}); else v.pause() } }, [focused, moving])
  const c = on ? 'on' : undefined, src = m?.poster || m?.src
  if (film) return <video ref={ref} className={c} src={m.src} poster={m.poster || undefined} muted loop playsInline preload="auto" autoPlay={focused && moving} onLoadedData={ready} onError={() => setBad(true)} />
  return src ? <img className={c} src={src} alt="" onLoad={ready} onError={(e) => { e.currentTarget.style.visibility = 'hidden'; ready() }} /> : <i className={c} />
}

const inPart = (id: string, part: string, roles: string[]) => part === id || (part.startsWith('@') && roles.includes(id))
/** The parts as buttons over the drawing. With `lift`, each lies as far forward as its part. */
export function Hits({ plan, k, lift }: { plan: CasePlan; k: number; lift?: (h: Hit) => number }) {
  const on = useApp((a) => a.ui.page !== 'new' && !a.editor.blockOf(a.editor.open ? '' : a.ui.selected))
  const part = useApp((a) => a.ui.part), roles = useApp((a) => (a.parts?.byId[a.ui.part]?.roles ?? []), alike), has = useApp((a) => a.hasScreensEditor)
  // The same names as in the list beside it.
  const names = useApp<Record<string, string>>((a) => {
    const p = a.parts ?? a.partsOf(a.ui.selected), screens = a.screensView?.screens ?? []
    return Object.fromEntries([...plan.hits.map((h) => [h.id, p?.byId[h.id] ? p.labelOf(h.id) : h.label]), ...plan.screens.map((s) => [s.role, Format.screenShort(screens.find((x) => x.role === s.role) ?? s.role)])])
  }, alike)
  const all: Hit[] = [...plan.hits, ...(has ? plan.screens.map((s) => ({ id: s.role, label: '', x: s.x, y: s.y, w: s.w, h: s.h, r: s.r })) : [])]
  // One stop for the Tab key, and the arrows from part to part.
  const [at, setAt] = useState(''), stop = Math.max(0, all.findIndex((h) => h.id === at))
  const keys = (e: KeyboardEvent<HTMLDivElement>) => {
    const by = { ArrowRight: 1, ArrowDown: 1, ArrowLeft: -1, ArrowUp: -1 }[e.key]
    if (!by) return
    e.preventDefault();
    (e.currentTarget.children[(stop + by + all.length) % all.length] as HTMLElement).focus()
  }
  return (
    <div className="hits" role="group" aria-label="Parts of the case" onKeyDown={keys}>
      {all.map((h, i) => (
        <button key={h.id} type="button" className={cx('hit', inPart(h.id, part, roles) && 'on')} disabled={!on} tabIndex={i === stop ? 0 : -1} aria-label={`Edit ${names[h.id]}`} onFocus={() => setAt(h.id)}
          style={{ left: h.x * k, top: h.y * k, width: h.w * k, height: h.h * k, borderRadius: h.r * k, transform: lift && `translateZ(${lift(h)}px)` }} onClick={() => app.ui.pick(h.id)}>
          <span>{names[h.id]}</span>
        </button>
      ))}
    </div>
  )
}
