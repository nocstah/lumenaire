pragma ComponentBehavior: Bound
// Lumenaire — which case theme goes with the desktop's Omarchy theme (contract v1.5).
// The pairing itself is the engine's: status --json says what it is, and
// `omarchy map | unmap | bundle` change it, one at a time. While the page is
// open, `omarchy list` and `omarchy status` add what status --json leaves out,
// and `effects` the moving light the automatic looks can have (`omarchy scene`).
import QtQuick
import Quickshell
import "../js/Format.js" as Format
import "../js/Light.js" as Light

Scope {
    id: root

    property var status: null
    property string activeTheme: ""
    property bool hasEngine: false
    property bool changing: false             // a change of the case is on its way that status may not say yet
    property var runner: null

    signal statusDirty()
    signal themesDirty()
    signal flashMessage(string key, string text, bool failed)

    readonly property var omarchy: status && status.omarchy && typeof status.omarchy === "object" ? status.omarchy : null
    readonly property string current: omarchy && omarchy.current ? String(omarchy.current) : ""
    // An engine without `source` can pair but has no verbs for the panel: words only.
    readonly property bool omarchyAvailable: hasEngine && current !== "" && !!omarchy.source
    readonly property bool omarchyAgent: omarchyAvailable && omarchy.agent === true

    property bool omarchyOpen: false
    property var omarchyEntry: null           // the theme's row of `omarchy list --json`
    property var omarchyDetail: null          // `omarchy status --json`
    property string omarchyBusy: ""           // "" | map | unmap | bundle | scene
    property string omarchyError: ""
    property string omarchyErrorTip: ""       // the engine's own words for it
    property var omarchyDone: null            // {verb, theme, text, caution}: what just worked, until the next change
    property string omarchyReplace: ""        // a look to put in a theme that has one already: the page asks first
    property var omarchyAdded: ({})           // Omarchy theme -> the case theme put in it since the panel started
    property var effects: null                // `effects --json`: the moving light to choose from
    property string sceneWant: ""             // picked but not yet with the engine ("off" for none)
    // The moving light automatic looks get: "off", an effect, or "" with an
    // engine that has none to give.
    readonly property string omarchyScene: sceneWant !== "" ? sceneWant
        : omarchyDetail && omarchyDetail.scene !== undefined && effects ? String(omarchyDetail.scene || "off") : ""
    property double askedAt: 0                // epoch s of the last --now: an older status doesn't know of it

    function forget() { omarchyError = ""; omarchyErrorTip = ""; omarchyDone = null; omarchyReplace = "" }
    // Also for a panel that opens again on the page, which then only reads
    // again: how a change went while it was closed is still there to see.
    function openOmarchy() {
        if (!omarchyAvailable) return false
        if (!omarchyOpen) forget()
        omarchyOpen = true
        readOmarchy()
        return true
    }
    function closeOmarchy() {
        if (sceneSoon.running) { sceneSoon.stop(); sendScene() }
        omarchyOpen = false
        omarchyEntry = null; omarchyDetail = null
        forget()
    }

    // Pairing the theme that is on needs no --now, which would put the whole
    // look on the case again. But only when it stays on: with a change on its
    // way, or another day theme behind the night theme, the case would go to
    // that one, and --now is what stops it.
    function staysOn(theme) {
        const s = status || {}
        return theme === activeTheme && theme === String(s.day_theme || "") && !s.busy && !(s.pending || []).length
            && !changing && omarchy.generating !== true && Number(s.ts || 0) > askedAt
    }
    // The case wears `theme` with the current Omarchy theme from now on.
    function mapOmarchy(theme) {
        theme = String(theme || "")
        if (!theme || !omarchyAvailable) return false
        return change("map", ["omarchy", "map", current, theme].concat(staysOn(theme) ? [] : ["--now"]), theme,
                      Format.themeName(theme) + " now goes with " + Format.themeName(current) + ".")
    }
    // Back to the look the theme brings, or the one made from its colours.
    function unmapOmarchy() {
        return change("unmap", ["omarchy", "unmap", current, "--now"], "",
                      Format.themeName(current) + " is back to its automatic look.")
    }
    // `replace`: the look already in the theme goes to the engine's trash first.
    function bundleOmarchy(theme, replace) {
        theme = String(theme || "")
        if (!theme) return false
        return change("bundle", ["omarchy", "bundle", theme, current].concat(replace ? ["--force"] : []), theme,
                      Format.themeName(theme) + " is in " + Format.themeName(current) + " now.")
    }
    // Building a look again puts it on the case, so stepping through the
    // choices waits until the last one stands.
    function setOmarchyScene(name) {
        name = String(name || "off")
        if (!omarchyAvailable || omarchyScene === "" || name === omarchyScene) return false
        sceneWant = name
        sceneSoon.restart()
        return true
    }
    function sendScene() {
        const want = sceneWant
        if (want === "") return
        if (omarchyBusy !== "") { sceneSoon.restart(); return }
        if (omarchyDetail && want === String(omarchyDetail.scene || "off")) { sceneWant = ""; return }
        const done = want === "off" ? "Automatic themes hold still now." : "Automatic themes have " + Light.title(want) + " now."
        if (!change("scene", ["omarchy", "scene", want], "", done)) sceneWant = ""
    }
    // Opens a terminal with the person's own agent on the job, outside the shell.
    function designOmarchy() {
        if (!omarchyAgent || !runner) return false
        runner.startDetached(["omarchy", "design"])
        return true
    }

    function change(verb, args, theme, done) {
        if (!omarchyAvailable || omarchyBusy !== "" || !runner) return false
        const slug = current
        omarchyBusy = verb
        forget()
        flashMessage("omarchy-failed", "", false)      // an older failure is no news any more
        runner.runEditor(args.concat(["--json"]), (c, o, e) => {
            omarchyBusy = ""
            if (args.indexOf("--now") >= 0) askedAt = Math.floor(Date.now() / 1000)
            const r = Format.parseJsonReply(o)
            if (verb === "scene") {
                if (c === 0 && r && omarchyDetail) omarchyDetail = Object.assign({}, omarchyDetail, { scene: r.scene === undefined ? null : r.scene })
                if (!sceneSoon.running) sceneWant = ""
            }
            if (c === 0) {
                const caution = verb === "bundle" && r ? Format.omarchyCaution(r.notes) : ""
                const text = done + (caution ? " " + caution : "")
                if (verb === "bundle") omarchyAdded = Object.assign({}, omarchyAdded, { [slug]: theme })
                if (!omarchyOpen) flashMessage("omarchy-" + verb, text, false)
                else if (verb === "bundle") omarchyDone = { verb: verb, theme: theme, text: text, caution: caution !== "" }
            } else {
                console.warn("[lumenaire] omarchy " + verb + " exit " + c + ": " + String(e).slice(0, 2000))
                if (omarchyOpen && r && r.error === "exists") omarchyReplace = theme
                else {
                    const why = Format.omarchyError(r, e, verb, theme, slug)
                    if (omarchyOpen) { omarchyErrorTip = why.tip; omarchyError = why.text }
                    else flashMessage("omarchy-failed", why.text, true)
                }
            }
            readOmarchy()
            themesDirty()
            statusDirty()
        })
        return true
    }
    function readOmarchy() {
        if (!omarchyOpen || !runner || !current) return
        const slug = current
        const read = (args, take) => runner.runEditor(args, (c, o, e) => {
            if (!omarchyOpen || slug !== current) return
            const r = Format.parseJsonReply(o)
            if (c === 0 && r && typeof r === "object") take(r)
            else console.warn("[lumenaire] " + args.join(" ") + " exit " + c + ": " + String(e).slice(0, 2000))
        })
        read(["omarchy", "list", "--json"], r => { omarchyEntry = (Format.list(r.themes) || []).find(t => t && t.slug === slug) || null })
        read(["omarchy", "status", "--json"], r => {
            omarchyDetail = r
            if (r.scene !== undefined && !effects) read(["effects", "--json"], e => { if (Array.isArray(e.effects)) effects = e })
        })
    }
    Timer { id: sceneSoon; interval: 600; onTriggered: root.sendScene() }
    // Omarchy switched while the page is open: it is about the new theme now.
    onCurrentChanged: {
        if (!omarchyOpen) return
        omarchyEntry = null; omarchyDetail = null
        forget()
        readOmarchy()
    }
}
