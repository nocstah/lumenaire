# lib/pc-lights/theme.jq — theme v3: role resolution, palette derivation,
# calibration and screens by role/model (portability plan §4 and §5).
#
# A jq module: only defs, nothing runs at load time. Load it with
#   jq -L "$PCL_LIB" 'include "theme"; compile($T; $P; $M)' ...
# It is the single implementation shared by compile (theme.sh), themes
# --json (json.sh), the editor and migrate's identity check (migrate.sh).
# What checks and explains a theme is in theme-check.jq, spliced in after it:
# the panel asks for themes --json all the time, and jq reads this file anew
# each time, so it holds only what that needs.
#
# Owner: WP3 (theme v3)
# Public entry points (everything else is th_* internals):
#   compile($T; $P; $M)             EFF: the v2-shaped superset (+_roles, _coverage, _compiled)
#   compile($T; $P; $M; $C)         the same with calibration presets ($C = calibration-presets.json)
#   coverage($T; $P; $M)            {summary, roles, counts, missing} for v2 and v3 themes
#   coverage_of($eff)  coverage_v2($T; $P)   the same summary from an already compiled EFF, of a v2 theme
#   v2_projection($P)               the identity-check view of a v2 file or an EFF (migrate)
#   moving_of($eff; $T)             the effect a compiled theme moves with, or null
#   light_kind($kind)  light_fill($kind; $d; $mo)  light_least($effect; $k; $blend)   one lighting value (below)
#   calibrate_hex($cls)             one colour through a calibration class (tests, tools)
#   led_safe_hex                    the auto-theme LED treatment (hue kept, S = V = 1)
#   role_kind  role_group  screen_roles($P)  models($M)
# $P may be null or {} (no profile): compile then emits only the legacy keys.

# ---- colours ------------------------------------------------------------------
# \\z, not $: that one lets a line end through.
def th_hex: type == "string" and test("^#?[0-9a-fA-F]{6}\\z");
def th_rgb: ltrimstr("#") | ascii_downcase | explode
  | map(if . >= 97 then . - 87 else . - 48 end) | [.[0] * 16 + .[1], .[2] * 16 + .[3], .[4] * 16 + .[5]];
def th_byte: round | if . < 0 then 0 elif . > 255 then 255 else . end;
def th_tohex: map(th_byte | "0123456789abcdef"[(. / 16 | floor):(. / 16 | floor) + 1] + "0123456789abcdef"[(. % 16):(. % 16) + 1]) | add;
# [r,g,b] 0-255 -> [hue 0-360, saturation 0-1, value 0-1]
def th_hsv: map(. / 255) as [$r, $g, $b] | ([$r, $g, $b] | max) as $mx | ([$r, $g, $b] | min) as $mn | ($mx - $mn) as $d
  | (if $d == 0 then 0 elif $mx == $r then 60 * (($g - $b) / $d)
     elif $mx == $g then 60 * (($b - $r) / $d + 2) else 60 * (($r - $g) / $d + 4) end) as $h
  | [(if $h < 0 then $h + 360 else $h end), (if $mx == 0 then 0 else $d / $mx end), $mx];
def th_fromhsv: . as [$h, $s, $v] | ($h / 60) as $x | ($x | floor) as $i | ($x - $i) as $f
  | ($v * (1 - $s)) as $p | ($v * (1 - $s * $f)) as $q | ($v * (1 - $s * (1 - $f))) as $t
  | (if $i % 6 == 0 then [$v, $t, $p] elif $i % 6 == 1 then [$q, $v, $p] elif $i % 6 == 2 then [$p, $v, $t]
     elif $i % 6 == 3 then [$p, $q, $v] elif $i % 6 == 4 then [$t, $p, $v] else [$v, $p, $q] end)
  | map(. * 255);
def th_mix($a; $b; $f): [($a | th_rgb), ($b | th_rgb)] | transpose | map(.[0] + (.[1] - .[0]) * $f) | th_tohex;
# The auto-theme treatment: keep the hue, push saturation and value to 1.
# Near-neutral colours (S < 0.15: white, greys) stay as they are; forcing
# them would turn white into red.
def led_safe_hex: if th_hex | not then . else
  (th_rgb | th_hsv) as $c | if $c[1] < 0.15 then . else [$c[0], 1, 1] | th_fromhsv | th_tohex end end;
