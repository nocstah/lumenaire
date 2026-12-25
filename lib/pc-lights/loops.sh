# lib/pc-lights/loops.sh — the moving light on Lian Li devices: paint it, send it, and bring it back
#
# Sourced by bin/pc-lights right after its globals and traps, before the
# PCL_TEST_OVERRIDES hook (portability plan §11). It only defines functions
# and constants; nothing runs at source time. Globals it reads (CFG, CACHE,
# STATE_DIR, TMP, ...) and helpers (log, put_text, ...) live in bin/pc-lights;
# the daemon calls in backend-lianli.sh.
#
# Public: lianli_paint lianli_loops_apply lianli_loops_missed lianli_loops_tick
#         lianli_loops_stale lianli_loops_replay loops_play loops_playing;
#         constant LOOPS_DIR; state PAINT_STILL LOOPS_NEXT LOOPS_ERR
# The whole engine is checked from bin/pc-lights; checked alone, a module
# can't see the globals it shares with the core, hence the disables.
# shellcheck shell=bash disable=SC2034,SC2153,SC2154,SC2016
#
# How it works (docs/BACKENDS.md "Moving light"): effects.py draws a theme's
# gradients and effects LED by LED. Their first picture goes into the daemon's
# config like any other colour, so the case never stands dark or wrong when
# the rest fails. The loops follow as SetRgbFrames, which the daemon does not
# save. So whatever makes it draw the saved picture again (a restart, the end
# of a heat alert, a device that came or went, waking from sleep) stops them,
# and the per-minute tick sends them once more.
#
# The record of the look on the case, $CACHE/loops/, made in a temp folder and
# swapped in:
#   index.json recipes.json still.json loop-<n>.json   what effects.py painted
#   state.json {v: 1, theme, eff_sha, effect, daemon_start, sent_at, playing,
#               failed: [{role, reason}], loops: [{file, device_id, role, ok,
#               reason, again}], undrawn: [{role, reason}], tries, retry_at}
#     effect: null when the parts show different ones. daemon_start: lianli-
#     daemon's ActiveEnterTimestampMonotonic when they were sent; 0 = they are
#     owed (not sent yet, or something else has been on the case since).
#     again: worth another try. "status --json" lights_scene is read from here.
#     With "kept": false it is alone here: there was no room for the loops.
#   checked    the time up to which the tick has read the daemon's journal

LOOPS_DIR=$CACHE/loops
# What the last lianli_paint left: the pictures for LIANLI_RGB_JQ (/dev/null:
# nothing is painted), and why it could not draw them ("" = it could).
PAINT_STILL=/dev/null
LOOPS_ERR=
# The folder with the loops the config being applied goes with ("" = none).
LOOPS_NEXT=
# Seconds a new daemon gets to find the wireless devices before the loops go
# out again, and how old a line in its journal must be: the redraw it tells of
# follows within a second or two, and would wipe a loop sent in between.
LOOPS_SETTLE=30
LOOPS_EVENT_AGE=10

# ---- painting ------------------------------------------------------------------
# lianli_paint <eff or ""> <out-dir>: draw what <eff> paints (its "_paint"), from
# $TMP/caps.json and $TMP/bind.json. Sets PAINT_STILL and LOOPS_NEXT. A theme
# without moving light or gradients starts nothing. A failure costs the look
# its motion, never the apply: every painted role has a plain colour too.
lianli_paint() {
  local eff=$1 out=$2
  PAINT_STILL=/dev/null LOOPS_NEXT='' LOOPS_ERR=''
  rm -rf "$out"
  [[ -n $eff && $(<"$eff") == *'"_paint"'* ]] || return 0
  if ! python3 -I "$PCL_LIB/effects.py" paint "$eff" "$TMP/caps.json" "$TMP/bind.json" "$out" 2>"$TMP/paint.err"; then
    LOOPS_ERR=$(tail -n1 "$TMP/paint.err" | sed 's/^pc-lights: //')
    log "could not draw the gradients and the moving light (${LOOPS_ERR:-no message}); the parts show one plain colour"
    LOOPS_ERR="it could not be drawn"
    rm -rf "$out"; mkdir -p "$out"
    echo '[]' >"$out/index.json"; echo '{}' >"$out/recipes.json"; echo '{}' >"$out/still.json"
    if jq -e '[._paint[][] | select(.kind == "loop")] | length > 0' "$eff" >/dev/null 2>&1; then LOOPS_NEXT=$out; fi
    return 0
  fi
  PAINT_STILL=$out/still.json
  if [[ -f $out/loop-0.json ]]; then LOOPS_NEXT=$out; fi
}

