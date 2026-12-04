pragma ComponentBehavior: Bound
// Lumenaire — desktop animated wallpaper state and commands (contract v1.4).
// Reads `lumenaire desktop --json`, queues `desktop set` / `desktop reset` one
// at a time, and overlays optimistic local changes until settled.
import QtQuick
import Quickshell
import "../js/Format.js" as Format

Scope {
    id: root

    property var status: null
    property string activeTheme: ""
    property int panelOpenCount: 0
    property bool hasEngine: false
    property var runner: null

    signal statusDirty()
    signal flashMessage(string key, string text)

    readonly property var desktopStatus: status && status.desktop && typeof status.desktop === "object" ? status.desktop : null
    readonly property string desktopHome: desktopStatus && desktopStatus.theme ? String(desktopStatus.theme) : activeTheme
    readonly property bool desktopAvailable: !!desktopStatus && (desktopStatus.available === true
        || (!!desktopHomeRead && desktopHomeRead.theme === desktopHome && desktopHomeRead.available === true))

    property string desktopTheme: ""
    property string desktopState: "closed"       // closed | loading | idle | failed
    property string desktopError: ""
    property string desktopErrorTip: ""
    property var desktopRead: null
    property var desktopHomeRead: null
    property var desktopLocal: ({})
    property var desktopQueue: []
    property bool desktopBusy: false
    property int desktopRev: 0
    property string desktopSig: ""

    readonly property var desktop: {
        const t = desktopTheme
        if (!t) return null
        const base = desktopRead && desktopRead.theme === t ? desktopRead
                   : desktopHomeRead && desktopHomeRead.theme === t ? desktopHomeRead : null
        return Format.desktopWith(base, desktopLocal[t])
    }
    readonly property var desktopCurrent: {
        const st = desktopStatus
        if (!st) return null
        const t = desktopHome
        const base = desktopHomeRead && desktopHomeRead.theme === t ? desktopHomeRead : Format.desktopStub(st, t)
        return Format.desktopWith(base, desktopLocal[t])
    }

    function loadDesktop(theme) {
        theme = String(theme || desktopHome || "")
        if (!theme || !desktopStatus) return false
        if (theme !== desktopTheme) { desktopRead = null; desktopError = ""; desktopErrorTip = "" }
        desktopTheme = theme
        desktopState = desktop ? "idle" : "loading"
        readDesktop(theme)
        return true
    }
    function closeDesktop() {
        desktopTheme = ""
        desktopRead = null
        desktopState = "closed"
        desktopError = ""; desktopErrorTip = ""
    }
    function setDesktop(key, value, theme) {
        const k = Format.desktopKey(key)
        theme = String(theme || desktopTheme || desktopHome || "")
        if (!k || !theme || !hasEngine) return false
        const was = theme === desktopTheme && desktop ? desktop : theme === desktopHome ? desktopCurrent : null
        const v = Format.desktopValue(k, value === "toggle" ? !(was && was.settings && was.settings[k] === true) : value)
        if (v === null) return false
        const loc = Object.assign({}, desktopLocal)
        loc[theme] = Object.assign({}, loc[theme] || {})
        loc[theme][k] = v
        desktopLocal = loc
        desktopError = ""; desktopErrorTip = ""
        desktopQueue = desktopQueue.concat([{ theme: theme, key: k, value: v }])
        pumpDesktop()
        return true
    }
    function resetDesktop(theme) {
        theme = String(theme || desktopTheme || desktopHome || "")
        const v = theme === desktopTheme && desktop ? desktop : theme === desktopHome ? desktopCurrent : null
        if (!v || !v.defaults || !v.stored || !hasEngine) return false
        const keys = Object.keys(v.stored).filter(k => Format.desktopKey(k) && v.defaults[k] !== undefined)
        if (!keys.length) return false
        const loc = Object.assign({}, desktopLocal)
        loc[theme] = Object.assign({}, loc[theme] || {})
        for (const k of keys) loc[theme][k] = v.defaults[k]
        desktopLocal = loc
        desktopError = ""; desktopErrorTip = ""
        desktopQueue = desktopQueue.concat([{ theme: theme, reset: true, keys: keys }])
        pumpDesktop()
        return true
    }
    function pumpDesktop() {
        if (desktopBusy || desktopQueue.length === 0 || !runner) return
        const op = desktopQueue[0]
        desktopQueue = desktopQueue.slice(1)
        desktopBusy = true
        const args = op.reset ? ["desktop", "reset", "--theme", op.theme]
                              : ["desktop", "set", "--theme", op.theme, Format.desktopVerb(op.key), Format.desktopArg(op.value)]
        const opKeys = op.reset ? op.keys : [op.key]
        runner.runEditor(args, (c, o, e) => {
            desktopBusy = false
            desktopRev += 1
            const r = Format.parseJsonReply(o)
            const pending = k => desktopQueue.some(q => q.theme === op.theme && (q.reset ? q.keys.indexOf(k) >= 0 : q.key === k))
            if (opKeys.some(k => !pending(k))) {
                const loc = Object.assign({}, desktopLocal)
                const mine = Object.assign({}, loc[op.theme] || {})
                for (const k of opKeys) if (!pending(k)) delete mine[k]
                if (Object.keys(mine).length) loc[op.theme] = mine
                else delete loc[op.theme]
                desktopLocal = loc
            }
            if (c === 0 && r && r.settings && typeof r.settings === "object") acceptDesktop(r)
            else {
                desktopError = Format.desktopError(r && r.code ? r.code : "")
                desktopErrorTip = Format.cleanError(r && r.error ? r.error : e)
                if (op.theme !== desktopTheme) flashMessage("desktop-failed", "Couldn't change the wallpaper.")
                console.warn("[lumenaire] desktop set exit " + c + ": " + String(e).slice(0, 2000))
                readDesktop(op.theme)
            }
            statusDirty()
            pumpDesktop()
        })
    }
    function readDesktop(theme) {
        if (!runner) return
        const want = String(theme || "")
        const rev = desktopRev
        runner.runEditor(want ? ["desktop", "--theme", want, "--json"] : ["desktop", "--json"], (c, o, e) => {
            const r = Format.parseJsonReply(o)
            if (c === 0 && r && typeof r === "object" && r.theme !== undefined) {
                if (rev === desktopRev) acceptDesktop(r)
                else if (desktopTheme === want && desktopState === "loading") readDesktop(want)
                return
            }
            if (want && want === desktopTheme && !desktop) {
                desktopState = "failed"
                desktopError = r && (r.code === "not-found" || r.code === "busy") ? Format.desktopError(r.code) : "Couldn't read the wallpaper settings."
                desktopErrorTip = Format.cleanError(r && r.error ? r.error : e)
            }
            console.warn("[lumenaire] desktop exit " + c + ": " + String(e).slice(0, 2000))
        })
    }
    function acceptDesktop(r) {
        const t = String(r.theme || "")
        if (!t) return
        if (t === desktopTheme) { desktopRead = r; desktopState = "idle" }
        if (t === desktopHome) desktopHomeRead = r
    }
    function refreshDesktop() {
        if (!desktopStatus) return
        if (desktopTheme) readDesktop(desktopTheme)
        if (desktopHome && desktopHome !== desktopTheme && panelOpenCount > 0) readDesktop(desktopHome)
    }
    function scheduleRefresh() { desktopSoon.restart() }
    function onStatusSnapshot(s) {
        const d = s && s.desktop && typeof s.desktop === "object" ? s.desktop : null
        const dsig = d ? JSON.stringify([d.available, d.theme, d.settings, s.omarchy ? s.omarchy.current : null]) : ""
        if (dsig !== desktopSig) {
            if (desktopSig !== "" && dsig !== "") desktopSoon.restart()
            desktopSig = dsig
        }
    }
    function stop() { desktopSoon.stop() }

    Timer { id: desktopSoon; interval: 300; onTriggered: root.refreshDesktop() }
    Component.onDestruction: stop()
}
