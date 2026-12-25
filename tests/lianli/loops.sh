#!/usr/bin/env bash
# shellcheck source-path=SCRIPTDIR
# loops.sh — moving light on a made-up case (docs/BACKENDS.md "Moving light"):
# what an apply writes and sends, that the fake daemon (held to the real one's
# rules, tests/preview/daemon-rules.py) would take all of it, and that loops
# stop, stay and come back with the lights, a heat alert, a daemon restart, a
# device that reconnects, "undo" and the night schedule.
#
#   tests/lianli/loops.sh [engine]     PCL_TEST_TUZ=<program>: the real packed sizes
#
# Nothing reaches the lights, a unit or the real daemon (case.sh, stubs.sh).
# KEEP_FIXTURE=1 keeps the fixture and prints where it is.
# shellcheck disable=SC2016,SC2015 # jq, not shell; ok never fails
set -uo pipefail
here=$(cd "$(dirname "$0")" && pwd)
engine=$(readlink -f "${1:-$here/../../bin/lumenaire}")
T=$(mktemp -d)
trap 'if [[ -n ${KEEP_FIXTURE:-} ]]; then echo "fixture: $T"; else rm -rf "$T"; fi' EXIT
passed=0 failed=0
ok() { passed=$((passed + 1)); printf 'ok   %s\n' "$1"; }
bad() { failed=$((failed + 1)); printf 'FAIL %s\n' "$1"; [[ -z ${2:-} ]] || printf '     %s\n' "${2:0:900}"; }
is() { if jq -e "$2" >/dev/null 2>&1 <<<"$3"; then ok "$1"; else bad "$1" "$(jq -c . <<<"$3" 2>&1 | head -c 800)"; fi; }
# shellcheck source=case.sh
source "$here/case.sh"
# shellcheck disable=SC2034 # case.sh reads it
make_case "$T/case"
run() { eng "$@" >"$T/out" 2>"$T/err" || { bad "\"$*\" failed" "$(tail -n3 "$T/err")"; return 1; }; }
tick() { run schedule tick; }
devices() { jq -c '[.rgb.devices[] | {key: .device_id, value: .}] | from_entries' "$LIVE"; }
FAN=wireless:02:00:00:00:01 CABLE=wireless:02:00:00:00:02 PUMP=hid:0416:8051:8-7.2.3 RING=hid:0416:8050:8-10.2.3

# ---- a look without any -------------------------------------------------------------
clean; run pick plain
is "a plain theme: its config, and nothing after it" '[.[].m] == ["SetConfig"]' "$(sent)"
! grep -qs effects.py "$H/python.log" && [[ ! -e $H/settles.log && ! -e $K/loops ]] && ok "... nothing drawn, no wait, no record" || bad "a plain theme started something"
clean; tick
[[ ! -s $H/systemctl.log && ! -e $H/journalctl.log && ! -e $H/reads.log ]] && ok "... and the tick asks nobody anything" ||
  bad "the tick without loops ran something" "$(cat "$H/systemctl.log" "$H/reads.log" 2>/dev/null)"
is "... lights_scene is null" 'has("lights_scene") and .lights_scene == null and .v_minor >= 6' "$(eng status --json)"

