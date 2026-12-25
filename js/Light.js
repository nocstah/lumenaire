.pragma library
.import "JsonPatch.js" as JsonPatch
// What the panel says and writes about a light (contract v1.6, `theme get
// --json`: roles[].light, groups[].light and scene). The engine decides what a
// part shows, which kinds of light it can take and their limits; these only
// word it, lay unsaved edits over it, and turn an edit into a patch.
//
// A slot is one light of a part: all of it, or a fan's inner or outer bar.
//   {slot, kind: colour|list|gradient|effect|mode|strands, name, path, source,
//    colours: {path, value, source, source_path, hints, shows, min, max},
//    settings: {<name>: {path, value, source, range, options}}, offset}

const MOVING = "Moving light"
const BUILT_IN = { fan: "Built into the fans", ring: "Built into the rings", strimer: "Built into the Strimers" }
// The order the controls stand in, whatever order the engine names them.
const SETTINGS = ["period", "speed", "brightness", "floor", "spread", "direction", "reverse", "blend", "span"]

function isHex(v) { return typeof v === "string" && /^#?[0-9a-fA-F]{6}$/.test(v) }
function norm(v) { return isHex(v) ? String(v).replace(/^#/, "").toLowerCase() : "" }
function number(v, d) { return v === null || v === undefined || v === "" || !isFinite(Number(v)) ? d : Number(v) }

// ---- words ------------------------------------------------------------------
function title(name) {
    const s = String(name || "")
    return s.charAt(0).toUpperCase() + s.slice(1)
}
// "ElectricCurrent" -> "Electric current". One word for one thing: a light the
// device holds still is a still colour, and colours are spelled as elsewhere.
function modeTitle(m) {
    if (m === "Static") return "Still colour"
    const s = String(m || "").replace(/([a-z])([A-Z])/g, "$1 $2").replace(/\bColor/g, "Colour")
    return s.charAt(0) + s.slice(1).toLowerCase()
}
function kindTitle(kind, name) {
    if (kind === "effect") return title(name)
    if (kind === "mode") return modeTitle(name)
    return ({ colour: "Still colour", list: "Colour per fan", gradient: "Gradient", strands: "Strand by strand" })[kind] || ""
}
function choiceTitle(choice) {
    const c = String(choice || "")
    return kindTitle(["colour", "gradient", "strands"].indexOf(c) >= 0 ? c : /^[A-Z]/.test(c) ? "mode" : "effect", c)
}
// The choice (`theme light` … <choice>) a slot has now; "" for one the list has no word for.
function choiceOf(slot) {
    if (!slot) return ""
    return slot.kind === "effect" || slot.kind === "mode" ? String(slot.name || "") : slot.kind === "list" ? "" : String(slot.kind || "")
}

function roundText(s) {
    const n = Math.round(Number(s))
    if (!isFinite(n)) return ""
    if (n < 60) return n + " s"
    const r = n % 60
    return r === 0 ? (n / 60) + " min" : Math.floor(n / 60) + ":" + (r < 10 ? "0" : "") + r + " min"
}
function darkText(floor) {
    const v = number(floor, 1)
    return v >= 0.995 ? "Not at all" : v <= 0.005 ? "Fully dark" : "Down to " + Math.round(v * 100) + " %"
}
function spreadText(v) {
    v = number(v, 0)
    return v <= 0.005 ? "Same everywhere" : v < 0.35 ? "Slightly spread" : v < 0.75 ? "Partly spread" : "Spread through the case"
}
function stepWord(v, range, words) {
    const lo = range ? Number(range[0]) : 0, hi = range ? Number(range[1]) : words.length - 1
    const at = hi > lo ? (number(v, lo) - lo) / (hi - lo) : 0
    return words[Math.max(0, Math.min(words.length - 1, Math.round(at * (words.length - 1))))]
}
function speedText(v, range) { return stepWord(v, range, ["Slowest", "Slow", "Medium", "Fast", "Fastest"]) }
function brightnessText(v, range) { return stepWord(v, range, ["Dimmest", "Dim", "Medium", "Bright", "Brightest"]) }

function settingTitle(name) {
    return ({ period: "One round", speed: "Speed", brightness: "Brightness", floor: "How dark it gets", spread: "Across the case",
              direction: "Direction", reverse: "Direction", blend: "Blend", span: "Runs" })[name] || title(name)
}
function settingText(name, value, range) {
    if (name === "period") return roundText(value)
    if (name === "floor") return darkText(value)
    if (name === "spread") return spreadText(value)
    if (name === "speed") return speedText(value, range)
    if (name === "brightness") return brightnessText(value, range)
    return ""
}
function settingTip(name) {
    return ({ period: "How long the light takes until it starts over",
              floor: "The dimmest the light gets between two bright moments",
              spread: "Whether the parts of the case move as one or one after another",
              speed: "How fast the device plays it", brightness: "How bright the device plays it" })[name] || ""
}
// The settings a slot has, in the order they are shown. `part`: the light of a
// part and not of the whole case; "one" when that is a single one. How far apart the parts are says nothing there, and all
// of it breathes at once, so forwards and backwards look the same.
function settingsOf(slot) {
    const have = slot && slot.settings ? slot.settings : {}
    const idle = !slot || slot.part !== "one" ? [] : slot.name === "breathe" ? ["spread", "reverse"] : ["spread"]
    return SETTINGS.filter(k => have[k] && idle.indexOf(k) < 0)
        .concat(Object.keys(have).filter(k => SETTINGS.indexOf(k) < 0 && Array.isArray(have[k].options)))
}
// Our own moving light in one part: how it moves waits behind a row of its own.
function folds(slot) { return !!slot && !!slot.part && slot.kind === "effect" && settingsOf(slot).length > 0 }
// The choices of a setting that isn't a slider: [{value, label, tooltip, icon}].
function settingOptions(name, setting) {
    if (name === "reverse") return [{ value: "false", label: "", icon: "right", tooltip: "Forwards" }, { value: "true", label: "", icon: "left", tooltip: "Backwards" }]
    const words = { across: "Across sticks", stick: "Each stick", straight: "Straight", wheel: "Round the wheel" }
    const tips = { straight: "The shortest way; colours far apart meet in grey", wheel: "Through the colours between them, never through grey" }
    const o = (setting && setting.options) || (name === "direction" ? ["Clockwise", "CounterClockwise"] : [])
    return o.map(v => v === "Clockwise" ? { value: v, label: "", icon: "clockwise", tooltip: "Clockwise" }
        : v === "CounterClockwise" ? { value: v, label: "", icon: "anticlockwise", tooltip: "Anticlockwise" }
        : { value: v, label: words[v] || modeTitle(v), icon: "", tooltip: tips[v] || "" })
}
function isSlider(name) { return ["period", "speed", "brightness", "floor", "spread"].indexOf(name) >= 0 }

// ---- the choices of a part -----------------------------------------------------
// [{value, label, text, effect, group, fold}], as the picker lists them. All of
// it is the engine's: what the part can take, the effects and the modes. The
// device's own modes are many and have only a name, so they stand behind one
// row (`fold`). Its Static is left out: Still colour does the same, unless the
// part has it `now`.
function options(choices, limits, now) {
    const c = choices || {}, l = limits || {}, out = []
    const add = (value, label, more) => out.push(Object.assign({ value: value, label: label, text: "", effect: "", group: "", fold: false }, more || {}))
    if (now === "Static") add("Static", modeTitle("Static"))
    else if (c.colour !== false) add("colour", kindTitle("colour"))
    if (c.gradient) add("gradient", kindTitle("gradient"), { text: "The colours run into each other and hold still." })
    if (c.strands) add("strands", kindTitle("strands"), { text: "Each strand of the cable has a light of its own." })
    if (c.effects) for (const e of (l.effects || [])) add(e.name, title(e.name), { text: String(e.text || ""), effect: e.name, group: MOVING })
    for (const m of modesOf(l, c.modes)) if (m.mode !== "Static" || (c.colour === false && now !== "Static")) add(m.mode, modeTitle(m.mode), { group: BUILT_IN[c.modes] || "Built into the device", fold: true })
    return out
}
// The chips of a choice for many parts at once: none, or one of the effects.
function effectOptions(effects, none, tip) {
    return [{ value: "off", label: none, tooltip: tip }]
        .concat((Array.isArray(effects) ? effects : []).filter(e => e && e.name).map(e => ({ value: String(e.name), label: title(e.name), tooltip: String(e.text || "") })))
}
function modesOf(limits, kind) {
    const m = kind && limits && limits.modes ? limits.modes[kind] : null
    return Array.isArray(m) ? m.filter(x => x && x.mode) : []
}
function modeInfo(limits, kind, mode) { return modesOf(limits, kind).find(m => m.mode === mode) || null }
function effectInfo(limits, name) { return ((limits && limits.effects) || []).find(e => e && e.name === name) || null }

// ---- values ---------------------------------------------------------------------
// A value for a whole light, not a fan's {inner, outer}.
function isWhole(v) {
    if (typeof v === "string" || Array.isArray(v)) return true
    return !!v && typeof v === "object" && ["effect", "mode", "gradient", "strands"].some(k => v[k] !== undefined)
}
// The draft spells this very light out here, so one of its settings can be
// changed on its own.
function holds(own, slot) {
    if (!own || typeof own !== "object" || Array.isArray(own)) return false
    if (slot.kind === "effect") return own.effect === slot.name
    if (slot.kind === "mode") return own.mode === slot.name
    return slot.kind === "gradient" ? Array.isArray(own.gradient) : slot.kind === "strands" ? Array.isArray(own.strands) : false
}
// The whole value of a slot, as a theme writes it: only what differs from the
// effect's own defaults, and no colours where it uses the theme's. `keep`: the
// settings just changed, written out even when they are back at the default, so
// the new value shows before the engine has answered.
function compose(slot, limits, keep) {
    const cols = (slot.colours && slot.colours.value ? slot.colours.value : []).map(norm).filter(c => c !== "")
    const set = k => slot.settings && slot.settings[k] ? slot.settings[k].value : undefined
    if (slot.kind === "colour") return cols[0] || "ffffff"
    if (slot.kind === "list") return cols
    if (slot.kind === "strands") return { strands: slot.strands || [] }
    const v = slot.kind === "gradient" ? { gradient: cols } : slot.kind === "effect" ? { effect: slot.name } : { mode: slot.name }
    if (slot.kind !== "gradient" && cols.length && !(slot.kind === "effect" && slot.colours.source === "palette")) v.colors = cols
    const info = slot.kind === "effect" ? effectInfo(limits, slot.name) : null
    const d = info && info.defaults ? info.defaults : slot.kind === "gradient" ? { reverse: false, blend: "straight" } : {}
    for (const k of SETTINGS) {
        const x = set(k)
        if (x === undefined || x === null) continue
        if ((keep || []).indexOf(k) >= 0 || (x !== d[k] && !(k === "reverse" && x !== true))) v[k] = x
    }
    return v
}
// The same light at another place in the theme (a fan's bar, or both as one).
function moved(slot, path, tag) {
    const at = p => typeof p === "string" && p.indexOf(slot.path) === 0 ? path + p.slice(slot.path.length) : p
    const s = Object.assign({}, slot, { path: path, slot: tag })
    if (s.colours) s.colours = Object.assign({}, s.colours, { path: at(s.colours.path) })
    const set = {}
    for (const k of Object.keys(s.settings || {})) set[k] = Object.assign({}, s.settings[k], { path: at(s.settings[k].path) })
    s.settings = set
    return s
}
function changed(slot, change) {
    const s = Object.assign({}, slot)
    if (change.colours) s.colours = Object.assign({}, s.colours, { value: change.colours, source: "role" })
    if (change.strands) s.strands = change.strands
    if (change.settings) {
        s.settings = Object.assign({}, s.settings)
        for (const k of Object.keys(change.settings)) s.settings[k] = Object.assign({}, s.settings[k], { value: change.settings[k] })
    }
    return s
}
// The patch for one change to slots[i] of the part at `base`. `partial`: a value
// may stand on its own over the group's (a Strimer's mode, speed and direction).
function patch(draft, base, slots, i, change, limits, partial) {
    const slot = slots[i], next = changed(slot, change), keep = Object.keys(change.settings || {})
    // Two bars shown apart while the theme still has one light for both: spell both out.
    if (slots.length === 2 && isWhole(JsonPatch.ptrGet(draft, base)))
        return [JsonPatch.setOp(base, { inner: compose(i === 0 ? next : slots[0], limits, i === 0 ? keep : []),
                                       outer: compose(i === 1 ? next : slots[1], limits, i === 1 ? keep : []) })]
    const own = JsonPatch.ptrGet(draft, slot.path)
    const fields = partial && slot.kind === "mode" && !isWhole(own)
    if (slot.kind === "colour" || slot.kind === "strands" || !(holds(own, slot) || fields))
        return [JsonPatch.setOp(slot.path, compose(next, limits, keep))]
    const ops = []
    if (change.colours) ops.push(JsonPatch.setOp(slot.colours.path, next.colours.value))
    for (const k of Object.keys(change.settings || {})) ops.push(JsonPatch.setOp(slot.settings[k].path, change.settings[k]))
    return ops
}
// Both bars as one light: the first one's.
function join(base, slots, limits) { return [JsonPatch.setOp(base, compose(slots[0], limits))] }

// Edits the engine hasn't answered yet, laid over its view of a slot. `derived`
// are the theme's own colours for it, for a slot that uses them.
function overlay(slot, draft, derived) {
    const c = slot.colours || { value: [] }
    const at = p => p ? JsonPatch.ptrGet(draft, p) : undefined
    const list = v => typeof v === "string" ? (isHex(v) ? [norm(v)] : null) : Array.isArray(v) && v.length && v.every(isHex) ? v.map(norm) : null
    const own = list(at(c.path))
    const value = own || (c.source === "palette" ? derived : list(at(c.source_path))) || c.value || []
    const s = Object.assign({}, slot, { colours: Object.assign({}, c, { value: value, source: own ? "role" : c.source, fresh: false }) })
    const set = {}
    for (const k of Object.keys(slot.settings || {})) {
        const v = at(slot.settings[k].path)
        set[k] = v === undefined || v === null ? slot.settings[k] : Object.assign({}, slot.settings[k], { value: v })
    }
    s.settings = set
    return s
}

// ---- colours of a slot -----------------------------------------------------------
function colourRange(slot) {
    const c = slot && slot.colours ? slot.colours : {}
    return [number(c.min, 1), number(c.max, 1)]
}
// Nothing may flash, so every moving light has a shortest round: so many
// seconds, and so many more per colour (`least`, or `least_wheel` for colours
// that go round the wheel; before that, only a breath's).
function shortestRound(slot, limits, count) {
    const p = slot && slot.settings ? slot.settings.period : null
    const lo = p && p.range ? Number(p.range[0]) : 0
    const e = slot && slot.kind === "effect" ? effectInfo(limits, slot.name) : null
    const b = slot && slot.settings ? slot.settings.blend : null
    const least = e && b && b.value === "wheel" && Array.isArray(e.least_wheel) ? e.least_wheel : e && Array.isArray(e.least) ? e.least : e && e.name === "breathe" && limits.light ? [0, limits.light.breath] : [0, 0]
    return Math.max(lo, number(least[0], 0) + number(least[1], 0) * count)
}
function withColours(slot, list, limits) {
    const out = { colours: list }
    const p = slot.settings ? slot.settings.period : null
    const lo = shortestRound(slot, limits, list.length)
    if (p && Number(p.value) < lo) out.settings = { period: lo }
    return out
}
// One setting changed. Another blend may need a longer round than the one the
// theme spells out; where it says nothing, the engine sees to it.
function withSetting(slot, name, value, limits) {
    const out = { settings: { [name]: value } }
    const p = slot && slot.settings ? slot.settings.period : null
    if (name !== "blend" || !p || p.source === "default" || !slot.colours) return out
    const lo = shortestRound(changed(slot, out), limits, slot.colours.value.length)
    if (Number(p.value) < lo) out.settings.period = lo
    return out
}

// ---- one round -------------------------------------------------------------------
// The slider runs evenly over ratios: 8 to 16 s is as far as 5 to 10 min.
const ROUNDS = [8, 10, 12, 14, 16, 18, 20, 24, 30, 40, 50, 60, 75, 90, 120, 150, 180, 240, 300, 420, 600]
function rounds(range) {
    const lo = Number(range[0]), hi = Number(range[1])
    return [lo].concat(ROUNDS.filter(s => s > lo && s < hi), hi > lo ? [hi] : [])
}
function roundPlace(s, range) {
    const lo = Number(range[0]), hi = Number(range[1])
    return hi > lo ? Math.max(0, Math.min(1, Math.log(Math.max(lo, Number(s)) / lo) / Math.log(hi / lo))) : 0
}
function roundAt(place, range) {
    const lo = Number(range[0]), hi = Number(range[1]), want = Math.log(lo) + place * Math.log(hi / lo)
    let best = lo
    for (const s of rounds(range)) if (Math.abs(Math.log(s) - want) < Math.abs(Math.log(best) - want)) best = s
    return best
}
function stepSetting(name, value, d, s) {
    if (name === "reverse") return value !== true
    if (!isSlider(name)) {
        const o = settingOptions(name, s).map(x => x.value)
        return o.length ? o[(Math.max(0, o.indexOf(value)) + d + o.length) % o.length] : value
    }
    const r = s.range || [0, 1]
    if (name === "period") {
        const next = rounds(r).filter(x => d > 0 ? x > value : x < value)
        return next.length ? (d > 0 ? next[0] : next[next.length - 1]) : value
    }
    if (name === "floor" || name === "spread") {
        // Right is more: darker, further apart.
        const n = Number(value) + (name === "floor" ? -d : d) * 0.05
        return Math.max(Number(r[0]), Math.min(Number(r[1]), Math.round(n * 20) / 20))
    }
    return Math.max(Number(r[0]), Math.min(Number(r[1]), Number(value) + d))
}

// ---- strands of a Strimer ----------------------------------------------------------
// The colours, once each time round (editor.jq's ed_once): a strand's six of
// three say three.
function once(list) {
    const n = list.length
    for (let k = 1; k < n; k++) if (n % k === 0 && list.every((c, i) => c === list[i % k])) return list.slice(0, k)
    return list.slice()
}
function fitted(list, info, spare) {
    const lo = info ? number(info.min_colors, 0) : 0, hi = info ? number(info.max_colors, 6) : 6
    let out = (list || []).map(norm).filter(c => c !== "")
    if (!out.length) out = (spare || []).slice()
    if (!out.length || hi === 0) return []
    const n = out.length
    while (out.length < lo) out.push(out[out.length % n])
    return out.slice(0, hi)
}
// One strand as a slot, so the same controls serve it.
function strandSlot(slot, i, limits, spare) {
    const s = (slot.strands || [])[i] || {}, info = modeInfo(limits, "strand", s.mode), l = limits || {}
    const p = slot.path + "/strands/" + i, set = {}
    if (info && info.speed) set.speed = { path: p + "/speed", value: number(s.speed, 2), range: l.speed || null, options: null }
    if (info && (info.directions || []).length) set.direction = { path: p + "/direction", value: s.direction || info.directions[0], range: null, options: info.directions }
    return { slot: "s" + i, strand: i, kind: "mode", name: String(s.mode || "Static"), path: p, source: slot.source, offset: null, settings: set,
             colours: { path: p + "/colors", value: fitted(s.colors, info, spare), source: slot.source, min: info ? info.min_colors : 0, max: info ? info.max_colors : 6 } }
}
// All strands again, with this change to one of them. A new mode keeps the
// strand's colours, as many as it takes; one that moves between colours needs
// two, so a lone colour gets one of the theme's beside it, as `theme light` does.
function strandsWith(slot, i, change, limits, spare) {
    const cur = strandSlot(slot, i, limits, spare)
    let v
    if (change.mode) {
        const info = modeInfo(limits, "strand", change.mode), was = (slot.strands || [])[i] || {}
        let keep = once((was.colors || []).map(norm).filter(c => c !== ""))
        if (keep.length === 1 && info && number(info.min_colors, 0) > 1) keep = keep.concat((spare || []).filter(c => c !== keep[0]).slice(0, 1))
        const colors = fitted(keep, info, spare)
        v = Object.assign({ mode: change.mode }, colors.length ? { colors: colors } : {},
                          info && info.speed ? { speed: number(was.speed, 2) } : {},
                          info && (info.directions || []).length ? { direction: was.direction || info.directions[0] } : {})
    } else v = compose(changed(cur, change), limits)
    const out = (slot.strands || []).slice()
    out[i] = v
    return out
}

// ---- an engine without `light` --------------------------------------------------------
// A Strimer's four fields as one slot, so one editor serves both.
function slotFromFields(fields, limits, path) {
    const f = fields || {}, l = limits || {}
    const of = (n, d) => f[n] && f[n].value !== undefined && f[n].value !== null ? f[n].value : d
    const cols = Array.isArray(of("colors")) ? of("colors") : []
    return { slot: "all", kind: "mode", name: String(of("mode", "Static")), path: path, source: f.mode ? f.mode.source : "", offset: null, legacy: true,
             colours: Object.assign({}, f.colors || {}, { value: cols, min: 6, max: 6 }),
             settings: { speed: Object.assign({}, f.speed || {}, { value: number(of("speed"), 2), range: l.speed || [0, 4], options: null }),
                         direction: Object.assign({}, f.direction || {}, { value: String(of("direction", "")), range: null, options: l.directions || ["Clockwise", "CounterClockwise"] }) } }
}
function legacyOptions(limits) {
    return ((limits && limits.strimer_modes) || []).map(m => ({ value: m, label: modeTitle(m), text: "", effect: "", group: "" }))
}

// ---- moving light for the whole case ----------------------------------------------------
// The parts among `roles`, in words, as the Parts list names them: "fans" when
// every fan group is there, else one by one: "the pump ring". `brief`: "one ring".
const SOME = { fan: ["one fan group", "some fans"], strimer: ["one Strimer", "some Strimers"], ring: ["one ring", "some rings"] }
const KINDS = { fan: "fans", strimer: "Strimers", ring: "rings", ram: "RAM", gpu: "the GPU", board: "the motherboard" }
function named(label) {
    const s = String(label || "")
    // A plain first word loses its capital; a name (GPU, HydroShift, 3-fan) keeps it.
    return s === "RAM" ? s : "the " + (/^[A-Z][a-z]*(?![A-Za-z])/.test(s) ? s.charAt(0).toLowerCase() + s.slice(1) : s)
}
function partWords(roles, all, brief) {
    const have = (roles || []).map(String), out = [], done = {}
    const list = (all || []).filter(r => r && r.role)
    for (const r of list) {
        if (done[r.kind] || have.indexOf(String(r.role)) < 0) continue
        const kin = list.filter(x => x.kind === r.kind)
        // One device of a kind that can have several goes by its own name only
        // when the Parts list does so too.
        if (KINDS[r.kind] && kin.every(x => have.indexOf(String(x.role)) >= 0)) { out.push(KINDS[r.kind]); done[r.kind] = true }
        else if (brief && SOME[r.kind]) { out.push(SOME[r.kind][kin.filter(x => have.indexOf(String(x.role)) >= 0).length > 1 ? 1 : 0]); done[r.kind] = true }
        else out.push(named(r.label || r.role))
    }
    return out
}
function listed(words) { return words.length <= 1 ? words.join("") : words.slice(0, -1).join(", ") + " and " + words[words.length - 1] }
function sentence(words) {
    const s = listed(words)
    return s.charAt(0).toUpperCase() + s.slice(1)
}
function many(words) { return words.length > 1 || /(fans|Strimers|rings)$/.test(words[0] || "") }
// Who follows it and who doesn't, under the choice: {text, tip}. Long names
// make way for "some fans", and wait in the tip.
function sceneWords(scene, all) {
    const full = sceneLine(scene, all, false)
    return full.length <= 120 ? { text: full, tip: "" } : { text: sceneLine(scene, all, true), tip: full }
}
function sceneLine(scene, all, brief) {
    if (!scene || !scene.effect) return "Pick one for the whole case. Parts with a light of their own keep it."
    const f = partWords(scene.covers, all, brief), o = partWords(scene.own, all, brief)
    if (!f.length && !o.length) return "No part of this case can play it."
    if (!f.length) return "Every part has a light of its own, so the case doesn't play it yet."
    return sentence(f) + (many(f) ? " follow it." : " follows it.")
        + (o.length ? " " + sentence(o) + (many(o) ? " have" : " has") + " a light of " + (many(o) ? "their" : "its") + " own." : "")
}
// An effect is picked, but every part it could reach has a light of its own, so
// the case plays none of it. `all`: the parts, for one the engine has yet to answer.
function unheard(scene, all) {
    const own = (scene && scene.own) || []
    if (!own.length || (scene.covers || []).length) return false
    return !!scene.effect || (all || []).every(r => !r || !r.light || own.indexOf(r.role) >= 0)
}
// The patch that makes the parts with a light of their own follow it. A group's
// value goes only when every device in it is within the moving light's reach.
function followOps(draft, scene, groups) {
    const own = (scene && scene.own) || [], reach = own.concat((scene && scene.covers) || []), ops = []
    const drop = p => { if (JsonPatch.ptrGet(draft, p) !== undefined && !ops.some(o => o.path === p)) ops.push({ op: "remove", path: p }) }
    for (const r of own) drop("/roles/" + JsonPatch.ptrEscape(r))
    for (const g of (groups || []))
        if (g && Array.isArray(g.roles) && g.roles.some(r => own.indexOf(r) >= 0) && g.roles.every(r => reach.indexOf(r) >= 0))
            drop("/roles/" + JsonPatch.ptrEscape(g.group))
    return ops
}
// One run of dots per part: where each stands in the pattern (0-1).
function sceneOffsets(scene, all) {
    const roles = scene && (scene.covers || []).length ? scene.covers : scene ? scene.own || [] : []
    const known = (all || []).filter(r => r && roles.indexOf(r.role) >= 0)
    if (!known.length) return [0]
    return known.map((r, i) => {
        const s = r.light && r.light.slots ? r.light.slots[0] : null
        return s && s.offset !== null && s.offset !== undefined && isFinite(Number(s.offset)) ? Number(s.offset) : i / known.length
    })
}

// What the engine had to say about a change of kind ("theme light" notes), in
// the panel's words. "" when the panel shows it already: a moving light's
// followers stand in sceneLine. `label`: a role or group as the Parts list has it.
const BESIDE = "a fan can't mix a built-in light with a moving one or a gradient."
function noteText(note, where, label) {
    const s = String(note || "").trim()
    if (s === "" || where === "scene") return ""
    let m = s.match(/^The (inner|outer) bar changed too\b/)
    if (m) return "The " + m[1] + " bar changed too: " + BESIDE
    m = s.match(/^The (inner|outer) bar leaves the scene\b/)
    if (m) return "The " + m[1] + " bar has the theme's colour now: " + BESIDE
    if (/^Both bars follow the group now\b/.test(s)) return "Both bars follow the other fans now: " + BESIDE
    m = s.match(/^(\S+) keeps the (inner|outer) bar it had\b/)
    if (m) return sentence([named(label ? label(m[1]) : m[1])]) + " kept its " + m[2] + " bar: the other one has a light of its own that this can't stand beside."
    if (/ has no light of its own\b/.test(s)) return "It has no light of its own to drop."
    return s.replace(/\bthe scene\b/g, "the moving light").replace(/\bThe scene\b/g, "The moving light")
}

// What a light really does, when that isn't what it was told (`warnings`):
// "" for what the page shows already, as the shortest round does on its slider.
function warningText(w) {
    const s = String(w && w.message || "")
    let m = s.match(/: (\w+) stands still in one colour\b/)
    if (m) return modeTitle(m[1]) + " stands still in one colour. Give it another."
    m = s.match(/: a fan's two bars go round in the same time, the slower one's: ([\d.]+) s\b/)
    return m ? "Both bars go round in the same time, the slower one's: " + roundText(m[1]) + "." : ""
}

// ---- what stops a save (`problems`) ---------------------------------------------------------
// The engine names a place in the file and what it must hold; here that is said
// in the page's own words. `m`: what matched, `key`: the last name of the path.
const PROBLEMS = [
    [/^both bars must be the same kind\b/, () => BESIDE.slice(0, -1)],
    [/^.* is too short for [a-z]+ with (\d+) colours: a round takes (\d+)\b/, m => "one round must be " + roundText(m[2]) + " or longer for " + m[1] + " colours"],
    [/^must be at least (\d+) for (\d+) colours\b/, m => "one round must be " + roundText(m[1]) + " or longer for " + m[2] + " colours"],
    [/^must be .*?(\d+(?:-\d+)?) (?:hex )?colours\b/, m => "it needs " + m[1] + " valid colours"],
    [/\b6(?:-digit hex| hex digits)\b/, () => "that isn't a colour"],
    [/^must be a (?:whole )?number (\d+)-(\d+)$/, (m, key) => key === "period" ? "one round must be " + roundText(m[1]) + " to " + roundText(m[2])
        : settingTitle(key).toLowerCase() + " is out of range"],
    [/^"([^"]+)" is not built into ([a-z ]+)/, m => modeTitle(m[1]) + " isn't built into " + m[2].trim()],
    [/^"([^"]+)" is not a lian-li-linux RgbMode$/, m => "the device has no light called " + m[1]],
    [/^must be ((?:[a-z]+, )*[a-z]+ or [a-z]+)$/, (m, key) => key === "effect" ? "it must be " + m[1].replace(/[a-z]+/g, w => w === "or" ? w : title(w)) : ""],
    [/^is not a key of\b/, (m, key) => "it can't have a setting called " + key]
]
// After the name of the part (`where`). A problem without words here is said as
// the engine says it when that is plain, and else only that there is one: "Show"
// leads to it, and the engine's own text waits in the tip.
function problemText(p, where) {
    const s = String(p && p.message || "").replace(/^(roles|scene|motion|palette|led|screens|templates|alert)\b\S*\s+/, "")
        .replace(/^[a-z0-9_@-]+\.\S+\s+/i, "").replace(/[.\s]+$/, "")
    const key = String(p && p.path || "").split("/").filter(x => x !== "" && !/^\d+$/.test(x)).pop() || ""
    let t = ""
    for (const rule of PROBLEMS) {
        const m = t === "" ? s.match(rule[0]) : null
        if (m) t = rule[1](m, key)
    }
    if (t === "" && s !== "" && !/[{}<>"\/_]|\blumenaire\b|\bhex\b|\bmust be an? (object|list)\b|\w\.\w/.test(s))
        t = (SETTINGS.indexOf(key) >= 0 && /^must\b/.test(s) ? settingTitle(key).toLowerCase() + " " : "") + s
    if (t === "") t = "a value here can't be used"
    return (where ? where + ": " + t : sentence([t])) + "."
}

// ---- the case now (status --json .lights_scene) --------------------------------------------
// `word`: what moves, beside "On". `line`: that some parts hold still, when they
// do; which and why wait in `tip`. `name` gives a role its label.
function caseNow(ls, name) {
    if (!ls || typeof ls !== "object") return { word: "", line: "", tip: "" }
    const failed = (Array.isArray(ls.failed) ? ls.failed : []).filter(f => f && f.role)
    const parts = failed.map(f => named(name ? name(f.role) : f.role)).filter((p, i, a) => a.indexOf(p) === i)
    const what = ls.effect ? title(ls.effect) : "the moving light", plays = Number(ls.playing) > 0, by = {}
    for (const f of failed) {
        const r = String(f.reason || "").trim().replace(/[.\s]+$/, ""), p = named(name ? name(f.role) : f.role)
        if (!by[r]) by[r] = []
        if (by[r].indexOf(p) < 0) by[r].push(p)
    }
    const why = Object.keys(by), word = plays ? (ls.effect ? title(ls.effect) : "Moving") : ""
    if (parts.length === 0) return { word: word, line: "", tip: "" }
    // Nothing moves, for one reason (a heat alert has the lights): that says it all.
    if (!plays && parts.length > 1 && why.length === 1 && why[0] !== "" && why[0].length <= 60)
        return { word: word, line: sentence([what]) + " holds still: " + why[0] + ".", tip: "" }
    return { word: word, line: parts.length > 1 ? parts.length + " parts hold still." : sentence(parts) + (many(parts) ? " hold still." : " holds still."),
             tip: why.map(r => sentence(by[r]) + " couldn't play " + what + (r ? ": " + r : "") + ".").join("\n") }
}
