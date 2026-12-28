import { ArrowCounterClockwise } from '@phosphor-icons/react'
import { useReducedMotion } from 'motion/react'
import { useEffect, useMemo, useRef, useState } from 'react'
import { app, useApp, type App } from '../../core/app'
import { alike } from '../../core/store'
import type { ScreensView } from '../../core/types'
import { IconButton } from '../../ui/kit'
import { Leds, WAVE } from '../leds'
import type { Look } from '../look'
import type { Tones } from '../paint'
import type { CasePlan, Hit } from '../plan'
import { EMPTY, Hits, mediaOf, shown, useFocused } from '../Stage'
import { Z } from './model'
import { CaseScene } from './scene'
import { Spill } from './spill'

/** What the fans of a group do now, by the daemon's own reading. */
function speeds(a: App, plan: CasePlan): (number | null)[] {
  const all = (a.readings.telemetry?.fan_rpms ?? {}) as Record<string, number[]>, tail = (s: string) => s.split(':').slice(-6).join(':').toLowerCase()
  return plan.fans.map((f) => {
    const device = String(a.engine.profile?.roles?.[f.role]?.device ?? ''), key = Object.keys(all).find((k) => device && tail(k) === tail(device)), r = key ? all[key] : null
    return r?.length ? Number(r[Math.min(f.index, r.length - 1)]) : null
  })
}
/** The part that is worked on, as a place in the plan. */
function placeOf(plan: CasePlan, ids: string[]) {
  const all = [...plan.hits.filter((h) => ids.includes(h.id)), ...plan.screens.filter((s) => ids.includes(s.role))]
  if (!all.length) return null
  const x0 = Math.min(...all.map((b) => b.x)), y0 = Math.min(...all.map((b) => b.y)), x1 = Math.max(...all.map((b) => b.x + b.w)), y1 = Math.max(...all.map((b) => b.y + b.h))
  return { x: (x0 + x1) / 2 - plan.w / 2, y: (y0 + y1) / 2 - plan.h / 2, w: x1 - x0, h: y1 - y0 }
}

