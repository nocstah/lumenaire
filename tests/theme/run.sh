#!/usr/bin/env bash
# tests/theme/run.sh — theme v3 (plan §4, §5): compile, calibration, palette
# derivation, screens by role/model, coverage, validation and explain, and
# the moving light: effects, blends, built-in modes, strands and the scene.
# The examples in docs/THEMES.md are held to the same checks.
#
#   tests/theme/run.sh [engine]   (default: the repo's bin/pc-lights)
#
# Pure jq tests run theme.jq against tests/fixtures/profile.example-desktop.json
# (fake serials and MACs) and a models stub (lib/pc-lights/models.json from
# WP2 is used instead when it exists). The engine tests run bin/pc-lights
# against a fixture $HOME in a mktemp dir, through PCL_TEST_OVERRIDES: only
# explain, theme_eff and validate_theme run, nothing reaches the daemon,
# OpenRGB, the units or the live config. PCL_THEME_TEST_STUB=1 forces the
# models stub even when WP2's models.json exists.
# shellcheck disable=SC2016  # the single-quoted strings are jq filters
set -euo pipefail

here=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
repo=$(cd "$here/../.." && pwd)
PCL=$(readlink -f "${1:-$repo/bin/pc-lights}")
LIB=$repo/lib/pc-lights
FX=$repo/tests/fixtures
PROF=$FX/profile.example-desktop.json
MODELS=$here/models.stub.json
[[ -f $LIB/models.json && -z ${PCL_THEME_TEST_STUB:-} ]] && MODELS=$LIB/models.json
PRESETS=$LIB/calibration-presets.json
V3=$here/sakura.v3.json
T=$(mktemp -d)
trap 'rm -rf "$T"' EXIT
passed=0 failed=0

ok() { passed=$((passed + 1)); echo "ok   $1"; }
bad() { failed=$((failed + 1)); echo "FAIL $1"; [[ -z ${2:-} ]] || head -20 <<<"$2" | sed 's/^/     /'; }
KNOWN=$(sed -n "s/^STRIMER_MODES='\(.*\)'$/\1/p" "$LIB/theme.sh")
tj() {   # tj <theme.json> <profile.json> <filter>: theme.jq and theme-check.jq with $T $P $M $C $L bound
  jq -n -L "$LIB" --slurpfile t "$1" --slurpfile p "$2" --slurpfile m "$MODELS" --slurpfile c "$PRESETS" \
    --slurpfile l "$LIB/lianli-modes.json" --arg known "$KNOWN" \
    "include \"theme\"; $(<"$LIB/theme-check.jq") \$t[0] as \$T | \$p[0] as \$P | \$m[0] as \$M | \$c[0] as \$C | (\$l[0] + {known: \$known}) as \$L | $3"
}
# check <name> <theme.json> <profile.json> <filter over $T $P $M $C that must print true>
check() {
  local name=$1 out
  if out=$(tj "$2" "$3" "$4" 2>&1) && [[ $out == true ]]; then ok "$name"; else bad "$name" "$out"; fi
}
# Variants of the fixture profile and themes.
jq '.machine.name = "elsewhere"' "$PROF" >"$T/p-other.json"
jq '.calibration.enabled = false' "$PROF" >"$T/p-nocal.json"
jq 'del(.roles["strimer.atx24"], .roles["strimer.gpu"], .roles.gpu, .roles["screen.main.ring"], .roles["screen.fan4"], .roles["screen.fan5"])' \
  "$PROF" >"$T/p-missing.json"
jq '.devices["lianli:lcd:a1a1a1a100000006"] += {family: "HydroShiftLcd", name: "HydroShift LCD", panel: [480, 480]}' \
  "$PROF" >"$T/p-round.json"
jq '.roles.keyboard = {device: "openrgb:Kb#0", managed: true, source: "user", confidence: "sure"}
    | .devices["openrgb:Kb#0"] = {backend: "openrgb", present: true, name: "Kb", type: "Keyboard", kind: "peripheral"}' \
  "$PROF" >"$T/p-kbd.json"
echo '{"v": 3, "palette": {"primary": "00c8ff", "secondary": "8000ff"}}' >"$T/palette-only.json"
echo '{"v": 3, "palette": {"primary": "40a0c0", "led_safe": false}}' >"$T/no-led-safe.json"
jq 'del(.led)' "$V3" >"$T/sakura-unstamped.json"
jq '.screens = {"model:TlFlexLcd": [{"type": "image", "path": "a.png"}, {"type": "image", "path": "b.png"}],
                "screen.fan2": {"type": "image", "path": "own.png", "orientation": 270}}' "$V3" >"$T/by-model.json"
jq 'del(._roles)' "$FX/eff.sakura.json" >"$T/sakura.v2.json"
jq '.screens |= map(.serial = "0000000000000000")' "$T/sakura.v2.json" >"$T/foreign.v2.json"

echo "# compile: sakura v3 == the v2 sakura (legacy keys, screens, _roles)"
tj "$V3" "$PROF" 'compile($T; $P; $M; $C)' >"$T/eff.json"
if diff <(jq -S 'del(._roles, ._coverage, ._compiled, .palette)' "$T/eff.json") \
        <(jq -S 'del(._roles)' "$FX/eff.sakura.json") >"$T/d" 2>&1; then ok "legacy keys equal eff.sakura.json"
