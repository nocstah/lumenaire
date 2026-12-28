#!/usr/bin/env bash
# shellcheck source-path=SCRIPTDIR
# screens.sh — the screens on a made-up case: an apply sends a brightness only to
# a screen that needs one (each stops its video for a moment), and the minute
# tick starts a video again that lianli-daemon has given up on: not at first
# sight, five times at most, and never while the screens are off or a preview runs.
#
#   tests/lianli/screens.sh [engine]
#
# Nothing reaches the screens, a unit or the real daemon (case.sh, stubs.sh).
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
retries() { grep -c '"RetryMedia"' "$H/requests.jsonl" || true; }
note() { cat "$K/screens-stopped.json" 2>/dev/null || echo null; }
said() { cat "$H/log" 2>/dev/null; }
S1=hid:1cbe:a018:8-12.2.1 S2=hid:1cbe:a018:8-12.2.2 S3=hid:1cbe:a018:8-12.2.3
lcds() {   # lcds [brightness]: three fan screens, as the daemon saves them
  jq --argjson b "${1:-null}" --arg a "$S1" --arg b2 "$S2" --arg c "$S3" '.lcds = [($a, $b2, $c) | {serial: ., type: "video", path: "/v.mp4", orientation: 180} + (if $b == null then {} else {brightness: $b} end)]' \
    "$LIVE" >"$T/live" && mv "$T/live" "$LIVE"
}
bright() { grep '"SetLcdBrightness"' "$H/requests.jsonl" | jq -sc '[.[].params | [.device_id, .brightness]]'; }
: >"$H/daemon-saves"   # a SetConfig lands in the config, as the real daemon does it

# ---- the brightness, where it differs ---------------------------------------------------
lcds; clean; run pick sea
is "a daemon that doesn't say which brightness the screens have: each gets it, twice" 'length == 6 and all(.[]; .[1] == 100)' "$(bright)"
jq -nc --arg a "$S1" --arg b "$S2" --arg c "$S3" '[$a, $b, $c] | map({key: ., value: {brightness: 100, pending: false, error: null}}) | from_entries' >"$H/lcd-brightness"
clean; run pick plain
is "the brightness stays: no screen is sent one, so no video starts anew for it" 'length == 0' "$(bright)"
clean; run off screens
is "screens off: all three, twice" 'length == 6 and all(.[]; .[1] == 0)' "$(bright)"
clean; run pick sea
is "another theme with the screens off: nothing to send" 'length == 0' "$(bright)"
clean; run on screens
is "screens on: all three light up" 'length == 6 and all(.[]; .[1] == 100)' "$(bright)"
jq -c --arg b "$S2" --arg c "$S3" '.[$b].brightness = 40 | .[$c].error = "LCD busy"' "$H/lcd-brightness" >"$T/b" && cp "$T/b" "$H/lcd-brightness"
clean; run pick plain
is "one has another brightness, one refused its last: just those two" "([.[][0]] | unique) == [\"$S2\", \"$S3\"] and length == 4" "$(bright)"

