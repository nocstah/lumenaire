# shellcheck shell=bash
# lib/pc-lights/notify.sh — sourced by bin/lumenaire; not executable on its own.
#
# A word on the desktop when something goes wrong and nobody is looking: a
# change that didn't go through, a lianli-daemon that gave up, coolant that is
# too warm, a screen whose video won't start again. The app says all of that in
# its window, and nothing runs while that is closed; the engine's timer does.
#
#   $NOTICES  {v: 1, enabled, coolant}: what the person chose. Without it they
#             are on, and coolant counts as hot from 45 °C (json.sh, NOTICES_V19_JQ)
#   $NOTICED  {v: 1, run: {key, at}, daemon: true, coolant: {since, told, at}}:
#             what was told, so that nothing is told every minute
NOTICES=$STATE_DIR/notices.json
NOTICED=$CACHE/noticed.json
NOTICES_RUN_AGAIN=600       # seconds before the same failure is told again
NOTICES_HOT_FOR=45          # … that the coolant is over the limit first: two looks, a minute apart
NOTICES_HOT_AGAIN=1800      # … before it is told again, once it was 3 °C under the limit

notices_get() { jq -nc --rawfile n <(cat "$NOTICES" 2>/dev/null || true) "$NOTICES_V19_JQ"' {v: 1} + notices($n)'; }

notices_cmd() {   # notices_cmd [--json] | on | off | coolant <30-60>|off
  local usage="usage: pc-lights notices [--json] | on | off | coolant <30-60>|off" json='' new='' a=()
  for new in "$@"; do if [[ $new == --json ]]; then json=1; else a+=("$new"); fi; done
  new=''
  case ${#a[@]}:${a[0]:-} in
    0:) ;;
    1:on) new='.enabled = true' ;;
    1:off) new='.enabled = false' ;;
    2:coolant)
      if [[ ${a[1]} == off ]]; then new='.coolant = null'
      elif [[ ${a[1]} =~ ^[0-9]{2}$ ]] && (( a[1] >= 30 && a[1] <= 60 )); then new=".coolant = ${a[1]}"
      else die "the coolant's limit is a whole number of °C from 30 to 60, or off"; fi ;;
    *) die "$usage" ;;
  esac
  if [[ -n $new ]]; then
    mkdir -p "$STATE_DIR"
    notices_get | jq -c "$new" >"$TMP/notices.json"
    put_json "$NOTICES" <"$TMP/notices.json"
  fi
  if [[ -n $json ]]; then notices_get; return; fi
  notices_get | jq -r '"notices on the desktop: \(if .enabled then "on" else "off" end)",
    "coolant counts as hot: \(if .coolant then "from \(.coolant) °C" else "never" end)"'
}

# Whoever runs the engine with another HOME than their own (a test, a second
# setup) gets no message on the desktop of the person at the PC. PCL_NOTIFY is
# the program that takes them instead: <urgency> <headline> <text>.
notices_send() {   # notices_send <normal|critical> <headline> <text>
  if [[ -n ${PCL_NOTIFY:-} ]]; then "$PCL_NOTIFY" "$@" || true; return 0; fi
  [[ $HOME == "$(getent passwd "$(id -u)" 2>/dev/null | cut -d: -f6)" ]] || return 0
  if command -v omarchy-notification-send >/dev/null 2>&1; then
    timeout 5 omarchy-notification-send --app-name Lumenaire -i lumenaire -u "$1" "$2" "$3" --exec "$(readlink -f "$0")" app >/dev/null 2>&1 || true
  elif command -v notify-send >/dev/null 2>&1; then
    timeout 5 notify-send -a Lumenaire -i lumenaire -u "$1" -- "$2" "$3" >/dev/null 2>&1 || true
  fi
}

# Does a window of the app show it already? Its server knows how many there are.
notices_window() {
  local n
  # shellcheck disable=SC2016 # the inner bash's own
  n=$(timeout 3 bash -c 'exec 3<>"/dev/tcp/127.0.0.1/$0" && printf "GET /api/hello HTTP/1.0\r\nHost: 127.0.0.1:%s\r\n\r\n" "$0" >&3 && cat <&3' \
    "${LUMENAIRE_APP_PORT:-5192}" 2>/dev/null | tail -n1 | jq -r 'select(.app == "lumenaire") | .windows' 2>/dev/null) || true
  [[ ${n:-0} =~ ^[1-9] ]]
}

notices_name() {   # sakura-moonrise -> Sakura Moonrise, as the app writes it
  local w out='' words
  IFS='-_' read -ra words <<<"${1#omarchy-}"
  for w in "${words[@]}"; do [[ -z $w ]] || out+=" ${w^}"; done
  echo "${out# }"
}

