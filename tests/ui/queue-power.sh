#!/bin/bash
# Lights and screens switches queue behind a running change instead of
# being refused (turning both off in a row). EngineState alone, offscreen.
set -uo pipefail
here=$(cd "$(dirname "$0")" && pwd); repo=$(cd "$here/../.." && pwd)
command -v quickshell >/dev/null || { echo "queue-power: quickshell not found; skipped"; exit 0; }
w=$(mktemp -d); trap 'rm -rf "$w"' EXIT
mkdir -p "$w/root/Lights" "$w/run" "$w/home"
chmod 700 "$w/run"
for n in Ui Commons; do ln -s "/usr/share/omarchy/shell/$n" "$w/root/$n"; done
cp -r "$repo/js" "$repo/service" "$w/root/Lights/"
cat >"$w/root/shell.qml" <<'QML'
import QtQuick
import Quickshell
import "Lights/service" as Service
ShellRoot {
    Service.EngineState { id: e }
    function log(m) { console.log("QP " + m) }
    Component.onCompleted: {
        e.status = { busy: { op: "pick", theme: "sakura", since: 0 }, pending: [], daemon_unit: "active" }
        log("busy lights=" + e.canChange("lights") + " screens=" + e.canChange("screens")
            + " clips=" + e.canChange("clips") + " schedule=" + e.canChange("schedule") + " theme=" + e.canChange("theme"))
        e.status = { busy: null, pending: [], daemon_unit: "active" }
        log("idle lights=" + e.canChange("lights") + " schedule=" + e.canChange("schedule"))
        // The PC slept while a theme went on: the clock has moved, and the status is from before.
        const t = Date.now() / 1000, op = { desired: "sakura", phase: "queued", unit: "pc-lights-ui-pick-1", requestedAt: t - 60, error: null, goneSince: t - 59, doneAt: 0 }
        e.ops = { theme: op }; e.statusFrom = t - 60; e.tick()
        log("slept phase=" + e.ops.theme.phase)
        e.statusFrom = t; e.status = { busy: null, pending: [], daemon_unit: "active", theme: "sakura" }; e.tick()
        log("looked phase=" + e.ops.theme.phase)
        e.ops = { theme: op }; e.status = { busy: null, pending: [], daemon_unit: "active", theme: "abyss" }; e.tick()
        log("lost phase=" + e.ops.theme.phase)
        Qt.quit()
    }
}
QML
env -u WAYLAND_DISPLAY -u DISPLAY -u HYPRLAND_INSTANCE_SIGNATURE \
  HOME="$w/home" XDG_RUNTIME_DIR="$w/run" XDG_CONFIG_HOME="$w/home/.config" XDG_CACHE_HOME="$w/home/.cache" \
  QT_QPA_PLATFORM=offscreen QT_QPA_PLATFORMTHEME= QT_QUICK_BACKEND=software LIBGL_ALWAYS_SOFTWARE=1 \
  timeout 60 quickshell -p "$w/root" --no-color >"$w/out.log" 2>&1 || true
fails=0
ck() { if grep -q "QP $1" "$w/out.log"; then echo "ok   $2"; else echo "FAIL $2"; fails=$((fails + 1)); fi; }
ck "busy lights=true screens=true clips=false schedule=false theme=true" "a running change: lights and screens queue, clips and schedule wait"
ck "idle lights=true schedule=true" "idle: everything can change"
ck "slept phase=queued" "after the PC slept, an old look at the engine fails nothing"
ck "looked phase=done" "a new one that shows the theme on is a result"
ck "lost phase=failed" "and one that doesn't says so"
if (( fails )); then grep -v 'Socket error\|IPC server' "$w/out.log" | tail -20; fi
echo "queue-power: $((5 - fails)) of 5 passed"
(( fails == 0 ))
