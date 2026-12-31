#!/usr/bin/env bash
# The times of the day: whose hours it is at any time, what "schedule" and its
# verbs write, and what the timer does when one of them begins. The clock is made
# up, and nothing here reaches the lights.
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
unset EPOCHSECONDS; EPOCHSECONDS=$(cat "$HOME/clock"); export PCL_NOW=$EPOCHSECONDS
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
is "a first one: off, 07:00 to 09:00, and the lights come on for it" '{"v":1,"id":"morning","name":"Morning","icon":"morning","theme":"sunrise","start":"07:00","end":"09:00","enabled":false,"wake":true}' "$(eng schedule morning set --theme sunrise --json)"
is "status --json: a morning without a night" '[12,false,null,"day",null,{"enabled":false,"theme":"sunrise","start":"07:00","end":"09:00","wake":true}]' "$(sj '[.v_minor, (.schedule | .enabled, .night_theme, .period, .theme, .morning)]')"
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
is "one over midnight" "morning sunrise 30T22:00 30T23:00" "$(hours "$m" '30 22:30')"
is "... until the night begins" "night abyss 30T23:00 31T07:00" "$(hours "$m" '30 23:30')"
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

# ---- more of them
rm "$C/schedule.json"; at '2026-12-30 10:00'; fresh
short() { jq -c '[.id,.name,.icon,.start,.end,.enabled,.wake]' 2>/dev/null; }
ids() { sj '[.schedule.times[].id] | join(" ")' | tr -d '"'; }
is "add a preset: its name, icon and hours, and it is on" '["twilight","Twilight","twilight","18:00","20:00",true,false]' "$(eng schedule add twilight --from 18:00 --theme abyss --json | short)"
is "each preset has hours of its own" '["midday","Midday","midday","11:00","14:00",true,false]|["afternoon","Afternoon","afternoon","14:00","17:00",true,false]|["night","Night","night","23:00","07:00",true,false]' \
  "$(for n in Midday " afternoon" NIGHT; do eng schedule add "$n" --theme day-two --json | short; done | paste -sd'|')"
is "a morning after that night, with the lights" '["morning","Morning","morning","07:00","09:00",true,true]' "$(eng schedule add morning --theme sunrise --json | short)"
is "a name of one's own" '["game-night","Game night","clock","20:00","22:00",true,false]' "$(eng schedule add "Game  night " --theme day-two --json | short)"
is "six is the most" "1 6" "$(eng schedule add Films --theme day-two >/dev/null; echo $?) $(sj '.schedule.times | length')"
is "status has them all, and the night and the morning where they always were" '["twilight midday afternoon night morning game-night",true,"day-two","23:00","sunrise"]' \
  "$(sj '.schedule | [([.times[].id] | join(" ")), .enabled, .night_theme, .night_start, .morning.theme]')"
