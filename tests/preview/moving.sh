#!/usr/bin/env bash
# shellcheck source-path=SCRIPTDIR
# moving.sh — moving light, gradients and strands in the live theme preview:
# what goes out for an edit, that a drag sends no loop until it rests, and
# that the saved look comes back moving, however the preview ends.
#
#   tests/preview/moving.sh [engine]
#
# The case is tests/lianli/case.sh: a fake daemon held to the real one's rules,
# drafts edited with the engine's own "theme" commands, nothing real touched.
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
# shellcheck source=../lianli/case.sh
source "$here/../lianli/case.sh"
make_case "$T/case"
export PCL_PREVIEW_INLINE=1
echo effect >"$C/preview-method"
run() { eng "$@" >"$T/out" 2>"$T/err" || { bad "\"$*\" failed" "$(tail -n3 "$T/err"; tail -c 300 "$T/out")"; return 1; }; }
# start <saved theme> [<theme to draft>]: the case has the first; a draft of the second.
start() { run theme preview --end || true; rm -rf "$C/drafts" "$K/preview.json" "$K/preview"; run pick "$1"; D=${2:-$1}; run theme edit "$D" --json; clean; }
set_() { run theme set "$D" "$1" "$2" --json; }
show() { run theme preview "$D" --json; }
session() { cat "$K/preview.json" 2>/dev/null || echo null; }
counts() { jq -sc 'group_by(.method) | map({key: .[0].method, value: length}) | from_entries' "$H/requests.jsonl"; }
none_refused() { if [[ ! -e $H/refused-rgb.jsonl ]]; then ok "$1"; else bad "$1" "$(jq -c .error "$H/refused-rgb.jsonl" | sort | uniq -c)"; fi; }
FAN=wireless:02:00:00:00:01 CABLE=wireless:02:00:00:00:02 PUMP=hid:0416:8051:8-7.2.3

# ---- a scene over a plain look ---------------------------------------------------------
start plain; sha=$(sha256sum <"$LIVE")
set_ /scene '{"effect":"aurora"}'; show
is "a scene: every light's still picture first, then its loop" '.[0:12] | all(.[]; .m == "SetRgbDirect")' "$(sent)"
is "... 12 zones and 7 loops" '. == {SetRgbDirect: 12, SetRgbFrames: 7}' "$(counts)"
none_refused "... all as the daemon wants them"
is "... the still pictures are the loops' first frames" '
  [.[] | select(.m == "SetRgbFrames")] as $l | . as $all | all($l[]; . as $x | [$all[] | select(.m == "SetRgbDirect" and .device_id == $x.device_id) | .colors[]] == $x.first)' "$(sent)"
is "... the session is live and says how many it sent" '.state == "live" and .lianli.state == "ok" and .lianli.sent == 19 and .lianli.failed == []' "$(session)"
[[ $(sha256sum <"$LIVE") == "$sha" && ! -d $K/loops ]] && ok "... nothing saved" || bad "a preview changed the saved look"
clean; show
is "the same draft again: nothing to send" 'length == 0' "$(sent)"
set_ /_about '"words"'; clean; show
is "an edit that changes no light: nothing to send" 'length == 0' "$(sent)"
set_ /scene/period 80; clean; show
is "a slower scene: every loop again" "$(counts | jq '.SetRgbFrames == 7')" '{}'
set_ /roles '{"pump.ring": "ff0000"}'; clean; show
is "one part taken out of the scene: only that light, and its loop ends" "[.[] | [.m, .device_id]] == [[\"SetRgbEffect\", \"$PUMP\"]]" "$(sent)"

# ---- one more edit while a pass is on its way ------------------------------------------
start plain; set_ /scene '{"effect":"ember"}'
cat >"$H/on-ask" <<ASK
#!/usr/bin/env bash
"$engine" theme set $D /scene/effect '"aurora"' --json
ASK
chmod +x "$H/on-ask"; show
is "an edit in the middle of a pass is taken" '.theme.scene.effect == "aurora"' "$(eng theme edit "$D" --json 2>/dev/null)"
is "... and the pass still ends well" '.state == "live" and .lianli.state == "ok" and .error == null' "$(session)"
clean; show
is "... the next one shows the edit" '. == 7' "$(loops_sent)"

