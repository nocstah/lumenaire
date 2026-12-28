/* What plays on the seven screens of the case: a painting with something falling in it, or a small scene
   drawn in a theme's own colours. Each screen gets a cut of its own, and the long one the time as well. */

export type Kind = 'painting' | 'ridges' | 'rain' | 'curtains' | 'embers' | 'swell'
export interface Art { kind: Kind; id: string; colours: string[]; bg: string; falls?: 'petals' | 'ash' }
export interface Glass { role: string; kind: 'fan' | 'pump' | 'main'; w: number; h: number; seed: number }
type Ctx = CanvasRenderingContext2D
type RGB = [number, number, number]
/** Draws one moment, in seconds. */
export type Play = (c: Ctx, t: number) => void

const rgb = (h: string): RGB => [0, 2, 4].map((i) => parseInt(h.replace('#', '').slice(i, i + 2), 16)) as RGB
const mix = (a: RGB, b: RGB, t: number): RGB => [0, 1, 2].map((i) => a[i] + (b[i] - a[i]) * t) as RGB
const css = (c: RGB, a = 1) => `rgb(${c.map(Math.round).join(' ')} / ${a})`
const BLACK: RGB = [0, 0, 0], WHITE: RGB = [255, 255, 255]
const TAU = Math.PI * 2
/** The same "random" row of numbers for the same screen, every time. */
function dice(seed: number) { let s = (seed * 2654435761) >>> 0 || 1; return () => { s ^= s << 13; s >>>= 0; s ^= s >>> 17; s ^= s << 5; s >>>= 0; return s / 4294967296 } }
const pip = (n: number) => { let v = Math.imul(n, 374761393); v = Math.imul(v ^ (v >>> 13), 1274126177); return ((v ^ (v >>> 16)) >>> 0) / 4294967296 }
/** A smooth line through random heights, 0 to 1. */
const noise = (x: number) => { const i = Math.floor(x), f = x - i, k = f * f * (3 - 2 * f); return pip(i) * (1 - k) + pip(i + 1) * k }
function sheet(w: number, h: number, draw: (c: Ctx) => void) { const c = document.createElement('canvas'); c.width = Math.ceil(w); c.height = Math.ceil(h); draw(c.getContext('2d')!); return c }
const sky = (c: Ctx, w: number, h: number, stops: [number, RGB][]) => { const g = c.createLinearGradient(0, 0, 0, h); for (const [at, k] of stops) g.addColorStop(at, css(k)); c.fillStyle = g; c.fillRect(0, 0, w, h) }
const glow = (c: Ctx, x: number, y: number, r: number, k: RGB, a: number) => { const g = c.createRadialGradient(x, y, 0, x, y, r); g.addColorStop(0, css(k, a)); g.addColorStop(.4, css(k, a * .34)); g.addColorStop(1, css(k, 0)); c.fillStyle = g; c.fillRect(x - r, y - r, r * 2, r * 2) }
const hills = (r: () => number) => { const w = [0, 1, 2, 3].map((i) => [r() * TAU, (1.1 + r() * .9) * 1.9 ** i, .5 ** i]); return (x: number) => w.reduce((s, [p, f, a]) => s + Math.sin(x * f + p) * a, 0) / 1.9 }

// ---- pictures
const loaded = new Map<string, Promise<HTMLImageElement>>()
const picture = (src: string) => { let p = loaded.get(src); if (!p) loaded.set(src, (p = new Promise((ok, no) => { const i = new Image(); i.onload = () => ok(i); i.onerror = no; i.src = src }))); return p }