# Apply f to every colour inside a role value (strings, gradient stops, lists);
# "_" keys and the non-colour fields are left alone.
def th_map_hex(f): if type == "string" then (if th_hex then f else . end)
  elif type == "array" then map(th_map_hex(f))
  elif type == "object" then with_entries(if (.key | startswith("_")) or (.key | IN("mode", "direction", "span", "speed", "brightness", "blend"))
                                           then . else .value |= th_map_hex(f) end)
  else . end;

# ---- calibration (plan §5; identity when the class is missing) ----------------
# For (R,G,B): 1. gain per channel; then, only when R is the largest channel,
# 2. warm cut (hue 0-70°, G/R > warm_gr_max): G' = R·max, B' = B·(max/(G/R));
# 3. pink cut (hue 290-360°, G/R > pink_gr_max): G' = R·max, B' = min(B, R·pink_br_max).
def calibrate_hex($cls): if $cls == null or (th_hex | not) then . else
  th_rgb | (if $cls.gain then [.[0] * $cls.gain[0], .[1] * $cls.gain[1], .[2] * $cls.gain[2]] | map(th_byte) else . end)
  | . as [$R, $G, $B] | (th_hsv) as [$hue, $sat]
  # Near-neutrals (whites, greys) pass unchanged, as CALIBRATION.md says and
  # led_safe_hex does: white's hue reads 0, which the warm cut took for red
  # (ffffff became ff4d4d on the fans).
  | if $R <= 0 or $R < $G or $R < $B or $sat < 0.15 then .
    elif $cls.warm_gr_max != null and $hue >= 0 and $hue <= 70 and ($G / $R) > $cls.warm_gr_max then
      ($cls.warm_gr_max / ($G / $R)) as $f | [$R, ($R * $cls.warm_gr_max | round), ($B * $f | round)]
    elif $cls.pink_gr_max != null and $hue >= 290 and $hue < 360 and ($G / $R) > $cls.pink_gr_max then
      [$R, ($R * $cls.pink_gr_max | round),
       (if $cls.pink_br_max != null then [$B, ($R * $cls.pink_br_max | round)] | min else $B end)]
    else . end
  | th_tohex end;