# ---- a drag ------------------------------------------------------------------------------
# While the worker waits for the drag to rest, the person moves on: five more
# edits, each from the engine's own commands, as the panel sends them.
start plain; set_ /scene '{"effect":"drift","period":20}'
echo 5 >"$H/drag"
cat >"$H/on-sleep" <<SH
#!/usr/bin/env bash
n=\$(cat "$H/drag"); (( n > 0 )) || exit 0
echo \$((n - 1)) >"$H/drag"
export HOME="$H" XDG_CONFIG_HOME="$H/.config" PCL_TEST_OVERRIDES="$here/../lianli/stubs.sh" PCL_PREVIEW_INLINE=1
"$engine" theme set plain /scene/colors "[\"ff00\${n}0\",\"0040ff\"]" --json
"$engine" theme preview plain --json
SH
chmod +x "$H/on-sleep"; clean; show
is "a drag: the colours follow, the loops wait until it rests" '.SetRgbFrames == 7 and .SetRgbDirect > 24' "$(counts)"
is "... and end up on the last edit" ".state == \"live\" and .applied_rev == .want_rev and .applied_rev == $(jq .rev "$C/drafts/plain.json")" "$(session)"
is "... every loop after the last still picture" '([.[].m] | index("SetRgbFrames")) as $i | all(.[$i:][]; .m == "SetRgbFrames")' "$(sent)"
rm -f "$H/on-sleep"

