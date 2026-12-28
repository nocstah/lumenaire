import * as Format from '@js/Format.js'
import * as LedColor from '@js/LedColor.js'
import * as Light from '@js/Light.js'
import type { App } from './app'
import type { PatchOp } from './editor'
import type { Hex, Json, Light as LightOf, Role, Slot, View } from './types'

/** A row of the editor: a group of devices, or one device. */
export interface Unit {
  id: string
  kind: string
  form: 'light' | 'colour' | 'gradient' | 'readonly'
  light: LightOf | null
  cls: string
  roles: string[]
  base: string
  label: string
  isGroup: boolean
  isScene?: boolean
  present: boolean
  reason: string | null
  fields: Record<string, Json>
  parent: string
}
export interface Note { text: string; level: string; tip: string }
type Tag = string

const esc = (s: string): string => Format.ptrEscape(s)

/** A theme as the editor shows it: the engine's view with the edits on top that
 *  it has yet to answer. Made again whenever one of the two changes. What a part can
 *  show and the limits are the engine's; js/Light.js words them and writes the patches. */
export class Parts {
  readonly units: Unit[] = []
  readonly byId: Record<string, Unit> = {}
  readonly limits: Json
  readonly scene: Json
  readonly sceneUnit: Unit
  private memo = new Map<string, Slot[]>()

  constructor(private app: App, readonly view: View, readonly draft: Json, readonly pending: boolean, readonly split: Record<string, boolean>) {
    this.limits = view.limits ?? {}
    this.scene = view.scene ?? null
    const groups: Record<string, Json> = {}
    for (const g of view.groups ?? []) if (g?.roles?.length > 1) groups[g.group] = g
    for (const r of view.roles ?? []) {
      const g = r.group ? groups[r.group] : null
      if (g && !this.byId[`@${g.group}`]) this.add({
        id: `@${g.group}`, kind: g.kind || r.kind, form: g.light ? 'light' : 'colour', light: g.light ?? null, cls: r.class ?? '', roles: g.roles,
        base: String(g.path || `/roles/${g.group}`), label: Format.groupLabel(g.group), isGroup: true, present: true, reason: null,
        fields: { colour: { path: g.path } }, parent: '' })
      this.add({
        id: r.role, kind: r.kind, form: r.light ? 'light' : r.form === 'gradient' || r.form === 'readonly' ? r.form : 'colour', light: r.light ?? null, cls: r.class ?? '', roles: [r.role],
        base: `/roles/${esc(r.role)}`, label: r.label || Format.roleName(r.role), isGroup: false, present: r.present !== false, reason: r.readonly_reason ?? null,
        fields: r.fields ?? {}, parent: g ? `@${g.group}` : r.group && r.group !== r.role && view.roles.some((x: Role) => x.role === r.group) ? r.group : '' })
    }
    const s = this.scene
    this.sceneUnit = {
      id: 'scene', kind: 'scene', form: 'light', cls: this.classes[0] ?? '', roles: s ? [...(s.covers ?? []), ...(s.own ?? [])] : [], base: '/scene', label: Light.MOVING, isGroup: true, isScene: true, present: true, reason: null, fields: {}, parent: '',
      light: s ? { slots: s.effect ? [{ slot: 'all', kind: 'effect', name: s.effect, path: '/scene', source: 'scene', source_path: '/scene', colours: s.colours ?? { path: '/scene/colors', value: [] }, settings: s.settings ?? {}, offset: null }] : [], choices: { effects: true } } : null }
    this.byId.scene = this.sceneUnit
  }
  private add(u: Unit) { this.units.push(u); this.byId[u.id] = u }
  private get ed() { return this.app.editor }
  private get cal() { return this.view.calibration ?? null }
  get classes(): string[] { return Object.keys(this.view.palette?.primary?.shows ?? {}) }
  get tops() { return this.units.filter((u) => !u.parent) }
  children(id: string) { return this.units.filter((u) => u.parent === id) }
  get(path: string): Json { return Format.ptrGet(this.draft, path) }