# ---- sending -------------------------------------------------------------------
# loop_reason: LIVE_ERR in plain words, without the device's address.
loop_reason() {
  case $LIVE_ERR in
    transport) echo "lianli-daemon did not answer" ;;
    *"thermal alert"*) echo "a heat alert has the lights" ;;
    *"disable RGB sync"*) echo "its lighting is synced with other devices in the Lian Li app" ;;
    *exceeds*) echo "the device has too little room for it" ;;
    *"does not match device layout"* | *"layout changed"*) echo "the device has changed; put the theme on again" ;;
    # (what the daemon also says of a device it can't see: effects.py paints none
    # that could not play a loop)
    *"not support software RGB"* | *"not found"* | *unavailable*) echo "the device is not there" ;;
    *) sed -E 's/^RGB frames error: //; s/(wireless|hid):[^ ,;]+/the device/g' <<<"$LIVE_ERR" ;;
  esac
}

# loops_play <dir> <file...>: each loop to its device, one after another. The
# daemon answers once it has packed a loop and queued it; the radio takes about
# half a second more per device, in its own time. A loop a device has no room for
# is drawn again, coarser, until it fits. Never fails; one line per loop in
# $TMP/loops.tsv: <file> <1|0> <again 1|0> <reason>. A heat alert, or a daemon
# that is gone, stops the round: the rest would hear the same.
# loops_go_on: an override point, asked before each loop (the preview, when a
# newer edit has made the rest pointless); no = the rest get no line.
loops_go_on() { return 0; }
loops_play() {
  local dir=$1 f why='' again stop=
  shift
  : >"$TMP/loops.tsv"
  for f in "$@"; do
    loops_go_on || return 0
    if [[ -z $stop ]]; then
      why='' again=1
      until daemon_guarded "$dir/$f"; do
        if [[ $LIVE_ERR == *exceeds* ]] && python3 -I "$PCL_LIB/effects.py" smaller "$dir/$f" 2>/dev/null; then continue; fi
        why=$(loop_reason)
        case $LIVE_ERR in
          transport | *"thermal alert"*) stop=1 ;;
          *exceeds* | *"does not match device layout"* | *"frame count"*) again=0 ;;
        esac
        break
      done
    fi
    printf '%s\t%s\t%s\t%s\n' "$f" "$([[ -z $why ]] && echo 1 || echo 0)" "$again" "$why" >>"$TMP/loops.tsv"
  done
}

# loops_daemon: "<ActiveState> <ActiveEnterTimestampMonotonic> <since when, epoch>".
# The second changes with every start of the daemon, whoever started it.
loops_daemon() {
  systemctl --user show lianli-daemon --timestamp=unix -p ActiveState -p ActiveEnterTimestampMonotonic -p ActiveEnterTimestamp 2>/dev/null |
    awk -F= '{v[$1] = $2} END {sub(/^@/, "", v["ActiveEnterTimestamp"])
      print (v["ActiveState"] ? v["ActiveState"] : "unknown"), v["ActiveEnterTimestampMonotonic"] + 0, v["ActiveEnterTimestamp"] + 0}' || echo "unknown 0 0"
}

