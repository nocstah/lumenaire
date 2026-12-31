.pragma library
.import "JsonPatch.js" as JsonPatch
.import "Icons.js" as Icons
// Shared number, time, hardware-profile, editor, screen-media and desktop
// wallpaper formatting helpers. Missing values always become "—".

const THIN = "\u00a0"
const DASH = "—"

function missing(v) { return v === null || v === undefined || (typeof v === "number" && isNaN(v)) || v === "" }
function cleanError(err) { return String(err || "").trim().replace(/[.\s]+$/, "") }
// A reason fit to stand on the page; "" for one with a path, a command or code in it: that waits in a tooltip.
function plainReason(text) {
    const s = cleanError(text)
    if (s === "" || /[\/{}<>\n]|\b(lumenaire|pc-lights|jq|bash|exited|line \d+)\b/i.test(s)) return ""
    return s.charAt(0).toUpperCase() + s.slice(1) + "."
}
function parseJsonReply(out) {
    const t = String(out || "").trim()
    if (!t) return null
    try { return JSON.parse(t.split("\n").pop()) } catch (e) { try { return JSON.parse(t) } catch (e2) { return null } }
}
function asBool(v, fallback) {
    if (v === true || v === false) return v
    const s = String(v === undefined || v === null ? "" : v).trim().toLowerCase()
    if (s === "true" || s === "1" || s === "yes" || s === "on") return true
    if (s === "false" || s === "0" || s === "no" || s === "off") return false
    return fallback === true
}

// 2548 -> "2 548"
function group(n) {
    if (missing(n)) return DASH
    const s = String(Math.round(Math.abs(Number(n))))
    let out = ""
    for (let i = 0; i < s.length; i++) {
        if (i > 0 && (s.length - i) % 3 === 0) out += THIN
        out += s[i]
    }
    return (Number(n) < 0 ? "-" : "") + out
}

function rpm(n) { return missing(n) ? DASH : group(n) + " RPM" }

function rpmShort(n) {
    if (missing(n)) return DASH
    const v = Number(n)
    return v >= 1000 ? (Math.round(v / 100) / 10).toFixed(1) + "k" : String(Math.round(v))
}

function fixed(v, decimals) {
    if (missing(v)) return DASH
    return Number(v).toFixed(decimals === undefined ? 0 : decimals)
}

function tempC(v, decimals) { return missing(v) ? DASH : fixed(v, decimals) + " °C" }

// 244 -> "4:04" (rounded for clip durations; pass floor=true for elapsed timers)
function mmss(s, floor) {
    if (missing(s)) return DASH
    const n = Number(s)
    const t = Math.max(0, floor ? Math.floor(n) : Math.round(n))
    const m = Math.floor(t / 60), r = t % 60
    return m + ":" + (r < 10 ? "0" : "") + r
}

function ago(s) {
    if (missing(s)) return DASH
    const t = Math.max(0, Math.round(Number(s)))
    if (t < 60) return t + " s ago"
    if (t < 3600) return Math.round(t / 60) + " min ago"
    return Math.round(t / 3600) + " h ago"
}

function clock(v) {
    if (missing(v)) return DASH
    const m = String(v).match(/(\d{1,2}:\d{2})(?::\d{2})?$/)
    return m ? m[1] : String(v)
}

function hhmm(epoch) {
    if (missing(epoch)) return DASH
    const d = new Date(Number(epoch) * 1000)
    const h = d.getHours(), m = d.getMinutes()
    return (h < 10 ? "0" : "") + h + ":" + (m < 10 ? "0" : "") + m
}

function themeName(name) {
    if (missing(name)) return ""
    return String(name).replace(/^omarchy-/, "").split(/[-_]/).filter(w => w.length > 0)
        .map(w => w.charAt(0).toUpperCase() + w.slice(1)).join(" ")
}

// A time of the day by its id, for where its name isn't known: "the twilight theme".
function timeName(id) { return "the " + (/^(morning|midday|afternoon|twilight|night)$/.test(id) ? id : themeName(id)) + " theme" }

function step(s) {
    const names = { "openrgb": "OpenRGB", "lian li": "Lian Li", "waiting": "waiting",
                    "retrying wireless": "retrying wireless", "restarting daemon": "restarting the daemon",
                    "screens": "screens" }
    return missing(s) ? "" : (names[s] || String(s))
}

function stepLabel(s) {
    const names = { "waiting": "starting", "lian li": "Lian Li", "openrgb": "OpenRGB",
                    "screens": "screens", "retrying wireless": "retrying wireless devices",
                    "restarting daemon": "restarting the daemon" }
    return missing(s) ? "" : (names[s] || String(s))
}

function screenName(where) {
    if (missing(where)) return "Screen"
    return /pump/i.test(where) ? "Pump" : String(where)
}

// ---- engine ops -----------------------------------------------------------
function kindOf(op, target) {
    if (["pick", "switch", "scheme", "schedule-tick"].indexOf(op) >= 0) return "theme"
    if (op === "on" || op === "off") return target === "screens" ? "screens" : "lights"
    if (op === "schedule-set") return "time:night"
    if (op === "morning-set") return "time:morning"
    if (op === "time-set") return "time:" + String(target).split(" ")[0]
    if (op === "clips" || op === "clips-next") return "clips"
    if (op === "apply-openrgb") return "lights"
    if (op === "detect") return "detect"
    return ""
}

function powerWhat(target) { return target === "all" ? "lights and screens" : target === "screens" ? "screens" : "lights" }

function opPhrase(op, target, theme, ing) {
    const kind = kindOf(op, target)
    if (kind === "theme") return (ing ? "Applying " : "Apply ") + themeName(theme)
    if (op === "on" || op === "off") return (ing ? "Turning " : "Turn ") + powerWhat(target) + " " + op
    if (kind.indexOf("time:") === 0) return (ing ? "Turning " : "Turn ") + timeName(kind.slice(5)) + " " + String(target).split(" ").pop()
    if (op === "clips" || op === "clips-next") return ing ? "Skipping to the next clip" : "Skip the clip"
    if (op === "apply-openrgb") return ing ? "Applying OpenRGB" : "Apply OpenRGB"
    if (op === "detect") return ing ? "Detecting hardware" : "Detect hardware"
    return (ing ? "Running " : "Run ") + String(op || "a change")
}

