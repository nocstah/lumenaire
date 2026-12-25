#!/bin/bash
# Unit checks for backend-lianli.sh helpers that talk to the daemon after a
# live reload. The module runs nothing at source time; daemon_guarded, log and
# sleep are stubbed, so nothing reaches the socket or the hardware. Then
# loops.sh: moving light, from an apply to a heat alert and back, and screens.sh:
# a screen whose video stopped, and the brightness only where it differs.
set -uo pipefail
ROOT=$(cd "$(dirname "$0")/../.." && pwd)
TMP=$(mktemp -d); trap 'rm -rf "$TMP"' EXIT
# shellcheck disable=SC2034 # the module reads it
CACHE=$TMP/cache
passed=0 failed=0
ok() { passed=$((passed + 1)); printf 'ok   %s\n' "$1"; }
bad() { failed=$((failed + 1)); printf 'FAIL %s\n' "$1"; }
# shellcheck source=../../lib/pc-lights/backend-lianli.sh
source "$ROOT/lib/pc-lights/backend-lianli.sh"
log() { printf '%s\n' "$*" >>"$TMP/log"; }
sleep() { printf 'sleep %s\n' "$1" >>"$TMP/sent"; }
daemon_guarded() { jq -c . "$1" >>"$TMP/sent"; [[ -z ${FAIL_GUARD:-} ]] || { LIVE_ERR=refused; return 1; }; }

cfg() { jq -n --argjson l "$1" '{lcds: $l}'; }
reset() { : >"$TMP/sent"; : >"$TMP/log"; }

# sakura-light -> cyberpunk: two fan screens go video -> image, one stays a
# video, one was already an image (new path), the 8.8" goes custom -> image.
cfg '[{"serial":"a","type":"video","path":"/v1.mp4","orientation":180},
      {"serial":"b","type":"video","path":"/v2.mp4","orientation":0},
      {"serial":"c","type":"image","path":"/old.jpg","orientation":0},
      {"serial":"d","type":"custom","template_id":"t","orientation":90}]' >"$TMP/built-from.json"
cfg '[{"serial":"a","type":"image","path":"/i1.jpg","orientation":180},
      {"serial":"b","type":"video","path":"/v3.mp4","orientation":0},
      {"serial":"c","type":"image","path":"/new.jpg","orientation":0},
      {"serial":"d","type":"image","path":"/i2.jpg","orientation":90}]' >"$TMP/work-config.json"