/** The case in depth. The canvas lies under everything on the left; the parts' buttons lie on it by the camera's own matrix. */
export default function Room({ plan, tone, view, box }: { plan: CasePlan; tone: Tones; view: ScreensView | null; box: { current: HTMLDivElement | null } }) {
  const host = useRef<HTMLDivElement>(null), over = useRef<HTMLDivElement>(null), scene = useRef<CaseScene | null>(null), [ready, setReady] = useState(0), [away, setAway] = useState(false)
  const focused = useFocused(), still = useReducedMotion() === true, live = useRef({ focused, still }), leds = useMemo(() => new Leds(plan), [plan])
  live.current = { focused, still }
  const part = useApp((a) => {
    const id = a.ui.page === 'screen' || a.ui.page === 'editor' ? a.ui.part : ''
    return !id ? [] : id.startsWith('@') ? (a.parts?.byId[id]?.roles ?? []) : [id]
  }, alike)
  const rpm = useApp((a) => speeds(a, plan), alike)

  useEffect(() => {
    const stage = box.current!.closest<HTMLElement>('.stage')!, canvas = document.createElement('canvas')
    canvas.setAttribute('aria-hidden', 'true'); host.current!.append(canvas)
    let s: CaseScene
    try { s = new CaseScene(canvas, plan, leds, () => app.ui.set({ flat: true })) } catch (e) { console.warn('The case is drawn flat:', e); canvas.remove(); app.ui.set({ flat: true }); return }
    const spill = new Spill(plan)
    stage.parentElement!.append(spill.canvas)
    scene.current = s; setReady((n) => n + 1)
    let ratio = Math.min(2, window.devicePixelRatio || 1), slow = 0, seen = 0
    const fit = () => {
      const a = stage.getBoundingClientRect(), b = box.current!.getBoundingClientRect(), h = host.current!
      s.resize({ w: h.clientWidth, h: h.clientHeight, ratio, box: { x: b.x - a.x, y: b.y - a.y, w: b.width, h: b.height }, head: b.y - a.y, foot: a.bottom - b.bottom })
    }
    const eyes = new ResizeObserver(fit); eyes.observe(stage); eyes.observe(box.current!); fit()

    const l = { look: EMPTY as Look, on: true, key: '', id: 0, last: 0, at: 0, from: null as null | { x: number; y: number; t: number }, tries: null as object | null, state: '', said: 0, spilt: 0, beat: 0, away: false }
    const down = (e: PointerEvent) => { l.from = stage.contains(e.target as Node) ? null : { x: e.clientX, y: e.clientY, t: performance.now() } }
    addEventListener('pointerdown', down, true)
    // Nobody at it: half the frames will do.
    let used = performance.now()
    const use = () => { used = performance.now() }
    for (const e of ['pointermove', 'keydown', 'wheel'] as const) addEventListener(e, use, { capture: true, passive: true })
    const step = (ms: number) => {
      l.id = requestAnimationFrame(step)
      const { focused, still } = live.current, a = app, t = ms / 1000, look = shown(a, a.roles), on = a.caseLit, key = a.ui.page === 'new' && a.ui.draftPalette ? 'new' : a.editor.name || a.ui.selected
      // What was tried on and then chosen comes back from the engine as the same light: nothing to show again.
      if (look !== l.look && on === l.on && key === l.key && alike(look, l.look)) Object.assign(l, { look, tries: a.ui.trying })
      if (look !== l.look || on !== l.on) {
        const other = key !== l.key || on !== l.on, tries = a.ui.trying !== l.tries, from = l.from && ms - l.from.t < 1500 ? l.from : null
        // It comes in from where you chose it, on the side of the case that is nearest to that.
        const p = from && s.under(from.x, from.y), o = p ? { x: Math.max(-40, Math.min(plan.w + 40, p.x + plan.w / 2)), y: Math.max(0, Math.min(plan.h, p.y + plan.h / 2)) } : undefined
        leds.set(look, on ? 1 : 0, l.key === '' || still ? 0 : other ? WAVE : tries ? 0.3 : 0, t, tries ? { x: plan.w + 60, y: plan.h / 2 } : o)
        Object.assign(l, { look, on, key, tries: a.ui.trying }); s.dirty = true
      }
      // Rings go out while the change is under way, and a bright one when the case has it on.
      const state = a.engine.themeState(a.ui.selected)
      if (!still && on && state === 'applying' && t - l.beat > 2.6) { leds.pulse(t, 0.4); l.beat = t }
      if (!still && on && state === 'active' && l.state === 'applying') { leds.pulse(t); l.beat = t }
      l.state = state ?? ''
      // The case answers an agent at work: a ring for each thing it did.
      const said = a.ask.items.length
      if (!still && on && a.ask.busy && said > l.said && t - l.beat > 0.7) { leds.pulse(t, 0.45); l.beat = t }
      l.said = said
      const gone = Math.min(0.1, (ms - (l.at || ms)) / 1000), busy = leds.changing(t) || s.fading || s.dirty
      const lively = !still && (focused || busy), turns = !still
      const calm = lively && !busy && ms - used > 15_000
      if (ms - l.last < (calm ? 30 : busy || lively ? 13 : 62)) return
      const moving = s.rig.step(gone, still)
      if (still && !busy && !moving) return
      if (l.last && lively && !calm && ms - l.last < 400) {
        slow += ms - l.last
        // Too much for this graphics card: fewer points, and in the end the flat drawing.
        if (++seen === 45) { const each = slow / seen; slow = seen = 0; if (each > 25 && ratio > 0.62) { ratio = Math.max(0.6, ratio * 0.78); fit() } else if (each > 48) { app.ui.set({ flat: true }); return } }
      }
      l.last = l.at = ms
      s.draw(still ? (busy ? t : 0) : t, gone, turns && gone > 0)
      over.current!.style.transform = s.css
      if (ms - l.spilt > 60 || !lively) { spill.draw(leds); l.spilt = ms }
      if (s.rig.away !== l.away) setAway((l.away = s.rig.away))
    }
    l.id = requestAnimationFrame(step)

    // ---- turning it, and going closer
    const zone = box.current!, hold = { id: -1, x: 0, y: 0, vx: 0, vy: 0, t: 0, moved: false }
    const move = (e: PointerEvent) => {
      const r = stage.getBoundingClientRect()
      if (hold.id !== e.pointerId) { s.rig.lean(((e.clientX - r.x) / r.width) * 2 - 1, ((e.clientY - r.y) / r.height) * 2 - 1); return }
      const dx = e.clientX - hold.x, dy = e.clientY - hold.y, dt = Math.max(1, e.timeStamp - hold.t) / 1000
      if (!hold.moved) { if (Math.hypot(dx, dy) < 6) return; hold.moved = true; zone.setPointerCapture(e.pointerId); zone.classList.add('turning') }
      s.rig.turn(dx * 0.0052, dy * 0.0042)
      Object.assign(hold, { x: e.clientX, y: e.clientY, t: e.timeStamp, vx: dx * 0.0052 / dt, vy: dy * 0.0042 / dt })
    }
    const press = (e: PointerEvent) => { if (e.button === 0) Object.assign(hold, { id: e.pointerId, x: e.clientX, y: e.clientY, t: e.timeStamp, vx: 0, vy: 0, moved: false }) }
    const let_ = (e: PointerEvent) => {
      if (hold.id !== e.pointerId) return
      hold.id = -1; zone.classList.remove('turning')
      if (hold.moved) { const idle = e.timeStamp - hold.t > 80; s.rig.release(idle ? 0 : hold.vx, idle ? 0 : hold.vy); addEventListener('click', stop, { capture: true, once: true }); setTimeout(() => removeEventListener('click', stop, true), 60) }
    }
    const stop = (e: Event) => { e.stopPropagation(); e.preventDefault() }
    const leave = () => s.rig.lean(0, 0)
    const wheel = (e: WheelEvent) => { e.preventDefault(); const r = stage.getBoundingClientRect(); s.rig.closer(Math.exp(-e.deltaY * (e.deltaMode ? 0.05 : 0.0016)), s.under(e.clientX - r.x, e.clientY - r.y)) }
    const twice = (e: MouseEvent) => { if (!(e.target as HTMLElement).closest('.hit')) s.rig.home() }
    stage.addEventListener('pointermove', move); zone.addEventListener('pointerdown', press); addEventListener('pointerup', let_); addEventListener('pointercancel', let_)
    stage.addEventListener('pointerleave', leave); zone.addEventListener('wheel', wheel, { passive: false }); zone.addEventListener('dblclick', twice)
    return () => {
      cancelAnimationFrame(l.id); eyes.disconnect(); removeEventListener('pointerdown', down, true)
      for (const e of ['pointermove', 'keydown', 'wheel'] as const) removeEventListener(e, use, { capture: true })
      stage.removeEventListener('pointermove', move); zone.removeEventListener('pointerdown', press); removeEventListener('pointerup', let_); removeEventListener('pointercancel', let_)
      stage.removeEventListener('pointerleave', leave); zone.removeEventListener('wheel', wheel); zone.removeEventListener('dblclick', twice)
      scene.current = null; s.dispose(); canvas.remove(); spill.canvas.remove()
    }
  }, [plan, leds, box])
  useEffect(() => { scene.current?.setTone(tone) }, [tone, ready])
  useEffect(() => { scene.current?.run(focused && !still) }, [focused, still, ready])
  useEffect(() => { if (scene.current) scene.current.rpm = rpm }, [rpm, ready])
  useEffect(() => { scene.current?.rig.focus(placeOf(plan, part)); if (scene.current) scene.current.dirty = true }, [part, plan, ready])
  return (
    <>
      <div className="room" ref={host} />
      <div className="case deep" ref={over} style={{ width: plan.w, height: plan.h }}><Hits plan={plan} k={1} lift={(h) => liftOf(plan, h)} /></div>
      {plan.screens.map((q) => <Wire key={q.role} role={q.role} view={view} scene={scene} ready={ready} still={still} />)}
      {away && <div className="turned"><IconButton icon={ArrowCounterClockwise} label="Turn the case back" onClick={() => scene.current?.rig.home()} /></div>}
    </>
  )
}
const liftOf = (p: CasePlan, h: Hit) => (p.fans.some((f) => f.role === h.id) || p.screens.some((s) => s.role === h.id && s.w < 90) ? Z.fan : h.id.startsWith('strimer') ? 10 : h.id === 'ram' ? 8 : h.id === 'gpu' ? 14 : p.pump && Math.abs(h.y - p.pump.y) < 24 && h.x > p.pump.x - 4 && h.x < p.pump.x + 24 ? Z.pump : p.strip && h.y >= p.strip.y ? Z.strip : -20)

/** What one screen plays, handed to the scene. */
function Wire({ role, view, scene, ready, still }: { role: string; view: ScreensView | null; scene: { current: CaseScene | null }; ready: number; still: boolean }) {
  const m = useApp((a) => (a.screensLit ? mediaOf(a, view, role) : null), alike)
  useEffect(() => { scene.current?.feeds.get(role)?.show(m, !still || !m?.poster) }, [m, role, scene, ready, still])
  return null
}