else bad "legacy keys equal eff.sakura.json" "$(cat "$T/d")"; fi
if diff <(jq '.screens' "$T/eff.json") <(jq '.screens' "$FX/eff.sakura.json") >"$T/d" 2>&1; then ok "screens equal, same order and key order"
else bad "screens equal, same order and key order" "$(cat "$T/d")"; fi
if diff <(jq -S '._roles' "$T/eff.json") <(jq -S '._roles' "$FX/eff.sakura.json") >"$T/d" 2>&1; then ok "_roles equal eff.sakura.json"
else bad "_roles equal eff.sakura.json" "$(cat "$T/d")"; fi
if [[ $(jq -c '[.screens[].orientation]' "$T/eff.json") == '[180,180,180,0,0,90,90]' ]]; then ok "orientation = model + mount, printed as integers"
else bad "orientation = model + mount, printed as integers" "$(jq -c '[.screens[].orientation]' "$T/eff.json")"; fi
check "stamped for this machine: not calibrated" "$V3" "$PROF" 'compile($T; $P; $M; $C)._compiled == {schema: 3, machine: "example-desktop", calibrated: false}'
check "_coverage: groups, theme screens, mouse unmanaged" "$V3" "$PROF" '
  compile($T; $P; $M; $C)._coverage as $c
  | $c["fans.side"] == "group" and $c.gpu == "theme" and $c.mouse == "unmanaged" and $c["screen.pump"] == "theme"
    and ($c | has("ignore") | not) and ([$c[]] | length) == 19'
check "v2 theme compiles to itself" "$T/sakura.v2.json" "$PROF" 'compile($T; $P; $M; $C) == $T'
if [[ $(jq -n -L "$LIB" --slurpfile a "$T/sakura.v2.json" --slurpfile b "$T/eff.json" --slurpfile p "$PROF" \
     'include "theme"; ($a[0] | v2_projection($p[0])) == ($b[0] | v2_projection($p[0]))') == true ]]; then
  ok "v2_projection(v2 sakura) == v2_projection(compile(v3 sakura))"
else bad "v2_projection(v2 sakura) == v2_projection(compile(v3 sakura))"; fi
a=$(tj "$V3" "$PROF" 'compile($T; $P; $M; $C) | del(._compiled)'); b=$(tj "$V3" "$T/p-nocal.json" 'compile($T; $P; $M; $C) | del(._compiled)')
if [[ $a == "$b" ]]; then ok "calibration on vs off: same EFF for a stamped theme"; else bad "calibration on vs off: same EFF for a stamped theme"; fi

echo "# calibration (plan §5 formulas)"
check "ffc048 on tl_fan -> ~ff4c1d (each channel within 1)" "$V3" "$PROF" '
  ("ffc048" | calibrate_hex($P.calibration.classes.tl_fan) | th_rgb) as $a | ("ff4c1d" | th_rgb) as $b
  | [range(3) as $i | ($a[$i] - $b[$i]) | fabs <= 1] | all'
check "ffc048 on strimer -> ff9939 (plan: ~ff9939)" "$V3" "$PROF" '("ffc048" | calibrate_hex($P.calibration.classes.strimer)) == "ff9939"'
check "near-neutrals pass calibration unchanged (ffffff, f0f0f0, e8e8f0)" "$V3" "$PROF" '[("ffffff", "f0f0f0", "e8e8f0") | calibrate_hex($P.calibration.classes.tl_fan)] == ["ffffff", "f0f0f0", "e8e8f0"]'
check "ffd0e6 on tl_fan -> ff6699" "$V3" "$PROF" '("ffd0e6" | calibrate_hex($P.calibration.classes.tl_fan)) == "ff6699"'
check "missing class is the identity" "$V3" "$PROF" '("ffd0e6" | calibrate_hex(null)) == "ffd0e6" and ("#FFC048" | calibrate_hex($P.calibration.classes.peripheral)) == "#FFC048"'
check "saturated colours pass unchanged" "$V3" "$PROF" '[("ff0000", "ff4a9a", "00ff88", "3050ff") | calibrate_hex($P.calibration.classes.tl_fan)] == ["ff0000", "ff4a9a", "00ff88", "3050ff"]'
check "gain multiplies, rounds and clamps" "$V3" "$PROF" '("808080" | calibrate_hex({gain: [2, 1, 0.5]})) == "ff8040"'
check "unstamped theme is calibrated here (fans on tl_fan, strimers on strimer)" "$T/sakura-unstamped.json" "$PROF" '
  ($T | .roles.fans.inner = "ffd0e6" | .roles.strimers.colors[0] = "ffc048") as $t | compile($t; $P; $M; $C)
  | ._compiled.calibrated and ._roles["fans.side"].fans.top == "ff6699" and .fans.top == "ff6699"
    and ._roles["strimer.gpu"].strimers.colors[0] == "ff9939" and .strimers.colors[0] == "ff9939"'
check "stamp for another machine is calibrated too" "$V3" "$T/p-other.json" 'compile($T; $P; $M; $C)._compiled.calibrated'
check "profile preset + class override merge" "$T/sakura-unstamped.json" "$PROF" '
  ($P | .calibration = {enabled: true, preset: "lianli-photo", classes: {tl_fan: {pink_br_max: 0.2}}}) as $p
  | ($T | .roles.fans.inner = "ffd0e6") as $t | compile($t; $p; $M; $C)._roles["fans.side"].fans.top == "ff6633"'