reset; nudge_new_image_lcds
mapfile -t media < <(grep SetLcdMedia "$TMP/sent")
[[ ${#media[@]} == 4 ]] && ok "video/custom -> image: two sends per screen (4)" || bad "expected 4 SetLcdMedia, got ${#media[@]}"
jq -e -s '[.[] | .params | {d: .device_id, o: .config.orientation}]
  == [{d:"serial:a",o:270},{d:"serial:a",o:180},{d:"serial:d",o:180},{d:"serial:d",o:90}]' <<<"${media[*]}" >/dev/null &&
  ok "turned 90°, then the real entry, in order" || bad "wrong nudge sequence: ${media[*]}"
jq -e -s 'all(.[]; .params.config.path != "/v3.mp4" and .params.config.path != "/new.jpg")' <<<"${media[*]}" >/dev/null &&
  ok "a video, and an image that was already an image, are left alone" || bad "touched a screen it shouldn't"
jq -e -s '.[1].params.config == {"serial":"a","type":"image","path":"/i1.jpg","orientation":180}' <<<"${media[*]}" >/dev/null &&
  ok "the last send is the exact new entry" || bad "last send differs from the entry"
[[ $(grep -c '^sleep' "$TMP/sent") == 2 ]] && ok "waits between the turn and the real entry" || bad "missing gap"

reset; cp "$TMP/work-config.json" "$TMP/built-from.json"; nudge_new_image_lcds
[[ ! -s $TMP/sent ]] && ok "no type change: nothing sent" || bad "sent with no change"

reset; rm -f "$TMP/built-from.json"; nudge_new_image_lcds; rc=$?
[[ $rc == 0 && ! -s $TMP/sent ]] && ok "no previous config (restart path): nothing sent, rc 0" || bad "missing old config not handled"

cfg '[{"serial":"a","type":"video","path":"/v.mp4"}]' >"$TMP/built-from.json"
cfg '[{"serial":"a","type":"image","path":"/i.jpg"}]' >"$TMP/work-config.json"
reset; FAIL_GUARD=1 nudge_new_image_lcds; rc=$?
[[ $rc == 0 && $(grep -c SetLcdMedia "$TMP/sent") == 1 ]] && grep -q "refresh failed (refused)" "$TMP/log" && ! grep -q refreshed "$TMP/log" &&
  ok "a refused send: logged, stops that screen, never fatal" || bad "refused send not handled (rc $rc)"

# A reboot renumbered the USB bus: the screens and lighting follow by model and
# port; a stale entry beside its new name goes; others are left alone.
die() { printf 'die: %s\n' "$*" >>"$TMP/log"; return 1; }
usb_serial_map() { jq -n '{s1:"hid:1cbe:a018:6-12.2.1",s2:"hid:1cbe:a068:6-7.2.2"}' >"$TMP/usbmap.json"; echo "$TMP/usbmap.json"; }
jq -n '{data:[{device_id:"hid:0416:8050:6-10.2.3"},{device_id:"hid:43a8:0102:6-12.4.4"},{device_id:"wireless:aa:bb"}]}' >"$TMP/caps.json"
jq -n '{lcds:[{serial:"hid:1cbe:a018:8-12.2.1",path:"/a"},{serial:"hid:1cbe:a068:6-7.2.2",path:"/b"},{serial:"hid:1cbe:a088:8-10.2.2",path:"/c"}],
  rgb:{devices:[{device_id:"hid:0416:8050:6-10.2.3",n:"live"},{device_id:"wireless:aa:bb",n:"w"},{device_id:"hid:0416:8050:8-10.2.3",n:"stale"},
    {device_id:"hid:43a8:0102:8-12.4.4",n:"moved"},{device_id:"wireless:gone",n:"away"}]}}' >"$TMP/built-from.json"
reset; cp "$TMP/built-from.json" "$TMP/moved.json"; CFG=$TMP/moved.json follow_usb_moves
jq -e '[.lcds[].serial] == ["hid:1cbe:a018:6-12.2.1","hid:1cbe:a068:6-7.2.2","hid:1cbe:a088:8-10.2.2"]' "$TMP/moved.json" >/dev/null &&
  ok "screens follow the bus; one not on USB keeps its name" || bad "screens: $(jq -c '[.lcds[].serial]' "$TMP/moved.json")"
jq -e '[.rgb.devices[] | [.device_id, .n]] == [["hid:0416:8050:6-10.2.3","live"],["wireless:aa:bb","w"],["hid:43a8:0102:6-12.4.4","moved"],["wireless:gone","away"]]' "$TMP/moved.json" >/dev/null &&
  ok "lighting: stale entry dropped, moved one renamed, wireless untouched" || bad "lighting: $(jq -c '[.rgb.devices[].device_id]' "$TMP/moved.json")"
grep -q "moved to another bus" "$TMP/log" && ok "says so when something moved" || bad "no log line"
reset; jq -c . "$TMP/moved.json" >"$TMP/built-from.json"; cp "$TMP/built-from.json" "$TMP/again.json"; CFG=$TMP/again.json follow_usb_moves
[[ $(jq -cS . "$TMP/moved.json") == "$(jq -cS . "$TMP/again.json")" && ! -s $TMP/log ]] && ok "nothing moved (the daemon's own layout): unchanged and silent" || bad "second run changed the config or logged"
rm -f "$TMP/caps.json"; cp "$TMP/built-from.json" "$TMP/nocaps.json"
jq '.rgb.devices += [{device_id:"hid:0416:8051:8-7.2.3"}]' "$TMP/nocaps.json" >"$TMP/nocaps2.json"; CFG=$TMP/nocaps2.json follow_usb_moves
jq -e '.rgb.devices[-1].device_id == "hid:0416:8051:8-7.2.3"' "$TMP/nocaps2.json" >/dev/null && ok "no capabilities (screens switch): lighting left alone" || bad "lighting changed without capabilities"
jq -n '{data:[{device_id:"hid:0416:8050:6-10.2.3"}]}' >"$TMP/caps.json"; jq -n '{rgb:{devices:[{device_id:"hid:0416:8050:8-10.2.3"}]},lcds:[]}' >"$TMP/c.json"
daemon_call() { cat "$TMP/caps.saved"; }; cp "$TMP/caps.json" "$TMP/caps.saved"
: >"$TMP/sent"; CFG=$TMP/c.json fetch_caps 12
[[ $(grep -c '^sleep' "$TMP/sent") == 0 ]] && ok "fetch_caps doesn't wait for a device that only moved bus" || bad "fetch_caps waited"

# lianli_template: a template as the daemon wants it, every file by its full path.
mkdir -p "$TMP/theme/us88"
jq -n '{id: "t", base_width: 1920, base_height: 480, background: {type: "image", path: "us88/bg.png"}, widgets: [
  {id: "a", kind: {type: "clock_digital", font: {path: "us88/a.otf"}}},
  {id: "b", kind: {type: "clock_analog", numbers_font: {path: "us88/b.otf"}}},
  {id: "c", kind: {type: "sparkline", axis_label_font: {path: "us88/c.otf"}, font: {path: "/usr/share/fonts/x.ttf"}}},
  {id: "d", kind: {type: "image", path: "us88/d.png"}},
  {id: "e", kind: {type: "label", text: "us88/not-a-path"}}]}' >"$TMP/theme/us88/t.template.json"
