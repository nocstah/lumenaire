# shellcheck shell=bash
# lib/pc-lights/place.sh — sourced by bin/lumenaire; not executable on its own.
#
# Where this PC is, for the times of the day that follow the sun. Nobody is asked
# over the network. In this order it is
#
#   own      what the person said: "place" in schedule.json, {name, lat, lon}
#   omarchy  the place they chose for Omarchy's weather, when it has coordinates
#   zone     the city that the time zone is named after, as the system's own list
#            of time zones has it: often some minutes off, never an hour in most of them
#
# The last two are looked up here and kept in $PLACE, on one line, so that a read
# of the status costs nothing; the timer looks again every minute. jq gets it as
# PCL_PLACE (TIMES_JQ, "def place"). It is never sent anywhere, and status --json
# leaves the coordinates out: people paste that in public.
ZONES=${PCL_ZONEINFO:-/usr/share/zoneinfo}

# The city of a time zone, or cities by their name, as "{name, lat, lon}" lines.
place_city() {   # place_city <zone|name> <value>
  awk -F'\t' -v by="$1" -v want="$2" '
    function deg(s,   sign, n, d) {   # ±DDMM, ±DDDMM, ±DDMMSS or ±DDDMMSS
      sign = substr(s, 1, 1) == "-" ? -1 : 1; s = substr(s, 2); n = length(s); d = (n == 4 || n == 6) ? 2 : 3
      return sign * (substr(s, 1, d) + substr(s, d + 1, 2) / 60 + substr(s, d + 3, 2) / 3600)
    }
    /^#/ || NF < 3 { next }
    {
      city = $3; sub(/.*\//, "", city); gsub(/_/, " ", city)
      if (by == "zone" ? $3 != want : tolower(city) != tolower(want)) next
      match(substr($2, 2), /[+-]/)
      printf "{\"name\":\"%s\",\"lat\":%.7g,\"lon\":%.7g}\n", city, deg(substr($2, 1, RSTART)), deg(substr($2, RSTART + 1))
      exit
    }' "$ZONES/zone.tab" 2>/dev/null || true
}
place_zone() {   # the name of the time zone
  local z=${TZ:-}
  z=${z#:}
  if [[ -z $z ]]; then z=$(readlink -f /etc/localtime 2>/dev/null) || true; fi
  z=${z#*/zoneinfo/}; echo "${z#posix/}"
}
# What there is besides the person's own word, on one line; nothing when nobody knows.
place_find() {
  local p='' z
  if [[ -r $HOME/.local/state/omarchy/settings/weather.json ]]; then
    p=$(jq -c 'objects | select((.latitude | type) == "number" and (.longitude | type) == "number" and (.latitude | fabs) <= 90 and (.longitude | fabs) <= 180)
      | {name: (.name // "" | tostring), lat: .latitude, lon: .longitude, from: "omarchy"}' "$HOME/.local/state/omarchy/settings/weather.json" 2>/dev/null) || p=''
  fi
  if [[ -z $p ]]; then
    z=$(place_zone)
    p=$(place_city zone "$z")
    # An older name of a zone: Asia/Calcutta is Asia/Kolkata.
    if [[ -z $p && -r $ZONES/tzdata.zi ]]; then p=$(place_city zone "$(awk -v z="$z" '$1 == "L" && $3 == z {print $2; exit}' "$ZONES/tzdata.zi")"); fi
    [[ -z $p ]] || p="${p%\}},\"from\":\"zone\"}"
  fi
  if [[ -n $p ]]; then echo "$p"; fi
}
# The timer's look, and that of a command that needs it: another city, another
# sunset. Hours that only begin some minutes earlier or later by that are still
# the same ones, and a theme that was put on in them stays.
place_refresh() {
  local p b
  p=$(place_find)
  [[ $p != "$PCL_PLACE" || ! -f $PLACE ]] || return 0
  b=$(last_boundary)
  put_text "$PLACE" "$p"; export PCL_PLACE=$p
  if [[ $b != never* && $(cat "$BOUNDARY" 2>/dev/null) == "$b" && $(last_boundary) == *" ${b##* }" ]]; then mark_boundary; fi
}

# Where it is and how that is known, with the sun of today: {v, place: {name, lat, lon, from} or null, sunrise, sunset}.
place_json() {
  local cur; cur=$(cat "$SCHED" 2>/dev/null || true)
  jq -nc --arg c "$cur" "$TIMES_JQ"'($c | fromjson? | objects) // {} | (place | sun(day_now)) as $sun
    | {v: 1, place: place, sunrise: ($sun.sunrise // null | if . then hhmm else . end), sunset: ($sun.sunset // null | if . then hhmm else . end)}'
}
place_status() {
  place_json | jq -r --arg zone "$(place_zone)" 'if .place == null then "place: not known (the time zone, \($zone), has no city). Say where you are, such as: pc-lights schedule place 59.91,10.75" else
    "place: \(.place.name | if . == "" then "a place without a name" else . end)\({own: "", omarchy: ", as in Omarchy'\''s weather", zone: ", the city of the time zone"}[.place.from]) (\(.place.lat), \(.place.lon))",
    (if .sunrise then "today: sunrise \(.sunrise), sunset \(.sunset)" else "today: the sun does not rise or does not set there; the hours that follow it are those of the day they were chosen on" end) end'
}
# schedule place [auto | <city> | <lat>,<lon> [--name <name>]] [--json]
place_cmd() {
  local usage="usage: pc-lights schedule place [auto | <city> | <latitude>,<longitude> [--name <name>]] [--json]" json='' what='' name='' p
  while (( $# )); do
    case $1 in
      --json) json=1 ;;
      --name) (( $# > 1 )) || die "--name needs a value"; name=$2; shift ;;
      -[!0-9.]* | -) die "$usage" ;;
      *) [[ -z $what ]] || die "$usage"; what=$1 ;;
    esac
    shift
  done
  [[ -n $what || -z $name ]] || die "$usage"
  if [[ -n $what ]]; then
    if [[ $what =~ ^[[:space:]]*([+-]?[0-9]{1,3}(\.[0-9]+)?)[°]?[[:space:]]*[,[:space:]][[:space:]]*([+-]?[0-9]{1,3}(\.[0-9]+)?)[°]?[[:space:]]*$ ]]; then
      p=$(jq -nc --arg lat "${BASH_REMATCH[1]#+}" --arg lon "${BASH_REMATCH[3]#+}" --arg name "$name" '{name: $name, lat: ($lat | tonumber), lon: ($lon | tonumber)} | select((.lat | fabs) <= 90 and (.lon | fabs) <= 180)')
      [[ -n $p ]] || die "'$what' is no place: the latitude goes from -90 to 90, the longitude from -180 to 180"
    elif [[ $what == auto ]]; then p=null
    else
      p=$(place_city city "$what")
      [[ -n $p ]] || die "'$what' is not in the system's list of cities. Give its coordinates, as a map shows them, such as: pc-lights schedule place 59.91,10.75 --name \"$what\""
      if [[ -n $name ]]; then p=$(jq -c --arg n "$name" '.name = $n' <<<"$p"); fi
    fi
    # As with new hours: what the case has now stays until the next boundary.
    place_refresh
    # shellcheck disable=SC2016 # jq, not shell
    sched_change --argjson p "$p" '$c | if $p then .place = $p else del(.place) end'
    sched_keep
  else place_refresh; fi
  if [[ -n $json ]]; then place_json; else place_status; fi
}