echo "# palette-only themes"
check "every managed lighting role gets a derived value" "$T/palette-only.json" "$PROF" '
  compile($T; $P; $M; $C) as $e
  | ([$P.roles | to_entries[] | select((.key | role_kind) | IN("fan", "strimer", "ring", "gpu", "board", "ram")) | .key] - ($e._roles | keys)) == []
    and ([$e._coverage | to_entries[] | select((.key | role_kind) != "screen" and .key != "mouse") | .value] | unique) == ["palette"]'
check "derived values follow the §5 table (led_safe on)" "$T/palette-only.json" "$T/p-nocal.json" '
  compile($T; $P; $M; $C) as $e | ("00c8ff" | led_safe_hex) as $p | ("8000ff" | led_safe_hex) as $s
  | ($e.palette.accent | led_safe_hex) as $a
  | $e._roles["fans.top"].fans == {top: $p, bottom: $s}
    and $e._roles["strimer.gpu"].strimers == {mode: "Drizzling", colors: [$p, $s, $a, $p, $s, $a], speed: 2, direction: "Clockwise"}
    and $e._roles["pump.ring"].rings == $a and $e._roles.board.board == $a
    and $e._roles.gpu.gpu == {gradient: [$p, $s]} and $e._roles.ram.ram == {gradient: [$p, $a, $s], span: "across"}
    and $e.fans == {top: $p, bottom: $s} and $e.rings == $a'
check "palette-only colours are all 6 hex digits and saturated" "$T/palette-only.json" "$PROF" '
  [compile($T; $P; $M; $C) | (.fans, .strimers.colors, .rings, .gpu, .board, .ram) | .. | strings | select((th_hex | not) and (IN("Drizzling", "Clockwise", "across") | not))] == []
  and ([compile($T; $P; $M; $C)._roles[] | .. | strings | select(th_hex) | th_rgb | th_hsv | .[1] >= 0.99 and .[2] >= 0.99] | all)'
check "led_safe false keeps the palette colours" "$T/no-led-safe.json" "$T/p-nocal.json" '
  compile($T; $P; $M; $C) | .fans.top == "40a0c0" and .rings == "40a0c0"'
check "no screens in the theme: screens [] and every screen role none" "$T/palette-only.json" "$PROF" '
  compile($T; $P; $M; $C) | .screens == [] and ([._coverage | to_entries[] | select(.key | startswith("screen.fan")) | .value] | unique) == ["none"]'
check "mouse is never derived, keyboard is when managed" "$T/palette-only.json" "$T/p-kbd.json" '
  compile($T; $P; $M; $C) | ._roles.mouse == null and ._coverage.mouse == "unmanaged"
    and ._roles.keyboard.peripheral != null and ._coverage.keyboard == "palette"'
s1=$(tj "$T/palette-only.json" "$PROF" 'coverage($T; $P; $M).summary'); s2=$(tj "$V3" "$PROF" 'coverage($T; $P; $M) | "\(.summary) \(.counts.total) \(.counts.none)"')
if [[ $s1 == '"leds-only"' && $s2 == '"full 18 0"' ]]; then ok "coverage summary: palette-only leds-only, sakura full 18/18"
else bad "coverage summary: palette-only leds-only, sakura full 18/18" "$s1 / $s2"; fi

echo "# missing roles, screens by role and model"
check "roles missing from the profile are skipped quietly" "$V3" "$T/p-missing.json" '
  compile($T; $P; $M; $C) | (._roles | has("strimer.gpu") or has("gpu") or has("screen.main.ring") | not)
    and .strimers.mode == "Drizzling" and .gpu.gradient != null and (.screens | length) == 5'
check "round pump screen: wide-curve media -> coverage none, no entry" "$V3" "$T/p-round.json" '
  compile($T; $P; $M; $C) | ._coverage["screen.pump"] == "none" and (.screens | length) == 6
    and ([.screens[].serial] | index("a1a1a1a100000006") | not)'
check "round pump: coverage summary partial, missing screen.pump" "$V3" "$T/p-round.json" '
  coverage($T; $P; $M) | .summary == "partial" and .missing == ["screen.pump"]'
check "model:<Family> lists cycle, a role entry wins, explicit orientation kept" "$T/by-model.json" "$PROF" '
  compile($T; $P; $M; $C) | [.screens[] | select(.serial | startswith("f1f1")) | [.path, .orientation]]
    == [["a.png", 180], ["own.png", 270], ["a.png", 180], ["b.png", 0], ["a.png", 0]]
  and ._coverage["screen.fan1"] == "model" and ._coverage["screen.fan2"] == "theme" and ._coverage["screen.pump"] == "none"'
check "no profile: legacy keys only, no screens" "$T/palette-only.json" "$T/p-nocal.json" '
  compile($T; null; $M; $C) | ._roles == {} and .screens == [] and (.fans.top | th_hex)'

echo "# v2 coverage and validation"
check "v2 theme on its machine: full" "$T/sakura.v2.json" "$PROF" 'coverage($T; $P; $M).summary == "full"'
check "v2 theme from another machine: foreign" "$T/foreign.v2.json" "$PROF" 'coverage($T; $P; $M).summary == "foreign"'
check "v3_problems: sakura v3 is clean" "$V3" "$PROF" '[$T | v3_problems("Drizzling Static")] == []'
check "v3_problems: bad values are reported" "$V3" "$PROF" '
  [$T | .palette.primary = "red" | .roles.fanz = "ff0000" | .roles.strimers.speed = 9 | .screens["screen.pump"].rotate = 5
      | .screens["screen.fan"][0].serial = "x" | v3_problems("Drizzling Static")] | length == 5'

