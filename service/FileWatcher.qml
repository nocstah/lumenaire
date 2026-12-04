pragma ComponentBehavior: Bound
// Lumenaire — inotifywait directory watcher for engine state, themes, previews,
// media jobs and desktop cache changes. Backs off exponentially when watched
// directories do not exist yet rather than spinning in a tight restart loop.
import QtQuick
import Quickshell
import Quickshell.Io

Scope {
    id: root

    property bool started: false
    property string configDir: ""
    property string cacheDir: ""
    property string omarchyStateDir: ""
    property bool editorOpen: false

    property bool missing: false
    property int backoffStep: 0
    property double launchedAt: 0
    property bool rewatching: false

    signal statusDirty()
    signal themesDirty(bool late)
    signal previewDirty()
    signal previewMethodDirty()
    signal jobsDirty()
    signal indexDirty()
    signal desktopDirty()
    signal sensorsDirty()

    readonly property var statusNames: ["scheme", "day-scheme", "lights", "screens", "clips", "schedule.json",
        "omarchy-map.json", "busy.json", "last-run.json", "clips.json", "ui-requested", "schedule-boundary",
        "omarchy-requested", "theme.name"]
    readonly property var themeLinkedNames: ["scheme", "day-scheme", "schedule.json", "omarchy-map.json"]

    function ensureRunning() {
        if (!started || missing || watcher.running || restartTimer.running) return
        launchedAt = Date.now()
        watcher.running = true
    }
    function restart() {
        backoffStep = 0
        if (watcher.running) { rewatching = true; watcher.signal(15) }
        else ensureRunning()
    }
    function stop() {
        restartTimer.stop()
        kickTimer.stop()
        if (watcher.running) watcher.signal(15)
    }
    function scheduleKick() {
        if (started && !missing) kickTimer.restart()
    }

    function onWatch(line) {
        backoffStep = 0
        const path = String(line || "").trim()
        const cut = path.lastIndexOf("/")
        if (cut < 0) return
        const dir = path.slice(0, cut).replace(/\/+$/, "")
        const base = path.slice(cut + 1)
        if (!base || /\.tmp$/.test(base) || base.indexOf(".tmp.") >= 0) return
        if (base === "lock" || /\.lock$/.test(base) || base === "feeds") return
        if (dir === cacheDir + "/pending") { statusDirty(); return }
        if (dir === cacheDir && base === "preview.json") { previewDirty(); statusDirty(); return }
        if (dir === cacheDir && base === "media") { restart(); return }
        if (dir === cacheDir + "/media" && base === "jobs") { restart(); return }
        if (dir === cacheDir + "/media/jobs") {
            if (/\.json$/.test(base)) {
                if (editorOpen) jobsDirty()
                statusDirty()
            }
            return
        }
        if (dir === cacheDir + "/media" && base === "index.stamp") {
            if (editorOpen) indexDirty()
            return
        }
        if (dir === cacheDir && base === "desktop") { restart(); return }
        if (dir === cacheDir + "/desktop") {
            if (base === "state.json") { statusDirty(); desktopDirty() }
            return
        }
        if (dir === configDir && base === "preview-method") { previewMethodDirty(); return }
        if (dir === cacheDir + "/previews") {
            if (/\.webp$/.test(base)) { themesDirty(false); statusDirty() }
            return
        }
        if (dir === configDir + "/themes") { themesDirty(true); return }
        if (dir === configDir && base === "profile.json") {
            statusDirty(); themesDirty(false); sensorsDirty()
            return
        }
        if (statusNames.indexOf(base) >= 0) {
            statusDirty()
            if (themeLinkedNames.indexOf(base) >= 0) themesDirty(false)
        }
    }

    Process {
        id: watcher
        command: ["bash", "-c",
            "command -v inotifywait >/dev/null || exit 127\n"
            + "dirs=(); for d in \"$@\"; do [ -d \"$d\" ] && dirs+=(\"$d\"); done\n"
            + "[ ${#dirs[@]} -gt 0 ] || exit 1\n"
            + "exec setpriv --pdeathsig TERM inotifywait -m -q -e close_write,moved_to,create,delete --format '%w%f' \"${dirs[@]}\"",
            "lumenaire-watch",
            root.configDir, root.configDir + "/themes",
            root.cacheDir, root.cacheDir + "/pending", root.cacheDir + "/previews",
            root.omarchyStateDir,
            root.cacheDir + "/media", root.cacheDir + "/media/jobs",
            root.cacheDir + "/desktop"]
        stdout: SplitParser { onRead: data => root.onWatch(data) }
        onExited: (code, st) => {
            if (!root.started) return
            if (code === 127) {
                console.warn("[lumenaire] inotifywait missing; polling the engine status every 5 s")
                root.missing = true
                return
            }
            if (root.rewatching) {
                root.rewatching = false
                restartTimer.interval = 250
                restartTimer.restart()
                return
            }
            if (Date.now() - root.launchedAt > 10000) root.backoffStep = 0
            const steps = [2000, 5000, 15000, 30000]
            restartTimer.interval = steps[Math.min(root.backoffStep, steps.length - 1)]
            root.backoffStep += 1
            restartTimer.restart()
        }
    }
    Timer { id: restartTimer; interval: 2000; onTriggered: root.ensureRunning() }
    Timer { id: kickTimer; interval: 3000; onTriggered: root.ensureRunning() }

    Component.onDestruction: stop()
}
