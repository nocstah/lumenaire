#!/usr/bin/env bash
# What Lumenaire says on the desktop when something goes wrong with the app
# closed (lib/pc-lights/notify.sh), and "toggle". Nothing here reaches the
# lights or the desktop: the messages go to a file (PCL_NOTIFY).
#   tests/notices/run.sh [--engine <path>]
set -uo pipefail
here=$(cd "$(dirname "$0")" && pwd) repo=$(cd "$here/../.." && pwd)
engine=$repo/bin/lumenaire
[[ ${1:-} == --engine ]] && engine=$2
root=$(mktemp -d "${TMPDIR:-/tmp}/lum-notices.XXXXXX")
trap 'kill "${web:-}" 2>/dev/null; rm -rf "$root"' EXIT
pass=0 fail=0
ok() { pass=$((pass + 1)); echo "ok   $1"; }
no() { fail=$((fail + 1)); echo "FAIL $1${2:+: $2}"; }
is() { if [[ $2 == "$3" ]]; then ok "$1"; else no "$1" "want '$2', got '$3'"; fi; }

H=$root/home B=$root/bin
mkdir -p "$H/.config/pc-lights/themes/deep-sea" "$H/.config/lianli" "$H/.cache/pc-lights" "$B"
echo '{"v":2,"name":"deep-sea"}' >"$H/.config/pc-lights/themes/deep-sea/theme.json"
echo deep-sea >"$H/.config/pc-lights/scheme"
echo active >"$H/unit"
jq -c '{v, machine, sensors, roles: {}, devices: {}}' "$repo/tests/fixtures/profile.example-desktop.json" >"$H/.config/pc-lights/profile.json"
cat >"$B/systemctl" <<'E'
#!/usr/bin/env bash
if [[ " $* " == *" show "* ]]; then echo asked >>"$HOME/asked"; cat "$HOME/unit"; fi
exit 0
E
printf '#!/usr/bin/env bash\nexit 0\n' >"$B/logger"
cat >"$B/tell" <<'E'
#!/usr/bin/env bash
(IFS='|'; echo "$*") >>"$HOME/told"
E
# Would reach the desktop: nothing may call these with another HOME.
for p in omarchy-notification-send notify-send; do printf '#!/usr/bin/env bash\necho "%s $*" >>"$HOME/desktop"\n' "$p" >"$B/$p"; done
chmod +x "$B"/*
cat >"$root/overrides.sh" <<'E'
validate_theme() { :; }
status() { :; }
preview_yield() { :; }
lianli_loops_tick() { :; }
lianli_lights() { [[ ! -f $HOME/broken ]] || die "$(cat "$HOME/broken")"; }
lianli_screens() { lianli_lights; }
apply_openrgb() { :; }
daemon_call() { [[ $(cat "$HOME/unit") == active ]] || return 1; jq -nc --argjson t "$(cat "$HOME/temp")" '{status: "ok", data: {coolant_temps: {"wired:pump": $t, "wired:other": 20}}}'; }
E
echo 30 >"$H/temp"
closed=59991
eng() { HOME=$H PATH=$B:$PATH PCL_TEST_OVERRIDES=$root/overrides.sh PCL_NOTIFY=${notify-$B/tell} LUMENAIRE_APP_PORT=${port:-$closed} "$engine" "$@" 2>>"$root/stderr.log"; }
told() { cat "$H/told" 2>/dev/null; rm -f "$H/told"; }
# A minute later, for what waits: the times that were written go back.
later() { jq --argjson s "$1" 'def back: if . == null then null else . - $s end; if .run then .run.at |= back else . end | if .coolant then .coolant |= (with_entries(if .key == "since" or .key == "at" then .value |= back else . end)) else . end' \
  "$H/.cache/pc-lights/noticed.json" >"$root/n" && cp "$root/n" "$H/.cache/pc-lights/noticed.json"; }

# ---- the setting
is "without a file: on, from 45 °C" '{"v":1,"enabled":true,"coolant":45}' "$(eng notices --json)"
is "status --json says the same" '[true,{"enabled":true,"coolant":45}]' "$(eng status --json | jq -c '[.v_minor >= 9, .notices]')"
is "a limit" '{"v":1,"enabled":true,"coolant":40}' "$(eng notices coolant 40 --json)"
is "no limit" '{"v":1,"enabled":true,"coolant":null}' "$(eng notices coolant off --json)"
is "off keeps the limit" '{"enabled":false,"coolant":null}' "$(eng notices off >/dev/null; eng status --json | jq -c .notices)"
eng notices coolant 70 >/dev/null; is "70 °C is refused" 1 $?
eng notices loud >/dev/null; is "an unknown word is refused" 1 $?
echo '{"coolant":"warm"}' >"$H/.config/pc-lights/notices.json"
is "a file by hand that makes no sense: as without one" '{"enabled":true,"coolant":45}' "$(eng status --json | jq -c .notices)"
is "... for notices too" '{"v":1,"enabled":true,"coolant":45}' "$(eng notices --json)"

# ---- a change that fails
eng pick deep-sea; is "a change that works tells nothing" "" "$(told)"
echo "the Lian Li daemon does not answer" >"$H/broken"
eng pick deep-sea; rc=$?
is "one that fails: which theme, and why" "normal|Deep Sea didn't go on the case|The Lian Li daemon does not answer." "$(told)"
is "... and it still fails" 1 "$rc"
eng pick deep-sea; is "the same again: not told twice" "" "$(told)"
later 700; eng pick deep-sea; is "... but it is ten minutes later" "normal|Deep Sea didn't go on the case|The Lian Li daemon does not answer." "$(told)"
eng off lights; is "another change is another message" "normal|The lights didn't turn off|The Lian Li daemon does not answer." "$(told)"
echo "cp: /home/you/x: exited with status 4" >"$H/broken"
eng on all; is "a reason with a path in it stays in the log" "normal|The lights and screens didn't turn on|Open Lumenaire to see why, and to try again." "$(told)"
eng notices off >/dev/null; eng on screens; is "switched off: nothing" "" "$(told)"
eng notices on >/dev/null
python3 - "$root/port" <<'P' &
import http.server, json, sys
class W(http.server.BaseHTTPRequestHandler):
    def do_GET(self):
        b = json.dumps({'app': 'lumenaire', 'windows': 1}).encode()
        self.send_response(200); self.send_header('Content-Length', str(len(b))); self.end_headers(); self.wfile.write(b)
    def log_message(self, *a): pass
s = http.server.HTTPServer(('127.0.0.1', 0), W)
open(sys.argv[1], 'w').write(str(s.server_port)); s.serve_forever()
P
web=$!
for _ in {1..50}; do [[ -s $root/port ]] && break; sleep 0.1; done
port=$(cat "$root/port") eng on screens; is "a window of the app shows it already: nothing" "" "$(told)"
eng on screens; is "... and with none open it is told" "normal|The screens didn't turn on|Open Lumenaire to see why, and to try again." "$(told)"
notify='' eng off all
is "with another HOME than the user's own, nothing reaches the desktop" no "$([[ -e $H/desktop ]] && echo yes || echo no)"
rm "$H/broken"

# ---- one key for on and off
echo on >"$H/.config/pc-lights/lights"; echo on >"$H/.config/pc-lights/screens"
now() { echo "$(cat "$H/.config/pc-lights/lights") $(cat "$H/.config/pc-lights/screens")"; }
eng toggle; is "toggle: the lights go off" "off on" "$(now)"
eng toggle lights; is "... and on again" "on on" "$(now)"
eng toggle screens; is "the screens by themselves" "on off" "$(now)"
eng toggle all; is "all goes by the lights" "off off" "$(now)"
eng toggle all; is "... both on" "on on" "$(now)"
is "the run says what it did" '["on","all",0]' "$(jq -c '[.op,.target,.rc]' "$H/.cache/pc-lights/last-run.json")"
eng toggle fans; is "an unknown target is refused" 1 $?

# ---- what the timer looks at
rm -f "$H/.cache/pc-lights/noticed.json" "$H/asked"
eng schedule tick; is "all is well: nothing told, nothing written" " no" "$(told) $([[ -e $H/.cache/pc-lights/noticed.json ]] && echo yes || echo no)"
is "... and systemd isn't asked about a daemon that answers" no "$([[ -e $H/asked ]] && echo yes || echo no)"
echo 46.4 >"$H/temp"
eng schedule tick; is "warm once: not yet" "" "$(told)"
later 60; eng schedule tick; is "still warm a minute later: told" "critical|The coolant is 46 °C|That is over your limit of 45 °C. Have a look at the pump and the fans." "$(told)"
later 60; eng schedule tick; is "once" "" "$(told)"
echo 43.5 >"$H/temp"; eng schedule tick; echo 46 >"$H/temp"; later 60; eng schedule tick; later 60; eng schedule tick
is "a little under the limit and back: the same story" "" "$(told)"
echo 41 >"$H/temp"; eng schedule tick; echo 46 >"$H/temp"; eng schedule tick; later 60; eng schedule tick
is "cooled down and warm again within the half hour: not again yet" "" "$(told)"
later 1800; eng schedule tick; is "... after it: told again" 1 "$(told | grep -c '^critical')"
eng notices coolant off >/dev/null; echo 30 >"$H/temp"; eng schedule tick; echo 58 >"$H/temp"; eng schedule tick; later 60; eng schedule tick
is "without a limit: nothing told" "" "$(told)"
eng notices coolant 45 >/dev/null
echo null >"$H/temp"; eng schedule tick; eng schedule tick; is "no reading is no heat" "" "$(told)"
echo failed >"$H/unit"
eng schedule tick; is "the daemon has failed: told" "normal|The Lian Li daemon has stopped|The fans, cables and screens don't change until it runs again." "$(told)"
eng schedule tick; is "once" "" "$(told)"
echo active >"$H/unit"; eng schedule tick; echo inactive >"$H/unit"; eng schedule tick; is "stopped on purpose is no failure" "" "$(told)"
echo failed >"$H/unit"; eng schedule tick; is "a second failure is told again" 1 "$(told | grep -c 'daemon has stopped')"
cp "$H/.config/pc-lights/profile.json" "$root/p"; jq -c '.sensors.coolant = null' "$root/p" >"$H/.config/pc-lights/profile.json"
rm -f "$H/.cache/pc-lights/noticed.json" "$H/asked"; eng schedule tick
is "a case without coolant and screens: nobody is asked anything" " no" "$(told) $([[ -e $H/asked ]] && echo yes || echo no)"
cp "$root/p" "$H/.config/pc-lights/profile.json"; eng schedule tick; told >/dev/null
eng notices off >/dev/null; eng schedule tick; is "switched off: it forgets" no "$([[ -e $H/.cache/pc-lights/noticed.json ]] && echo yes || echo no)"

echo "notices: passed $pass, failed $fail"
(( fail == 0 ))