echo "# the moving light: a theme without it compiles to the bytes it always did"
# What theme.jq printed for these before it knew any effect. It only changes
# with models.json, the presets or a change to the compiler made on purpose.
echo '{"v": 3, "_note": "x", "palette": {"primary": "ff2020", "secondary": "20ff80"}, "motion": {"mode": "Wave", "speed": 1},
  "roles": {"fans": {"inner": ["ff0000", "00ff00"]}, "fans.side": "ffc048", "strimers": {"speed": 3}, "strimer.gpu": {"mode": "Meteor"},
            "rings": "ffd0e6", "gpu": {"mode": "static", "colors": ["ff0000"]}, "ram": {"gradient": ["ff0000", "0000ff"], "span": "across", "drift": {"period": 60}}}}' >"$T/partial.json"
for t in "$V3" "$T/sakura-unstamped.json" "$T/palette-only.json" "$T/no-led-safe.json" "$T/by-model.json" "$T/partial.json"; do
  for p in "$PROF" "$T/p-nocal.json" "$T/p-round.json" "$T/p-kbd.json" /dev/null; do
    [[ $p != /dev/null ]] || { echo null >"$T/p-null.json"; p=$T/p-null.json; }
    tj "$t" "$p" 'compile($T; $P; $M; $C) | tojson'
  done
done >"$T/compiled"
h=$(sha256sum <"$T/compiled" | cut -c1-16)
if [[ $h == 109bc6a1656702a5 ]]; then ok "30 compiled themes, byte for byte"; else bad "30 compiled themes, byte for byte" "sha256 $h, want 109bc6a1656702a5"; fi
if ! grep -q _paint "$T/compiled"; then ok "none has anything to paint"; else bad "none has anything to paint"; fi

echo "# the moving light: effects, blends, built-in modes, strands, the scene"
if out=$(python3 -IB "$here/effects-parity.py" "$LIB" 2>&1); then ok "theme.jq and effects.py: $out"; else bad "theme.jq and effects.py agree" "$out"; fi
echo '{"v": 3, "palette": {"primary": "ff0000", "secondary": "00ff00", "accent": "0000ff"}}' >"$T/rgb.json"
light() {   # light <name> <theme fields> <filter over the compiled theme, $T $P $M $C $L bound>: must print true
  jq --argjson x "$2" '. * $x' "$T/rgb.json" >"$T/light.json"
  check "$1" "$T/light.json" "${LIGHT_PROF:-$T/p-nocal.json}" "compile(\$T; \$P; \$M; \$C) | $3"
}
light "scene: every role in its reach, with the effect's defaults and the palette" '{"scene": {"effect": "drift"}}' '
  (._paint | keys) == (["fans.bottom", "fans.side", "fans.top", "pump.ring", "ram", "screen.main.ring", "strimer.atx24", "strimer.gpu"])
  and ._paint["fans.side"] == [{part: "all", kind: "loop", effect: "drift", colors: ["ff0000", "0000ff", "00ff00"], period: 60, floor: 1, spread: 0.5, reverse: false, offset: 0}]
  and ._coverage["pump.ring"] == "scene" and ._coverage.gpu == "palette" and ._roles.gpu == {gpu: {gradient: ["ff0000", "00ff00"]}}
  and ._roles["fans.side"].fans == {top: "ff0000", bottom: "ff0000"} and ._roles.ram.ram == {gradient: ["ff0000", "0000ff", "00ff00"], span: "across"}
  and ._roles["strimer.gpu"].strimers.mode == "Static" and coverage_of(.).counts == {theme: 8, palette: 3, none: 7, total: 18}
  and moving_of(.; $T) == "drift"'
light "a wave passes through the case: every light has its own place, 0 to 1" '{"scene": {"effect": "drift"}}' '
  ._paint | map_values(.[0].offset) | (["fans.side", "strimer.atx24", "pump.ring", "screen.main.ring", "ram"] as $o | [.[$o[]]] | . == sort)
    and (map(.) | unique | length) == 8 and all(.[]; . >= 0 and . < 1)'
light "a role's own value and its group's win over the scene" '{"scene": {"effect": "rain", "colors": ["ff0000", "ffffff"]}, "roles": {"fans": "123456", "strimer.gpu": {"mode": "Meteor"}, "ram": {"effect": "ember", "period": 22}}}' '
  ._coverage["fans.side"] == "group" and ._paint["fans.side"] == null and ._coverage["strimer.gpu"] == "theme" and ._paint["strimer.gpu"] == null
  and ._paint["strimer.atx24"][0].effect == "rain" and ._paint["strimer.atx24"][0].colors == ["ff0000", "ffffff"]
  and ._paint.ram[0].effect == "ember" and ._paint.ram[0].period == 22 and moving_of(.; $T) == "rain"'
