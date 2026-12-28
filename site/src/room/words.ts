import { LinearFilter, LinearMipmapLinearFilter, RedFormat, Texture } from 'three'

/** A heading of the page, as paint: the browser sets it, and where it has put each word is where the paint goes. */
export class Words {
  left = 0; top = 0; w = 0; h = 0
  private pad = 0
  /** Below 1 while what it belongs to is put away. */
  said = 1
  tex: Texture | null = null
  constructor(readonly el: HTMLElement) {}

  /** False when the heading is not laid out. */
  paint(sharp: number) {
    const el = this.el, all = el.getBoundingClientRect(), css = getComputedStyle(el), size = parseFloat(css.fontSize)
    if (!all.width || css.display === 'none') { this.h = 0; return false }
    // Room round the letters, so that tails and soft edges are not cut off.
    const pad = Math.ceil(size * .3), k = Math.min(sharp, 4096 / (all.width + pad * 2))
    this.pad = pad; this.left = all.left - pad; this.top = all.top - pad; this.w = all.width + pad * 2; this.h = all.height + pad * 2
    const c = document.createElement('canvas'); c.width = Math.ceil(this.w * k); c.height = Math.ceil(this.h * k)
    const g = c.getContext('2d')!
    g.scale(k, k); g.fillStyle = '#fff'; g.font = `${css.fontWeight} ${size}px ${css.fontFamily}`; g.textBaseline = 'alphabetic'
    if ('letterSpacing' in g) g.letterSpacing = css.letterSpacing === 'normal' ? '0px' : css.letterSpacing
    const range = document.createRange(), walk = document.createTreeWalker(el, NodeFilter.SHOW_TEXT)
    for (let n = walk.nextNode(); n; n = walk.nextNode()) for (const m of (n.textContent ?? '').matchAll(/\S+/g)) {
      range.setStart(n, m.index); range.setEnd(n, m.index + m[0].length)
      const r = range.getBoundingClientRect(), it = g.measureText(m[0]), up = it.fontBoundingBoxAscent, down = it.fontBoundingBoxDescent
      g.save(); g.translate(r.left - all.left + pad, r.top - all.top + pad + (r.height - up - down) / 2 + up)
      if (it.width > 0 && Math.abs(it.width - r.width) > .5) g.scale(r.width / it.width, 1)
      g.fillText(m[0], 0, 0); g.restore()
    }
    this.tex?.dispose()
    const t = (this.tex = new Texture(c))
    t.format = RedFormat; t.generateMipmaps = true; t.minFilter = LinearMipmapLinearFilter; t.magFilter = LinearFilter; t.anisotropy = 8; t.needsUpdate = true
    return true
  }
  /** Where it is in the window now. */
  find() { const r = this.el.getBoundingClientRect(); this.left = r.left - this.pad; this.top = r.top - this.pad; const away = this.el.closest('[inert]') ? 0 : 1; this.said += (away - this.said) * .12; if (Math.abs(away - this.said) < .01) this.said = away }
  drop() { this.tex?.dispose(); this.tex = null }
}
