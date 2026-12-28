pragma ComponentBehavior: Bound
// Lumenaire — theme draft editor and live case preview controller (contract v1.2).
// Handles optimistic JSON-patch batching, capped stale-rev recovery, safe flush
// on closeEditor(true), save/revert/rename/delete, and preview.json tracking.
import QtQuick
import Quickshell
import Quickshell.Io
import "../js/Format.js" as Format
import "../js/LedColor.js" as LedColor

Scope {
    id: root

    // ---- inputs (bound by Service) ----------------------------------------
    property var status: null
    property var themeByName: ({})
    property var profile: null
    property string lights: ""
    property int panelOpenCount: 0
    property string configDir: ""
    property string cacheDir: ""
    property int previewIdleMinutes: 10
    property double now: Date.now() / 1000
    property var engineState: null
    property var mediaService: null
    property var runner: null

    signal statusDirty()
    signal themesDirty()
    signal jobsDirty()

    // ---- public editor state ----------------------------------------------
    readonly property bool editorAvailable: !!status && (Number(status.v_minor) >= 2 || Array.isArray(status.drafts))
    property var editor: null
    property var editorDraft: null
    property string editorState: "closed"     // closed | opening | idle | syncing | saving | failed
    property string editorError: ""
    property string editorErrorCode: ""
    property string editorErrorDetail: ""     // why, when something failed: a refusal or a note has none
    property string editorName: ""
    readonly property bool editorOpen: editorState !== "closed"
    readonly property bool editPending: pendingOps.length > 0 || inflightOps.length > 0 || lightNow !== null || lightQueue.length > 0
        || (mediaService ? (mediaService.draftBusy || mediaService.draftQueue.length > 0) : false)
    property var pendingOps: []
    property var inflightOps: []
    property bool flushBusy: false
    property int staleRetries: 0
    property var saveRetry: null
    property var saveAfterFlush: null
    // A Save on its way: behind the edits it waits for, or behind a running change.
    readonly property bool saveWaiting: saveAfterFlush !== null || saveRetry !== null
    property var closeDrain: null             // {name, ops, lights, mediaOps}: flushed in background when closing mid-edit
    // Another kind of light for a part (`theme light`): the engine carries the
    // part's colours into it, so these wait for its answer, one at a time.
    property var lightQueue: []               // [{where, choice, bar}]
    property var lightNow: null
    property var lightNote: null              // {where, text, level, tip}: what the last one had to say
    // The draft in a few related colours (`theme vary`): asked for only while
    // the page shows them, and again when the lights they are made from change.
    property var variations: null             // [{name, title, text, colors, current}]
    property bool variationsWanted: false
    property bool variationsBusy: false
    property string variationsFrom: ""             // the lights they were made from
    readonly property bool variationsAvailable: !!editor && editor.vary !== undefined
    readonly property var drafts: status && Array.isArray(status.drafts) ? status.drafts : []

    // ---- live preview state -----------------------------------------------
    property var preview: null
    property bool previewEnabled: true
    property real previewCountdown: -1
    property double previewDueAt: 0
    property bool previewWanted: false
    property bool previewSent: false
    readonly property var previewStates: ["queued", "applying", "live", "blocked"]
    readonly property bool previewLive: !!preview && previewStates.indexOf(String(preview.state)) >= 0
    readonly property real previewIdleLeft: {
        const p = preview
        if (!previewLive || !p || !isFinite(Number(p.idle_ends))) return -1
        const left = Math.max(0, Number(p.idle_ends) - now)
        return left <= 60 ? left : -1
    }
    property bool previewRefusedUnmeasured: false
    property string previewCheckFromEngine: ""
    property string previewMethod: ""
    readonly property bool previewUnmeasured: previewRefusedUnmeasured && previewMethod === ""
    readonly property string previewCheckCommand: previewCheckFromEngine || "lumenaire theme preview --measure"

    // ---- queries ----------------------------------------------------------
    function canEdit(name) {
        if (!editorAvailable) return "engine"
        if (!Format.profileUsable(profile)) return "no-profile"
        const t = name ? themeByName[name] : null
        if (t && t.editable === false) return String(t.edit_block || "v2")
        if (t && t.auto) return "auto"
        return ""
    }
    function ledShows(hex, cls) { return LedColor.shows(hex, cls, editor ? editor.calibration : null) }
    function ledHints(hex, cls) { return LedColor.hints(hex, cls, editor ? editor.calibration : null) }

    // ---- commands ---------------------------------------------------------
    function editTheme(name) {
        name = String(name || "")
        if (!name) return false
        openEditor(name, ["theme", "edit", name, "--json"])
        return true
    }
    function newTheme(name, fromName, palette) {
        name = String(name || "")
        if (!name) return false
        const args = ["theme", "new", name]
        if (fromName) args.push("--from", String(fromName))
        const pal = palette && typeof palette === "object"
            ? Object.keys(palette).filter(k => palette[k]).map(k => k + "=" + palette[k]) : []
        if (pal.length) args.push("--palette", pal.join(","))
        args.push("--json")
        openEditor(name, args)
        return true
    }
    function duplicateTheme(fromName, newName) { return newTheme(newName, fromName, null) }
    function openEditor(name, args) {
        if (closeDrain && closeDrain.name === name) closeDrain = null
        // Straight to "opening": "closed" on the way would send the person off the page.
        resetEditor("opening")
        editorName = name
        run(args, (c, o, e) => {
            if (editorName !== name) return
            const r = Format.parseJsonReply(o)
            if (c === 0 && r && r.theme) { acceptView(r); editorState = "idle"; return }
            failEditor(c, r, e)
        })
    }
    function editSet(path, value) { return editPatch([Format.setOp(String(path), value === undefined ? null : value)]) }
    function editReset(path) { return editPatch([{ op: "remove", path: String(path) }]) }
    function editPatch(ops) {
        if (!editorOpen || !editorName || !Array.isArray(ops) || ops.length === 0) return false
        let q = pendingOps
        for (const op of ops) q = Format.queueOp(q, op)
        pendingOps = q
        editorDraft = Format.applyOps(editorDraft || {}, ops)
        lightNote = null                      // it was about the change before this one
        editFlush.restart()
        armPreview()
        return true
    }
    // `where`: a role, a group or "scene"; `choice`: colour, gradient, an effect,
    // a built-in mode, strands or off; `bar`: inner or outer, for one bar of a fan.
    function setLight(where, choice, bar) {
        where = String(where || ""); choice = String(choice || ""); bar = String(bar || "")
        if (!editorOpen || !editorName || !where || !choice) return false
        lightQueue = lightQueue.filter(x => x.where !== where || x.bar !== bar).concat([{ where: where, choice: choice, bar: bar }])
        lightNote = null
        armPreview()
        pumpLight()
        return true
    }
    // A variation waits its turn like a light: of several picked quickly, the last counts.
    function setVariation(name) { return variationsAvailable && setLight("variation", name, "") }
    function lightArgs(name, job) {
        return (job.where === "variation" ? ["theme", "vary", name, job.choice] : ["theme", "light", name, job.where, job.choice])
            .concat(job.bar ? ["--bar", job.bar] : [], ["--json"])
    }
    function wantVariations(on) { variationsWanted = !!on; loadVariations() }
    function loadVariations() {
        if (!variationsWanted || !variationsAvailable || !editorName || editPending || variationsBusy) return
        // In one of them, the others are still made from what was there before it.
        const at = editor.vary && editor.vary.name && editor.vary.name !== "original", t = editor.theme || {}
        const from = at ? "variation" : JSON.stringify([t.palette, t.roles, t.scene, t.motion])
        if (from === variationsFrom || (at && variations !== null)) return
        const name = editorName
        variationsBusy = true
        run(["theme", "vary", name, "--json"], (c, o, e) => {
            variationsBusy = false
            if (editorName !== name) return
            const r = Format.parseJsonReply(o)
            variationsFrom = from                  // one that fails is not asked for again until something changes
            variations = c === 0 && r && Array.isArray(r.variations) ? r.variations : []
            if (c !== 0) console.warn("[lumenaire] theme vary exit " + c + ": " + String(e).slice(0, 2000))
            loadVariations()
        })
    }
    // Edits made before it go first; the ones made after it wait for its answer.
    function pumpLight() {
        if (lightNow || lightQueue.length === 0 || !editorName || flushBusy || (mediaService && mediaService.draftBusy)) return
        if (pendingOps.length) { editFlush.stop(); flushEdits(); return }
        const job = lightQueue[0], name = editorName
        lightQueue = lightQueue.slice(1)
        lightNow = job
        if (editorState === "idle") editorState = "syncing"
        run(lightArgs(name, job), (c, o, e) => {
            // Closed, or thrown away and opened again meanwhile.
            if (lightNow !== job) {
                if (closeDrain && closeDrain.name === name) drainClosedDraft()
                return
            }
            lightNow = null
            const r = Format.parseJsonReply(o)
            if (c === 0 && r && r.theme) {
                acceptView(r)
                const notes = (Array.isArray(r.notes) ? r.notes : []).filter(n => n).map(n => String(n.text || n))
                if (notes.length) lightNote = { where: job.where, text: notes[0], level: "", tip: notes.slice(1).join("\n") }
            } else {
                lightNote = { where: job.where, text: "That " + (job.where === "variation" ? "variation" : "light") + " didn't go through.", level: "urgent",
                              tip: Format.cleanError(r && r.error ? r.error : e) || "The engine exited " + c }
                console.warn("[lumenaire] theme " + (job.where === "variation" ? "vary" : "light") + " exit " + c + ": " + String(e).slice(0, 2000))
                stopSave(lightNote.tip)
            }
            if (editorState === "syncing") editorState = "idle"
            if (pendingOps.length) editFlush.restart()
            else afterFlush()
        })
    }
    function scheduleFlush() { editFlush.restart() }
    function stopFlush() { editFlush.stop() }

    function setPreviewEnabled(on) {
        previewEnabled = !!on
        if (!previewEnabled) {
            previewDebounce.stop(); previewCountdown = -1; previewWanted = false
            if (previewLive) endPreview("reverted")
        } else if (editorOpen) {
            previewNow()
        }
    }
    function previewNow() {
        if (!editorOpen || !previewEnabled) return false
        previewDebounce.stop()
        previewCountdown = -1
        previewWanted = true
        sendPreview()
        return true
    }
    function keepPreviewing() { run(["theme", "preview", "--keepalive", "--edited"], null) }
    function endPreview(reason) {
        previewDebounce.stop(); previewCountdown = -1; previewWanted = false
        run(["theme", "preview", "--end", "--reason", String(reason || "closed"), "--json"], null)
    }

    function saveTheme(opts) {
        const o = opts || {}
        if (!editorOpen || !editorName) return false
        if (editPending) { saveAfterFlush = o; flushEdits(); return true }
        const name = editorName
        const args = ["theme", "save", name]
        if (o.asName && o.asName !== name) args.push("--as", String(o.asName))
        if (o.apply === true) args.push("--apply")
        else if (o.apply === false) args.push("--no-apply")
        if (o.force) args.push("--force")
        args.push("--json")
        editorState = "saving"
        clearError(); lightNote = null
        run(args, (c, out, e) => {
            if (editorName !== name) return
            const r = Format.parseJsonReply(out)
            if (c === 0) {
                const saved = o.asName || name
                if (engineState) engineState.showFlash("saved", "Saved " + Format.themeName(saved) + "."
                    + (r && r.apply && r.apply.queued ? " Applying it to the case…" : ""))
                resetEditor()
                themesDirty()
                statusDirty()
                return
            }
            if (c === 75) {
                saveRetry = o
                editorState = "saving"
                editorError = "Waiting for the running change to finish, then saving…"
                return
            }
            if (c === 4) {
                editorState = "idle"
                editorErrorCode = "conflict"
                editorError = Format.themeName(name) + " was changed on disk since you started editing."
                editor = Object.assign({}, editor, { conflict: true })
                return
            }
            if (c === 2 && r && r.code === "media-pending") {
                editorState = "idle"
                editorErrorCode = "media-pending"
                editorError = Format.mediaEditError("media-pending").text
                jobsDirty()
                return
            }
            if (c === 2 && r && Array.isArray(r.problems)) {
                editorState = "idle"
                editorErrorCode = String(r.code || "invalid")
                editorError = r.error ? String(r.error) : "Fix the problems below to save."
                editor = Object.assign({}, editor, { problems: r.problems })
                return
            }
            failEditor(c, r, e, "It couldn't be saved.")
            editorState = "idle"
        })
        return true
    }

    function revertEdits() {
        if (!editorOpen || !editorName) return false
        const name = editorName
        const mode = editor ? editor.mode : "edit"
        const from = editor ? editor.from : ""
        pendingOps = []; inflightOps = []; lightQueue = []; lightNow = null; lightNote = null; editFlush.stop()
        saveAfterFlush = null; saveRetry = null
        if (mode !== "edit") {
            run(["theme", "discard", name], () => openEditor(name, ["theme", "new", name].concat(from ? ["--from", from] : []).concat(["--json"])))
            return true
        }
        openEditor(name, ["theme", "edit", name, "--fresh", "--json"])
        if (previewLive) endPreview("reverted")
        return true
    }

    // Close the editor. When `keep` is true, any un-flushed patch or media ops
    // are drained onto disk in the background so closing quickly never drops work.
    function closeEditor(keep) {
        const name = editorName
        const rev = editor && isFinite(Number(editor.rev)) ? Number(editor.rev) : null
        const remainingOps = pendingOps.slice()
        const remainingLights = lightQueue.slice()
        const remainingMedia = mediaService ? mediaService.draftQueue.slice() : []
        const busyNow = flushBusy || lightNow !== null || (mediaService && mediaService.draftBusy)
        if (previewLive || previewSent) endPreview("closed")
        if (name && keep && (remainingOps.length > 0 || remainingLights.length > 0 || remainingMedia.length > 0)) {
            closeDrain = { name: name, rev: rev, ops: remainingOps, lights: remainingLights, mediaOps: remainingMedia }
            resetEditor()
            if (!busyNow) drainClosedDraft()
            statusDirty()
            return
        }
        if (name && !keep) {
            closeDrain = null
            // One that was only looked at: another window may have changed the same draft since.
            const looked = editor && editor.mode === "edit" && !editor.dirty && !remainingOps.length && !remainingLights.length && !remainingMedia.length && !busyNow
            run(["theme", "discard", name].concat(looked ? ["--if-clean"] : []), null)
        }
        resetEditor()
        statusDirty()
    }
    function drainClosedDraft() {
        const d = closeDrain
        if (!d || !d.name) return
        if (d.ops && d.ops.length > 0) {
            const ops = d.ops
            closeDrain = { name: d.name, rev: d.rev, ops: [], lights: d.lights || [], mediaOps: d.mediaOps || [] }
            const args = ["theme", "set", d.name, "--patch-json", JSON.stringify(ops), "--json"]
            run(args, () => drainClosedDraft())
            return
        }
        if (d.lights && d.lights.length > 0) {
            const l = d.lights[0]
            closeDrain = { name: d.name, rev: d.rev, ops: [], lights: d.lights.slice(1), mediaOps: d.mediaOps || [] }
            run(lightArgs(d.name, l), () => drainClosedDraft())
            return
        }
        if (d.mediaOps && d.mediaOps.length > 0) {
            const op = d.mediaOps[0]
            closeDrain = { name: d.name, rev: d.rev, ops: [], mediaOps: d.mediaOps.slice(1) }
            const args = ["theme", "media", op.words[0], d.name, op.role].concat(op.words.slice(1), ["--json"])
            run(args, () => drainClosedDraft())
            return
        }
        closeDrain = null
        statusDirty()
    }

    function deleteTheme(name) {
        name = String(name || "")
        if (!name) return false
        run(["theme", "delete", name, "--json"], (c, o, e) => {
            const r = Format.parseJsonReply(o)
            if (c === 0) {
                if (engineState) engineState.showFlash("deleted", Format.themeName(name) + " moved to the theme trash.")
                if (editorName === name) resetEditor()
            } else if (engineState) {
                engineState.showFlash("delete-failed", deleteRefusal(name, c, r, e))
            }
            themesDirty()
            statusDirty()
        })
        return true
    }
    function renameTheme(oldName, newName) {
        oldName = String(oldName || ""); newName = String(newName || "")
        if (!oldName || !newName || oldName === newName) return false
        run(["theme", "rename", oldName, newName, "--json"], (c, o, e) => {
            const r = Format.parseJsonReply(o)
            if (c === 0) {
                if (engineState) engineState.showFlash("renamed", Format.themeName(oldName) + " is now " + Format.themeName(newName) + ".")
                if (editorName === oldName) editTheme(newName)
            } else if (engineState) {
                engineState.showFlash("rename-failed", "Renaming " + Format.themeName(oldName) + " failed: "
                    + (c === 75 ? "a change is running; try again when it finishes" : Format.cleanError(r && r.error ? r.error : e) || "exit " + c) + ".")
            }
            themesDirty()
            statusDirty()
        })
        return true
    }

    // ---- internals --------------------------------------------------------
    function run(args, done) { if (runner) runner.runEditor(args, done); else if (done) done(127, "", "no runner") }
    function deleteRefusal(name, c, r, e) {
        if (c === 75) return "A change is running; delete " + Format.themeName(name) + " when it finishes."
        if (r && r.code === "in-use") return Format.themeName(name) + " is in use (" + Format.cleanError(r.error) + "). Pick another theme first."
        return "Deleting " + Format.themeName(name) + " failed: " + (Format.cleanError(r && r.error ? r.error : e) || "exit " + c) + "."
    }
    function clearError() { editorError = ""; editorErrorCode = ""; editorErrorDetail = "" }
    // A Save that waited for a change that failed would save something else than
    // was asked for. Said at the top: the change's own line may be out of sight.
    function stopSave(why) {
        if (saveAfterFlush === null) return
        saveAfterFlush = null
        editorError = "A change didn't go through, so nothing is saved yet."
        editorErrorDetail = why
    }
    function resetEditor(next) {
        editFlush.stop(); previewDebounce.stop(); previewTick.stop()
        editor = null; editorDraft = null; editorName = ""; editorState = next || "closed"
        clearError()
        pendingOps = []; inflightOps = []; staleRetries = 0; saveAfterFlush = null; saveRetry = null
        lightQueue = []; lightNow = null; lightNote = null
        variations = null; variationsFrom = ""; variationsWanted = false
        previewCountdown = -1; previewWanted = false; previewSent = false
        if (mediaService) mediaService.resetScreens()
    }
    function acceptView(v) {
        const first = !editor
        clearError()                          // the engine answers again
        editor = v
        editorDraft = Format.applyOps(v.theme || {}, pendingOps)
        if (mediaService) mediaService.onEditorView(v, first)
        Qt.callLater(loadVariations)
    }
    // `what`: what didn't happen, for a theme that is open: the reason is then the line under it.
    function failEditor(c, r, e, what) {
        const code = r && r.code ? String(r.code) : ""
        editorErrorCode = code
        editorErrorDetail = ""
        if (c === 5) editorError = Format.editBlockText(code === "not-v3" ? "v2" : code === "no-profile" ? "no-profile" : "v2")
        else if (c === 127 || c === 126) editorError = "The Lumenaire engine isn't installed."
        else if (c === 2 && code === "exists") editorError = "That name is taken."
        else if (c === 1 && /usage:|unknown/.test(String(e))) { editorError = Format.editBlockText("engine"); editorErrorCode = "engine" }
        else editorError = (r && r.error ? Format.cleanError(r.error) : Format.cleanError(e) || "the engine exited " + c) + "."
        if (!editor) editorState = "failed"
        else if (what && ["engine", "not-v3", "no-profile"].indexOf(editorErrorCode) < 0) { editorErrorDetail = editorError; editorError = what }
        console.warn("[lumenaire] editor exit " + c + ": " + String(e).slice(0, 2000))
    }
    function flushEdits() {
        if (lightNow || (mediaService && mediaService.draftBusy)) return
        if (flushBusy || pendingOps.length === 0 || !editorName) {
            if (!flushBusy && pendingOps.length === 0) afterFlush()
            return
        }
        const name = editorName
        const ops = pendingOps
        pendingOps = []
        inflightOps = ops
        flushBusy = true
        if (editorState === "idle") editorState = "syncing"
        const args = ["theme", "set", name, "--patch-json", JSON.stringify(ops)]
        if (editor && isFinite(Number(editor.rev))) args.push("--base-rev", String(editor.rev))
        if (ops.some(o => Format.isAliasPtr(o.path))) args.push("--with-screens")
        args.push("--json")
        run(args, (c, o, e) => {
            flushBusy = false
            if (editorName !== name) {
                inflightOps = []
                if (closeDrain && closeDrain.name === name) drainClosedDraft()
                return
            }
            const r = Format.parseJsonReply(o)
            inflightOps = []
            if (c === 0 && r && r.theme) {
                staleRetries = 0
                acceptView(r)
                if (editorState === "syncing") editorState = "idle"
            } else if (c === 2 && r && r.code === "stale-rev" && staleRetries < 2) {
                staleRetries += 1
                pendingOps = ops.concat(pendingOps)
                flushBusy = true
                run(["theme", "show", name, "--json"], (c2, o2, e2) => {
                    flushBusy = false
                    if (editorName !== name) {
                        if (closeDrain && closeDrain.name === name) drainClosedDraft()
                        return
                    }
                    const v = Format.parseJsonReply(o2)
                    if (c2 === 0 && v && v.theme) { acceptView(v); editFlush.restart() }
                    else { pendingOps = []; loseEdits(c2, v, e2) }
                })
                return
            } else loseEdits(c, r, e)
            if (pendingOps.length) editFlush.restart()
            else afterFlush()
        })
    }
    // The engine didn't take the last edits: the page goes back to what the draft
    // holds, with only what was changed since on top, and says so.
    function loseEdits(c, r, e) {
        staleRetries = 0
        failEditor(c, r, e, "That change didn't go through.")
        stopSave(editorErrorDetail)
        editorDraft = Format.applyOps(editor && editor.theme ? editor.theme : {}, pendingOps)
        if (editorState === "syncing") editorState = "idle"
    }
    function afterFlush() {
        if (lightNow) return
        if (lightQueue.length) { pumpLight(); return }
        if (mediaService && mediaService.draftQueue.length) { mediaService.pumpDraft(); return }
        if (mediaService && mediaService.pendingJobReload) { mediaService.readJobs() }
        if (saveAfterFlush) { const o = saveAfterFlush; saveAfterFlush = null; saveTheme(o); return }
        if (previewWanted && previewCountdown < 0) sendPreview()
    }
    function armPreview() {
        if (!previewEnabled || previewUnmeasured || lights !== "on") return
        previewWanted = true
        previewDueAt = Date.now() / 1000 + 1
        previewCountdown = 1
        previewDebounce.restart()
        previewTick.restart()
    }
    function sendPreview() {
        if (!previewWanted || !editorOpen || !editorName) return
        if (editPending) return
        if (!editor || lights !== "on" || previewUnmeasured) return
        if ((editor.problems || []).some(p => p && p.level !== "warn")) return
        previewWanted = false
        const args = ["theme", "preview", editorName, "--rev", String(editor.rev)]
        if (!previewSent) args.push("--idle", String(Math.round(previewIdleMinutes * 60)))
        args.push("--json")
        previewSent = true
        run(args, (c, o, e) => {
            if (c !== 0) {
                const r = Format.parseJsonReply(o)
                if (r && r.code === "lights-off") return
                if (r && r.code === "unmeasured") {
                    const m = String(r.error || "").match(/run (lumenaire .+?)\.?$/)
                    previewCheckFromEngine = m ? m[1] : ""
                    previewRefusedUnmeasured = true
                    previewSent = false
                    return
                }
                console.warn("[lumenaire] preview exit " + c + ": " + String(e).slice(0, 2000))
            }
            previewFile.reload()
        })
    }
    function reloadPreviewFile() { previewFile.reload() }
    function reloadPreviewMethod() { previewMethodFile.reload() }
    function onStatusSnapshot(s) {
        if (saveRetry && s && !s.busy) { const o = saveRetry; saveRetry = null; saveTheme(o) }
    }
    function stop() {
        editFlush.stop(); previewDebounce.stop(); previewTick.stop(); panelCloseGrace.stop()
    }

    Timer { id: editFlush; interval: 250; onTriggered: root.flushEdits() }
    Timer { interval: 2000; repeat: true; running: root.saveRetry !== null; onTriggered: if (root.engineState) root.engineState.refreshStatus() }
    Timer {
        id: previewDebounce
        interval: 1000
        onTriggered: {
            root.previewCountdown = -1
            previewTick.stop()
            if (root.flushBusy || root.pendingOps.length || root.lightNow || root.lightQueue.length) return
            root.sendPreview()
        }
    }
    Timer {
        id: previewTick
        interval: 100
        repeat: true
        onTriggered: root.previewCountdown = Math.max(0, root.previewDueAt - Date.now() / 1000)
    }
    Timer {
        interval: 30000
        repeat: true
        running: root.editorOpen && root.previewLive
        onTriggered: root.run(["theme", "preview", "--keepalive"], null)
    }
    Timer {
        id: panelCloseGrace
        interval: 3000
        onTriggered: if (root.panelOpenCount === 0 && root.previewLive) root.endPreview("panel-closed")
    }
    onPanelOpenCountChanged: {
        if (panelOpenCount === 0 && previewLive) panelCloseGrace.restart()
        else if (panelOpenCount > 0) panelCloseGrace.stop()
    }

    FileView {
        id: previewMethodFile
        path: root.configDir + "/preview-method"
        watchChanges: true
        printErrors: false
        onLoaded: {
            const m = String(text() || "").trim()
            root.previewMethod = /^(effect|rgbconfig)$/.test(m) ? m : ""
            if (root.previewMethod && root.previewRefusedUnmeasured) {
                root.previewRefusedUnmeasured = false
                if (root.editorOpen) root.previewNow()
            }
        }
        onLoadFailed: root.previewMethod = ""
        onFileChanged: reload()
    }
    FileView {
        id: previewFile
        path: root.cacheDir + "/preview.json"
        watchChanges: true
        printErrors: false
        onLoaded: {
            let p = null
            try { p = JSON.parse(text()) } catch (e) { p = null }
            root.preview = p && typeof p === "object" && !Array.isArray(p) ? p : null
        }
        onLoadFailed: root.preview = null
        onFileChanged: reload()
    }

    Component.onDestruction: stop()
}
