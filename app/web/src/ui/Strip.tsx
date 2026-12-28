import * as Effects from '@js/Effects.js'
import { useEffect, useRef } from 'react'
import type { Hex } from '../core/types'

/** `row`: every LED by itself, instead of what the colours make. */
export interface StripLight { effect?: string; colors: Hex[]; row?: Hex[]; floor?: number; spread?: number; reverse?: boolean; blend?: string; offset?: number; period?: number }
const all = new Set<() => void>()
let frame = 0, last = 0
// One clock for every strip on the page, and none when there is nothing to move.
const tick = (ms: number) => { frame = requestAnimationFrame(tick); if (ms - last < 45) return; last = ms; for (const f of all) f() }
const still = () => matchMedia('(prefers-reduced-motion: reduce)').matches
const hash = (c: string) => (c[0] === '#' ? c : `#${c}`)
/** LEDs that are not lit. */
export const DARK: StripLight = { colors: ['2b2a34'] }
/** A few colours side by side, each over its share of the LEDs. */
export const blocks = (colors: Hex[], n: number): Hex[] => Array.from({ length: n }, (_, i) => colors[Math.floor((i * colors.length) / n)] ?? '2b2a34')

/** The row as one small picture, to be drawn large and soft: light behind frosted plastic. */
let small: HTMLCanvasElement | null = null
function soft(row: string[]) {
  // One that the graphics card has lost draws nothing until it is given back: take a new one.
  if (!small || small.getContext('2d')!.isContextLost?.()) small = document.createElement('canvas')
  small.width = row.length; small.height = 1
  const x = small.getContext('2d')!
  row.forEach((c, i) => { x.fillStyle = hash(c); x.fillRect(i, 0, 1, 1) })
  return small
}
/** A run of LEDs that does what the light will do on the case. `lit`: in a dark channel that takes on their light; `edge`: along the bottom of a picture, shining up into it. */
export function Strip({ light, n = 30, quick, lit, edge, className = '' }: { light: StripLight; n?: number; quick?: boolean; lit?: boolean; edge?: boolean; className?: string }) {
  const ref = useRef<HTMLCanvasElement>(null), now = useRef(light)
  now.current = light
  const moving = !!light.effect && !still()
  const draw = useRef(() => {
    const c = ref.current, l = now.current
    if (!c || !c.clientWidth) return
    const r = Math.min(2, devicePixelRatio || 1), w = Math.round(c.clientWidth * r), h = Math.round(c.clientHeight * r)
    if (c.width !== w || c.height !== h) { c.width = w; c.height = h }
    const period = quick ? Math.min(l.period || 30, 14) : l.period || 30
    const row: string[] = l.row ?? (l.effect ? Effects.strip(l, n, still() ? 0.2 : Effects.phase(performance.now(), period)) : l.colors.length > 1 ? Effects.gradient(l.colors, n, false, l.reverse, l.blend) : Array(n).fill(l.colors[0] ?? '000000'))
    const x = c.getContext('2d')!, cell = w / row.length, gap = Math.max(1, cell * 0.16)
    x.clearRect(0, 0, w, h)
    if (lit || edge) {
      const m = x.createLinearGradient(0, 0, 0, h)
      for (const [at, a] of edge ? [[0, 0], [0.55, 0.16], [1, 0.8]] : [[0, 0.2], [0.5, 0.66], [1, 0.2]]) m.addColorStop(at, `rgb(0 0 0 / ${a})`)
      x.imageSmoothingQuality = 'high'
      x.drawImage(soft(row), 0, 0, w, h)
      x.globalCompositeOperation = 'destination-in'; x.fillStyle = m; x.fillRect(0, 0, w, h)
      x.globalCompositeOperation = 'source-over'
    }
    const led = edge ? 3 * r : lit ? Math.max(4 * r, h * 0.3) : h, top = edge ? h - led : (h - led) / 2, round = edge ? 0 : Math.min(led / 2, cell * 0.3)
    // Each in its own colour and no brighter: adding light to it would turn blue into cyan.
    row.forEach((col, i) => { x.fillStyle = hash(col); x.beginPath(); x.roundRect(i * cell + gap / 2, top, cell - gap, led, round); x.fill() })
  })
  useEffect(() => { draw.current() }, [light])
  useEffect(() => {
    const f = draw.current, c = ref.current!, o = new ResizeObserver(f)
    o.observe(c)
    // A graphics card that starts over hands back an empty picture, and a still strip would stay that way.
    c.addEventListener('contextrestored', f)
    const stop = () => { o.disconnect(); c.removeEventListener('contextrestored', f) }
    if (!moving) return stop
    all.add(f)
    if (all.size === 1) frame = requestAnimationFrame(tick)
    return () => { stop(); all.delete(f); if (!all.size) cancelAnimationFrame(frame) }
  }, [moving])
  return <canvas ref={ref} className={`strip${lit ? ' lit' : ''}${edge ? ' edge' : ''} ${className}`} aria-hidden />
}