want=$(jq -nc --arg r "$TMP/theme" '["\($r)/us88/bg.png", "\($r)/us88/a.otf", "\($r)/us88/b.otf", "\($r)/us88/c.otf", "/usr/share/fonts/x.ttf", "\($r)/us88/d.png"] | sort')
files='[.background.path, (.widgets[].kind | .font.path?, .numbers_font.path?, .axis_label_font.path?, .path?)] | map(strings) | sort'
[[ $(lianli_template "$TMP/theme" us88/t.template.json | jq -c "$files") == "$want" ]] &&
  ok "a template's pictures and fonts, the analog clock's and the axis's too, get full paths" || bad "template: $(lianli_template "$TMP/theme" us88/t.template.json | jq -c "$files")"

# tools/lcd-preview, against a socket of our own that answers one request.
if command -v socat >/dev/null; then
  mkdir -p "$TMP/run"; echo '{}' >"$TMP/theme/theme.json"
  P=$ROOT/lib/pc-lights/tools/lcd-preview
  answer() {   # answer <json>: the next request lands in $TMP/asked, and gets this
    rm -f "$TMP/run/lianli-daemon.sock" "$TMP/asked"; printf '%s\n' "$1" >"$TMP/answer"
    socat "UNIX-LISTEN:$TMP/run/lianli-daemon.sock" SYSTEM:"head -n1 >'$TMP/asked'; cat '$TMP/answer'" 2>/dev/null &
    for _ in {1..50}; do [[ -S $TMP/run/lianli-daemon.sock ]] && return 0; command sleep 0.05; done
  }
  answer "$(jq -nc --arg b "$(printf 'a picture' | base64)" '{status: "ok", data: {jpeg_base64: $b}}')"
  out=$(XDG_RUNTIME_DIR=$TMP/run "$P" "$TMP/theme/us88/t.template.json" "$TMP/out.jpg" 2>&1); wait
  [[ $out == "$TMP/out.jpg" && $(cat "$TMP/out.jpg") == "a picture" && $(jq -c ".params.template | $files" "$TMP/asked") == "$want" ]] &&
    jq -e '.method == "RenderTemplatePreview" and .params.width == 1920 and .params.height == 480' "$TMP/asked" >/dev/null &&
    ok "lcd-preview: the daemon's picture of a template, files found from the theme folder" || bad "lcd-preview: $out"
  answer '{"status": "error", "message": "unknown widget"}'; rm "$TMP/out.jpg"; rc=0
  out=$(XDG_RUNTIME_DIR=$TMP/run "$P" "$TMP/theme/us88/t.template.json" "$TMP/out.jpg" 2>&1) || rc=$?; wait
  [[ $rc == 1 && $out == *"unknown widget"* && ! -e $TMP/out.jpg ]] && ok "lcd-preview: what the daemon says when it can't" || bad "lcd-preview, refused: exit $rc, $out"
  mkdir -p "$TMP/norun"; rc=0; out=$(XDG_RUNTIME_DIR=$TMP/norun "$P" "$TMP/theme/us88/t.template.json" "$TMP/out.jpg" 2>&1) || rc=$?
  [[ $rc == 1 && $out == *"not running"* ]] && ok "lcd-preview: no daemon, said plainly" || bad "lcd-preview without a daemon: exit $rc, $out"
fi

