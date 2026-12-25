pragma ComponentBehavior: Bound
// Lumenaire — service coordinator. The single instance behind every bar widget
// and panel; views bind to the API below and never spawn processes themselves.
//
// Composed from focused sub-services:
//   EngineState     status/themes snapshots, op state machine, single notice
//   DaemonLink      persistent read-only socket to lianli-daemon
//   Sensors         CPU/GPU temperature sources
//   FileWatcher     inotifywait watch with exponential backoff
//   EditorService   theme draft edits, save/revert/rename/delete, live preview
//   MediaService    screen editor view, media picker, frame grabber, prepare jobs
//   DesktopService  animated desktop wallpaper state & settings
//   OmarchyService  which case theme goes with the desktop's Omarchy theme
import QtQuick
import Quickshell
import Quickshell.Io
import "../js/Format.js" as Format

Scope {
    id: root

    // Injected by the shell after construction (shell.qml ensureService).
    property var shell: null
    property var manifest: null
    property string omarchyPath: ""

    readonly property string pluginId: "io.github.nocstah.lumenaire"
    readonly property string home: Quickshell.env("HOME") || ""
    readonly property string userBin: home + "/.local/bin/lumenaire"
    readonly property string legacyBin: home + "/.local/bin/pc-lights"
    readonly property string bundledBin: String(Qt.resolvedUrl("../bin/lumenaire")).replace(/^file:\/\//, "")
    property string pclBin: Quickshell.env("LUMENAIRE_PCL_BIN") || ""
    property string configDir: home + "/.config/pc-lights"
    property string cacheDir: home + "/.cache/pc-lights"
    property string omarchyStateDir: home + "/.local/state/omarchy/current"
    property string daemonSocket: (Quickshell.env("XDG_RUNTIME_DIR") || "/run/user/1000") + "/lianli-daemon.sock"
    property bool started: false

    // ---- public API: engine & lighting state ------------------------------
    readonly property bool ready: engineState.ready
    readonly property string engineError: engineState.engineError
    readonly property var status: engineState.status
    readonly property var themes: engineState.themes
    readonly property var themeByName: engineState.themeByName
    readonly property string activeTheme: status && status.theme ? String(status.theme) : ""
    readonly property string dayTheme: status && status.day_theme ? String(status.day_theme) : ""
    readonly property string nightTheme: status && status.schedule && status.schedule.night_theme ? String(status.schedule.night_theme) : ""
    readonly property string screensShow: status && status.screens_show ? String(status.screens_show) : ""
    readonly property string lights: optimistic("lights", status ? status.lights : "")
    readonly property string screens: optimistic("screens", status ? status.screens : "")
    readonly property bool clipsPaused: clipsWant !== null ? clipsWant.paused
        : !!(status && status.clips && (status.clips.state === "off" || (status.clips.paused_at !== null && status.clips.paused_at !== undefined)))
    readonly property var rotation: status && Array.isArray(status.rotation) ? status.rotation : []
    readonly property var schedule: status && status.schedule ? status.schedule : null
    readonly property var omarchy: status && status.omarchy ? status.omarchy : null

    readonly property string engine: engineState.engine
    readonly property var busy: engineState.busy
    readonly property int busyElapsed: engineState.busyElapsed
    readonly property var pending: engineState.pending
    readonly property var lastRun: engineState.lastRun
    readonly property var ops: engineState.ops
    readonly property bool failureUnseen: engineState.failureUnseen
    readonly property string busyLabel: engineState.busyLabel
    readonly property string queuedLabel: engineState.queuedLabel
    readonly property string failureLabel: engineState.failureLabel

    // ---- daemon & sensors -------------------------------------------------
    readonly property string daemonState: !hasLianli || (lianliQuiet && daemonLink.linkState !== "online") ? "absent"
        : daemonLink.enabled ? daemonLink.linkState : "connecting"
    readonly property bool daemonOnline: daemonLink.online
    readonly property string daemonVersion: daemonLink.version
    readonly property string transport: daemonLink.transport

    readonly property var pumpRpm: daemonLink.pumpRpm
    readonly property var coolantC: daemonLink.coolantC
    readonly property var coolantAgeS: daemonLink.coolantAgeS
    readonly property bool coolantStale: daemonLink.coolantStale
    readonly property var cpuC: sensors.cpuC
    readonly property var gpuC: sensors.gpuC
    readonly property var gpuUtil: sensors.gpuUtil
    readonly property var gpuW: sensors.gpuW
    readonly property bool gpuFailed: sensors.gpuFailed
    readonly property var fans: daemonLink.fans
    readonly property var missingDevices: daemonLink.missingDevices
    readonly property var screensOnUsb: status && status.screens_on_usb ? status.screens_on_usb : daemonLink.lcdCount
    readonly property var nowPlaying: daemonLink.nowPlaying
    readonly property var alert: daemonLink.alert || (status && status.alert ? status.alert : null)

    // ---- hardware profile (v1.1) ------------------------------------------
    readonly property var profile: engineState.profile
    readonly property string profileState: profile && profile.state ? String(profile.state) : ""
    readonly property var sensorSources: sensors.sources
    readonly property var liveSources: sensors.mode === "profile" ? sensors.sources : null
    readonly property bool profilePending: !!profile && !Format.profileUsable(profile)
    readonly property bool hasLianli: !Format.backendOff(profile, "lianli") && !(profilePending && Format.noLianliGear(liveSources))
    readonly property bool lianliQuiet: profilePending && !daemonLink.everOnline
    readonly property bool hasPump: hasLianli && !lianliQuiet && Format.hasPump(profile, daemonLink.devices, liveSources)
    readonly property bool hasCpuSensor: sensors.cpuAvailable
    readonly property bool hasGpuSensor: sensors.gpuAvailable
    readonly property var powerDetail: Format.powerDetail(profile, hasPump)
    readonly property var screensWant: Format.screensWant(status, daemonLink.lcdCount)

    readonly property string notice: engineState.notice.text
    readonly property string noticeLevel: engineState.notice.level
    readonly property string noticeKey: String(engineState.notice.key || "")
    readonly property var noticeActions: engineState.notice.actions

    property int panelOpenCount: 0
    readonly property int previewRev: engineState.previewRev
    property double previewsLaunchedAt: 0
    readonly property bool previewsBuilding: !!(status && status.previews_building) || engineState.now - previewsLaunchedAt < 5
    readonly property var settings: readSettings(fileConfig)

    // ---- theme editor & live preview (v1.2) -------------------------------
    readonly property bool editorAvailable: editorSvc.editorAvailable
    readonly property var editor: editorSvc.editor
    readonly property var editorDraft: editorSvc.editorDraft
    readonly property string editorState: editorSvc.editorState
    readonly property string editorError: editorSvc.editorError
    readonly property string editorErrorCode: editorSvc.editorErrorCode
    readonly property string editorErrorDetail: editorSvc.editorErrorDetail
    readonly property string editorName: editorSvc.editorName
    readonly property bool editorOpen: editorSvc.editorOpen
    readonly property bool editPending: editorSvc.editPending
    readonly property bool saveWaiting: editorSvc.saveWaiting
    readonly property var drafts: editorSvc.drafts
    readonly property var lightNow: editorSvc.lightNow
    readonly property var lightQueue: editorSvc.lightQueue
    readonly property var lightNote: editorSvc.lightNote
    readonly property var variations: editorSvc.variations
    readonly property bool variationsAvailable: editorSvc.variationsAvailable

    readonly property var preview: editorSvc.preview
    readonly property bool previewEnabled: editorSvc.previewEnabled
    readonly property real previewCountdown: editorSvc.previewCountdown
    readonly property bool previewLive: editorSvc.previewLive
    readonly property real previewIdleLeft: editorSvc.previewIdleLeft
    readonly property bool previewUnmeasured: editorSvc.previewUnmeasured
    readonly property string previewCheckCommand: editorSvc.previewCheckCommand

    // ---- screen editor & media jobs (v1.3) --------------------------------
    readonly property bool screensAvailable: mediaSvc.screensAvailable
    readonly property bool screensEditable: mediaSvc.screensEditable
    readonly property var screensView: mediaSvc.screensView
    readonly property string screensState: mediaSvc.screensState
    readonly property string screensError: mediaSvc.screensError
    readonly property string screenRole: mediaSvc.screenRole
    readonly property var mediaList: mediaSvc.mediaList
    readonly property string mediaListState: mediaSvc.mediaListState
    readonly property string mediaListError: mediaSvc.mediaListError
    readonly property var mediaQuery: mediaSvc.mediaQuery
    readonly property var mediaJobs: mediaSvc.mediaJobs
    readonly property var frame: mediaSvc.frame
    readonly property string frameState: mediaSvc.frameState
    readonly property var mediaNote: mediaSvc.mediaNote
    readonly property var draftQueue: mediaSvc.draftQueue

    // ---- desktop wallpaper (v1.4) -----------------------------------------
    readonly property var desktopStatus: desktopSvc.desktopStatus
    readonly property string desktopHome: desktopSvc.desktopHome
    readonly property bool desktopAvailable: desktopSvc.desktopAvailable
    readonly property string desktopTheme: desktopSvc.desktopTheme
    readonly property string desktopState: desktopSvc.desktopState
    readonly property string desktopError: desktopSvc.desktopError
    readonly property string desktopErrorTip: desktopSvc.desktopErrorTip
    readonly property var desktopRead: desktopSvc.desktopRead
    readonly property var desktopLocal: desktopSvc.desktopLocal
    readonly property var desktopQueue: desktopSvc.desktopQueue
    readonly property bool desktopBusy: desktopSvc.desktopBusy
    readonly property var desktop: desktopSvc.desktop
    readonly property var desktopCurrent: desktopSvc.desktopCurrent

    // ---- the Omarchy theme and the case (v1.5) ----------------------------
    readonly property bool omarchyAvailable: omarchySvc.omarchyAvailable
    readonly property bool omarchyAgent: omarchySvc.omarchyAgent
    readonly property var omarchyEntry: omarchySvc.omarchyEntry
    readonly property var omarchyDetail: omarchySvc.omarchyDetail
    readonly property string omarchyBusy: omarchySvc.omarchyBusy
    readonly property string omarchyError: omarchySvc.omarchyError
    readonly property string omarchyErrorTip: omarchySvc.omarchyErrorTip
    readonly property string omarchyReplace: omarchySvc.omarchyReplace
    readonly property var omarchyAdded: omarchySvc.omarchyAdded
    readonly property var omarchyDone: omarchySvc.omarchyDone
    readonly property string omarchyScene: omarchySvc.omarchyScene
    readonly property var effects: omarchySvc.effects

    // ---- actions ----------------------------------------------------------
    function pick(name) {
        name = String(name || "")
        if (!name) return false
        engineState.beginOp("theme", name)
        launch(["--detach", "pick", name], (c, o, e) => engineState.launched("theme", c, o, e))
        return true
    }
    function setLights(on) { return power("lights", !!on) }
    function setScreens(on) { return power("screens", !!on) }
    function power(kind, on) {
        engineState.beginOp(kind, on)
        launch(["--detach", on ? "on" : "off", kind], (c, o, e) => engineState.launched(kind, c, o, e))
        return true
    }
    function setSchedule(on) {
        engineState.beginOp("schedule", !!on)
        launch(["--detach", "schedule", on ? "on" : "off"], (c, o, e) => engineState.launched("schedule", c, o, e))
        return true
    }
    function skipRefusal() {
        if (busy !== null) return "A theme change is running; skip again when it finishes."
        if (screens !== "on") return "Nothing to skip: screens are off."
        if (clipsPaused) return "Nothing to skip: clips are paused."
        if (!engineState.canChange("clips")) return "Nothing to skip: the Lian Li daemon isn't answering."
        return ""
    }
    function skipClip() {
        const why = skipRefusal()
        if (why) { engineState.showFlash("skip-refused", why); return false }
        engineState.beginOp("clips", "next")
        launch(["--detach", "clips", "next", "--nowait"], (c, o, e) => {
            if (c === 75) {
                engineState.setOp("clips", null)
                engineState.showFlash("skip-busy", "A theme change is running; skip again when it finishes.")
            } else {
                engineState.launched("clips", c, o, e)
            }
        })
        return true
    }
    function setClipsPaused(paused) {
        clipsWant = { paused: !!paused, at: Date.now() / 1000 }
        clipsWantClear.restart()
        launch(["clips", paused ? "pause" : "resume"], (c, o, e) => {
            if (c !== 0) {
                console.warn("[lumenaire] clips " + (paused ? "pause" : "resume") + " exit " + c + ": " + String(e).slice(0, 2000))
                clipsWant = null
            }
            engineState.refreshStatus()
        })
    }
    function detect() {
        if (!engineState.canChange("detect")) return false
        engineState.beginOp("detect", true)
        launch(["--detach", "detect"], (c, o, e) => engineState.launched("detect", c, o, e))
        return true
    }
    function copyCommand(text) { if (text) Quickshell.execDetached(["wl-copy", String(text)]) }
    function copyPreviewCheckCommand() { copyCommand(previewCheckCommand) }
    function copyInstallCommand() { if (engineState.installCommand) Quickshell.execDetached(["wl-copy", engineState.installCommand]) }
    function retryLast() {
        const r = engineState.retryTarget()
        if (!r) return false
        if (r.kind === "detect") return detect()
        if (r.kind === "theme") return pick(r.desired)
        if (r.kind === "lights" || r.kind === "screens") return power(r.kind, !!r.desired)
        if (r.kind === "schedule") return setSchedule(!!r.desired)
        if (r.kind === "clips") return skipClip()
        return false
    }
    function refresh() {
        engineState.refreshStatus()
        engineState.refreshThemes()
        daemonLink.requestConfig()
        daemonLink.poke()
        sensors.refreshSources()
    }
    function buildPreviews(force) {
        if (previewsBuilding || !pclBin) return false
        previewsLaunchedAt = Date.now() / 1000
        engineState.now = previewsLaunchedAt
        const args = ["--detach", "previews"]
        if (force) args.push("--force")
        launch(args, (c, o, e) => {
            if (c !== 0) console.warn("[lumenaire] previews launch exit " + c + ": " + String(e).slice(0, 2000))
            engineState.refreshStatus()
        })
        return true
    }
    function panelOpened() {
        panelOpenCount += 1
        if (panelOpenCount !== 1) return
        engineState.now = Date.now() / 1000
        daemonLink.requestConfig()
        engineState.refreshStatus()
        previewsCheck = true
        engineState.refreshThemes()
        if (desktopStatus) desktopSvc.scheduleRefresh()
    }
    function panelClosed() { panelOpenCount = Math.max(0, panelOpenCount - 1) }
    function ackFailure() { engineState.ack() }
    function dismissNotice() { engineState.dismissNotice() }
    function showLog() { Quickshell.execDetached(["xdg-terminal-exec", "journalctl", "--user", "-t", "pc-lights", "-n", "200", "-f"]) }
    function themeState(name) { return engineState.themeState(name) }
    function canChange(kind) { return engineState.canChange(kind) }
    function displayName(name) { return engineState.displayName(name) }

    // Editor & preview forwarding
    function canEdit(name) { return editorSvc.canEdit(name) }
    function ledShows(hex, cls) { return editorSvc.ledShows(hex, cls) }
    function ledHints(hex, cls) { return editorSvc.ledHints(hex, cls) }
    function editTheme(name) { return editorSvc.editTheme(name) }
    function newTheme(name, fromName, palette) { return editorSvc.newTheme(name, fromName, palette) }
    function duplicateTheme(fromName, newName) { return editorSvc.duplicateTheme(fromName, newName) }
    function editSet(path, value) { return editorSvc.editSet(path, value) }
    function editReset(path) { return editorSvc.editReset(path) }
    function editPatch(ops) { return editorSvc.editPatch(ops) }
    function setLight(where, choice, bar) { return editorSvc.setLight(where, choice, bar) }
    function setVariation(name) { return editorSvc.setVariation(name) }
    function wantVariations(on) { editorSvc.wantVariations(on) }
    function setPreviewEnabled(on) { editorSvc.setPreviewEnabled(on) }
    function previewNow() { return editorSvc.previewNow() }
    function keepPreviewing() { editorSvc.keepPreviewing() }
    function endPreview(reason) { editorSvc.endPreview(reason) }
    function saveTheme(opts) { return editorSvc.saveTheme(opts) }
    function revertEdits() { return editorSvc.revertEdits() }
    function closeEditor(keep) { editorSvc.closeEditor(keep) }
    function deleteTheme(name) { return editorSvc.deleteTheme(name) }
    function renameTheme(oldName, newName) { return editorSvc.renameTheme(oldName, newName) }

    // Screen media forwarding
    function jobFor(role) { return mediaSvc.jobFor(role) }
    function screenPreview(role) { return mediaSvc.screenPreview(role) }
    function jobThumb(id) { return mediaSvc.jobThumb(id) }
    function loadScreens() { return mediaSvc.loadScreens() }
    function openScreen(role) { return mediaSvc.openScreen(role) }
    function closeScreen() { mediaSvc.closeScreen() }
    function listMedia(source, role, query, offset) { return mediaSvc.listMedia(source, role, query, offset) }
    function moreMedia() { return mediaSvc.moreMedia() }
    function frameAt(path, t) { return mediaSvc.frameAt(path, t) }
    function prepareMedia(role, path, opts) { return mediaSvc.prepareMedia(role, path, opts) }
    function cancelMedia(id) { return mediaSvc.cancelMedia(id) }
    function retryMedia(id) { return mediaSvc.retryMedia(id) }
    function setScreenMedia(role, src, allFans) { return mediaSvc.setScreenMedia(role, src, allFans) }
    function clipAdd(role, src, at) { return mediaSvc.clipAdd(role, src, at) }
    function clipRemove(role, i) { return mediaSvc.clipRemove(role, i) }
    function clipMove(role, from, to) { return mediaSvc.clipMove(role, from, to) }
    function setRotation(role, seconds, shuffle) { return mediaSvc.setRotation(role, seconds, shuffle) }
    function setScreenMode(role, mode) { return mediaSvc.setScreenMode(role, mode) }
    function setScreenBrightness(role, v) { return mediaSvc.setScreenBrightness(role, v) }

    // Desktop wallpaper forwarding
    function loadDesktop(theme) { return desktopSvc.loadDesktop(theme) }
    function closeDesktop() { desktopSvc.closeDesktop() }
    function setDesktop(key, value, theme) { return desktopSvc.setDesktop(key, value, theme) }
    function resetDesktop(theme) { return desktopSvc.resetDesktop(theme) }

    // Omarchy pairing forwarding
    function openOmarchy() { return omarchySvc.openOmarchy() }
    function closeOmarchy() { omarchySvc.closeOmarchy() }
    function mapOmarchy(theme) { return omarchySvc.mapOmarchy(theme) }
    function unmapOmarchy() { return omarchySvc.unmapOmarchy() }
    function bundleOmarchy(theme, replace) { return omarchySvc.bundleOmarchy(theme, replace) }
    function designOmarchy() { return omarchySvc.designOmarchy() }
    function setOmarchyScene(name) { return omarchySvc.setOmarchyScene(name) }

    // ---- internals --------------------------------------------------------
    property bool previewsCheck: false
    property var clipsWant: null
    property string lastDaemonUnit: ""
    property string clipSig: ""
    property double lastAutoPreviews: 0

    function optimistic(kind, fallback) {
        const op = engineState.ops[kind]
        if (op && ["launching", "queued", "applying"].indexOf(op.phase) >= 0) return op.desired ? "on" : "off"
        return fallback ? String(fallback) : ""
    }
    function maybeBuildPreviews() {
        const t = Date.now() / 1000
        if (previewsBuilding || t - lastAutoPreviews < 60) return
        if (!(themes || []).some(x => x && x.preview_stale)) return
        lastAutoPreviews = t
        buildPreviews(false)
    }

    // Sub-service command runner (lock-free, no status poll afterwards).
    function runEditor(args, done) {
        if (!pclBin) { if (done) done(127, "", "no engine"); return }
        launchArgv(engineState.cmd(args), done, true)
    }
    function launch(args, done) { launchArgv(engineState.cmd(args), done, false) }
    // Something of its own that outlives the panel and the shell (a terminal).
    function startDetached(args) { if (pclBin) Quickshell.execDetached(engineState.cmd(args)) }
    function launchArgv(argv, done, quiet) {
        const p = launcherComp.createObject(root, { command: argv })
        if (!p) { console.warn("[lumenaire] could not create a launcher"); if (done) done(-1, "", "launcher unavailable"); return }
        p.done = done
        p.running = true
        if (!quiet) statusSoon.restart()
    }

    Component {
        id: launcherComp
        Process {
            id: lp
            property var done: null
            stdout: StdioCollector { id: lpOut; waitForEnd: true }
            stderr: StdioCollector { id: lpErr; waitForEnd: true }
            onExited: (code, st) => {
                const cb = lp.done, o = lpOut.text, e = lpErr.text
                lp.done = null
                lp.destroy()
                if (cb) cb(code, o, e)
            }
        }
    }

    Timer { id: clipsWantClear; interval: 5000; onTriggered: root.clipsWant = null }
    Timer { id: statusSoon; interval: 250; onTriggered: engineState.refreshStatus() }
    Timer { id: themesSoon; interval: 300; onTriggered: engineState.refreshThemes() }
    Timer { id: themesLate; interval: 2000; onTriggered: engineState.refreshThemes() }
    Timer { id: sensorsSoon; interval: 300; onTriggered: sensors.refreshSources() }

    readonly property bool inFlight: busy !== null || pending.length > 0 || engineState.opsInFlight
    Timer {
        interval: fileWatcher.missing ? 5000 : root.inFlight ? 15000 : root.panelOpenCount > 0 ? 60000 : 300000
        repeat: true
        running: root.started
        onTriggered: engineState.refreshStatus()
    }
    Timer {
        interval: 1000
        repeat: true
        running: root.started && (root.panelOpenCount > 0 || root.inFlight || engineState.opsSettling
                                  || engineState.resultFresh || (engineState.flash !== null && !engineState.flashFailed))
        onTriggered: engineState.tick()
    }

    // ---- settings (shell.json) --------------------------------------------
    property var fileConfig: null
    FileView {
        path: root.home + "/.config/omarchy/shell.json"
        watchChanges: true
        printErrors: false
        onLoaded: {
            let parsed = null
            try { parsed = JSON.parse(text()) } catch (e) { parsed = null }
            root.fileConfig = parsed
        }
        onLoadFailed: root.fileConfig = null
        onFileChanged: reload()
    }
    function entryIn(config) {
        const bar = config && config.bar && typeof config.bar === "object" ? config.bar : null
        const layout = bar && bar.layout ? bar.layout : {}
        for (const section of ["left", "center", "right"]) {
            const list = layout[section]
            if (!Array.isArray(list)) continue
            for (const e of list) if (e && (e === pluginId || e.id === pluginId)) return typeof e === "object" ? e : {}
        }
        return null
    }
    function asNum(v, fb) { const n = Number(v); return v !== null && v !== "" && isFinite(n) ? n : fb }
    function readSettings(config) {
        const d = manifest && manifest.barWidget && manifest.barWidget.defaults ? manifest.barWidget.defaults : {}
        const e = entryIn(config) || {}
        const pickv = (k, fb) => e[k] !== undefined && e[k] !== null ? e[k] : (d[k] !== undefined ? d[k] : fb)
        const show = String(pickv("show", "auto"))
        const right = String(pickv("rightClick", "panel"))
        return {
            show: ["auto", "coolant", "pump", "both", "cpu", "none"].indexOf(show) >= 0 ? show : "auto",
            coolantWarn: asNum(pickv("coolantWarn", 40), 40),
            showGpu: Format.asBool(pickv("showGpu", true), true),
            rightClick: right === "lights" ? "lights" : "panel",
            showDot: Format.asBool(pickv("showDot", true), true),
            previewIdleMinutes: Math.max(2, Math.min(30, Math.round(asNum(pickv("previewIdleMinutes", 10), 10))))
        }
    }

    // ---- sub-services -----------------------------------------------------
    EngineState {
        id: engineState
        pclBin: root.pclBin
        bundledBin: root.bundledBin
        link: daemonLink
        lianliQuiet: root.lianliQuiet || !root.hasLianli
        preview: root.previewLive ? root.preview : null
        editorOpen: root.editorOpen
        editorName: root.editorName
        onSnapshot: {
            const s = engineState.status
            editorSvc.onStatusSnapshot(s)
            desktopSvc.onStatusSnapshot(s)
            if (root.clipsWant && s && s.clips) {
                if ((s.clips.state === "off") === root.clipsWant.paused) root.clipsWant = null
            }
            if (s && s.daemon_unit !== root.lastDaemonUnit) {
                if (s.daemon_unit === "active" && root.lastDaemonUnit !== "") daemonLink.poke()
                root.lastDaemonUnit = s.daemon_unit || ""
            }
            const sig = s ? JSON.stringify((Array.isArray(s.rotation) ? s.rotation : []).map(r => [r.serial, r.index, r.clip, r.since]))
                            + "|" + (s.last_run ? String(s.last_run.unit) + "@" + String(s.last_run.ended) : "") : ""
            if (sig !== root.clipSig) {
                if (root.clipSig !== "") daemonLink.requestConfig()
                root.clipSig = sig
            }
            fileWatcher.ensureRunning()
        }
        onRunEnded: {
            daemonLink.requestConfig()
            themesSoon.restart()
        }
        onThemesRead: {
            if (!root.previewsCheck) return
            root.previewsCheck = false
            root.maybeBuildPreviews()
        }
    }

    DaemonLink {
        id: daemonLink
        socketPath: root.daemonSocket
        fast: root.panelOpenCount > 0
        daemonUnit: root.status && root.status.daemon_unit ? String(root.status.daemon_unit) : ""
        labels: root.status && root.status.labels && typeof root.status.labels === "object" ? root.status.labels : ({})
        pumpDevice: root.profile && root.profile.pump_device ? String(root.profile.pump_device)
            : sensors.sources && sensors.sources.coolant && sensors.sources.coolant.device_id ? String(sensors.sources.coolant.device_id) : ""
    }

    Sensors {
        id: sensors
        gpuWanted: root.panelOpenCount > 0 && root.settings.showGpu
        pclBin: root.pclBin
    }

    FileWatcher {
        id: fileWatcher
        started: root.started
        configDir: root.configDir
        cacheDir: root.cacheDir
        omarchyStateDir: root.omarchyStateDir
        editorOpen: root.editorOpen
        onStatusDirty: statusSoon.restart()
        onThemesDirty: late => { themesSoon.restart(); if (late) themesLate.restart() }
        onPreviewDirty: editorSvc.reloadPreviewFile()
        onPreviewMethodDirty: editorSvc.reloadPreviewMethod()
        onJobsDirty: mediaSvc.scheduleJobs()
        onIndexDirty: mediaSvc.scheduleIndex()
        onDesktopDirty: desktopSvc.scheduleRefresh()
        onSensorsDirty: sensorsSoon.restart()
    }

    EditorService {
        id: editorSvc
        status: root.status
        themeByName: root.themeByName
        profile: root.profile
        lights: root.lights
        panelOpenCount: root.panelOpenCount
        configDir: root.configDir
        cacheDir: root.cacheDir
        previewIdleMinutes: root.settings.previewIdleMinutes
        now: engineState.now
        engineState: engineState
        mediaService: mediaSvc
        runner: root
        onStatusDirty: statusSoon.restart()
        onThemesDirty: { root.previewsCheck = true; root.lastAutoPreviews = 0; themesSoon.restart() }
        onJobsDirty: mediaSvc.restartJobs()
    }

    MediaService {
        id: mediaSvc
        status: root.status
        editorService: editorSvc
        runner: root
    }

    DesktopService {
        id: desktopSvc
        status: root.status
        activeTheme: root.activeTheme
        panelOpenCount: root.panelOpenCount
        hasEngine: root.pclBin !== ""
        runner: root
        onStatusDirty: statusSoon.restart()
        onFlashMessage: (key, text) => engineState.showFlash(key, text)
    }

    OmarchyService {
        id: omarchySvc
        status: root.status
        activeTheme: root.activeTheme
        hasEngine: root.pclBin !== ""
        changing: engineState.opsInFlight
        runner: root
        onStatusDirty: statusSoon.restart()
        onThemesDirty: themesSoon.restart()
        onFlashMessage: (key, text, failed) => engineState.showFlash(key, text, failed)
    }

    onHasLianliChanged: {
        if (!started) return
        if (!hasLianli) daemonLink.stop()
        else if (!daemonLink.enabled) { daemonLink.enabled = true; daemonLink.start() }
    }

    function start() {
        if (started) return
        started = true
        daemonLink.enabled = true
        daemonLink.start()
        sensors.enabled = true
        if (pclBin) engineReady()
        else resolveProc.running = true
        fileWatcher.scheduleKick()
    }
    function engineReady() {
        engineState.refreshStatus()
        engineState.refreshThemes()
        sensors.start()
    }
    Process {
        id: resolveProc
        command: ["bash", "-c", "for p; do [ -x \"$p\" ] && { printf '%s' \"$p\"; exit; }; done; printf '%s' \"$1\"",
                  "lumenaire-engine", root.userBin, root.legacyBin, root.bundledBin]
        stdout: StdioCollector { id: resolveOut; waitForEnd: true }
        onExited: (code, st) => {
            root.pclBin = String(resolveOut.text || "").trim() || root.userBin
            if (root.pclBin === root.bundledBin) console.info("[lumenaire] using the bundled engine " + root.pclBin)
            if (root.started) root.engineReady()
        }
    }
    onManifestChanged: if (manifest) start()

    // ---- IPC: omarchy-shell lumenaire <method> ----------------------------
    IpcHandler {
        target: "lumenaire"
        function status(): string {
            return JSON.stringify({
                theme: root.activeTheme || null, lights: root.lights || null, screens: root.screens || null,
                engine: root.engine, busy_theme: root.busy ? (root.busy.theme || null) : null,
                daemon: root.daemonState, pump_rpm: root.pumpRpm, coolant_c: root.coolantC,
                coolant_age_s: root.coolantAgeS, cpu_c: root.cpuC, gpu_c: root.gpuC,
                schedule_period: root.schedule ? (root.schedule.period || null) : null,
                override: root.schedule && root.schedule.override !== undefined ? !!root.schedule.override : null,
                panel_open_count: root.panelOpenCount, gpu_polling: sensors.gpuShouldRun || sensors.gpuPollRun,
                engine_bin: root.pclBin, profile: root.profileState || null, sensors: sensors.mode
            })
        }
        function refresh(): void { root.refresh() }
        function pick(name: string): string {
            if (!name) return "error: no theme name"
            if (root.ready && root.themes.length && !root.themeByName[name]) return "error: no theme named " + name
            root.pick(name)
            return "queued"
        }
        function lights(state: string): string { return root.ipcPower("lights", state) }
        function screens(state: string): string { return root.ipcPower("screens", state) }
        function skip(): string {
            const why = root.skipRefusal()
            if (why) return root.busy !== null ? "busy" : "error: " + why
            return root.skipClip() ? "queued" : "busy"
        }
        function pause(): void { root.setClipsPaused(true) }
        function resume(): void { root.setClipsPaused(false) }
        function open(): void { if (root.shell) root.shell.summon(root.pluginId, "{}") }
        function close(): void { if (root.shell) root.shell.hide(root.pluginId) }
    }
    function ipcPower(kind, state) {
        const s = String(state || "").trim().toLowerCase()
        const cur = kind === "lights" ? lights : screens
        let on = null
        if (s === "on") on = true
        else if (s === "off") on = false
        else if (s === "toggle") {
            const op = engineState.ops[kind]
            const inFlight = !!op && (op.phase === "launching" || op.phase === "queued" || op.phase === "applying")
            on = inFlight ? !op.desired : cur !== "on"
        }
        else return "error: use on, off or toggle"
        if (!canChange(kind)) {
            if (engineState.daemonStopped) return "error: the Lian Li daemon isn't running"
            return "error: a change is running; try again when it finishes"
        }
        power(kind, on)
        return "queued"
    }

    Component.onDestruction: {
        started = false
        statusSoon.stop(); themesSoon.stop(); themesLate.stop(); sensorsSoon.stop(); clipsWantClear.stop()
        fileWatcher.stop()
        editorSvc.stop()
        mediaSvc.stop()
        desktopSvc.stop()
        engineState.stop()
        daemonLink.stop()
        sensors.stop()
    }
}