function petal(c: Ctx, s: number) { c.beginPath(); c.moveTo(0, -s); c.bezierCurveTo(s * .9, -s * .7, s * .7, s * .6, s * .12, s); c.lineTo(0, s * .74); c.lineTo(-s * .12, s); c.bezierCurveTo(-s * .7, s * .6, -s * .9, -s * .7, 0, -s); c.fill() }
function falling(q: Glass, what: 'petals' | 'ash'): Play {
  const r = dice(q.seed + 77), n = Math.round((q.w * q.h) / (what === 'ash' ? 15000 : 42000)) + (what === 'ash' ? 3 : 2), big = q.kind === 'fan' ? 1.3 : 1
  const all = Array.from({ length: n }, () => ({ x: r(), y: r(), s: (what === 'ash' ? .9 + r() * 1.7 : 3.4 + r() * 5) * big, v: .035 + r() * .05, sway: .01 + r() * .03, p: r() * TAU, spin: (r() - .5) * 2.6, k: r() }))
  return (c, t) => {
    for (const f of all) {
      const x = ((((f.x - t * f.v * .55) % 1.1) + 1.1) % 1.1 - .05) * q.w + Math.sin(t * .8 + f.p) * f.sway * q.w, y = ((f.y + t * f.v * (q.kind === 'main' ? 1.8 : 1)) % 1.16 - .08) * q.h
      c.save(); c.translate(x, y); c.rotate(f.p + t * f.spin); c.scale(1, .35 + .65 * Math.abs(Math.sin(t * .9 + f.p)))
      c.fillStyle = what === 'ash' ? css([255, 190 + f.k * 50, 170], .35 + f.k * .4) : css(mix([226, 128, 166], [246, 190, 210], f.k), .85)
      if (what === 'ash') c.fillRect(-f.s, -f.s * .6, f.s * 2, f.s * 1.2); else petal(c, f.s)
      c.restore()
    }
  }
}
async function painting(a: Art, q: Glass): Promise<Play> {
  const i = await picture(`/art/${a.id}-${q.kind === 'fan' ? 'fans' : q.kind}.webp`), fan = q.kind === 'fan' ? Number(q.role.slice(-1)) - 1 : 0, sw = q.kind === 'fan' ? 200 : i.naturalWidth, sh = i.naturalHeight, fall = falling(q, a.falls ?? 'petals')
  return (c, t) => {
    // It breathes a little, so that it is never quite a photograph.
    const k = 1.05 + .035 * Math.sin(t * .11 + q.seed), dx = Math.sin(t * .07 + q.seed * 2) * .018 * q.w
    c.drawImage(i, fan * 200, 0, sw, sh, q.w / 2 - (q.w * k) / 2 + dx, q.h / 2 - (q.h * k) / 2, q.w * k, q.h * k)
    fall(c, t)
  }
}