is "remove: one less, and the answer has all of it" '{"v":1,"removed":{"id":"game-night","name":"Game night","icon":"clock","theme":"day-two","start":"20:00","end":"22:00","enabled":true,"wake":false}}' "$(eng schedule game-night remove --json)"
is "... it is gone" "twilight midday afternoon night morning|1" "$(ids)|$(eng schedule game-night remove >/dev/null; echo $?)"
eng schedule twilight remove >/dev/null
is "back as it was, switched off" '["twilight","Dusk","film","17:30","19:00",false,true]' "$(eng schedule add twilight --name Dusk --icon film --theme abyss --from 17:30 --to 19:00 --wake on --off --json | short)"
is "its id stays with another name" '["twilight","Blue hour","film","17:30","19:00",false,true]' "$(eng schedule twilight set --name "Blue hour" --json | short)"
is "a later start moves the end along" '["20:00","21:30"]' "$(eng schedule twilight set --from 20:00 --json | jq -c '[.start,.end]')"
is "... but a night keeps its end" '["22:00","07:00"]' "$(eng schedule night set --from 22:00 --json | jq -c '[.start,.end]')"
is "a switch is a run of its own" '["time-set","twilight on",0,true]' "$(eng schedule twilight on >/dev/null; jq -c '[.op,.target,.rc]' "$K/last-run.json" | jq -c --argjson e "$(sj '.schedule.times[] | select(.id == "twilight").enabled')" '. + [$e]')"
is "in the background: only what is there" "2 2 2 2" "$(for a in "nowhere on" "twilight" "twilight maybe" "--json on"; do eng --detach schedule $a >/dev/null; echo $?; done | paste -sd' ')"
for t in midday afternoon; do eng schedule $t remove >/dev/null; done
eng schedule night remove >/dev/null
is "names that say nothing to a file, or something to the command" "time time-2 set-2 day-2" "$(for n in "夕方" "…" set Day; do eng schedule add "$n" --theme abyss --json | jq -r .id; done | paste -sd' ')"
for t in time time-2 set-2 day-2; do eng schedule $t remove >/dev/null; done; eng schedule add night --theme abyss >/dev/null
was=$(cat "$C/schedule.json")
while IFS='|' read -r a b c d e; do
  w=("$a" "$b"); for x in "$c" "$d" "$e"; do [[ -z $x ]] || w+=("$x"); done
  eng schedule "${w[@]}" >/dev/null; rc=$?
  is "refused, and nothing written: $a $b $c $d $e" "1 same" "$rc $([[ $(cat "$C/schedule.json") == "$was" ]] && echo same || echo changed)"
done <<'A'
add|night|--theme|abyss
add|--theme|abyss
add|Blue hour|--theme|abyss
night|set|--name|MORNING
night|set|--name|a name that is far too long
night|set|--icon|skull
night|set|--off
gone|set|--theme|abyss
gone|on
night|dance
../x|on
A
is "a preset by \"set\" is made switched off, as the morning always was" '["midday","Midday","midday","11:00","14:00",false,false]' "$(eng schedule midday set --theme abyss --json | short)"
sched "$both"; eng schedule add twilight --theme abyss >/dev/null
is "a file from before the list becomes one, and keeps what it had" '[2,["night","morning","twilight"],["times","v"]]' "$(jq -c '[.v,[.times[].id],keys]' "$C/schedule.json")"
is "... with the same hours" '["23:00","07:00",true,"07:00","09:00",true,true]' "$(jq -c '[.times[0] | .start,.end,.enabled] + [.times[1] | .start,.end,.enabled,.wake]' "$C/schedule.json")"
# The day theme: written down, and the case stays as it is.
at '2026-12-30 12:00'; echo day-one >"$C/scheme"; echo day-one >"$C/day-scheme"; : >"$K/calls" 2>/dev/null || true
is "the day theme by itself: the answer says which" '{"v":1,"id":"day","theme":"day-two"}' "$(eng schedule day set --theme day-two --json)"
is "... the case still has the one it had, and it is told apart" "day-one day-two true" "$(cat "$C/scheme") $(cat "$C/day-scheme") $(sj '.schedule.override')"
is "... in words" "day theme: day-two" "$(eng schedule day)"
is "... no theme, one that isn't there, or another verb: nothing changes" "1 1 1 1 day-two" "$(for a in "set" "set --theme nope" "remove" "set --from 07:00"; do eng schedule day $a >/dev/null; echo $?; done | paste -sd' ') $(cat "$C/day-scheme")"
is "... no switch: the day is there anyway" 2 "$(eng --detach schedule day off >/dev/null; echo $?)"
echo day-one >"$C/day-scheme"
for n in night morning twilight; do eng schedule $n remove >/dev/null; done
is "none left: it is day" '["day",[],null,null,null,false]' "$(sj '.schedule | [.period, .times, .morning, .night_theme, .next_boundary, .override]')"

