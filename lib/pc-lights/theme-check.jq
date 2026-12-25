# lib/pc-lights/theme-check.jq — what reads a v3 theme for a person: is it
# right (v3_problems), what does each light show (explain_rows), and what can a
# light be (effects_listing).
#
# Only defs, spliced in as text after 'include "theme";' (theme.sh's theme_jq
# and editor.sh's ed_jq do it): jq 1.8.2 aborts on a module that includes
# another one, and themes --json, which the panel asks for all the time, must
# not wait for jq to read these.
#
# Owner: WP3 (theme v3)
# Public entry points:
#   explain_rows($T; $P; $M; $C; $L)   [{role, kind, source, value, raw?, device, name, label}] for explain
#   v3_problems($modes; $P)         one message per problem in a v3 theme (validate_theme). $modes:
#                                   lianli-modes.json + {known: "every RgbMode"}, or only that text
#   draft_problems($L; $P; $base)   the same, strict, for a draft that started from the theme $base
#   v3_notes($L; $P)                what a right theme does otherwise than it says, one message each
#   effect_problems($w; $scene)     the same for one effect or gradient, called $w in the message
#   effects_listing($L)             "lumenaire effects --json" ($L = lianli-modes.json)
#   light_modes($L; $kind)          what is built into a kind of light