// ---- scenes in a theme's own colours
function ridges(a: Art, q: Glass, moon = .175): Play {
  const r = dice(q.seed + 3), [one, two] = a.colours.map(rgb), bg = rgb(a.bg), dark = mix(bg, BLACK, .45), pale = mix(one, WHITE, .5), near = q.kind === 'fan', x = q.w * (near ? .32 + r() * .4 : .7), y = q.h * (near ? .27 + r() * .05 : .31), R = q.h * (near ? .14 + r() * .04 : moon)
  const back = sheet(q.w, q.h, (c) => { sky(c, q.w, q.h, [[0, dark], [.45, mix(bg, two, .22)], [.8, mix(bg, one, .55)], [1, mix(bg, one, .3)]]); glow(c, x, y, R * 4.2, one, .6); c.fillStyle = css(pale); c.beginPath(); c.arc(x, y, R, 0, TAU); c.fill() })
  const rows = [0, 1, 2, 3].map((i) => {
    const f = hills(r), base = q.h * (.66 + i * .09), tall = q.h * (.14 - i * .018), k = mix(mix(bg, one, .42), mix(dark, BLACK, .35), (i + .4) / 3.4)
    return sheet(q.w * 1.16, q.h, (c) => { const g = c.createLinearGradient(0, base - tall, 0, q.h); g.addColorStop(0, css(mix(k, two, .16))); g.addColorStop(1, css(k)); c.fillStyle = g; c.beginPath(); c.moveTo(0, q.h); for (let p = 0; p <= q.w * 1.16; p += 4) c.lineTo(p, base - f((p / q.h) * .8) * tall); c.lineTo(q.w * 1.16, q.h); c.fill() })
  })
  return (c, t) => { c.drawImage(back, 0, 0); rows.forEach((s, i) => c.drawImage(s, -q.w * .08 + Math.sin(t * .09 + q.seed) * q.w * .02 * (i + 1), 0)) }
}
/** The same hills as one still picture. */
export const hillside = (a: Art, w: number, h: number) => sheet(w, h, (c) => ridges(a, { role: '', kind: 'main', w, h, seed: 5 }, .115)(c, 0))
function rain(a: Art, q: Glass): Play {
  const r = dice(q.seed + 9), [one, two, three] = a.colours.map(rgb), night: RGB = mix(rgb(a.bg), BLACK, .55), warm: RGB = [255, 196, 130], street = q.h * .66
  const back = sheet(q.w, q.h, (c) => {
    sky(c, q.w, q.h, [[0, mix(night, two, .06)], [.55, mix(night, two, .30)], [.66, mix(night, one, .26)], [1, mix(night, BLACK, .4)]])
    for (let d = 0; d < 3; d++) for (let x = -10; x < q.w; ) {
      const w = q.h * (.12 + r() * .16) * (1 + d * .35), h = q.h * (.26 + r() * .44) * (1 - d * .12), k = mix(mix(night, two, .20 - d * .06), BLACK, d * .28)
      c.fillStyle = css(k); c.fillRect(x, street - h, w, h)
      const lamp = r() < .5 ? warm : (three ?? two)
      for (let y = street - h + 6; y < street - 5; y += 8) for (let i = x + 5; i < x + w - 5; i += 7) if (r() < .13) { c.fillStyle = css(lamp, .2 + r() * .55); c.fillRect(i, y, 3, 4) }
      x += w + r() * 5
    }
    // A few tall signs, and what the wet street makes of them.
    // On the long screen they begin where the clock ends.
    const n = q.kind === 'main' ? 6 : q.kind === 'pump' ? 4 : 2, from = q.kind === 'main' ? .4 : 0
    for (let i = 0; i < n; i++) {
      const x = q.w * (from + (1 - from) * ((i + .25 + r() * .5) / n)), w = q.h * (.035 + r() * .035), h = q.h * (.16 + r() * .22), y = street - h - q.h * (.06 + r() * .16), k = [one, two, one, three ?? two][i % 4]
      glow(c, x, y + h / 2, h * 1.15, k, .5); c.fillStyle = css(mix(k, WHITE, .5)); c.beginPath(); c.roundRect(x - w / 2, y, w, h, w * .3); c.fill()
      c.fillStyle = css(mix(k, BLACK, .45)); for (let j = 0; j < 4; j++) c.fillRect(x - w * .26, y + h * (.12 + j * .21), w * .52, h * .11)
      const g = c.createLinearGradient(0, street, 0, q.h); g.addColorStop(0, css(k, .62)); g.addColorStop(1, css(k, 0)); c.fillStyle = g
      for (let j = 0; j < 9; j++) { const wide = w * (1 + r() * 1.6), at = street + (q.h - street) * (j / 9); c.globalAlpha = .4 + r() * .6; c.fillRect(x - wide / 2 + (r() - .5) * w, at, wide, (q.h - street) / 13) }
      c.globalAlpha = 1
    }
  })
  const n = Math.round(q.w / 9) + 14, drops = Array.from({ length: n }, () => ({ x: r() * 1.1, y: r(), v: 1.1 + r() * 1.3, l: .08 + r() * .16, a: .08 + r() * .2 }))
  return (c, t) => { c.drawImage(back, 0, 0); c.lineWidth = q.kind === 'fan' ? 1.4 : 1.2; for (const d of drops) { const y = ((d.y + t * d.v) % 1.3 - .2) * q.h, x = d.x * q.w - y * .12; c.strokeStyle = `rgb(215 228 255 / ${d.a})`; c.beginPath(); c.moveTo(x, y); c.lineTo(x - d.l * q.h * .12, y + d.l * q.h); c.stroke() } }
}
function curtains(a: Art, q: Glass): Play {
  const r = dice(q.seed + 21), cs = a.colours.map(rgb), night = mix(rgb(a.bg), BLACK, .5), step = 4, land = hills(r)
  const strips = cs.map((k) => sheet(1, 128, (c) => { const g = c.createLinearGradient(0, 0, 0, 128); g.addColorStop(0, css(k, 0)); g.addColorStop(.55, css(k, .34)); g.addColorStop(.86, css(mix(k, WHITE, .25), .85)); g.addColorStop(1, css(k, 0)); c.fillStyle = g; c.fillRect(0, 0, 1, 128) }))
  const back = sheet(q.w, q.h, (c) => { sky(c, q.w, q.h, [[0, mix(night, BLACK, .3)], [1, mix(night, cs[0], .2)]]); for (let i = 0; i < q.w / 5; i++) { c.fillStyle = `rgb(255 255 255 / ${.15 + r() * .6})`; c.fillRect(r() * q.w, r() * q.h * .8, 1.3, 1.3) } })
  const front = sheet(q.w, q.h, (c) => { c.fillStyle = css(mix(night, BLACK, .72)); c.beginPath(); c.moveTo(0, q.h); for (let x = 0; x <= q.w; x += 3) c.lineTo(x, q.h * .88 - land((x / q.h) * 1.4) * q.h * .07 - Math.abs(Math.sin(x * .7)) * 2.4); c.lineTo(q.w, q.h); c.fill() })
  return (c, t) => {
    c.drawImage(back, 0, 0); c.globalCompositeOperation = 'lighter'
    strips.forEach((s, i) => { for (let x = 0; x < q.w; x += step) {
      const u = x / q.h, k = i * 31 + q.seed * 7, w = noise(u * .8 + t * .05 + k) - .5, sheetOf = noise(u * .55 - t * .06 + k + 90), rays = noise(u * 9 + t * .35 + k) * .6 + noise(u * 23 - t * .5 + k) * .4
      const foot = q.h * (.66 + i * .05 + w * .34), h = q.h * (.40 + .5 * noise(u * 1.4 + t * .09 + k + 40)), l = Math.max(0, sheetOf * 1.9 - .55) * (.25 + .95 * rays)
      if (l > .03) { c.globalAlpha = Math.min(1, l); c.drawImage(s, x, foot - h, step, h) }
    } })
    c.globalAlpha = 1; c.globalCompositeOperation = 'source-over'; c.drawImage(front, 0, 0)
  }
}
function embers(a: Art, q: Glass): Play {
  const r = dice(q.seed + 31), [one, two, three] = a.colours.map(rgb), hot = mix(three ?? one, [255, 220, 150], .5)
  const bed = Array.from({ length: Math.round(q.w / 15) + 8 }, () => ({ x: r() * q.w, y: q.h * (.80 + r() * .24), s: q.h * (.07 + r() * .10), p: r() * TAU, k: r() }))
  const dot = sheet(32, 32, (c) => { glow(c, 16, 16, 16, hot, 1) }), warm = sheet(q.w, q.h, (c) => { sky(c, q.w, q.h, [[0, [7, 3, 3]], [.5, mix([7, 3, 3], two, .18)], [1, mix([10, 3, 2], one, .5)]]) })
  const up = Array.from({ length: Math.round(q.w / 16) + 8 }, () => ({ x: r(), y: r(), v: .05 + r() * .12, s: 1.6 + r() * 3.4, p: r() * TAU }))
  return (c, t) => {
    c.drawImage(warm, 0, 0)
    for (const b of bed) { const l = .35 + .65 * (.5 + .5 * Math.sin(t * (.5 + b.k * .7) + b.p)) ** 2; c.fillStyle = css(mix([30, 8, 5], mix(two, one, b.k), l)); c.beginPath(); c.moveTo(b.x - b.s, b.y + b.s); c.lineTo(b.x - b.s * .7, b.y - b.s * .3); c.lineTo(b.x + b.s * .1, b.y - b.s * .62); c.lineTo(b.x + b.s * .86, b.y - b.s * .1); c.lineTo(b.x + b.s, b.y + b.s); c.fill() }
    c.globalCompositeOperation = 'lighter'
    for (const e of up) { const y = 1 - ((e.y + t * e.v) % 1), x = e.x * q.w + Math.sin(t * .9 + e.p + y * 5) * q.h * .05, s = e.s * (1 + y) * 2.2; c.globalAlpha = Math.min(1, y * 1.6) * (.55 + .45 * Math.sin(t * 5 + e.p)); c.drawImage(dot, x - s, y * q.h * .94 - s, s * 2, s * 2) }
    c.globalAlpha = 1; c.globalCompositeOperation = 'source-over'
  }
}
function swell(a: Art, q: Glass): Play {
  const cs = a.colours.map(rgb), night = mix(rgb(a.bg), BLACK, .4), rows = 7, back = sheet(q.w, q.h, (c) => { sky(c, q.w, q.h, [[0, night], [.5, mix(night, cs[0], .5)], [1, night]]); glow(c, q.w * .72, q.h * .3, q.h * .9, cs[2] ?? cs[0], .36) })
  return (c, t) => {
    c.drawImage(back, 0, 0)
    for (let i = 0; i < rows; i++) {
      const u = i / (rows - 1), base = q.h * (.36 + u * .6), k = mix(mix(cs[2] ?? cs[0], cs[1] ?? cs[0], u), night, .12 + u * .42)
      c.beginPath(); c.moveTo(0, q.h)
      for (let x = 0; x <= q.w + 6; x += 6) { const v = x / q.h; c.lineTo(x, base + (Math.sin(v * 2.3 + t * (.5 + u * .4) + i * 1.9 + q.seed) * .6 + Math.sin(v * 5.1 - t * .6 + i) * .22) * q.h * .055) }
      c.lineTo(q.w + 6, q.h); c.closePath(); c.fillStyle = css(k); c.fill(); c.lineWidth = 1.4; c.strokeStyle = css(mix(k, WHITE, .55), .65); c.stroke()
    }
  }
}