# ---- where they overlap
t() { printf '{"id":"%s","theme":"%s","start":"%s","end":"%s","enabled":%s}' "$1" "$2" "$3" "$4" "${5:-true}"; }
list() { local IFS=,; echo "{\"v\":2,\"times\":[$*]}"; }
l=$(list "$(t twilight abyss 18:00 23:00)" "$(t games day-two 20:00 22:00)")
is "the one that began last has the hour" "games day-two 30T20:00 30T22:00" "$(hours "$l" '30 21:00')"
is "... and the other goes on after it" "twilight abyss 30T22:00 30T23:00" "$(hours "$l" '30 22:30')"
is "two that begin together: the shorter one first" "games day-two 30T18:00 30T19:00" "$(hours "$(list "$(t twilight abyss 18:00 23:00)" "$(t games day-two 18:00 19:00)")" '30 18:30')"
is "one that is off has no hours" "twilight abyss 30T18:00 30T23:00" "$(hours "$(list "$(t twilight abyss 18:00 23:00)" "$(t games day-two 20:00 22:00 false)")" '30 21:00')"
is "one after the other, without a day in between" "games day-two 30T20:00 30T23:00" "$(hours "$(list "$(t twilight abyss 18:00 20:00)" "$(t games day-two 20:00 23:00)")" '30 20:00')"
is "what is no time of the day is passed over" "twilight abyss 30T18:00 30T23:00" "$(hours '{"times":[3,{"id":"x"},{"id":"","theme":"abyss"},'"$(t twilight abyss 18:00 23:00)"','"$(t twilight day-two 01:00 02:00)"']}' '30 21:00')"
sched "$l"; fresh; at '2026-12-30 18:00'; eng schedule tick; a=$(cat "$C/scheme"); at '2026-12-30 20:00'; eng schedule tick; a+=" $(cat "$C/scheme")"; at '2026-12-30 22:00'; eng schedule tick; a+=" $(cat "$C/scheme")"
at '2026-12-30 23:00'; eng schedule tick; is "an evening of four themes" "abyss day-two abyss day-one" "$a $(cat "$C/scheme")"
at '2026-12-30 21:00'; fresh day-two; eng switch sunrise; is "a pairing waits, whatever the time is called" 'day-two on on|[true,"games: kept day-two"]' "$(now)|$(jq -c '[.skipped,.error]' "$K/last-run.json")"
eng pick day-two; is "its theme in its hours is no new day theme" day-one "$(cat "$C/day-scheme")"
sched "$(list "$(t games day-two 20:00 22:00 | jq -c '.wake = true')")"; fresh; echo off >"$C/lights"; at '2026-12-30 20:00'
eng schedule tick; is "any of them can turn the lights on" "day-two on on|lights on day-two" "$(now)|$(did)"
sched "$both"; fresh; at '2026-12-30 08:00'; eng schedule morning off >/dev/null; is "switching one off leaves the case alone, and says who has the hour" "day-one day true" "$(cat "$C/scheme") $(sj '.schedule | "\(.period) \(.handled)"' | tr -d '"')"
sched "$both"; fresh sunrise

