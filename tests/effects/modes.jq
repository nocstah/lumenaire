# modes.jq — builds lib/pc-lights/lianli-modes.json from the daemon's
# GetRgbCapabilities answer (a read-only call). Only mode names, colour counts,
# speed and directions come out: no serial, MAC, name or device id.
#
#   jq -r --arg daemon "lian-li-linux 1.2.5" --from-file tests/effects/modes.jq caps.json \
#     >lib/pc-lights/lianli-modes.json
#
# fan is a TL fan's bar, ring any ring, strimer a whole cable, strand one of a
# cable's six strands. Kinds the answer has no device for are left out: keep
# the ones the file had.
def modes: map({key: .mode, value: (
    # One colour per fan: the count is the group's number of fans, 1 to 4.
    (if .per_fan_colors then {min_colors: 1, max_colors: 4, per_fan: true}
     else {min_colors, max_colors} end)
    + {speed: .supports_speed, directions})}) | from_entries;
# Two rings differ only in whether a mode has a direction: keep the longer list.
def merge: reduce .[] as $m ({}; reduce ($m | to_entries[]) as $e (.;
    if .[$e.key] == null then .[$e.key] = $e.value
    elif (.[$e.key].directions | length) < ($e.value.directions | length) then .[$e.key].directions = $e.value.directions
    else . end));
def kind($families; $scope): [(.data // .)[] | select(.render_profile.family | IN($families[]))
    | (.region_parameters // [])[] | select(.scope == $scope) | .effects | modes] | merge;
def oneline: tojson | gsub("(?<c>[,:])(?=[^,:])"; "\(.c) ");
# One mode a line, as the other data files here are laid out.
def file: "{\n" + ([to_entries[] | "  \(.key | tojson): " + (if .value | type == "string" then .value | tojson
    else "{\n" + ([.value | to_entries[] | "    \(.key | tojson): \(.value | oneline)"] | join(",\n")) + "\n  }" end)] | join(",\n")) + "\n}";
{_about: "The effects built into Lian Li devices, per role kind, for checking a theme and for the editor's lists: fan (a TL fan bar), ring, strimer (a whole cable) and strand (one of a cable's six). Each mode: min_colors and max_colors it takes, per_fan when that is one colour per fan in the group, whether it has a speed, and its directions. A device's own answer (region_parameters) still decides when a look is built.",
 _source: "\($daemon), GetRgbCapabilities: TL fans, 8.8\" screen ring, HydroShift II pump ring, Strimer Plus Wireless",
 _refresh: "After a lian-li-linux update, save the daemon's answer to {\"method\":\"GetRgbCapabilities\"} as caps.json (it holds serials: keep it out of the repo) and run tests/effects/modes.jq as its first lines say.",
 fan: kind(["Tl"]; "All"),
 ring: kind(["UniversalScreen", "HydroShiftII", "HydroShiftIIOled"]; "All"),
 strimer: kind(["Strimer"]; "All"),
 strand: kind(["Strimer"]; "Segment1")} | file