# screens_back ("undo"): what every screen showed before, on the bus as it is
# now. $SCREENS_BACK is what bin/lumenaire kept; the new theme sets s1 only.
usb_serial_map() { jq -n '{s1:"hid:1cbe:a018:6-1",s2:"hid:1cbe:a068:6-2",s3:"hid:1cbe:a088:6-3"}' >"$TMP/usbmap.json"; echo "$TMP/usbmap.json"; }
screens_state() { echo "${SCR:-on}"; }
touch "$TMP/a.mp4" "$TMP/b.mp4"
back() {   # back <brightness state then>: the config after an undo, in $TMP/c.json
  jq -n --arg d "$TMP" --arg s "$1" '{v: 1, theme: "old", to: "new", screens: $s, templates: [{id: "clock", n: "then"}, {id: "unused"}], lcds: [
    {serial: "hid:1cbe:a018:6-1", type: "video", path: "\($d)/a.mp4"},
    {serial: "hid:1cbe:a068:8-2", type: "video", path: "\($d)/b.mp4", orientation: 90, brightness: (if $s == "off" then 0 else 30 end)},
    {serial: "hid:1cbe:a088:6-3", type: "custom", path: null, template_id: "clock"},
    {serial: "hid:1cbe:a018:6-9", type: "video", path: "\($d)/a.mp4"}]}' >"$TMP/before.json"
  jq -n '{rgb: {devices: []}, lcds: [{serial: "hid:1cbe:a018:6-1", type: "image", path: "/new1"}, {serial: "hid:1cbe:a068:6-2", type: "image", path: "/new2", brightness: 80},
    {serial: "hid:1cbe:a088:6-3", type: "image", path: "/new3"}]}' >"$TMP/c.json"
  echo '{"templates": [{"id": "mine"}, {"id": "clock", "n": "now"}]}' >"$TMP/t.json"
  echo '{"screens": [{"serial": "s1", "type": "image", "path": "x"}]}' >"$TMP/eff.json"
  CFG=$TMP/c.json TPL_FILE=$TMP/t.json SCREENS_BACK=$TMP/before.json screens_back "$TMP/eff.json"
}
back on
jq -e --arg d "$TMP" '(.lcds | length) == 3 and .lcds[0].path == "/new1" and .lcds[2].template_id == "clock"
  and .lcds[1] == {serial: "hid:1cbe:a068:6-2", type: "video", path: "\($d)/b.mp4", orientation: 90, brightness: 30}' "$TMP/c.json" >/dev/null &&
  ok "undo: the screens the theme leaves alone show what they showed, on the bus as it is now" || bad "screens_back: $(jq -c .lcds "$TMP/c.json")"
jq -e '.templates == [{id: "mine"}, {id: "clock", n: "then"}]' "$TMP/t.json" >/dev/null && ok "undo: the template it showed comes back, the others stay" || bad "screens_back templates: $(jq -c . "$TMP/t.json")"
SCR=off back on; jq -e '.lcds[1].brightness == 0' "$TMP/c.json" >/dev/null && ok "undo: screens that are off stay dark" || bad "screens_back, off: $(jq -c '.lcds[1]' "$TMP/c.json")"
back off; jq -e '.lcds[1] | has("brightness") | not' "$TMP/c.json" >/dev/null && ok "undo: screens that were off then and are on now light up" || bad "screens_back, were off: $(jq -c '.lcds[1]' "$TMP/c.json")"
rm "$TMP/b.mp4"; back on; jq -e '.lcds[1].path == "/new2"' "$TMP/c.json" >/dev/null && ok "undo: a video that is gone is not asked for" || bad "screens_back, gone: $(jq -c '.lcds[1]' "$TMP/c.json")"

# The whole engine against a fake daemon: moving light, and the screens.
"$ROOT/tests/lianli/loops.sh" "$ROOT/bin/lumenaire" >"$TMP/loops.out" 2>&1 & "$ROOT/tests/lianli/screens.sh" "$ROOT/bin/lumenaire" >"$TMP/screens.out" 2>&1 & wait
for part in loops screens; do
  grep -E '^(ok|FAIL|     )' "$TMP/$part.out"
  if read -r p f < <(sed -nE 's/^passed ([0-9]+), failed ([0-9]+)$/\1 \2/p' "$TMP/$part.out"); then passed=$((passed + p)) failed=$((failed + f))
  else bad "$part.sh: $(tail -n3 "$TMP/$part.out")"; fi
done
echo; echo "passed $passed, failed $failed"
(( failed == 0 ))
