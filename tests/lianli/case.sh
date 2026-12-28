# case.sh — a made-up case for the moving-light tests: three fan groups, two
# Strimers, a pump ring and a screen ring (tests/preview/fixtures), with what
# each can do from lib/pc-lights/lianli-modes.json, and themes that use the
# gradients, our effects, and the effects built into the devices.
#
#   make_case <new home>     writes it; then: eng <engine command...>
# (its caller sets $engine)
# shellcheck shell=bash disable=SC2016,SC2034,SC2154
case_here=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
case_repo=$(cd "$case_here/../.." && pwd)

# with_modes: the capability answer with region_parameters, as the daemon has them.
with_modes() {
  jq --slurpfile m "$case_repo/lib/pc-lights/lianli-modes.json" '
    def list($k; $fans): [$m[0][$k] | to_entries[] | {mode: .key, min_colors: (if .value.per_fan then $fans else .value.min_colors end),
      max_colors: (if .value.per_fan then $fans else .value.max_colors end), per_fan_colors: (.value.per_fan == true),
      supports_speed: .value.speed, directions: .value.directions}];
    .data |= map(.effect_regions as $r | (.zones | length) as $n
      | if .device_name | test("^UNI FAN TL") then
          . + {render_profile: {family: "Tl"}, region_parameters: [$r[] | {scope: ., effects: list("fan"; $n)}]}
        elif .device_name | test("Strimer") then
          . + {render_profile: {family: "Strimer"},
               region_parameters: [$r[] | {scope: ., effects: (if . == "All" then list("strimer"; 1) else list("strand"; 1) end)}]}
        elif .device_name | test("HydroShift|Universal Screen") then . + {region_parameters: [{scope: "All", effects: list("ring"; 1)}]}
        else . end)' "$1"
}

theme() { mkdir -p "$H/.config/pc-lights/themes/$1"; jq -nc "{v: 3} + $2" >"$H/.config/pc-lights/themes/$1/theme.json"; }   # theme <name> <jq object>

make_case() {
  H=$1 C=$1/.config/pc-lights K=$1/.cache/pc-lights LIVE=$1/.config/lianli/config.json
  mkdir -p "$C/themes" "$K" "$H/.config/lianli" "$H/bin"
  cp "$case_here"/bin/* "$H/bin/"; cp "$case_here/../preview/fake-socat" "$H/bin/socat"
  cp -R "$case_here/../preview/fixtures/daemon" "$H/daemon"
  with_modes "$case_here/../preview/fixtures/daemon/GetRgbCapabilities.json" >"$H/daemon/GetRgbCapabilities.json"
  cp "$case_here/../fixtures/profile.example-desktop.json" "$C/profile.json"
  echo '{"enabled":false}' >"$C/notices.json"   # they look at the coolant every minute (tests/notices)
  echo "$case_here/../preview/daemon-rules.py" >"$H/daemon-rules"; : >"$H/daemon-saves"
  echo 1800000000 >"$H/now"; echo "5000 1799990000" >"$H/daemon-unit"
  jq -n '{rgb: {enabled: true, openrgb_server: false, openrgb_port: 6743, devices: []}, lcds: [],
    thermal_alert: {cpu: {enabled: true, threshold: 90, alert_color: [255, 0, 0]},
                    gpu: {enabled: true, threshold: 85, alert_color: [255, 0, 0]}}}' >"$LIVE"
  theme plain '{palette: {primary: "00ffd0", secondary: "0050ff"}}'
  theme sea '{palette: {primary: "00ffd0", secondary: "0050ff", accent: "40a0ff"}, scene: {effect: "aurora"}}'
  # A gradient, a loop beside a colour, one effect per ring, a strand each.
  theme mixed '{palette: {primary: "ff4a9a", secondary: "ff8a00"}, roles: {
    "fans.side": {gradient: ["ff4a9a", "ff8a00"]}, "fans.bottom": {inner: {effect: "ember"}, outer: "201008"},
    "fans.top": {inner: {mode: "Wave", colors: ["ff4a9a"], direction: "CounterClockwise"}, outer: {mode: "Meteor", colors: ["ff8a00", "ff4a9a"], direction: "Spread"}},
    "strimer.atx24": {strands: [{mode: "Wave"}, {mode: "Static", colors: ["ff8a00"]}]}, "strimer.gpu": {effect: "rain"},
    "pump.ring": {mode: "Runway", colors: ["ff4a9a"]}, "screen.main.ring": {effect: "breathe", period: 30}}}'
  # A whole cable set to an effect that only strands have.
  theme waves '{palette: {primary: "00ffd0", secondary: "0050ff"}, roles: {strimers: {mode: "Wave", speed: 1}}}'
  echo plain >"$C/scheme"; echo plain >"$C/day-scheme"; echo on >"$C/lights"; echo on >"$C/screens"
  clean
}
# clean: forget what was sent, asked and run so far.
clean() { rm -f "$H"/{requests.jsonl,refused-rgb.jsonl,settles.log,reads.log,systemctl.log,journalctl.log,python.log,log}; : >"$H/requests.jsonl"; }
eng() { env HOME="$H" XDG_CONFIG_HOME="$H/.config" PCL_TEST_OVERRIDES="$case_here/stubs.sh" "$engine" "$@"; }
later() { echo $(( $(<"$H/now") + $1 )) >"$H/now"; }                       # move the clock
sent() { jq -sc '[.[] | {m: .method} + .params]' "$H/requests.jsonl"; }   # what went to the daemon
loops_sent() { grep -c '"SetRgbFrames"' "$H/requests.jsonl" || true; }
record() { cat "$K/loops/state.json" 2>/dev/null || echo null; }
