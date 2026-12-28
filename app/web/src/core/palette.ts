import * as LedColor from '@js/LedColor.js'
import * as Palette from '@js/Palette.js'

type RGB = [number, number, number]
const rgb = (h: string): RGB => LedColor.rgb(h)
const hex = (c: RGB) => `#${LedColor.toHex(c)}`
const lin = (v: number) => { const u = v / 255; return u <= 0.03928 ? u / 12.92 : ((u + 0.055) / 1.055) ** 2.4 }
export const luminance = (h: string) => { const [r, g, b] = rgb(h).map(lin); return 0.2126 * r + 0.7152 * g + 0.0722 * b }
export const contrast = (a: string, b: string) => { const x = luminance(a), y = luminance(b); return (Math.max(x, y) + 0.05) / (Math.min(x, y) + 0.05) }
export const mix = (a: string, b: string, t: number) => { const x = rgb(a), y = rgb(b); return hex([0, 1, 2].map((i) => x[i] + (y[i] - x[i]) * t) as RGB) }
/** `c`, moved towards black or white until it can be read on `on`. */
function readable(c: string, on: string, least: number) {
  const to = luminance(on) > 0.18 ? '#000000' : '#ffffff'
  for (let t = 0; t <= 1; t += 0.04) { const x = mix(c, to, t); if (contrast(x, on) >= least) return x }
  return to
}
/** The desktop's own background as a dark room: its hue, hardly any light. */
function room(bg: string, value: number, most = 0.42) { const [h, s] = LedColor.hexToHsv(bg); return `#${LedColor.hsvToHex(h, Math.min(s, most), value)}` }

const FALLBACK = { background: '16161d', foreground: 'e6e3ee', accent: '8fa8ff', red: 'ff6b81', yellow: 'e9b872', mode: 'dark' }

/** The app's colours, made from the Omarchy theme's: every text colour is checked against what it stands on. */
export function appColours(toml: string): { vars: Record<string, string>; light: boolean; ground: RGB; edge: RGB } {
  const c = { ...FALLBACK, ...Palette.tomlColours(toml) } as Record<string, string>
  const bg = `#${c.background}`, light = luminance(bg) > 0.3
  const ink = readable(`#${c.foreground}`, bg, 9), towards = light ? '#000000' : '#ffffff'
  const raised = light ? mix(bg, '#ffffff', 0.55) : mix(bg, ink, 0.055), pop = light ? mix(bg, '#ffffff', 0.75) : mix(bg, ink, 0.085)
  const accent = contrast(`#${c.accent}`, bg) >= 3 ? `#${c.accent}` : readable(`#${c.accent}`, bg, 3)
  const worst = light ? mix(bg, ink, 0.1) : pop
  const ground = room(bg, 0.105), stageInk = readable(light ? '#f4f2f8' : ink, ground, 11)
  const stageAccent = readable(`#${c.accent}`, ground, 4.5)
  const on = (fill: string) => (contrast('#ffffff', fill) >= contrast('#0b0b0f', fill) ? '#ffffff' : '#0b0b0f')
  return {
    light, ground: rgb(room(bg, 0.17)), edge: rgb(stageInk),
    vars: {
      '--bg': bg, '--ink': ink, '--dim': readable(mix(ink, bg, 0.36), worst, 4.6), '--line': mix(bg, ink, light ? 0.14 : 0.13), '--line-2': mix(bg, ink, light ? 0.3 : 0.28),
      '--raised': raised, '--pop': pop, '--hover': mix(bg, ink, light ? 0.06 : 0.09), '--pick': mix(pop, ink, light ? 0.1 : 0.13), '--well': mix(bg, light ? ink : '#000000', light ? 0.05 : 0.22), '--field': light ? pop : mix(bg, '#000000', 0.22),
      '--accent': accent, '--accent-ink': readable(accent, worst, 4.6), '--on-accent': on(accent), '--accent-soft': mix(bg, accent, light ? 0.14 : 0.16),
      '--accent-up': mix(accent, towards, 0.1), '--danger': readable(`#${c.red}`, worst, 4.6), '--warn': readable(`#${c.yellow}`, worst, 4.6),
      '--s-bg': ground, '--s-ink': stageInk, '--s-dim': readable(mix(stageInk, ground, 0.4), mix(ground, stageInk, 0.1), 4.6), '--s-line': mix(ground, stageInk, 0.13), '--s-hover': mix(ground, stageInk, 0.1),
      '--s-raised': mix(ground, stageInk, 0.065), '--s-accent': stageAccent, '--s-on-accent': on(stageAccent), '--s-warn': readable(`#${c.yellow}`, ground, 5), '--s-danger': readable(`#${c.red}`, ground, 5),
    },
  }
}
export { FALLBACK }
