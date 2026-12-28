import type { Leds } from '../leds'
import type { CasePlan } from '../plan'

export const ROWS = 28
/** How much of each LED's light falls on each height of the page's edge, which stands beside the case. */
export function reach(plan: CasePlan, edge = plan.w + 64): Float32Array[] {
  return plan.lines.map((l) => {
    const w = new Float32Array(l.n * ROWS)
    for (let j = 0; j < l.n; j++) for (let r = 0; r < ROWS; r++) {
      const dx = edge - l.at[j * 4], dy = l.at[j * 4 + 1] - plan.h * (-0.14 + (1.32 * (r + 0.5)) / ROWS)
      w[j * ROWS + r] = 260 / (dx * dx + dy * dy * 1.6 + 700)
    }
    return w
  })
}
/** The light of the case on the edge of the page beside it: a column of `ROWS` colours, each as strong as it is bright. */
export class Spill {
  readonly canvas = document.createElement('canvas')
  private x: CanvasRenderingContext2D
  private img: ImageData
  private to: Float32Array[]
  private sum = new Float32Array(ROWS * 3)
  constructor(plan: CasePlan) {
    Object.assign(this.canvas, { width: 1, height: ROWS, className: 'spill' })
    this.canvas.setAttribute('aria-hidden', 'true')
    this.x = this.canvas.getContext('2d')!; this.img = this.x.createImageData(1, ROWS); this.to = reach(plan)
  }
  draw(leds: Leds) {
    const s = this.sum.fill(0), d = this.img.data
    leds.now.forEach((c, i) => {
      const w = this.to[i], k = leds.crest[i]
      for (let j = 0; j < k.length; j++) {
        const r = c[j * 3] * k[j], g = c[j * 3 + 1] * k[j], b = c[j * 3 + 2] * k[j]
        if (r + g + b < 6) continue
        for (let q = 0; q < ROWS; q++) { const f = w[j * ROWS + q]; s[q * 3] += r * f; s[q * 3 + 1] += g * f; s[q * 3 + 2] += b * f }
      }
    })
    for (let q = 0; q < ROWS; q++) {
      const m = Math.max(s[q * 3], s[q * 3 + 1], s[q * 3 + 2], 1e-3)
      for (let e = 0; e < 3; e++) d[q * 4 + e] = (s[q * 3 + e] / m) * 255
      d[q * 4 + 3] = 255 * (1 - Math.exp(-m / 620))
    }
    this.x.putImageData(this.img, 0, 0)
  }
}