# ---- models (lib/pc-lights/models.json, WP2) ----------------------------------
# Normalised to {lcd: {Family: {aspect, media, orientation, ...}}, class: {Family: cls}}.
# Accepts {lcd|lcds|screens: {...}, class|classes|led|leds: {...}} or a flat
# {Family: {aspect...} | {class}} table; falls back to the plan §4 table.
def th_default_models: {
  lcd: {
    TlFlexLcd: {aspect: "square", media: [400, 400], orientation: 0},
    TlLcd: {aspect: "square", media: [400, 400], orientation: 0},
    Tlv2Lcd: {aspect: "square", media: [400, 400], orientation: 0},
    SlInfFlexLcd: {aspect: "square", media: [400, 400], orientation: 0},
    Slv3Lcd: {aspect: "square", media: [400, 400], orientation: 0},
    HydroShift2OledCurveLcd: {aspect: "wide-curve", media: [2288, 1080], orientation: 90, max_fps: 60, transcode_cap_mb: 256},
    UniversalScreen: {aspect: "strip", media: [1920, 480], orientation: 90, templates: true},
    UniversalScreenDesktop: {aspect: "strip", media: [1920, 480], orientation: 90, templates: true},
    Vision9p2: {aspect: "strip", media: [1920, 464], orientation: 90},
    Vision9p2Desktop: {aspect: "strip", media: [1920, 464], orientation: 90},
    Lancool207: {aspect: "wide", media: [1472, 720], orientation: 0},
    Lancool207Desktop: {aspect: "wide", media: [1472, 720], orientation: 0},
    HydroShiftLcd: {aspect: "round", media: [480, 480], orientation: 0},
    HydroShift2Lcd: {aspect: "round", media: [480, 480], orientation: 0},
    HydroShift2LcdDesktop: {aspect: "round", media: [480, 480], orientation: 0},
    Galahad2Lcd: {aspect: "round", media: [480, 480], orientation: 0}
  },
  class: {
    Tlv2Led: "tl_fan", TlFan: "tl_fan", TlLed: "tl_fan", Tlv2: "tl_fan",
    Slv3Led: "fan", SlInf: "fan", Clv1: "fan", Ene6k77: "fan", EdgeHub: "fan", WirelessV150: "fan",
    WirelessStrimer: "strimer", StrimerPlus: "strimer",
    HydroShift2OledCurveLed: "ring", HydroShiftLed: "ring", Galahad2Trinity: "ring",
    UniversalScreenLighting: "ring", WirelessLed88: "ring", WirelessLc217: "ring",
    Galahad2Led: "ring", WirelessAio: "ring"
  }
};
def models($M): if ($M | type) != "object" or ($M | length) == 0 then th_default_models else
  ($M | with_entries(select(.key | startswith("_") | not))) as $m
  | {lcd: ($m.lcd // $m.lcds // $m.screens // $m.models
           // ($m | with_entries(select(.value | type == "object" and has("aspect"))))),
     class: (($m.class // $m.classes // $m.led // $m.leds
              // ($m | with_entries(select(.value | type == "object" and (.class | type) == "string"))))
             | map_values(if type == "object" then .class else . end))}
  | if (.lcd | length) == 0 then .lcd = th_default_models.lcd else . end
  | if (.class | length) == 0 then .class = th_default_models.class else . end end;

# ---- roles --------------------------------------------------------------------
# kind: fan strimer ring gpu board ram peripheral screen (null = not lighting)
def role_kind: if startswith("fans.") then "fan" elif startswith("strimer.") then "strimer"
  elif endswith(".ring") or . == "pump.logo" then "ring"
  elif . == "gpu" then "gpu" elif . == "board" or . == "board.argb" then "board" elif . == "ram" then "ram"
  elif IN("keyboard", "mouse", "mousepad", "headset") or startswith("ledstrip.") or startswith("other.") then "peripheral"
  elif test("^screen\\.(fan|aux)[0-9]+$") or IN("screen.pump", "screen.main") then "screen"
  else null end;
# The theme's group key a role falls back to (null: none).
def role_group: role_kind as $k
  | if $k == "fan" then "fans" elif $k == "strimer" then "strimers" elif $k == "ring" then "rings"
    elif . == "board.argb" then "board" elif $k == "peripheral" then "peripherals" else null end;
def th_group_kind: {fans: "fan", strimers: "strimer", rings: "ring", gpu: "gpu", board: "board", ram: "ram", peripherals: "peripheral"}[.];
# The v2 key a kind's partial lives under.
def th_v2key: {fan: "fans", strimer: "strimers", ring: "rings", gpu: "gpu", board: "board", ram: "ram", peripheral: "peripheral"}[.];
def th_role_dev($P): ($P.roles[.] // {}) as $r | ($r.device // ($r.devices // [])[0]) as $k
  | if $k then ($P.devices[$k] // {}) + {_key: $k} else null end;
# Calibration class of a role: its device's family through the model table,
# otherwise the kind (fan roles on a non-TL family calibrate as "fan").
def th_class($P; $MM): . as $R | ($R | role_kind) as $k | ($R | th_role_dev($P)) as $d
  | ($MM.class[$d.family // ""] // null) // (if $k == "fan" then "fan" else $k end);
def th_screen_rank: if test("^screen\\.fan[0-9]+$") then [0, (.[10:] | tonumber)] elif . == "screen.pump" then [1, 0]
  elif . == "screen.main" then [2, 0] elif test("^screen\\.aux[0-9]+$") then [3, (.[10:] | tonumber)] else [9, 0] end;
# Screen roles in apply order: screen.fan1..n, screen.pump, screen.main, screen.aux*.
def screen_roles($P): [($P.roles // {}) | keys_unsorted[] | select(role_kind == "screen")] | sort_by(th_screen_rank);

# ---- palette and derivation (plan §5 table) -----------------------------------
def th_palette($T): ($T.palette // {}) as $p
  | ($p.primary // "ffffff") as $pr | ($p.secondary // $pr) as $se
  | $p + {primary: $pr, secondary: $se, accent: ($p.accent // th_mix($pr; $se; 0.5))};
# The colours derivation draws from: led_safe (default on) treats derived values only.
def th_dpal($pal): if $pal.led_safe == false then $pal
  else $pal + {primary: ($pal.primary | led_safe_hex), secondary: ($pal.secondary | led_safe_hex),
               accent: ($pal.accent | led_safe_hex)} end;
# The same for a theme, and whether its accent is only the mix of the other two.
def th_base($T): th_dpal(th_palette($T)) + (if ($T.palette // {}).accent == null then {mixed: true} else {} end);
def th_derive($R; $kind; $d; $mo):
  if $kind == "fan" then {inner: $d.primary, outer: $d.secondary}
  elif $kind == "strimer" then {mode: ($mo.mode // "Drizzling"), colors: [$d.primary, $d.secondary, $d.accent, $d.primary, $d.secondary, $d.accent],
                                speed: ($mo.speed // 2), direction: ($mo.direction // "Clockwise")}
  elif $kind == "ring" or $kind == "board" then $d.accent
  elif $kind == "gpu" then {gradient: [$d.primary, $d.secondary]}
  elif $kind == "ram" then {gradient: [$d.primary, $d.accent, $d.secondary], span: "across"}
  elif $kind == "peripheral" and $R == "keyboard" then $d.primary
  else null end;
def th_nounder: if type == "object" then with_entries(select(.key | startswith("_") | not)) else . end;

# ---- one lighting value (docs/THEMES.md "Moving light") ---------------------------
# What a fan bar, a fan group, a ring, a Strimer or the RAM may be set to, by
# its kind: "colour", "list" (one per fan), "mode" (built into the device),
# "strands" (a mode per strand of a cable), "gradient" (still, LED by LED) and
# "effect" (ours). Lumenaire draws the last two itself: they compile into
# _paint, which effects.py reads, and their role keeps a plain v2 value too.
#
# The effects, their defaults and limits. effects.py has the same ones and
# tests/theme/run.sh compares them: this copy is here so that listing or
# checking a theme starts no Python. least: the shortest period, in seconds:
# so many, and so many more per colour, so that nothing flashes; least_wheel:
# the same for colours that go round the wheel ("blend").
def light_limits: {colors: [2, 8], period: [8, 600], floor: [0, 1], spread: [0, 1], breath: 3, blend: ["straight", "wheel"]};
def light_effects: [
  {name: "drift", text: "The colours slide slowly along every light.", defaults: {period: 60, floor: 1, spread: 0.5, reverse: false, blend: "straight"}, least: [2, 1], least_wheel: [0, 3]},
  {name: "breathe", text: "The light breathes, and moves to the next colour at each low point.", defaults: {period: 24, floor: 0.45, spread: 0.5, reverse: false, blend: "straight"}, least: [0, 3], least_wheel: [0, 7]},
  {name: "aurora", text: "Slow curtains of colour cross, brighten and fade.", defaults: {period: 40, floor: 0.5, spread: 0.5, reverse: false, blend: "straight"}, least: [7, 1], least_wheel: [34, 2]},
  {name: "ember", text: "Every spot glows and dims on its own, like coals.", defaults: {period: 20, floor: 0.35, spread: 0.5, reverse: false, blend: "straight"}, least: [18, 0], least_wheel: [34, 2]},
  {name: "rain", text: "Soft drops light up here and there on a dim base, and fade.", defaults: {period: 14, floor: 0.25, spread: 0.5, reverse: false, blend: "straight"}, least: [11, 1], least_wheel: [13, 2]},
  {name: "sea", text: "Waves roll through each other: the first colour lies in the troughs, the last on the crests.", defaults: {period: 30, floor: 0.3, spread: 0.5, reverse: false, blend: "straight"}, least: [0, 6], least_wheel: [0, 10]} ];
# The groups a scene can cover; the GPU, the board and peripherals keep the palette.
def light_groups: ["fans", "strimers", "rings", "ram"];
def light_defaults($name): (light_effects | map(select(.name == $name))[0].defaults) // {};
# The shortest period of an effect with $k colours, blended as $blend says.
def light_least($name; $k; $blend): (light_effects | map(select(.name == $name))[0] | if $blend == "wheel" then .least_wheel else .least end // [0, 0]) as [$a, $b]
  | [light_limits.period[0], $a + $b * $k] | max;
# "straight" is what no word means, so only the other one is ever written down.
def light_blend: if .blend == "wheel" then {blend} else {} end;
# A list of colours as a mode that takes $lo to $hi of them gets it.
def light_fit($lo; $hi): . as $c | ($c | length) as $n
  | if $n == 0 then . elif $n > $hi then $c[:$hi] elif $n < $lo then [range($lo) | $c[. % $n]] else . end;

# null: not a value of its own, as a Strimer's {speed: 1}, which the levels
# below fill in, or a fan's {inner, outer}.
def light_kind($kind): if type == "string" then "colour" elif type == "array" then "list" elif type != "object" then null
  elif .effect != null then "effect" elif $kind == "strimer" and .strands != null then "strands"
  elif .gradient != null then "gradient" elif .mode != null then "mode" else null end;
# Whether a value (of a role or a group) is one that v2 has no form for. All
# the rest takes the path it took before there were any, byte for byte.
def th_new($kind): light_kind($kind) as $x
  | if $kind == "fan" then ($x | IN("effect", "gradient", "mode")) or (type == "object" and ([.inner, .outer] | any(type == "object")))
    elif $kind == "ring" then $x | IN("effect", "gradient", "mode")
    elif $kind == "strimer" then $x | IN("colour", "effect", "gradient", "strands")
    elif $kind == "ram" then $x == "effect"
    else false end;
# The palette as an effect's colours. An accent the theme leaves out is the mix
# of the other two, the very grey that going round the wheel is there to avoid.
def light_palette($d): if .blend == "wheel" and $d.mixed == true then [$d.primary, $d.secondary] else [$d.primary, $d.accent, $d.secondary] end;
# One value (one bar of a fan) with nothing left out: the palette's colours
# ($d), the theme's motion ($mo) and the effect's own defaults.
def light_fill($kind; $d; $mo): light_kind($kind) as $x
  | def tempo: {speed: (.speed // $mo.speed // 2), direction: (.direction // $mo.direction // "Clockwise")}
      + (if .brightness != null then {brightness} else {} end);
    if $x == "effect" then
      light_defaults(.effect) as $df | (.colors // light_palette($d)) as $c
      | {effect, colors: $c, period: ([.period // $df.period, light_least(.effect; $c | length; .blend)] | max), floor: (.floor // $df.floor),
         spread: (.spread // $df.spread), reverse: (.reverse == true)} + light_blend
    elif $x == "gradient" and $kind != "ram" and $kind != "gpu" then {gradient, reverse: (.reverse == true)} + light_blend
    elif $x == "mode" and ($kind == "fan" or $kind == "ring") then {mode, colors: (.colors // [$d.primary, $d.accent, $d.secondary])} + tempo
    elif $x == "strands" then {strands: [.strands[] | {mode, colors: (.colors // [$d.primary, $d.accent, $d.secondary])} + tempo]}
    else . end;
# A fan plays one loop, so its two bars ({inner, outer}, filled) go round in the
# same time: the slower one's. Two rounds of one in one of the other would need
# twice the memory, which a group of three or four fans hasn't got.
def light_beside: ([.inner, .outer | objects | .period // empty] | select(length == 2) | max) as $p
  | .inner.period = $p | .outer.period = $p;
# A filled value in the v2 shape of its kind.
def light_plain($kind; $mo): light_kind($kind) as $x
  | def still($c): {mode: "Static", colors: ($c | light_fit(6; 6)), speed: ($mo.speed // 2), direction: ($mo.direction // "Clockwise")};
    if $kind == "ram" then (if $x == "effect" then {gradient: .colors, span: "across"} else . end)
    elif $kind == "strimer" then
      if $x == "colour" then still([.]) elif $x == "effect" then still(.colors) elif $x == "gradient" then still(.gradient)
      elif $x == "strands" then still([.strands[].colors[0]]) + {strands}
      elif $x == "mode" and ((.colors | type) == "array") then .colors |= light_fit(6; 6) else . end
    elif $kind == "fan" or $kind == "ring" then (if $x == "effect" then .colors[0] elif $x == "gradient" then .gradient[0] else . end)
    else . end;
# What effects.py draws for a filled value: one entry of _paint, or nothing.
def light_paint($part; $offset): def low: map(ltrimstr("#") | ascii_downcase);
  if type != "object" then empty
  elif .effect != null then {part: $part, kind: "loop", effect, colors: (.colors | low), period, floor, spread, reverse, offset: $offset} + light_blend
  elif .gradient != null then {part: $part, kind: "gradient", effect: null, colors: (.gradient | low), period: null, floor: null, spread: null,
                               reverse, offset: $offset} + light_blend
  else empty end;

# The scene: one effect for every role in its reach that the theme doesn't set itself.
def scene_value: if (.scene | type) == "object" and .scene.effect != null
  then .scene | {effect, colors, period, floor, spread, reverse, blend} | with_entries(select(.value != null)) else null end;
def scene_covers($T): . as $R | ($R | role_kind | IN("fan", "strimer", "ring", "ram"))
  and any(($T.scene.roles // light_groups)[]; . == $R or . == ($R | role_group));
# {role: 0..1}: where each light the effects can reach is in the case, so that a
# wave passes through it part by part. It goes by the PC, not by the theme.
def light_offsets($P): [($P.roles // {}) | to_entries[] | .key as $R | ($R | role_kind) as $k
    | select(($k | IN("fan", "strimer", "ring", "ram")) and .value.managed != false)
    | {role: $R, at: (if $k == "fan" then 0 elif $k == "strimer" then 1 elif $R == "pump.ring" then 2
                      elif $R == "screen.main.ring" then 3 elif $k == "ring" then 4 else 5 end)}] | sort_by(.at)
  | length as $n | to_entries | map({key: .value.role, value: (.key / $n)}) | from_entries;

# A fans value in any accepted form -> {inner, outer} (one light is both).
def th_fanval: if type == "object" then (if light_kind("fan") != null then {inner: ., outer: .} else . end)
  elif . == null then {} else {inner: ., outer: .} end;

# Resolve one lighting role: {value, source} (value null = skip).
# Order: T.roles[R] // T.roles[group] // the scene // derived; fans resolve
# inner/outer separately and strimers fill missing fields, both from the next
# level down. The scene doesn't paint a bar beside one with a built-in effect:
# a fan can't show both, so that bar keeps the palette's colour.
def th_resolve($R; $T; $d; $mo): ($R | role_kind) as $k | ($R | role_group) as $g
  | ($T.roles // {}) as $tr | $tr[$R] as $own | (if $g then $tr[$g] else null end) as $grp
  | (if $T.scene != null and ($R | scene_covers($T)) then $T | scene_value else null end) as $sv
  | (if $own != null then "theme" elif $grp != null then "group" elif $sv != null then "scene" else "palette" end) as $src
  | if $k == "fan" then
      th_derive($R; $k; $d; $mo) as $dv | ($own | th_fanval) as $o | ($grp | th_fanval) as $gv
      | ($o.inner // $gv.inner) as $in | ($o.outer // $gv.outer) as $out
      | def under($beside): if $beside | light_kind("fan") == "mode" then null else $sv end;
        {value: {inner: ($in // ($out | under(.)) // $dv.inner), outer: ($out // ($in | under(.)) // $dv.outer)}, source: $src}
    elif $k == "strimer" then
      def fields: type == "object" and (th_new("strimer") | not);
      (if ($own | fields) and ($grp | fields) then ($grp | th_nounder) + ($own | th_nounder) else ($own // $grp // $sv | th_nounder) end) as $o
      | {value: (if ($o | th_new("strimer")) or ($o != null and ($o | type) == "object" and ([$o | has("mode", "colors", "speed", "direction")] | all)) then $o
                 else th_derive($R; $k; $d; $mo) + ($o // {} | objects) end), source: $src}
    elif $k == "peripheral" and $own == null and $grp == null then
      {value: th_derive($R; $k; $d; $mo), source: "palette"}
    else {value: ($own // $grp // $sv // th_derive($R; $k; $d; $mo) | th_nounder), source: $src} end;
# A role's resolved value, filled in ({inner, outer} for a fan) -> its v2 partial.
def th_partial($k; $mo): if $k == "fan" then {fans: {top: (.inner | light_plain($k; $mo)), bottom: (.outer | light_plain($k; $mo))}}
  else {($k | th_v2key): light_plain($k; $mo)} end;
def th_fillrole($k; $d; $mo): if $k == "fan" then (.inner |= light_fill($k; $d; $mo)) | (.outer |= light_fill($k; $d; $mo)) | light_beside // .
  else light_fill($k; $d; $mo) end;
def th_paintrole($k; $offset): if $k == "fan" then
    (if .inner == .outer then [.inner | light_paint("all"; $offset)]
     else [(.inner | light_paint("top"; $offset)), (.outer | light_paint("bottom"; $offset))] end)
  elif $k == "strimer" or $k == "ring" then [light_paint("all"; $offset)]
  # A still blend on the RAM is OpenRGB's, as it always was.
  elif $k == "ram" and light_kind($k) == "effect" then [light_paint("all"; $offset)] else [] end;
def th_fans_legacy: with_entries(.key |= (if . == "inner" then "top" elif . == "outer" then "bottom" else . end));

# ---- screens ------------------------------------------------------------------
def th_fits($e; $fam; $MM): $e.model == null or $e.model == $fam
  or ($MM.lcd[$e.model].aspect != null and $MM.lcd[$e.model].aspect == $MM.lcd[$fam].aspect);
def th_pick($v; $i): if ($v | type) == "array" then (if ($v | length) > 0 then $v[$i % ($v | length)] else null end) else $v end;
# {entry, source} for screen role $S (entry null: nothing fits).
def th_screen_entry($S; $T; $P; $MM): ($T.screens // {}) as $ts | ($S | th_role_dev($P)) as $dev | ($dev.family // "") as $fam
  | ($S | th_screen_rank | .[1] | if . > 0 then . - 1 else 0 end) as $i
  | ($S | sub("[0-9]+$"; "")) as $base
  | [ ({e: $ts[$S], src: "theme"}),
      (if $base != $S then {e: th_pick($ts[$base]; $i), src: "theme"} else empty end),
      ({e: th_pick($ts["model:" + $fam]; $i), src: "model"}) ]
  | map(select(.e | type == "object")) as $c
  | if ($c | length) == 0 then {entry: null, source: "none"}
    elif th_fits($c[0].e; $fam; $MM) then {entry: $c[0].e, source: $c[0].src}
    else {entry: null, source: "none", unfit: $c[0].e.model} end;
def th_screen_out($S; $e; $P; $MM): ($S | th_role_dev($P)) as $dev | ($P.roles[$S] // {}) as $r
  | ($e._where // $r.label) as $where
  | ($dev.match.usb_serial // ($dev._key // "" | ltrimstr("lianli:lcd:"))) as $ser
  | (if $where != null then {_where: $where} else {} end)
  + {serial: $ser, type: $e.type}
  + (if $e | has("path") then {path: $e.path} else {} end)
  + (if $e | has("template_id") then {template_id: $e.template_id} else {} end)
  + {orientation: ($e.orientation // ((($MM.lcd[$dev.family // ""].orientation // 0) + ($r.mount // 0)) % 360))}
  + ($e | with_entries(select(.key | IN("brightness", "clips", "rotate", "shuffle"))));

# ---- compile (plan §5) ----------------------------------------------------------
def th_cal_classes($P; $C): ($P.calibration // {}) as $c
  | (if $c.preset != null then ($C[$c.preset].classes // {}) else {} end) * ($c.classes // {});
def compile($T; $P; $M; $C):
  if ($T.v // 2) != 3 then $T else
  ($P // {}) as $P | models($M) as $MM | th_palette($T) as $pal | th_base($T) as $d | ($T.motion // {}) as $mo
  | (($P.calibration.enabled // false) == true and ($T.led.calibrated_for // null) != ($P.machine.name // null)) as $cal
  | th_cal_classes($P; $C) as $classes | light_offsets($P) as $offset
  | def cal($cls): if $cal then th_map_hex(calibrate_hex($classes[$cls])) else . end;
  # lighting roles
  ([($P.roles // {}) | to_entries[] | .key as $R | ($R | role_kind) as $k
     | select($k != null and $k != "screen")
     | if .value.managed == false then {role: $R, cov: "unmanaged"}
       else th_resolve($R; $T; $d; $mo) as $x
         | if $x.value == null then {role: $R, cov: "none"}
           else ($x.value | th_fillrole($k; $d; $mo) | cal($R | th_class($P; $MM))) as $v
             | {role: $R, cov: $x.source, partial: ($v | th_partial($k; $mo)), paint: ($v | th_paintrole($k; $offset[$R] // 0))} end
       end]) as $lr
  | ($lr | map(select(.partial) | {(.role): .partial}) | add // {}) as $roles
  | def firstrole($g): [$lr[] | select(.partial and (.role | role_group // .) == $g)][0].role;
  def gclass($g): (firstrole($g) | if . then th_class($P; $MM) else null end) // ($g | th_group_kind | if . == "fan" then "fan" else . end);
  def legacy($g): ($g | th_group_kind) as $k | ($T.roles // {})[$g] as $tv
    | if $tv != null then
        (if $k == "fan" then ($tv | th_fanval) as $f | th_derive(null; "fan"; $d; $mo) as $dv
            | $f + {inner: ($f.inner // $dv.inner), outer: ($f.outer // $dv.outer)} | th_fillrole($k; $d; $mo) | cal(gclass($g))
            | (.inner, .outer) |= light_plain($k; $mo) | th_fans_legacy
         elif $tv | th_new($k) then $tv | light_fill($k; $d; $mo) | cal(gclass($g)) | light_plain($k; $mo)
         elif $k == "strimer" and ($tv | type) == "object" and ([$tv | has("mode", "colors", "speed", "direction")] | all | not)
         then th_derive(null; "strimer"; $d; $mo) + $tv | cal(gclass($g)) | light_plain($k; $mo)
         else $tv | cal(gclass($g)) | light_plain($k; $mo) end)
      elif firstrole($g) then $roles[firstrole($g)][$k | th_v2key]
      else th_derive(null; $k; $d; $mo) | cal(gclass($g)) | if $k == "fan" then th_fans_legacy else . end end;
  # screens
  ([screen_roles($P)[] as $S
     | if ($P.roles[$S].managed == false) then {role: $S, cov: "unmanaged"}
       else th_screen_entry($S; $T; $P; $MM) as $x
         | if $x.entry then {role: $S, cov: $x.source, out: th_screen_out($S; $x.entry; $P; $MM)}
           else {role: $S, cov: "none"} end end]) as $sr
  | ([$lr[] | select((.paint // []) != []) | {(.role): .paint}] | add) as $paint
  | ($T | with_entries(select(.key | startswith("_")))) as $under
  | $under
  + {palette: $pal,
     fans: legacy("fans"), strimers: legacy("strimers"), rings: legacy("rings"),
     gpu: legacy("gpu"), board: legacy("board"), ram: legacy("ram")}
  + (if $T.alert != null then {alert: $T.alert} elif $pal.alert != null then {alert: {color: $pal.alert}} else {} end)
  + {screens: [$sr[] | .out | select(. != null)]}
  + (if $T.templates != null then {templates: $T.templates} else {} end)
  + {_roles: $roles,
     _coverage: (($lr + $sr) | map({(.role): .cov}) | add // {}),
     _compiled: {schema: 3, machine: ($P.machine.name // null), calibrated: $cal}}
  # Only when there is something to paint: without it no Python runs, and the
  # theme compiles to the bytes it always did.
  + (if $paint then {_paint: $paint} else {} end)
  end;
def compile($T; $P; $M): compile($T; $P; $M; {});

# ---- coverage (themes --json, plan §9) ------------------------------------------
# counts.theme includes group, scene and model hits; unmanaged roles are not counted.
def coverage_of($eff): ($eff._coverage // {}) as $c
  | [$c | to_entries[] | select(.value != "unmanaged")] as $e
  | {theme: ([$e[] | select(.value | IN("theme", "group", "scene", "model"))] | length),
     palette: ([$e[] | select(.value == "palette")] | length),
     none: ([$e[] | select(.value == "none")] | length), total: ($e | length)} as $n
  | ([$e[] | select(.key | role_kind == "screen")]) as $scr
  | {summary: (if $n.none == 0 then "full"
              elif ($scr | length) > 0 and all($scr[]; .value == "none") and $n.none == ($scr | length) then "leds-only"
              else "partial" end),
     roles: $c, counts: $n, missing: [$e[] | select(.value == "none") | .key]};
# v2 themes: every lighting role takes its group value; a screen role is
# covered when its USB serial is in screens[]. "foreign": the theme has
# screens and none of them is on this machine.
def th_v2_cov($T; $P): ($P // {}) as $P
  | [($T.screens // [])[]? | objects | .serial] as $sers
  | [($P.roles // {}) | to_entries[] | .key as $R | ($R | role_kind) as $k | select($k != null)
     | {key: $R, value: (if .value.managed == false then "unmanaged"
                elif $k == "screen" then (($R | th_role_dev($P)) as $dv
                  | ($dv.match.usb_serial // "") as $s | if $s != "" and ($sers | index($s)) then "theme" else "none" end)
                elif $k == "peripheral" then "none"
                elif $T[$k | th_v2key] != null then "group" else "none" end)}] | from_entries;
def coverage_v2($T; $P): th_v2_cov($T; $P) as $c | coverage_of({_coverage: $c})
  | ([($T.screens // [])[]? | objects | .serial]) as $sers
  | if ($sers | length) > 0 and ([$c | to_entries[] | select((.key | role_kind) == "screen" and .value == "theme")] | length) == 0
    then .summary = "foreign" else . end;
def coverage($T; $P; $M): if ($T.v // 2) == 3 then coverage_of(compile($T; $P; $M)) else coverage_v2($T; $P) end;

# The effect the case moves with under a compiled theme: the scene's when it
# covers a role here, else the first role's that has one. Without a profile
# there are no roles, and what the theme says is all there is to go by.
def moving_of($eff; $T): [($eff._paint // {}) | to_entries[] | .key as $R | .value[] | select(.kind == "loop") | {effect, cov: $eff._coverage[$R]}] as $l
  | first($l[] | select(.cov == "scene") | .effect) // $l[0].effect
    // (if ($eff._coverage // {}) == {} then ($T | scene_value | objects | .effect) // first($T.roles | .. | objects | .effect | strings) else null end) // null;

# ---- identity check (migrate, plan §6 step 4) -------------------------------------
# The same view of a v2 file and of compile(v3): lighting keys, alert,
# templates, and screens as serial -> {type, path, orientation, ...}.
def v2_projection($P): {fans: (.fans | th_nounder), strimers: (.strimers | th_nounder), rings, gpu, board, ram,
    alert: (.alert // null), templates: (.templates // null),
    screens: ([(.screens // [])[] | {(.serial): {type, path, orientation, template_id, brightness, clips, rotate, shuffle, _where}}] | add // {})};
