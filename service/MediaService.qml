pragma ComponentBehavior: Bound
// Lumenaire — screen media view, picker listing, frame grabbing, media prepare
// jobs and draft screen edits (contract v1.3).
import QtQuick
import Quickshell
import "../js/Format.js" as Format

Scope {
    id: root

    property var status: null
    property var editorService: null
    property var runner: null

    readonly property bool screensAvailable: !!status && Number(status.v_minor) >= 3
    readonly property bool screensEditable: screensAvailable && !!editorService && !!editorService.editor
        && !!editorService.editor.screens && editorService.editor.screens.editable === true

    property var screensView: null
    property string screensState: "closed"       // closed | loading | idle | failed
    property string screensError: ""
    property string screenRole: ""
    property var mediaList: null
    property string mediaListState: "idle"       // idle | loading | failed
    property string mediaListError: ""
    property var mediaQuery: ({ source: "", role: "", query: "", offset: 0 })
    property var mediaJobs: []
    property var frame: null
    property string frameState: "idle"           // idle | loading | failed
    property var mediaNote: null
    property var jobThumbs: ({})
    property var dismissedJobs: ({})
    property var cancelledJobs: ({})
    property double screensOpenedAt: 0
    property var draftQueue: []
    property bool draftBusy: false
    property bool screensBusy: false
    property bool screensAgain: false
    property bool jobsBusy: false
    property bool pendingJobReload: false
    property int listSeq: 0
    property int frameSeq: 0
    property var frameWant: null
    property var appliedSeen: ({})
    property int staleRetries: 0

    function run(args, done) { if (runner) runner.runEditor(args, done); else if (done) done(127, "", "no runner") }
    function editorOpen() { return !!editorService && editorService.editorOpen }
    function editorName() { return editorService ? editorService.editorName : "" }

    function jobFor(role) {
        role = String(role || "")
        const name = editorName()
        for (const j of (mediaJobs || [])) {
            if (!j || j.role !== role || (j.draft && j.draft !== name)) continue
            const st = String(j.state || "")
            const code = Format.jobErrorCode(j)
            if (dismissedJobs[j.id] || cancelledJobs[j.id] || st === "done" || st === "cancelled") return null
            if (st === "failed" && (code === "superseded" || code === "no-draft")) return null
            if (st === "failed" && Number(j.ended || j.updated || 0) > 0 && Number(j.ended || j.updated) < screensOpenedAt - 5) return null
            return j
        }
        const v = screensView && Array.isArray(screensView.screens) ? screensView.screens.find(x => x && x.role === role) : null
        return v && v.pending && Format.jobRunning(v.pending) && !cancelledJobs[String(v.pending.job || "")]
            ? Object.assign({ id: String(v.pending.job || ""), role: role, draft: name }, v.pending) : null
    }
    function screenPreview(role) {
        if (!editorService || !editorService.previewLive) return null
        const p = editorService.preview
        return p && p.screens && p.screens.roles ? p.screens.roles[String(role)] || null : null
    }
    function jobThumb(id) { return jobThumbs[String(id)] || "" }

    function onEditorView(v, first) {
        if (v.screens_view && typeof v.screens_view === "object" && Array.isArray(v.screens_view.screens)) {
            screensView = v.screens_view
            screensState = "idle"
        } else if (first && screensEditable) {
            loadScreens()
            readJobs()
        }
    }

    function resetScreens() {
        screensSoon.stop(); listDebounce.stop(); frameDebounce.stop(); jobsSoon.stop(); indexSoon.stop()
        screensView = null; screensState = "closed"; screensError = ""; screenRole = ""
        mediaList = null; mediaListState = "idle"; mediaListError = ""; mediaQuery = { source: "", role: "", query: "", offset: 0 }
        mediaJobs = []; frame = null; frameState = "idle"; mediaNote = null; jobThumbs = ({}); dismissedJobs = ({}); cancelledJobs = ({})
        draftQueue = []; draftBusy = false; screensAgain = false; pendingJobReload = false; frameWant = null; appliedSeen = ({}); staleRetries = 0
        listSeq += 1; frameSeq += 1
        screensOpenedAt = Date.now() / 1000
    }
    function loadScreens() {
        const name = editorName()
        if (!editorOpen() || !name || !screensAvailable) return false
        if (screensBusy) { screensAgain = true; return true }
        if (!screensView) screensState = "loading"
        screensBusy = true
        run(["theme", "screens", name, "--json"], (c, o, e) => {
            screensBusy = false
            if (editorName() !== name) return
            const r = Format.parseJsonReply(o)
            if (c === 0 && r && Array.isArray(r.screens)) { screensView = r; screensState = "idle"; screensError = "" }
            else {
                screensState = screensView ? "idle" : "failed"
                screensError = r && (r.code === "no-profile" || r.code === "not-v3") ? Format.mediaEditError(r.code).text : "Couldn't read the screens."
                if (c !== 5) console.warn("[lumenaire] theme screens exit " + c + ": " + String(e).slice(0, 2000))
            }
            if (screensAgain) { screensAgain = false; screensSoon.restart() }
        })
        return true
    }
    function openScreen(role) {
        screenRole = String(role || "")
        mediaNote = null
        if (!screensView) loadScreens()
        readJobs()
        return true
    }
    function closeScreen() {
        screenRole = ""
        mediaList = null; mediaListState = "idle"; mediaListError = ""; listSeq += 1
        frame = null; frameState = "idle"; frameWant = null; frameSeq += 1
        mediaNote = null
    }

    // ---- picker -----------------------------------------------------------
    function listMedia(source, role, query, offset) {
        const was = mediaQuery
        mediaQuery = {
            source: ["theme", "library", "files"].indexOf(String(source)) >= 0 ? String(source) : "theme",
            role: String(role || screenRole),
            query: String(query || ""),
            offset: Math.max(0, Number(offset) || 0)
        }
        if (was.source !== mediaQuery.source || was.role !== mediaQuery.role) { mediaList = null; listSeq += 1 }
        if (mediaQuery.offset === 0) { mediaListState = "loading"; listDebounce.restart() }
        else runList(true)
        return true
    }
    function moreMedia() {
        if (!mediaList || mediaListState === "loading") return false
        const have = Array.isArray(mediaList.items) ? mediaList.items.length : 0
        if (have >= Number(mediaList.total)) return false
        mediaQuery = Object.assign({}, mediaQuery, { offset: have })
        runList(true)
        return true
    }
    function runList(append, limit) {
        const q = mediaQuery
        const name = editorName()
        if (!name || !q.role) return
        const args = ["media", "list", "--for", q.role, "--source", q.source === "theme" ? "theme:" + name : q.source, "--draft", name]
        if (q.query.trim() !== "") args.push("--query", q.query.trim())
        if (append && q.offset > 0) args.push("--offset", String(q.offset))
        args.push("--limit", String(limit || 60), "--json")
        const seq = ++listSeq
        mediaListState = "loading"
        run(args, (c, o, e) => {
            if (seq !== listSeq) return
            const r = Format.parseJsonReply(o)
            if (c === 0 && r && Array.isArray(r.items)) {
                if (append && q.offset > 0 && mediaList && Array.isArray(mediaList.items)) r.items = mediaList.items.concat(r.items)
                mediaList = r
                mediaListState = "idle"
                mediaListError = ""
                return
            }
            mediaListState = "failed"
            mediaListError = r && r.code === "missing-tool" ? "Screen editing needs ffmpeg and ImageMagick."
                : r && r.code === "no-profile" ? "Screen editing needs a hardware profile."
                : "This folder can't be read"
            console.warn("[lumenaire] media list exit " + c + ": " + String(e).slice(0, 2000))
        })
    }
    function frameAt(path, t) {
        frameWant = { path: String(path || ""), time: Number(t) }
        frameDebounce.restart()
        return true
    }
    function runFrame() {
        const w = frameWant
        if (!w || !w.path) return
        const args = ["media", "frame", w.path]
        if (isFinite(w.time) && w.time >= 0) args.push("--time", String(Math.round(w.time * 10) / 10))
        args.push("--max", "960", "--json")
        const seq = ++frameSeq
        frameState = "loading"
        run(args, (c, o, e) => {
            if (seq !== frameSeq) return
            const r = Format.parseJsonReply(o)
            if (c === 0 && r && r.path) { frame = Object.assign({}, r, { for: w.path }); frameState = "idle"; return }
            frameState = "failed"
            console.warn("[lumenaire] media frame exit " + c + ": " + String(e).slice(0, 2000))
        })
    }

    // ---- jobs -------------------------------------------------------------
    function prepareMedia(role, path, opts) {
        const o = opts || {}
        role = String(role || ""); path = String(path || "")
        const name = editorName()
        if (!editorOpen() || !name || !role || !path) return false
        const then = o.then === "clip-add" ? "clip-add" : "set"
        const args = ["media", "prepare", path, "--for", role, "--draft", name, "--then", then]
        if (then === "clip-add" && o.at !== null && o.at !== undefined && isFinite(Number(o.at))) args.push("--at", String(Math.round(Number(o.at))))
        if (Array.isArray(o.crop) && o.crop.length === 4) args.push("--crop", o.crop.map(n => Math.max(0, Math.round(Number(n)))).join(","))
        if (isFinite(Number(o.time)) && Number(o.time) > 0) args.push("--time", String(Math.round(Number(o.time) * 10) / 10))
        args.push("--json")
        mediaNote = null
        run(args, (c, out, e) => {
            if (editorName() !== name) return
            const r = Format.parseJsonReply(out)
            if (c === 0 && r && r.job && r.job.id) {
                if (o.thumb) { const m = Object.assign({}, jobThumbs); m[r.job.id] = String(o.thumb); jobThumbs = m }
                noteJob(r.job)
                jobsSoon.restart()
                return
            }
            const t = Date.now() / 1000
            noteJob({
                v: 1, id: "local-" + Math.round(t * 1000), draft: name, role: role, state: "failed",
                then: then, at: o.at === undefined ? null : o.at,
                source: { path: path }, recipe: { crop: Array.isArray(o.crop) ? o.crop : null, time: o.time || null },
                error: { code: r && r.code ? String(r.code) : c === 127 || c === 126 ? "missing-tool" : "broken", text: r && r.error ? String(r.error) : Format.cleanError(e) },
                started: t, updated: t, ended: t
            })
            console.warn("[lumenaire] media prepare exit " + c + ": " + String(e).slice(0, 2000))
        })
        return true
    }
    function cancelMedia(id) {
        id = String(id || "")
        if (!id) return false
        const c = Object.assign({}, cancelledJobs); c[id] = true; cancelledJobs = c
        if (id.indexOf("local-") === 0 || !editorName()) return true
        run(["media", "cancel", id, "--json"], (code, o, e) => {
            if (code !== 0) console.warn("[lumenaire] media cancel exit " + code + ": " + String(e).slice(0, 2000))
            jobsSoon.restart()
            screensSoon.restart()
        })
        return true
    }
    function retryMedia(id) {
        const j = (mediaJobs || []).find(x => x && x.id === String(id))
        if (!j || !j.source || !j.source.path) return false
        const d = Object.assign({}, dismissedJobs); d[j.id] = true; dismissedJobs = d
        return prepareMedia(j.role, j.source.path, {
            then: j.then, at: j.at, crop: j.recipe ? j.recipe.crop : null,
            time: j.recipe ? j.recipe.time : null, thumb: jobThumbs[j.id] || ""
        })
    }
    function noteJob(job) {
        if (!job || !job.id) return
        const list = (mediaJobs || []).filter(j => j && j.id !== job.id).concat([job])
        list.sort((a, b) => Number(b.started || 0) - Number(a.started || 0))
        mediaJobs = list
    }
    function scheduleJobs() { if (!jobsSoon.running) jobsSoon.start() }
    function restartJobs() { jobsSoon.restart() }
    function scheduleIndex() { if (!indexSoon.running) indexSoon.start() }

    function readJobs() {
        const name = editorName()
        if (!editorOpen() || !name || !screensAvailable) return
        if (jobsBusy) { jobsSoon.restart(); return }
        jobsBusy = true
        run(["media", "jobs", "--draft", name, "--json"], (c, o, e) => {
            jobsBusy = false
            if (editorName() !== name) return
            const r = Format.parseJsonReply(o)
            const list = Array.isArray(r) ? r : r && Array.isArray(r.jobs) ? r.jobs : null
            if (c !== 0 || !list) { if (c !== 0) console.warn("[lumenaire] media jobs exit " + c + ": " + String(e).slice(0, 2000)); return }
            const local = (mediaJobs || []).filter(j => j && String(j.id).indexOf("local-") === 0)
            const merged = list.filter(j => j && j.id).concat(local)
            merged.sort((a, b) => Number(b.started || 0) - Number(a.started || 0))
            const was = {}
            for (const j of (mediaJobs || [])) if (j && j.id) was[j.id] = String(j.state || "")
            mediaJobs = merged

            const ed = editorService ? editorService.editor : null
            const editsWaiting = editorService ? editorService.editPending : false
            let applied = false, ended = false, deferred = false
            const seen = Object.assign({}, appliedSeen)
            for (const j of merged) {
                if (j.applied && !seen[j.id]) {
                    const newer = ed && Number(j.applied.rev) > Number(ed.rev)
                    if (newer && editsWaiting) {
                        // Defer marking seen until pending edits settle so reloadDraft isn't dropped.
                        deferred = true
                    } else {
                        seen[j.id] = true
                        if (newer) applied = true
                        if (j.warnings && j.warnings.length && Number(j.ended || 0) >= screensOpenedAt - 5)
                            mediaNote = { role: j.role, text: String(j.warnings[0].text || ""), level: "" }
                    }
                }
                if (was[j.id] && Format.jobRunning({ state: was[j.id] }) && !Format.jobRunning(j)) ended = true
            }
            appliedSeen = seen
            pendingJobReload = deferred
            if (applied) reloadDraft()
            else if (ended || deferred) screensSoon.restart()
        })
    }
    function reloadDraft() {
        const name = editorName()
        if (!name || !editorService || editorService.editPending) { pendingJobReload = true; screensSoon.restart(); return }
        pendingJobReload = false
        run(["theme", "show", name, "--json"], (c, o, e) => {
            if (editorName() !== name) return
            const v = Format.parseJsonReply(o)
            if (c === 0 && v && v.theme) { editorService.acceptView(v); editorService.armPreview() }
            loadScreens()
        })
    }

    // ---- draft media edits (serialized with EditorService) ----------------
    function setScreenMedia(role, src, allFans) {
        const words = ["set", String(src || "none")]
        if (allFans) words.push("--all-fans")
        return mediaEdit(role, words)
    }
    function clipAdd(role, src, at) {
        const words = ["clips", "add", String(src || "")]
        if (at !== null && at !== undefined && isFinite(Number(at))) words.push("--at", String(Math.round(Number(at))))
        return mediaEdit(role, words)
    }
    function clipRemove(role, i) { return mediaEdit(role, ["clips", "remove", String(Math.round(Number(i) || 0))]) }
    function clipMove(role, from, to) { return mediaEdit(role, ["clips", "move", String(Math.round(Number(from) || 0)), String(Math.round(Number(to) || 0))]) }
    function setRotation(role, seconds, shuffle) {
        const n = Math.round(Number(seconds) || 0)
        return mediaEdit(role, ["rotate", n > 0 ? String(n) : "off", "--shuffle", shuffle ? "on" : "off"])
    }
    function setScreenMode(role, mode) { return mediaEdit(role, ["mode", mode === "media" ? "media" : "template"]) }
    function setScreenBrightness(role, v) {
        const n = v === null || v === undefined ? null : Math.max(0, Math.min(100, Math.round(Number(v))))
        return editorService ? editorService.editSet("/screens/@" + String(role) + "/brightness", n) : false
    }
    function mediaEdit(role, words) {
        if (!editorOpen() || !editorName() || !role || !editorService) return false
        draftQueue = draftQueue.concat([{ role: String(role), words: words }])
        mediaNote = null
        if (!editorService.flushBusy && !editorService.lightNow && !draftBusy && editorService.pendingOps.length === 0) pumpDraft()
        else if (editorService.pendingOps.length && !editorService.flushBusy) { editorService.stopFlush(); editorService.flushEdits() }
        return true
    }
    function pumpDraft() {
        if (!editorService || draftBusy || editorService.flushBusy || editorService.lightNow || draftQueue.length === 0 || !editorName()) return
        if (editorService.pendingOps.length) { editorService.flushEdits(); return }
        const op = draftQueue[0]
        draftQueue = draftQueue.slice(1)
        draftBusy = true
        const name = editorName()
        const ed = editorService.editor
        const args = ["theme", "media", op.words[0], name, op.role].concat(op.words.slice(1))
        if (ed && isFinite(Number(ed.rev))) args.push("--base-rev", String(ed.rev))
        args.push("--with-screens", "--json")
        if (editorService.editorState === "idle") editorService.editorState = "syncing"
        run(args, (c, o, e) => {
            draftBusy = false
            if (editorName() !== name) {
                if (editorService.closeDrain && editorService.closeDrain.name === name) editorService.drainClosedDraft()
                return
            }
            const r = Format.parseJsonReply(o)
            if (c === 0 && r && r.theme) {
                staleRetries = 0
                editorService.acceptView(r)
                const notes = Array.isArray(r.notes) ? r.notes.filter(n => n) : []
                if (notes.length) mediaNote = { role: op.role, text: String(notes[0].text || notes[0]), level: "" }
                if (editorService.editorState === "syncing") editorService.editorState = "idle"
                editorService.armPreview()
            } else if (c === 2 && r && r.code === "stale-rev" && staleRetries < 2) {
                staleRetries += 1
                draftQueue = [op].concat(draftQueue)
                draftBusy = true
                run(["theme", "show", name, "--json"], (c2, o2, e2) => {
                    draftBusy = false
                    if (editorName() !== name) {
                        if (editorService.closeDrain && editorService.closeDrain.name === name) editorService.drainClosedDraft()
                        return
                    }
                    const v = Format.parseJsonReply(o2)
                    if (c2 === 0 && v && v.theme) {
                        editorService.acceptView(v)
                        pumpDraft()
                    } else {
                        staleRetries = 0
                        draftQueue = draftQueue.slice(1)
                        const w = Format.mediaEditError(v && v.code ? v.code : "")
                        mediaNote = { role: op.role, text: w.text, level: w.level, tip: v && v.error ? Format.cleanError(v.error) : Format.cleanError(e2) }
                        editorService.stopSave(mediaNote.tip)
                        if (editorService.editorState === "syncing") editorService.editorState = "idle"
                        if (draftQueue.length) pumpDraft()
                        else editorService.afterFlush()
                    }
                })
                return
            } else {
                staleRetries = 0
                const w = Format.mediaEditError(r && r.code ? r.code : "")
                mediaNote = { role: op.role, text: w.text, level: w.level, tip: r && r.error ? Format.cleanError(r.error) : Format.cleanError(e) }
                editorService.stopSave(mediaNote.tip)
                if (editorService.editorState === "syncing") editorService.editorState = "idle"
                console.warn("[lumenaire] theme media exit " + c + ": " + String(e).slice(0, 2000))
                screensSoon.restart()
            }
            if (editorService.pendingOps.length) editorService.scheduleFlush()
            else if (editorService.lightQueue.length) editorService.pumpLight()
            else if (draftQueue.length) pumpDraft()
            else editorService.afterFlush()
        })
    }

    function stop() {
        screensSoon.stop(); listDebounce.stop(); frameDebounce.stop(); jobsSoon.stop(); indexSoon.stop()
    }

    Timer { id: screensSoon; interval: 300; onTriggered: root.loadScreens() }
    Timer { id: listDebounce; interval: 200; onTriggered: root.runList(false) }
    Timer { id: frameDebounce; interval: 150; onTriggered: root.runFrame() }
    Timer { id: jobsSoon; interval: 250; onTriggered: root.readJobs() }
    Timer {
        id: indexSoon
        interval: 1000
        onTriggered: {
            if (root.screenRole && root.mediaQuery.role && root.mediaList)
                root.runList(false, Math.max(60, Array.isArray(root.mediaList.items) ? root.mediaList.items.length : 60))
            const v = root.screensView
            if (v && Array.isArray(v.screens) && v.screens.some(x => x && x.media && x.media.thumb_state !== "ready")) root.loadScreens()
        }
    }

    Component.onDestruction: stop()
}
