# lib/pc-lights/vary.jq — "theme vary": a theme in a few related colours.
#
# Only defs, nothing runs at load time. Not a jq module (see editor.jq): the
# editor splices it in after theme.jq, theme-check.jq and editor.jq, and only
# for "theme vary", which is the one that needs it.
#
# A variation changes the colours of the lights (palette, roles, scene) and nothing
# else: not what each light does, the screens or the alert colour. Only "night"
# is about light instead of colour. Every one but "swapped" stays on the main
# colour ("single" and "night" in another strength), so that it still suits the
# screens and the wallpaper.
#
# How: the theme's colours fall into groups of one hue. The main colour's group
# stays, the second and the third move to where the variation puts them, and each
# colour keeps its strength, its brightness and its place within its group.
#
# Public entry points:
#   vary_list($P; $M; $C; $L)   a draft -> [{name, title, text, palette, colors, lights, current}]
#   vary_draft($name; $P; $M; $C; $L)   a draft -> the draft in that variation (or "original")
# A draft remembers {vary: {name, sig, lights, first}}. "lights" is what its
# variation was made from, and the next one is too, so one after the other never adds up;
# unless they were changed by hand since (sig tells): then those changes go
# along into the next one. "first" is the lights before any: "original" brings
# them back.

def vary_kinds: [
  {name: "close", title: "Neighbours", text: "Your main colour with the two beside it on the colour wheel."},
  {name: "opposite", title: "Opposites", text: "Your main colour against the one straight across the wheel."},
  {name: "split", title: "Split", text: "Your main colour with the two on either side of its opposite."},
  {name: "triad", title: "Three-way", text: "Three colours as far apart as they go."},
  {name: "single", title: "One colour", text: "Only your main colour, in light and shade."},
  {name: "swapped", title: "Swapped", text: "The same colours, with the first two changed over."},
  {name: "night", title: "Night", text: "The same colours, dimmer and slower."} ];
def vary_original: {name: "original", title: "Original", text: "The lights as they were before you tried a variation."};

# ---- hues ------------------------------------------------------------------------
def vary_wrap: . - 360 * (. / 360 | floor);
def vary_dist($b): (. - $b | vary_wrap) | if . > 180 then 360 - . else . end;
def vary_within($b): . > $b[0] and . < $b[1];
# The two bands these LEDs render badly, as in js/Palette.js: amber to yellow
# comes out lemon, and the magentas lean violet on the fans.
def vary_warm: [19, 75];
def vary_magenta: [292, 315];
def vary_steer: vary_wrap
  | if vary_within(vary_warm) then (if . <= 62 then vary_warm[0] else vary_warm[1] end)
    elif vary_within(vary_magenta) then (if . - vary_magenta[0] <= vary_magenta[1] - . then vary_magenta[0] else vary_magenta[1] end)
    else . end;
# The hue about $want degrees from $h that is outside both bands, not on the far
# side of the yellows and at least 18 from $h and from $taken (Palette.js, near).
def vary_near($h; $want; $taken): ($h | vary_within(vary_warm)) as $in
  | ((vary_warm[0] - $h | vary_wrap | floor) + 1) as $up | (($h - vary_warm[1] | vary_wrap | floor) + 1) as $down
  | [range(-150; 151) | . as $s | select(fabs >= 18 and ($in or (if . > 0 then . <= $up else -. <= $down end)))
     | ($h + . | vary_wrap) as $x
     | select(($x | vary_within(vary_warm) or vary_within(vary_magenta) | not) and all($taken[]; vary_dist($x) >= 18)) | {x: $x, off: ($s - $want | fabs)}]
  | if length == 0 then $h + $want | vary_steer else min_by(.off).x end;
# Where a variation puts the three hues, from the main one.
def vary_hues($name; $h):
  if $name == "close" then vary_near($h; -30; []) as $b | [$h, $b, vary_near($h; (if $h | vary_within(vary_warm) then -60 else 30 end); [$b])]
  elif $name == "opposite" then [$h, ($h + 180 | vary_steer), $h]
  elif $name == "split" then [$h, ($h + 150 | vary_steer), ($h + 210 | vary_steer)]
  elif $name == "triad" then [$h, ($h + 120 | vary_steer), ($h + 240 | vary_steer)]
  else [$h, $h, $h] end;

