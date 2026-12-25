pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Window
import QtQuick.Layouts
import QtQuick.Controls as Controls
import qs.Commons as Commons
import qs.Ui as Ui
import "../../js/Format.js" as Format
import "../../js/Icons.js" as Icons
import "../../js/LedColor.js" as LedColor
import "../../js/Light.js" as Light
import "../../js/Look.js" as Look
import "../components" as C

// Theme editor page with sticky header (Back, Name, Unsaved badge, Save, ⋯),
// live preview card, Colours palette, the moving light of the whole case,
// expandable Parts list, framed CaseMap screens section, and collapsible
// Advanced card.
FocusScope {
    id: root
    required property var service
    property var initial: null
    property bool shown: true                 // the panel is open: strips play only then
    signal backRequested()
    signal saveRequested(string name, bool apply)
    signal copyRequested(string name, bool keep)
    signal screenRequested(string role, string step)

    readonly property bool hasService: service !== null && service !== undefined
    readonly property var view: hasService ? service.editor : null
    readonly property var draft: hasService && service.editorDraft ? service.editorDraft : (view && view.theme ? view.theme : ({}))
    readonly property bool pending: hasService && service.editPending === true
    readonly property string edState: hasService ? String(service.editorState || "closed") : "closed"
    readonly property string name: view ? String(view.name || "") : hasService ? String(service.editorName || "") : ""
    readonly property string mode: view && view.mode ? String(view.mode) : "edit"
    readonly property var cal: view && view.calibration ? view.calibration : null
    readonly property var limits: view && view.limits ? view.limits : ({})
    readonly property bool lightsOn: hasService && service.lights === "on"
    readonly property var classes: view && view.palette && view.palette.primary && view.palette.primary.shows
        ? Object.keys(view.palette.primary.shows) : []
    readonly property var saved: view && view.saved ? view.saved : ({})
    readonly property bool dirty: pending || (!!view && view.dirty === true)
    readonly property bool unsaved: dirty || mode !== "edit"
    readonly property string block: {
        if (!hasService) return "engine"
        const code = String(service.editorErrorCode || "")
        if (code === "not-v3") return "v2"
        if (code === "no-profile" || code === "engine") return code
        const b = service.canEdit(mode === "edit" ? name : "")
        return b === "auto" ? "" : b
    }
    readonly property var errors: (view && Array.isArray(view.problems) ? view.problems : []).filter(p => p && p.level !== "warn")
    readonly property int overdraw: Commons.Style.space(8)

    property var expanded: ({})
    property var more: ({})
    property bool advanced: false
    property string cursorKey: ""
    property bool keyNav: false
    property string pickerKey: ""
    property string pickerOriginal: ""
    property var recent: []
    property string targetName: ""
    property bool resumed: false
    property bool previewOnOpen: false
    property var items: ({})
    property Item pickerItem: null

    implicitWidth: Commons.Style.space(Icons.PANEL_WIDTH)
    implicitHeight: header.implicitHeight + body.implicitHeight + Commons.Style.space(12)

    // ---- units: groups + roles --------------------------------------------
    readonly property var units: {
        const out = []
        if (!view || !Array.isArray(view.roles)) return out
        const groups = {}
        for (const g of (view.groups || [])) if (g && Array.isArray(g.roles) && g.roles.length > 1) groups[g.group] = g
        const done = {}
        const formFor = k => k === "fan" ? "fan" : k === "strimer" ? "strimer" : "colour"
        for (const r of view.roles) {
            if (!r || !r.role) continue
            const g = r.group ? groups[r.group] : null
            if (g && !done[g.group]) {
                done[g.group] = true
                const kind = g.kind || r.kind
                const fields = kind === "fan" ? { inner: { path: g.path + "/inner" }, outer: { path: g.path + "/outer" } }
                    : kind === "strimer" ? { mode: { path: g.path + "/mode" }, speed: { path: g.path + "/speed" },
                                             direction: { path: g.path + "/direction" }, colors: { path: g.path + "/colors" } }
                    : { colour: { path: g.path } }
                out.push({ id: "@" + g.group, isGroup: true, group: g.group, kind: kind, form: g.light ? "light" : formFor(kind), light: g.light || null,
                           cls: r.class || "", roles: g.roles, base: String(g.path || "/roles/" + g.group), label: Format.groupLabel(g.group), members: g.roles.length, set: g.set === true, fields: fields, depth: 0 })
            }
            out.push({ id: r.role, isGroup: false, role: r.role, group: r.group || "", kind: r.kind, form: r.light ? "light" : r.form || "colour",
                       light: r.light || null, roles: [r.role], base: "/roles/" + Format.ptrEscape(r.role), cls: r.class || "", label: r.label || Format.roleName(r.role), present: r.present !== false,
                       readonly_reason: r.readonly_reason || null, fields: r.fields || {},
                       depth: g || (r.group && view.roles.some(x => x && x.role === r.group)) ? 1 : 0 })
        }
        return out
    }
    readonly property var unitById: {
        const m = {}
        for (const u of units) m[u.id] = u
        m["palette"] = paletteUnit
        m["scene"] = sceneUnit
        return m
    }
    readonly property var paletteUnit: ({ id: "palette", isPalette: true, cls: "", kind: "palette", fields: view && view.palette ? view.palette : {} })

    function parentOf(id) {
        const u = unitById[id]
        if (!u || u.depth === 0) return ""
        if (unitById["@" + u.group]) return "@" + u.group
        return unitById[u.group] ? u.group : ""
    }
    function childrenOf(id) { return units.filter(u => u.depth === 1 && parentOf(u.id) === id) }
    // Names only: a list that is the same again leaves the rows alone, and with
    // them the picker or slider somebody is dragging.
    readonly property string partNames: {
        const out = []
        for (const u of units) {
            if (u.depth !== 0) continue
            out.push(u.id)
            if (isMore(u.id)) for (const c of childrenOf(u.id)) out.push(c.id)
        }
        return out.join("\n")
    }
    readonly property var partRows: partNames === "" ? [] : partNames.split("\n")
    function canon(unit) { return unit && unit.id !== undefined && unitById[unit.id] ? unitById[unit.id] : unit }
    function partTitle(u) {
        u = canon(u)
        if (!u) return ""
        if (u.depth > 0) return String(u.label || "")
        const same = units.filter(x => x.depth === 0 && x.kind === u.kind).length
        return same > 1 ? String(u.label || Format.partName(u.kind)) : Format.partName(u.kind, u.label)
    }
    function resetLabel(u) {
        u = canon(u)
        const p = u ? unitById[parentOf(u.id)] : null
        if (!p) return u && u.light && inScene(u) ? "Follow the moving light" : plainLight(u) ? "Use theme colours" : "Reset this part"
        return ({ fan: "Same as all fans", strimer: "Same as all Strimers", ring: "Same as all rings", board: "Same as the motherboard" })[p.kind]
            || "Same as " + partTitle(p)
    }
    // Colours only, or a Strimer mode, which every theme gives its Strimers.
    function plainLight(u) {
        return !u || !u.light || lightSlots(u).every(s => s.kind === "colour" || s.kind === "list" || (u.kind === "strimer" && s.kind === "mode"))
    }
    function ownColours(u) {
        u = canon(u)
        if (!u) return false
        if (u.form === "readonly") return true
        if (u.form === "light" || u.form === "strimer") return Format.ptrGet(draft, u.base) !== undefined
        for (const n of Object.keys(u.fields || {})) {
            const f = fieldView(u, n)
            if (f && (f.source === "role" || (u.isGroup && f.source === "group"))) return true
        }
        return false
    }
    function partState(u) {
        u = canon(u)
        if (!u) return { text: "", tone: "muted", tip: "", custom: false }
        const own = ownColours(u)
        if (u.present === false) return { text: "Not found", tone: "muted", tip: String(u.label || "") + " isn't connected; it keeps its colours for when it's back.", custom: own }
        if (u.depth > 0) return { text: own ? "Custom" : "", tone: "accent", tip: own ? "This device has its own colours" : "", custom: own }
        const custom = own || childrenOf(u.id).some(k => ownColours(k))
        if (!custom && followsScene(u))
            return { text: Light.MOVING, tone: "muted", tip: "Follows " + Light.title(scene.effect) + ", the moving light of the case", custom: false }
        const single = !u.isGroup && units.filter(x => x.depth === 0 && x.kind === u.kind).length === 1 && u.label && u.label !== Format.partName(u.kind)
        return { text: custom ? "Custom" : "Theme colours", tone: custom ? "accent" : "muted",
                 tip: (single ? String(u.label) + ". " : "") + (custom ? (u.light ? "This theme sets a light of its own here" : "This theme sets its own colours here") : "Follows Main, Second and Accent"), custom: custom }
    }
    function resetPart(id) {
        const u = unitById[id]
        if (!u || !hasService) return
        const path = x => x.isGroup ? "/roles/" + x.group : "/roles/" + Format.ptrEscape(x.role)
        const ops = [{ op: "remove", path: path(u) }]
        if (u.depth === 0) for (const c of childrenOf(id)) ops.push({ op: "remove", path: path(c) })
        if (pickerKey && (pickerKey.indexOf("field:" + id + ":") === 0 || childrenOf(id).some(c => pickerKey.indexOf("field:" + c.id + ":") === 0))) closePicker()
        service.editPatch(ops)
    }

    // ---- optimistic field resolution --------------------------------------
    function dpal(applySafe) { return LedColor.drawn(draft.palette, applySafe === false) }
    function derived(kind, name) {
        const d = dpal(true)
        const mo = draft.motion || {}
        if (kind === "fan") return name === "inner" ? d.primary : d.secondary
        if (kind === "strimer") return name === "mode" ? (mo.mode || "Drizzling") : name === "speed" ? (mo.speed === undefined ? 2 : mo.speed)
            : name === "direction" ? (mo.direction || "Clockwise") : [d.primary, d.secondary, d.accent, d.primary, d.secondary, d.accent]
        if (kind === "gpu") return name === "stops" ? [d.primary, d.secondary] : null
        if (kind === "ram") return name === "stops" ? [d.primary, d.accent, d.secondary] : name === "span" ? "across" : null
        return d.accent
    }
    function localHints(value, cls) {
        if (Array.isArray(value)) return value.map(v => LedColor.hints(String(v), cls, cal))
        return typeof value === "string" ? LedColor.hints(value, cls, cal) : []
    }
    function localShows(value, cls) {
        if (Array.isArray(value)) return value.map(v => LedColor.shows(String(v), cls, cal))
        return typeof value === "string" ? LedColor.shows(value, cls, cal) : ""
    }
    function fieldView(unit, fname) {
        unit = canon(unit)
        if (!unit || !unit.fields) return null
        const lf = lightField(unit, fname)
        if (lf) {
            const c = lf.slot && lf.name === "colours" ? lf.slot.colours : null
            return c ? { value: c.value, source: c.source || "", path: c.path, shows: c.shows, hints: c.hints || [] } : null
        }
        if (unit.isPalette) {
            const pv = unit.fields[fname] || {}
            const own = Format.ptrGet(draft, "/palette/" + fname)
            const set = own !== undefined && own !== null
            const raw = dpal(false)
            const value = set ? LedColor.norm(own) : !pending || fname === "alert" ? String(pv.value || "") : raw[fname]
            const fresh = !pending && value === pv.value
            const safeOn = (draft.palette || {}).led_safe !== false
            const use = fname === "alert" ? value : safeOn ? LedColor.ledSafe(value) : value
            return { value: value, source: set ? "set" : "derived", path: "/palette/" + fname, from: pv.from || "",
                     hints: fname === "alert" ? [] : fresh && pv.hints ? pv.hints : LedColor.paletteHints(value, use, classes, cal),
                     shows: fresh && pv.shows && classes.length ? pv.shows[classes[0]] || "" : classes.length ? LedColor.shows(use, classes[0], cal) : "" }
        }
        const f = unit.fields[fname]
        if (!f) return null
        if (!unit.isGroup && !pending && f.value !== undefined)
            return { value: f.value, source: f.source || "", path: f.path, shows: f.shows, hints: f.hints || [] }
        let value, source
        const own = Format.ptrGet(draft, f.path)
        if (unit.isGroup) {
            const gv = Format.ptrGet(draft, "/roles/" + unit.group)
            if (unit.kind === "fan" && typeof gv === "string") { value = gv; source = "group" }
            else if (own !== undefined && own !== null) { value = own; source = "group" }
            else { value = derived(unit.kind, fname); source = "palette" }
        } else if (own !== undefined && own !== null && !(typeof own === "object" && !Array.isArray(own) && fname === "colour")) {
            value = own; source = "role"
        } else {
            const whole = Format.ptrGet(draft, "/roles/" + unit.role)
            const gv = unit.group ? Format.ptrGet(draft, "/roles/" + unit.group) : undefined
            const tail = String(f.path).slice(("/roles/" + Format.ptrEscape(unit.role)).length)
            const g = unit.group ? Format.ptrGet(draft, "/roles/" + Format.ptrEscape(unit.group) + tail) : undefined
            if (unit.kind === "fan" && typeof whole === "string") { value = whole; source = "role" }
            else if (g !== undefined && g !== null) { value = g; source = "group" }
            else if (unit.kind === "fan" && typeof gv === "string") { value = gv; source = "group" }
            else { value = derived(unit.kind, fname); source = "palette" }
        }
        return { value: value, source: source, path: f.path, shows: localShows(value, unit.cls), hints: localHints(value, unit.cls) }
    }
    function unitShape(unit) {
        unit = canon(unit)
        if (!unit || unit.form !== "gradient") return ""
        const own = Format.ptrGet(draft, "/roles/" + Format.ptrEscape(unit.role))
        if (typeof own === "string") return "solid"
        if (own && typeof own === "object") return "gradient"
        const s = unit.fields && unit.fields.shape ? unit.fields.shape.value : ""
        return pending ? "gradient" : (s === "solid" || s === "colour" ? "solid" : "gradient")
    }
    function unitColours(unit) {
        unit = canon(unit)
        const out = []
        const add = v => { if (Array.isArray(v)) v.forEach(add); else if (LedColor.isHex(v)) out.push(LedColor.norm(v))
                           else if (v && typeof v === "object") Object.keys(v).filter(k => k.charAt(0) !== "_").forEach(k => add(v[k])) }
        if (!unit) return out
        if (unit.light) {
            for (const s of lightSlots(unit)) {
                if (s.kind === "strands") for (const t of s.strands || []) add((t.colors || [])[0])
                else add(s.colours ? s.colours.value : null)
            }
            return out
        }
        if (unit.form === "readonly") { add(Format.ptrGet(draft, unit.isGroup ? "/roles/" + unit.group : "/roles/" + Format.ptrEscape(unit.role))); return out }
        if (unit.form === "gradient") {
            if (unitShape(unit) === "solid") { const c = fieldView(unit, "colour"); add(c ? c.value : null) }
            else { const s = fieldView(unit, "stops"); add(s ? s.value : null) }
            if (out.length === 0) { const c = fieldView(unit, "colour"); add(c ? c.value : null) }
            return out
        }
        for (const n of ["inner", "outer", "colour", "colors"]) if (unit.fields && unit.fields[n]) { const v = fieldView(unit, n); add(v ? v.value : null) }
        return out
    }
    function warnCount(hints) { return Array.isArray(hints) ? hints.filter(h => h && h.level === "warn").length : 0 }

    // ---- writes -----------------------------------------------------------
    function fieldPath(unit, fname) {
        if (unit.isPalette) return "/palette/" + fname
        if (fname === "colour" && unit.form === "gradient") return "/roles/" + Format.ptrEscape(unit.role)
        const f = unit.fields ? unit.fields[fname] : null
        return f && f.path ? String(f.path) : ""
    }
    function setField(unit, fname, value, index) {
        unit = canon(unit)
        if (!hasService || !unit) return
        const lf = lightField(unit, fname)
        if (lf) {
            if (!lf.slot || lf.name !== "colours") return
            const list = lf.slot.colours.value.slice()
            list[Math.max(0, index)] = value
            changeLight(unit, lf.tag, { colours: list })
            return
        }
        const path = fieldPath(unit, fname)
        if (!path) return
        if (index !== undefined && index >= 0) {
            const cur = fieldView(unit, fname)
            const list = cur && Array.isArray(cur.value) ? cur.value.slice() : []
            list[index] = value
            const own = Format.ptrGet(draft, path)
            if (Array.isArray(own) && own.length === list.length) service.editSet(path + "/" + index, value)
            else if (fname === "stops") setStops(unit, list)
            else service.editSet(path, list)
            return
        }
        service.editSet(path, value)
    }
    function setStops(unit, list) {
        unit = canon(unit)
        const base = "/roles/" + Format.ptrEscape(unit.role)
        const own = Format.ptrGet(draft, base)
        if (own && typeof own === "object" && !Array.isArray(own)) service.editSet(base + "/gradient", list)
        else {
            const v = { gradient: list }
            if (unit.kind === "ram") { const sp = fieldView(unit, "span"); v.span = sp && sp.value ? sp.value : "across" }
            service.editSet(base, v)
        }
    }
    function setShape(unit, shape) {
        unit = canon(unit)
        if (unitShape(unit) === shape) return
        const base = "/roles/" + Format.ptrEscape(unit.role)
        const stops = fieldView(unit, "stops")
        const colour = fieldView(unit, "colour")
        if (pickerKey.indexOf("field:" + unit.id + ":") === 0) closePicker()
        if (shape === "solid") service.editSet(base, stops && Array.isArray(stops.value) && stops.value.length ? stops.value[0] : (colour ? colour.value : dpal(true).accent))
        else {
            const c = colour && LedColor.isHex(colour.value) ? LedColor.norm(colour.value) : dpal(true).primary
            const list = [c, LedColor.mix(c, "000000", 0.35)]
            const v = { gradient: list }
            if (unit.kind === "ram") v.span = "across"
            service.editSet(base, v)
        }
    }
    function addStop(unit) {
        unit = canon(unit)
        const s = fieldView(unit, "stops")
        const list = s && Array.isArray(s.value) ? s.value.slice() : []
        const last = list.length ? list[list.length - 1] : dpal(true).primary
        list.push(last)
        setStops(unit, list)
    }
    function removeStop(unit, index) {
        unit = canon(unit)
        const s = fieldView(unit, "stops")
        const list = s && Array.isArray(s.value) ? s.value.slice() : []
        list.splice(index, 1)
        if (pickerKey.indexOf("field:" + unit.id + ":stops/") === 0) closePicker()
        setStops(unit, list)
    }
    function replaceWithOne(unit) {
        unit = canon(unit)
        const base = unit.isGroup ? "/roles/" + unit.group : "/roles/" + Format.ptrEscape(unit.role)
        const cur = Format.ptrGet(draft, base)
        let first = null
        const find = v => { if (first) return; if (LedColor.isHex(v)) first = LedColor.norm(v); else if (Array.isArray(v)) v.forEach(find); else if (v && typeof v === "object") Object.keys(v).forEach(k => find(v[k])) }
        find(cur)
        const c = first || dpal(true).accent
        service.editSet(base, unit.kind === "fan" ? { inner: c, outer: c } : c)
    }
    function resetKey(k) {
        const p = parseKey(k)
        if (!p) return
        if (p.kind === "reset") { resetPart(p.id); return }
        if (p.unit && p.unit.isPalette) { service.editReset("/palette/" + p.field); return }
        if (p.kind === "unit" && p.unit) { resetPart(p.unit.id); return }
        if (k === "scene") { setScene("off"); return }
        if (k === "variations") { setVariation("original"); return }
        if (p.kind === "field" && p.unit) {
            const lf = lightField(p.unit, p.field)
            if (lf) { resetLightField(p.unit, lf); return }
            const path = fieldPath(p.unit, p.field)
            if (path) service.editReset(path)
        }
    }

    // ---- light: kinds, slots and settings (contract v1.6) -------------------
    // What a part shows, which kinds it can take and their limits are the
    // engine's (`light`, `scene` and `limits`); js/Light.js words and patches them.
    readonly property var scene: view && view.scene ? view.scene : null
    readonly property var sceneUnit: ({ id: "scene", isScene: true, kind: "scene", form: "light", depth: 0, cls: classes[0] || "", fields: {}, base: "/scene",
        roles: scene ? (scene.covers || []).concat(scene.own || []) : [],
        light: scene ? { slots: scene.effect ? [{ slot: "all", kind: "effect", name: scene.effect, path: "/scene", source: "scene", source_path: "/scene",
                                                  colours: scene.colours || { path: "/scene/colors", value: [] }, settings: scene.settings || {}, offset: null }] : [],
                         choices: { effects: true } } : null })
    property bool sceneOpen: false
    property var split: ({})                  // units whose two bars are shown apart though they are still alike
    property var strandsOpen: ({})
    property var settingsOpen: ({})           // "unit/slot": how its moving light moves is shown

    // "inner.colours" -> {tag, name, slot}; null for a field of the older forms.
    function lightField(u, fname) {
        const cut = String(fname || "").indexOf(".")
        if (!u || cut < 0) return null
        const tag = fname.slice(0, cut)
        return { tag: tag, name: fname.slice(cut + 1), slot: lightSlot(u, tag) }
    }
    function lightLegacy(u) { return !!u && u.kind === "strimer" && !u.light }
    function movingColours() { return LedColor.moving(draft.palette) }
    function usualColours(u, s) {
        const d = dpal(true)
        if (s.kind === "colour") return [u.kind === "fan" ? (s.slot === "outer" ? d.secondary : d.primary) : d.accent]
        if (u.kind === "strimer" && s.kind === "mode") return derived("strimer", "colors")
        return movingColours()
    }
    function lightSlots(u) {
        u = canon(u)
        if (!u) return []
        if (lightLegacy(u)) {
            const f = {}
            for (const n of ["mode", "speed", "direction", "colors"]) f[n] = fieldView(u, n) || {}
            return [Light.slotFromFields(f, limits, u.base)]
        }
        if (!u.light) return []
        let list = (u.light.slots || []).filter(s => s && s.path)
        const whole = Light.isWhole(Format.ptrGet(draft, u.base))
        if (u.kind === "fan" && list.length === 1 && split[u.id]) list = ["inner", "outer"].map(b => Light.moved(list[0], u.base + "/" + b, b))
        else if (list.length === 2 && whole && pending && !split[u.id]) list = [Light.moved(list[0], u.base, "all")]
        return list.map(s => {
            const o = pending ? Light.overlay(s, draft, usualColours(u, s)) : Object.assign({}, s, { settings: Object.assign({}, s.settings) })
            if (!u.isScene) o.part = (u.roles || []).length > 1 ? "group" : "one"
            if (u.kind === "ram" && s.kind === "gradient" && !o.settings.span) {
                const own = Format.ptrGet(draft, u.base + "/span"), f = u.fields && u.fields.span ? u.fields.span.value : ""
                o.settings.span = { path: u.base + "/span", value: own || f || "across", range: null, options: limits.ram_spans || ["across", "stick"] }
            }
            if (s.kind === "strands") {
                const at = p => { const v = p ? Format.ptrGet(draft, p) : null; return v && Array.isArray(v.strands) ? v.strands : null }
                o.strands = at(s.path) || at(s.source_path) || s.strands || []
            }
            if (pending && o.colours && s.colours && String(o.colours.value) !== String(s.colours.value))
                o.colours = Object.assign({}, o.colours, { hints: localHints(o.colours.value, u.cls), shows: localShows(o.colours.value, u.cls) })
            return o
        })
    }
    function lightSlot(u, tag) {
        const list = lightSlots(u), m = /^s(\d+)$/.exec(String(tag))
        if (!m) return list.find(s => s.slot === tag) || null
        const all = list.find(s => s.kind === "strands")
        if (!all || !all.strands[Number(m[1])]) return null
        const s = Light.strandSlot(all, Number(m[1]), limits, movingColours())
        s.colours.hints = localHints(s.colours.value, u.cls)
        s.colours.shows = localShows(s.colours.value, u.cls)
        return s
    }
    function changeLight(u, tag, change) {
        u = canon(u)
        if (lightLegacy(u)) {
            if (change.colours) setField(u, "colors", change.colours)
            for (const k of Object.keys(change.settings || {})) setField(u, k, change.settings[k])
            return
        }
        const slots = lightSlots(u), m = /^s(\d+)$/.exec(String(tag))
        let i = slots.findIndex(s => s.slot === tag)
        if (m) {
            i = slots.findIndex(s => s.kind === "strands")
            if (i >= 0) change = { strands: Light.strandsWith(slots[i], Number(m[1]), change, limits, movingColours()) }
        }
        if (i >= 0) service.editPatch(Light.patch(draft, u.base, slots, i, change, limits, u.kind === "strimer"))
    }
    function setLightSetting(u, tag, name, value) { changeLight(u, tag, Light.withSetting(lightSlot(u, tag), name, value, limits)) }
    function changeColours(u, tag, list) {
        const s = lightSlot(u, tag)
        if (s) changeLight(u, tag, Light.withColours(s, list, limits))
    }
    // The new one starts as the last one, with its picker open.
    function addColour(u, tag) {
        const s = lightSlot(u, tag)
        if (!s || s.colours.value.length >= Light.colourRange(s)[1]) return
        const list = s.colours.value.slice()
        list.push(list[list.length - 1] || dpal(true).primary)
        closePicker()
        changeColours(u, tag, list)
        togglePicker("field:" + u.id + ":" + tag + ".colours/" + (list.length - 1))
    }
    function removeColour(u, tag, i) {
        const s = lightSlot(u, tag)
        if (!s || s.colours.value.length <= Light.colourRange(s)[0]) return
        const list = s.colours.value.slice(), k = "field:" + u.id + ":" + tag + ".colours/"
        list.splice(i, 1)
        if (pickerKey.indexOf(k) === 0) closePicker()
        changeColours(u, tag, list)
        if (cursorKey.indexOf(k) === 0) cursorKey = k + Math.min(i, list.length - 1)
    }
    function moveColour(u, tag, i, d) {
        const s = lightSlot(u, tag), to = i + d
        if (!s || to < 0 || to >= s.colours.value.length) return
        const list = s.colours.value.slice(), k = "field:" + u.id + ":" + tag + ".colours/"
        list.splice(to, 0, list.splice(i, 1)[0])
        changeLight(u, tag, { colours: list })
        if (pickerKey === k + i) pickerKey = k + to
        cursorKey = k + to
    }
    // An effect without colours of its own uses the theme's.
    function canFollowPalette(u, tag) {
        const s = lightSlot(u, tag)
        return !!s && s.kind === "effect" && !!s.colours && Format.ptrGet(draft, s.colours.path) !== undefined
    }
    function followPalette(u, tag) {
        const s = lightSlot(u, tag)
        if (s && s.colours) { closePicker(); service.editReset(s.colours.path) }
    }
    function resetLightField(u, lf) {
        const s = lf.slot
        if (!s) { if (!u.isScene) resetPart(u.id); return }
        const at = lf.name === "colours" ? (s.kind === "effect" || s.kind === "mode" ? s.colours.path : "") : s.settings && s.settings[lf.name] ? s.settings[lf.name].path : ""
        if (s.strand === undefined && at && Format.ptrGet(draft, at) !== undefined) service.editReset(at)
        else if (!u.isScene && s.strand === undefined) resetPart(u.id)
    }

    // ---- kinds. The engine carries the colours over (`theme light`).
    function whereOf(u) { return u.isScene ? "scene" : u.isGroup ? u.group : u.role }
    function kindPending(u, tag) {
        u = canon(u)
        if (!hasService || !u || lightLegacy(u)) return ""
        const all = (service.lightNow ? [service.lightNow] : []).concat(service.lightQueue || [])
        const mine = all.filter(x => x && x.where === whereOf(u) && (x.bar === "" || x.bar === tag || tag === "all"))
        return mine.length ? String(mine[mine.length - 1].choice) : ""
    }
    function partLabel(id) {
        const u = units.find(x => x.role === id || (x.isGroup && x.group === id))
        return u ? partTitle(u) : Format.roleName(id)
    }
    function lightNoteFor(u) {
        u = canon(u)
        const n = hasService && u ? service.lightNote : null
        if (!n || n.where !== whereOf(u)) return null
        if (n.level === "urgent") return n
        // The engine's own words stay a hover away.
        const all = [n.text].concat(n.tip ? n.tip.split("\n") : []), text = Light.noteText(all[0], n.where, partLabel)
        return text === "" ? null : { text: text, level: "", tip: all.join("\n") }
    }
    // What the engine says this part's light really does.
    function lightWarning(u) {
        u = canon(u)
        for (const w of (u && view && Array.isArray(view.warnings) ? view.warnings : [])) {
            const at = String(w && w.path || ""), text = at === u.base || at.indexOf(u.base + "/") === 0 ? Light.warningText(w) : ""
            if (text !== "") return { text: text, level: "", tip: "" }
        }
        return null
    }
    function pickKind(u, tag, choice) {
        u = canon(u)
        const s = lightSlot(u, tag)
        if (lightLegacy(u)) { setField(u, "mode", choice); return }
        if (/^s\d+$/.test(tag)) { if (s && s.name !== choice) changeLight(u, tag, { mode: choice }); return }
        // A light it only follows becomes its own when picked again.
        if (s && Light.choiceOf(s) === choice && s.source !== "scene" && kindPending(u, tag) === "") return
        if (pickerKey.indexOf("field:" + u.id + ":") === 0) closePicker()
        service.setLight(whereOf(u), choice, tag === "inner" || tag === "outer" ? tag : "")
    }
    property string lightMenuKey: ""
    function openKinds(u, tag, item) {
        u = canon(u)
        const s = lightSlot(u, tag), strand = /^s\d+$/.test(tag)
        const list = lightLegacy(u) ? Light.legacyOptions(limits)
            : strand ? Light.modesOf(limits, "strand").map(m => ({ value: m.mode, label: Light.modeTitle(m.mode), text: "", effect: "", group: "" }))
            : Light.options(u.light ? u.light.choices : null, limits, s ? Light.choiceOf(s) : "")
        const usual = {}
        for (const e of (limits.effects || [])) usual[e.name] = e.defaults || {}
        const own = s && s.colours && s.colours.value.length > 1 ? s.colours.value : movingColours()
        lightMenuKey = "field:" + u.id + ":" + tag + ".kind"
        lightMenu.openAt(item, list, s ? Light.choiceOf(s) : "", { colours: own.slice(0, 8), defaults: usual, done: v => pickKind(u, tag, v) })
    }

    // ---- a fan's two bars, a cable's strands
    function canSplit(u) {
        u = canon(u)
        return !!u && u.kind === "fan" && !!u.light && lightSlots(u).every(s => s.source !== "scene")
    }
    function setSplit(u, on) {
        u = canon(u)
        const slots = lightSlots(u)
        if (on === slots.length > 1) return
        if (pickerKey.indexOf("field:" + u.id + ":") === 0) closePicker()
        const next = Object.assign({}, split)
        if (on) next[u.id] = true
        else delete next[u.id]
        split = next
        // Together: the inner bar's light for both, unless they were alike.
        if (!on && (u.light.slots || []).length > 1) service.editPatch(Light.join(u.base, slots, limits))
    }
    function isStrandOpen(u, i) { return strandsOpen[u.id + "/" + i] === true }
    function toggleStrand(u, i) {
        const k = u.id + "/" + i, next = Object.assign({}, strandsOpen)
        if (next[k]) delete next[k]
        else next[k] = true
        if (!next[k] && pickerKey.indexOf("field:" + u.id + ":s" + i + ".") === 0) closePicker()
        strandsOpen = next
    }

    function isSettingsOpen(u, tag) { return settingsOpen[u.id + "/" + tag] === true }
    function toggleSettings(u, tag) {
        const k = u.id + "/" + tag, next = Object.assign({}, settingsOpen)
        if (next[k]) delete next[k]
        else next[k] = true
        settingsOpen = next
    }

    // ---- variations: the theme in a few related colours (`theme vary`)
    property bool variationsOpen: false
    readonly property bool variationsShown: hasService && service.variationsAvailable === true
    readonly property var variations: variationsShown && Array.isArray(service.variations) ? service.variations : null
    // The one just picked, else the one the draft is in; "" when it was changed since.
    readonly property string variationNow: {
        if (!variationsShown || !view) return ""
        const waiting = (service.lightNow ? [service.lightNow] : []).concat(service.lightQueue || []).filter(x => x && x.where === "variation")
        return waiting.length ? String(waiting[waiting.length - 1].choice) : view.vary ? String(view.vary.name || "") : "original"
    }
    readonly property var variationNote: hasService && service.lightNote && service.lightNote.where === "variation" ? service.lightNote : null
    function toggleVariations() { variationsOpen = !variationsOpen; if (variationsShown) service.wantVariations(variationsOpen) }
    function setVariation(name) {
        if (name === variationNow) return
        closePicker()
        service.setVariation(name)
    }
    function stepVariation(d) {
        const all = (variations || []).map(v => String(v.name)), i = all.indexOf(variationNow)
        if (all.length > 1) setVariation(all[i < 0 ? 0 : (i + d + all.length) % all.length])
    }
    onVariationsShownChanged: if (variationsShown && variationsOpen) service.wantVariations(true)

    // ---- the moving light of the whole case
    readonly property bool sceneShown: !!scene && Array.isArray(limits.effects) && limits.effects.length > 0
    function inScene(u) { return !!scene && !!scene.effect && sceneUnit.roles.some(r => (u.roles || []).indexOf(r) >= 0) }
    function followsScene(u) { return !!scene && !!scene.effect && !!u.light && lightSlots(u).some(s => s.source === "scene") }
    function setScene(choice) {
        const now = kindPending(sceneUnit, "all") || (scene && scene.effect ? String(scene.effect) : "off")
        if (choice === now) return
        if (pickerKey.indexOf("field:scene:") === 0) closePicker()
        service.setLight("scene", choice, "")
    }
    function stepScene(d) {
        const all = ["off"].concat((limits.effects || []).map(e => String(e.name)))
        const now = kindPending(sceneUnit, "all") || (scene && scene.effect ? String(scene.effect) : "off")
        setScene(all[(Math.max(0, all.indexOf(now)) + d + all.length) % all.length])
    }
    function followScene() {
        const ops = Light.followOps(draft, scene, view ? view.groups : [])
        if (ops.length) { closePicker(); service.editPatch(ops) }
    }
    function toggleSceneOpen() {
        if (sceneOpen && pickerKey.indexOf("field:scene:") === 0) closePicker()
        sceneOpen = !sceneOpen
    }
    function lightRows(u) {
        const b = "field:" + u.id + ":", r = []
        const controls = (tag, s) => {
            const n = Light.colourRange(s)
            if (s.kind !== "colour" && n[1] > 0) {
                for (let i = 0; i < s.colours.value.length; i++) r.push(b + tag + ".colours/" + i)
                if (n[1] > n[0]) r.push(b + tag + ".add")
                if (canFollowPalette(u, tag)) r.push(b + tag + ".palette")
            }
            if (Light.folds(s)) { r.push(b + tag + ".more"); if (!isSettingsOpen(u, tag)) return }
            const names = Light.settingsOf(s)
            for (const k of names.filter(Light.isSlider).concat(names.filter(x => !Light.isSlider(x)))) r.push(b + tag + "." + k)
        }
        if (u.isScene) { const s = lightSlot(u, "all"); if (s) controls("all", s); return r }
        if (canSplit(u)) r.push(b + "bars")
        for (const s of lightSlots(u)) {
            r.push(b + s.slot + ".kind")
            if (s.source === "scene" || s.kind === "list") continue
            if (s.kind === "colour") { r.push(b + s.slot + ".colours/0"); continue }
            if (s.kind !== "strands") { controls(s.slot, s); continue }
            for (let i = 0; i < (s.strands || []).length; i++) {
                r.push(b + "s" + i + ".open")
                if (!isStrandOpen(u, i)) continue
                r.push(b + "s" + i + ".kind")
                controls("s" + i, lightSlot(u, "s" + i))
            }
        }
        return r
    }

    // ---- registration & scroll --------------------------------------------
    function register(k, item) { items[k] = item }
    function unregister(k, item) { if (items[k] === item) delete items[k] }
    function showItem(item) {
        if (!item || !item.mapToItem) return
        const y = item.mapToItem(scroller.contentItem, 0, 0).y
        if (y < scroller.contentY) scroller.contentY = Math.max(0, y - Commons.Style.space(4))
        else if (y + item.height > scroller.contentY + scroller.height)
            scroller.contentY = Math.min(y + item.height - scroller.height + Commons.Style.space(4), Math.max(0, scroller.contentHeight - scroller.height))
    }

    // ---- keyboard rows ----------------------------------------------------
    function parseKey(k) {
        k = String(k || "")
        if (k.indexOf("pal:") === 0) return { kind: "field", unit: paletteUnit, field: k.slice(4), index: -1 }
        if (k.indexOf("unit:") === 0) return { kind: "unit", unit: unitById[k.slice(5)] || null }
        if (k.indexOf("reset:") === 0) return { kind: "reset", id: k.slice(6) }
        if (k.indexOf("more:") === 0) return { kind: "more", id: k.slice(5) }
        if (k.indexOf("field:") === 0) {
            const rest = k.slice(6)
            const cut = rest.lastIndexOf(":")
            const id = rest.slice(0, cut)
            const f = rest.slice(cut + 1).split("/")
            return { kind: "field", unit: unitById[id] || null, field: f[0], index: f.length > 1 ? Number(f[1]) : -1 }
        }
        return { kind: "action", key: k }
    }
    function fieldRows(u) {
        const b = "field:" + u.id + ":"
        const r = []
        if (u.form === "light" || u.form === "strimer") return lightRows(u)
        if (u.form === "fan") r.push(b + "inner", b + "outer")
        else if (u.form === "colour") r.push(b + "colour")
        else if (u.form === "gradient") {
            r.push(b + "shape")
            if (unitShape(u) === "solid") r.push(b + "colour")
            else {
                const s = fieldView(u, "stops")
                const n = s && Array.isArray(s.value) ? s.value.length : 0
                for (let i = 0; i < n; i++) r.push(b + "stops/" + i)
                r.push(b + "add")
                if (u.kind === "ram") r.push(b + "span")
            }
        } else if (u.form === "readonly") r.push(b + "replace")
        return r
    }
    readonly property var rows: {
        const r = ["preview"]
        for (const k of ["primary", "secondary", "accent"]) r.push("pal:" + k)
        if (variationsShown) {
            r.push("variations-more")
            if (variationsOpen && variations && variations.length > 1) r.push("variations")
        }
        if (sceneShown) {
            r.push("scene")
            if (scene && scene.effect) {
                if ((scene.own || []).length) r.push("scene-follow")
                r.push("scene-more")
                if (sceneOpen) for (const f of lightRows(sceneUnit)) r.push(f)
            }
        }
        const addUnit = u => {
            r.push("unit:" + u.id)
            if (!expanded[u.id]) return
            for (const f of fieldRows(u)) r.push(f)
            if (partState(u).custom && u.form !== "readonly") r.push("reset:" + u.id)
            if (u.depth === 0 && childrenOf(u.id).length) {
                r.push("more:" + u.id)
                if (isMore(u.id)) for (const c of childrenOf(u.id)) addUnit(c)
            }
        }
        for (const u of units) if (u.depth === 0) addUnit(u)
        if (screensShown) {
            for (const role of screenOrder) r.push("scr:" + role)
            if (screensLine.action !== "") r.push("scr-action")
        }
        r.push("advanced")
        if (advanced) {
            r.push("ledsafe")
            if (cal && cal.enabled) r.push("calib")
            r.push("pal:alert")
        }
        return r
    }
    function isExpanded(id) { return expanded[id] === true }
    function isMore(id) { return more[id] === true }
    function toggleExpand(id) {
        const e = Object.assign({}, expanded)
        if (e[id]) delete e[id]
        else e[id] = true
        if (!e[id] && String(pickerKey).indexOf("field:" + id + ":") === 0) closePicker()
        expanded = e
    }
    function toggleMore(id) {
        const m = Object.assign({}, more)
        if (m[id]) delete m[id]
        else m[id] = true
        if (!m[id] && childrenOf(id).some(c => String(pickerKey).indexOf("field:" + c.id + ":") === 0)) closePicker()
        more = m
    }
    function moveCursor(d) {
        keyNav = true
        const r = rows
        let i = r.indexOf(cursorKey)
        i = i < 0 ? (d > 0 ? 0 : r.length - 1) : Math.max(0, Math.min(r.length - 1, i + d))
        cursorKey = r[i] || ""
        Qt.callLater(() => showItem(items[cursorKey] || null))
    }

    // ---- inline colour picker ---------------------------------------------
    readonly property var pickerRef: pickerKey ? parseKey(pickerKey) : null
    readonly property var pickerView: pickerRef && pickerRef.unit ? fieldView(pickerRef.unit, pickerRef.field) : null
    readonly property string pickerValue: {
        if (!pickerView) return ""
        const v = pickerRef.index >= 0 && Array.isArray(pickerView.value) ? pickerView.value[pickerRef.index] : pickerView.value
        return LedColor.norm(v) || ""
    }
    readonly property var pickerHints: {
        if (!pickerView || !pickerValue) return []
        const h = pickerView.hints
        const one = pickerRef.index >= 0 ? (Array.isArray(h) ? h[pickerRef.index] : []) : h
        return Array.isArray(one) ? one : []
    }
    readonly property string pickerShows: {
        if (!pickerView || !pickerValue) return ""
        const s = pickerView.shows
        const one = pickerRef.index >= 0 ? (Array.isArray(s) ? s[pickerRef.index] : "") : s
        return LedColor.norm(one) || ""
    }
    readonly property var paletteSwatches: {
        const out = []
        for (const k of ["primary", "secondary", "accent"]) {
            const f = fieldView(paletteUnit, k)
            if (f && LedColor.isHex(f.value)) out.push({ hex: LedColor.norm(f.value), label: Format.colourRole(k) })
        }
        return out
    }
    function togglePicker(k) {
        if (pickerKey === k) { closePicker(); return }
        closePicker()
        pickerKey = k
        pickerOriginal = pickerValue
        cursorKey = k
    }
    function closePicker() {
        if (pickerKey && pickerValue && pickerValue !== pickerOriginal) {
            const r = [pickerValue].concat(recent.filter(c => c !== pickerValue))
            recent = r.slice(0, 6)
        }
        pickerKey = ""
        pickerOriginal = ""
        pickerItem = null
        root.forceActiveFocus()
    }
    function pickColour(hex) {
        if (!pickerRef || !pickerRef.unit) return
        setField(pickerRef.unit, pickerRef.field, hex, pickerRef.index)
    }
    readonly property Component pickerComponent: Component {
        C.ColorPicker {
            id: picker
            hex: root.pickerValue
            original: root.pickerOriginal
            swatches: root.paletteSwatches
            recent: root.recent
            shows: root.pickerShows
            hints: root.pickerHints
            onPicked: function(h) { root.pickColour(h) }
            onDoneRequested: root.closePicker()
            onEscapeRequested: root.forceActiveFocus()
            Component.onCompleted: root.pickerItem = picker
        }
    }

    // ---- activation & stepping --------------------------------------------
    function activate(k) {
        const p = parseKey(k)
        if (k === "preview") { service.setPreviewEnabled(!service.previewEnabled); return }
        if (k === "advanced") { advanced = !advanced; return }
        if (k === "ledsafe") { toggleLedSafe(); return }
        if (k === "calib") { toggleCalibrated(); return }
        if (k.indexOf("scr:") === 0) { openScreen(k.slice(4), ""); return }
        if (k === "scr-action") { screensAct(); return }
        if (k === "variations-more") { toggleVariations(); return }
        if (k === "variations") { stepVariation(1); return }
        if (k === "scene") { stepScene(1); return }
        if (k === "scene-follow") { followScene(); return }
        if (k === "scene-more") { toggleSceneOpen(); return }
        if (!p) return
        if (p.kind === "reset") { resetPart(p.id); return }
        if (p.kind === "more") { toggleMore(p.id); return }
        if (p.kind === "unit" && p.unit) { toggleExpand(p.unit.id); return }
        if (p.kind === "field" && p.unit) {
            const f = p.field, lf = lightField(p.unit, f)
            if (lf) {
                if (kindPending(p.unit, lf.tag) !== "" && lf.name !== "kind") return
                if (lf.name === "colours") togglePicker(k)
                else if (lf.name === "kind") openKinds(p.unit, lf.tag, items[k] || null)
                else if (lf.name === "add") addColour(p.unit, lf.tag)
                else if (lf.name === "palette") followPalette(p.unit, lf.tag)
                else if (lf.name === "open") toggleStrand(p.unit, Number(lf.tag.slice(1)))
                else if (lf.name === "more") toggleSettings(p.unit, lf.tag)
                else step(k, 1)
                return
            }
            if (f === "bars") { step(k, 1); return }
            if (p.unit.isPalette || f === "inner" || f === "outer" || f === "colour" || (f === "stops" && p.index >= 0)) { togglePicker(k); return }
            if (f === "add") { addStop(p.unit); return }
            if (f === "replace") { replaceWithOne(p.unit); return }
            if (f === "shape" || f === "span") { step(k, 1); return }
        }
    }
    function step(k, d) {
        if (k === "advanced") { if ((d > 0) !== advanced) advanced = d > 0; return true }
        if (k === "variations-more") { if ((d > 0) !== variationsOpen) toggleVariations(); return true }
        if (k === "variations") { stepVariation(d); return true }
        if (k === "scene") { stepScene(d); return true }
        if (k === "scene-more") { if ((d > 0) !== sceneOpen) toggleSceneOpen(); return true }
        const p = parseKey(k)
        if (p && p.kind === "more") { if ((d > 0) !== isMore(p.id)) toggleMore(p.id); return true }
        if (!p || !p.unit) return false
        if (p.kind === "unit") {
            if ((d > 0) !== isExpanded(p.unit.id)) toggleExpand(p.unit.id)
            return true
        }
        const u = p.unit
        if (p.field === "bars") { setSplit(u, lightSlots(u).length < 2); return true }
        const lf = lightField(u, p.field)
        if (lf) {
            if (lf.name === "open") { if ((d > 0) !== isStrandOpen(u, Number(lf.tag.slice(1)))) toggleStrand(u, Number(lf.tag.slice(1))); return true }
            if (lf.name === "more") { if ((d > 0) !== isSettingsOpen(u, lf.tag)) toggleSettings(u, lf.tag); return true }
            const set = lf.slot && lf.slot.settings ? lf.slot.settings[lf.name] : null
            if (!set || kindPending(u, lf.tag) !== "") return false
            const lo = lf.name === "period" ? Light.shortestRound(lf.slot, limits, lf.slot.colours.value.length) : 0
            const next = Light.stepSetting(lf.name, set.value, d, lf.name === "period" ? { range: [lo, set.range ? set.range[1] : 600] } : set)
            if (next !== set.value) setLightSetting(u, lf.tag, lf.name, next)
            return true
        }
        const cycle = (list, cur) => list[(Math.max(0, list.indexOf(cur)) + d + list.length) % list.length]
        if (p.field === "span") { const v = fieldView(u, "span"); setField(u, "span", cycle(limits.ram_spans || ["across", "stick"], v ? v.value : "across")); return true }
        if (p.field === "shape") { setShape(u, unitShape(u) === "solid" ? "gradient" : "solid"); return true }
        return false
    }
    function toggleLedSafe() {
        const on = (draft.palette || {}).led_safe !== false
        service.editSet("/palette/led_safe", on ? false : null)
    }
    readonly property bool calibratedHere: !!cal && !!view && (draft.led || {}).calibrated_for === (cal.machine || view.machine)
    function toggleCalibrated() {
        if (!cal) return
        service.editSet(cal.path || "/led/calibrated_for", calibratedHere ? null : String(cal.machine || view.machine || ""))
    }

    // ---- screens (v1.3) ---------------------------------------------------
    readonly property var screensView: hasService && service.screensView !== undefined ? service.screensView : null
    readonly property bool screensShown: !!view && !!view.screens && view.screens.editable === true
        && !!screensView && Array.isArray(screensView.screens) && screensView.screens.length > 0
    readonly property var screenOrder: {
        if (!screensShown) return []
        const all = screensView.screens.filter(s => s && s.role && s.managed !== false).map(s => String(s.role))
        const order = screensView.map && Array.isArray(screensView.map.order) ? screensView.map.order.filter(r => all.indexOf(r) >= 0) : []
        return order.concat(all.filter(r => order.indexOf(r) < 0))
    }
    readonly property bool screensLive: hasService && service.previewLive === true && !!service.preview && !!service.preview.screens
    function jobFor(role) { return hasService && typeof service.jobFor === "function" ? service.jobFor(role) : null }
    function screenPreviewOf(role) { return hasService && typeof service.screenPreview === "function" ? service.screenPreview(role) : null }
    readonly property var screensLine: screensShown
        ? Format.mapLine(screensView.screens, r => root.jobFor(r), r => root.screenPreviewOf(r),
                         { previewLive: screensLive, screensOn: !hasService || service.screens !== "off" })
        : ({ text: "", level: "", action: "", role: "", tip: "" })
    function openScreen(role, step) {
        if (!role) return
        closePicker()
        menu.close(); ask.close()
        screenRequested(String(role), String(step || ""))
    }
    function screensAct() {
        const l = screensLine
        if (l.action === "retry") { const j = jobFor(l.role); if (j && hasService) service.retryMedia(j.id) }
        else if (l.action === "choose") openScreen(l.role, "pick")
    }
    readonly property var runningJobs: hasService && Array.isArray(service.mediaJobs) ? service.mediaJobs.filter(j => Format.jobRunning(j)) : []
    readonly property string jobsBlock: {
        if (runningJobs.length === 0) return ""
        const j = runningJobs[0]
        const s = screensView && Array.isArray(screensView.screens) ? screensView.screens.find(x => x && x.role === j.role) : null
        return "Waiting for the " + Format.screenMediaNoun(j.role, j.source ? j.source.kind : "", s ? s.short : "") + " to finish preparing"
    }

    // ---- saving & leaving -------------------------------------------------
    readonly property var allNames: {
        const n = (hasService && service.themes ? service.themes : []).map(t => t.name)
        for (const d of (hasService && service.drafts ? service.drafts : [])) if (d && d.name && d.name !== name) n.push(d.name)
        return n
    }
    readonly property string saveName: mode === "edit" ? name : (targetName || name)
    readonly property string targetProblem: mode === "edit" ? "" : Format.nameProblem(saveName, allNames.filter(x => x !== name))
    readonly property string saveBlock: targetProblem !== "" ? "Rename it first: " + targetProblem.toLowerCase()
        : errors.length ? "Fix what stops a save first" : jobsBlock
    readonly property bool applies: mode === "edit" && saved.active === true && lightsOn
    readonly property bool canSave: unsaved && saveBlock === "" && edState !== "saving" && !!view
    function requestSave() {
        if (!canSave) return
        saveRequested(saveName, applies)
        service.saveTheme({ apply: null, asName: mode !== "edit" && saveName !== name ? saveName : null, force: false })
    }
    function saveCopy(slug) {
        if (!slug) return
        saveRequested(slug, false)
        service.saveTheme({ apply: false, asName: slug, force: false })
    }
    function overwrite() {
        saveRequested(name, applies)
        service.saveTheme({ apply: null, asName: null, force: true })
    }
    function discard() {
        closePicker()
        if (mode === "edit") { resumed = false; service.revertEdits() }
        else { service.closeEditor(false); backRequested() }
    }
    function duplicate() { copyRequested(name, unsaved) }
    function deleteTheme() {
        const n = name
        service.closeEditor(false)
        service.deleteTheme(n)
        backRequested()
    }
    function back() {
        if (pickerKey) { closePicker(); return }
        if (menu.opened || ask.opened) { menu.close(); ask.close(); return }
        service.closeEditor(block !== "" || !view || unsaved)
        backRequested()
    }
    function jumpTo(path) {
        path = String(path || "")
        if (path.indexOf("/palette/") === 0) {
            const k = path.split("/")[2]
            if (k === "alert" || k === "led_safe") advanced = true
            cursorKey = "pal:" + k; keyNav = true
            Qt.callLater(() => showItem(items[cursorKey] || null))
            return
        }
        const name = path.split("/").pop()
        if (path === "/scene" || path.indexOf("/scene/") === 0) {
            const s = lightSlot(sceneUnit, "all"), at = !!s && Light.settingsOf(s).indexOf(name) >= 0
            if (at) sceneOpen = true
            cursorKey = at ? "field:scene:all." + name : "scene"; keyNav = true
            Qt.callLater(() => showItem(items[cursorKey] || null))
            return
        }
        for (const u of units) {
            if (u.light && (path === u.base || path.indexOf(u.base + "/") === 0)) {
                const up = parentOf(u.id)
                if (up) { if (!isExpanded(up)) toggleExpand(up); if (!isMore(up)) toggleMore(up) }
                if (!isExpanded(u.id)) toggleExpand(u.id)
                const s = lightSlots(u), tag = s.length > 1 && path.indexOf(u.base + "/outer") === 0 ? "outer" : s.length ? s[0].slot : "all"
                // On the setting itself where there is one, else on the kind of light.
                const slot = s.find(x => x.slot === tag), at = !!slot && slot.source !== "scene" && Light.settingsOf(slot).indexOf(name) >= 0
                if (at && Light.folds(slot) && !isSettingsOpen(u, tag)) toggleSettings(u, tag)
                cursorKey = "field:" + u.id + ":" + tag + (at ? "." + name : ".kind")
                keyNav = true
                Qt.callLater(() => showItem(items[cursorKey] || items["unit:" + u.id] || null))
                return
            }
            for (const n of Object.keys(u.fields || {})) {
                const fp = String((u.fields[n] || {}).path || "")
                if (fp && (path === fp || path.indexOf(fp + "/") === 0 || fp.indexOf(path + "/") === 0)) {
                    const up = parentOf(u.id)
                    if (up) { if (!isExpanded(up)) toggleExpand(up); if (!isMore(up)) toggleMore(up) }
                    if (!isExpanded(u.id)) toggleExpand(u.id)
                    cursorKey = "field:" + u.id + ":" + n
                    keyNav = true
                    Qt.callLater(() => showItem(items[cursorKey] || items["unit:" + u.id] || null))
                    return
                }
            }
        }
    }
    function problemText(p) {
        const path = String(p && p.path || "")
        let where = ""
        if (path.indexOf("/palette/") === 0) where = Format.colourRole(path.split("/")[2])
        else if (path === "/scene" || path.indexOf("/scene/") === 0) where = Light.MOVING
        else for (const u of units) {
            if (u.light && (path === u.base || path.indexOf(u.base + "/") === 0)) { where = partTitle(u); break }
            if (Object.keys(u.fields || {}).some(n => { const fp = String((u.fields[n] || {}).path || ""); return fp && (path === fp || path.indexOf(fp + "/") === 0) })) {
                where = partTitle(u)
                break
            }
        }
        return Light.problemText(p, where)
    }

    // ---- popups -----------------------------------------------------------
    function openMenu() {
        const auto = !!view && view.auto === true
        const conflict = !!view && view.conflict === true
        const list = []
        if (mode === "edit") {
            if (conflict) list.push({ key: "overwrite", label: "Overwrite the saved theme", glyph: Icons.OVERWRITE })
            list.push({ key: "saveas", label: "Save as copy…", glyph: Icons.COPY, enabled: !!view && edState !== "saving" })
            list.push({ key: "discard", label: "Discard changes", glyph: Icons.UNDO, enabled: dirty, tip: dirty ? "" : "Nothing to discard" })
            list.push({ key: "duplicate", label: "Duplicate", glyph: Icons.DUPLICATE })
            list.push({ key: "rename", label: "Rename…", glyph: Icons.RENAME, enabled: !auto, tip: auto ? "Themes made from Omarchy keep their name; duplicate it instead." : "" })
            list.push({ key: "delete", label: "Delete…", glyph: Icons.DELETE, danger: true })
        } else {
            list.push({ key: "rename", label: "Rename…", glyph: Icons.RENAME })
            list.push({ key: "discard", label: "Discard this theme…", glyph: Icons.DELETE, danger: true })
        }
        menu.items = list
        menu.openAt(menuButton)
    }
    readonly property string inUse: saved.active ? "your active theme" : saved.day ? "your day theme"
        : saved.night ? "the night theme" : (saved.mapped_slugs || []).length ? "matched to Omarchy's " + saved.mapped_slugs.join(", ") : ""
    function openAsk(kind, typed) {
        const n = Format.themeName(saveName)
        ask.kind = kind
        ask.askName = kind === "rename" || kind === "saveas"
        ask.names = allNames
        ask.current = kind === "rename" ? saveName : ""
        ask.cancelText = "Cancel"
        ask.confirmKind = "primary"
        ask.title = ""
        if (kind === "rename") { ask.title = "Rename " + n; ask.question = "Choose a new name for this theme."; ask.nameText = typed || n; ask.confirmText = "Rename" }
        else if (kind === "saveas") { ask.title = "Save as copy"; ask.question = "Save your changes as a new theme. " + n + " stays as it was."; ask.nameText = typed || Format.freeDisplay(n + " copy", allNames); ask.confirmText = "Save copy" }
        else if (kind === "discard") {
            ask.title = "Discard changes?"
            ask.question = mode === "edit" ? "Discard your changes to " + n + "? It goes back to how it was saved." : "Discard " + n + "? It was never saved."
            ask.confirmText = "Discard"; ask.confirmKind = "danger"
        } else if (kind === "delete") {
            ask.title = inUse ? "Can't delete " + n : "Delete " + n + "?"
            ask.question = inUse ? n + " is " + inUse + ". Pick or match another theme first." : "It moves to the theme trash."
            ask.confirmText = inUse ? "" : "Delete"; ask.confirmKind = "danger"; ask.cancelText = inUse ? "OK" : "Cancel"
        }
        Qt.callLater(() => ask.openDialog())
    }
    function menuChosen(key) {
        if (key === "overwrite") overwrite()
        else if (key === "duplicate") duplicate()
        else openAsk(key)
    }
    function answered(kind, slug) {
        if (kind === "rename") {
            if (!slug || slug === saveName) return
            if (mode === "edit") service.renameTheme(name, slug)
            else targetName = slug
        } else if (kind === "saveas") saveCopy(slug)
        else if (kind === "discard") discard()
        else if (kind === "delete") deleteTheme()
    }
    function popupBottom() { return Math.max(menu.bottomY(), ask.bottomY(), lightMenu.bottomY()) }

    Component.onCompleted: {
        const i = initial || {}
        if (Array.isArray(i.expanded)) { const e = {}; for (const id of i.expanded) e[id] = true; expanded = e }
        if (Array.isArray(i.more)) { const m = {}; for (const id of i.more) m[id] = true; more = m }
        if (i.advanced) advanced = true
        if (i.sceneOpen) sceneOpen = true
        if (i.variationsOpen) { variationsOpen = true; if (variationsShown) service.wantVariations(true) }
        if (Array.isArray(i.settings)) { const o = {}; for (const id of i.settings) o[id] = true; settingsOpen = o }
        if (Array.isArray(i.split)) { const p = {}; for (const id of i.split) p[id] = true; split = p }
        if (Array.isArray(i.strands)) { const t = {}; for (const id of i.strands) t[id] = true; strandsOpen = t }
        targetName = i.name !== undefined ? String(i.name) : ""
        resumed = i.resumed === true
        previewOnOpen = i.previewOnOpen === true
        if (Array.isArray(i.recent)) recent = i.recent
        if (i.picker) { pickerKey = String(i.picker); pickerOriginal = i.pickerOriginal ? String(i.pickerOriginal) : pickerValue }
        if (i.cursor !== undefined) { keyNav = true; cursorKey = typeof i.cursor === "number" ? rows[i.cursor] || "" : String(i.cursor) }
        if (Array.isArray(i.keys)) Qt.callLater(() => replayKeys(i.keys))
        if (i.keyFocus) Qt.callLater(() => { if (pickerItem) { pickerItem.keyFocus = true; pickerItem.part = Number(i.pickerPart || 0) } })
        if (i.menu) Qt.callLater(openMenu)
        if (i.confirm) openAsk(String(i.confirm.kind || i.confirm), i.confirm.name ? String(i.confirm.name) : "")
        if (view && previewOnOpen) Qt.callLater(showOnCase)
    }
    function showOnCase() {
        if (!previewOnOpen || !hasService) return
        previewOnOpen = false
        if (service.previewEnabled && lightsOn && !service.previewUnmeasured) service.previewNow()
    }
    onViewChanged: if (view && previewOnOpen) Qt.callLater(showOnCase)
    onPendingChanged: if (pending) resumed = false

    // ---- keyboard ---------------------------------------------------------
    function textFocused() {
        const f = root.Window.activeFocusItem
        return !!f && f !== root && f.echoMode !== undefined && f.selectByMouse !== undefined
    }
    function dropdownOpen() { return lightMenu.opened }
    Keys.onPressed: function(event) { handleKey(event) }
    function handleKey(event) {
        if (dropdownOpen()) return
        const ctrl = (event.modifiers & Qt.ControlModifier) !== 0
        if (ctrl && event.key === Qt.Key_S) { requestSave(); event.accepted = true; return }
        if (ctrl && event.key === Qt.Key_D && mode === "edit" && !!view && block === "") {
            if (dirty) openAsk("saveas")
            else duplicate()
            event.accepted = true
            return
        }
        if (textFocused()) {
            if (event.key === Qt.Key_Escape) { root.forceActiveFocus(); event.accepted = true }
            return
        }
        if (pickerKey && pickerItem && event.key !== Qt.Key_Escape && pickerItem.handleKey(event)) { event.accepted = true; return }
        if (event.key === Qt.Key_Escape) { back(); event.accepted = true; return }
        if (event.key === Qt.Key_Menu || (event.key === Qt.Key_F10 && (event.modifiers & Qt.ShiftModifier))) { openMenu(); event.accepted = true; return }
        if (event.key === Qt.Key_Tab || event.key === Qt.Key_Backtab) { event.accepted = true; return }
        const at = parseKey(cursorKey), lf = at && at.kind === "field" ? lightField(at.unit, at.field) : null
        if (lf && lf.name === "colours" && at.index >= 0 && lf.slot && lf.slot.kind !== "colour" && kindPending(at.unit, lf.tag) === "") {
            const alt = (event.modifiers & Qt.AltModifier) !== 0
            const d = event.text === "L" || (alt && event.key === Qt.Key_Right) ? 1 : event.text === "H" || (alt && event.key === Qt.Key_Left) ? -1 : 0
            if (d !== 0) { moveColour(at.unit, lf.tag, at.index, d); event.accepted = true; return }
            if (event.text === "x" || event.key === Qt.Key_Delete) { removeColour(at.unit, lf.tag, at.index); event.accepted = true; return }
        }
        if (event.key === Qt.Key_Down || event.text === "j") { moveCursor(1); event.accepted = true; return }
        if (event.key === Qt.Key_Up || event.text === "k") { moveCursor(-1); event.accepted = true; return }
        if (event.key === Qt.Key_Right || event.text === "l") { if (step(cursorKey, 1)) event.accepted = true; return }
        if (event.key === Qt.Key_Left || event.text === "h") { if (step(cursorKey, -1)) event.accepted = true; return }
        if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter || event.key === Qt.Key_Space) {
            if (cursorKey) activate(cursorKey)
            event.accepted = true
            return
        }
        if (event.text === "r") { resetKey(cursorKey); event.accepted = true; return }
        if (event.text === "p") { service.setPreviewEnabled(!service.previewEnabled); event.accepted = true; return }
    }
    function replayKeys(list) {
        for (const k of (list || [])) handleKey({ key: Number(k.key || 0), text: String(k.text || ""), modifiers: Number(k.modifiers || 0), accepted: false })
    }

    readonly property string title: block !== "" ? "Theme editor" : Format.themeName(saveName) || "New theme"
    readonly property string engineLine: block === "" && hasService && service.editorError && service.editorErrorCode !== "conflict" && view !== null
        ? String(service.editorError) : ""

    // ---- Sticky header (Save & Unsaved badge always visible) --------------
    C.PageHeader {
        id: header
        anchors.top: parent.top
        anchors.left: parent.left
        anchors.right: parent.right
        title: root.title
        subtitle: root.block === "" && root.mode === "duplicate" && !!root.view && root.view.from
            ? "Based on " + Format.themeName(root.view.from) : ""
        backTooltip: "Back to themes"
        badgeText: root.block === "" && !!root.view && root.unsaved ? (root.edState === "saving" ? "Saving…" : "Unsaved") : ""
        badgeTone: "accent"
        scrolled: scroller.contentY > 2
        onBackClicked: root.back()

        C.Action {
            id: saveButton
            visible: root.block === ""
            kind: "primary"
            pill: true
            text: root.edState === "saving" ? "Saving…" : "Save"
            fontSize: Commons.Style.font.bodySmall
            horizontalPadding: Commons.Style.space(13)
            verticalPadding: Commons.Style.space(4)
            enabled: root.canSave
            tooltipText: root.saveBlock !== "" ? root.saveBlock : !root.unsaved ? "Nothing changed yet"
                : root.applies ? "Save and put it on the case (about 20 s)" : "Save " + Format.themeName(root.saveName)
            onClicked: root.requestSave()
        }
        C.IconButton {
            id: duplicateButton
            visible: root.block === "" && !!root.view && root.mode === "edit"
            glyph: Icons.DUPLICATE
            enabled: root.edState !== "saving"
            tooltipText: root.dirty
                ? "Save your edits as a new theme copy…"
                : "Duplicate " + Format.themeName(root.name) + " as a new theme"
            onClicked: root.dirty ? root.openAsk("saveas") : root.duplicate()
        }
        C.IconButton {
            id: menuButton
            visible: root.block === "" && !!root.view
            glyph: Icons.MORE
            tooltipText: "More"
            onClicked: root.openMenu()
        }
    }

    // ---- Scrollable body --------------------------------------------------
    Flickable {
        id: scroller
        anchors.top: header.bottom
        anchors.bottom: parent.bottom
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.leftMargin: -root.overdraw
        anchors.rightMargin: -root.overdraw
        contentHeight: body.implicitHeight + Commons.Style.space(12)
        clip: true
        boundsBehavior: Flickable.StopAtBounds
        Controls.ScrollBar.vertical: Controls.ScrollBar {
            policy: scroller.contentHeight > scroller.height ? Controls.ScrollBar.AsNeeded : Controls.ScrollBar.AlwaysOff
        }

        ColumnLayout {
            id: body
            x: root.overdraw
            y: Commons.Style.space(10)
            width: scroller.width - root.overdraw * 2
            spacing: 0

            // Edit block notice (v2, no-profile, engine)
            C.Notice {
                Layout.fillWidth: true
                visible: root.block !== ""
                text: root.block === "no-profile" ? "Editing needs a hardware profile. Detect your hardware, then update your themes once."
                    : root.block === "v2" ? (root.name ? Format.themeName(root.name) + " uses the old theme format. " : "") + "Duplicate it as a new theme to edit now, or migrate your themes once."
                    : Format.editBlockText(root.block)
                actions: root.block === "no-profile"
                    ? [{ key: "detect", label: "Detect hardware", kind: "primary", enabled: root.hasService && root.service.canChange("detect") },
                       { key: "copy", label: "Copy update command", tip: "lumenaire migrate: run it once in a terminal" }]
                    : root.block === "v2"
                        ? (root.name !== "" ? [{ key: "duplicate", label: "Duplicate as new theme", kind: "primary" }] : [])
                            .concat([{ key: "copy", label: "Copy update command", tip: "lumenaire migrate: run it once in a terminal" }])
                        : []
                onAction: function(k) {
                    if (k === "detect") root.service.detect()
                    else if (k === "duplicate") root.duplicate()
                    else if (k === "copy") root.service.copyCommand("lumenaire migrate")
                }
            }

            ColumnLayout {
                id: editorBody
                Layout.fillWidth: true
                visible: root.block === "" && root.view !== null
                spacing: 0

                // Editor notices
                ColumnLayout {
                    Layout.fillWidth: true
                    Layout.bottomMargin: Commons.Style.space(12)
                    spacing: Commons.Style.space(8)
                    visible: (root.resumed && root.unsaved) || root.errors.length > 0 || (!!root.view && root.view.conflict === true)
                        || (!!root.view && root.view.auto === true && root.mode === "edit") || root.engineLine !== ""

                    C.Notice {
                        Layout.fillWidth: true
                        visible: root.resumed && root.unsaved
                        glyph: Icons.EDIT
                        text: "You have unsaved changes"
                        actions: [{ key: "keep", label: "Keep editing" }, { key: "discard", label: "Discard…" }]
                        onAction: function(k) { if (k === "keep") root.resumed = false; else root.openAsk("discard") }
                    }
                    C.Notice {
                        Layout.fillWidth: true
                        visible: root.errors.length > 0
                        level: "urgent"
                        text: !root.errors.length ? "" : "Can't save yet. " + (root.errors.length === 1 ? root.problemText(root.errors[0])
                            : root.problemText(root.errors[0]).replace(/\.$/, " (and " + (root.errors.length - 1) + " more)."))
                        tooltipText: root.errors.map(p => String(p.message || "")).join("\n")
                        actions: [{ key: "show", label: "Show" }]
                        onAction: function(k) { root.jumpTo(root.errors[0].path) }
                    }
                    C.Notice {
                        Layout.fillWidth: true
                        visible: !!root.view && root.view.conflict === true
                        level: "urgent"
                        text: Format.themeName(root.name) + " was changed outside the editor."
                        actions: [{ key: "saveas", label: "Save as copy…" }]
                        onAction: function(k) { root.openAsk("saveas") }
                    }
                    C.Notice {
                        Layout.fillWidth: true
                        visible: !!root.view && root.view.auto === true && root.mode === "edit"
                        text: "Made from your Omarchy theme. Saving stops it following Omarchy."
                        actions: [{ key: "duplicate", label: "Duplicate instead", kind: "primary" }]
                        onAction: function(k) { root.duplicate() }
                    }
                    C.Notice {
                        Layout.fillWidth: true
                        visible: root.engineLine !== ""
                        readonly property string why: root.engineLine !== "" ? String(root.service.editorErrorDetail || "") : ""
                        level: why !== "" ? "urgent" : "info"
                        text: root.engineLine
                        detail: Format.plainReason(why)
                        tooltipText: detail === "" ? why : ""
                    }
                }

                // Show on case live preview card
                C.PreviewStatus {
                    Layout.fillWidth: true
                    service: root.service
                    themeName: root.saveName
                    cursorKey: root.keyNav ? root.cursorKey : ""
                    onRegister: function(k, item) { root.register(k, item) }
                }

                // Colours card with live LED gradient ribbon
                C.SectionHeader {
                    Layout.topMargin: Commons.Style.space(18)
                    text: "Colours"
                }
                C.SurfaceCard {
                    id: palCard
                    Layout.fillWidth: true
                    Layout.topMargin: Commons.Style.space(8)
                    implicitHeight: palCardCol.implicitHeight + Commons.Style.space(12) * 2

                    readonly property string hexMain: { const v = root.fieldView(root.paletteUnit, "primary"); return v && LedColor.isHex(v.value) ? "#" + LedColor.norm(v.value) : String(Commons.Color.accent) }
                    readonly property string hexSecond: { const v = root.fieldView(root.paletteUnit, "secondary"); return v && LedColor.isHex(v.value) ? "#" + LedColor.norm(v.value) : hexMain }
                    readonly property string hexAccent: { const v = root.fieldView(root.paletteUnit, "accent"); return v && LedColor.isHex(v.value) ? "#" + LedColor.norm(v.value) : hexSecond }

                    ColumnLayout {
                        id: palCardCol
                        anchors.left: parent.left
                        anchors.right: parent.right
                        anchors.top: parent.top
                        anchors.margins: Commons.Style.space(12)
                        spacing: Commons.Style.space(12)

                        // Live theme LED gradient ribbon
                        Rectangle {
                            Layout.fillWidth: true
                            height: Commons.Style.space(8)
                            radius: height / 2
                            gradient: Gradient {
                                orientation: Gradient.Horizontal
                                GradientStop { position: 0.0; color: palCard.hexMain }
                                GradientStop { position: 0.5; color: palCard.hexSecond }
                                GradientStop { position: 1.0; color: palCard.hexAccent }
                            }
                            border.width: 1
                            border.color: Look.hairline(Commons.Color.popups.text, 0.14)
                        }

                        RowLayout {
                            Layout.fillWidth: true
                            spacing: Commons.Style.space(16)
                            Repeater {
                                model: ["primary", "secondary", "accent"]
                                C.Swatch {
                                    id: palSwatch
                                    required property string modelData
                                    readonly property string fkey: "pal:" + modelData
                                    readonly property var fv: root.fieldView(root.paletteUnit, modelData)
                                    size: Commons.Style.space(46)
                                    hex: fv ? String(fv.value || "") : ""
                                    label: Format.colourRole(modelData)
                                    tooltipText: Format.colourRole(modelData) + (hex ? " · #" + hex : "")
                                        + (modelData === "accent" && fv && fv.source !== "set" ? "\nMade from Main and Second until you pick one" : "")
                                    warn: fv ? root.warnCount(fv.hints) > 0 : false
                                    selected: root.pickerKey === fkey
                                    hasCursor: root.keyNav && root.cursorKey === fkey
                                    onClicked: { root.cursorKey = fkey; root.togglePicker(fkey) }
                                    Component.onCompleted: root.register(fkey, palSwatch)
                                    Component.onDestruction: root.unregister(fkey, palSwatch)
                                }
                            }
                            Item { Layout.fillWidth: true }
                        }

                        Loader {
                            Layout.fillWidth: true
                            active: ["pal:primary", "pal:secondary", "pal:accent"].indexOf(root.pickerKey) >= 0
                            visible: active
                            sourceComponent: root.pickerComponent
                        }

                        // The same theme in a few related colours
                        C.MoreRow {
                            id: variationsRow
                            Layout.leftMargin: -Commons.Style.space(8)
                            visible: root.variationsShown
                            text: "Variations"
                            accessibleName: "Variations of these colours"
                            open: root.variationsOpen
                            marked: root.keyNav && root.cursorKey === "variations-more"
                            onClicked: { root.cursorKey = "variations-more"; root.toggleVariations() }
                            Component.onCompleted: root.register("variations-more", variationsRow)
                            Component.onDestruction: root.unregister("variations-more", variationsRow)
                        }
                        Loader {
                            Layout.fillWidth: true
                            active: root.variationsShown && root.variationsOpen
                            visible: active
                            sourceComponent: VariationsGrid { editor: root }
                        }
                    }
                }

                // One moving light for the whole case
                Loader {
                    Layout.fillWidth: true
                    active: root.sceneShown
                    visible: active
                    sourceComponent: SceneSection { editor: root }
                }

                // Parts (grouped inside one sculpted SurfaceCard)
                C.SectionHeader {
                    Layout.topMargin: Commons.Style.space(18)
                    visible: root.units.length > 0
                    text: "Parts"
                }
                C.SurfaceCard {
                    Layout.fillWidth: true
                    Layout.topMargin: Commons.Style.space(8)
                    visible: root.units.length > 0
                    implicitHeight: partsCardCol.implicitHeight + Commons.Style.space(6) * 2

                    ColumnLayout {
                        id: partsCardCol
                        anchors.left: parent.left
                        anchors.right: parent.right
                        anchors.top: parent.top
                        anchors.leftMargin: Commons.Style.space(10)
                        anchors.rightMargin: Commons.Style.space(10)
                        anchors.topMargin: Commons.Style.space(6)
                        spacing: Commons.Style.space(2)
                        Repeater {
                            model: root.partRows
                            RoleRow {
                                required property string modelData
                                Layout.fillWidth: true
                                unit: root.unitById[modelData] || ({ id: modelData, fields: {}, kind: "", form: "colour", depth: 0 })
                                editor: root
                                depth: unit.depth || 0
                            }
                        }
                    }
                }

                // Screens
                Loader {
                    Layout.fillWidth: true
                    active: root.screensShown
                    visible: active
                    sourceComponent: ScreensSection { editor: root }
                }

                // Advanced
                Ui.CursorSurface {
                    id: advancedRow
                    Layout.fillWidth: true
                    Layout.topMargin: Commons.Style.space(20)
                    Layout.leftMargin: -Commons.Style.space(8)
                    Layout.rightMargin: -Commons.Style.space(8)
                    implicitHeight: advLine.implicitHeight + Commons.Style.space(8)
                    hasCursor: advMouse.containsMouse || (root.keyNav && root.cursorKey === "advanced")
                    Accessible.role: Accessible.Button
                    Accessible.name: "Advanced" + (root.advanced ? ", open" : ", closed")
                    Component.onCompleted: root.register("advanced", advancedRow)
                    Component.onDestruction: root.unregister("advanced", advancedRow)

                    RowLayout {
                        id: advLine
                        anchors.left: parent.left
                        anchors.right: parent.right
                        anchors.verticalCenter: parent.verticalCenter
                        anchors.leftMargin: Commons.Style.space(8)
                        anchors.rightMargin: Commons.Style.space(8)
                        spacing: Commons.Style.space(8)
                        C.Label {
                            text: "Advanced"
                            font.bold: true
                            font.pixelSize: Commons.Style.font.subtitle
                            wrapMode: Text.NoWrap
                            Layout.fillWidth: true
                        }
                        C.Label {
                            text: root.advanced ? Icons.CHEVRON_DOWN : Icons.CHEVRON_RIGHT
                            tone: "muted"
                            wrapMode: Text.NoWrap
                        }
                    }
                    MouseArea {
                        id: advMouse
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: { root.cursorKey = "advanced"; root.advanced = !root.advanced }
                    }
                }

                C.SurfaceCard {
                    Layout.fillWidth: true
                    Layout.topMargin: Commons.Style.space(8)
                    visible: root.advanced
                    implicitHeight: advCol.implicitHeight + Commons.Style.space(6) * 2

                    ColumnLayout {
                        id: advCol
                        anchors.left: parent.left
                        anchors.right: parent.right
                        anchors.top: parent.top
                        anchors.margins: Commons.Style.space(6)
                        spacing: Commons.Style.space(4)

                        C.SwitchRow {
                            id: ledSafeRow
                            Layout.fillWidth: true
                            title: "Keep colours vivid on LEDs"
                            subtitle: "Pale theme colours light the parts at full strength."
                            tooltipText: checked
                                ? "On: parts that follow Main, Second and Accent get them fully saturated, so pastels don't wash out to white"
                                : "Off: parts that follow the theme colours get them exactly as picked"
                            checked: (root.draft.palette || {}).led_safe !== false
                            rowCursor: root.keyNav && root.cursorKey === "ledsafe"
                            onToggled: root.toggleLedSafe()
                            Component.onCompleted: root.register("ledsafe", ledSafeRow)
                            Component.onDestruction: root.unregister("ledsafe", ledSafeRow)
                        }

                        C.SwitchRow {
                            id: calibRow
                            Layout.fillWidth: true
                            visible: !!root.cal && root.cal.enabled === true
                            title: "Colour correction for this PC"
                            subtitle: "Evens out how this PC's LEDs show warm colours and pinks."
                            tooltipText: checked
                                ? "On: colours are corrected for this PC's LEDs"
                                : "Off: this theme was tuned on this PC by photo, so colours go out as picked"
                            checked: !root.calibratedHere
                            rowCursor: root.keyNav && root.cursorKey === "calib"
                            onToggled: root.toggleCalibrated()
                            Component.onCompleted: root.register("calib", calibRow)
                            Component.onDestruction: root.unregister("calib", calibRow)
                        }

                        RowLayout {
                            Layout.fillWidth: true
                            Layout.leftMargin: Commons.Style.space(8)
                            Layout.rightMargin: Commons.Style.space(6)
                            Layout.topMargin: Commons.Style.space(4)
                            Layout.bottomMargin: Commons.Style.space(4)
                            spacing: Commons.Style.space(8)
                            ColumnLayout {
                                Layout.fillWidth: true
                                spacing: Commons.Style.space(2)
                                C.Label { text: "Heat warning colour"; Layout.fillWidth: true; wrapMode: Text.NoWrap }
                                C.Label { text: "The fans and pump turn this colour when the PC runs hot."; Layout.fillWidth: true; tone: "muted"; font.pixelSize: Commons.Style.font.bodySmall }
                            }
                            C.Swatch {
                                id: alertSwatch
                                readonly property var fv: root.fieldView(root.paletteUnit, "alert")
                                size: Commons.Style.space(26)
                                hex: fv ? String(fv.value || "") : ""
                                tooltipText: "Heat warning" + (hex ? " · #" + hex : " · from the daemon until you pick one")
                                selected: root.pickerKey === "pal:alert"
                                hasCursor: root.keyNav && root.cursorKey === "pal:alert"
                                Layout.alignment: Qt.AlignVCenter
                                onClicked: { root.cursorKey = "pal:alert"; root.togglePicker("pal:alert") }
                                Component.onCompleted: root.register("pal:alert", alertSwatch)
                                Component.onDestruction: root.unregister("pal:alert", alertSwatch)
                            }
                        }
                        Loader {
                            Layout.fillWidth: true
                            Layout.margins: Commons.Style.space(6)
                            active: root.pickerKey === "pal:alert"
                            visible: active
                            sourceComponent: root.pickerComponent
                        }
                    }
                }
                Item { Layout.preferredHeight: Commons.Style.space(6) }
            }

            C.Label {
                Layout.fillWidth: true
                Layout.topMargin: Commons.Style.space(12)
                visible: root.block === "" && root.view === null
                tone: "muted"
                text: root.edState === "failed" ? String(root.hasService ? root.service.editorError || "" : "") : "Opening…"
            }
        }
    }

    // ---- page-rooted menu & confirm dialog --------------------------------
    C.MenuPopup {
        id: menu
        onChosen: function(key) { root.menuChosen(key) }
        onClosed: if (!ask.opened) root.forceActiveFocus()
    }
    C.LightMenu {
        id: lightMenu
        playing: root.shown
        onClosed: { root.lightMenuKey = ""; root.forceActiveFocus() }
    }
    C.ConfirmOverlay {
        id: ask
        property string kind: ""
        onConfirmed: function(slug) { root.answered(kind, slug) }
        onClosed: root.forceActiveFocus()
    }
}
