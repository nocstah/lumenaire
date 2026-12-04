pragma ComponentBehavior: Bound
// Lumenaire — host CPU and GPU temperatures from `lumenaire sensors --json`
// (falling back to k10temp + nvidia-smi on v1.0 engines).
import QtQuick
import Quickshell
import Quickshell.Io

Scope {
    id: root

    property bool enabled: false
    property bool gpuWanted: false
    property int interval: 2000
    property string pclBin: ""

    property var cpuC: null
    property var gpuC: null
    property var gpuUtil: null
    property var gpuW: null
    property bool gpuFailed: false

    property string mode: "pending"      // pending | profile | legacy
    property var sources: null
    readonly property var cpuSource: mode === "profile" && sources && sources.cpu && sources.cpu.available !== false ? sources.cpu : null
    readonly property var gpuSource: mode === "profile" && sources && sources.gpu && sources.gpu.available !== false ? sources.gpu : null
    readonly property bool cpuAvailable: mode !== "profile" || (cpuSource !== null && !!cpuSource.input)
    readonly property bool gpuAvailable: mode !== "profile" || gpuKind !== ""
    readonly property string gpuKind: mode === "legacy" ? "nvidia-smi"
        : gpuSource && gpuSource.kind === "nvidia-smi" ? "nvidia-smi"
        : gpuSource && gpuSource.input ? "file"
        : ""

    property string hwmonDir: ""
    readonly property string cpuPath: mode === "legacy" ? (hwmonDir ? hwmonDir + "/temp1_input" : "")
        : cpuAvailable && cpuSource ? String(cpuSource.input) : ""
    readonly property real cpuScale: mode === "profile" && cpuSource && isFinite(Number(cpuSource.scale)) && Number(cpuSource.scale) > 0 ? Number(cpuSource.scale) : 0.001
    readonly property string gpuPath: gpuKind === "file" ? String(gpuSource.input) : ""
    readonly property real gpuScale: gpuSource && isFinite(Number(gpuSource.scale)) && Number(gpuSource.scale) > 0 ? Number(gpuSource.scale) : 0.001
    readonly property var gpuCmd: {
        if (gpuKind !== "nvidia-smi") return []
        if (mode === "profile" && Array.isArray(gpuSource.cmd) && gpuSource.cmd.length > 0) return gpuSource.cmd.map(String)
        const base = ["nvidia-smi"]
        if (mode === "profile" && isFinite(Number(gpuSource.index))) base.push("-i", String(Number(gpuSource.index)))
        return base.concat(["--query-gpu=temperature.gpu,utilization.gpu,power.draw", "--format=csv,noheader,nounits", "-lms", "2000"])
    }

    property double cpuReadAt: 0
    property int gpuQuickFails: 0
    property double gpuStartedAt: 0
    property double sourcesAskedAt: 0
    property bool sourcesAgain: false

    function start() {
        if (!enabled) return
        if (mode === "pending") refreshSources()
        else if (mode === "legacy" && !hwmonDir && !findProc.running) findProc.running = true
    }
    function stop() {
        enabled = false
        sourcesKill.stop()
        gpuRestart.stop()
        if (sourcesProc.running) sourcesProc.signal(15)
        if (findProc.running) findProc.signal(15)
        if (catProc.running) catProc.signal(15)
        if (gpuProc.running) gpuProc.running = false
    }
    function refreshSources() {
        if (!enabled) return
        if (!pclBin) { useLegacy(); return }
        if (sourcesProc.running) { sourcesAgain = true; return }
        sourcesAskedAt = Date.now()
        sourcesProc.running = true
        sourcesKill.restart()
    }
    function acceptSources(code, out) {
        let s = null
        if (code === 0) { try { s = JSON.parse(String(out || "")) } catch (e) { s = null } }
        if (!s || typeof s !== "object" || Array.isArray(s) || Number(s.v) !== 1) {
            if (mode !== "legacy") console.info("[lumenaire] the engine has no sensors --json (exit " + code + "); using k10temp and nvidia-smi")
            useLegacy()
            return
        }
        const before = JSON.stringify(sources)
        mode = "profile"
        if (JSON.stringify(s) !== before) {
            sources = s
            cpuReadAt = 0
            cpuC = null
            gpuC = null; gpuUtil = null; gpuW = null
            gpuFailed = false
        }
        tick()
    }
    function useLegacy() {
        mode = "legacy"
        sources = null
        if (!hwmonDir && !findProc.running) findProc.running = true
    }

    function takeCpu(text) {
        const t = String(text || "").trim()
        const n = Number(t)
        if (t === "" || !isFinite(n)) return false
        cpuC = Math.round(n * cpuScale * 10) / 10
        cpuReadAt = Date.now()
        return true
    }
    function takeGpuFile(text) {
        const t = String(text || "").trim()
        const n = Number(t)
        if (t === "" || !isFinite(n)) { gpuC = null; return }
        gpuC = Math.round(n * gpuScale * 10) / 10
    }
    function tick() {
        if (!enabled) return
        if (gpuPollRun) gpuFile.reload()
        if (!cpuPath) return
        if (cpuReadAt > 0 && Date.now() - cpuReadAt > 30000) {
            if (!catProc.running) catProc.running = true
        } else {
            cpuFile.reload()
        }
    }
    function sourceLost() {
        if (mode === "profile" && Date.now() - sourcesAskedAt > 60000) refreshSources()
    }

    Process {
        id: sourcesProc
        command: ["bash", "-c", "exec \"$0\" sensors --json", root.pclBin]
        stdout: StdioCollector { id: sourcesOut; waitForEnd: true }
        stderr: StdioCollector { waitForEnd: true }
        onExited: (code, st) => {
            sourcesKill.stop()
            root.acceptSources(code, sourcesOut.text)
            if (root.sourcesAgain) { root.sourcesAgain = false; Qt.callLater(root.refreshSources) }
        }
    }
    Timer { id: sourcesKill; interval: 5000; onTriggered: if (sourcesProc.running) sourcesProc.signal(9) }

    Process {
        id: findProc
        command: ["bash", "-c", "grep -lx k10temp /sys/class/hwmon/hwmon*/name 2>/dev/null | head -n1"]
        stdout: StdioCollector {
            waitForEnd: true
            onStreamFinished: {
                const f = String(text || "").trim()
                if (f) {
                    root.hwmonDir = f.replace(/\/name$/, "")
                    root.tick()
                } else {
                    console.warn("[lumenaire] no k10temp hwmon; CPU temperature unavailable")
                }
            }
        }
    }
    FileView {
        id: cpuFile
        path: root.cpuPath
        printErrors: false
        onLoaded: if (!root.takeCpu(text()) && root.cpuPath !== "" && !catProc.running) catProc.running = true
        onLoadFailed: if (root.cpuPath !== "" && !catProc.running) catProc.running = true
    }
    Process {
        id: catProc
        command: ["cat", root.cpuPath]
        stdout: StdioCollector {
            waitForEnd: true
            onStreamFinished: if (!root.takeCpu(text)) { root.cpuC = null; root.sourceLost() }
        }
    }
    Timer {
        interval: root.interval
        repeat: true
        running: root.enabled && (root.cpuPath !== "" || root.gpuPollRun)
        onTriggered: root.tick()
    }

    // ---- GPU --------------------------------------------------------------
    readonly property bool gpuShouldRun: enabled && gpuWanted && !gpuFailed && gpuKind === "nvidia-smi"
    readonly property bool gpuPollRun: enabled && gpuWanted && gpuKind === "file"
    onGpuWantedChanged: if (gpuWanted) gpuFailed = false
    onGpuShouldRunChanged: {
        if (gpuShouldRun) {
            gpuQuickFails = 0
            gpuRestart.stop()
            gpuStartedAt = Date.now()
            gpuProc.running = true
        } else {
            gpuRestart.stop()
            if (gpuProc.running) gpuProc.running = false
            if (!gpuPollRun) { gpuC = null; gpuUtil = null; gpuW = null }
        }
    }
    onGpuPollRunChanged: {
        if (gpuPollRun) { gpuUtil = null; gpuW = null; gpuFile.reload() }
        else if (!gpuShouldRun) { gpuC = null; gpuUtil = null; gpuW = null }
    }
    property bool gpuSwitching: false
    onGpuCmdChanged: if (gpuProc.running) { gpuSwitching = true; gpuProc.running = false }
    function num(s) { const n = Number(String(s).trim()); return String(s).trim() !== "" && isFinite(n) ? n : null }
    Process {
        id: gpuProc
        command: ["setpriv", "--pdeathsig", "TERM"].concat(root.gpuCmd)
        stdout: SplitParser {
            onRead: data => {
                const f = String(data).split(",")
                if (f.length < 3) return
                root.gpuC = root.num(f[0]); root.gpuUtil = root.num(f[1]); root.gpuW = root.num(f[2])
            }
        }
        onExited: (code, status) => {
            root.gpuC = null; root.gpuUtil = null; root.gpuW = null
            if (root.gpuSwitching) {
                root.gpuSwitching = false
                if (root.gpuShouldRun) { root.gpuStartedAt = Date.now(); gpuProc.running = true }
                return
            }
            if (!root.gpuShouldRun) return
            if (Date.now() - root.gpuStartedAt < 20000) root.gpuQuickFails += 1
            else root.gpuQuickFails = 0
            if (root.gpuQuickFails >= 3) {
                console.warn("[lumenaire] nvidia-smi keeps exiting (" + code + "); GPU readings off until the panel reopens")
                root.gpuFailed = true
                return
            }
            gpuRestart.restart()
        }
    }
    Timer {
        id: gpuRestart
        interval: 5000
        onTriggered: if (root.gpuShouldRun && !gpuProc.running) { root.gpuStartedAt = Date.now(); gpuProc.running = true }
    }
    FileView {
        id: gpuFile
        path: root.gpuPath
        printErrors: false
        onLoaded: if (root.gpuPollRun) root.takeGpuFile(text())
        onLoadFailed: if (root.gpuPollRun) { root.gpuC = null; root.sourceLost() }
    }

    Component.onDestruction: stop()
}