function opShort(op, target, theme) {
    const kind = kindOf(op, target)
    if (kind === "theme") return themeName(theme)
    if (op === "on" || op === "off") { const w = powerWhat(target); return w.charAt(0).toUpperCase() + w.slice(1) + " " + op }
    if (kind.indexOf("time:") === 0) { const n = timeName(kind.slice(5)).replace(/^the /, ""); return n.charAt(0).toUpperCase() + n.slice(1) + " " + String(target).split(" ").pop() }
    if (op === "clips" || op === "clips-next") return "Next clip"
    if (op === "apply-openrgb") return "OpenRGB"
    if (op === "detect") return "Hardware detect"
    return String(op || "")
}

function overAlert(v, a) {
    if (missing(v) || !a || a.enabled === false) return false
    if (a.threshold === null || a.threshold === undefined || a.threshold === "" || !isFinite(Number(a.threshold))) return false
    return Number(v) >= Number(a.threshold)
}

// ---- hardware profile (status --json v1.1) --------------------------------
function list(x) {
    if (Array.isArray(x)) return x
    if (x && typeof x === "object" && typeof x.length === "number") return Array.prototype.slice.call(x)
    return null
}

function profileOf(status) {
    return status && status.profile && typeof status.profile === "object" && !Array.isArray(status.profile) ? status.profile : null
}
function profileUsable(p) { return !!p && p.state !== "missing" && p.state !== "invalid" }

function backendOff(p, name) {
    const b = p && p.backends && typeof p.backends === "object" ? p.backends[name] : null
    if (!b) return false
    if (typeof b === "object" && b.enabled === false) return true
    const st = typeof b === "object" ? b.state : b
    return ["absent", "disabled", "no-devices"].indexOf(String(st)) >= 0
}

function noLianliGear(sources) {
    return !!sources && Number(sources.v) === 1 && sources.pump === null && sources.coolant === null
}

function hasPump(p, devices, sources) {
    if (noLianliGear(sources)) return false
    if (profileUsable(p) && p.pump_device !== undefined) return !!p.pump_device
    if (backendOff(p, "lianli")) return false
    const devs = list(devices)
    if (devs && devs.length > 0) return devs.some(d => d && d.has_pump)
    return true
}

function legacyGroups() { return "Fans, Strimers, pump ring, GPU, board, RAM" }
function powerDetail(p, pump) {
    if (!p) return legacyGroups()
    if (!profileUsable(p)) return "Case and PC lighting"
    const groups = list(p.groups)
    if (!groups) return "Case and PC lighting"
    if (groups.length === 0) return null
    const names = { fans: "fans", strimers: "Strimers", rings: pump ? "pump ring" : "rings", gpu: "GPU", board: "board",
                    ram: "RAM", peripherals: "peripherals", keyboard: "keyboard", mouse: "mouse", mousepad: "mousepad",
                    headset: "headset", ledstrips: "LED strips" }
    const words = groups.map(g => names[g] || String(g).replace(/[._-]+/g, " "))
    const text = words.join(", ")
    return text.charAt(0).toUpperCase() + text.slice(1)
}

function screensWant(status, lcdCount) {
    const pr = profileOf(status)
    const known = x => x && x.want !== null && x.want !== undefined && isFinite(Number(x.want))
    if (pr && !profileUsable(pr) && known(lcdCount)) return Number(lcdCount.want)
    const u = status && status.screens_on_usb ? status.screens_on_usb : null
    if (u && u.want !== null && u.want !== undefined && isFinite(Number(u.want))) return Number(u.want)
    const p = profileOf(status)
    if (p && p.screens !== null && p.screens !== undefined && isFinite(Number(p.screens))) return Number(p.screens)
    if (lcdCount && lcdCount.want !== null && lcdCount.want !== undefined && isFinite(Number(lcdCount.want))) return Number(lcdCount.want)
    return null
}

function lcds(n) { return missing(n) ? "LCD screens" : n + (Number(n) === 1 ? " LCD" : " LCDs") }

function profileNotice(p) {
    if (!p) return null
    if (p.state === "missing")
        return { key: "profile-missing", text: "No hardware profile yet. Detect your devices (about 20 s).", level: "info", actions: ["detect"] }
    if (p.state === "invalid")
        return { key: "profile-invalid", text: "The hardware profile can't be read. Detect again to rebuild it.", level: "urgent", actions: ["detect", "log"] }
    if (p.state === "stale") {
        const nd = list(p.new_devices)
        const n = nd ? nd.length : 0
        return { key: "profile-stale:" + n, level: "info", actions: ["detect", "dismiss"],
                 text: n === 1 ? "1 new device. Detect again to use it." : n > 1 ? n + " new devices. Detect again to use them."
                     : "The hardware changed. Detect again." }
    }
    return null
}

function roleName(role) {
    const r = String(role || "")
    const fixed = { "screen.pump": "Pump screen", "screen.main": "Main screen", "pump.ring": "Pump ring",
                    "pump.logo": "Pump logo", "screen.main.ring": "Screen ring", "strimer.atx24": "24-pin Strimer",
                    "strimer.gpu": "GPU Strimer", gpu: "GPU", board: "Board", "board.argb": "Board ARGB headers", ram: "RAM" }
    if (fixed[r]) return fixed[r]
    let m = r.match(/^screen\.fan(\d+)$/)
    if (m) return "Fan screen " + m[1]
    m = r.match(/^screen\.aux(\d+)$/)
    if (m) return "Screen " + m[1]
    m = r.match(/^fans\.(.+)$/)
    if (m) return /^\d+$/.test(m[1]) ? "Fan group " + m[1] : m[1].charAt(0).toUpperCase() + m[1].slice(1) + " fans"
    m = r.match(/^strimer\.(.+)$/)
    if (m) return "Strimer " + m[1]
    return r.charAt(0).toUpperCase() + r.slice(1).replace(/[._]/g, " ")
}