# ---- the colours of a theme ---------------------------------------------------------
def vary_lights: {palette, roles, scene, motion} | with_entries(select(.value != null));
# The place a colour has where it stands: 0 the first, 1 the second, 2 the third,
# by the palette's order and by what follows it (theme.jq, th_derive).
def vary_place: . as $p | ([$p[] | numbers] | add) as $i
  | if $p[0] == "palette" then {secondary: 1, accent: 2}[$p[1]] // 0
    elif $i != null then $i % 3
    elif $p[-1] == "outer" then 1
    elif $p[0] == "roles" then ($p[1] | (th_group_kind // role_kind)) as $k
      | if $k == "ring" or $k == "board" then 2 elif $k == "strimer" then 1 else 0 end
    else 0 end;
# [{p: path, x: hex, h, s, v, hue: has one, place}], the palette's first.
def vary_items: . as $T
  | [ ("palette", "roles", "scene") as $k | select(($T[$k] | type) == "object") | $T[$k]
      | paths(type == "string" and th_hex) | [$k] + .
      | select(. != ["palette", "alert"] and all(.[] | strings; startswith("_") | not))
      | . as $p | ($T | getpath($p) | ltrimstr("#") | ascii_downcase) as $x | ($x | th_rgb | th_hsv) as [$h, $s, $v]
      | {p: $p, x: $x, h: $h, s: $s, v: $v, hue: ($s >= 0.15 and $v >= 0.1), place: ($p | vary_place)} ]
  # The palette in its own order, whichever way round the file has it.
  | sort_by(if .p[0] == "palette" then .place else 3 end);
# Colours [{x, h, w}] -> groups [{h: the middle, xs}], the one round $main first,
# then the heaviest of what is left.
def vary_groups($main; $r): {left: ., at: $main, out: []}
  | until((.left | length) == 0;
      .at as $m | .out += [{h: $m, xs: [.left[] | select(.h | vary_dist($m) <= $r) | .x]}]
      | .left |= map(select(.h | vary_dist($m) > $r)) | .left as $l
      | .at = ([$l[] | .h as $h | {h: $h, w: [([$l[] | select(.h | vary_dist($h) <= $r) | .w] | add), .w]}] | max_by(.w).h))
  | .out;
# The items that have a hue, each with its slot (0 main, 1, 2) and its group's
# middle; and the main hue, and whether there are two groups to change over.
def vary_slots: [.[] | select(.hue)] as $all
  | if ($all | length) == 0 then null else
    # The palette's second colour leads the second group, however little it is used.
    ($all | group_by(.x) | map(.[0] + {n: (length * (0.2 + .[0].s * .[0].v)), second: any(.[]; .p == ["palette", "secondary"])}
      | .w = .n + (if .second then 1000 else 0 end))) as $c
    | (if $all[0].p == ["palette", "primary"] then $all[0].h else ($c | max_by(.n).h) end) as $main
    | def near: .[0].xs as $xs | any($c[]; .second and .p != ["palette", "primary"] and (.x | IN($xs[])));
    # Hues that are all near each other have groups too, when looked at closely.
      ($c | vary_groups($main; 28) | if length < 2 or near then ($c | vary_groups($main; 8)) else . end) as $g
    | ($g | length == 1 or near) as $near
    | ($g | length) as $n
    | ($g | to_entries | map(.key as $i | .value.h as $h | .value.xs[] | {(.): {group: $i, mid: $h}}) | add) as $of
    # Where each colour goes. The palette's own three stay the first, the second
    # and the third; the rest goes with its group, or by the place it stands in
    # when the first two are one hue. With two groups, a colour that stands
    # third is the third one, as long as a second is left.
    | any($c[]; $of[.x].group == 1 and .place != 2) as $second
    | (first($c[] | select(.p == ["palette", "accent"]) | $of[.x].group) // null) as $third
    | def slot: $of[.x].group as $o
        | if .p[0] == "palette" then .place
          elif $o == 0 then (if $near or ($n == 2 and .place == 2) then .place else 0 end)
          elif $n == 2 then (if .place == 2 and $second then 2 else 1 end)
          elif $o == $third and $o > 1 then 2 else ($o - 1) % 2 + 1 end;
      ($c | map({(.x): slot}) | add) as $by
    # The same colour goes the same way wherever it stands, unless that leaves
    # no third one.
    | ($n < 3 and all($by[]; . != 2)) as $few
    | {main: $main, two: ($n > 1),
       items: [$all[] | $of[.x] as $o | . + {group: $o.group, mid: $o.mid, slot: (if $few then slot else $by[.x] end)}],
       mids: [$g[].h]} end;
def vary_hex($h; $s; $v): [($h | vary_wrap), $s, $v] | th_fromhsv | th_tohex;
# Its hue moved to $to, as far from it as it was from its group's middle, but
# never so far that it would come near the next hue.
def vary_turn($to): (.h - .mid | vary_wrap | if . > 180 then . - 360 else . end | [[., 12] | min, -12] | max) as $off
  | $to + $off;
def vary_move($to): vary_hex(vary_turn($to) | vary_steer; .s; .v);

# ---- light and time -------------------------------------------------------------------
# The palette as the lights get it, written out: from here on what it says is what
# they show, or the ones that follow it would be made bright again.
def vary_bake: if .palette.led_safe == false then . else th_base(.) as $d
    | (if $d.mixed == true then
         def own: if type == "object" and .effect != null and .blend == "wheel" and .colors == null then .colors = [$d.primary, $d.secondary] else . end;
         (if .scene then .scene |= own else . end) | (if .roles then .roles |= walk(own) else . end) else . end)
    | .palette += {primary: $d.primary, secondary: $d.secondary, accent: $d.accent, led_safe: false} end;
def vary_dim: [., ([0.28, . * 0.4] | max)] | min;
# Twice the time for every round, one step less for what a device moves, and its
# lowest light for one that has no colours to dim.
def vary_slow($L): light_limits.period[1] as $most | . as $T
  | def tempo($k): (if .speed != null then .speed |= ([. - 1, 0] | max) else . end)
      | if (light_modes($L; $k)[.mode // ""].max_colors) == 0 then .brightness = ([.brightness // 1, 1] | min) else . end;
    def slow($k): if type != "object" then . elif .effect != null then .effect as $e
        | .period = ([2 * (light_fill("ram"; {primary: "ffffff", secondary: "ffffff", accent: "ffffff"}; {}).period), $most] | min)
      elif .strands != null then .strands |= map(tempo("strand")) elif .mode != null or .speed != null then tempo($k)
      elif .inner != null or .outer != null then (.inner, .outer) |= (if . == null then . else slow($k) end) else . end;
    (if .scene.effect != null then .scene |= slow("ram") else . end)
  | (if (.roles | type) == "object" then .roles |= with_entries(if .key | startswith("_") then . else (.key | (th_group_kind // role_kind)) as $k | .value |= slow($k) end) else . end)
  | .motion.speed = ([(.motion.speed // 2) - 1, 0] | max) | ed_clean;
# A third colour the theme didn't have may need a longer round, or it would flash.
def vary_rounds: th_base(.) as $d
  | def round: if type == "object" and .effect != null and (.period | type) == "number"
      then .period = ([.period, light_least(.effect; (.colors // light_palette($d)) | length; .blend)] | max) else . end;
    (if .scene then .scene |= round else . end) | (if .roles then .roles |= walk(round) else . end);

# ---- variations ------------------------------------------------------------------------------
def vary_put($items; f): reduce $items[] as $i (.; setpath($i.p; $i | f));
# The theme in a variation, or null when that one isn't for it.
def vary_theme($name; $L): . as $T
  | if $name == "night" then vary_bake | vary_items as $i | vary_put($i; vary_hex(.h; .s; .v | vary_dim)) | vary_slow($L)
    else (if $name == "single" then vary_bake else . end) | . as $B | (vary_items | vary_slots) as $x
      | if $x == null or ($name == "swapped" and ($x.two | not)) then null
        elif $name == "swapped" then vary_put([$x.items[] | select(.group < 2)]; vary_hex(vary_turn($x.mids[1 - .group]); .s; .v))
        elif $name == "single" then
          vary_put($x.items; if .group == 0 and .slot == 0 then .x elif .slot == 1 then vary_hex($x.main; .s; .v * 0.45)
            elif .slot == 2 then vary_hex($x.main; ([.s, ([.s * 0.65, 0.55] | max)] | min); .v) else vary_hex($x.main; .s; .v) end)
        else vary_hues($name; $x.main) as $to
          | vary_put($x.items; if .slot == 0 or ($to[.slot] == $x.main and .group == 0) then .x else vary_move($to[.slot]) end)
          # What the palette leaves out follows the others: say it, or the lights
          # that go by it would show the grey between two far colours.
          | ($x.items[0] | select(.p == ["palette", "primary"]) // null) as $one
          | if $one == null then . else ($one | .mid = .h) as $one
              | (if $B.palette.secondary == null then .palette.secondary = ($one | vary_move($to[1])) else . end)
              | (if $B.palette.accent == null then .palette.accent = ($one | vary_move($to[2])) else . end) end
          | vary_rounds end end
    | if . == null then null else ed_normalise end;
# What the case shows of a theme: {hex: every colour once, in the order of the
# lights, hsv: all of them}.
def vary_seen($P; $M; $C): . as $T | compile($T; $P; $M; $C)
  | [(._paint // {} | .[][] | .colors[]), (._roles // {} | .[] | .. | strings | select(th_hex) | ltrimstr("#") | ascii_downcase)]
  | {hex: (reduce .[] as $c ([]; if any(.[]; . == $c) then . else . + [$c] end)), hsv: map(th_rgb | th_hsv)};
# Whether two of those look alike: no light's hue more than 20 degrees off, its
# strength and brightness about the same.
def vary_alike($a; $b): ($a.hsv | length) == ($b.hsv | length)
  and all(range($a.hsv | length); $a.hsv[.] as [$h, $s, $v] | $b.hsv[.] as [$i, $t, $w]
    | ($v - $w | fabs) < 0.1 and ($s - $t | fabs) < 0.15 and ((([$s, $t] | min) < 0.15) or (([$v, $w] | max) < 0.1) or ($h | vary_dist($i)) < 20));
# [{name, title, text, theme, seen}], the theme's own first: the ones that show
# something else on this case than the theme and than each other.
def vary_all($P; $M; $C; $L): . as $T | reduce vary_kinds[] as $k ([vary_original + {theme: $T, seen: ($T | vary_seen($P; $M; $C))}]; . as $out
    | ($T | vary_theme($k.name; $L)) as $t
    | if $t == null then . else ($t | vary_seen($P; $M; $C)) as $x
        | if any($out[].seen; vary_alike(.; $x)) then . else . + [$k + {theme: $t, seen: $x}] end end);

# ---- drafts -------------------------------------------------------------------------------
def vary_base: if .vary != null and (.theme | ed_lights_sig) == .vary.sig then .vary.lights else (.theme | vary_lights) end;
def vary_with($lights): delpaths([["palette"], ["roles"], ["scene"], ["motion"]]) + $lights | ed_normalise;
def vary_first: if .vary == null or .vary.name == "original" then .theme | vary_lights else .vary.first end;
def vary_list($P; $M; $C; $L): . as $D | (ed_vary_now // {name: "original"}).name as $now | vary_base as $b | vary_first as $f
  | ($D.theme | vary_with($b)) as $T
  | ($T | vary_all($P; $M; $C; $L))
  | (if $f != $b then .[0].theme = ($D.theme | vary_with($f)) | .[0].seen = (.[0].theme | vary_seen($P; $M; $C)) else . end)
  | map({name, title, text, palette: (.theme | th_palette(.) | {primary, secondary, accent}), colors: .seen.hex, lights: (.theme | vary_lights), current: (.name == $now)});
def vary_draft($name; $P; $M; $C; $L): . as $D
  | if $name == "original" then
      if .vary == null or .vary.name == "original" then error("usage: \(.name) has its original colours: there is no variation to take back") else
        .theme |= vary_with($D.vary.first) | .vary = {name: "original", sig: (.theme | ed_lights_sig), lights: $D.vary.first, first: $D.vary.first} end
    elif any(vary_kinds[]; .name == $name) | not then error("usage: there is no variation \"\($name)\"; there are \([vary_kinds[].name] | join(", ")), and original")
    else vary_base as $b | (.theme | vary_with($b)) as $T | ($T | vary_all($P; $M; $C; $L)[1:]) as $all
      | (first($all[] | select(.name == $name)) // error("usage: \"\($name)\" would look the same as \(.name) does here; it has \($all | map(.name) | if length == 0 then "no other" else join(", ") end)")) as $k
      | .theme = $k.theme | .vary = {name: $name, sig: ($k.theme | ed_lights_sig), lights: $b, first: ($D | vary_first)} end;
