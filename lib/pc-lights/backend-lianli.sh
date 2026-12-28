# lib/pc-lights/backend-lianli.sh — the Lian Li backend (lian-li-linux daemon config, live writes, restarts)
#
# Sourced by bin/pc-lights right after its globals and traps, before the
# PCL_TEST_OVERRIDES hook (portability plan §11). It only defines functions
# and constants; nothing runs at source time. Globals it reads (CFG, CACHE,
# STATE_DIR, THEME_DIR, TMP, ...) and helpers (die, log, progress, put_json,
# nul_jq, ...) live in bin/pc-lights.
#
# Owner: WP4 (backends)
# Public: be_lianli_{probe,detect,validate,build,render,apply,screens,kinds} be_lianli_bind
#         lianli_lights lianli_screens write_lianli_rgb screens_config fetch_caps build_lianli apply_live_or_restart apply_lianli live_install daemon_call daemon_guarded push_lcd_brightness nudge_new_image_lcds usb_serial_map thermal_alert_json apply_scheme_screens follow_usb_moves rewrite_config start_daemon_checked daemon_stop daemon_start missed_devices
#         lianli_screens_tick lianli_screens_named (a stopped video); constant SCREENS_STOPPED;
#         lianli_effect_plan lianli_effect_requests lianli_screen_plan daemon_guarded_batch daemon_guard_json (the theme preview);
#         daemon_settled (the daemon has worked off what it was sent); the moving light is in loops.sh;
#         constants rgb_jq brightness_jq LIANLI_RGB_JQ LIANLI_EFFECT_REQ_JQ DAEMON_BATCH_TIMEOUT; state LIVE_ERR SCREENS_RESET
# The whole engine is checked from bin/pc-lights; checked alone, a module
# can't see the globals it shares with the core, hence the disables.
# shellcheck shell=bash disable=SC2034,SC2153,SC2154

daemon_stop() { DAEMON_STOPPED=1; systemctl --user stop lianli-daemon; }
daemon_start() { systemctl --user start lianli-daemon; DAEMON_STOPPED=; }

# Colour hex -> [r,g,b] for the daemon config (u8 each). Accepts a leading
# '#', like the OpenRGB side; anything but 6 hex digits is an error, never a
# negative or >255 byte (the daemon rejects the whole file on one bad byte).
rgb_jq='def rgb: (if type == "string" then ltrimstr("#") else "" end) as $h
  | if ($h | test("^[0-9a-fA-F]{6}$")) then
      [$h[0:2], $h[2:4], $h[4:6]] | map(ascii_downcase | explode
        | map(if . >= 97 then . - 87 else . - 48 end) | .[0] * 16 + .[1])
    else error("bad colour \(tojson) (want 6 hex digits)") end;'

daemon_call() {
  printf '%s\n' "$1" | timeout 5 socat - "UNIX-CONNECT:$SOCK"
}

# What the daemon measures now, asked once a run: two of the minute's looks want it.
daemon_telemetry() {
  if [[ ! -s $TMP/telemetry.json ]]; then daemon_call '{"method":"GetTelemetry"}' >"$TMP/telemetry.json" 2>/dev/null || true; fi
  cat "$TMP/telemetry.json"
}

# ---- live writes (no daemon restart) -------------------------------------
# The daemon refuses writes unless wrapped in {"method":"Guarded"} with a
# guard copied from GetDaemonInfo: {client_version: <daemon version>,
# protocol_version, instance_id}. It is a compatibility stamp, not a secret
# (lianli-shared daemon.rs WriteGuard); instance_id changes on every daemon
# restart, so it is read fresh for each write. Requests travel via files, never
# as an argument: a whole config or a light loop (400 KB) is too big for one.
#
# daemon_wrap <guard> <request file>: the guarded request, in $TMP/guarded.json.
# The daemon reads one line per request, and a line break in JSON is only ever
# layout, so the request goes in as it is, without them.
daemon_wrap() {
  { printf '{"method":"Guarded","params":{"guard":%s,"request":' "$1"; tr -d '\n' <"$2"; printf '}}\n'; } >"$TMP/guarded.json"
}
LIVE_ERR=
daemon_guarded() {
  local req=$1 guard resp
  LIVE_ERR=
  guard=$(daemon_guard_json) || { LIVE_ERR=transport; return 1; }
  daemon_wrap "$guard" "$req"
  # -t: after sending, keep waiting up to 60 s for the reply (default 0.5 s).
  resp=$(timeout 90 socat -t 60 - "UNIX-CONNECT:$SOCK" <"$TMP/guarded.json" 2>/dev/null) || { LIVE_ERR=transport; return 1; }
  if jq -e '.status == "ok"' <<<"$resp" >/dev/null 2>&1; then return 0; fi
  LIVE_ERR=$(jq -r '.message // "no reply"' <<<"$resp" 2>/dev/null || echo "unreadable reply")
  return 1
}

# ---- batched live writes (the theme preview, plan §1.5) ---------------------
# daemon_guard_json: the write guard from one GetDaemonInfo, compact, or 1.
daemon_guard_json() {
  local info
  info=$(daemon_call '{"method":"GetDaemonInfo"}' 2>/dev/null) || return 1
  jq -ce 'select(.status == "ok" and (.data.capabilities | index("guarded_writes")))
    | .data | {client_version: .version, protocol_version, instance_id}' <<<"$info" 2>/dev/null
}