  // ---- words
  title(u: Unit): string {
    if (u.isScene) return Light.MOVING
    if (u.parent) return u.label
    return this.tops.filter((x) => x.kind === u.kind).length > 1 ? u.label || Format.partName(u.kind) : Format.partName(u.kind, u.label)
  }
  labelOf(id: string): string { const u = this.byId[id] ?? this.byId[`@${id}`]; return u ? this.title(u) : Format.roleName(id) }
  private plain(u: Unit) { return !u.light || this.slots(u).every((s) => s.kind === 'colour' || s.kind === 'list' || (u.kind === 'strimer' && s.kind === 'mode')) }
  resetLabel(u: Unit): string {
    const p = this.byId[u.parent]
    if (!p) return u.light && this.inScene(u) ? 'Follow the moving light' : this.plain(u) ? 'Use theme colours' : 'Reset this part'
    return ({ fan: 'Same as all fans', strimer: 'Same as all Strimers', ring: 'Same as all rings', board: 'Same as the motherboard' } as Record<string, string>)[p.kind] ?? `Same as ${this.title(p)}`
  }
  own(u: Unit): boolean {
    if (u.form === 'readonly') return true
    if (u.form === 'light') return this.get(u.base) !== undefined
    if (u.isGroup) return this.get(u.base) !== undefined
    if (this.pending) return this.get(u.base) !== undefined
    return Object.values(u.fields).some((f) => f?.source === 'role')
  }
  custom(u: Unit) { return this.own(u) || this.children(u.id).some((c) => this.own(c)) }
  /** What stands beside a part's name. */
  state(u: Unit): { text: string; accent: boolean; tip: string } {
    if (!u.present) return { text: 'Not found', accent: false, tip: `${u.label} isn't connected; it keeps its colours for when it's back.` }
    if (u.parent) return this.own(u) ? { text: 'Custom', accent: true, tip: 'This device has its own colours' } : { text: '', accent: false, tip: '' }
    if (this.custom(u)) return { text: 'Custom', accent: true, tip: u.light ? 'This theme sets a light of its own here' : 'This theme sets its own colours here' }
    if (this.follows(u)) return { text: Light.MOVING, accent: false, tip: `Follows ${Light.title(this.scene.effect)}, the moving light of the case` }
    return { text: 'Theme colours', accent: false, tip: 'Follows Main, Second and Accent' }
  }

  // ---- who follows the theme's colours
  /** The lights that each of the three colours is for: a part with a light of its own is in none of them. */
  get followers(): Record<'primary' | 'secondary' | 'accent', string[]> {
    const out = { primary: [] as string[], secondary: [] as string[], accent: [] as string[] }, all = ['primary', 'secondary', 'accent'] as const
    const add = (names: readonly (keyof typeof out)[], what: string) => { for (const k of names) if (!out[k].includes(what)) out[k].push(what) }
    const word: Record<string, string> = { ring: 'rings', board: 'motherboard' }
    if (this.scene?.effect && this.scene.covers?.length && this.get('/scene/colors') === undefined) add(all, 'moving light')
    for (const u of this.units) {
      if (u.isGroup || !u.present) continue
      for (const s of this.slots(u)) {
        if (s.source === 'scene' || s.colours.source !== 'palette' || !s.colours.value.length) continue
        const what = word[u.kind] ?? Format.partName(u.kind, u.label)
        if (s.kind !== 'colour') add(u.kind === 'gpu' ? ['primary', 'secondary'] : all, what)
        else if (u.kind === 'fan') add(s.slot === 'outer' ? ['secondary'] : ['primary'], s.slot === 'outer' ? 'outer bars' : 'inner bars')
        else add([u.kind === 'peripheral' ? 'primary' : 'accent'], what)
      }
    }
    return out
  }
  /** Every light of this PC back to the theme's colours, and the moving light with them. */
  followAll() {
    const paths = new Set([...this.units.map((u) => u.base), ...(this.view.groups ?? []).map((g) => String(g.path || `/roles/${g.group}`)), '/scene/colors'])
    this.patch([...paths].filter((p) => this.get(p) !== undefined).map((path) => ({ op: 'remove', path })))
  }