# ---- a video that stopped ---------------------------------------------------------------------
clean; later 60; tick
[[ $(retries) == 0 && $(note) == null ]] && ok "all play: the tick starts nothing and notes nothing" || bad "something without a reason" "$(note)"
is "... for one question to the daemon" 'length == 1' "$(grep GetTelemetry "$H/reads.log" | jq -Rnc '[inputs]')"
cp "$C/notices.json" "$T/quiet.json"; echo '{"enabled":true}' >"$C/notices.json"; clean; later 60; tick
is "... which serves the look at the coolant too" 'length == 1' "$(grep GetTelemetry "$H/reads.log" | jq -Rnc '[inputs]')"
[[ ! -s $H/systemctl.log ]] && ok "... and systemd isn't asked about a daemon that answers" || bad "systemd was asked" "$(cat "$H/systemctl.log")"
cp "$T/quiet.json" "$C/notices.json"
echo "serial:$S2" >"$H/stopped-screens"
clean; later 60; tick
[[ $(retries) == 0 ]] && ok "a video has stopped: not at first sight, the daemon tries by itself" || bad "sent at once"
is "... but it is noted" ".tries == 0 and .screens == [{serial: \"$S2\", error: \"H.264 file transfer failed: LCD buffer did not drain; stopping H.264 playback\"}]" "$(note)"
[[ $(eng status 2>/dev/null | grep '^a video') == "a video has stopped: "*" (it will be started again)" ]] && ok "... and status says so" || bad "status" "$(eng status 2>&1 | grep -i video)"
clean; later 60; : >"$H/retry-works"; tick
[[ $(retries) == 1 ]] && ok "a minute later: started again, once" || bad "$(retries) tries"
is "... by that one request, no config" '[.[].m] == ["RetryMedia"]' "$(sent)"
said | grep -q "screens: a video had stopped, started again: " && ok "... and the log says it" || bad "log" "$(said)"
clean; later 60; tick
[[ $(retries) == 0 ]] && said | grep -q "all videos play again" && ok "it plays: said once" || bad "not said" "$(said)"
clean; later 60; tick; [[ ! -s $H/log ]] && ok "... and not again" || bad "said twice" "$(said)"
eng status 2>/dev/null | grep -q '^a video' && bad "status still tells of it" || ok "... status is quiet"
later 600; tick; [[ $(note) == null ]] && ok "ten good minutes: forgotten" || bad "still noted" "$(note)"

# One that stops again and again.
rm -f "$H/retry-works"; echo "serial:$S2" >"$H/stopped-screens"; clean
for _ in $(seq 70); do later 60; tick; done
[[ $(retries) == 5 ]] && ok "a screen that never plays: five tries in an hour, then none" || bad "$(retries) tries"
[[ $(said | grep -c "that was the last try") == 1 ]] && ok "... and the log says what helps" || bad "log" "$(said | tail -n4)"
clean; run pick sea; [[ $(note) == null ]] && ok "a theme put on starts them anew: counted from nought" || bad "kept" "$(note)"
later 60; tick; clean; later 60; tick; [[ $(retries) == 1 ]] && ok "... so it is tried again" || bad "$(retries) tries"

# When it is none of the tick's business.
clean; run off screens; later 60; tick; later 60; clean; tick
[[ $(retries) == 0 && ! -e $H/reads.log ]] && ok "screens off: nothing asked, nothing sent" || bad "screens off" "$(cat "$H/reads.log")"
run on screens; later 60; tick; later 60; echo '{"v": 1, "state": "live"}' >"$K/preview.json"
: >"$H/requests.jsonl"; eng schedule tick >/dev/null 2>&1; rm -f "$K/preview.json"
[[ $(retries) == 0 ]] && ok "a theme preview runs: left alone" || bad "sent in a preview"
: >"$H/no-daemon"; clean; later 60; tick; [[ $(retries) == 0 ]] && ok "the daemon doesn't answer: the tick goes on" || bad "sent to nobody"
rm -f "$H/no-daemon"
rm -f "$K/screens-stopped.json"; later 60; tick; later 60; echo "Unknown request" >"$H/daemon-error"; clean; tick
said | grep -q "would not start it again (Unknown request)" && ok "a daemon that can't: said, and never fatal" || bad "refused" "$(said)"
rm -f "$H/daemon-error"

# The name in the profile, when the screen is known.
echo 'usb_serial_map() { echo "{\"f1f1f1f100000002\": \"'"$S2"'\"}" >"$TMP/usbmap.json"; echo "$TMP/usbmap.json"; }' >"$T/named.sh"
cat "$here/stubs.sh" "$T/named.sh" >"$T/stubs.sh"
[[ $(env HOME="$H" XDG_CONFIG_HOME="$H/.config" PCL_TEST_OVERRIDES="$T/stubs.sh" "$engine" status 2>/dev/null | grep '^a video') == "a video has stopped: 3-fan group, screen 2 "* ]] &&
  ok "a screen goes by its name in the profile" || bad "name" "$(env HOME="$H" PCL_TEST_OVERRIDES="$T/stubs.sh" "$engine" status 2>&1 | grep -i video)"

echo; echo "passed $passed, failed $failed"
(( failed == 0 ))