light "a round too short for its colours is lengthened, so that nothing flashes" '{"scene": {"effect": "rain", "period": 8, "colors": ["ff0000", "ffffff", "ff0000", "ffffff", "ff0000", "ffffff"]}, "roles": {"rings": {"effect": "breathe", "period": 8, "colors": ["ff0000"]}, "ram": {"effect": "breathe", "period": 9, "colors": ["ff0000", "00ff00", "0000ff", "ffffff"]}}}' '
  ._paint | .["fans.side"][0].period == 17 and .["pump.ring"][0].period == 8 and .["pump.ring"][0].colors == ["ff0000"] and .ram[0].period == 12'
light "a fan's two bars go round in the time of the slower one" '{"scene": {"effect": "aurora"}, "roles": {"fans.side": {"inner": {"effect": "rain"}}, "fans.top": {"inner": {"effect": "drift", "period": 90}}, "fans.bottom": {"inner": {"gradient": ["ff0000", "0000ff"]}}}}' '
  ._paint | [.["fans.side", "fans.top", "fans.bottom"] | map(.period)] == [[40, 40], [90, 90], [null, 40]]'
light "scene.roles narrows it, scene null is none" '{"scene": {"effect": "drift", "roles": ["rings", "strimer.gpu"]}}' '
  (._paint | keys) == ["pump.ring", "screen.main.ring", "strimer.gpu"] and ._coverage["fans.side"] == "palette"
  and (compile($T | .scene = null; $P; $M; $C) == compile($T | del(.scene); $P; $M; $C))'
light "fans: each bar on its own, or both at once" '{"roles": {"fans": {"inner": {"effect": "breathe", "floor": 0.6}, "outer": {"gradient": ["ff0000", "#00FF00"], "reverse": true}}, "fans.top": {"gradient": ["ff0000", "00ff00"]}, "fans.side": {"outer": "0000ff"}}}' '
  ([._paint["fans.bottom"][] | [.part, .kind, .effect, .colors, .floor, .reverse]] == [["top", "loop", "breathe", ["ff0000", "0000ff", "00ff00"], 0.6, false], ["bottom", "gradient", null, ["ff0000", "00ff00"], null, true]])
  and ([._paint["fans.top"][] | [.part, .kind]] == [["all", "gradient"]]) and ([._paint["fans.side"][] | .part] == ["top"])
  and ._roles["fans.side"].fans == {top: "ff0000", bottom: "0000ff"}'
light "a built-in effect stays in the role, its gaps filled from the palette and the motion" '{"motion": {"speed": 3}, "roles": {"fans": {"mode": "Meteor"}, "fans.top": {"inner": {"mode": "Runway", "colors": ["ff0000"], "speed": 1}, "outer": "00ff00"}, "rings": {"mode": "Tide", "direction": "CounterClockwise", "brightness": 2}}}' '
  {mode: "Meteor", colors: ["ff0000", "0000ff", "00ff00"], speed: 3, direction: "Clockwise"} as $m
  | .fans == {top: $m, bottom: $m} and ._roles["fans.top"].fans == {top: {mode: "Runway", colors: ["ff0000"], speed: 1, direction: "Clockwise"}, bottom: "00ff00"}
    and ._roles["pump.ring"].rings == {mode: "Tide", colors: ["ff0000", "0000ff", "00ff00"], speed: 3, direction: "CounterClockwise", brightness: 2} and moving_of(.; $T) == null'
light "the scene leaves a bar beside a built-in effect to the palette" '{"scene": {"effect": "drift"}, "roles": {"fans": {"inner": {"mode": "Meteor"}}, "fans.top": {"inner": "123456"}}}' '
  ._paint["fans.side"] == null and ._roles["fans.side"].fans.bottom == "00ff00"
  and ([._paint["fans.top"][] | [.part, .effect]] == [["bottom", "drift"]]) and ._roles["fans.top"].fans.top == "123456"'
light "Strimers: one colour, too few colours, strands" '{"roles": {"strimers": "ff8000", "strimer.gpu": {"strands": [{"mode": "Wave", "colors": ["ff0000", "00ff00"]}, {"mode": "Rainbow", "speed": 4}]}}}' '
  ._roles["strimer.atx24"].strimers == {mode: "Static", colors: ["ff8000", "ff8000", "ff8000", "ff8000", "ff8000", "ff8000"], speed: 2, direction: "Clockwise"}
  and ._roles["strimer.gpu"].strimers.strands == [{mode: "Wave", colors: ["ff0000", "00ff00"], speed: 2, direction: "Clockwise"}, {mode: "Rainbow", colors: ["ff0000", "0000ff", "00ff00"], speed: 4, direction: "Clockwise"}]
  and ._roles["strimer.gpu"].strimers.mode == "Static" and (._paint | not)
  and compile($T | .roles.strimers = {mode: "Meteor", colors: ["ff0000", "0000ff"]}; $P; $M; $C).strimers.colors == ["ff0000", "0000ff", "ff0000", "0000ff", "ff0000", "0000ff"]'
LIGHT_PROF=$PROF light "an effect's colours are calibrated for the light that shows them" '{"scene": {"effect": "drift", "colors": ["ffc048", "ffd0e6"]}}' '
  ._paint["strimer.gpu"][0].colors[0] == "ff9939" and ._paint["fans.side"][0].colors[1] == "ff6699" and ._roles["fans.side"].fans.top != "ffc048"'
light "no profile: the scene is told, nothing is painted" '{"scene": {"effect": "ember"}}' '
  compile($T; null; $M; $C) | (has("_paint") | not) and moving_of(.; $T) == "ember"'