# ---- one effect everywhere ------------------------------------------------------------
clean; run pick sea
is "a scene: the config first, then a loop to each of the 7 lights" '[.[].m] == ["SetConfig"] + [range(7) | "SetRgbFrames"] and ([.[1:][].device_id] | unique | length) == 7' "$(sent)"
[[ ! -e $H/refused-rgb.jsonl ]] && ok "... the daemon takes every one" || bad "a loop was refused" "$(jq -c .error "$H/refused-rgb.jsonl")"
[[ $(cat "$H/settles.log" 2>/dev/null) == 1 ]] && ok "... after the config is worked off, not straight behind it" || bad "no wait between the config and the loops" "$(cat "$H/settles.log" 2>&1)"
is "... all as long as each other, so they stay in step" '[.[1:][] | .frames * .interval_ms] | unique | length == 1' "$(sent)"
is "... the saved picture is each loop's first frame, without regions" '
  .d as $d | [.s[] | select(.m == "SetRgbFrames")] | all(.[]; . as $l | $d[$l.device_id]
    | (.regions // [] | length) == 0 and ([.zones[].effect | select(.mode == "Direct") | .colors[]] == $l.first))' \
  "$(jq -nc --argjson d "$(devices)" --argjson s "$(sent)" '{d: $d, s: $s}')"
[[ -z $(python3 -I "$here/../preview/daemon-rules.py" --config "$H/daemon/GetRgbCapabilities.json" "$LIVE") ]] &&
  ok "... and the daemon would draw that config as it stands" || bad "the saved config is wrong" "$(python3 -I "$here/../preview/daemon-rules.py" --config "$H/daemon/GetRgbCapabilities.json" "$LIVE")"
is "... status --json says what plays" '.lights_scene == {effect: "aurora", theme: "sea", playing: 7, failed: []}' "$(eng status --json)"
[[ $(eng status 2>/dev/null | grep '^moving light') == "moving light: aurora on 7 devices" ]] && ok "... and status in words" || bad "status: $(eng status 2>/dev/null | grep moving)"
is "... the record is the daemon's that runs, and owes nothing" '.daemon_start == 5000 and .retry_at == null and .tries == 0' "$(record)"
clean; later 60; tick
[[ $(loops_sent) == 0 ]] && ok "the next tick sends nothing" || bad "the tick sent $(loops_sent) loops"
is "render tells of the loops" 'length == 7 and all(.[]; test("aurora"))' "$(eng render sea 2>/dev/null | grep '^# light loop' | jq -Rnc '[inputs]')"
[[ $(eng render sea 2>/dev/null | grep -c '"Direct"') -gt 0 && -z $(eng render sea 2>/dev/null | awk 'length > 400') ]] &&
  ok "... and doesn't list every LED" || bad "render lists the LEDs"

# ---- different lights together -----------------------------------------------------------
clean; run pick mixed
[[ ! -e $H/refused-rgb.jsonl && -z $(python3 -I "$here/../preview/daemon-rules.py" --config "$H/daemon/GetRgbCapabilities.json" "$LIVE") ]] &&
  ok "gradient, loops, built-in effects and strands: all as the daemon wants them" ||
  bad "mixed: refused" "$(cat "$H/refused-rgb.jsonl" 2>/dev/null; python3 -I "$here/../preview/daemon-rules.py" --config "$H/daemon/GetRgbCapabilities.json" "$LIVE")"
is "... only the moving ones get a loop" "[.[] | select(.m == \"SetRgbFrames\") | .device_id] | sort == ([\"$FAN:02\", \"$CABLE:02\", \"$RING\"] | sort)" "$(sent)"
is "... a gradient is saved LED by LED, on every fan the same" ".[\"$FAN:01\"] | (.regions // []) == [] and ([.zones[].effect | .mode, (.colors | length)] == [\"Direct\", 26, \"Direct\", 26, \"Direct\", 26]) and ([.zones[].effect.colors] | unique | length) == 1" "$(devices)"
is "... an unpainted bar keeps its colour beside a moving one" ".[\"$FAN:02\"].zones | all(.[]; .effect.colors | length == 26 and (.[13:] | unique | length) == 1)" "$(devices)"
is "... two built-in effects on one fan: a region per bar, colours fitted" ".[\"$FAN:03\"].regions
  | [.[].effect | [.scope, .mode, .direction, (.colors | length)]] == [[\"Top\", \"Wave\", \"CounterClockwise\", 1], [\"Bottom\", \"Meteor\", \"Clockwise\", 2]]" "$(devices)"
is "... six strands, all written, the last one repeated" ".[\"$CABLE:01\"].regions | [.[].effect | [.scope, .mode]]
  == [[\"Segment1\", \"Wave\"], [\"Segment2\", \"Static\"], [\"Segment3\", \"Static\"], [\"Segment4\", \"Static\"], [\"Segment5\", \"Static\"], [\"Segment6\", \"Static\"]]" "$(devices)"
is "... a ring's one colour repeated to the two its effect takes" ".[\"$PUMP\"].zones[0].effect | .mode == \"Runway\" and .colors[0] == .colors[1] and (.colors | length) == 2" "$(devices)"
is "... no one name for it, but it moves" '.lights_scene | .effect == null and .playing == 3 and .failed == []' "$(eng status --json)"
clean; run pick waves
is "a cable set to an effect only strands have is saved as it always was" ".[\"$CABLE:01\"] | (.regions // []) == [] and .zones[0].effect.mode == \"Wave\"" "$(devices)"
[[ ! -d $K/loops ]] && ok "... and the loops' record is gone with them" || bad "a record is left for a still look"
is "... lights_scene is null again" '.lights_scene == null' "$(eng status --json)"

# ---- the same saved picture, no loop any more --------------------------------------------
# The daemon sees no change in such a device and would let its loop play on.
theme blend '{palette: {primary: "ff4a9a"}, roles: {fans: {gradient: ["ff4a9a", "ff8a00"]}}}'
run pick blend
mkdir -p "$K/loops"; jq -nc --arg d "$FAN:01" --arg r "$RING" '{v: 1, daemon_start: 5000, loops: [{device_id: $d, file: "loop-0.json"}, {device_id: $r, file: "loop-1.json"}]}' >"$K/loops/state.json"
clean; run pick blend
is "a loop that ends on the picture it began with is stopped by hand" "[.[1:][] | [.m, .device_id, (.zone // 0)]] == [[\"SetRgbDirect\", \"$FAN:01\", 0], [\"SetRgbDirect\", \"$FAN:01\", 1], [\"SetRgbDirect\", \"$FAN:01\", 2], [\"SetRgbEffect\", \"$RING\", 0]]" "$(sent)"
[[ ! -e $H/refused-rgb.jsonl ]] && ok "... with requests the daemon takes" || bad "refused" "$(cat "$H/refused-rgb.jsonl")"

# ---- a loop too big for the device ----------------------------------------------------------
echo 300 >"$H/loop-room"
clean; run pick sea
n=$(jq -s '[.[] | select(.error | test("exceeds"))] | length' "$H/refused-rgb.jsonl" 2>/dev/null)
is "a loop without room is drawn coarser until it fits ($n refusals)" ".playing == 7 and $n > 0" "$(record)"
jq -e -s --slurpfile s <(jq -s '[.[] | select(.method == "SetRgbFrames") | .params]' "$H/requests.jsonl") '
  (.[0] | length) == 240 and ([$s[0][] | select(.device_id | endswith("02:02"))] | last | .leds == 174)' <(jq .params.frames "$K/loops/loop-4.json") >/dev/null 2>&1 &&
  ok "... still smooth, and still the whole cable" || bad "the smaller loop is not what was expected"
echo 1 >"$H/loop-room"
clean; run pick sea
is "one that never fits: the apply goes through, and the part is named" '.playing == 2 and (.failed | length) == 5 and all(.failed[]; .role != null and (.reason | test("too little room"))) and .retry_at == null' "$(record)"
is "... status --json too, without the loops it could send" '.lights_scene | .playing == 2 and (.failed | map(.role) | index("strimer.gpu")) != null' "$(eng status --json)"
grep -q '^moving light: aurora on 2 devices; fans.*, strimer.gpu hold still: the device has too little room for it$' <<<"$(eng status 2>/dev/null)" && ok "... and status in words" || bad "status: $(eng status 2>/dev/null | grep moving)"
rm -f "$H/loop-room"; clean; later 60; tick
[[ $(loops_sent) == 0 ]] && ok "... and it isn't tried again every minute" || bad "sent again: $(loops_sent)"

# ---- heat alert ------------------------------------------------------------------------------
: >"$H/heat-alert"; clean; run pick sea
is "a theme put on during a heat alert: one try, then the rest wait too" ".playing == 0 and (.failed | length) == 7 and .failed[0].reason == \"a heat alert has the lights\" and $(loops_sent) == 1" "$(record)"
clean; later 60; tick
[[ $(loops_sent) == 1 ]] && ok "... asked again a minute later, once" || bad "asked $(loops_sent) times"
rm -f "$H/heat-alert"; clean; later 60; tick
is "... and sent as soon as it is over" ".playing == 7 and .failed == [] and $(loops_sent) == 7" "$(record)"
event() { echo "$(<"$H/now") $1" >>"$H/journal"; }
event "Thermal alert active: CPU 91.0°C (threshold 90°C)"; later 60; clean; tick
[[ $(loops_sent) == 0 ]] && ok "an alert that begins: nothing is sent" || bad "a loop was sent into an alert"
is "... and status says that the light stands still" '.lights_scene | .playing == 0 and (.failed | length) == 7 and all(.failed[]; .reason == "a heat alert has the lights")' "$(eng status --json)"
later 57; event "Thermal alert cleared — restoring RGB"; later 3; clean; tick
[[ $(loops_sent) == 0 ]] && ok "an alert that has only just ended: not before the daemon has drawn the saved look" || bad "sent too early"
later 60; clean; tick
[[ $(loops_sent) == 7 ]] && ok "... then every loop again" || bad "sent $(loops_sent) after the alert"
is "... and status says so" '.lights_scene.playing == 7 and .lights_scene.failed == []' "$(eng status --json)"
later 60; clean; tick
[[ $(loops_sent) == 0 ]] && ok "... once" || bad "sent again: $(loops_sent)"

# ---- what else makes the daemon draw the saved picture -----------------------------------------
while IFS= read -r line; do
  event "$line"; later 60; clean; tick
  [[ $(loops_sent) == 7 ]] && ok "sent again after \"${line:0:44}...\"" || bad "\"$line\": sent $(loops_sent)"
done <<'LINES'
Wireless device count changed (4 -> 5), rebuilding RGB controller
Wired device set changed (3 devices): re-initializing
Wireless links active for 5 devices
Device state re-applied after resume
LINES
event "LCD[serial:x] frame dropped"; later 60; clean; tick
[[ $(loops_sent) == 0 ]] && ok "any other line: nothing" || bad "sent for a line that means nothing"

# ---- the daemon starts again ----------------------------------------------------------------------
echo "9000 $(<"$H/now")" >"$H/daemon-unit"; later 20; clean; tick
[[ $(loops_sent) == 0 ]] && ok "a daemon just started: not before it has found the wireless devices" || bad "sent to a new daemon at once"
is "... status says that the light stands still until then" '.lights_scene | .playing == 0 and (.failed | length) == 7 and all(.failed[]; .reason == "it moves again within a minute or two")' "$(eng status --json)"
later 40; clean; tick
is "... a minute later, all of them" ".daemon_start == 9000 and .playing == 7 and $(loops_sent) == 7" "$(record)"
echo "9500 $(<"$H/now")" >"$H/daemon-unit"; later 60; clean; run apply-openrgb
[[ $(loops_sent) == 7 ]] && ok "apply-openrgb (login) brings them back too" || bad "login: sent $(loops_sent)"
: >"$H/daemon-down"; echo "9900 $(<"$H/now")" >"$H/daemon-unit"; later 60; clean; tick
[[ $(loops_sent) == 0 ]] && ok "no daemon: nothing, and no error" || bad "sent to a daemon that isn't there"
rm -f "$H/daemon-down"; : >"$H/no-daemon"; clean; tick
is "a daemon that doesn't answer: kept for later" '.playing == 0 and .retry_at != null and (.failed[0].reason | test("did not answer"))' "$(record)"
rm -f "$H/no-daemon"; for _ in 1 2; do later 60; tick; done
is "... and then all of them" '.playing == 7 and .failed == []' "$(record)"
# An apply that has to restart the daemon.
: >"$H/no-writes"; clean; run pick sea
is "an apply over a daemon restart sends them once it is up" ".playing == 7 and .daemon_start != 9900 and $(loops_sent) == 7" "$(record)"
grep -q . "$H/blocked.log" && ! grep -qv 'pkill -x lianli-gui' "$H/blocked.log" && ok "... and reaches nothing it shouldn't" || bad "blocked.log" "$(cat "$H/blocked.log" 2>&1)"

# ---- someone gives a light another colour in the Lian Li app -----------------------------------------
jq --arg d "$PUMP" '(.rgb.devices[] | select(.device_id == $d) | .zones[0].effect) |= (.mode = "Static" | .colors = [[1, 2, 3]])' "$LIVE" >"$T/cfg" && cp "$T/cfg" "$LIVE"
event "Device state re-applied after resume"; later 60; clean; tick
is "a light changed in the Lian Li app since: left alone, and said" ".playing == 6 and .failed == [{role: \"pump.ring\", reason: \"its lighting was changed elsewhere\"}] and $(loops_sent) == 6" "$(record)"
later 60; run pick sea
sleep 1.1 # the config is judged by its age
jq --arg d "$FAN:01" '(.rgb.devices[] | select(.device_id == $d) | .zones[0].effect) |= (.mode = "Static" | .colors = [[255, 0, 0]])' "$LIVE" >"$T/cfg" && cp "$T/cfg" "$LIVE"
clean; later 60; tick
is "... status says so by the next minute, without anything being sent" ".playing == 6 and .failed == [{role: \"fans.side\", reason: \"its lighting was changed elsewhere\"}] and $(loops_sent) == 0" "$(record)"
run pick sea

# ---- off, on, a name set without an apply, undo, the schedule ------------------------------------------
clean; run off lights
is "off: Off, no loop, no record" "[.[].m] == [\"SetConfig\"] and $([[ -d $K/loops ]] && echo false || echo true)" "$(sent)"
event "Thermal alert cleared — restoring RGB"; later 60; clean; tick
[[ $(loops_sent) == 0 && ! -s $H/systemctl.log ]] && ok "... and nothing brings them back in the dark" || bad "off: sent $(loops_sent)"
is "... lights_scene null" '.lights_scene == null' "$(eng status --json)"
clean; run on lights
[[ $(loops_sent) == 7 ]] && ok "on: every loop again" || bad "on: sent $(loops_sent)"
run scheme plain
event "Device state re-applied after resume"; later 60; clean; tick
[[ $(loops_sent) == 7 ]] && ok "\"scheme\" changes no light: what is on the case still comes back" || bad "scheme: sent $(loops_sent)"
run scheme sea
run pick plain; [[ ! -d $K/loops ]] && ok "to a plain theme: the record goes" || bad "a record is left"
clean; run undo
[[ $(loops_sent) == 7 && $(<"$C/scheme") == sea ]] && ok "undo: back to the moving look, moving" || bad "undo: sent $(loops_sent)"
run undo
h() { date -d "@$(( $(<"$H/now") + $1 ))" +%H:%M; }
jq -nc --arg a "$(h -3600)" --arg b "$(h 3600)" '{enabled: true, night_theme: "sea", night_start: $a, night_end: $b}' >"$C/schedule.json"
clean; tick
if [[ $(<"$C/scheme") == sea ]]; then [[ $(loops_sent) == 7 ]] && ok "the night theme of the schedule moves too" || bad "schedule: sent $(loops_sent)"
else ok "skip the schedule: this machine's clock crosses midnight here"; fi
rm -f "$C/schedule.json"; run pick sea

# ---- what can go wrong while drawing -------------------------------------------------------------------
: >"$H/no-python"; clean; run pick sea
is "no loops could be drawn: the look goes on in plain colours, and says so" "$(jq '[.[].m] == ["SetConfig"]' <<<"$(sent)") and .playing == 0 and (.failed | length) == 7 and .failed[0].reason == \"it could not be drawn\"" "$(record)"
is "... a colour for every light" 'all(.[]; (.regions // [] | length) > 0 or (.zones | length) > 0) and ([.[].zones[].effect.mode] | index("Direct")) == null' "$(devices)"
rm -f "$H/no-python"
cp "$H/daemon/GetRgbCapabilities.json" "$T/caps.json"
jq --arg d "$PUMP" '(.data[] | select(.device_id == $d)).software_modes = []' "$T/caps.json" >"$H/daemon/GetRgbCapabilities.json"
clean; run pick sea
is "a device that can't play moving light keeps a plain colour, and is named" '.playing == 6 and .failed == [{role: "pump.ring", reason: "this device can'"'"'t play moving light"}] and .retry_at == null' "$(record)"
[[ ! -e $H/refused-rgb.jsonl ]] && ok "... and is not asked" || bad "asked anyway"
jq --arg d "$PUMP" '(.data[] | select(.device_id == $d) | .region_parameters[].effects) |= map(select(.mode != "Runway"))' "$T/caps.json" >"$H/daemon/GetRgbCapabilities.json"
clean; run pick mixed
is "a built-in effect this device hasn't got: a still colour, and no trace of the note in the config" ".[\"$PUMP\"].zones[0].effect | .mode == \"Static\" and .colors[0] == .colors[3] and (has(\"_no_mode\") | not)" "$(devices)"
grep -q 'pump.ring has no "Runway" effect built in' "$H/log" && ok "... and the log says so" || bad "no log line" "$(cat "$H/log")"
# The same for a cable, whose six colours otherwise go out as the theme has them.
theme cover '{palette: {primary: "ff4a9a"}, roles: {strimers: {mode: "CoverCycle", colors: ["ff0000", "00ff00", "0000ff", "ffff00", "ff00ff", "00ffff"]}}}'
clean; : >"$H/log"; run pick cover
is "... nor a cable, with six colours" ".[\"$CABLE:01\"].zones[0].effect | .mode == \"Static\" and (has(\"_no_mode\") | not)" "$(devices)"
grep -q 'strimer.*has no "CoverCycle" effect built in' "$H/log" && ok "... and the log says so" || bad "no log line" "$(cat "$H/log")"
cp "$T/caps.json" "$H/daemon/GetRgbCapabilities.json"
# "RGB sync" in the Lian Li app draws one effect over everything saved per light.
for what in "pick plain" "off lights"; do
  jq --arg d "$FAN:01" '.rgb.merge_lighting = {enabled: true, kind: "Matched", device_order: [$d]}' "$LIVE" >"$T/cfg" && cp "$T/cfg" "$LIVE"
  # shellcheck disable=SC2086 # two words
  : >"$H/log"; run $what
  is "RGB sync on in the Lian Li app, \"$what\": it is turned off, and kept as it was" '.rgb.merge_lighting | .enabled == false and .kind == "Matched"' "$(cat "$LIVE")"
  grep -q '^RGB sync is on' "$H/log" && ok "... and said" || bad "not said" "$(cat "$H/log")"
done
run on lights
# A full disk: the loops can't be kept, but they are sent.
printf '#!/usr/bin/env bash\n[[ " $* " == *" -R "* ]] && { echo "cp: No space left on device" >&2; exit 1; }\nexec /usr/bin/cp "$@"\n' >"$H/bin/cp"; chmod +x "$H/bin/cp"
run pick mixed; clean; run pick sea
is "a full disk: the new look moves all the same, and status names it" ".effect == \"aurora\" and .theme == \"sea\" and .playing == 7 and $(loops_sent) == 7" "$(record)"
[[ -z $(compgen -G "$K/loops.*.new") ]] && ! compgen -G "$K/loops/loop-*" >/dev/null && ok "... nothing half written is left" || bad "left over" "$(ls "$K" "$K/loops")"
clean; later 60; tick; [[ $(loops_sent) == 0 ]] && ok "... the tick leaves it alone" || bad "sent $(loops_sent)"
echo "19000 $(<"$H/now")" >"$H/daemon-unit"; later 60; clean; tick
[[ $(eng status 2>/dev/null | grep '^moving light') == "moving light: aurora holds still: put the theme on again" ]] && ok "... once lianli-daemon starts again, status says what brings it back" || bad "status: $(eng status 2>/dev/null | grep moving)"
is "... status --json too" '.lights_scene | .playing == 0 and (.failed | length) == 7 and .failed[0].reason == "put the theme on again"' "$(eng status --json)"
rm -f "$H/bin/cp"
# The engine dies between the record and the first loop: the tick finishes it.
PV_CALL='daemon_settled() { kill -KILL $BASHPID; }; set -- pick sea; take_lock; claim_run pick "" sea; switch_to sea force' eng x >/dev/null 2>&1
is "a run that died before its loops leaves them owed" '.daemon_start == 0 and .playing == 0' "$(record)"
clean; later 60; tick
is "... and the next tick sends them" ".daemon_start != 0 and .playing == 7 and $(loops_sent) == 7" "$(record)"
echo 2 >"$H/settle-busy"; clean; run pick sea
[[ $(grep -c . "$H/settles.log") == 3 && $(loops_sent) == 7 ]] && ok "a busy daemon is asked until it has worked off the config" || bad "busy: $(cat "$H/settles.log")"

echo
echo "passed $passed, failed $failed"
(( failed == 0 ))