function listWords(items) {
    if (items.length <= 1) return items.join("")
    return items.slice(0, -1).join(", ") + " and " + items[items.length - 1]
}

function coverageChip(cov) {
    if (!cov || typeof cov !== "object" || !cov.summary || cov.summary === "full") return null
    const roles = cov.roles && typeof cov.roles === "object" ? cov.roles : {}
    const none = Object.keys(roles).filter(r => roles[r] === "none")
    const screens = none.filter(r => /^screen\./.test(r))
    const missingRoles = (list(cov.missing) || []).map(String)
    const c = cov.counts || {}
    const total = Number(c.total)
    const unfit = isFinite(Number(c.none)) ? Number(c.none) : none.length
    let tip = []
    if (none.length) tip.push(listWords(none.map(roleName)) + (none.length === 1 ? " keeps" : " keep") + " what " + (none.length === 1 ? "it shows" : "they show") + " now.")
    if (missingRoles.length) tip.push("Made for " + listWords(missingRoles.map(roleName)) + ", not on this PC.")
    let text = ""
    if (cov.summary === "foreign") {
        text = "For another PC"
        tip.unshift("Its pictures are for the screens of another PC. Its light works here.")
    } else if (cov.summary === "leds-only") {
        text = "Light only"
        tip.unshift("None of its pictures fits a screen of this PC. Only the light changes.")
    } else if (none.length === 1 && screens.length === 1) {
        text = "Not for the " + roleName(screens[0]).toLowerCase()
    } else if (isFinite(total) && total > 0) {
        text = Math.max(0, total - unfit) + " of " + total + " parts"
    } else {
        text = "Partial fit"
    }
    return { text: text, tip: tip.join(" ") }
}

// ---- theme editor (contract v1.2) --------------------------------------------
function colourRole(k) {
    return ({ primary: "Main", secondary: "Second", accent: "Accent", alert: "Heat warning" })[k] || String(k || "")
}
function groupLabel(g) {
    return ({ fans: "All fans", strimers: "All Strimers", rings: "All rings" })[g] || "All " + String(g || "")
}
function editBlockText(block) {
    if (block === "v2") return "This theme was made for other hardware, in the old format. Duplicate it, and the copy can be changed."
    if (block === "no-profile") return "Editing needs to know your hardware. Let Lumenaire detect it first."
    if (block === "engine") return "This engine can't edit themes yet. Update Lumenaire."
    return ""
}
function nameProblem(name, names) {
    const n = String(name || "")
    if (n === "") return "Give it a name"
    if (/^omarchy-/.test(n)) return "omarchy- is kept for generated themes"
    if (!/^[a-z0-9][a-z0-9._-]{0,47}$/.test(n)) return n.length > 48 ? "48 characters at most" : "Use a-z, 0-9, . _ -"
    if ((names || []).indexOf(n) >= 0) return "Taken"
    return ""
}

function previewStatus(p, o) {
    const out = (text, level, action, tip) => ({ text: text, level: level || "", action: action || "", tip: tip || "" })
    if (!o.lightsOn) return out("Lights are off", "", "", "Turn the lights on to see your changes on the case.")
    if (o.unmeasured) return out("Needs a one-time hardware check", "", "copy",
        "Run this once in a terminal, then your changes show on the case as you make them:\n" + (o.command || ""))
    if (!o.enabled) return out("Off", "", "", "Your changes show on the case after you save.")
    const st = p && p.state ? String(p.state) : ""
    if (st === "ended" || st === "failed" || st === "cancelled") {
        const e = p.ended || {}
        const by = e.by && e.by.op ? e.by : null
        if (st === "failed") return out("Couldn't show it", "urgent", "again", p.error ? String(p.error).replace(/[.\s]+$/, "") + "." : "")
        if (e.reason === "saved") return out("Saved")
        if (e.reason === "reverted") return out("Showing the saved look", "", "again")
        const tip = "Your changes are kept."
        if (e.reason === "cancelled" && by) {
            const why = by.op === "schedule" ? "Stopped: it is time for " + themeName(by.theme)
                : by.op === "omarchy" ? "Stopped by an Omarchy theme change"
                : kindOf(by.op, "") === "theme" ? "Stopped: " + themeName(by.theme) + " was applied" : "Stopped by another change"
            return out(why, "", "again", tip)
        }
        if (e.reason === "idle") return out("Stopped after a quiet spell", "", "again", tip)
        if (e.reason === "lights-off") return out("Stopped: the lights went off", "", "again", tip)
        if (e.reason === "screens-off") return out("Stopped: the screens went off", "", "again", tip)
        if (e.reason === "ui-gone" || e.reason === "panel-closed") return out("Stopped when the window closed", "", "again", tip)
        return out("Stopped", "", "again", tip)
    }
    if (o.countdown >= 0) return out("Updating…")
    if (st === "blocked") {
        const b = p.blocked_by
        if (b === "heat-alert") return out("Paused: heat warning is on", "", "", "It carries on when the heat warning ends.")
        if (b === "rgb-sync") return out("Paused: RGB sync is on", "", "", "Turn off RGB sync in the Lian Li daemon to preview.")
        if (b === "invalid") return out("Paused: fix the problems first")
        const what = b && typeof b === "object" && b.op ? opPhrase(b.op, b.target || "", b.theme, true) : (o.busyLabel || "another change")
        const theme = b && typeof b === "object" && b.theme && kindOf(b.op, b.target || "") === "theme" ? themeName(b.theme) : ""
        return out(theme ? "Paused while " + theme + " applies" : "Paused for a moment", "", "", "Waiting: " + what + "…")
    }
    if (st === "queued" || st === "applying") return out("Updating…")
    if (st === "live") {
        if (o.idleLeft >= 0 && o.idleLeft <= 60) return out("Stops in " + mmss(o.idleLeft), "", "keep", "No changes for a while: the case goes back to the saved look.")
        // A device that got its colours but not the movement shows the change, held still.
        const failed = p.lianli && Array.isArray(p.lianli.failed) ? p.lianli.failed.filter(f => f) : []
        const still = failed.filter(f => f.part === "moving" || /^moving light:/.test(String(f.error || ""))).length, missed = failed.length - still
        const orgb = p.openrgb && (p.openrgb.state === "pending" || p.openrgb.state === "applying")
        const tips = ["Your changes show on the case; nothing is saved yet."]
        if (orgb) tips.push("GPU, motherboard and RAM catch up in a few seconds.")
        if (missed) tips.push(missed + (missed === 1 ? " device missed it." : " devices missed it."))
        if (still) tips.push(still + (still === 1 ? " device holds still: it" : " devices hold still: they") + " couldn't play the moving light.")
        return out("Live", "", "", tips.join(" "))
    }
    return out(o.editing ? "Updating…" : "On", "", "", "Your changes show on the case as you make them.")
}