problems() {   # problems <name> <theme fields> <expected messages, a JSON list>
  jq --argjson x "$2" '. * $x' "$T/rgb.json" >"$T/light.json"
  if out=$(tj "$T/light.json" "$PROF" '[$T | v3_problems($L; $P)]' 2>&1) && jq -e --argjson w "$3" '. == $w' <<<"$out" >/dev/null 2>&1; then ok "$1"; else bad "$1" "$out"; fi
}
problems "all of it is a valid theme" '{"scene": {"_why": "slow", "effect": "aurora", "colors": ["ff0000", "00ff00"], "period": 90, "floor": 0.7, "spread": 0, "reverse": true, "roles": ["fans", "pump.ring", "ram"]},
  "roles": {"fans": {"inner": {"gradient": ["ff0000", "00ff00"]}, "outer": {"effect": "drift"}}, "fans.top": {"mode": "Static", "colors": ["ff0000", "00ff00", "0000ff"]}, "fans.side": ["ff0000", "00ff00"],
            "strimers": {"strands": [{"mode": "Paint", "colors": ["ff0000"]}]}, "strimer.gpu": {"mode": "Wave", "colors": ["ff0000"]}, "rings": {"mode": "Hourglass", "brightness": 4}, "ram": {"effect": "rain"}}}' '[]'
problems "a built-in effect beside a painted bar" '{"roles": {"fans": {"inner": {"mode": "Meteor"}, "outer": "ff0000"}, "fans.side": {"outer": {"effect": "drift"}}}}' \
  '["roles.fans.side: both bars must be the same kind, or one a plain colour: a fan can'"'"'t show a built-in mode beside an effect or a gradient"]'
problems "modes: unknown, not on this device, not on a strand" '{"roles": {"fans": {"mode": "Nope"}, "rings": {"mode": "Racing"}, "strimers": {"strands": [{"mode": "Meteor"}, {}]}}}' \
  '["roles.fans.mode \"Nope\" is not a lian-li-linux RgbMode", "roles.rings.mode \"Racing\" is not built into this ring; \"lumenaire effects\" lists what is",
    "roles.strimers.strands[0].mode \"Meteor\" is not built into a strand; it has Off, Rainbow, Wave, Static, Breathing, RainbowMorph, Paint", "roles.strimers.strands[1] needs a mode"]'
problems "values out of range, keys that do nothing" '{"roles": {"fans": {"mode": "Meteor", "colors": [], "speed": 7, "period": 20}, "rings": {"colors": ["ff0000"]}, "gpu": {"effect": "drift"}, "strimers": {"effect": "breathe", "period": 8}}}' \
  '["roles.fans.colors must be a list of 1-6 colours, 6 hex digits each", "roles.fans.speed must be a whole number 0-4",
    "roles.fans.period is not a key of a built-in effect (mode, colors, speed, direction, brightness)",
    "roles.rings must be one colour, 6 hex digits, or an object with an effect, a gradient or a mode",
    "roles.gpu can'"'"'t take an effect: only the fans, Strimers, rings and RAM can"]'
problems "the likeliest mistakes say what to write instead" '{"roles": {"fans": {"mode": "aurora"}, "strimers": {"mode": "rainbow"}, "rings": {"mode": "Wave", "direction": "Left"}, "fans.top": {"mode": "Hourglass"}, "fans.side": 5}}' \
  '["roles.fans.mode \"aurora\" is an effect, not a built-in mode: use {\"effect\": \"aurora\"}", "roles.strimers.mode \"rainbow\" is written Rainbow",
    "roles.rings.direction must be Clockwise, CounterClockwise, Up, Down, Spread or Gather", "roles.fans.top.mode \"Hourglass\" is not built into these fans; \"lumenaire effects\" lists what is",
    "roles.fans.side must be a colour, a list of 1-4 (one per fan), an effect, a gradient, a mode, or its bars: {inner, outer}"]'
problems "a colour with a line end is none, and one colour can breathe" '{"palette": {"primary": "ff0000\n"}, "scene": {"effect": "breathe", "colors": ["ff0000"]}, "roles": {"rings": {"effect": "drift", "colors": ["ff0000"]}}}' \
  '["palette.primary must be 6 hex digits", "roles.rings.colors must be a list of 2-8 colours, each a 6-digit hex"]'
problems "a scene with nothing right in it" '{"scene": {"effect": "disco", "roles": ["gpu"], "colors": ["ff0000"]}}' \
  '["scene.effect must be drift, breathe, aurora, ember, rain or sea", "scene.colors must be a list of 2-8 colours, each a 6-digit hex", "scene.roles: \"gpu\" is not a light an effect can reach (fans, strimers, rings, ram, or a role such as fans.side)"]'
echo '{"v": 3, "palette": {"primary": "ff0000"}, "roles": {"fans": {"mode": "Transformation"}, "strimers": {"mode": "Racing"}}}' >"$T/light.json"
check "devices nobody measured take any known mode; a Strimer's is only held to the table in a draft" "$T/light.json" "$PROF" '
  ($P | .devices |= map_values(.family |= (if . == "Tlv2Led" then "SlInf" else . end))) as $q
  | [$T | v3_problems($L; $q)] == [] and [$T | v3_problems($L; null)] == [] and ([$T | v3_problems($L + {strict: true}; $q)] | length) == 1
    and [$T | v3_problems($L; $P)] == ["roles.fans.mode \"Transformation\" is not built into these fans; \"lumenaire effects\" lists what is"]'