# ---- with the sun
# What NOAA's fuller formula gives for these. A PC in one of these time zones knows its city.
sun() {   # sun <zone> <day> <sunrise> <sunset>: within three minutes of it, on the shortest and the longest days too
  local a b
  read -r a b < <(TZ=$1; export TZ; at "$2 12:00"; rm -f "$K/place.json"; eng status --json | jq -r '.sun | "\(.sunrise) \(.sunset)"')
  is "the sun: ${1#*/}, $2" near "$(jq -rn --arg a "$a" --arg b "$b" --arg x "$3" --arg y "$4" 'def m: split(":") | (.[0] | tonumber) * 60 + (.[1] | tonumber);
    if (($a | m) - ($x | m) | fabs) <= 3 and (($b | m) - ($y | m) | fabs) <= 3 then "near" else "\($a) \($b), not \($x) \($y)" end')"
}
sun Europe/Oslo 2026-06-21 03:54 22:44; sun Europe/Oslo 2026-12-30 09:19 15:20; sun Europe/Oslo 2026-03-29 06:52 19:53; sun Africa/Nairobi 2026-03-20 06:37 18:43
sun Australia/Sydney 2026-12-21 05:41 20:05; sun America/New_York 2026-11-01 06:26 16:52; sun Pacific/Kiritimati 2026-04-01 06:29 18:37
rm -f "$C/schedule.json" "$K/place.json"; fresh; at '2026-12-30 12:00'
where() { jq -c '[.place.name, .place.from]'; }
is "where it is: the city of the time zone, and reading that writes nothing" '["Oslo","zone"] no' "$(sj .sun | where) $([[ -e $K/place.json ]] && echo yes || echo no)"
is "an older name of a time zone" '["Kolkata","zone"]' "$(TZ=Asia/Calcutta eng schedule place --json | where)"
is "a time zone of no city" 'null' "$(TZ=UTC eng schedule place --json | jq -c .place)"
is "... then the sun is no help before it is told where" "1 1 no" "$(TZ=UTC eng schedule add twilight --theme abyss --from sunset >/dev/null; echo $?) $(TZ=UTC eng schedule add twilight --theme abyss --from 18:00 --to sunset+90 >/dev/null; echo $?) $([[ -e $C/schedule.json ]] && echo yes || echo no)"
is "... and a twilight goes by the clock" '["18:00","20:00",null]' "$(TZ=UTC eng schedule add twilight --theme abyss --json | jq -c '[.start,.end,.start_sun]')"; rm "$C/schedule.json"
weather=$H/.local/state/omarchy/settings/weather.json; mkdir -p "${weather%/*}"
echo '{"name":"Tromsø","latitude":69.65,"longitude":18.96,"country":"NO"}' >"$weather"
is "the place of Omarchy's weather comes first" '["Tromsø","omarchy"]' "$(eng schedule place --json | where)"
is "... and there the sun stays down in December" 'null null' "$(sj .sun.sunrise) $(sj .sun.sunset)"
is "what the person says comes before that" '["Bergen","own"]' "$(eng schedule place '60.39, 5.32' --name Bergen --json | where)"
is "a city of the system's list, however it is written" '["Mexico City","own"]' "$(eng schedule place "mexico city" --json | where)"
is "status --json says the name, and never where that is" '{"name":"Mexico City","from":"own"} 0' "$(sj .sun.place) $(eng status --json | grep -c '19\.4')"
was=$(cat "$C/schedule.json")
is "no such places: nothing written" "1 1 1 1 same" "$(for a in Atlantis 91,10 10,181 "--name Oslo"; do eng schedule place $a >/dev/null; echo $?; done | paste -sd' ') $([[ $(cat "$C/schedule.json") == "$was" ]] && echo same)"
is "auto: as before" '["Tromsø","omarchy"] {"v":2,"times":[]}' "$(eng schedule place auto --json | where) $(jq -c . "$C/schedule.json" | sed 's/^{}$/{"v":2,"times":[]}/')"
echo '{"name":"Malibu"}' >"$weather"; is "a name without coordinates is no place" '["Oslo","zone"]' "$(eng schedule place --json | where)"; rm "$weather"