// Forward RFC 6901/6902 pointer & patch operations to JsonPatch.js.
function ptrTokens(path) { return JsonPatch.ptrTokens(path) }
function ptrEscape(token) { return JsonPatch.ptrEscape(token) }
function ptrGet(obj, path) { return JsonPatch.ptrGet(obj, path) }
function clone(v) { return JsonPatch.clone(v) }
function prune(obj) { return JsonPatch.prune(obj) }
function isAliasPtr(path) { return JsonPatch.isAliasPtr(path) }
function applyOps(obj, ops) { return JsonPatch.applyOps(obj, ops) }
function setOp(path, value) { return JsonPatch.setOp(path, value) }
function queueOp(queue, op) { return JsonPatch.queueOp(queue, op) }

// ---- names you type (New theme, Rename, Save as copy) ----------------------
function slugify(text) {
    let s = String(text || "").toLowerCase()
    if (typeof s.normalize === "function") s = s.normalize("NFD").replace(/[\u0300-\u036f]/g, "")
    s = s.replace(/\s+/g, "-").replace(/[^a-z0-9._-]/g, "").replace(/-{2,}/g, "-").replace(/^[^a-z0-9]+/, "")
    return s.slice(0, 48).replace(/[-._]+$/, "")
}
function nextFree(display, names) {
    let base = String(display || "").trim().replace(/\s+\d+$/, "") || "Theme"
    for (let i = 2; i < 1000; i++) {
        const end = " " + i
        while (base && slugify(base).length + end.length > 48) base = base.slice(0, -1).trimEnd()     // the number has to fit in the name
        const d = base + end
        if ((names || []).indexOf(slugify(d)) < 0) return d
    }
    return "Theme " + Date.now()
}
function freeDisplay(display, names) {
    const d = String(display || "").trim()
    return d && (names || []).indexOf(slugify(d)) < 0 ? d : nextFree(d, names)
}
function nameIssue(display, names, current) {
    const shown = String(display || "").trim()
    if (shown === "") return { text: "", fix: "" }
    const slug = slugify(shown)
    if (slug === "") return { text: "Use letters or numbers.", fix: "" }
    if (current && slug === current) return null
    if (/^omarchy(-|$)/.test(slug)) {
        const rest = shown.replace(/^omarchy[\s._-]*/i, "")
        return { text: "Omarchy names are kept for generated themes.", fix: rest ? freeDisplay(rest, names) : "" }
    }
    if ((names || []).indexOf(slug) >= 0) return { text: themeName(slug) + " already exists.", fix: nextFree(shown, names) }
    return null
}

// ---- the editor's parts ---------------------------------------------------------
function partName(kind, fallback) {
    return ({ fan: "Fans", strimer: "Strimers", ring: "Rings", gpu: "GPU", board: "Motherboard", ram: "RAM" })[kind] || String(fallback || kind || "")
}
function partGlyph(kind) {
    return ({ fan: Icons.FAN, strimer: Icons.LED_STRIP, ring: Icons.RING, gpu: Icons.GPU, board: Icons.BOARD, ram: Icons.RAM })[kind] || Icons.LIGHTBULB
}
function ledHintShort(code) {
    return ({ near_white: "Near-white looks plain white on LEDs", pastel: "Pale colours look white on LEDs",
              warm_green: "This shade looks yellow on LEDs", pink_green: "This pink looks white on LEDs",
              violet_magenta: "Magenta looks violet on the fans", dark: "Dark colours look muddy on LEDs" })[code] || ""
}
function fanAverage(fans) {
    const all = []
    for (const f of (list(fans) || [])) for (const n of (list(f && f.rpms) || [])) if (!missing(n) && isFinite(Number(n))) all.push(Number(n))
    return all.length ? Math.round(all.reduce((a, b) => a + b, 0) / all.length) : null
}

// ---- screens (contract v1.3) --------------------------------------------
function screenShort(s) {
    if (s && typeof s === "object") {
        if (s.short) return String(s.short)
        s = s.role
    }
    const r = String(s || "")
    if (r === "screen.pump") return "Pump"
    if (r === "screen.main") return "Main screen"
    let m = r.match(/^screen\.fan(\d+)$/)
    if (m) return "Fan " + m[1]
    m = r.match(/^screen\.aux(\d+)$/)
    if (m) return "Screen " + m[1]
    return roleName(r)
}
function placeWords(place) {
    return ({ right: "right column", left: "left column", top: "top row", bottom: "bottom row" })[String(place || "")] || ""
}
function screenAspect(s) {
    const m = s && list(s.media_size)
    if (m && Number(m[0]) > 0 && Number(m[1]) > 0) return Number(m[0]) / Number(m[1])
    const shape = s ? String(s.shape || "") : ""
    return shape === "strip" ? 4 : shape === "wide-curve" ? 2288 / 1080 : shape === "wide" ? 1472 / 720 : 1
}
function mediaColumns(shape, narrow) {
    if (shape === "strip") return narrow ? 1 : 2
    if (shape === "wide-curve" || shape === "wide") return 2
    return narrow ? 3 : 4
}
function screenGlyph(kind) {
    return ({ fan: Icons.FAN, pump: Icons.PUMP, main: Icons.MONITOR, aux: Icons.AUX_SCREEN })[String(kind || "")] || Icons.MONITOR
}
function mediaGlyph(kind) { return String(kind || "") === "image" ? Icons.IMAGE : Icons.VIDEO }