# ---- what a light can be ----------------------------------------------------------
def light_gradient: {text: "A still blend of colours, LED by LED.", defaults: {reverse: false, blend: "straight"}};
def light_directions: ["Clockwise", "CounterClockwise", "Up", "Down", "Spread", "Gather"];
# {mode: {min_colors, max_colors, speed, directions, per_fan?}} for a role kind
# from lianli-modes.json. A whole cable also takes the modes of its strands:
# they are drawn as six equal strands.
def light_modes($L; $kind): if $kind == "strimer" then
    ($L.strimer // {}) as $w | ($L.strand // {}) as $s
    | ({Off: ($w.Off // $s.Off)} | with_entries(select(.value))) + ($s | with_entries(select(.key as $k | $w | has($k) | not))) + $w
  else $L[$kind] // {} end;
def effects_listing($L): {v: 1, effects: light_effects, gradient: light_gradient, limits: light_limits,
  modes: ([("fan", "ring", "strimer", "strand") as $k | {($k): [light_modes($L; $k) | to_entries[] | {mode: .key} + .value]}] | add)};

# ---- explain ---------------------------------------------------------------------
def th_show: if type == "string" then .
  elif type == "object" and has("fans") then
    def bar: if type == "array" then join(",") elif type == "object" then th_show else . end;
    "inner \(.fans.top | bar) outer \(.fans.bottom | bar)"
  elif type == "object" and (keys | length) == 1 and (to_entries[0].value | type) != "array" then (to_entries[0].value | th_show)
  elif type == "object" and has("strands") then "strands " + ([.strands[] | th_show] | join(" | "))
  elif type == "object" and has("mode") then "\(.mode) \((.colors // []) | join(",")) speed \(.speed // "-") \(.direction // "")"
  elif type == "object" then (to_entries | map("\(.key) \(.value | if type == "array" then join(",") else tostring end)") | join(" "))
  else tojson end;
# The families lianli-modes.json was measured on: only they are held to it.
def light_measured($kind): ({fan: ["Tlv2Led"], ring: ["UniversalScreenLighting", "HydroShift2OledCurveLed", "WirelessLed88"],
                             strimer: ["WirelessStrimer"]}[$kind // ""] // []) as $l | IN($l[]);
# A role's v2 partial with as many colours as its modes take, as it will be built.
def light_fitted($L; $kind; $fam):
  def fit($t): if type == "object" and (.colors | type) == "array" and $t[.mode // ""] != null
    then $t[.mode] as $m | .colors |= light_fit($m.min_colors; $m.max_colors) else . end;
  if ($fam // "" | light_measured($kind) | not) then .
  elif $kind == "fan" then .fans.top |= fit($L.fan // {}) | .fans.bottom |= fit($L.fan // {})
  elif $kind == "ring" then .rings |= fit($L.ring // {})
  elif $kind == "strimer" then .strimers |= (if .strands then .strands[] |= fit($L.strand // {}) else fit(light_modes($L; "strimer")) end)
  else . end;
def light_paintshow: "\(.effect // "gradient") \(.colors | join(","))"
  + (if .kind == "loop" then " period \(.period) floor \(.floor) spread \(.spread)" else "" end) + (if .reverse then " reverse" else "" end) + (if .blend then " blend \(.blend)" else "" end);
# What a role shows under a compiled theme, in words.
def light_showrole($eff; $R; $L; $fam): ($R | role_kind) as $k
  | (($eff._paint // {})[$R] // []) as $pt | ($eff._roles[$R]) as $r
  | if $r == null then null elif ($pt | length) == 0 then $r | light_fitted($L; $k; $fam) | th_show
    elif $pt[0].part == "all" then $pt[0] | light_paintshow
    else ([$pt[] | {(.part): light_paintshow}] | add) as $by
      | "inner \($by.top // ($r | {fans: {top: .fans.top, bottom: ""}} | th_show | ltrimstr("inner ") | rtrimstr(" outer "))) "
      + "outer \($by.bottom // ($r | {fans: {top: "", bottom: .fans.bottom}} | th_show | ltrimstr("inner  outer ")))" end;
def explain_rows($T; $P; $M; $C; $L): ($P // {}) as $P | models($M) as $MM
  | compile($T; $P; $M; $C) as $eff
  | compile($T; ($P | .calibration.enabled = false); $M; $C) as $raw
  | [ (($eff._coverage // {}) | to_entries[] | .key as $R | ($R | th_role_dev($P)) as $dv
      | {role: $R, kind: ($R | role_kind), source: .value, device: ($dv._key // null), name: ($dv.name // null),
         label: ($P.roles[$R].label // null), present: $dv.present}
      + if (.key | role_kind) == "screen" then
          ([$eff.screens[] | select(.serial == ($dv.match.usb_serial // ""))][0]) as $s
          | th_screen_entry($R; $T; $P; $MM) as $x
          | {value: (if $s then "\($s.type) \($s.path // $s.template_id // "")"
                     + " @\($s.orientation)"
                     + (if $x.entry.orientation != null then " (explicit)"
                        else " (model \($MM.lcd[$dv.family // ""].orientation // 0) + mount \($P.roles[$R].mount // 0))" end)
                     + (if $s.clips then " clips \($s.clips | join(","))" else "" end)
                   elif $x.unfit then "made for \($x.unfit), not \($dv.family // "?")"
                   else null end)}
        else light_showrole($eff; $R; $L; $dv.family) as $v | light_showrole($raw; $R; $L; $dv.family) as $rv
          | {value: $v} + (if $rv != $v then {raw: $rv} else {} end) end ) ];
def explain_rows($T; $P; $M; $C): explain_rows($T; $P; $M; $C; {});

# ---- validation (v3 schema; the EFF then goes through the v2 checks) ---------------
def th_ok(f): [try f catch false] | length > 0 and all;
def th_chk(f; $msg): if th_ok(f) then empty else $msg end;
def th_int($lo; $hi): type == "number" and . == floor and . >= $lo and . <= $hi;
def th_or: if length < 2 then .[0] else "\(.[:-1] | join(", ")) or \(.[-1])" end;
# One effect or gradient value. effects.py's check() says the same in the same
# words; tests/theme/run.sh compares the two.
def effect_problems($w; $scene): (["effect", "colors", "period", "floor", "spread", "reverse", "blend"] + (if $scene then ["roles"] else [] end)) as $ek
  | if type != "object" or ((has("effect") or (has("gradient") and ($scene | not))) | not)
    then "\($w) must be an object {\($ek | join(", "))}\(if $scene then "" else " or {gradient, reverse, blend}" end)"
    else has("gradient") as $g | light_limits as $l
      # One colour can breathe; every other effect moves between two or more.
      | def colours($k): (if .effect == "breathe" and $k == "colors" then 1 else $l.colors[0] end) as $lo
          | th_chk(.[$k] | type == "array" and length >= $lo and length <= $l.colors[1] and all(th_hex);
            "\($w).\($k) must be a list of \($lo)-\($l.colors[1]) colours, each a 6-digit hex");
        def number($k): $l[$k] as $r | th_chk(.[$k] == null or (.[$k] | type == "number" and . >= $r[0] and . <= $r[1]);
            "\($w).\($k) must be a number \($r | join("-"))");
        (if $g then (if has("effect") then "\($w) has both effect and gradient: keep one" else empty end), colours("gradient")
         else [light_effects[].name] as $names
           | th_chk(.effect | IN($names[]); "\($w).effect must be \($names | th_or)"),
             (if .colors == null then empty else colours("colors") end), number("period"), number("floor"), number("spread"),
             (if $scene and .roles != null then .roles
                | if type != "array" or length == 0 then "\($w).roles must be a list of lighting roles or groups (\(light_groups | join(", ")))"
                  else .[] | select((type == "string" and (IN(light_groups[]) or (role_kind | IN("fan", "strimer", "ring")))) | not)
                    | "\($w).roles: \(tojson) is not a light an effect can reach (\(light_groups | join(", ")), or a role such as fans.side)" end
              else empty end) end),
        (if $g then ["gradient", "reverse", "blend"] else $ek end) as $keys
        | (keys_unsorted[] | select((startswith("_") or IN($keys[], "effect", "gradient")) | not)
           | "\($w).\(.) is not a key of \(if $g then "a gradient" else "an effect" end) (\($keys | join(", ")))"),
          th_chk(.reverse == null or (.reverse | type == "boolean"); "\($w).reverse must be true or false"),
          th_chk(.blend == null or (.blend | IN($l.blend[])); "\($w).blend must be \($l.blend | th_or)") end;

# $modes: lianli-modes.json with .known, every RgbMode's name in one text (and
# strict: true for a draft), or only that text. $P says which devices are here:
# a mode is held to the table when all of a role's kind here were measured.
def v3_problems($modes; $P):
  def hex: th_hex;
  def chk(f; $msg): th_chk(f; $msg);
  def int($lo; $hi): th_int($lo; $hi);
  def fan_colour: hex or (type == "array" and length >= 1 and length <= 4 and all(hex));
  def colourish: hex or (type == "object" and (.colors == null or (.colors | type == "array" and all(hex)))
                         and (.mode == null or (.mode | type == "string")));
  (if ($modes | type) == "object" then $modes else {known: $modes} end) as $L
  | (($L.known // "") | split(" ")) as $ml
  | ({fan: "these fans", ring: "this ring", strimer: "this cable", strand: "a strand"}) as $here
  # The table for a kind's modes, or null when the devices here weren't measured.
  | def table($kind; $R): (if $kind == "strand" then "strimer" else $kind end) as $k
      | [($P.roles // {}) | to_entries[] | select(.value.managed != false) | .key
         | select(role_kind == $k and ($R == null or . == $R or role_group == $R)) | th_role_dev($P).family // ""] as $fams
      | if $kind == "strand" or (($fams | length) > 0 and all($fams[]; light_measured($k))) then light_modes($L; $kind) | select(. != {}) // null else null end;
    def tempo($w): chk(.speed == null or (.speed | int(0; 4)); "\($w).speed must be a whole number 0-4"),
      chk(.brightness == null or (.brightness | int(0; 4)); "\($w).brightness must be a whole number 0-4"),
      chk(.direction == null or (.direction | IN(light_directions[])); "\($w).direction must be \(light_directions | th_or)");
    def mode_of($w; $kind; $R): if .mode == null then "\($w) needs a mode" else table($kind; $R) as $t
      | (.mode | if type == "string" then ascii_downcase else "" end) as $low
      | chk(.mode | IN($ml[]) or ($t != null and type == "string" and $t[.] != null);
          "\($w).mode \(.mode | tojson) " + (if any(light_effects[]; .name == $low) then "is an effect, not a built-in mode: use {\"effect\": \"\($low)\"}"
            else first($ml[] | select(ascii_downcase == $low) | "is written \(.)") // "is not a lian-li-linux RgbMode" end))
        // (if $t != null and ($kind != "strimer" or $L.strict == true) and $t[.mode] == null
            then "\($w).mode \(.mode | tojson) is not built into \($here[$kind]); \(if $kind == "strand" then "it has \($t | keys_unsorted | join(", "))"
              else "\"lumenaire effects\" lists what is" end)" else empty end) end;
    def colours($w): chk(.colors == null or (.colors | type == "array" and length >= 1 and length <= 6 and all(hex));
        "\($w).colors must be a list of 1-6 colours, 6 hex digits each");
    def known($w; $what; $keys): keys_unsorted[] | select((startswith("_") or IN($keys[])) | not)
      | "\($w).\(.) is not a key of \($what) (\($keys | join(", ")))\(if $w == "motion" and . == "effect" then ": an effect for the whole case goes in scene" else "" end)";
    ["mode", "colors", "speed", "direction", "brightness"] as $mk
  # A built-in effect on a fan or a ring: every key counts. A Strimer's fields
  # may each be left to the level below, and it always took any key: one that
  # does nothing is a problem when it is newly written, and else a note.
  | def moded($w; $kind; $R): mode_of($w; $kind; $R), colours($w), tempo($w), known($w; "a built-in effect"; $mk);
    def strimer($w; $R; $what): chk(type == "object"; "\($w) must be a colour or an object"),
      (objects | (select(.mode != null) | mode_of($w; "strimer"; $R)), colours($w), tempo($w),
        (select($L.strict == true) | known($w; $what; $mk)));
    def strands($w): chk(.strands | type == "array" and length >= 1 and length <= 6 and all(type == "object");
        "\($w).strands must be a list of 1-6 {mode, colors, speed, direction}"),
      known($w; "strands"; ["strands"]),
      (.strands | arrays | to_entries[:6][] | "\($w).strands[\(.key)]" as $s | .value | objects | moded($s; "strand"; null));
    # A value Lumenaire or the device moves: $v of a fan bar, a fan group or a ring.
    def moving($w; $kind; $R): if has("effect") or has("gradient") then effect_problems($w; false) else moded($w; $kind; $R) end;
    def screen($w): chk(type == "object"; "\($w) must be an object"),
      chk(.type | IN("image", "video", "gif", "custom"); "\($w).type must be image, video or custom"),
      chk((.type | IN("image", "video", "gif") | not) or (.path | type == "string"); "\($w) needs a path"),
      chk(.type != "custom" or (.template_id | type == "string"); "\($w) (custom) needs a template_id"),
      chk(.orientation == null or (.orientation | int(0; 359)); "\($w).orientation must be a whole number 0-359"),
      chk(.brightness == null or (.brightness | int(0; 100)); "\($w).brightness must be a whole number 0-100"),
      chk(.clips == null or (.clips | type == "array" and all(type == "string")); "\($w).clips must be a list of files or folders"),
      chk(.clips == null or .type == "video"; "\($w).clips only work on a video screen"),
      chk(.rotate == null or (.rotate | int(30; 86400)); "\($w).rotate must be whole seconds, 30-86400"),
      chk(.shuffle == null or (.shuffle | type == "boolean"); "\($w).shuffle must be true or false"),
      chk(.model == null or (.model | type == "string"); "\($w).model must be a device family name"),
      chk(.serial == null; "\($w).serial is not used in v3 (screens are keyed by role)");
  ((.roles // {}) | if type == "object" then .fans else null end) as $fans
  | [ chk(.palette | type == "object"; "palette must be an object with a primary colour"),
    chk(.palette.primary | hex; "palette.primary must be 6 hex digits"),
    (("secondary", "accent", "alert") as $k | chk(.palette[$k] == null or (.palette[$k] | hex); "palette.\($k) must be 6 hex digits")),
    chk(.palette.led_safe == null or (.palette.led_safe | type == "boolean"); "palette.led_safe must be true or false"),
    chk(.led == null or (.led | type == "object"); "led must be an object"),
    chk(.led.calibrated_for == null or (.led.calibrated_for | type == "string"); "led.calibrated_for must be a machine name"),
    chk(.motion == null or (.motion | type == "object"); "motion must be an object"),
    (.motion | objects | strimer("motion"; "strimers"; "motion")),
    (.scene | select(. != null) | effect_problems("scene"; true)),
    chk(.roles == null or (.roles | type == "object"); "roles must be an object"),
    ((.roles // {}) | objects | to_entries[] | select(.key | startswith("_") | not) | .key as $R | .value as $v
      | "roles.\($R)" as $w | ($R | th_group_kind // role_kind) as $k
      | if $k == null or $k == "screen" then "\($w) is not a lighting role or group (fans, strimers, rings, gpu, board, ram, peripherals, fans.<pos>, ...)"
        elif $k == "fan" then ($v
          | if type == "object" and (has("mode") or has("effect") or has("gradient")) then moving($w; "fan"; $R)
            elif type == "object" and (has("inner") or has("outer") | not) and any(keys_unsorted[]; IN("colors", "period", "floor", "spread", "speed", "strands"))
            then "\($w) needs an effect, a gradient or a mode, or its bars: inner and outer"
            else chk(type == "object" or fan_colour; "\($w) must be a colour, a list of 1-4 (one per fan), an effect, a gradient, a mode, or its bars: {inner, outer}"),
              (objects | select(has("inner") or has("outer")) | keys_unsorted[] | select(IN("colors", "period", "floor", "spread", "reverse", "speed", "direction", "brightness"))
                | "\($w).\(.) does nothing beside inner and outer: a bar has its own"),
              chk(type != "object" or all(.inner, .outer; . == null or type == "object" or fan_colour);
                "\($w).inner/.outer must be 6 hex digits or a list of 1-4 (one per fan), or an effect, a gradient or a mode"),
              (objects | ("inner", "outer") as $bar | .[$bar] | objects
                | if has("mode") or has("effect") or has("gradient") then moving("\($w).\($bar)"; "fan"; $R)
                  else "\($w).\($bar) needs an effect, a gradient or a mode" end) end),
          # What the two bars end up as, the group's filled in.
          (($v | th_fanval) as $o | (if $R == "fans" then {} else $fans | th_fanval end) as $g
           | [($o.inner // $g.inner), ($o.outer // $g.outer) | light_kind("fan")]
           | select(any(. == "mode") and any(. == "effect" or . == "gradient"))
           | "\($w): both bars must be the same kind, or one a plain colour: a fan can't show a built-in mode beside an effect or a gradient")
        elif $k == "strimer" then ($v | if type == "string" then chk(hex; "\($w) must be a colour, 6 hex digits, or an effect, a gradient, a mode or strands")
          elif type == "object" and (has("effect") or has("gradient")) then effect_problems($w; false)
          elif type == "object" and has("strands") then strands($w) else strimer($w; $R; "a built-in effect") end)
        elif $k == "ring" then ($v | if type == "object" and (has("mode") or has("effect") or has("gradient")) then moving($w; "ring"; $R)
          else chk(hex; "\($w) must be one colour, 6 hex digits, or an object with an effect, a gradient or a mode") end)
        elif ($v | type) == "object" and ($v | has("effect")) then
          (if $k == "ram" then $v | effect_problems($w; false)
           else "\($w) can't take an effect: only the fans, Strimers, rings and RAM can" end)
        elif $k == "board" or $k == "peripheral" then ($v | chk(colourish; "\($w) must be a colour or {mode, colors}"),
            (objects | chk(.mode | type == "string"; "\($w) needs a mode with its colours (\"static\", \"breathing\", ...)")))
        # What the OpenRGB half reads without asking (backend-openrgb.sh, openrgb_py).
        else ($v | chk(type == "object" or hex; "\($w) must be a colour or an object"),
            (objects
              | if has("gradient") then chk(.gradient | type == "array" and length > 0 and all(hex); "\($w).gradient must be a list of colours, 6 hex digits each")
                elif $k == "ram" and has("drift") then "\($w).drift needs a gradient to move"
                elif $k == "ram" and has("leds") then chk(.leds | type == "array" and length > 0 and all(hex); "\($w).leds must be a list of colours, 6 hex digits each")
                else chk(.mode | type == "string"; "\($w) needs a gradient, or a mode"),
                  chk(.colors == null or (.colors | type == "array" and all(hex)); "\($w).colors must be a list of colours, 6 hex digits each") end)) end),
    chk(.screens == null or (.screens | type == "object"); "screens must be an object keyed by screen role (screen.fan, screen.pump, model:<Family>, ...)"),
    ((.screens // {}) | objects | to_entries[] | select(.key | startswith("_") | not) | .key as $S | "screens.\($S)" as $w
      | if ($S | test("^(screen\\.(fan|aux)[0-9]*|screen\\.pump|screen\\.main|model:[A-Za-z0-9_]+)$") | not) then "\($w) is not a screen role"
        elif (.value | type) == "array" then
          (chk($S | test("^(screen\\.(fan|aux)|model:.+)$"); "\($w): only screen.fan, screen.aux and model:<Family> take a list"),
           (.value | to_entries[] | .key as $i | .value | screen("\($w)[\($i)]")))
        else (.value | screen($w)) end),
    chk(.templates == null or (.templates | type == "array" and all(type == "string")); "templates must be a list of paths") ]
  | .[];
def v3_problems($modes): v3_problems($modes; {});
# What only $L.strict refuses, in the input: a built-in effect this cable
# lacks, and keys nothing reads.
def v3_strict_only($L; $P): [v3_problems($L + {strict: true}; $P)] - [v3_problems($L + {strict: false}; $P)];
# The problems of a draft: strict, but what the theme it started from ($base,
# or null) had already isn't one, or an older theme could never be saved again.
def draft_problems($L; $P; $base): (if $base == null then [] else $base | v3_strict_only($L; $P) end) as $old
  | [v3_problems($L + {strict: true}; $P)] - $old | .[];

# ---- notes: a value the theme may have that does something else than it says -----------
# Built-in effects that stand still in one colour (seen on lian-li-linux 1.2.5).
def light_needs_two: {ring: ["Runway", "Tide", "Paint", "River"], fan: ["Render", "Paint", "CoverCycle"], strand: ["Paint"],
  strimer: ["Paint", "ColorTransfer", "CrossOver", "Parallel", "River", "Transformation", "Runway", "Tide"]};
def v3_notes($L; $P): . as $T | ($P // {}) as $P
  | (try th_base($T) catch {primary: "ffffff", secondary: "ffffff", accent: "ffffff"}) as $d | ($T.motion | objects // {}) as $mo
  # Every light the theme writes, by the name it has in a message.
  | def lights: ($T.scene | objects | {w: "scene", k: "ram", v: .}),
      (($T.roles | objects // {}) | to_entries[] | select(.key | startswith("_") | not) | "roles.\(.key)" as $w | (.key | th_group_kind // role_kind) as $k
        | (if $k == "fan" and (.value | type) == "object" and (.value | light_kind("fan")) == null then (("inner", "outer") as $b | {w: "\($w).\($b)", k: $k, v: .value[$b]})
           else {w: $w, k: $k, v: .value} end),
          (.value | objects | .strands | arrays | to_entries[] | {w: "\($w).strands[\(.key)]", k: "strand", v: .value}))
      | select(.v | type == "object");
    def secs: . * 10 | round / 10 | "\(.) s";
    [ v3_strict_only($L; $P)[],
      (lights | select(.v.effect != null and (.v.period | type) == "number" and (.v | [effect_problems("x"; true)] == [])) | .w as $w
        | .v | (.colors // light_palette($d) | length) as $n | light_least(.effect; $n; .blend) as $least | select(.period < $least)
        | "\($w).period: \(.period | secs) is too short for \(.effect) with \($n) colours\(if .blend == "wheel" then " round the wheel" else "" end): a round takes \($least | secs), or it would flash"),
      (lights | select((.v.mode | type) == "string" and (.v.colors | type) == "array" and (.v.colors | map(tostring | ltrimstr("#") | ascii_downcase) | unique | length) == 1)
        | select(.v.mode as $m | any(light_needs_two[.k][]?; . == $m)) | "\(.w).mode: \(.v.mode) stands still in one colour; give it two or more"),
      ($T.scene | objects | .roles | arrays | .[] | strings | . as $R
        | select(($P.roles // {}) != {} and (IN(light_groups[]) | not) and (role_kind | IN("fan", "strimer", "ring")) and $P.roles[$R] == null)
        | "scene.roles: there is no \($R) on this PC"),
      # A fan's two bars go round together (light_beside).
      ([($P.roles // {}) | to_entries[] | select(.value.managed != false) | .key | select(role_kind == "fan") | . as $R
        | (try (th_resolve($R; $T; $d; $mo).value | (.inner |= light_fill("fan"; $d; $mo)) | (.outer |= light_fill("fan"; $d; $mo))) catch null)
        | objects | (light_beside // empty) as $x | select(.inner.period != .outer.period)
        | (if .inner.period < $x.inner.period then "inner" else "outer" end) as $fast
        | "\(if ($T.roles // {})[$R] != null then "roles.\($R)" else "roles.fans" end): a fan's two bars go round in the same time, the slower one's: \($x.inner.period | secs), not \(.[$fast].period | secs) for the \($fast) bar"]
       | reduce .[] as $m ([]; if any(.[]; . == $m) then . else . + [$m] end) | .[]) ]
  | .[];
