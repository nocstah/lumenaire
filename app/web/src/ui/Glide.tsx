import { useEffect, useLayoutEffect, useRef, type RefObject } from 'react'

interface Box { x: number; y: number; w: number; h: number }
const LAST = new Map<string, Box>()
/** The arrow keys go fast: what they move is there at once. */
const byKey = () => !!document.activeElement?.matches(':focus-visible')

/** The mark on what is chosen. It lies in a box with the choices (which has a position of its own) and glides to the one that matches `on`.
 *  `also` is what can move them about; with `keep` it comes from where it was on the page before. */
export function Glide({ on, at, also = '', className, keep }: { on: string; at: string; also?: string; className: string; keep?: string }) {
  const ref = useRef<HTMLElement>(null), there = useRef(false)
  const put = useRef((glide: boolean) => {
    const me = ref.current, box = me?.parentElement, to = box?.querySelector(on)
    if (!me || !box) return
    me.style.opacity = to ? '1' : '0'
    if (!to) { there.current = false; return }
    const a = box.getBoundingClientRect(), b = to.getBoundingClientRect(), p = { x: b.x - a.x - box.clientLeft + box.scrollLeft, y: b.y - a.y - box.clientTop + box.scrollTop, w: b.width, h: b.height }
    const go = (q: Box, soft: boolean) => {
      me.style.transition = soft ? '' : 'none'
      Object.assign(me.style, { translate: `${q.x}px ${q.y}px`, width: `${q.w}px`, height: `${q.h}px` })
      if (!soft) { void me.offsetWidth; me.style.transition = '' }
    }
    const from = !there.current && keep ? LAST.get(keep) : undefined
    if (from) go(from, false)
    go(p, (there.current || !!from) && glide && !byKey())
    there.current = true
    if (keep) LAST.set(keep, p)
  })
  useLayoutEffect(() => { put.current(true) }, [at])
  useLayoutEffect(() => { put.current(false) }, [also])
  useEffect(() => {
    let first = true
    const o = new ResizeObserver(() => { if (first) first = false; else put.current(false) })
    o.observe(ref.current!.parentElement!)
    void document.fonts?.ready.then(() => put.current(true))
    return () => o.disconnect()
  }, [])
  return <i ref={ref} className={`glide ${className}`} aria-hidden />
}

/** What is left of a list when it is searched, or has another order, moves to its new place, and what comes back fades in. `key` says which ones there are. */
export function useSettle(box: RefObject<HTMLElement | null>, what: string, key: string) {
  const was = useRef<Map<Element, Box> | null>(null)
  const see = () => {
    const a = box.current!, r = a.getBoundingClientRect(), all = new Map<Element, Box>()
    for (const e of a.querySelectorAll(what)) { const b = e.getBoundingClientRect(); all.set(e, { x: b.x - r.x, y: b.y - r.y + a.scrollTop, w: b.width, h: b.height }) }
    return all
  }
  useLayoutEffect(() => {
    const old = was.current, now = see()
    was.current = now
    if (!old?.size || matchMedia('(prefers-reduced-motion: reduce)').matches) return
    const how = { duration: 280, easing: 'cubic-bezier(.22, 1, .36, 1)' }
    for (const [e, b] of now) {
      const a = old.get(e)
      if (!a) e.animate([{ opacity: 0, scale: 0.97 }, { opacity: 1, scale: 1 }], how)
      else {
        const x = a.x - b.x, y = a.y - b.y
        if (Math.abs(x) + Math.abs(y) < 1) continue
        // Along its row, or up or down by less than a row, it moves. Into another row it comes in like the next word of a text, instead of flying across the others.
        if (Math.abs(y) < 1 || (Math.abs(x) < 1 && Math.abs(y) < b.h * 0.9)) e.animate([{ translate: `${x}px ${y}px` }, { translate: '0 0' }], how)
        else e.animate([{ opacity: 0, translate: `${y > 0 ? 26 : -26}px 0` }, { opacity: 1, translate: '0 0' }], how)
      }
    }
  }, [key])
  useEffect(() => {
    const o = new ResizeObserver(() => { was.current = see() })
    o.observe(box.current!)
    return () => o.disconnect()
  }, [])
}