function mediaKindWord(kind) {
    return ({ video: "Video", image: "Picture", still: "Picture", animation: "Animation", gif: "Animation" })[String(kind || "")] || ""
}
function clipLength(s) { return missing(s) || !(Number(s) > 0) ? "" : mmss(s) }
function mediaLine(item) {
    if (!item) return ""
    if (item.probe_state === "pending" || item.probe_state === "running") return "Checking…"
    const kind = String(item.kind || (item.probe && item.probe.kind) || "")
    if (kind === "video") {
        const len = clipLength(item.duration !== undefined ? item.duration : item.probe ? item.probe.duration : null)
        return len || "Video"
    }
    return mediaKindWord(kind)
}
function fitState(fit) { return fit && fit.state ? String(fit.state) : "unknown" }
function fitsAsIs(fit) { const s = fitState(fit); return s === "exact" || s === "scaled" }
function keepPercent(fit) { return fit && isFinite(Number(fit.keep)) ? Math.round(Number(fit.keep) * 100) : null }
function tileLine(item) {
    const what = mediaLine(item)
    const st = fitState(item ? item.fit : null)
    if (st === "poor") return "Doesn't fit"
    if (st === "cropped") return what ? what + " · cropped" : "Cropped"
    return what
}
function tileLineShort(item) {
    const st = fitState(item ? item.fit : null)
    const what = mediaLine(item)
    if (st === "cropped" && !/^\d/.test(what)) return "Cropped"
    return tileLine(item)
}
function fitTip(fit, screenName) {
    const st = fitState(fit)
    const pct = keepPercent(fit)
    const where = screenName ? String(screenName).replace(/^./, c => c.toLowerCase()) : "this screen"
    let t = st === "exact" || st === "scaled" ? "Fits " + where + " as it is"
        : st === "cropped" ? "Cropped to fit: keeps " + pct + " % of the picture"
        : st === "poor" ? "Doesn't fit " + where + ": choose it to crop it to fit" + (pct !== null ? " (keeps " + pct + " %)" : "")
        : "Not checked yet"
    const note = fit && fit.note ? String(fit.note) : ""
    if (note === "low-res") t += "\nLow resolution; it may look soft"
    else if (note === "long") t += "\nLonger than this screen takes; it uses the first part"
    else if (note === "alpha") t += "\nSee-through parts show black"
    else if (note === "hdr") t += "\nColours may look flat"
    return t
}
function cropLine(o) {
    if (o.capS > 0 && o.duration > o.capS + 0.5)
        return { text: "Uses the first " + mmss(o.capS), tip: "The " + String(o.screen || "screen").toLowerCase() + " can take about " + (o.capS >= 120 ? Math.round(o.capS / 60) + " minutes" : o.capS + " seconds") + " at a time" }
    if (o.scale > 1.5) return { text: "Low resolution; it may look soft", tip: "The part you keep has fewer pixels than the screen" }
    if (o.keep >= 0.98) return { text: "Fits as it is", tip: "" }
    return { text: "Keeps " + Math.round(o.keep * 100) + " % of the picture", tip: "The rest is cropped away" }
}

// ---- media jobs (media prepare) ----
const JOB_LIVE = ["queued", "waiting", "probing", "estimating", "encoding", "finishing"]
function jobRunning(job) { return !!job && JOB_LIVE.indexOf(String(job.state || "")) >= 0 }
function jobPercent(job) {
    const p = job && job.progress && typeof job.progress === "object" ? Number(job.progress.frac) : Number(job ? job.progress : NaN)
    return isFinite(p) ? Math.max(0, Math.min(99, Math.floor(p * 100))) : 0
}
function jobText(job) {
    const st = job ? String(job.state || "") : ""
    if (st === "waiting") return "Waiting…"
    if (st === "queued") return "Preparing…"
    if (JOB_LIVE.indexOf(st) >= 0) return "Preparing… " + jobPercent(job) + " %"
    if (st === "failed") return "Couldn't prepare it"
    return ""
}
function jobErrorCode(job) {
    const e = job ? job.error : null
    return e && typeof e === "object" ? String(e.code || "") : String(e || "")
}
function jobErrorTip(job) {
    const code = jobErrorCode(job)
    const known = { unsupported: "It isn't a picture or video this PC can read", "no-picture": "It isn't a picture or video this PC can read",
                    broken: "It isn't a picture or video this PC can read", "disk-full": "Not enough disk space",
                    "stage-full": "Too much new media waits to be saved; save or discard a theme first", stopped: "Stopped",
                    busy: "Other media kept the PC busy for too long", "no-draft": "The theme's draft was closed",
                    "missing-tool": "Screen editing needs ffmpeg and ImageMagick", "too-large": "It's too large to read (over 16 384 px on a side)",
                    "not-applied": "It was made, but the theme didn't take it",
                    "not-found": "The file isn't there any more", unfit: "It doesn't fit this screen", "no-role": "This screen isn't in the hardware profile",
                    "no-profile": "Screen editing needs a hardware profile" }
    if (known[code]) return known[code]
    const e = job ? job.error : null
    return e && typeof e === "object" && e.text ? String(e.text).replace(/[.\s]+$/, "") : ""
}
function jobFix(job) {
    return ["unsupported", "no-picture", "broken", "too-large", "unfit", "not-found"].indexOf(jobErrorCode(job)) >= 0 ? "choose" : "retry"
}
function mediaEditError(code) {
    const c = String(code || "")
    if (c === "media-pending") return { text: "Still preparing… Save when it's done.", level: "" }
    const words = { unfit: "It doesn't fit this screen; crop it first.", unsupported: "It isn't a picture or video this PC can read.",
                    "not-found": "That file isn't there any more.", "no-role": "This screen isn't in the hardware profile.",
                    invalid: "That change doesn't work for this screen.", "not-v3": "This theme uses the old format; update your themes once to edit its screens.",
                    "no-profile": "Screen editing needs a hardware profile." }
    return { text: words[c] || "That change didn't go through.", level: "urgent" }
}
function screenMediaNoun(role, kind, short) {
    const r = String(role || "")
    const where = r === "screen.pump" ? "pump" : short ? String(short).replace(/^Fan /, "fan ") : screenShort(r).replace(/^Fan /, "fan ").replace(/^Main screen$/, "main screen")
    return where + " " + (kind === "image" ? "picture" : kind === "animation" ? "animation" : "video")
}