rm -f "$C/schedule.json" "$K/place.json"
rules() { jq -c '[.start,.end,.start_sun,.end_sun]'; }
is "a new twilight comes with the sunset" '["15:19","17:19","sunset","sunset+120"]' "$(eng schedule add twilight --theme abyss --json | rules)"
is "... on another day at another hour, by itself" '["22:44","00:44"]' "$(at '2026-06-21 12:00'; sj '.schedule.times[0] | [.start,.end]')"
at '2026-12-30 12:00'
is "--from alone: the end goes along with the sun" '["09:04","11:04","sunrise-15","sunrise+105"]' "$(eng schedule add morning --theme sunrise --json >/dev/null; eng schedule morning set --from sunrise-15 --json | rules)"
is "--to alone: the beginning stays with it" '["09:04","11:30","sunrise-15",null]' "$(eng schedule morning set --to 11:30 --json | rules)"
is "a night that ends as the sun rises" '["23:00","09:19",null,"sunrise"]' "$(eng schedule add night --theme day-two --to sunrise --json | rules)"
eng schedule morning remove >/dev/null
is "... and a morning after it begins there" '["09:19","11:19","sunrise","sunrise+120"]' "$(eng schedule add morning --theme sunrise --json | rules)"
is "--from alone, and it ends by the sun for itself: that stays" '["22:00","09:19",null,"sunrise"]' "$(eng schedule add Late --theme day-one --from 23:00 --to sunrise >/dev/null; eng schedule late set --from 22:00 --json | rules)"; eng schedule late remove >/dev/null
is "back to the clock" '["07:00","09:00",null,null]' "$(eng schedule morning set --from 07:00 --to 09:00 --json | rules)"
eng schedule morning set --from sunrise --to sunrise+120 >/dev/null
was=$(jq -c '.times[] | select(.id == "morning") | del(.theme,.enabled)' "$C/schedule.json")
at '2026-06-21 12:00'; eng schedule morning set --theme day-one >/dev/null; eng schedule morning off >/dev/null; eng schedule twilight on >/dev/null
is "another theme, or off: its rules and the day they were chosen on stay" "$was" "$(jq -c '.times[] | select(.id == "morning") | del(.theme,.enabled)' "$C/schedule.json")"
is "removed: the answer has the rules, to put it back" '["sunrise","sunrise+120"]' "$(eng schedule morning remove --json | jq -c '.removed | [.start_sun,.end_sun]')"
is "in words" "twilight: enabled, 22:44-00:44 (sunset to sunset+120) -> abyss" "$(eng schedule | head -1)"
was=$(cat "$C/schedule.json")
while read -r a b c d; do
  eng schedule twilight set "$a" "$b" ${c:+"$c" "$d"} >/dev/null; rc=$?
  is "refused, and nothing written: $a $b $c $d" "1 same" "$rc $([[ $(cat "$C/schedule.json") == "$was" ]] && echo same || echo changed)"
done <<'A'
--from sunrize
--from sunset+
--to sunset+721
--from sunset+1h
--from sunrise --to sunrise
A
at '2026-12-30 12:00'
sun_t() { printf '{"id":"%s","theme":"%s","start":"%s","end":"%s","start_sun":%s,"end_sun":%s,"enabled":true}' "$1" "$2" "$3" "$4" "${5:-null}" "${6:-null}"; }
l=$(list "$(sun_t early sunrise 05:30 07:00 '"sunrise"')")
at '2026-06-21 12:00'; sched "$l"; is "from sunrise to 07:00, in summer" '["03:54","07:00",true]' "$(sj '.schedule.times[0] | [.start,.end,.today]')"
at '2026-12-30 08:00'; is "... in winter it has no hours: not nearly the whole day" '["09:19","07:00",false,"day"]' "$(sj '.schedule | [(.times[0] | .start,.end,.today), .period]')"
is "... and says so" "1" "$(eng schedule | grep -c 'sunrise to 07:00: no hours today')"
sched '{"times":[{"id":"dusk","theme":"abyss","start":"sunset-30","end":"21:00","enabled":true}]}'
is "a rule written where the hour goes" '["14:49","21:00","sunset-30"]' "$(sj '.schedule.times[0] | [.start,.end,.start_sun]')"
is "where nobody knows the place, its hours of the clock can change, and a rule it has stays" '["18:00","22:00","sunset-30"] 1' "$(jq '.times[0].start = "18:00" | .times[0].start_sun = "sunset-30"' "$C/schedule.json" >"$H/x" && cp "$H/x" "$C/schedule.json"; TZ=UTC eng schedule dusk set --from sunset-30 --to 22:00 --json | jq -c '[.start,.end,.start_sun]') $(TZ=UTC eng schedule dusk set --from sunset-30 --to sunset+90 >/dev/null; echo $?)"
sched '{"times":[{"id":"dusk","theme":"abyss","start":"sunset-30","end":"21:00","enabled":true}]}'
eng schedule place 78,16 >/dev/null; is "no sunrise that day: the hours it was chosen with" '["17:30","21:00",true]' "$(sj '.schedule.times[0] | [.start,.end,.today]')"