echo '{"v": 3, "palette": {"primary": "ff0000", "secondary": "00ff00", "accent": "0000ff"}, "scene": {"effect": "drift", "roles": ["ram"]}, "roles": {"rings": {"mode": "Runway"}, "strimers": {"mode": "Endless"},
  "fans": {"inner": {"effect": "ember"}, "outer": "00ff00"}, "strimer.gpu": {"strands": [{"mode": "Wave"}, {"mode": "Static"}]}, "fans.top": {"gradient": ["ff0000", "00ff00"], "reverse": true}}}' >"$T/light.json"
check "explain: what a light shows, with as many colours as its device takes" "$T/light.json" "$T/p-nocal.json" '
  [explain_rows($T; $P; $M; $C; $L)[] | {(.role): .value}] | add
  | .["pump.ring"] == "Runway ff0000,0000ff speed 2 Clockwise" and .["strimer.atx24"] == "Endless ff0000,00ff00 speed 2 Clockwise"
    and .["fans.side"] == "inner ember ff0000,0000ff,00ff00 period 20 floor 0.35 spread 0.5 outer 00ff00" and .["fans.top"] == "gradient ff0000,00ff00 reverse"
    and .["strimer.gpu"] == "strands Wave ff0000,0000ff,00ff00,ff0000,0000ff,00ff00 speed 2 Clockwise | Static ff0000 speed 2 Clockwise"
    and (.ram | startswith("drift ff0000,0000ff,00ff00 period 60"))'

echo "# docs/THEMES.md: every example is a theme the engine takes"
# A block with a whole theme, or a piece of one: a key of the theme, or a role.
python3 -I - "$repo/docs/THEMES.md" >"$T/examples.jsonl" <<'PY'
import json, re, sys
for block in re.findall(r'^```json\n(.*?)^```', open(sys.argv[1], encoding='utf-8').read(), re.M | re.S):
    try:
        t = json.loads(block)
    except ValueError:
        t = json.loads('{' + block + '}')
    if '_default' in t:      # omarchy-map.json
        continue
    if not {'v', 'roles', 'scene', 'screens', 'alert'} & set(t):
        t = {'roles': t}
    print(json.dumps({'v': 3, 'palette': {'primary': '00c8ff', 'secondary': '8000ff'}, **t}))