  // ---- what it shows
  drawn(): { primary: Hex; secondary: Hex; accent: Hex } { return LedColor.drawn(this.draft.palette, this.draft.palette?.led_safe === false) }
  moving(): Hex[] { return LedColor.moving(this.draft.palette) }
  colour(name: 'primary' | 'secondary' | 'accent' | 'alert') {
    const pv = this.view.palette?.[name] ?? {}, own = this.get(`/palette/${name}`), set = own != null
    const value: Hex = set ? LedColor.norm(own) : !this.pending || name === 'alert' ? String(pv.value ?? '') : LedColor.drawn(this.draft.palette, true)[name]
    const fresh = !this.pending && value === pv.value, safe = this.draft.palette?.led_safe !== false
    const use = name === 'alert' ? value : safe ? LedColor.ledSafe(value) : value
    return { value, set, hints: (name === 'alert' ? [] : fresh && pv.hints ? pv.hints : LedColor.paletteHints(value, use, this.classes, this.cal)) as Json[],
      shows: (this.classes.length ? (fresh && pv.shows ? pv.shows[this.classes[0]] ?? '' : LedColor.shows(use, this.classes[0], this.cal)) : '') as Hex }
  }
  private usual(u: Unit, s: Slot): Hex[] {
    const d = this.drawn()
    if (s.kind === 'colour') return [u.kind === 'fan' ? (s.slot === 'outer' ? d.secondary : d.primary) : d.accent]
    if (u.kind === 'strimer' && s.kind === 'mode') return [d.primary, d.secondary, d.accent, d.primary, d.secondary, d.accent]
    return this.moving()
  }
  private hinted(s: Slot, cls: string): Slot {
    const v = s.colours.value
    return { ...s, colours: { ...s.colours, hints: v.map((c) => LedColor.hints(c, cls, this.cal)), shows: v.map((c) => LedColor.shows(c, cls, this.cal)) } }
  }
  slots(u: Unit): Slot[] {
    let out = this.memo.get(u.id)
    if (!out) this.memo.set(u.id, (out = u.light ? this.lightSlots(u) : this.plainSlots(u)))
    return out
  }
  private lightSlots(u: Unit): Slot[] {
    let list = (u.light!.slots ?? []).filter((s) => s?.path)
    const whole = Light.isWhole(this.get(u.base))
    if (u.kind === 'fan' && list.length === 1 && this.split[u.id]) list = ['inner', 'outer'].map((b) => Light.moved(list[0], `${u.base}/${b}`, b))
    else if (list.length === 2 && whole && this.pending && !this.split[u.id]) list = [Light.moved(list[0], u.base, 'all')]
    return list.map((s) => {
      let o: Slot = this.pending ? Light.overlay(s, this.draft, this.usual(u, s)) : { ...s, settings: { ...s.settings } }
      if (!u.isScene) o.part = u.roles.length > 1 ? 'group' : 'one'
      if (u.kind === 'ram' && s.kind === 'gradient' && !o.settings.span)
        o.settings.span = { path: `${u.base}/span`, value: this.get(`${u.base}/span`) || u.fields.span?.value || 'across', range: null, options: this.limits.ram_spans ?? ['across', 'stick'] }
      if (s.kind === 'strands') {
        const at = (p?: string) => { const v = p ? this.get(p) : null; return Array.isArray(v?.strands) ? v.strands : null }
        o.strands = at(s.path) ?? at(s.source_path) ?? s.strands ?? []
      }
      if (this.pending && String(o.colours.value) !== String(s.colours.value)) o = this.hinted(o, u.cls)
      return o
    })
  }
  /** The graphics card and the motherboard hold colours, no `light`: the same thing told in the same way. */
  private plainSlots(u: Unit): Slot[] {
    const own = this.get(u.base), f = u.fields, hex = (v: Json): Hex[] => (Array.isArray(v) ? v : [v]).filter(LedColor.isHex).map(LedColor.norm)
    const slot = (kind: 'colour' | 'gradient', path: string, value: Hex[], source: string): Slot => this.hinted({
      slot: 'all', kind, name: null, path: u.base, source, colours: { path, value, source, min: kind === 'colour' ? 1 : this.range(u)[0], max: kind === 'colour' ? 1 : this.range(u)[1] }, settings: {}, part: 'one' }, u.cls)
    if (u.form === 'readonly') return []
    if (u.form === 'gradient') {
      const d = this.drawn()
      const solid = typeof own === 'string' || (own === undefined && !this.pending && ['solid', 'colour'].includes(f.shape?.value))
      if (solid) return [slot('colour', u.base, hex(own ?? f.colour?.value ?? d.accent), own === undefined ? 'palette' : 'role')]
      const set = hex(own?.gradient ?? [])
      return [slot('gradient', `${u.base}/gradient`, set.length ? set : !this.pending && f.stops?.value ? hex(f.stops.value) : [d.primary, d.secondary], set.length ? 'role' : 'palette')]
    }
    const up = this.byId[u.parent]
    const value = hex(own)[0] ?? (up ? this.slots(up)[0]?.colours.value[0] : undefined) ?? (!this.pending ? hex(f.colour?.value)[0] : undefined) ?? this.drawn().accent
    return [slot('colour', u.base, [value], own !== undefined ? 'role' : up ? 'group' : 'palette')]
  }
  private range(u: Unit): [number, number] { return this.limits.gradient_stops?.[u.kind] ?? [2, 8] }
  slot(u: Unit, tag: Tag): Slot | null {
    const list = this.slots(u), m = /^s(\d+)$/.exec(tag)
    if (!m) return list.find((s) => s.slot === tag) ?? null
    const all = list.find((s) => s.kind === 'strands')
    return all?.strands?.[Number(m[1])] ? this.hinted(Light.strandSlot(all, Number(m[1]), this.limits, this.moving()), u.cls) : null
  }
  /** The colours of a part, for the dots beside its name. */
  colours(u: Unit): Hex[] {
    const out: Hex[] = []
    const add = (v: Json): void => { if (Array.isArray(v)) v.forEach(add); else if (LedColor.isHex(v)) out.push(LedColor.norm(v)); else if (v && typeof v === 'object') Object.keys(v).filter((k) => k[0] !== '_').forEach((k) => add(v[k])) }
    if (u.form === 'readonly') add(this.get(u.base))
    else for (const s of this.slots(u)) { if (s.kind === 'strands') s.strands!.forEach((t) => add((t.colors ?? [])[0])); else add(s.colours.value) }
    return out
  }