# The change that this run made and that failed (bin/lumenaire on_exit). In a
# terminal its own message is on screen; stopped from outside is nobody's fault.
notices_run() {   # notices_run <exit code>
  local rc=$1 what why='' key
  [[ $rc != 0 && ! $rc =~ ^(129|130|143)$ && ! -t 2 ]] || return 0
  [[ $(notices_get | jq -r .enabled) == true ]] || return 0
  case $RUN_OP:$RUN_TARGET in
    pick:* | switch:* | scheme:* | schedule-tick:*) what="$(notices_name "$RUN_THEME") didn't go on the case" ;;
    on:all | off:all) what="The lights and screens didn't turn $RUN_OP" ;;
    on:* | off:*) what="The ${RUN_TARGET:-lights} didn't turn $RUN_OP" ;;
    schedule-set:*) what="The night theme didn't turn $RUN_TARGET" ;;
    morning-set:*) what="The morning theme didn't turn $RUN_TARGET" ;;
    time-set:*) what="$(notices_name "${RUN_TARGET% *}") didn't turn ${RUN_TARGET##* }" ;;
    clips-next:*) what="The next video didn't come on" ;;
    apply-openrgb:*) what="Some lights didn't come on" ;;
    detect:*) what="Looking for your lights didn't finish" ;;
    *) what="A change to the lights didn't go through" ;;
  esac
  key="$RUN_OP $RUN_TARGET $RUN_THEME $RUN_ERR"
  if jq -e --arg k "$key" --argjson now "$EPOCHSECONDS" --argjson w "$NOTICES_RUN_AGAIN" \
    '.run.key == $k and $now - .run.at < $w' "$NOTICED" >/dev/null 2>&1; then return 0; fi
  if notices_window; then return 0; fi
  # Only a reason in plain words: the rest waits in the app and the log.
  if [[ -n $RUN_ERR && ${#RUN_ERR} -le 160 && ! $RUN_ERR =~ [/\{\}\<\>]|exited\ with|pc-lights|lumenaire|jq ]]; then why=${RUN_ERR%.}; why="${why^}."; fi
  notices_send normal "$what" "${why:-Open Lumenaire to see why, and to try again.}"
  notices_keep "$(jq -nc --arg k "$key" --argjson now "$EPOCHSECONDS" '{run: {key: $k, at: $now}}')"
}
notices_keep() {   # notices_keep <object>: into $NOTICED, beside what is there
  jq -nc --rawfile w <(cat "$NOTICED" 2>/dev/null || true) --argjson n "$1" '((try ($w | fromjson | objects) catch null) // {}) + {v: 1} + $n' | put_json "$NOTICED"
}

# What the next look has to know, and what to tell now: the state on the first
# line, then "daemon" and "coolant <°C>" when it is time for them.
# shellcheck disable=SC2016 # jq, not shell
NOTICES_LOOK_JQ='
  ((try ($was | fromjson | objects) catch null) // {}) as $w | ($w.coolant // {}) as $h
  | ($unit == "failed" and $w.daemon != true) as $down
  | (if $temp == null or $limit == null then {at: $h.at}
     elif $temp >= $limit then
       if $h.told then $h
       elif $h.since == null then {since: $now, at: $h.at}
       elif $now - $h.since >= $for and $now - ($h.at // 0) >= $again then {since: $h.since, told: true, at: $now}
       else $h end
     elif $h.told and $temp > $limit - 3 then $h
     else {at: $h.at} end | with_entries(select(.value != null))) as $c
  | ({v: 1, run: $w.run, daemon: ($down or ($w.daemon == true and $unit != "active")),
      coolant: $c} | with_entries(select(.value != null and .value != false and .value != {})) | tojson),
    (if $down then "daemon" else empty end),
    (if $c.told and ($h.told | not) then "coolant \($temp | round)" else empty end)'
notices_tick() {   # once a minute, from the schedule's timer
  local set limit unit='' temp='' was='' line first=1
  set=$(notices_get)
  if [[ $(jq -r .enabled <<<"$set") != true ]]; then rm -f "$NOTICED"; return 0; fi
  limit=$(jq -r '.coolant' <<<"$set")
  # With no coolant to measure and no screen that was looked at already, nobody
  # is asked anything: a timer that runs every minute starts no program in vain.
  if [[ ! -e $TMP/telemetry.json ]]; then
    [[ $limit != null ]] && jq -e '.sensors.coolant' "$(profile_file)" >/dev/null 2>&1 || return 0
  fi
  # A daemon that answers is alive. Only of one that doesn't is systemd asked.
  temp=$(daemon_telemetry | jq -r 'select(.status == "ok") | [.data.coolant_temps | objects | .[] | numbers] | max' 2>/dev/null) || temp=
  if [[ -n $temp ]]; then unit=active; else unit=$(systemctl --user show -P ActiveState lianli-daemon 2>/dev/null) || unit=; fi
  was=$(cat "$NOTICED" 2>/dev/null) || was=
  while IFS= read -r line; do
    if [[ -n $first ]]; then
      first=
      if [[ $line != "$was" && ( -n $was || $line != '{"v":1}' ) ]]; then put_json "$NOTICED" <<<"$line"; fi
      continue
    fi
    case $line in
      daemon)
        log "notice: lianli-daemon has failed"
        notices_send normal "The Lian Li daemon has stopped" "The fans, cables and screens don't change until it runs again." ;;
      coolant*)
        log "notice: the coolant is ${line#* } °C, over the limit of $limit °C"
        notices_send critical "The coolant is ${line#* } °C" "That is over your limit of $limit °C. Have a look at the pump and the fans." ;;
    esac
  done < <(jq -nr --arg was "$was" --arg unit "$unit" --argjson temp "${temp:-null}" --argjson limit "$limit" --argjson now "$EPOCHSECONDS" \
    --argjson for "$NOTICES_HOT_FOR" --argjson again "$NOTICES_HOT_AGAIN" "$NOTICES_LOOK_JQ")
}

# A screen whose video stands still after the last try (backend-lianli.sh).
notices_screens() {   # notices_screens <their names>
  [[ $(notices_get | jq -r .enabled) == true ]] || return 0
  notices_send normal "A screen's video has stopped" "$1. It didn't start again by itself. Put the theme on again to start it."
}