# It begins some minutes earlier or later each day, and is one boundary all the same.
eve=$(list "$(sun_t twilight abyss 18:00 20:00 '"sunset"' '"sunset+120"')")
sched "$eve"; fresh; at '2026-12-30 15:18'; eng schedule tick; a=$(cat "$C/scheme"); at '2026-12-30 15:19'; eng schedule tick
is "it comes on as the sun sets" "day-one abyss lights on abyss" "$a $(cat "$C/scheme") $(did)"
at '2026-12-30 17:20'; eng schedule tick; is "... and goes after its two hours" "day-one" "$(cat "$C/scheme")"; did >/dev/null
echo sunrise >"$C/scheme"
for t in '2026-12-30 23:59' '2026-12-31 00:00' '2026-12-31 00:01' '2026-12-31 12:00'; do at "$t"; eng schedule tick; done
is "a theme that was put on in the evening is still there after midnight" "sunrise|" "$(cat "$C/scheme")|$(did)"
at '2026-12-31 15:21'; eng schedule tick; is "... until the sun sets again" "abyss" "$(cat "$C/scheme")"; did >/dev/null
echo sunrise >"$C/scheme"; b=$(cat "$K/schedule-boundary"); at '2026-12-31 16:00'; echo '{"name":"Drammen","latitude":59.74,"longitude":10.2}' >"$weather"; eng schedule tick
is "another town near by: the same evening, some minutes later, and nothing is put on" "sunrise||moved" "$(cat "$C/scheme")|$(did)|$([[ $(cat "$K/schedule-boundary") != "$b" ]] && echo moved)"
rm "$weather"; at '2026-12-31 16:01'; eng schedule tick; is "... the timer keeps where it is" '["Oslo","zone"]' "$(where <<<"{\"place\":$(cat "$K/place.json")}")"
sched "$both"; fresh sunrise; at '2026-12-30 08:00'

# ---- in words, and in the lists
out=$(eng schedule)
is "schedule: the night, the morning, whose hours it is and what comes next" 5 "$(grep -cE '^(schedule: enabled, night 23:00-07:00 -> abyss|morning: enabled, 07:00-09:00 -> sunrise, and turns the lights on|now: morning \(.*|next boundary: 2026-12-30 09:00|day theme: day-one; active: sunrise; lights: on)$' <<<"$out")"
eng schedule add "Game night" --theme sunrise >/dev/null
is "... one of your own by its id and its name" 1 "$(eng schedule | grep -c '^game-night "Game night": enabled, 20:00-22:00 -> sunrise$')"
is "... and it answers to either, however it is written" "21:00|0|1" "$(eng schedule "GAME night" set --from 21:00 --json | jq -r .start)|$(eng schedule Morning >/dev/null; echo $?)|$(eng schedule Midday remove >/dev/null; echo $?)"
is "themes --json: the times a theme is for" '[["night"],["morning","game-night"]]' "$(eng themes --json | jq -c '[.[] | select(.times != []) | .times]')"
is "themes --json: which is which" '["abyss","sunrise"]' "$(eng themes --json | jq -c '[(.[] | select(.night) | .name), (.[] | select(.morning) | .name)]')"

echo "$pass passed, $fail failed"
if (( fail )); then echo "--- what the engine said:"; tail -20 "$root/stderr.log"; fi
exit $((fail > 0))