# loops_note <dir> [<epoch>]: put $TMP/loops.tsv into <dir>/state.json. Loops it
# has no line for keep what the record says. <epoch>: this round was for all of
# them, begun then: the record now belongs to the daemon that runs, and its
# journal counts from there. Each round that leaves some behind waits
# twice as long for the next, from a minute to a quarter of an hour; a heat
# alert is asked about every minute, since it can end any time.
loops_note() {
  local st start
  read -r st start _ < <(loops_daemon)
  jq -c --rawfile r "$TMP/loops.tsv" --argjson start "${start:-0}" --argjson now "$EPOCHSECONDS" --arg all "${2:-}" '
    ([$r | split("\n")[] | select(length > 0) | split("\t")
      | {key: .[0], value: {ok: (.[1] == "1"), again: (.[1] == "0" and .[2] == "1"), reason: (.[3] | if . == "" then null else . end)}}]
     | from_entries) as $r
    | .loops |= map(. + ($r[.file] // {}))
    | .playing = ([.loops[] | select(.ok)] | length)
    | .failed = ([.loops[] | select(.ok | not) | {role, reason}] + (.undrawn // []))
    | (if $all != "" then .daemon_start = $start else . end) | .sent_at = $now
    | (if any(.loops[]; .again) then (.tries // 0) + 1 else 0 end) as $n | .tries = $n
    | .retry_at = (if $n == 0 then null
        elif any(.loops[]; .again and .reason == "a heat alert has the lights") then $now + 50
        else $now + ([50 * ([$n, 6] | min | . - 1 | exp2), 900] | min) end)' "$1/state.json" >"$1/state.json.tmp" 2>/dev/null &&
    [[ -s $1/state.json.tmp ]] && mv -f "$1/state.json.tmp" "$1/state.json"
  if [[ -n ${2:-} ]]; then put_text "$1/checked" "$2"; fi
}
# loops_failed <dir>: "; <n> did not take it (<reason>: <role>, <role>; ...)" or nothing.
loops_failed() {
  jq -r 'if (.failed | length) == 0 then "" else "; \(.failed | length) did not take it ("
    + ([.failed | group_by(.reason)[] | "\(.[0].reason): \([.[] | .role // "a device"] | unique | join(", "))"] | join("; ")) + ")" end' "$1/state.json" 2>/dev/null || true
}

# ---- after an apply ------------------------------------------------------------
# lianli_loops_apply [restarted]: the look just written is on its way to the
# case: send the loops that go with it (LOOPS_NEXT) and keep them as the record;
# for a look without any, stop the old ones and drop the record. "restarted":
# the daemon was, so nothing old plays any more. Never fails the apply.
lianli_loops_apply() {
  local restarted=${1:-} new=$LOOPS_NEXT stage=$CACHE/loops.$$.new dir=$LOOPS_DIR files=() t0 eff
  LOOPS_NEXT=
  [[ -n $new || -d $LOOPS_DIR ]] || return 0
  if [[ -z $restarted ]]; then loops_stop_old "$new" || true; fi
  # That look is off the case now, so its record goes, whatever comes after.
  rm -rf "$LOOPS_DIR" "$CACHE"/loops.*.new
  [[ -n $new ]] || return 0
  progress "moving light"
  eff=$(scheme_file)
  # Written before the first one is sent, as owed: if this run dies halfway,
  # the tick finishes it. The journal counts from a little before (LOOPS_EVENT_AGE).
  t0=$((EPOCHSECONDS - 3))
  put_text "$new/checked" "$t0"
  jq -nc --arg theme "$(theme_name)" --arg sha "$(sha256sum <"$eff" | cut -c1-64)" --arg err "$LOOPS_ERR" \
    --slurpfile e "$eff" --slurpfile i "$new/index.json" --slurpfile r "$new/recipes.json" --slurpfile b "$TMP/bind.json" '
    [$e[0]._paint | to_entries[] | select(.key != "ram") | .key as $role | .value[] | select(.kind == "loop") | {role: $role, effect}] as $moving
    | ([$moving[] | .effect] | unique) as $names
    | ([$b[0][].role | strings] - [$r[0][].role]) as $without
    | ([$moving[] | {role, reason: (if $err != "" then $err elif .role | IN($without[]) then "this device can\u0027t play moving light" else empty end)}]
       | unique) as $undrawn
    | {v: 1, theme: $theme, eff_sha: $sha, effect: (if ($names | length) == 1 then $names[0] else null end),
       daemon_start: 0, sent_at: null, playing: 0, failed: $undrawn, undrawn: $undrawn, tries: 0, retry_at: null,
       loops: [$i[0][] | {file, device_id, role: ($r[0][.file].role // null), ok: false, reason: null, again: true}]}' \
    >"$new/state.json" || { log "moving light: could not write its record; the still picture stays"; return 0; }
  # Without room for the loops they are sent all the same. They play until
  # lianli-daemon next draws the saved picture; nothing can bring them back then.
  if ! { cp -R "$new" "$stage" && mv "$stage" "$LOOPS_DIR"; } 2>/dev/null; then
    rm -rf "$stage"; dir=$new
    log "moving light: could not keep the loops in $CACHE (is the disk full?), so they can't be brought back after a restart of lianli-daemon"
  fi
  mapfile -t files < <(jq -r '.[].file' "$dir/index.json")
  if (( ${#files[@]} )); then
    daemon_settled || true
    loops_play "$dir" "${files[@]}"
  else : >"$TMP/loops.tsv"; fi
  loops_note "$dir" "$t0"
  # What plays is still told, by the few bytes the status needs.
  if [[ $dir != "$LOOPS_DIR" ]]; then
    { mkdir -p "$LOOPS_DIR" && jq -c '.kept = false | .retry_at = null' "$dir/state.json" | put_json "$LOOPS_DIR/state.json"; } 2>/dev/null || true
  fi
  log "moving light: $(jq .playing "$dir/state.json") device(s)$(loops_failed "$dir")"
}

# loops_stop_old <new dir or "">: a device goes from a loop to a still look. When
# its saved entry changed, the daemon draws the new one. When it is the same (a
# gradient that is also the loop's first picture), it sees nothing to do and
# the loop would play on: send that device its colours.
loops_stop_old() {
  [[ -s $LOOPS_DIR/state.json && -s $TMP/work-config.json ]] || return 0
  jq -c --slurpfile old "$LOOPS_DIR/state.json" --slurpfile was "$TMP/built-from.json" \
    --slurpfile new <(cat "$1/index.json" 2>/dev/null || echo '[]') '
    def shows: [(.regions // []), (.zones[]? | [.zone_index, .effect.mode, .effect.colors])];
    ([$old[0].loops[].device_id] - [$new[0][].device_id]) as $ended
    | ([$was[0].rgb.devices[]? | {key: .device_id, value: shows}] | from_entries) as $was
    | [.rgb.devices[]? | select(.device_id | IN($ended[])) | select($was[.device_id] == shows)]' "$TMP/work-config.json" >"$TMP/loops-ended.json"
  lianli_effect_requests "$TMP/loops-ended.json" /dev/null >"$TMP/loops-ended.jsonl"
  [[ -s $TMP/loops-ended.jsonl ]] || return 0
  daemon_guarded_batch "$TMP/loops-ended.jsonl" "$TMP/loops-ended.out" || log "moving light: could not stop the old one ($LIVE_ERR)"
}

# lianli_loops_missed: the config went out again for devices that missed their
# lighting (RUN_MISSED), and drew their still picture: their loops once more.
lianli_loops_missed() {
  local files=()
  [[ -f $LOOPS_DIR/state.json && ${#RUN_MISSED[@]} -gt 0 ]] || return 0
  mapfile -t files < <(jq -r '.[] | select(.device_id | ltrimstr("wireless:") | IN($ARGS.positional[])) | .file' \
    "$LOOPS_DIR/index.json" --args "${RUN_MISSED[@]}")
  (( ${#files[@]} )) || return 0
  daemon_settled || true
  loops_play "$LOOPS_DIR" "${files[@]}"
  loops_note "$LOOPS_DIR"
}

# ---- bringing them back --------------------------------------------------------
# lianli_loops_stale: something else is on the case; the next tick sends the
# record again, unless an apply replaces it first.
lianli_loops_stale() {
  [[ -f $LOOPS_DIR/state.json ]] || return 0
  jq -c '.daemon_start = 0' "$LOOPS_DIR/state.json" | put_json "$LOOPS_DIR/state.json" || true
}

# loops_playing <dir>: {device_id: sha of its loop} for what the record says
# plays, one JSON object (the preview compares a draft's loops with it).
loops_playing() {
  [[ -s $1/state.json ]] || { echo '{}'; return 0; }
  (cd "$1" && sha256sum loop-*.json 2>/dev/null) | jq -Rnc --slurpfile s "$1/state.json" '
    ([inputs | {key: .[66:], value: .[:64]}] | from_entries) as $sha
    | if $s[0].daemon_start == 0 then {} else [$s[0].loops[] | select(.ok) | {(.device_id): $sha[.file]}] | add // {} end' || echo '{}'
}

# ours($still): whether a device's saved lighting ({regions, zones}) is still the
# picture its loop starts from. If not, someone has given it another colour in
# the Lian Li app since, and it is left alone.
LOOPS_OURS_JQ='def ours($still): .device_id as $d | (((.regions // []) | length) == 0) and ([.zones[]?.effect | {mode, colors}]
  == [$still[$d].zones[]? | {mode: "Direct", colors: .}]);'
# loops_mark <jq filter over a loop: its reason when it doesn't play, or empty>
# [jq args...]: note in the record what stands still though nothing was sent.
loops_mark() {
  local f=$1; shift
  jq -c "$@" "$LOOPS_OURS_JQ"' .loops |= map(. + ((('"$f"') | {ok: false, reason: .}) // {}))
    | .playing = ([.loops[] | select(.ok)] | length) | .failed = ([.loops[] | select(.ok | not) | {role, reason}] + (.undrawn // []))' \
    "$LOOPS_DIR/state.json" | put_json "$LOOPS_DIR/state.json" || true
}

# lianli_loops_replay <all|failed> <why> [ids.json]: send recorded loops again;
# <ids.json> (a list of device ids) keeps it to those.
lianli_loops_replay() {
  local which=$1 why=$2 ids=${3:-/dev/null} files=() t0 before after n
  [[ -f $LOOPS_DIR/state.json && -s $LOOPS_DIR/still.json && -f $CFG_LIVE ]] || return 0
  t0=$((EPOCHSECONDS - 3))
  before=$(loops_failed "$LOOPS_DIR")
  jq -r --arg which "$which" --slurpfile st "$LOOPS_DIR/still.json" --slurpfile c "$CFG_LIVE" --slurpfile ids "$ids" "$LOOPS_OURS_JQ"'
    ([$c[0].rgb.devices[]? | {key: .device_id, value: .}] | from_entries) as $dev
    | .loops[] | select($which == "all" or .again) | select(.device_id as $d | $ids == [] or ($ids[0] | index($d)) != null)
    | ({device_id} + $dev[.device_id] | ours($st[0])) as $ours
    | "\(.file)\t\(if $ours then "" else "0\t0\tits lighting was changed elsewhere" end)"' "$LOOPS_DIR/state.json" >"$TMP/loops-pick.tsv" || return 0
  [[ -s $TMP/loops-pick.tsv ]] || return 0
  mapfile -t files < <(awk -F'\t' '$2 == "" {print $1}' "$TMP/loops-pick.tsv")
  : >"$TMP/loops.tsv"
  if (( ${#files[@]} )); then loops_play "$LOOPS_DIR" "${files[@]}"; fi
  n=$(awk -F'\t' '$2 == 1' "$TMP/loops.tsv" | wc -l)
  awk -F'\t' '$2 != ""' "$TMP/loops-pick.tsv" >>"$TMP/loops.tsv"
  if [[ $which == all && $ids == /dev/null ]]; then loops_note "$LOOPS_DIR" "$t0"; else loops_note "$LOOPS_DIR"; fi
  after=$(loops_failed "$LOOPS_DIR")
  # A device that stays away is told once, not every minute.
  if (( n > 0 )) || [[ $after != "$before" ]]; then log "moving light: sent again to $n device(s) ($why)$after"; fi
}

# What in lianli-daemon's journal means it has drawn the saved picture over the
# loops (lian-li-linux 1.2.5; docs/BACKENDS.md). A wireless device that only
# lost power for a moment gets its loop back from the daemon itself.
# The first is what silences them: an alert has begun, and its end brings them back.
LOOPS_LOST_RE='Thermal alert active|Thermal alert cleared|Wireless device count changed|Wireless links active|Wired device set changed|Retrying [0-9]+ device\(s\) that failed to open|Device state re-applied after resume'

# lianli_loops_tick: every minute, and at login (the lock is held). Costs
# nothing, not even a process, when the look on the case has no loops.
lianli_loops_tick() {
  local st start since was retry checked now=$EPOCHSECONDS upto lost
  [[ -f $LOOPS_DIR/state.json ]] || return 0
  [[ $(lights_state) == on ]] || return 0
  # A preview shows something else; when it ends, it brings them back.
  if preview_open; then return 0; fi
  read -r was retry < <(jq -r '"\(.daemon_start // 0) \(.retry_at // 0)"' "$LOOPS_DIR/state.json" 2>/dev/null) || return 0
  read -r st start since < <(loops_daemon)
  [[ $st == active ]] || return 0
  if [[ $start != "$was" ]]; then
    (( now - since >= LOOPS_SETTLE )) || return 0
    lianli_loops_replay all "$([[ $was == 0 ]] && echo "they were still owed" || echo "lianli-daemon had started again")"
    return 0
  fi
  checked=0
  if [[ -r $LOOPS_DIR/checked ]]; then read -r checked <"$LOOPS_DIR/checked" || true; fi
  [[ $checked =~ ^[0-9]+$ ]] || checked=0
  upto=$((now - LOOPS_EVENT_AGE))
  if (( upto > checked )); then
    # Not further back than a day, should the PC have been off the tick that long.
    if (( checked < now - 86400 )); then checked=$((now - 86400)); fi
    lost=$(journalctl --user -u lianli-daemon --since "@$checked" --until "@$upto" -o cat --no-pager 2>/dev/null |
      grep -oE "$LOOPS_LOST_RE" | tail -n1) || lost=
    put_text "$LOOPS_DIR/checked" "$upto"
    if [[ $lost == "Thermal alert active" ]]; then loops_mark '"a heat alert has the lights"'; return 0; fi
    if [[ -n $lost ]]; then lianli_loops_replay all "lianli-daemon: $lost"; return 0; fi
  fi
  # The config was written since: a light set in the Lian Li app plays no more.
  if [[ $CFG_LIVE -nt $LOOPS_DIR/state.json && -s $LOOPS_DIR/still.json ]]; then
    loops_mark '.device_id as $d | first(
        ($c[0].rgb.merge_lighting? | objects | select(.enabled) | .device_order[]? | select(. == $d) | "its lighting is synced with other devices in the Lian Li app"),
        ($c[0].rgb.devices[]? | select(.device_id == $d) | select(ours($st[0]) | not) | "its lighting was changed elsewhere"))' \
      --slurpfile c "$CFG_LIVE" --slurpfile st "$LOOPS_DIR/still.json"
  fi
  if (( retry > 0 && now >= retry )); then lianli_loops_replay failed "tried again"; fi
}