  // ---- changes
  private patch(ops: PatchOp[]) { this.ed.patch(ops) }
  setColour(name: string, hex: Hex | null) { this.ed.set(`/palette/${name}`, hex) }
  reset(u: Unit) { this.patch([u, ...(u.parent ? [] : this.children(u.id))].map((x) => ({ op: 'remove', path: x.base }))) }
  change(u: Unit, tag: Tag, change: Json) {
    if (!u.light) {
      const list: Hex[] = change.colours ?? this.slots(u)[0]?.colours.value ?? []
      if (u.form === 'gradient' && this.slots(u)[0]?.kind === 'gradient') {
        const own = this.get(u.base)
        if (own && typeof own === 'object') this.ed.set(`${u.base}/gradient`, list)
        else this.ed.set(u.base, { gradient: list })
      } else this.ed.set(u.base, list[0])
      return
    }
    const slots = this.slots(u), m = /^s(\d+)$/.exec(tag)
    let i = slots.findIndex((s) => s.slot === tag)
    if (m) {
      i = slots.findIndex((s) => s.kind === 'strands')
      if (i >= 0) change = { strands: Light.strandsWith(slots[i], Number(m[1]), change, this.limits, this.moving()) }
    }
    if (i >= 0) this.patch(Light.patch(this.draft, u.base, slots, i, change, this.limits, u.kind === 'strimer'))
  }
  setSetting(u: Unit, tag: Tag, name: string, value: Json) { this.change(u, tag, Light.withSetting(this.slot(u, tag), name, value, this.limits)) }
  setColours(u: Unit, tag: Tag, list: Hex[]) { const s = this.slot(u, tag); if (s) this.change(u, tag, Light.withColours(s, list, this.limits)) }
  setColourAt(u: Unit, tag: Tag, i: number, hex: Hex) { const s = this.slot(u, tag); if (s) this.change(u, tag, { colours: s.colours.value.map((c, j) => (j === i ? hex : c)) }) }
  canFollowPalette(u: Unit, tag: Tag) { const s = this.slot(u, tag); return s?.kind === 'effect' && this.get(s.colours.path) !== undefined }
  followPalette(u: Unit, tag: Tag) { const s = this.slot(u, tag); if (s) this.ed.unset(s.colours.path) }
  replaceWithOne(u: Unit) {
    const c = this.colours(u)[0] ?? this.drawn().accent
    this.ed.set(u.base, u.kind === 'fan' ? { inner: c, outer: c } : c)
  }