/** Minutes after midnight, when a section tells the time itself. */
export const hand: { at: number | null } = { at: null }
/** The time, as the long screen has it: the visitor's own. */
function clock(q: Glass, bright: boolean): Play {
  const big = Math.round(q.h * .46), small = Math.round(q.h * .115), x = q.h * .3
  return (c) => {
    const d = new Date(); if (hand.at !== null) d.setHours(0, hand.at, 0, 0)
    const at = `${String(d.getHours()).padStart(2, '0')}:${String(d.getMinutes()).padStart(2, '0')}`
    const g = c.createLinearGradient(0, 0, q.w * .46, 0); g.addColorStop(0, `rgb(0 0 0 / ${bright ? .62 : .42})`); g.addColorStop(1, 'rgb(0 0 0 / 0)'); c.fillStyle = g; c.fillRect(0, 0, q.w * .46, q.h)
    c.fillStyle = 'rgb(255 250 246 / .96)'; c.textBaseline = 'alphabetic'; c.font = `300 ${big}px "Hanken Grotesk Variable", sans-serif`; c.fillText(at, x, q.h * .58)
    c.fillStyle = 'rgb(255 250 246 / .78)'; c.font = `500 ${small}px "Hanken Grotesk Variable", sans-serif`; c.fillText(d.toLocaleDateString('en-GB', { weekday: 'long', day: 'numeric', month: 'long' }), x + q.h * .02, q.h * .78)
  }
}
export async function play(a: Art, q: Glass): Promise<Play> {
  const scene = a.kind === 'painting' ? await painting(a, q) : { ridges, rain, curtains, embers, swell }[a.kind](a, q)
  if (q.kind !== 'main') return scene
  const time = clock(q, a.id === 'tiger' || rgb(a.bg)[1] > 140)
  return (c, t) => { scene(c, t); time(c, t) }
}