// ---- the lines under the case map and on a screen's page ----
function screenLine(scr, job, pv, o) {
    const out = (text, level, action, tip) => ({ text: text, level: level || "", action: action || "", tip: tip || "" })
    o = o || {}
    if (!scr) return out("")
    if (job && jobRunning(job)) return out(jobText(job), "", "cancel", String(job.state) === "waiting" ? "It waits for other media to finish preparing" : "")
    if (job && String(job.state) === "failed") return out("Couldn't prepare it", "urgent", jobFix(job), jobErrorTip(job))
    const pst = pv && pv.state ? String(pv.state) : ""
    if (o.previewLive && pst === "failed") return out("Couldn't show it", "urgent", "choose", pv.error ? String(pv.error).replace(/[.\s]+$/, "") : "")
    const m = scr.media || null
    if (m && m.where === "missing") return out("Its file is missing", "urgent", "choose", m.rel ? String(m.rel) : "")
    if (m && (fitState(m.fit) === "poor" || fitState(m.fit) === "cropped")) return out("Doesn't fit this screen", "", "crop", "It shows squeezed to fit; crop it to keep its shape")
    if (o.screensOn === false) return out("Screens are off", "", "", "Turn the screens on to see it on the case")
    if (o.previewLive && pst === "off-usb") return out("Not connected", "", "", "The screen isn't answering on USB")
    if (o.previewLive && (pst === "sent" || pst === "preparing")) return out("Updating…")
    if (scr.template && scr.template.installed === false && scr.modes && scr.modes.current === "template")
        return out("Shows after you save", "", "", "Its clock and stats layout goes in when you save")
    if (o.previewLive && pst === "ready") return out("On the case")
    if (scr.changed && o.previewLive && pst === "skipped") return out("Shows after you save", "", "", pv && pv.reason ? String(pv.reason) : "")
    if (scr.changed && !o.previewLive) return out("Shows after you save", "", "", "Turn on Show on case to see it now")
    if (scr.changed && o.previewLive) return out("Updating…")
    const warn = code => (list(scr.problems) || []).find(p => p && p.code === code)
    if (warn("long")) return out(String(warn("long").text || "Longer than this screen takes"), "", "", "The screen may not play all of it")
    if (warn("missing")) return out("A clip's file is missing", "urgent", "", String(warn("missing").text || ""))
    if (m && m.fit && m.fit.note === "low-res") return out("Low resolution; it may look soft")
    return out("")
}

function mapLine(screens, jobFor, pvFor, o) {
    const out = (text, level, action, role, tip) => ({ text: text, level: level || "", action: action || "", role: role || "", tip: tip || "" })
    const list0 = list(screens) || []
    o = o || {}
    for (const s of list0) {
        const j = jobFor(s.role)
        if (j && String(j.state) === "failed") return out(screenShort(s) + " couldn't be prepared", "urgent", jobFix(j), s.role, jobErrorTip(j))
    }
    if (o.previewLive) for (const s of list0) {
        const p = pvFor(s.role)
        if (p && String(p.state) === "failed") return out(screenShort(s) + " couldn't show it", "urgent", "choose", s.role, p.error ? String(p.error) : "")
    }
    for (const s of list0) {
        const j = jobFor(s.role)
        if (j && jobRunning(j)) return out(screenShort(s) + ": " + jobText(j).replace(/^P/, "p").replace(/^W/, "w"), "", "", s.role, "")
    }
    const changed = list0.filter(s => s.changed)
    if (o.previewLive && list0.some(s => { const p = pvFor(s.role); return p && (p.state === "sent" || p.state === "preparing") })) return out("Updating…")
    if (o.screensOn === false) return out("Screens are off", "", "", "", "Turn the screens on to see them on the case")
    if (changed.length && o.previewLive) return out("On the case")
    if (changed.length) return out("Shows after you save", "", "", "", "Turn on Show on case to see it now")
    return out("")
}

function tileTip(s, line) {
    if (!s) return ""
    const head = screenShort(s)
    const place = s.kind === "fan" ? placeWords(s.place) : ""
    const clips = s.clips && list(s.clips.items) ? list(s.clips.items).length : 0
    const first = head + (place ? " · " + place : clips > 1 ? " · " + clips + " clips" : "")
    let what = ""
    if (s.managed === false) what = "Not managed"
    else if (s.modes && s.modes.current === "template") what = "Clock and stats"
    else if (s.media) what = [String(s.media.title || ""), clipLength(s.media.probe ? s.media.probe.duration : null)].filter(x => x).join(" · ")
    else what = "Unchanged: this theme leaves it as it is"
    return [first, what, line || ""].filter(x => x).join("\n")
}

function clipsSummary(clips) {
    const items = clips ? list(clips.items) || [] : []
    if (items.length <= 1) return "One clip"
    return (Number(clips.rotate) > 0 ? "Takes turns · " : "") + items.length + " clips"
}

function rotateOptions(choices) {
    const c = (list(choices) || [60, 300, 900, 3600]).map(Number).filter(n => n > 0)
    const word = s => s % 3600 === 0 ? (s / 3600) + " h" : s % 60 === 0 ? (s / 60) + " min" : s + " s"
    return c.map(s => ({ value: String(s), label: word(s) })).concat([{ value: "0", label: "Off" }])
}

function rotateStep(seconds, d, choices) {
    const c = (list(choices) || [60, 300, 900, 3600]).map(Number).filter(n => n > 0).sort((a, b) => a - b).concat([0])
    const cur = Number(seconds) || 0
    let i = c.indexOf(cur)
    if (i < 0) {
        const up = c.filter(x => x > 0 && x > cur), down = c.filter(x => x > 0 && x < cur)
        return d > 0 ? (up.length ? up[0] : 0) : (down.length ? down[down.length - 1] : c[0])
    }
    return c[Math.max(0, Math.min(c.length - 1, i + d))]
}