# ---- built-in effects, strands, gradients -----------------------------------------------------
start plain; set_ /roles/strimers '{"mode":"Wave","speed":1}'; show
is "a cable set to an effect only strands have: one request per strand" "[.[] | select(.device_id == \"$CABLE:01\") | [.m, .effect.scope, .effect.mode]]
  == [range(1; 7) | [\"SetRgbEffect\", \"Segment\(.)\", \"Wave\"]]" "$(sent)"
none_refused "... which the daemon takes (it refuses the cable as a whole)"
set_ /roles '{"strimer.gpu": {"strands": [{"mode": "Static", "colors": ["ff0000"]}, {"mode": "Static", "colors": ["00ff00"]}]}}'; clean; show
clean; set_ /roles '{"strimer.gpu": {"strands": [{"mode": "Static", "colors": ["0000ff"]}, {"mode": "Static", "colors": ["00ff00"]}]}}'; clean; show
is "one strand's colour changed: that strand" '[.[] | [.m, .effect.scope]] == [["SetRgbEffect", "Segment1"]]' "$(sent)"
set_ /roles '{"fans": {"gradient": ["ff0000", "0000ff"]}}'; clean; show
is "a gradient: LED by LED, no loop" ".[0:8] | all(.[]; .m == \"SetRgbDirect\" and (.device_id | startswith(\"$FAN\")))" "$(sent)"
is "... none" 'has("SetRgbFrames") | not' "$(counts)"
none_refused "... taken"
clean; run theme preview --end
is "the end: every light it touched gets its saved look" "([.[].device_id] | unique | length) == 5 and all(.[]; .m == \"SetRgbEffect\")" "$(sent)"

# ---- a saved look that moves ----------------------------------------------------------------------
start sea; set_ /scene null; show
is "a draft without the scene over a moving look: each loop is stopped" "([.[].device_id] | unique | length) == 7 and ([.[].m] | unique) == [\"SetRgbEffect\"]" "$(sent)"
echo "8000 $(<"$H/now")" >"$H/daemon-unit"; later 60; clean; run schedule tick
is "... while it shows, the tick keeps out of it" 'length == 0' "$(sent)"
clean; run theme preview --end
is "the end: the saved picture, then the saved loops" '.SetRgbDirect == 12 and .SetRgbFrames == 7' "$(counts)"
is "... and they are on record as playing" '.playing == 7 and .failed == []' "$(record)"
start sea; set_ /roles '{"pump.ring": "ff0000"}'; show
is "one light changed over a moving look: the other loops play on" "[.[] | [.m, .device_id]] == [[\"SetRgbEffect\", \"$PUMP\"]]" "$(sent)"
clean; run theme preview --end
is "... and only that one is brought back" "[.[] | [.m, .device_id]] == [[\"SetRgbDirect\", \"$PUMP\"], [\"SetRgbFrames\", \"$PUMP\"]]" "$(sent)"
# The panel that owns the preview is gone: the reaper ends it.
set_ /scene/period 90; show
jq '.touched -= 100' "$K/preview.json" >"$T/p" && cp "$T/p" "$K/preview.json"
clean; run theme preview --reap
is "its owner dies: the saved look comes back, moving" '.state == "ended" and .ended.reason == "ui-gone" and .ended.reverted' "$(session)"
is "... every loop" '.SetRgbFrames == 7' "$(counts)"
# Something else takes the case over.
set_ /scene/period 100; show; clean; run pick plain
is "another theme picked meanwhile: the saved picture, then the new theme, and no loop" '(.SetRgbFrames // 0) == 0 and .SetConfig == 1' "$(counts)"
[[ ! -d $K/loops ]] && ok "... no record left" || bad "a record is left"
start sea; set_ /scene/period 100; show
: >"$H/no-writes"; mv "$H/bin/systemctl" "$T/systemctl"; printf '#!/bin/sh\nexit 1\n' >"$H/bin/systemctl"; chmod +x "$H/bin/systemctl"
eng pick plain >/dev/null 2>&1; mv "$T/systemctl" "$H/bin/systemctl"; rm -f "$H/no-writes"
is "an apply that ended the preview and then failed: the saved loops are owed" '.daemon_start == 0' "$(record)"
later 60; clean; run schedule tick
is "... and the tick brings them back" '.playing == 7 and .daemon_start != 0' "$(record)"

# ---- refusals ---------------------------------------------------------------------------------------
start plain; set_ /scene '{"effect":"ember"}'; : >"$H/heat-alert"; show
is "a heat alert: the preview is blocked, and says why" '.state == "blocked" and .blocked_by == "heat-alert"' "$(session)"
[[ $(loops_sent) == 0 ]] && ok "... no loop is sent into it" || bad "sent $(loops_sent) loops during the alert"
rm -f "$H/heat-alert"; clean; set_ /_about '"again"'; show
is "... once it is over, all of it" '.SetRgbDirect == 12 and .SetRgbFrames == 7' "$(counts)"
start plain; echo 300 >"$H/loop-room"; set_ /scene '{"effect":"aurora"}'; show
is "a loop without room is drawn coarser here too" '.lianli.failed == [] and .state == "live"' "$(session)"
set_ /_about '"more words"'; clean; show
is "... and is not sent again for an edit elsewhere" 'length == 0' "$(sent)"
echo 1 >"$H/loop-room"; set_ /scene/period 60; clean; show
is "one that never fits is named; its still picture stays" '.state == "live" and (.lianli.failed | length) == 5 and all(.lianli.failed[]; .error == "moving light: the device has too little room for it")' "$(session)"
rm -f "$H/loop-room"; run theme preview --end

# ---- the other way of previewing: the lighting saved as a whole --------------------------------------
echo rgbconfig >"$C/preview-method"
start plain; set_ /scene '{"effect":"aurora"}'; show
is "method rgbconfig: one SetRgbConfig, then the loops" '[.[].m] | .[0] == "SetRgbConfig" and (.[1:] | index("SetRgbConfig")) == null and .[-7:] == [range(7) | "SetRgbFrames"]' "$(sent)"
[[ $(head -n1 "$H/settles.log" 2>/dev/null) == 1 ]] && ok "... once the daemon has worked it off" || bad "no wait" "$(cat "$H/settles.log" 2>&1)"
none_refused "... all taken"
clean; run theme preview --end
is "... the end sends the saved lighting back" '[.[].m] == ["SetRgbConfig"]' "$(sent)"
[[ ! -e $H/blocked.log ]] && ok "nothing reached for what it shouldn't" || bad "blocked.log" "$(cat "$H/blocked.log")"

echo
echo "passed $passed, failed $failed"
(( failed == 0 ))