  // ---- kinds of light
  private where(u: Unit) { return u.isScene ? 'scene' : u.isGroup ? u.id.slice(1) : u.id }
  /** The kind on its way: the engine carries the colours over, so it answers first. */
  waiting(u: Unit, tag: Tag): string {
    const all = [this.ed.lightNow, ...this.ed.lightQueue].filter((x) => x && x.where === this.where(u) && (x.bar === '' || x.bar === tag || tag === 'all'))
    return all.at(-1)?.choice ?? ''
  }
  choice(u: Unit, tag: Tag): string { const s = this.slot(u, tag); return s ? Light.choiceOf(s) : '' }
  choices(u: Unit, tag: Tag): Json[] {
    if (!u.light) return Light.options({ colour: true, gradient: true }, {}, '')
    if (/^s\d+$/.test(tag)) return Light.modesOf(this.limits, 'strand').map((m: Json) => ({ value: m.mode, label: Light.modeTitle(m.mode), text: '', effect: '', group: '' }))
    return Light.options(u.light.choices, this.limits, this.choice(u, tag))
  }
  pick(u: Unit, tag: Tag, choice: string) {
    const s = this.slot(u, tag)
    if (!u.light) {
      if (!s || s.kind === choice) return
      const c = s.colours.value[0] ?? this.drawn().primary
      this.ed.set(u.base, choice === 'gradient' ? { gradient: [c, LedColor.mix(c, '000000', 0.35)] } : c)
    } else if (/^s\d+$/.test(tag)) { if (s && s.name !== choice) this.change(u, tag, { mode: choice }) }
    // A light it only follows becomes its own when picked again.
    else if (!s || Light.choiceOf(s) !== choice || s.source === 'scene' || this.waiting(u, tag)) this.ed.light(this.where(u), choice, tag === 'inner' || tag === 'outer' ? tag : '')
  }
  note(u: Unit): Note | null {
    const n = this.ed.lightNote
    if (n?.where === this.where(u)) {
      if (n.level === 'urgent') return n
      const all = [n.text, ...(n.tip ? n.tip.split('\n') : [])], text = Light.noteText(all[0], n.where, (id: string) => this.labelOf(id))
      if (text) return { text, level: '', tip: all.join('\n') }
    }
    for (const w of this.view.warnings ?? []) {
      const at = String(w?.path ?? ''), text = at === u.base || at.startsWith(`${u.base}/`) ? Light.warningText(w) : ''
      if (text) return { text, level: '', tip: '' }
    }
    return null
  }
  canSplit(u: Unit) { return u.kind === 'fan' && !!u.light && this.slots(u).every((s) => s.source !== 'scene') }
  setSplit(u: Unit, on: boolean) {
    const slots = this.slots(u)
    if (on === slots.length > 1) return
    this.app.setSplit(u.id, on)
    // Together: the inner bar's light for both, unless they were alike.
    if (!on && (u.light?.slots ?? []).length > 1) this.patch(Light.join(u.base, slots, this.limits))
  }

  // ---- the moving light of the whole case
  get hasScene() { return !!this.scene && this.limits.effects?.length > 0 }
  inScene(u: Unit) { return !!this.scene?.effect && this.sceneUnit.roles.some((r) => u.roles.includes(r)) }
  follows(u: Unit) { return !!this.scene?.effect && !!u.light && this.slots(u).some((s) => s.source === 'scene') }
  get sceneNow(): string { return this.waiting(this.sceneUnit, 'all') || String(this.scene?.effect || 'off') }
  setScene(choice: string) { if (choice !== this.sceneNow) this.ed.light('scene', choice) }
  followScene() { const ops = Light.followOps(this.draft, this.scene, this.view.groups); if (ops.length) this.patch(ops) }

  // ---- trying something on
  /** This theme with other lights, for the drawing alone. */
  wearing(lights: Json): Parts {
    const { palette: _p, roles: _r, scene: _s, motion: _m, ...rest } = this.draft ?? {}
    return new Parts(this.app, this.view, { ...rest, ...lights }, true, this.split)
  }

  // ---- variations
  get variationNow(): string {
    const w = [this.ed.lightNow, ...this.ed.lightQueue].filter((x) => x?.where === 'variation')
    return w.length ? w.at(-1)!.choice : this.view.vary ? String(this.view.vary.name || '') : 'original'
  }
  setVariation(name: string) { if (name !== this.variationNow) this.ed.light('variation', name) }

  // ---- what stops a save
  get errors(): Json[] { return (this.view.problems ?? []).filter((p) => p && p.level !== 'warn') }
  /** The part a problem is about: "palette", "scene" or a unit. */
  unitAt(path: string): string {
    if (path.startsWith('/palette/')) return 'palette'
    if (path === '/scene' || path.startsWith('/scene/')) return 'scene'
    const hit = (base: string) => path === base || path.startsWith(`${base}/`)
    return [...this.units].sort((a, b) => b.base.length - a.base.length).find((u) => hit(u.base) || Object.values(u.fields).some((f) => f?.path && hit(String(f.path))))?.id ?? ''
  }
  problemText(p: Json): string {
    const path = String(p?.path ?? ''), at = this.unitAt(path)
    return Light.problemText(p, at === 'palette' ? Format.colourRole(path.split('/')[2]) : at ? this.title(this.byId[at]) : '')
  }
}