function mediaNotice(media, editorName, dismissed, now) {
    const jobs = (list(media && media.jobs) || []).filter(j => j && j.draft && j.draft !== editorName)
    const quiet = ["superseded", "stopped", "no-draft"]
    const failed = jobs.find(j => String(j.state) === "failed" && quiet.indexOf(jobErrorCode(j)) < 0 && !(dismissed && dismissed["media:" + j.id])
                                  && !(now > 0 && Number(j.ended || j.updated || 0) > 0 && now - Number(j.ended || j.updated) > 3600))
    const noun = j => screenMediaNoun(j.role, j.media_kind || (j.source ? j.source.kind : ""), "")
    if (failed) return { key: "media:" + failed.id, level: "urgent", actions: ["dismiss"],
                         text: "Couldn’t prepare " + themeName(failed.draft) + "’s " + noun(failed) + "." }
    const run = jobs.find(j => jobRunning(j))
    if (run) return { key: "media-run", level: "info", actions: [],
                      text: String(run.state) === "waiting" || String(run.state) === "queued" ? "Preparing " + themeName(run.draft) + "’s " + noun(run) + "…"
                          : "Preparing " + themeName(run.draft) + "’s " + noun(run) + "… " + jobPercent(run) + " %" }
    return null
}

// ---- the desktop wallpaper (contract v1.4) ----------------------------------
const DESKTOP_KEYS = { animated: "animated", pause: "pause_while_active", pause_while_active: "pause_while_active",
                       resume: "resume_after_idle", resume_after_idle: "resume_after_idle", while: "while_active", while_active: "while_active" }
const DESKTOP_VERBS = { animated: "animated", pause_while_active: "pause", resume_after_idle: "resume", while_active: "while" }
function desktopKey(k) { return DESKTOP_KEYS[String(k === undefined || k === null ? "" : k)] || "" }
function desktopVerb(k) { return DESKTOP_VERBS[desktopKey(k)] || "" }

function desktopValue(k, v) {
    const key = desktopKey(k)
    if (key === "animated" || key === "pause_while_active") {
        if (typeof v === "boolean") return v
        const t = String(v).trim().toLowerCase()
        return t === "true" || t === "on" ? true : t === "false" || t === "off" ? false : null
    }
    if (key === "resume_after_idle") {
        if (typeof v === "boolean" || v === null || v === undefined || String(v).trim() === "") return null
        const n = Number(v)
        return isFinite(n) && Math.round(n) === n && n >= 1 && n <= 600 ? n : null
    }
    if (key === "while_active") return v === "freeze" || v === "still" ? v : null
    return null
}

function desktopArg(v) { return typeof v === "boolean" ? (v ? "true" : "false") : String(v) }

function desktopStub(st, theme) {
    if (!st || typeof st !== "object") return null
    return { v: 1, available: st.available === true, reason: null, omarchy_theme: null, theme: String(st.theme || theme || ""),
             background: null, has_animated: null, playing: st.playing === undefined ? null : st.playing, user_clip: null,
             settings: Object.assign({}, st.settings || {}), stored: null, defaults: null }
}

function desktopWith(view, local) {
    if (!view || !local || Object.keys(local).length === 0) return view || null
    return Object.assign({}, view, { settings: Object.assign({}, view.settings || {}, local),
                                     stored: Object.assign({}, view.stored || {}, local) })
}

function desktopSummary(view) {
    if (!view) return ""
    const s = view.settings || {}
    if (view.has_animated === false) return "No animated version"
    if (s.animated === false) return "Still"
    return s.pause_while_active === true ? "Animated · pauses while you work" : "Animated"
}

function desktopAnimatedLine(view, home) {
    if (!view) return ""
    if (home && view.user_clip === true) return "Playing a video you picked"
    if (view.has_animated === true) return "This wallpaper has an animated version"
    if (view.has_animated === false) return "No animated version for this wallpaper"
    const t = themeName(view.theme)
    return home || !t ? "" : "Applies when " + t + " is on"
}

function desktopUnavailable(reason) {
    const r = String(reason || "")
    if (r === "no-plugin") return "Animated wallpapers need the Motion Wallpaper plugin."
    if (r === "shell-down") return "The desktop isn't answering right now."
    return "The wallpaper can't be changed right now."
}

function desktopError(code) {
    const words = { "not-found": "That theme isn't there any more.", busy: "The desktop is busy. Try again in a moment." }
    return words[String(code || "")] || "That change didn't go through."
}

function secondsWords(s) { const n = Number(s); return n >= 60 && n % 60 === 0 ? (n / 60) + " min" : n + " s" }

function resumeOptions(current) {
    const c = [3, 5, 10, 30]
    const n = Number(current)
    if (isFinite(n) && Math.round(n) === n && n >= 1 && n <= 600 && c.indexOf(n) < 0) c.push(n)
    return c.sort((a, b) => a - b).map(s => ({ value: String(s), label: secondsWords(s) }))
}

function resumeStep(current, d) {
    const c = resumeOptions(current).map(o => Number(o.value))
    const i = c.indexOf(Number(current))
    return i < 0 ? (d > 0 ? c[0] : c[c.length - 1]) : c[Math.max(0, Math.min(c.length - 1, i + d))]
}

function desktopCustom(view) {
    const st = view && view.stored && typeof view.stored === "object" ? view.stored : {}
    const d = view && view.defaults && typeof view.defaults === "object" ? view.defaults : null
    return Object.keys(st).some(k => desktopKey(k) !== "" && (!d || d[k] === undefined || st[k] !== d[k]))
}

// ---- the Omarchy theme and the case (contract v1.5) -------------------------
// The engine decides the pairing (status --json .omarchy); these only word it.
const OMARCHY_HOW = { map: "Your pairing", bundled: "Comes with the theme", default: "Your default",
                      auto: "Made from its colours", none: "No case theme for it" }
