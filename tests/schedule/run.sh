#!/usr/bin/env bash
# The night, the morning and the day: whose hours it is at any time of the day,
# what "schedule" and "schedule morning" write, and what the timer does when one
# of them begins. The clock is made up, and nothing here reaches the lights.
#   tests/schedule/run.sh [--engine <path>]
# shellcheck disable=SC2016 # jq, not shell
set -uo pipefail
here=$(cd "$(dirname "$0")" && pwd) repo=$(cd "$here/../.." && pwd)
engine=$repo/bin/lumenaire
[[ ${1:-} == --engine ]] && engine=$2
root=$(mktemp -d "${TMPDIR:-/tmp}/lum-schedule.XXXXXX")
trap 'rm -rf "$root"' EXIT
pass=0 fail=0
ok() { pass=$((pass + 1)); echo "ok   $1"; }
no() { fail=$((fail + 1)); echo "FAIL $1${2:+: $2}"; }
is() { if [[ $2 == "$3" ]]; then ok "$1"; else no "$1" "want '$2', got '$3'"; fi; }

export TZ=Europe/Oslo          # it has a night with an hour less
H=$root/home B=$root/bin C=$H/.config/pc-lights K=$H/.cache/pc-lights
mkdir -p "$C/themes" "$H/.config/lianli" "$K" "$B"
for t in day-one day-two abyss sunrise; do mkdir -p "$C/themes/$t"; echo "{\"v\":2,\"name\":\"$t\"}" >"$C/themes/$t/theme.json"; done
bare='{v, machine, sensors, roles: {}, devices: {}}'
jq -c "$bare" "$repo/tests/fixtures/profile.example-desktop.json" >"$C/profile.json"
cat >"$B/systemctl" <<'E'
#!/usr/bin/env bash
if [[ " $* " == *" is-active "* ]]; then [[ $(cat "$HOME/unit") == active ]]; exit; fi
exit 0
E
printf '#!/usr/bin/env bash\nexit 0\n' | tee "$B/logger" >"$B/lianli-daemon"
printf '#!/usr/bin/env bash\necho "$*" >>"$HOME/told"\n' >"$B/tell"
chmod +x "$B"/*
cat >"$root/overrides.sh" <<'E'
unset EPOCHSECONDS; EPOCHSECONDS=$(cat "$HOME/clock")
date() {
  local a=("$@") i t; local -A on=()
  for t in yesterday today tomorrow; do on[$t]=$(command date -d "$(command date -d "@$EPOCHSECONDS" +%F) 12:00 $t" +%F); done
  case " $* " in
    *" -f - "*) sed "s/^yesterday/${on[yesterday]}/; s/^today/${on[today]}/; s/^tomorrow/${on[tomorrow]}/" | command date "$@"; return ;;
    *" -d "*) for i in "${!a[@]}"; do for t in yesterday today tomorrow; do a[i]=${a[i]/#$t/${on[$t]}}; done; done ;;
  esac
  command date "${a[@]}"
}
did() { echo "$*" >>"$HOME/did"; }
validate_theme() { :; }
status() { :; }
preview_yield() { :; }
lianli_loops_tick() { :; }
lianli_lights() { [[ ! -f $HOME/broken ]] || die "it is broken"; did "lights $1 $(theme_name)"; }
lianli_screens() { did "screens $1"; }
apply_openrgb() { :; }
daemon_call() { return 1; }
E
eng() { HOME=$H PATH=$B:$PATH PCL_TEST_OVERRIDES=$root/overrides.sh PCL_NOTIFY=$B/tell LUMENAIRE_APP_PORT=59991 "$engine" "$@" 2>>"$root/stderr.log"; }
at() { command date -d "$1" +%s >"$H/clock"; }                       # at "2026-12-30 08:00"
did() { cat "$H/did" 2>/dev/null | paste -sd,; rm -f "$H/did"; }
sj() { eng status --json | jq -c "$1"; }
sched() { echo "$1" >"$C/schedule.json"; }
fresh() { echo "${1:-day-one}" >"$C/scheme"; echo "${2:-day-one}" >"$C/day-scheme"; echo on >"$C/lights"; echo on >"$C/screens"; echo active >"$H/unit"
  rm -f "$K/schedule-boundary" "$K/last-run.json" "$H/did" "$H/told" "$H/broken"; }
both='{"enabled":true,"night_theme":"abyss","night_start":"23:00","night_end":"07:00","morning_enabled":true,"morning_theme":"sunrise","morning_start":"07:00","morning_end":"09:00","morning_wake":true}'
with() { jq -c "$1" <<<"$both"; }
fresh; at '2026-12-30 08:00'

# ---- setting one
is "without a schedule there is nothing to turn on" 1 "$(eng schedule morning on >/dev/null; echo $?)"
is "... nor in the background" 2 "$(eng --detach schedule morning on >/dev/null; echo $?)"
is "a first one needs a theme" "1 no" "$(eng schedule morning set --from 07:00 >/dev/null; echo $?) $([[ -e $C/schedule.json ]] && echo yes || echo no)"
is "a first one: off, 07:00 to 09:00, and the lights come on for it" '{"v":1,"enabled":false,"theme":"sunrise","start":"07:00","end":"09:00","wake":true}' "$(eng schedule morning set --theme sunrise --json)"
is "status --json: a morning without a night" '[10,false,null,"day",null,{"enabled":false,"theme":"sunrise","start":"07:00","end":"09:00","wake":true}]' "$(sj '[.v_minor, (.schedule | .enabled, .night_theme, .period, .theme, .morning)]')"
is "there is still no night to turn on" 1 "$(eng schedule on >/dev/null; echo $?)"
is "a later start moves the end along" '["08:30","10:30"]' "$(eng schedule morning set --from 08:30 --json | jq -c '[.start,.end]')"
is "an end by itself" '["08:30","09:15"]' "$(eng schedule morning set --to 09:15 --json | jq -c '[.start,.end]')"
is "both" '["06:00","08:00"]' "$(eng schedule morning set --from 06:00 --to 08:00 --json | jq -c '[.start,.end]')"
is "lights that are off stay off" false "$(eng schedule morning set --wake off --json | jq .wake)"
is "... and that is kept" '["06:00",false]' "$(eng schedule morning set --theme sunrise --json | jq -c '[.start,.wake]')"
was=$(cat "$C/schedule.json")
while IFS= read -r a; do
  read -ra words <<<"$a"
  eng schedule morning set "${words[@]}" >/dev/null; rc=$?
  is "refused, and nothing written: ${a:-(nothing)}" "1 same" "$rc $([[ $(cat "$C/schedule.json") == "$was" ]] && echo same || echo changed)"
done <<'A'
--theme nowhere
--from 7:00
--to 24:00
--to 06:00
--to 05:00
--wake maybe
--night abyss
--theme

A
(flock 9; is "behind a running change: 75" 75 "$(eng schedule morning set --to 08:15 >/dev/null; echo $?)"; exit $((fail > 0))) 9>"$K/lock" && pass=$((pass + 1)) || fail=$((fail + 1))
rm "$C/schedule.json"; eng schedule set --night abyss --from 22:00 --to 06:30 >/dev/null
is "after a night it begins where that ends" '["06:30","08:30"]' "$(eng schedule morning set --theme sunrise --json | jq -c '[.start,.end]')"
eng schedule morning on >/dev/null
is "on: the morning's switch only" '[false,true]' "$(sj '.schedule | [.enabled, .morning.enabled]')"
is "the run says so" '["morning-set","on",0]' "$(jq -c '[.op,.target,.rc]' "$K/last-run.json")"
eng schedule on >/dev/null; eng schedule morning off >/dev/null
is "each has its own" '[true,false]' "$(sj '.schedule | [.enabled, .morning.enabled]')"
eng schedule set --from 21:00 >/dev/null; is "the night's hours leave the morning alone" '["21:00","06:30"]' "$(sj '.schedule | [.night_start, .morning.start]')"

# ---- whose hours it is
hours() {   # hours <schedule> <time>: "<whose> since <time> until <time>"
  sched "$1"; at "2026-12-$2"
  sj '.schedule | "\(.period) \(.theme) \(.last_boundary) \(.next_boundary)"' | sed 's/2026-12-//g; s/"//g'
}
is "before the morning" "night abyss 29T23:00 30T07:00" "$(hours "$both" '30 06:59')"
is "it begins" "morning sunrise 30T07:00 30T09:00" "$(hours "$both" '30 07:00')"
is "it is over" "day null 30T09:00 30T23:00" "$(hours "$both" '30 09:00')"
is "the night" "night abyss 30T23:00 31T07:00" "$(hours "$both" '30 23:30')"
m=$(with '.morning_start = "05:30" | .morning_end = "06:00"')
is "a morning inside the night: before it" "night abyss 29T23:00 30T05:30" "$(hours "$m" '30 05:00')"
is "... it ends the night" "day null 30T06:00 30T23:00" "$(hours "$m" '30 06:30')"
m=$(with '.morning_start = "08:00" | .morning_end = "10:00"')
is "a while of day in between" "day null 30T07:00 30T08:00" "$(hours "$m" '30 07:30')"
m=$(with '.enabled = false')
is "without the night" "day null 29T09:00 30T07:00" "$(hours "$m" '30 03:00')"
is "... in the morning" "morning sunrise 30T07:00 30T09:00" "$(hours "$m" '30 08:59')"
m=$(with '.morning_enabled = false')
is "without the morning" "day null 30T07:00 30T23:00" "$(hours "$m" '30 08:00')"
is "neither: it is day" "day" "$(sched "$(with '.enabled = false | .morning_enabled = false')"; sj .schedule.period | tr -d '"')"
m=$(with '.morning_start = "22:00" | .morning_end = "02:00"')
is "a morning over midnight goes first" "morning sunrise 30T22:00 31T02:00" "$(hours "$m" '30 23:30')"
is "... and the night after it" "night abyss 30T02:00 30T07:00" "$(hours "$m" '30 03:00')"
is "a theme but no times: 07:00 to 09:00" "morning sunrise 30T07:00 30T09:00" "$(hours '{"morning_enabled":true,"morning_theme":"sunrise"}' '30 08:00')"
is "times that are none: no morning" "day null 30T07:00 30T23:00" "$(hours "$(with '.morning_start = "early"')" '30 08:00')"
sched "$(with '.night_end = "02:30"')"; at '2026-03-29 06:00'
is "a night that ends in the hour the clocks skip" '"day"' "$(sj .schedule.period)"
at '2026-03-29 08:00'; is "... has its morning all the same" '["morning","2026-03-29T07:00"]' "$(sj '.schedule | [.period, .last_boundary]')"

# ---- when it begins
now() { echo "$(cat "$C/scheme") $(cat "$C/lights") $(cat "$C/screens")"; }
sched "$both"; fresh abyss; at '2026-12-30 07:00'
eng schedule tick; is "the morning theme comes on" "sunrise on on|lights on sunrise" "$(now)|$(did)"
is "status: it is what the hours ask for" '[false,true]' "$(sj '.schedule | [.override, .handled]')"
eng schedule tick; is "once" "" "$(did)"
at '2026-12-30 09:00'; eng schedule tick; is "then the day theme" "day-one on on|lights on day-one" "$(now)|$(did)"
fresh abyss; echo off >"$C/lights"; at '2026-12-30 07:00'
eng schedule tick; is "the lights were off: they come on" "sunrise on on|lights on sunrise" "$(now)|$(did)"
is "one run, by the schedule" '["schedule-tick","sunrise",0]' "$(jq -c '[.op,.theme,.rc]' "$K/last-run.json")"
eng off all; did >/dev/null; eng schedule tick; is "switched off in the morning: off it stays" "sunrise off off|" "$(now)|$(did)"
fresh abyss; echo off >"$C/lights"; echo off >"$C/screens"
eng schedule tick; is "the screens too when both were off" "sunrise on on|lights on sunrise,screens on" "$(now)|$(did)"
fresh abyss; echo off >"$C/screens"
eng schedule tick; is "dark screens beside lights stay dark" "sunrise on off|lights on sunrise" "$(now)|$(did)"
fresh sunrise; echo off >"$C/lights"
eng schedule tick; is "the theme was on already: the lights come on all the same" "sunrise on on|lights on sunrise" "$(now)|$(did)"
sched "$(with '.morning_wake = false')"; fresh abyss; echo off >"$C/lights"
eng schedule tick; is "not to wake: the theme is only chosen" "sunrise off on|" "$(now)|$(did)"
sched "$both"; fresh; echo off >"$C/lights"; at '2026-12-30 23:00'
eng schedule tick; is "the night wakes nobody" "abyss off on|" "$(now)|$(did)"
fresh day-one; at '2026-12-30 10:00'; echo off >"$C/lights"
eng schedule tick; is "nor does the day, when the PC came on too late for the morning" "day-one off on|" "$(now)|$(did)"
sched "$(with '.morning_theme = "gone"')"; fresh abyss; echo off >"$C/lights"; at '2026-12-30 07:00'
eng schedule tick; is "a morning theme that isn't there: all stays" "abyss off on|" "$(now)|$(did)"
sched "$both"; fresh abyss; echo off >"$C/lights"; touch "$H/broken"
eng schedule tick; is "it fails: said on the desktop, and the lights count as off" "off|normal Sunrise didn't go on the case It is broken." "$(cat "$C/lights")|$(cat "$H/told")"
rm "$H/broken"; eng schedule tick; is "... and not tried every minute" "" "$(did)"

# ---- the Lian Li daemon, early in the morning
jq -c "$bare"' | .devices = {"lianli:x": {backend: "lianli"}}' "$repo/tests/fixtures/profile.example-desktop.json" >"$C/profile.json"
fresh abyss; echo off >"$C/lights"; echo inactive >"$H/unit"
eng schedule tick; is "the daemon isn't up yet: wait" "abyss off on| no" "$(now)|$(did) $([[ -e $K/schedule-boundary ]] && echo yes || echo no)"
echo active >"$H/unit"; eng schedule tick; is "... and a minute later it is" "sunrise on on|lights on sunrise" "$(now)|$(did)"
jq -c "$bare" "$repo/tests/fixtures/profile.example-desktop.json" >"$C/profile.json"
fresh abyss; echo inactive >"$H/unit"
eng schedule tick; is "a PC without Lian Li gear waits for no daemon" "sunrise on on|lights on sunrise" "$(now)|$(did)"

# ---- what somebody chooses meanwhile
fresh abyss; eng schedule tick; did >/dev/null
eng pick day-two; is "another theme in the morning: on now, and the day theme" "day-two on on|day-two|true" "$(now)|$(cat "$C/day-scheme")|$(sj .schedule.override)"
eng schedule tick; is "it holds" "day-two on on" "$(now)"
eng pick sunrise; is "the morning theme in its hours is no new day theme" day-two "$(cat "$C/day-scheme")"
at '2026-12-30 09:01'; eng schedule tick; is "after it: the one that was chosen" "day-two on on" "$(now)"
at '2026-12-30 12:00'; eng pick sunrise; is "by day it is one like any other" sunrise "$(cat "$C/day-scheme")"
at '2026-12-30 08:00'; fresh sunrise
eng switch day-two; is "a pairing that comes in the morning waits for the day" 'sunrise on on|[true,"morning: kept sunrise"]' "$(now)|$(jq -c '[.skipped,.error]' "$K/last-run.json")"

# ---- in words, and in the lists
out=$(eng schedule)
is "schedule: the night, the morning, whose hours it is and what comes next" 5 "$(grep -cE '^(schedule: enabled, night 23:00-07:00 -> abyss|morning: enabled, 07:00-09:00 -> sunrise, and turns the lights on|now: morning \(.*|next boundary: 2026-12-30 09:00|day theme: day-one; active: sunrise; lights: on)$' <<<"$out")"
is "themes --json: which is which" '["abyss","sunrise"]' "$(eng themes --json | jq -c '[(.[] | select(.night) | .name), (.[] | select(.morning) | .name)]')"

echo "$pass passed, $fail failed"
if (( fail )); then echo "--- what the engine said:"; tail -20 "$root/stderr.log"; fi
exit $((fail > 0))
