import { createContext, use, useEffect, useRef, useState, useSyncExternalStore, type ReactNode } from 'react'
import type { Pose, Stage, Way, Wear } from '../room/stage'

/* The page and the one case behind it. Without the case (no script, or while it loads) every section still reads. */
const Here = createContext<Stage | null>(null)
export const useStage = () => use(Here)
/** Something of the stage, kept up to date. */
export function useSeen<T extends string | boolean>(of: (s: Stage) => T, before: T): T {
  const s = useStage()
  return useSyncExternalStore(s?.subscribe ?? never, () => (s ? of(s) : before), () => before)
}
const never = () => () => {}

export function Room({ children }: { children: ReactNode }) {
  const host = useRef<HTMLDivElement>(null), probe = useRef<HTMLDivElement>(null), edge = useRef<HTMLDivElement>(null), [stage, setStage] = useState<Stage | null>(null)
  useEffect(() => {
    let s: Stage | null = null, gone = false
    // The words first, the room as soon as it is there.
    void import('../room/stage').then(async (m) => {
      await Promise.race([document.fonts.load('650 80px "Hanken Grotesk Variable"'), new Promise((r) => setTimeout(r, 1500))])
      if (gone || !host.current) return
      s = new m.Stage(host.current, probe.current!, edge.current!); setStage(s)
      if (import.meta.env.DEV) Object.assign(window, { stage: s })
      // One dark moment, and then somebody finds the switch.
      setTimeout(() => { document.documentElement.classList.add('live'); s?.light(true) }, s.quiet ? 0 : 420)
    }).catch((e: unknown) => { console.warn('The case could not be drawn:', e); document.documentElement.classList.add('plain') })
    return () => { gone = true; s?.dispose() }
  }, [])
  return (
    <Here value={stage}>
      <div className="room" ref={host} aria-hidden />
      <div className="room-edge" ref={edge} aria-hidden />
      <div className="room-probe" ref={probe} aria-hidden />
      {children}
    </Here>
  )
}
/** How far the reading of a section that stands still has come, 0 to 1. Nothing of it in a small window, where none does. */
export function useAlong(id: string, go: (t: number) => void) {
  const s = useStage(), then = useRef(go); then.current = go
  useEffect(() => {
    const e = document.getElementById(id)
    if (!e || !s) return
    const read = () => { const r = e.getBoundingClientRect(), room = r.height - innerHeight; if (s.narrow || s.quiet || !s.deep) then.current(0); else if (room > innerHeight * .3 && r.top < innerHeight && r.bottom > 0) then.current(Math.max(0, Math.min(1, -r.top / room))) }
    // Also when the window gets narrow, or the room goes away, in the middle of it.
    const on = ['scroll', 'resize'] as const, off = s.subscribe(read)
    read(); for (const e of on) addEventListener(e, read, { passive: true })
    return () => { off(); for (const e of on) removeEventListener(e, read) }
  }, [s, id])
}
/** One section: where the case stands while it is read, and what it wears. */
export function Scene({ id, wide, narrow, way, wear, className = '', label, children }: { id: string; wide: Pose; narrow: Pose; way?: Way; wear: Wear; className?: string; label: string; children: ReactNode }) {
  const s = useStage(), ref = useRef<HTMLElement>(null)
  useEffect(() => s?.section(id, ref.current!, wide, narrow, way), [s, id, wide, narrow, way])
  useEffect(() => { s?.wear(id, wear) }, [s, id, wear])
  return <section ref={ref} id={id} className={`scene ${className}`} aria-labelledby={label} data-tall={id === 'hero' || undefined}><div className="still">{children}</div></section>
}
/** A heading. On a large window it is painted on the wall, and what lights it is the case. */
export function Wall({ as: As = 'h2', id, className = '', children }: { as?: 'h1' | 'h2'; id: string; className?: string; children: ReactNode }) {
  const s = useStage(), ref = useRef<HTMLHeadingElement>(null)
  useEffect(() => s?.wall(ref.current!), [s])
  return <As id={id} ref={ref} className={`wall ${className}`}>{children}</As>
}