// An engine before v1.5 has no `source`; its `mapping` says as much as it knew.
function omarchySource(o) {
    if (!o || !o.current) return ""
    if (o.source) return String(o.source)
    return o.mapping === "explicit" ? "map" : o.mapping === "default-auto" ? "auto" : "none"
}
function omarchyHow(o) {
    const s = omarchySource(o)
    if (!s) return ""
    if (o.generating === true) return "Getting its look ready…"
    return OMARCHY_HOW[s] || ""
}
// The case theme to name beside the Omarchy theme: only one of another name.
// A look the theme brings or that is made from its colours carries the theme's
// own, and a pairing of two themes with one name needn't say it twice.
function omarchyCase(o) {
    const s = omarchySource(o)
    const c = (s === "map" || s === "default") && o.maps_to ? themeName(o.maps_to) : ""
    return c === (o ? themeName(o.current) : "") ? "" : c
}
// The main page's row: "Sakura Ink Pagoda → Sakura Light · your pairing".
function omarchyLine(o) {
    const how = omarchyHow(o), c = omarchyCase(o)
    return how ? themeName(o.current) + (c ? " → " + c : "") + " · " + how.charAt(0).toLowerCase() + how.slice(1) : ""
}
// What the case has on beside its pairing, from status --json. `on`: it wears
// the paired theme now. `held`: the theme of a time of the day is on, such as the
// night's. `again`: it is, and the paired one is back at this time. `offer`: the
// theme to pair instead, "" when it is paired already. That is the theme on the case,
// but the day theme while it is held: the schedule put that one there, not the person.
function omarchyNow(st) {
    const s = st || {}, o = s.omarchy || {}, sc = s.schedule || {}
    const to = String(o.maps_to || ""), active = String(s.theme || ""), day = String(s.day_theme || "")
    const own = sc.period && sc.period !== "day" ? sc.theme || (sc.period === "night" ? sc.night_theme : "") : ""
    const held = active !== "" && active === own
    const picked = held && day ? day : active
    return { on: to !== "" && active === to, held: held,
             again: held && to !== "" && active !== to && day === to ? clock(sc.next_boundary || sc.night_end) : "",
             offer: picked !== to ? picked : "" }
}
// The row again as its tooltip, whole, and whether the case wears it now.
function omarchyTip(st) {
    const o = st ? st.omarchy : null, s = omarchySource(o)
    if (!s) return ""
    const how = omarchyHow(o), now = omarchyNow(st)
    const lines = [themeName(o.current)]
    lines.push((s === "map" || s === "default") && o.maps_to
        ? "Goes with " + themeName(o.maps_to) + " · " + how.charAt(0).toLowerCase() + how.slice(1) : how)
    if (now.again) lines.push("On again at " + now.again)
    else if (!now.on && s !== "none" && o.generating !== true) lines.push("The case doesn't wear it now")
    return lines.join("\n")
}
// The notice while Omarchy's theme is about to change the case.
function omarchyApplying(theme, slug, left) {
    const t = themeName(theme), o = themeName(slug)
    return "Applying " + (t === o ? t + "'s look" : t + " for " + (o || "the new Omarchy theme")) + (left > 0 ? " in " + left + " s…" : "…")
}

// A saved case theme can travel with an Omarchy theme when it was made by hand
// (not one the engine generates) in the current format.
function omarchyCanBundle(entry, theme) {
    return !!entry && entry.stock === false && !!theme && !!theme.name
        && theme.auto !== true && !/^omarchy-/.test(String(theme.name)) && theme.edit_block !== "v2"
}
// What the engine noted while it put a look in a theme, when the person has
// something to do about it: one sentence, or "".
function omarchyCaution(notes) {
    return (list(notes) || []).some(n => /MAC address/i.test(String(n)))
        ? "It names a sensor of this PC: remove that before you share the theme." : ""
}

// A verb that failed ({"error": code, "message": text}) in plain words. The
// engine's own sentence, with its paths and commands, is the tooltip.
const OMARCHY_REFUSED = { "not-found": "That theme isn't there any more.",
                          stock: "This theme comes with Omarchy, so a look can't be added to it.",
                          busy: "Another change is being saved. Try again in a moment.",
                          "write-failed": "That couldn't be saved.",
                          "check-failed": "The look couldn't be checked, so it wasn't added.",
                          "pair-failed": "It's saved, but the case couldn't change." }
function omarchyError(reply, err, verb, theme, slug) {
    const code = reply && typeof reply.error === "string" ? reply.error : ""
    let own = reply && reply.message ? String(reply.message) : reply ? "" : String(err || "").trim().split("\n").pop()
    own = cleanError(own.replace(/^(pc-lights|lumenaire):\s*/, "").replace(/^omarchy:\s*/, ""))
    const name = themeName(theme) || "This theme"
    let text = OMARCHY_REFUSED[code] || ""
    if (code === "exists") text = (themeName(slug) || "The theme") + " has a look already."
    else if (code === "not-v3") text = name + " is in the old format. Duplicate it, then add the copy."
    else if (code === "invalid" && verb === "bundle") {
        // Why it can't travel is worth reading, as long as it is only words and a file's name.
        const why = own.replace(/^.*? can't go into a theme:\s*/, "")
        text = name + " can't go in the Omarchy theme" + (why && why !== own && !/(^|[\s("'])[/~]|(^|\s)--\w|\b(lumenaire|pc-lights)\b/.test(why) ? ": " + why + "." : ".")
    } else if (code === "invalid") text = "Your list of pairings can't be read."
    return { text: text || "That change didn't go through.", tip: own ? own.charAt(0).toUpperCase() + own.slice(1) + "." : "" }
}

// Collapse `.` and `..` segments before building `file://` URLs so Qt Quick's
// Canvas.loadImage / isImageLoaded cache keys always match the resolved QUrl.
function normPath(p) {
    const s = String(p || "")
    if (!s || (s.indexOf("..") < 0 && s.indexOf("/./") < 0)) return s
    const abs = s.charAt(0) === "/"
    const out = []
    for (const part of s.split("/")) {
        if (part === "" || part === ".") continue
        if (part === ".." && out.length && out[out.length - 1] !== "..") out.pop()
        else out.push(part)
    }
    return (abs ? "/" : "") + out.join("/")
}