PY
n=$(wc -l <"$T/examples.jsonl")
out=$(jq -nc --slurpfile ts "$T/examples.jsonl" --slurpfile p "$PROF" --slurpfile m "$MODELS" --slurpfile c "$PRESETS" \
  --slurpfile l "$LIB/lianli-modes.json" --arg known "$KNOWN" -L "$LIB" 'include "theme"; '"$(<"$LIB/theme-check.jq")"'
    ($l[0] + {known: $known, strict: true}) as $L | $ts[] | [v3_problems($L; $p[0])] as $e
    | select($e != [] or (compile(.; $p[0]; $m[0]; $c[0])._roles | length) == 0) | {theme: ., problems: $e}' 2>&1) || out+=" jq failed"
if (( n >= 10 )) && [[ -z $out ]]; then ok "$n examples: no problems, and they compile"; else bad "$n examples" "$out"; fi
if [[ $(jq -s '[.[] | .. | objects | (.effect, (select(has("gradient")) | "gradient"), (select(has("strands")) | "strands")) | strings] | unique | length' "$T/examples.jsonl") -ge 7 ]]; then
  ok "they show the effects, a gradient and strands"; else bad "they show the effects, a gradient and strands"; fi

echo "# engine: theme_eff, validate_theme, explain (fixture HOME)"
H=$T/home; TD=$H/.config/pc-lights/themes
mkdir -p "$TD/sakura/media/pump" "$TD/sakura/us88" "$TD/sakura2/media/pump" "$TD/sakura2/us88" "$TD/palette"
for d in sakura sakura2; do
  for f in fan-a fan-b fan-c fan-d fan-e pump; do : >"$TD/$d/media/$f.mp4"; done
  : >"$TD/$d/media/pump/1.mp4"; echo '{}' >"$TD/$d/us88/us88-sakura.template.json"
done
cp "$V3" "$TD/sakura/theme.json"
cp "$T/sakura.v2.json" "$TD/sakura2/theme.json"
cp "$T/palette-only.json" "$TD/palette/theme.json"
echo sakura >"$H/.config/pc-lights/scheme"
cat >"$T/over.sh" <<'EOF'
# PROFILE is an override point set here (the engine never reads it from the
# environment: profile.sh sets it at load time).
PROFILE=$T_PROF
logger() { :; }
systemctl() { echo "blocked: systemctl $*" >&2; return 1; }
openrgb() { echo "blocked: openrgb" >&2; return 1; }
daemon_call() { return 1; }
if [[ -n ${T_CALL:-} ]]; then eval "$T_CALL"; exit $?; fi
EOF
eng() { env HOME="$H" T_PROF="${T_PROFILE:-$PROF}" PCL_MODELS="$MODELS" PCL_TEST_OVERRIDES="$T/over.sh" "$PCL" "$@"; }
ecall() { T_CALL=$1 eng status; }
if out=$(ecall 'scheme_file' 2>&1) && [[ $out == "$H/.cache/pc-lights/compiled/sakura."*.json ]] &&
   [[ $(jq -S 'del(._roles, ._coverage, ._compiled, .palette)' "$out") == "$(jq -S 'del(._roles)' "$FX/eff.sakura.json")" ]]; then
  ok "scheme_file compiles a v3 theme into \$CACHE/compiled/<name>.<sha12>.json"
else bad "scheme_file compiles a v3 theme" "$out"; fi
if [[ $(jq -r '._compiled | "\(.theme_sha256 | length) \(.profile_sha256 | length)"' "$out") == "64 64" ]]; then ok "_compiled carries theme and profile sha256"
else bad "_compiled carries theme and profile sha256"; fi
out2=$(ecall 'scheme_file' 2>&1); if [[ $out2 == "$out" && $(find "$H/.cache/pc-lights/compiled" -name 'sakura.*' | wc -l) == 1 ]]; then ok "cache hit, one copy per theme"
else bad "cache hit, one copy per theme" "$out2"; fi
out=$(T_CALL='THEME=sakura2 scheme_file' eng status 2>&1); if [[ $out == "$TD/sakura2/theme.json" ]]; then ok "v2 theme: EFF is theme.json itself"
else bad "v2 theme: EFF is theme.json itself" "$out"; fi
if out=$(ecall 'validate_theme sakura && validate_theme sakura2 && validate_theme palette && echo VALID' 2>&1) && [[ $out == *VALID ]]; then
  ok "validate_theme: v3 sakura, v2 sakura, palette-only all valid"
else bad "validate_theme: v3 sakura, v2 sakura, palette-only all valid" "$out"; fi
rm "$TD/sakura/media/fan-e.mp4"
if out=$(ecall 'validate_theme sakura' 2>&1); then bad "validate_theme: missing media is reported" "$out"
elif [[ $out == *"missing file $TD/sakura/media/fan-e.mp4"* ]]; then ok "validate_theme: missing media is reported"
else bad "validate_theme: missing media is reported" "$out"; fi
: >"$TD/sakura/media/fan-e.mp4"
jq '.roles.strimers.mode = "Nope"' "$V3" >"$TD/palette/theme.json"
if out=$(ecall 'validate_theme palette' 2>&1); then bad "validate_theme: bad v3 value dies" "$out"
elif [[ $out == *'roles.strimers.mode "Nope" is not a lian-li-linux RgbMode'* ]]; then ok "validate_theme: bad v3 value dies with the reason"
else bad "validate_theme: bad v3 value dies with the reason" "$out"; fi
jq -s 'map(select(.scene.colors or .roles)) | {v: 3, palette: .[0].palette, scene: (map(.scene | values)[0])}
    + {roles: (map(.roles | select(. != null and ([.. | objects | has("effect") or has("strands")] | any))) | add)}' "$T/examples.jsonl" >"$TD/palette/theme.json"
if out=$(ecall 'validate_theme palette && echo VALID' 2>&1) && [[ $out == *VALID ]] && jq -e '.scene and (.roles | length) >= 3' "$TD/palette/theme.json" >/dev/null; then
  ok "validate_theme: scene, effects and strands together are valid, compiled form and all"
else bad "validate_theme: scene, effects and strands together" "$out $(cat "$TD/palette/theme.json")"; fi
cp "$T/palette-only.json" "$TD/palette/theme.json"
if out=$(T_PROFILE=$T/none.json ecall 'validate_theme sakura' 2>&1); then bad "v3 without a profile dies" "$out"
elif [[ $out == *"no hardware profile; run: pc-lights detect"* ]]; then ok "v3 without a profile dies before anything (run: pc-lights detect)"
else bad "v3 without a profile dies" "$out"; fi
if out=$(T_PROFILE=$T/none.json ecall 'validate_theme sakura2 && echo VALID' 2>&1) && [[ $out == *VALID ]]; then ok "v2 without a profile still validates"
else bad "v2 without a profile still validates" "$out"; fi
if out=$(eng explain sakura 2>&1) && grep -q '^fans.side  *group  *inner ff4a9a outer ff1a70' <<<"$out" &&
   grep -q '^screen.fan1  *theme  *video media/fan-a.mp4 @180 (model 0 + mount 180)' <<<"$out" &&
   grep -q '^mouse  *unmanaged' <<<"$out"; then ok "explain: role, source, value, device"
else bad "explain: role, source, value, device" "$out"; fi
# explain.sakura.txt is what the engine printed before there was moving light.
if out=$(diff "$here/explain.sakura.txt" <(eng explain sakura 2>&1)); then ok "explain: a theme without moving light reads as it did before there was any"
else bad "explain: a theme without moving light reads otherwise than before" "$out"; fi
if out=$(eng explain palette --json 2>&1) && jq -e '.schema == 3 and .calibrated and ([.rows[] | select(.role == "fans.side")][0].source == "palette")' <<<"$out" >/dev/null; then
  ok "explain --json: palette-only theme, calibration applied"
else bad "explain --json" "$out"; fi
if out=$(eng explain sakura2 2>&1) && grep -q '^screen.pump  *theme  *video media/pump.mp4 @90' <<<"$out"; then ok "explain: v2 theme"
else bad "explain: v2 theme" "$out"; fi

echo "# $passed passed, $failed failed"
(( failed == 0 ))