# daemon_guarded_batch <requests.jsonl> <results.jsonl>: send every request
# (one JSON object a line) guarded, reading the guard once for the whole batch
# and once more if the daemon refuses it or doesn't answer (it restarted in
# between: a new instance_id). No journal wait, no re-send, never a daemon
# restart: a request that fails is reported and the rest still go. One result
# line per request, in order: {i, method, device_id, zone, ok, error}.
# Returns 1 with LIVE_ERR=transport when the guard can't be read (nothing was
# sent), else 0 however many requests failed.
DAEMON_BATCH_TIMEOUT=10
daemon_guarded_batch() {
  local reqs=$1 out=$2 guard f resp i=0 reread="" d=$TMP/gb files=()
  LIVE_ERR=
  : >"$out"
  rm -rf "$d"; mkdir -p "$d"
  grep -v '^[[:space:]]*$' "$reqs" 2>/dev/null | split -l 1 -a 5 - "$d/r" || true
  for f in "$d"/r*; do [[ -f $f ]] && files+=("$f"); done
  (( ${#files[@]} )) || return 0
  guard=$(daemon_guard_json) || { LIVE_ERR=transport; return 1; }
  : >"$TMP/gb-raw.tsv"
  for f in "${files[@]}"; do
    while :; do
      daemon_wrap "$guard" "$f"
      resp=$(timeout "$DAEMON_BATCH_TIMEOUT" socat -t 5 - "UNIX-CONNECT:$SOCK" <"$TMP/guarded.json" 2>/dev/null | head -n1) || resp=
      if [[ -z $reread && $resp != *'"status":"ok"'* ]] &&
         { [[ -z $resp ]] || jq -e '.message // "" | test("authori|guard|instance"; "i")' <<<"$resp" >/dev/null 2>&1; }; then
        reread=1
        guard=$(daemon_guard_json) || { LIVE_ERR=transport; return 1; }
        continue
      fi
      break
    done
    printf '%s\t%s\n' "$i" "${resp:-null}" >>"$TMP/gb-raw.tsv"
    i=$((i + 1))
  done
  jq -nc --rawfile raw "$TMP/gb-raw.tsv" --slurpfile q <(cat "${files[@]}") '
    [$raw | split("\n")[] | select(length > 0) | split("\t") | (try (.[1:] | join("\t") | fromjson) catch null)] as $r
    | range(0; $q | length) as $i | $q[$i] as $req | ($r[$i] // null) as $resp
    | {i: $i, method: $req.method, device_id: ($req.params.device_id // null), zone: ($req.params.zone // null),
       ok: (($resp | objects | .status) == "ok"),
       error: (if ($resp | objects | .status) == "ok" then null
               else (($resp | objects | .message) // "no reply from lianli-daemon") end)}' >"$out"
}

# daemon_settled: wait until the daemon has worked off every config it was sent.
# It answers a SetConfig (or SetLcdMedia) at once and applies it later, from
# its main loop, so whatever is sent straight after can be painted over by the
# saved look. Brightness goes through that same queue and is answered from the
# loop itself: asked for a screen there is not, it changes nothing and comes
# back once all before it is done. 1 = it never answered (busy for 20 s, or gone).
DAEMON_SETTLE_TRIES=5
daemon_settled() {
  local n
  echo '{"method":"SetLcdBrightness","params":{"device_id":"lumenaire:nothing","brightness":100}}' >"$TMP/req-settle.json"
  for (( n = 0; n < DAEMON_SETTLE_TRIES; n++ )); do
    daemon_guarded "$TMP/req-settle.json" && return 0
    # "expired" and "not confirmed": the loop was busy for 3-4 s. Ask again.
    [[ $LIVE_ERR =~ expired|"not confirmed" ]] || break
  done
  [[ $LIVE_ERR == *"not found"* ]]
}

# Send the built scratch config (and template file) to the running daemon.
# Templates first, so a screen's new template_id already exists when the
# config arrives. Returns 1 with LIVE_ERR=transport when the daemon can't be
# reached or refuses the guard (caller falls back to a restart); any other
# refusal is the daemon rejecting the content, which a restart wouldn't fix.
live_install() {
  if [[ -f $TMP/work-tpl.json ]] && ! cmp -s "$TMP/work-tpl.json" "$TMP/built-from-tpl.json"; then
    jq -c '{method: "SetLcdTemplates", params: {templates: .templates}}' "$TMP/work-tpl.json" >"$TMP/req-tpl.json"
    daemon_guarded "$TMP/req-tpl.json" || return 1
  fi
  jq -c '{method: "SetConfig", params: {config: .}}' "$TMP/work-config.json" >"$TMP/req-cfg.json"
  daemon_guarded "$TMP/req-cfg.json"
}

# The wireless MACs a daemon journal excerpt says missed their lighting
# ("Failed to apply RGB config for wireless:<mac>: ..."), for last-run.json.
missed_devices() {
  mapfile -t RUN_MISSED < <(grep 'Failed to apply RGB config' <<<"$1" |
    grep -oE 'wireless:([0-9a-f]{2}:){5}[0-9a-f]{2}' | cut -d: -f2- | sort -u)
}

# Live apply with a restart fallback. $1 = lights|screens, rest = builder.
# A wireless device that misses its lighting (weak RF) gets the config sent
# again rather than a daemon restart.
# A live config reload saves each screen's brightness but never sends it to
# the panel (2026-09-25: "off screens" left all 7 at full brightness while the
# daemon's own GetConfig said 0), so send SetLcdBrightness ourselves: once right
# after the reload, and once more after the streams restart (about 2 s apart, up
# to ~5 s), in case a panel re-init resets it.
# Only to a screen that needs it: each of these makes the daemon stop a video
# and begin it again (2026-12-25), and a screen keeps what it had been sent
# before. Three starts in seven seconds left so much of a light video waiting in
# the panel that the daemon gave up on it 30 s later. The daemon's telemetry
# says what it last sent each screen; one it says nothing about gets it.
# Best effort: a failure is logged, never fatal.
LCD_BRIGHTNESS_SETTLE=5
LCD_WAITED=1   # 0: push_lcd_brightness had nothing to send, so it didn't wait either
push_lcd_brightness() {
  local n
  LCD_WAITED=0
  daemon_call '{"method":"GetTelemetry"}' >"$TMP/lcd-bri-now.json" 2>/dev/null || true
  jq -c --rawfile now "$TMP/lcd-bri-now.json" '
    ((try ($now | fromjson | .data.lcd_brightness | objects) catch null) // {}) as $b
    | .lcds[]? | select(.serial | type == "string")
    | (.brightness // 100) as $want
    | select($b[.serial] as $h | ($h | type) != "object" or $h.brightness != $want or $h.pending == true or $h.error != null)
    | {method: "SetLcdBrightness", params: {device_id: .serial, brightness: $want}}' \
    "$CFG_LIVE" >"$TMP/lcd-bri.jsonl" 2>/dev/null || return 0
  [[ -s $TMP/lcd-bri.jsonl ]] || return 0
  LCD_WAITED=1
  for n in 1 2; do
    (( n == 1 )) || sleep "$LCD_BRIGHTNESS_SETTLE"
    if ! daemon_guarded_batch "$TMP/lcd-bri.jsonl" "$TMP/lcd-bri.out"; then
      log "screen brightness: daemon unreachable ($LIVE_ERR)"; return 0
    fi
  done
  n=$(jq -s '[.[] | select(.ok | not)] | length' "$TMP/lcd-bri.out" 2>/dev/null || echo 0)
  if (( n > 0 )); then log "screen brightness: $n screen(s) refused it"; fi
  return 0
}

# A screen that goes from a video (or a live template) to a still image in a
# live reload keeps showing the old picture (2026-09-25, sakura-light →
# cyberpunk: fan LCDs 0 and 3): the daemon sends the image, then stopping the
# old H.264 stream re-initialises the panel and wipes it, and the image is
# never sent again (a video recovers on its next frame). Re-sending the same
# entry is a no-op (the daemon sees no change), so nudge each such screen:
# SetLcdMedia with the orientation turned 90°, then the real entry. Run after
# the streams settle (push_lcd_brightness waits for that, when it has anything
# to send). Best effort.
LCD_NUDGE_GAP=3
nudge_new_image_lcds() {
  local old=$TMP/built-from.json new=$TMP/work-config.json e turn f=$TMP/nudge-req.json
  [[ -s $old && -s $new ]] || return 0
  jq -c --slurpfile o "$old" '
    ([$o[0].lcds[]? | {(.serial // ""): .type}] | add // {}) as $was
    | .lcds[]? | select(.type == "image" and (.serial | type == "string")
                        and ($was[.serial] // "image") != "image")' "$new" >"$TMP/nudge.jsonl" 2>/dev/null || return 0
  if [[ -s $TMP/nudge.jsonl && $LCD_WAITED == 0 ]]; then sleep "$LCD_BRIGHTNESS_SETTLE"; fi
  while IFS= read -r e; do
    [[ -n $e ]] || continue
    for turn in 90 0; do
      jq -c --argjson t "$turn" '{method: "SetLcdMedia", params: {device_id: ("serial:" + .serial),
        config: (.orientation = (((.orientation // 0) + $t) % 360))}}' <<<"$e" >"$f"
      daemon_guarded "$f" || { log "image screen $(jq -r .serial <<<"$e"): refresh failed ($LIVE_ERR)"; continue 2; }
      if (( turn )); then sleep "$LCD_NUDGE_GAP"; fi
    done
    log "image screen $(jq -r .serial <<<"$e"): refreshed (was a video)"
  done <"$TMP/nudge.jsonl"
  return 0
}

apply_live_or_restart() {
  local what=$1 since journal try; shift
  build_lianli "$@"
  rm -f "$SCREENS_STOPPED"   # the reload begins every stopped video again
  since=$(date '+%Y-%m-%d %H:%M:%S')
  if live_install; then
    # The daemon persists a SetConfig at once, but applies it from its main
    # event loop ("Config reload triggered via IPC"). On 2026-09-24 that loop
    # hung right after a fan-controller reload (the flaky wireless device
    # reconnecting): the config was saved, never applied, and the screens kept
    # the old theme. No reload line within 25 s = wedged loop; a restart loads
    # the config the daemon already saved.
    local waited=0
    until journalctl --user -u lianli-daemon --since "$since" --no-pager 2>/dev/null |
        grep -q 'Config reload triggered via IPC'; do
      if (( waited >= 25 )); then
        log "lianli-daemon saved the config but didn't apply it within 25 s (main loop stuck); restarting it"
        RUN_FALLBACK=1; progress "restarting daemon"
        daemon_stop
        start_daemon_checked "$what"
        [[ $what != lights ]] || lianli_loops_apply restarted || true
        return 0
      fi
      sleep 1; waited=$((waited + 1))
    done
    log "applied live (no daemon restart)"
    [[ $what != lights ]] || lianli_loops_apply || true
    push_lcd_brightness
    nudge_new_image_lcds
    [[ $what == lights ]] || return 0
    # Up to two re-sends; the third pass only checks whether the last one landed.
    for try in 1 2 3; do
      sleep 12
      journal=$(journalctl --user -u lianli-daemon --since "$since" --no-pager 2>/dev/null || true)
      grep -q 'Failed to apply RGB config' <<<"$journal" || { RUN_MISSED=(); return 0; }
      missed_devices "$journal"
      (( try < 3 )) || break
      log "a device missed its lighting (try $try); sending the config again"
      progress "retrying wireless"
      since=$(date '+%Y-%m-%d %H:%M:%S')
      daemon_guarded "$TMP/req-cfg.json" || break
      lianli_loops_missed || true
    done
    log "some device may still be missing its lighting (weak RF); it keeps its previous look"
    return 0
  fi
  [[ $LIVE_ERR == transport ]] || die "lianli-daemon refused the new config: $LIVE_ERR (nothing changed)"
  log "live write unavailable; falling back to a daemon restart"
  RUN_FALLBACK=1; progress "restarting daemon"
  apply_lianli "$@"
  start_daemon_checked "$what"
  [[ $what != lights ]] || lianli_loops_apply restarted || true
}

# Replace $CFG (a scratch copy while building) with the output of a jq filter,
# refusing anything that drops the screen map, comes out empty, or holds a
# value the daemon's strict parser would reject (it then drops the whole file
# and runs every light and screen on defaults).
rewrite_config() {
  local lcds
  lcds=$(jq '.lcds | length' "$CFG")
  jq "$@" "$CFG" >"$TMP/config.json" || die "could not build the Lian Li config; nothing changed"
  [[ -s $TMP/config.json ]] || die "jq produced an empty config; nothing changed"
  jq -e --argjson n "$lcds" '(.lcds | length) == $n' "$TMP/config.json" >/dev/null ||
    die "new config lost screen entries; nothing changed"
  jq -e '
    def byte: type == "number" and . == floor and . >= 0 and . <= 255;
    ([.thermal_alert // {} | .[] | objects | .threshold, .alert_color[]?] | all(byte))
    and ([.rgb.devices[]? | (.zones[]?.effect, .regions[]?.effect) | objects
          | (.colors[]?[]?, .speed, .brightness) | select(. != null)] | all(byte))
    and ([.lcds[] | .brightness | select(. != null)] | all(byte and . <= 100))' \
    "$TMP/config.json" >/dev/null ||
    die "new config has an out-of-range colour, speed, threshold or brightness; nothing changed"
  cp "$TMP/config.json" "$CFG"
}

# Build a new config (and template file) against scratch copies while the
# daemon keeps running: "$@" is the builder (write_lianli_rgb, screens_config).
build_lianli() {
  [[ -f $CFG_LIVE ]] || die "lian-li-linux has written no config yet ($CFG_LIVE): open its app once, then try again"
  cp "$CFG_LIVE" "$TMP/built-from.json"
  if [[ -f $TPL_LIVE ]]; then cp "$TPL_LIVE" "$TMP/built-from-tpl.json"; else echo '{"templates":[]}' >"$TMP/built-from-tpl.json"; fi
  cp "$TMP/built-from.json" "$TMP/work-config.json"
  cp "$TMP/built-from-tpl.json" "$TMP/work-tpl.json"
  CFG=$TMP/work-config.json TPL_FILE=$TMP/work-tpl.json
  follow_usb_moves
  "$@"
  CFG=$CFG_LIVE TPL_FILE=$TPL_LIVE
}

# Build first, then stop the daemon and install. Every check (theme, jq,
# templates, byte ranges) has passed before the daemon goes down. If the live
# file changed between the build and the stop (the daemon rewrites serials),
# rebuild from it; the EXIT trap covers a failure there.
apply_lianli() {
  INSTALLED=
  pkill -x lianli-gui || true
  build_lianli "$@"
  daemon_stop
  if ! cmp -s "$CFG_LIVE" "$TMP/built-from.json" ||
     { [[ -f $TPL_LIVE ]] && ! cmp -s "$TPL_LIVE" "$TMP/built-from-tpl.json"; }; then
    log "Lian Li config changed while building; rebuilding"
    build_lianli "$@"
  fi
  mkdir -p "$TMP/prev"
  cp "$CFG_LIVE" "$TMP/prev/config.json"
  if [[ -f $TPL_LIVE ]]; then cp "$TPL_LIVE" "$TMP/prev/tpl.json"; fi
  cp "$CFG_LIVE" "$CFG_LIVE.bak-pc-lights"
  CFG_GOOD= INSTALLED=1
  cp "$TMP/work-config.json" "$CFG_LIVE"
  cp "$TMP/work-tpl.json" "$TPL_LIVE"
}

# Start the daemon and check it took the new config. For lights, also make
# sure every device got its lighting: a wireless device that misses discovery
# at startup is skipped and never retried, so restart (up to 3 tries) until no
# "Failed to apply RGB config" shows up. A "Failed to load config" means the
# daemon rejected the file: stop it and let the EXIT trap restore the
# previous config and start it again.
start_daemon_checked() {
  local what=${1:-lights} try since journal
  for try in 1 2 3; do
    since=$(date '+%Y-%m-%d %H:%M:%S')
    daemon_start
    if [[ $what == lights ]]; then sleep 25; else sleep 8; fi
    # Read the journal first: piped into grep -q under pipefail, a match
    # SIGPIPEs journalctl and the pipeline reads as "no failure" (this check
    # never fired before 2026-09-24).
    journal=$(journalctl --user -u lianli-daemon --since "$since" --no-pager 2>/dev/null || true)
    if grep -q 'Failed to load config' <<<"$journal"; then
      log "lianli-daemon rejected the new config: $(grep -m1 'Failed to load config' <<<"$journal" | sed 's/.*Failed to load config: //')"
      daemon_stop
      die "new Lian Li config rejected; restoring the previous one"
    fi
    CFG_GOOD=1
    [[ $what == lights ]] || return 0
    if ! grep -q 'Failed to apply RGB config' <<<"$journal"; then
      RUN_MISSED=()
      return 0
    fi
    missed_devices "$journal"
    echo "pc-lights: a device missed its lighting (try $try), restarting daemon" >&2
    daemon_stop
  done
  daemon_start
  echo "pc-lights: some device still missed its lighting after 3 tries" >&2
}

# USB serial -> the daemon's "hid:1cbe:<pid>:<usb path>" form, via sysfs. The
# daemon rewrites serials into that form, so theme entries match either.
usb_serial_map() {
  local d ser pid
  {
    for d in /sys/bus/usb/devices/*; do
      [[ -r $d/idVendor && -r $d/serial && -r $d/idProduct ]] || continue
      [[ $(<"$d/idVendor") == 1cbe ]] || continue
      ser=$(<"$d/serial") pid=$(<"$d/idProduct")
      printf '%s\t%s\t%s\n' "$ser" "$pid" "${d##*/}"
    done
  } | jq -Rsc 'split("\n") | map(select(length > 0) | split("\t") | {(.[0]): "hid:1cbe:\(.[1]):\(.[2])"}) | add // {}' >"$TMP/usbmap.json"
  echo "$TMP/usbmap.json"
}

# The daemon names a USB device hid:<vid>:<pid>:<bus>-<port>, and a reboot can
# renumber the bus (2026-11-01: 8 to 6). The old names then match nothing: every
# screen is left as it is, and each stale lighting entry costs a wait for a
# device that never comes and a "missed its lighting" retry. usb_moved($now) is
# the name in $now of the same model on the same port, when there is exactly one.
USB_MOVED_JQ='
  def usb_key: capture("^hid:(?<m>[0-9a-f]{4}:[0-9a-f]{4}):[0-9]+-(?<p>.+)$") | "\(.m):\(.p)";
  def usb_moved($now):
    . as $id
    | if type != "string" or ($now | index($id)) or (test("^hid:") | not) then $id
      else (try usb_key catch null) as $k
        | [$now[] | strings | select(($k != null) and ((try usb_key catch null) == $k))]
        | if length == 1 then .[0] else $id end
      end;'

# Rename what moved in $CFG (the build's scratch copy): the screens by the USB
# serial map, the lighting by the capabilities when fetch_caps got them. An
# entry whose new name already has one is stale: lighting drops it, and a screen
# keeps it (rewrite_config refuses to lose a screen).
follow_usb_moves() {
  local map caps=$TMP/caps.json
  map=$(usb_serial_map)
  [[ -s $caps ]] || caps=/dev/null
  rewrite_config --slurpfile m "$map" --slurpfile c "$caps" "$USB_MOVED_JQ"'
    ([($m[0] // {})[]] + [($c[0] // {}) | (.data // .) | .[]? | objects | .device_id? | strings]) as $now
    | ([.lcds[].serial]) as $lcds
    | .lcds |= map(.serial as $old | ($old | usb_moved($now)) as $new
        | if $new == $old or ($lcds | index($new)) then . else .serial = $new end)
    | if .rgb.devices then
        ([.rgb.devices[].device_id]) as $rgb
        | .rgb.devices |= map(.device_id as $old | ($old | usb_moved($now)) as $new
            | if $new == $old then . elif ($rgb | index($new)) then empty else .device_id = $new end)
      else . end'
  # By content: the daemon's file and jq's differ in layout alone.
  [[ $(jq -cS . "$CFG") == "$(jq -cS . "$TMP/built-from.json")" ]] || log "USB devices moved to another bus: following them"
}

# Screen brightness: 0 while the user has the screens off (pc-lights off
# screens wins over any theme), otherwise the theme's per-screen "brightness"
# (0-100), otherwise none (the daemon's default, 100).
brightness_jq='
  def theme_brightness($sc): if $scr == "off" then {brightness: 0}
    elif $sc.brightness != null then {brightness: $sc.brightness} else {} end;'

# lianli_template <theme folder> <file>: a theme's screen template as the
# daemon gets it: its own files by their absolute path. Fails on one the
# engine can't read; omarchy.sh asks that before it pairs with a stranger's.
# shellcheck disable=SC2016 # jq, not shell
lianli_template() {
  jq --arg root "$1" '
    def abs: if . == null or startswith("/") then . else $root + "/" + . end;
    .background.path |= abs
    | .widgets |= map(.kind.font.path |= abs
        | reduce ("numbers_font", "axis_label_font") as $f (.; if .kind[$f].path then .kind[$f].path |= abs else . end)
        | if .kind.path then .kind.path |= abs else . end)
    | del(.widgets[].kind.font | select(.path == null))' "$1/$2"
}

# Apply the theme's "screens" (media per LCD, keyed by USB serial) and
# install its "templates" into lcd_templates.json, into $CFG/$TPL_FILE (the
# scratch copies build_lianli points them at). $1 = the EFF (default: the
# active theme's). Building changes nothing live: when screens are rebuilt it
# sets SCREENS_RESET, and lianli_lights restarts the clip rotation only once
# the apply went through (render used to delete clips.json).
SCREENS_RESET=
apply_scheme_screens() {
  local sf=${1:-} root map miss
  [[ -n $sf ]] || sf=$(scheme_file)
  root=$(theme_dir)
  jq -e '.screens | length > 0' "$sf" >/dev/null 2>&1 || return 0
  map=$(usb_serial_map)
  # A theme screen with no config entry is left alone, never appended: the
  # config only knows screens by the "hid:1cbe:..." form, so a screen that is
  # off USB right now (TL fan LCDs drop off after a shutdown until
  # lianli-wake-fan-lcds wakes them) can't be matched, and an extra raw-serial
  # entry is never what the daemon wants.
  miss=$(jq -r --slurpfile m "$map" --slurpfile c "$CFG" '
    ($m[0]) as $paths | .screens[] | .serial as $ser | ($paths[$ser] // null) as $hid
    | select([$c[0].lcds[] | select(.serial == $ser or ($hid != null and .serial == $hid))] | length == 0)
    | $ser' "$sf")
  [[ -z $miss ]] || log "screen(s) not on USB or not in the config, left as they are: $(tr '\n' ' ' <<<"$miss" | sed 's/ $//')"
  rewrite_config --slurpfile s "$sf" --slurpfile m "$map" --arg root "$root" \
    --arg scr "$(screens_state)" "$brightness_jq"'
    def abs: if . == null or startswith("/") then . else $root + "/" + . end;
    ($m[0]) as $paths
    | reduce ($s[0].screens[]) as $sc (.;
        ($sc.serial) as $ser | ($paths[$ser] // null) as $hid
        | ([.lcds[] | select(.serial == $ser or ($hid != null and .serial == $hid))] | first) as $old
        | ($sc | with_entries(select(.key | startswith("_") | not))
            | {serial: ($hid // $ser), type, path: (.path | abs), orientation, template_id: (.template_id // null)}
            + theme_brightness($sc)) as $new
        | if $old then .lcds |= map(if . == $old then (($old | del(.brightness)) + $new) else . end)
          else . end)'
  local t tf=$TPL_FILE
  [[ -f $tf ]] || echo '{"templates":[]}' >"$tf"
  while IFS= read -r t; do
    [[ -n $t ]] || continue
    [[ -f $root/$t ]] || die "theme template $root/$t not found"
    lianli_template "$root" "$t" >"$TMP/newtpl.json"
    jq --slurpfile n "$TMP/newtpl.json" '.templates = ([.templates[] | select(.id != $n[0].id)] + $n)' "$tf" >"$TMP/tpl.json"
    [[ -s $TMP/tpl.json ]] || die "template merge produced an empty file"
    cp "$TMP/tpl.json" "$tf"
  done < <(jq -r '.templates[]?' "$sf")
  # Every screen is back on its "path": the clip rotation starts over (after the apply).
  SCREENS_RESET=1
}

# screens_back <eff>: for "undo". $SCREENS_BACK is what bin/lumenaire kept
# before the change (before.json): every screen <eff> does not set itself gets
# its entry back, unless the file it showed is gone, and with it a template
# that was replaced since.
screens_back() {
  local map p
  map=$(usb_serial_map)
  while IFS= read -r p; do
    if [[ -n $p && ! -f $p ]]; then printf '%s\n' "$p"; fi
  done < <(jq -r '.lcds[]? | objects | .path | strings' "$SCREENS_BACK") | jq -R . | jq -s . >"$TMP/back-gone.json"
  jq --slurpfile s "$1" --slurpfile m "$map" --slurpfile gone "$TMP/back-gone.json" --slurpfile c "$CFG" "$USB_MOVED_JQ"'
    ([$c[0].lcds[].serial]) as $now | ($m[0] // {}) as $paths
    | ([$s[0].screens[]? | .serial | ., ($paths[.] // empty)]) as $own
    | .screens as $was
    | [.lcds[]? | objects | select(.serial | type == "string") | .serial |= usb_moved($now)
       | select((.serial as $i | $own | index($i)) == null)
       | select(.path == null or ((.path as $p | $gone[0] | index($p)) == null))
       | if $was == "off" then del(.brightness) else . end]' "$SCREENS_BACK" >"$TMP/back.json" || return 0
  rewrite_config --slurpfile b "$TMP/back.json" --arg scr "$(screens_state)" '
    (reduce $b[0][] as $o ({}; .[$o.serial] = $o)) as $was
    | .lcds |= map(if $was[.serial] then $was[.serial] + (if $scr == "off" then {brightness: 0} else {} end) else . end)'
  [[ -f $TPL_FILE ]] || echo '{"templates":[]}' >"$TPL_FILE"
  jq --slurpfile b "$TMP/back.json" --slurpfile k "$SCREENS_BACK" '
    ([$b[0][] | .template_id | strings]) as $ids
    | ([($k[0].templates // [])[] | objects | select(.id as $i | $ids | index($i))]) as $t
    | .templates = ([(.templates // [])[] | select(.id as $i | ($t | map(.id) | index($i)) == null)] + $t)' "$TPL_FILE" >"$TMP/tpl.json"
  if [[ -s $TMP/tpl.json ]]; then cp "$TMP/tpl.json" "$TPL_FILE"; fi
}

# Heat warning: the daemon's thermal_alert repaints all Lian Li gear one colour
# while the CPU or GPU is over its threshold (it fills every LED of every zone,
# so unlike TL Static it needs no per-fan colours). Global defaults in
# alerts.json, per-theme "alert" overrides colour/thresholds. Off = dark means
# dark, so the alert is disabled while the lights are off.
thermal_alert_json() {
  local state=$1 sf=${2:-} af=$STATE_DIR/alerts.json g='{}'
  # "on" runs validate_theme first, which refuses a broken alerts.json; "off"
  # only needs .enabled, so a broken file must not block going dark.
  if [[ -f $af ]]; then
    if jq -e 'type == "object"' "$af" >/dev/null 2>&1; then g=$(cat "$af")
    else log "$af is not a JSON object; using the built-in alert defaults"; fi
  fi
  jq -n --arg state "$state" --argjson g "$g" \
    --argjson t "$( [[ -n $sf ]] && jq '.alert // {}' "$sf" || echo '{}')" "$rgb_jq"'
    # u8 in the daemon: whole degrees, clamped to 0-255. ("enabled": false must
    # stay false: the jq alternative operator would turn it into the default.)
    def deg: if type == "number" then floor | if . < 0 then 0 elif . > 255 then 255 else . end
             else error("bad alert threshold \(tojson)") end;
    def src($k; $def):
      {enabled: ($state == "on" and $g.enabled != false and $g[$k].enabled != false),
       threshold: ($t[$k].threshold // $g[$k].threshold // $def | deg),
       alert_color: ($t[$k].color // $t.color // $g[$k].color // $g.color // "ff0000" | rgb)};
    {cpu: src("cpu"; 90), gpu: src("gpu"; 85)}'
}

# Wait (up to 60 s) until every device the config already knows shows up in
# GetRgbCapabilities: a flaky wireless device can be missing from one query.
fetch_caps() {
  local tries=${1:-12} want have i
  want=$(jq '[.rgb.devices[]?.device_id] | length' "$CFG")
  for i in $(seq 1 "$tries"); do
    daemon_call '{"method":"GetRgbCapabilities"}' >"$TMP/caps.json" || true
    have=$(jq --slurpfile cfg "$CFG" "$USB_MOVED_JQ"'[(.data // .)[].device_id] as $ids
      | [$cfg[0].rgb.devices[]?.device_id | usb_moved($ids) | select(. as $d | $ids | index($d))] | length' "$TMP/caps.json" 2>/dev/null || echo 0)
    [[ $have -ge $want ]] && break
    (( i < tries )) && sleep 5
  done
  jq -e '(.data // .) | length > 0' "$TMP/caps.json" >/dev/null 2>&1 ||
    die "daemon returned no RGB devices"
  [[ $have -ge $want ]] || echo "pc-lights: $((want - have)) known device(s) still missing, keeping their old entries" >&2
}

# ---- binding: daemon device_id -> profile role (plan §5) ---------------------------
# be_lianli_bind writes $TMP/bind.json: {device_id: {key, role, managed, effect}}
# for every device the daemon reports that a profile device matches, tried in
# this order: the wireless MAC, the LCD's USB serial (via sysfs), the HID
# serial, the last seen device_id (seen_id, or match.device_id), then the
# family when both the daemon and the profile have exactly one of it. The
# role is the first profile role naming that device key; effect is the effect
# class the role drives (fan, strimer, ring; null = by device name, as before).
# No profile: {} and no daemon call at all, which is the legacy path exactly.
be_lianli_bind() {
  local pf map
  echo '{}' >"$TMP/bind.json"
  pf=$(be_profile) || return 0
  daemon_call '{"method":"ListDevices"}' >"$TMP/list.json" 2>/dev/null || echo '{}' >"$TMP/list.json"
  jq -e . "$TMP/list.json" >/dev/null 2>&1 || echo '{}' >"$TMP/list.json"
  map=$(usb_serial_map)
  jq -n --slurpfile p "$pf" --slurpfile l "$TMP/list.json" --slurpfile c "$TMP/caps.json" --slurpfile m "$map" '
    def arr: if type == "array" then . else [] end;
    $p[0] as $P
    | ($l[0] | (.data // .) | arr) as $L
    | ($c[0] | (.data // .) | arr) as $C
    | ($m[0] // {}) as $usb
    | ([$L[] | {key: .device_id, value: .}] | from_entries) as $ld
    | [$P.devices // {} | to_entries[] | select(.value.backend == "lianli")] as $D
    # The first role that names a device key wins (from_entries keeps the last).
    | ([$P.roles // {} | to_entries[] | .key as $r | .value | objects
        | (.managed != false) as $mg | ([.device] + (.devices // []))[] | strings
        | {key: ., value: {role: $r, managed: $mg}}] | reverse | from_entries) as $rk
    | def famcount($f): [$L[] | select(.family == $f)] | length;
      def pfamcount($f): [$D[] | select(.value.match.family == $f)] | length;
      def keyof($id):
        ($ld[$id] // {}) as $dev
        | first(
            ($D[] | select(.value.match.mac != null and $id == "wireless:" + .value.match.mac) | .key),
            ($D[] | select(.value.match.usb_serial != null and $usb[.value.match.usb_serial] == $id) | .key),
            ($D[] | select(.value.match.serial != null and $dev.serial != null
                           and ($id | startswith("wireless:") | not) and $dev.serial == .value.match.serial) | .key),
            ($D[] | select(.value.seen_id == $id or .value.match.device_id == $id) | .key),
            ($D[] | select(.value.match.family != null and $dev.family == .value.match.family
                           and famcount($dev.family) == 1 and pfamcount($dev.family) == 1) | .key)
          ) // null;
      def effect($r):
        if $r == null then null
        elif $r | test("^fans\\.") then "fan"
        elif $r | test("^strimers?\\.") then "strimer"
        elif $r | test("^pump\\.|\\.ring$") then "ring"
        else null end;
    [$C[].device_id, $L[].device_id] | unique
    | map(. as $id | keyof($id) as $k | select($k != null)
          | ($rk[$k] // {role: null, managed: true}) as $b
          | {key: $id, value: {key: $k, role: $b.role, managed: $b.managed, effect: effect($b.role)}})
    | from_entries' >"$TMP/bind.json" || die "could not bind the Lian Li devices to the profile"
  # A device the profile doesn't know gets the theme's group colours by its
  # name, as before the profile; say so (status --json reports "stale").
  local stale
  stale=$(jq -r --slurpfile b "$TMP/bind.json" '[(.data // .)[] | .device_id | select($b[0][.] == null)] | join(" ")' "$TMP/caps.json")
  [[ -z $stale ]] || log "profile stale: Lian Li device(s) not in the profile, driven by name: $stale (run pc-lights detect)"
}

# The .rgb/.thermal_alert filter write_lianli_rgb runs on the config (with
# rgb_jq in front). A constant so the theme preview (lianli_effect_plan)
# builds the very same device entries: moved here verbatim from
# write_lianli_rgb, which tests/golden/run.sh proves byte for byte. Inputs:
# $c (GetRgbCapabilities), $s (the EFF), $ta (thermal_alert), $bind
# (be_lianli_bind), $still (what effects.py painted, loops.sh; or nothing),
# $state (on|off).
#
# A role's value is a colour (or one per fan), {mode, colors, speed, direction,
# brightness} for an effect built into the device, or a painted device's
# colours LED by LED. What a built-in effect takes (how many colours, which
# directions) differs per device and even per part of it, so the daemon's own
# region_parameters decide, not a list of ours.
# shellcheck disable=SC2016 # jq, not shell
LIANLI_RGB_JQ='
    ($s[0] // {}) as $sc
    | ($bind[0] // {}) as $bind
    | ($still[0] // {}) as $still
    | (.rgb.devices // []) as $old
    | .thermal_alert = $ta[0]
    | .rgb = (.rgb // {enabled: true, openrgb_server: false, openrgb_port: 6743})
    # "RGB sync" in the Lian Li app draws one effect over the wireless lights,
    # whatever is saved for each: with it on, not even Off would reach them.
    | (if .rgb.merge_lighting.enabled? == true then .rgb.merge_lighting.enabled = false else . end)
    | .rgb.devices = [ ($c[0].data // $c[0])[]
        | (.device_name // .name // "") as $name
        | (($bind[.device_id] // {}) | if .role != null then . else {} end) as $b
        | .device_id as $id
        | if $state == "on" and $b.role == "ignore" then empty
          elif $state == "on" and $b.managed == false then ($old[] | select(.device_id == $id))
          # Painted (a gradient, or the first frame of a loop): no regions, or
          # the daemon would draw those instead.
          elif $state == "on" and $still[$id] != null then
            {device_id, mb_rgb_sync: false,
             zones: [ $still[$id].zones | to_entries[]
               | {zone_index: .key, swap_lr: false, swap_tb: false,
                  effect: {mode: "Direct", colors: .value, speed: 2, brightness: 4, disabled: false}} ]}
          else
          ($sc + ($sc._roles[$b.role // ""] // {})) as $sc
          | . as $cap
          # TL Static takes colors[fan] per fan (unfilled slots fall back to the
          # renderer defaults, which showed as green/blue fans), so fill all 4.
          # A list gives one colour per fan in the group (fan 1..4; the last one
          # repeats for fans beyond the list): e.g. a bright-to-dark column.
          | def static($hex): (if ($hex | type) == "array" then [$hex[] | rgb] else [$hex | rgb] end) as $l
              | {mode: "Static", colors: [range(0; 4) as $i | $l[[$i, ($l | length) - 1] | min]], speed: 2, brightness: 4, disabled: false};
          # What this device can do on one part of it ("All", "Top", "Segment1");
          # null: the daemon does not list that effect there.
          def takes($scope; $mode): first($cap.region_parameters[]? | select(.scope == $scope) | .effects[]? | select(.mode == $mode)) // null;
          # An effect built into the device, its colours fitted: repeated up to
          # the least it takes, cut at the most. One it has not (a theme from
          # another PC) becomes a still colour, marked for lianli_mode_notes.
          def builtin($v; $scope): takes($scope; $v.mode) as $p
            | ([$v.colors // [] | .[] | rgb] | if length == 0 then [[255, 255, 255]] else . end) as $l | ($l | length) as $n
            | def each_fan: [range(0; 4) as $i | $l[[$i, $n - 1] | min]];
              if $p == null and any($cap.region_parameters[]?; .scope == $scope) then
                {mode: "Static", colors: each_fan, speed: 2, brightness: ($v.brightness // 4), disabled: false, _no_mode: $v.mode}
              else
                {mode: $v.mode,
                 colors: (if $p == null then $l elif $p.per_fan_colors then each_fan
                          elif $n < $p.min_colors then [range(0; $p.min_colors) as $i | $l[$i % $n]]
                          else $l[:[$p.max_colors, 1] | max] end),
                 speed: ($v.speed // 2), brightness: ($v.brightness // 4),
                 direction: ($v.direction // "Clockwise" | . as $d | ($p.directions // []) as $can
                             | if ($can | length) == 0 or ($can | index($d)) then $d else $can[0] end),
                 disabled: false} end;
          def light($v; $scope): if ($v | type) == "object" then builtin($v; $scope) else static($v) end;
          # A Strimer strand by strand. All strands are written, always: the
          # daemon turns a missing one into a rainbow. A whole cable set to an
          # effect only strands have needs none of this: the daemon gives a saved
          # one to every strand itself (it does not for a preview request).
          def strands: $sc.strimers.strands | arrays // [];
          def strand_regions: [strands[]] as $l
            | [$cap.effect_regions[]? | select(startswith("Segment"))] as $seg
            | if ($l | length) == 0 then [] else
                [range(0; $seg | length) as $i | $seg[$i] as $scope
                 | {effect: (builtin($l[[$i, ($l | length) - 1] | min]; $scope) + {scope: $scope}), flip: false}] end;
          def on_effect:
            if test("Strimer") then
              (first(strands[]) // null) as $first
              | if $first != null then builtin($first; "Segment1")
                elif ($sc.strimers.colors | length) != 6
                     or (any($cap.region_parameters[]?; .scope == "All") and takes("All"; $sc.strimers.mode) == null
                         and takes("Segment1"; $sc.strimers.mode) == null) then
                  builtin($sc.strimers; if takes("All"; $sc.strimers.mode) == null and takes("Segment1"; $sc.strimers.mode) != null
                                        then "Segment1" else "All" end)
                # Six colours: what a theme has always had, and every effect takes.
                else {mode: $sc.strimers.mode, colors: [$sc.strimers.colors[] | rgb], speed: $sc.strimers.speed,
                      brightness: ($sc.strimers.brightness // 4), direction: $sc.strimers.direction, disabled: false} end
            elif test("HydroShift|Universal Screen") then light($sc.rings; "All")
            else light($sc.fans.bottom; "All")
            end;
          # The wired TL receivers are the same fans seen over USB (V1 dongle) and
          # drive no visible LEDs, so "on" leaves them to the RF path.
          def tl_regions:
            [ {effect: (light($sc.fans.top; "Top") + {scope: "Top"}), flip: false},
              {effect: (light($sc.fans.bottom; "Bottom") + {scope: "Bottom"}), flip: false} ];
          # A bound device picks its effect by role (a name on_effect maps to
          # that class); inner/outer regions go to fan roles whose device has
          # Top/Bottom scopes. Unbound: by device name, as before.
          ({fan: "fan", strimer: "Strimer", ring: "HydroShift"}[$b.effect // ""] // $name) as $ename
          | (if $b.effect == "fan" then (.effect_regions // [] | index("Top") != null)
             elif $b.effect != null then false
             else ($name | test("TL V3")) end) as $tl
          | select($state == "off" or $b.role != null or ($name | test("TL Flex LCD Controller") | not))
          | {device_id, mb_rgb_sync: false,
             zones: [ range(0; .zones | length) as $i
               | {zone_index: $i, swap_lr: false, swap_tb: false,
                  effect: (if $state == "off" then
                             {mode: "Off", colors: [[0,0,0]], speed: 2, brightness: 0, disabled: true}
                           else
                             ($ename | on_effect)
                           end)} ]}
          + (if $state != "on" then {} elif $tl then {regions: tl_regions}
             elif $ename | test("Strimer") then (strand_regions | if length > 0 then {regions: .} else {} end)
             else {} end)
          end ]
      + [ $old[] | select(.device_id as $d | [($c[0].data // $c[0])[].device_id] | index($d) | not) ]'

# lianli_rgb <state> <eff or /dev/null> <still.json or /dev/null>: that filter
# on $CFG, with $TMP/{caps,alert,bind}.json. An apply and the preview both come
# through here, so they can't differ.
lianli_rgb() {
  rewrite_config --slurpfile c "$TMP/caps.json" --slurpfile s "$2" --slurpfile ta "$TMP/alert.json" \
    --slurpfile bind "$TMP/bind.json" --slurpfile still "$3" --arg state "$1" "$rgb_jq$LIANLI_RGB_JQ"
  if grep -q '"_no_mode"' "$CFG"; then lianli_mode_notes; fi
}
# Say which effects a device hasn't got, and drop the marks.
lianli_mode_notes() {
  local line
  while IFS= read -r line; do log "$line"; done < <(jq -r --slurpfile b "$TMP/bind.json" '
    [.rgb.devices[] | (($b[0][.device_id] // {}).role // "a Lian Li device") as $who
     | (.regions[]?.effect, .zones[]?.effect) | ._no_mode | strings
     | "\($who) has no \"\(.)\" effect built in; it shows a still colour"] | unique[]' "$CFG")
  rewrite_config 'del(.rgb.devices[] | (.regions[]?, .zones[]?).effect._no_mode)'
}

# Rewrite .rgb and .thermal_alert (and, for "on", the screens and templates)
# for $state from $TMP/caps.json, into $CFG/$TPL_FILE: scratch copies, via
# build_lianli or render. $2 = the EFF (default: the active theme's).
# A device bound to a role gets the theme's value for that role:
# $sc + $sc._roles[role] (a v2-shaped partial) is what the unchanged static,
# on_effect and tl_regions below see. An unbound device (or no profile) gets
# the group values by its name, exactly as before. With "on", a managed:false
# role keeps the device's current entry, and an "ignore"d one (the wired TL
# receivers, the same fans seen over USB) is left out like the name rule
# leaves them out; "off" turns every device Off, as before.
write_lianli_rgb() {
  local state=$1 sf=
  [[ $state == on ]] && sf=${2:-$(scheme_file)}
  thermal_alert_json "$state" "$sf" >"$TMP/alert.json"
  be_lianli_bind
  lianli_paint "$sf" "$TMP/paint"
  if jq -e '.rgb.merge_lighting.enabled? == true' "$CFG" >/dev/null 2>&1; then
    log "RGB sync is on in the Lian Li app and draws over the lights; this turns it off"
  fi
  lianli_rgb "$state" "${sf:-/dev/null}" "$PAINT_STILL"
  if [[ $state == on ]]; then
    apply_scheme_screens "$sf"
    if [[ -n ${SCREENS_BACK:-} ]]; then screens_back "$sf"; fi
  fi
  return 0
}

# ---- the theme preview's Lian Li plan (plan §1.5) ----------------------------
# lianli_effect_plan <eff> <base.json> <out-devices.json> <out-requests.jsonl> [force.json] [from-config.json] [playing.json]
# The .rgb.devices "on" would write for <eff>, built exactly as
# write_lianli_rgb builds them (LIANLI_RGB_JQ, one GetRgbCapabilities, the
# profile binding) on a scratch copy of <from-config> (default CFG_LIVE),
# without the screens and with the heat alert left as it is; then the
# requests that turn <base.json> (a .rgb.devices list: what the case shows
# now) into it. Its loops are left in $TMP/pv-paint (loops.sh). <playing.json>
# {device_id: ...} names the devices that play a loop now: one that has none in
# <eff> is sent whole, since only that stops a loop. Pure: scratch files and
# read-only daemon calls.
lianli_effect_plan() {
  local eff=$1 base=$2 out=$3 reqs=$4 force=${5:-/dev/null} from=${6:-$CFG_LIVE} playing=${7:-/dev/null}
  cp "$from" "$TMP/pv-config.json"
  CFG=$TMP/pv-config.json
  fetch_caps 1
  jq -c '.thermal_alert // null' "$TMP/pv-config.json" >"$TMP/alert.json"
  be_lianli_bind
  lianli_paint "$eff" "$TMP/pv-paint"
  lianli_rgb on "$eff" "$PAINT_STILL"
  CFG=$CFG_LIVE
  jq '.rgb.devices // []' "$TMP/pv-config.json" >"$out"
  if [[ -s $playing ]]; then
    jq -nc --slurpfile f "$force" --slurpfile p "$playing" --slurpfile x <(cat "$TMP/pv-paint/index.json" 2>/dev/null || echo '[]') '
      ($f[0] // []) + (($p[0] | keys) - [$x[0][].device_id]) | unique' >"$TMP/pv-stop.json"
    force=$TMP/pv-stop.json
  fi
  lianli_effect_requests "$out" "$base" "$force" >"$reqs"
}

# lianli_effect_requests <devices.json> <base.json> [force.json]: one request a
# line for every zone or region of <devices> that differs from <base>
# (/dev/null: every one), and for every zone or region of the device ids listed
# in <force>. A device with regions (TL fans: Top/Bottom; a Strimer's strands)
# sends one SetRgbEffect per region on zone 0, the region's effect carrying its
# scope; any other device one per zone, on its zone_index; a painted zone is a
# SetRgbDirect. Regions and zones don't mix: a device that goes from one to the
# other is sent whole. The daemon saves a config with every default spelled out,
# so the two are compared that way. A Strimer set as a whole to an effect only
# its strands have gets one request per strand: the daemon spreads a saved one
# over them, but refuses it here ("unsupported whole-Strimer RGB mode").
# shellcheck disable=SC2016 # jq, not shell
LIANLI_EFFECT_REQ_JQ='
  def full: {speed: 2, brightness: 4, direction: "Clockwise", scope: "All", disabled: false} + .;
  def same($a; $b): ($a | objects | full) == ($b | objects | full);
  def regional: (.regions | type) == "array" and (.regions | length) > 0;
  def in_scope($cap; $scope; $mode): any($cap.region_parameters[]? | select(.scope == $scope) | .effects[]?; .mode == $mode);
  (($b[0] // []) | map({key: .device_id, value: .}) | from_entries) as $base
  | ([($c[0].data // $c[0] // [])[]? | {key: .device_id, value: .}] | from_entries) as $caps
  | (($f[0] // []) | map(strings)) as $force
  | ($n[0] // [])[] | . as $d | ($base[$d.device_id] // null) as $o
  | ($o == null or ($force | index($d.device_id)) != null or ($o | regional) != ($d | regional)) as $all
  | if regional then
      .regions | to_entries[]
      | select($all or ([same($o.regions[.key].effect; .value.effect)] != [true]))
      | {method: "SetRgbEffect", params: {device_id: $d.device_id, zone: 0, effect: .value.effect}}
    else
      ($d.zones // [])[] | . as $z
      | select($all or ([same(first($o.zones[]? | select(.zone_index == $z.zone_index)) | .effect; $z.effect)] != [true]))
      | if $z.effect.mode == "Direct" then
          {method: "SetRgbDirect", params: {device_id: $d.device_id, zone: $z.zone_index, colors: $z.effect.colors}}
        elif $caps[$d.device_id] | in_scope(.; "Segment1"; $z.effect.mode) and (in_scope(.; "All"; $z.effect.mode) | not) then
          $caps[$d.device_id].effect_regions[]? | select(startswith("Segment"))
          | {method: "SetRgbEffect", params: {device_id: $d.device_id, zone: $z.zone_index, effect: ($z.effect + {scope: .})}}
        else {method: "SetRgbEffect", params: {device_id: $d.device_id, zone: $z.zone_index, effect: $z.effect}} end
    end'
lianli_effect_requests() {
  # An apply and a plan have read the capabilities; a preview that ends has not.
  [[ -s $TMP/caps.json ]] || daemon_call '{"method":"GetRgbCapabilities"}' >"$TMP/caps.json" || true
  jq -nc --slurpfile n "$1" --slurpfile b "$2" --slurpfile f "${3:-/dev/null}" --slurpfile c "$TMP/caps.json" "$LIANLI_EFFECT_REQ_JQ"
}

# ---- the theme preview's screens part (screens plan §3.1) --------------------
# lianli_screen_plan <eff> <draft> <plan.json> <requests.jsonl> [state dir]
# What each screen must show for the draft's EFF, and the requests that get
# it there. Per EFF screens[] entry (keyed by USB serial):
#   - its role: the profile screen role whose device has that serial;
#   - its config entry: the CFG_LIVE .lcds[] entry whose serial is the USB
#     serial or its hid:1cbe:... form (apply_scheme_screens' match); none:
#     skipped "not-in-config" (never appended: the daemon would add a second
#     entry);
#   - its media resolved for the draft (editor_draft_abspath: the stage, then
#     the media root; absolute, never a scratch path); missing: "missing";
#     a template the daemon doesn't have (TPL_LIVE): "template-missing" (the
#     preview never installs templates);
#   - want = the saved entry (the first-touch snapshot, else CFG_LIVE's)
#     without brightness + {serial: <config serial>, type, path, orientation,
#     template_id} + the entry's brightness when it sets one;
#   - compared with what the screen shows now (the preview's last write for a
#     screen it touched, else CFG_LIVE): "media" when type, path, orientation
#     or template differ (SetLcdMedia, device_id "serial:<config serial>",
#     persisted, a config reload), else "brightness" when the brightness does
#     (SetLcdBrightness, the bare config serial, not persisted), else "none".
# A screen the session touched whose role has no entry any more gets its
# saved entry back ("restore"). <plan.json>: {screens: [{role, serial, cs,
# what, reason, restore, want}]}; <requests.jsonl>: one request a line.
# Pure: reads CFG_LIVE, TPL_LIVE, the USB serial map, the profile and the
# state dir ($CACHE/preview: saved-lcds.json, applied-lcds.json,
# touched-lcds.json); writes only its two outputs.
lianli_screen_plan() {
  local eff=$1 draft=$2 plan=$3 reqs=$4 sd=${5:-$CACHE/preview} map pf rel abs
  map=$(usb_serial_map)
  pf=$(be_profile) || pf=/dev/null
  : >"$TMP/scr-abs.tsv"
  while IFS= read -r rel; do
    [[ -n $rel ]] || continue
    if abs=$(editor_draft_abspath "$draft" "$rel" 2>/dev/null) && [[ -f $abs ]]; then printf '%s\t%s\n' "$rel" "$abs" >>"$TMP/scr-abs.tsv"; fi
  done < <(jq -r '.screens[]? | objects | .path | strings' "$eff" 2>/dev/null | sort -u)
  jq -n -L "$PCL_LIB" --slurpfile e "$eff" --slurpfile c "$CFG_LIVE" --slurpfile p "$pf" --slurpfile m "$map" \
    --slurpfile tp <(cat "$TPL_LIVE" 2>/dev/null || echo '{}') --rawfile abs "$TMP/scr-abs.tsv" \
    --slurpfile sv <(cat "$sd/saved-lcds.json" 2>/dev/null || echo '{}') \
    --slurpfile ap <(cat "$sd/applied-lcds.json" 2>/dev/null || echo '{}') \
    --slurpfile tc <(cat "$sd/touched-lcds.json" 2>/dev/null || echo '{}') '
    include "theme";
    ($p[0] // {}) as $P | ($m[0] // {}) as $usb | ($c[0].lcds // []) as $lcds
    | ([($tp[0].templates // [])[]? | .id | strings]) as $tids
    | ($abs | split("\n") | map(select(length > 0) | split("\t") | {(.[0]): .[1]}) | add // {}) as $abs
    | ($sv[0] | objects // {}) as $saved | ($ap[0] | objects // {}) as $applied | ($tc[0] | objects // {}) as $touched
    | ([screen_roles($P)[] | . as $R | (th_role_dev($P) // {}) as $dv
        | {key: ($dv.match.usb_serial // ($dv._key // "" | ltrimstr("lianli:lcd:"))), value: $R}] | from_entries) as $roleof
    | def cfg_of($ser): ($usb[$ser] // null) as $hid
        | first($lcds[] | select(.serial == $ser or ($hid != null and .serial == $hid))) // null;
      def same_media($a; $b): ($a.type == $b.type) and (($a.path // null) == ($b.path // null))
        and (($a.orientation // 0) == ($b.orientation // 0)) and (($a.template_id // null) == ($b.template_id // null));
      def cfg_of_cs($cs): first($lcds[] | select(.serial == $cs)) // null;
      def classify($want; $cs): (if $touched[$cs] != null then ($applied[$cs] // cfg_of_cs($cs)) else cfg_of_cs($cs) end) as $base
        | if $base == null or (same_media($want; $base) | not) then "media"
          elif ($want.brightness // 100) != ($base.brightness // 100) then "brightness" else "none" end;
    [ ($e[0].screens // [])[] | objects | . as $sc | ($roleof[$sc.serial] // null) as $R | cfg_of($sc.serial) as $old
      | {role: $R, serial: $sc.serial, cs: ($old.serial // null), restore: false}
      + if $old == null then {what: "skip", reason: "not-in-config", want: null}
        elif $sc.type != "custom" and $abs[$sc.path // ""] == null then {what: "skip", reason: "missing", want: null}
        elif $sc.type == "custom" and ($tids | index($sc.template_id) | not) then {what: "skip", reason: "template-missing", want: null}
        else ($old.serial) as $cs
          | ((($saved[$cs] // $old) | del(.brightness))
             + {serial: $cs, type: $sc.type, path: (if $sc.type == "custom" then null else $abs[$sc.path] end),
                orientation: $sc.orientation, template_id: ($sc.template_id // null)}
             + (if $sc.brightness != null then {brightness: $sc.brightness} else {} end)) as $want
          | {what: classify($want; $cs), reason: null, want: $want} end ] as $rows
    | ([$rows[] | .cs | strings]) as $covered
    | ($rows + [$touched | to_entries[] | select(.key as $k | $covered | index($k) | not) | .key as $cs
                | ($saved[$cs] // null) as $want | select($want != null)
                | {role: (.value.role // null), serial: null, cs: $cs, restore: true, reason: null, want: $want,
                   what: classify($want; $cs)}]) as $all
    | {screens: $all}' >"$plan" || return 1
  jq -c '.screens[] | select(.what == "media" or .what == "brightness")
    | if .what == "media" then {method: "SetLcdMedia", params: {device_id: ("serial:" + .cs), config: .want}}
      else {method: "SetLcdBrightness", params: {device_id: .cs, brightness: (.want.brightness // 100)}} end' "$plan" >"$reqs"
}

# The lights through the daemon (a thin wrapper: the contract test stubs it by
# this name). Skipped with a note when there is no Lian Li gear to drive.
lianli_lights() {
  local state=$1
  if backend_skipped lianli; then log "lianli: skipped ($(jq -r '.message // .state' <<<"${BE_STATE[lianli]}"))"; return 0; fi
  systemctl --user is-active -q lianli-daemon || die "lianli-daemon is not running"
  [[ $state == on ]] && validate_theme "$(theme_name)"
  be_lianli_apply "$state"
}

# Screen brightness only: 0 for off; back on, the theme's per-screen
# brightness, or the default for the rest.
screens_config() {
  local state=$1 sf map
  if [[ $state == off ]]; then
    rewrite_config '.lcds |= map(.brightness = 0)'
    return 0
  fi
  sf=$(scheme_file); map=$(usb_serial_map)
  rewrite_config --slurpfile s "$sf" --slurpfile m "$map" --arg scr on "$brightness_jq"'
    ($m[0]) as $paths
    | .lcds |= map(del(.brightness))
    | reduce ($s[0].screens // [] | .[]) as $sc (.;
        ($sc.serial) as $ser | ($paths[$ser] // null) as $hid
        | .lcds |= map(if .serial == $ser or ($hid != null and .serial == $hid)
                       then . + theme_brightness($sc) else . end))'
}

# lianli_screens_back <theme>: an "undo" with the lights off: only the screens.
lianli_screens_back() {
  if backend_skipped lianli; then return 0; fi
  if ! systemctl --user is-active -q lianli-daemon; then
    log "lianli-daemon is not running: the screens keep what they show"; return 0
  fi
  THEME=$1
  apply_live_or_restart screens screens_back "$(scheme_file)"
  THEME=
}

lianli_screens() {
  local state=$1
  if backend_skipped lianli; then log "lianli: skipped ($(jq -r '.message // .state' <<<"${BE_STATE[lianli]}"))"; return 0; fi
  [[ $state == on ]] && validate_theme "$(theme_name)"
  be_lianli_screens "$state"
}

# ---- a screen whose video stopped -----------------------------------------------
# lianli-daemon gives up on a video when the screen doesn't take the next piece
# within 30 s ("LCD buffer did not drain; stopping H.264 playback"), and leaves
# the last picture standing until something makes it load the media again. Its
# RetryMedia starts just the screens that stopped: no config is written, the
# others play on. So the per-minute tick asks what each screen does and sends
# one. Not at first sight: the daemon tries for half a minute itself after a
# broken transfer. Then after 2, 5, 15 and 30 minutes, and then no more, until
# all have played for ten minutes or a look is applied.
#   $SCREENS_STOPPED  {v: 1, seen, tries, next_at, screens: [{serial, error}]}
#     seen: when one last stood still; screens: those that do now ([]: all play)
SCREENS_STOPPED=$CACHE/screens-stopped.json
SCREENS_RETRY_FIRST=45
SCREENS_RETRY_WAITS=(120 300 900 1800)
SCREENS_WELL=600
lianli_screens_tick() {
  local now=$EPOCHSECONDS stopped seen=0 tries=0 next=0 were=0 told
  [[ $(screens_state) == on ]] && grep -qs '"serial"' "$CFG_LIVE" || return 0
  if preview_open; then return 0; fi
  stopped=$(daemon_telemetry | jq -ce '
    .data.media_preparation | objects | [.[] | objects | select(.state == "ready" and .runtime.stage? == "failed")
      | {serial: (.device_id // "" | sub("^serial:"; "")), error: (.last_playback_error // .runtime.fallback_reason // null)}]' 2>/dev/null) || return 0
  if [[ -f $SCREENS_STOPPED ]]; then
    read -r seen tries next were < <(jq -r '"\(.seen // 0) \(.tries // 0) \(.next_at // 0) \(.screens | length)"' "$SCREENS_STOPPED" 2>/dev/null) || true
  fi
  if [[ $stopped == "[]" ]]; then
    [[ -f $SCREENS_STOPPED ]] || return 0
    if (( now - seen >= SCREENS_WELL )); then rm -f "$SCREENS_STOPPED"
    elif (( were > 0 )); then
      log "screens: all videos play again"
      jq -c '.screens = [] | .next_at = 0' "$SCREENS_STOPPED" | put_json "$SCREENS_STOPPED"
    fi
    return 0
  fi
  if (( next == 0 )); then next=$((now + SCREENS_RETRY_FIRST))
  elif (( now >= next && tries <= ${#SCREENS_RETRY_WAITS[@]} )); then
    told=$(lianli_screens_named "$stopped")
    echo '{"method":"RetryMedia"}' >"$TMP/req-retry.json"
    if daemon_guarded "$TMP/req-retry.json"; then log "screens: a video had stopped, started again: $told"
    elif [[ $LIVE_ERR == transport ]]; then return 0
    else log "screens: a video has stopped and lianli-daemon would not start it again ($LIVE_ERR): $told"; fi
    next=$((now + ${SCREENS_RETRY_WAITS[tries]:-0})) tries=$((tries + 1))
    if (( tries > ${#SCREENS_RETRY_WAITS[@]} )); then
      log "screens: that was the last try; put the theme on again to start them once more (lumenaire pick $(active_name))"
      notices_screens "$told"
    fi
  fi
  jq -nc --argjson t "$now" --argjson n "$next" --argjson k "$tries" --argjson s "$stopped" \
    '{v: 1, seen: $t, tries: $k, next_at: $n, screens: $s}' | put_json "$SCREENS_STOPPED"
}

# lianli_screens_named <[{serial}]>: "3-fan group, screen 2; 8.8\" Universal Screen",
# by the labels in the profile, or the daemon's own names.
lianli_screens_named() {
  jq -r --slurpfile m "$(usb_serial_map)" --rawfile p <(cat "$(profile_file)" 2>/dev/null || true) '
    ((try ($p | fromjson | .roles | objects) catch null) // {}) as $r
    | ([$m[0] | to_entries[] | {key: .value, value: .key}] | from_entries) as $usb
    | [.[] | .serial as $s | ([$r[] | objects | select(.device == "lianli:lcd:\($usb[$s] // $s)") | .label // empty] | first) // $s] | join("; ")' <<<"$1"
}

# ---- the §8 interface -----------------------------------------------------------
be_lianli_kinds() { echo "fan_group strimer ring lcd"; }

# Cheap: no socket writes, no device probes. absent = lian-li-linux isn't
# installed; no-devices = the profile lists no Lian Li device; down = it is
# installed but the daemon isn't running (the callers die on that, as before).
be_lianli_probe() {
  local pf
  if ! systemctl --user is-active -q lianli-daemon 2>/dev/null &&
     ! command -v lianli-daemon >/dev/null 2>&1 && [[ ! -S $SOCK ]]; then
    echo '{"state":"absent","message":"lian-li-linux is not installed"}'; return 0
  fi
  if pf=$(be_profile) && ! jq -e '[.devices // {} | .[] | select(.backend == "lianli")] | length > 0' "$pf" >/dev/null 2>&1; then
    echo '{"state":"no-devices","message":"no Lian Li devices in the profile"}'; return 0
  fi
  if ! systemctl --user is-active -q lianli-daemon 2>/dev/null; then
    echo '{"state":"down","message":"lianli-daemon is not running"}'; return 0
  fi
  echo '{"state":"ok"}'
}

# be_lianli_detect <outdir>: <outdir>/lianli.json in the §8 shape {backend,
# state, version, devices: {key: Device}} (plus message, scanned and the
# config's screens in config_lcds), from the daemon's read-only calls
# (GetDaemonInfo, ListDevices, GetRgbCapabilities, GetConfig) and sysfs. A thin
# wrapper over detect.sh's detect_lianli, the one Lian Li scanner; it also
# leaves the raw replies beside it (ListDevices.json, usb.json, ...).
be_lianli_detect() {
  mkdir -p "$1"
  detect_lianli "$1"
}

# be_lianli_validate <eff>: the roles the profile binds must have a value the
# daemon can take, one problem per line.
be_lianli_validate() {
  local pf
  pf=$(be_profile) || return 0
  jq -r --slurpfile p "$pf" '
    . as $e
    | $p[0].roles // {} | to_entries[] | select(.value | objects | (.managed != false))
    | .key as $r
    | select($e._roles != null and ($r | test("^(fans|strimers?|pump)\\.|\\.ring$")))
    | ($e + ($e._roles[$r] // {})) as $sc
    | if ($r | test("^fans\\.")) and ($sc.fans.top == null or $sc.fans.bottom == null) then "\($r): no fan colours (fans.top/bottom)"
      elif ($r | test("^strimers?\\.")) and ([$sc.strimers | objects | (.colors, .strands | arrays)] | length) == 0
           and ($sc.strimers.mode? | type) != "string" then "\($r): no strimer effect"
      elif ($r | test("^pump\\.|\\.ring$")) and $sc.rings == null then "\($r): no ring colour"
      else empty end' "$1"
}

# be_lianli_build <state> [eff]: the new config and template file in
# $TMP/work-config.json / work-tpl.json (built from $CFG_LIVE / $TPL_LIVE,
# which stay untouched), from the capabilities read once.
be_lianli_build() {
  fetch_caps 1
  build_lianli write_lianli_rgb "$@"
}

# A painted zone's colours are told, not listed: 800 LEDs would fill the screen.
be_lianli_render() {
  local rgb=.rgb
  # shellcheck disable=SC2016 # jq, not shell
  if [[ $PAINT_STILL != /dev/null ]]; then
    rgb='def hex: map("0123456789abcdef"[(. / 16 | floor):(. / 16 | floor) + 1] + "0123456789abcdef"[(. % 16):(. % 16) + 1]) | add;
      .rgb | (.devices[].zones[].effect | select(.mode == "Direct" and (.colors | length) > 0) | .colors)
        |= "\(length) LEDs, \([.[0], .[length / 2 | floor], .[-1]] | map(hex) | join(" ... "))"'
  fi
  echo "# .rgb"; jq "$rgb" "$TMP/work-config.json"
  echo "# .lcds"; jq '.lcds' "$TMP/work-config.json"
  echo "# .thermal_alert"; jq -c '.thermal_alert' "$TMP/work-config.json"
  echo "# templates installed: $(jq -r --slurpfile o "$TMP/built-from-tpl.json" \
    '[.templates[] | select(. as $t | ($o[0].templates | index($t)) | not) | .id] | join(" ")' "$TMP/work-tpl.json")"
}

# be_lianli_apply <state>: build against the live daemon's capabilities (up to
# 60 s for a flaky wireless device) and send it live, restarting the daemon
# only as a fallback. A theme whose screens were rebuilt restarts the clip
# rotation once the apply went through.
be_lianli_apply() {
  local state=$1
  SCREENS_RESET=
  fetch_caps 12
  apply_live_or_restart lights write_lianli_rgb "$state"
  if [[ -n $SCREENS_RESET ]]; then rm -f "$CLIPS_STATE"; fi
}

be_lianli_screens() {
  apply_live_or_restart screens screens_config "$1"
}
