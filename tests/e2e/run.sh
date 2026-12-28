#!/usr/bin/env bash
# run.sh — end-to-end "other machine" simulations (portability plan §14.6).
#
#   tests/e2e/run.sh [--engine PATH] [-v]
#
# For each machine in tests/detect/fixtures (a-openrgb-intel: OpenRGB only,
# Intel coretemp and an amdgpu dGPU; b-slinf-round-pump: SL-INF fans and a
# round HydroShift LCD pump, no Strimers, no OpenRGB; c-nothing), in a fresh
# fixture $HOME with tests/e2e/overrides.sh as PCL_TEST_OVERRIDES:
#   1. pc-lights detect writes a v1 profile;
#   2. the three examples/themes and one migrated real theme
#      (tests/theme/sakura.v3.json, the v3 sakura with empty stand-in media)
#      render: exit 0, a skip note for every backend with nothing to drive,
#      no error on stderr; sakura's pump media is never put on a round pump
#      (coverage "none", and the pump's config entry is left as it was);
#      a theme with moving light renders too, and moves what that PC has;
#   3. status --json, themes --json and sensors --json are valid contract v1(.1);
#   4. install --dry-run and --all --dry-run exit 0, would link both names
#      (lumenaire and its alias pc-lights) and the agent skill, and write
#      nothing.
# Then, in fixture $HOMEs with some agent harnesses, the agent skill:
#   5. install --agents links it into ~/.agents/skills and each harness that is
#      there, makes nothing for one that isn't, changes nothing the second time
#      or with --dry-run, and leaves a skill of the user's own by that name
#      alone without --replace (which backs it up first);
#      The app gets its launcher entry the same way (install --app); the links
#      of the bar plugin it replaced move along, "update" brings a clone up to
#      date and keeps what the user changed, "uninstall" takes out what install
#      put in and nothing else;
#   6. the skill file itself: its front matter, its size, no harness named, and
#      every engine verb it uses is one the engine has.
# PCL_E2E_KEEP=1 keeps the scratch dir (printed by bash -x) for a look.
# Nothing reaches the daemon, sysfs, the units or OpenRGB: a refusing
# "openrgb" goes first in PATH, and the overrides replace every device read.
# shellcheck disable=SC2016  # jq filters are single-quoted on purpose
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd)
repo=$(cd "$here/../.." && pwd)
engine=$repo/bin/pc-lights verbose=''
while (( $# )); do
  case $1 in
    --engine) engine=$2; shift 2 ;;
    -v) verbose=1; shift ;;
    *) sed -n '2,/^set -euo/{/^# shellcheck/d;/^#/s/^# \{0,1\}//p}' "$0" >&2; exit 2 ;;
  esac
done
engine=$(readlink -f "$engine")
[[ -x $engine ]] || { echo "run.sh: no engine at $engine" >&2; exit 2; }

real_home=$HOME
work=$(mktemp -d)
trap '[[ -n ${PCL_E2E_KEEP:-} ]] || rm -rf "$work"' EXIT
mkdir -p "$work/bin"
printf '#!/bin/sh\necho "tests/e2e: blocked: openrgb $*" >&2\necho blocked >>"$HOME/openrgb-real-calls.log"\nexit 99\n' >"$work/bin/openrgb"
chmod +x "$work/bin/openrgb"
export PATH=$work/bin:$PATH

passed=0 failed=0
ok() { passed=$((passed + 1)); printf 'ok   %s\n' "$1"; }
bad() { failed=$((failed + 1)); printf 'FAIL %s\n' "$1"; if [[ -n ${2:-} ]]; then printf '%s\n' "$2" | head -30 | sed 's/^/     /'; fi; }
jcheck() {   # jcheck <name> <jq filter> <json text> [jq args...]
  local n=$1 f=$2 j=$3; shift 3
  if jq -e "$@" "$f" >/dev/null 2>&1 <<<"$j"; then ok "$n"; else bad "$n" "$(jq -c "$@" "$f" 2>&1 <<<"$j" | head -c 600)"; fi
}
# Errors a render must not print (log lines like "profile stale" are fine).
errs() { grep -iE 'error|fail|refus|cannot|could not|not found|invalid|missing|blocked' "$1" || true; }

# fakesys <fixture> <root>: a sysfs/procfs tree from the fixture's tables.
fakesys() {
  local fx=$1 root=$2 h k v d pd bus
  mkdir -p "$root/sys/class/hwmon" "$root/sys/devices" "$root/proc"
  while IFS=$'\t' read -r h k v; do
    [[ -n $h ]] || continue
    d=$root/sys/class/hwmon/$h; mkdir -p "$d"
    case $k in
      device) if [[ -n $v ]]; then pd=$root/sys/devices/${v##*/}; mkdir -p "$pd"; ln -sfn "$pd" "$d/device"; fi ;;
      *) printf '%s\n' "$v" >"$d/$k" ;;
    esac
  done <"$fx/hwmon.tsv"
  if [[ -s $fx/nvidia-information ]]; then
    bus=$(awk -F':[ \t]+' '/^Bus Location:/ { print $2 }' "$fx/nvidia-information")
    mkdir -p "$root/proc/driver/nvidia/gpus/$bus"
    cp "$fx/nvidia-information" "$root/proc/driver/nvidia/gpus/$bus/information"
  fi
}

echo "engine: $engine ($(sha256sum <"$engine" | cut -c1-16))"
for fxdir in "$repo"/tests/detect/fixtures/*/; do
  fxdir=${fxdir%/} m=${fxdir##*/}
  echo "== $m"
  H=$work/$m/home SYS=$work/$m/fake; mkdir -p "$H/.cache/pc-lights" "$H/.config/pc-lights/themes"
  if [[ -f $fxdir/openrgb-list.txt ]]; then cp "$fxdir/openrgb-list.txt" "$H/.cache/pc-lights/openrgb-list.txt"; fi
  fakesys "$fxdir" "$SYS"
  pcl() { HOME=$H PCL_REAL_HOME=$real_home PCL_DETECT_FX=$fxdir PCL_E2E_SYS=$SYS PCL_TEST_OVERRIDES=$here/overrides.sh "$engine" "$@"; }

  # 1. detect
  if pcl detect >"$work/$m/detect.out" 2>"$work/$m/detect.err"; then ok "$m: detect exits 0"
  else bad "$m: detect exits 0" "$(cat "$work/$m/detect.err")"; fi
  P=$H/.config/pc-lights/profile.json
  jcheck "$m: a v1 profile" '.v == 1 and (.devices | type) == "object" and (.roles | type) == "object"' "$(cat "$P" 2>/dev/null || echo null)"
  lianli=$(jq -r '[.devices[] | select(.backend == "lianli" and .present)] | length' "$P" 2>/dev/null || echo 0)
  orgb=$(jq -r '[.devices[] | select(.backend == "openrgb" and .present and .kind != "duplicate")] | length' "$P" 2>/dev/null || echo 0)

  # 2. themes: the examples and the migrated sakura (empty stand-in media).
  for d in "$repo"/examples/themes/*/; do cp -r "$d" "$H/.config/pc-lights/themes/"; done
  S=$H/.config/pc-lights/themes/sakura
  mkdir -p "$S/media/pump" "$S/us88"
  cp "$repo/tests/theme/sakura.v3.json" "$S/theme.json"
  for f in fan-a fan-b fan-c fan-d fan-e pump pump/1; do : >"$S/media/$f.mp4"; done
  echo '{"id": "us88-sakura", "background": {"path": "us88/bg.png"}, "widgets": []}' >"$S/us88/us88-sakura.template.json"
  echo aurora >"$H/.config/pc-lights/scheme"
  for t in aurora ember glacier sakura; do
    rc=0; pcl render "$t" >"$work/$m/$t.out" 2>"$work/$m/$t.err" || rc=$?
    e=$(errs "$work/$m/$t.err")
    if (( rc == 0 )) && [[ -z $e ]]; then ok "$m: render $t (exit 0, no errors)"
    else bad "$m: render $t: exit $rc" "$(cat "$work/$m/$t.err")"; fi
    [[ -z $verbose ]] || sed 's/^/     | /' "$work/$m/$t.out" | head -12
    note_ok=1
    if (( lianli == 0 )) && ! grep -q '^# lianli: skipped (' "$work/$m/$t.out"; then note_ok=; fi
    if (( orgb == 0 )) && ! grep -q '^# openrgb: skipped (' "$work/$m/$t.out"; then note_ok=; fi
    if (( lianli > 0 )) && ! grep -q '^# .rgb$' "$work/$m/$t.out"; then note_ok=; fi
    if (( orgb > 0 )) && ! grep -q '^# openrgb (RAM ids: ' "$work/$m/$t.out"; then note_ok=; fi
    if [[ -n $note_ok ]]; then ok "$m: render $t: a section per backend, a skip note for each with nothing to drive"
    else bad "$m: render $t: sections and skip notes" "$(grep '^#' "$work/$m/$t.out")"; fi
  done
  # A round pump never gets the wide-curve pump clips.
  tj=$(pcl themes --json 2>"$work/$m/themes.err" || true)
  if jq -e '.roles["screen.pump"] != null' "$P" >/dev/null 2>&1; then
    jcheck "$m: sakura's pump media is not put on the round pump (coverage none)" \
      '.[] | select(.name == "sakura") | .coverage.roles["screen.pump"] == "none"' "$tj"
    want=$(jq -c '.lcds' "$fxdir/lianli/config.json")
    got=$(sed -n '/^# .lcds$/,/^# .thermal_alert$/p' "$work/$m/sakura.out" | sed '1d;$d' | jq -c .)
    if [[ $got == "$want" ]]; then ok "$m: render sakura leaves the pump's config entry as it was"
    else bad "$m: render sakura changed the pump's config entry" "$got"; fi
  fi

  # A theme that moves, on a PC the theme's maker never saw: it moves what can
  # move there. Devices nobody measured take any built-in effect there is.
  # (The fans of b say nothing of their LEDs, so only a's RAM is seen to move.)
  mkdir -p "$H/.config/pc-lights/themes/tide"
  echo '{"v": 3, "palette": {"primary": "00d8ff", "secondary": "7a1aff"}, "scene": {"effect": "aurora"}, "roles": {"rings": {"gradient": ["00d8ff", "7a1aff"]}}}' \
    >"$H/.config/pc-lights/themes/tide/theme.json"
  rc=0; pcl render tide >"$work/$m/tide.out" 2>"$work/$m/tide.err" || rc=$?
  e=$(errs "$work/$m/tide.err")
  can=$(jq -r '[.roles | to_entries[] | select(.value.managed != false) | .key | select(test("^(fans|strimer)\\.") or . == "ram")] | length' "$P")
  if (( rc == 0 )) && [[ -z $e ]] && { [[ $m != a-* ]] || grep -q aurora "$work/$m/tide.out"; }; then ok "$m: render a theme that moves ($can roles can)"
  else bad "$m: render a theme that moves: exit $rc" "$(cat "$work/$m/tide.err"; grep '^#' "$work/$m/tide.out")"; fi
  jcheck "$m: themes --json: moving is what this PC will show" '.[] | select(.name == "tide")
    | ($n == "0" or .moving == "aurora") and ([.coverage.roles[] | select(. == "scene")] | length) == ($n | tonumber)' \
    "$(pcl themes --json 2>/dev/null)" --arg n "$can"
  if jq -e '.roles | has("fans.bottom")' "$P" >/dev/null; then
    jq '.roles.fans = {mode: "Hourglass", colors: ["00d8ff"]} | del(.scene)' "$H/.config/pc-lights/themes/tide/theme.json" >"$work/t.json" && cp "$work/t.json" "$H/.config/pc-lights/themes/tide/theme.json"
    if pcl render tide >"$work/$m/tide.out" 2>"$work/$m/tide.err"; then ok "$m: fans nobody measured take a built-in effect their maker may have"
    else bad "$m: fans nobody measured: a built-in effect" "$(cat "$work/$m/tide.err")"; fi
  fi
  rm -r "$H/.config/pc-lights/themes/tide"

  # 3. the JSON contract
  sj=$(pcl status --json 2>"$work/$m/status.err" || true)
  jcheck "$m: status --json is v1.1 with the profile" '.v == 1 and .v_minor >= 1 and .profile.state == "ok"
    and (.screens_on_usb.want | type == "number") and (.screens_on_usb.have | type == "number")
    and (.labels | type == "object") and (.profile.backends | type == "object")' "$sj"
  rc=0; st=$(pcl status 2>&1) || rc=$?
  if (( rc == 0 )) && grep -q '^scheme: ' <<<"$st" && ! grep -qE 'jq: |parse error|No such file' <<<"$st"; then ok "$m: status in words: exit 0, no error of jq's"
  else bad "$m: status in words: exit $rc" "$st"; fi
  jcheck "$m: themes --json lists the 4 themes with schema 3 and coverage" 'length == 4
    and all(.[]; .schema == 3 and (.coverage.summary | type == "string") and (.colors | type == "object"))' "$tj"
  se=$(pcl sensors --json 2>"$work/$m/sensors.err" || true)
  jcheck "$m: sensors --json is valid" '.v == 1 and .source == "profile" and (.gpus | type == "array") and (.ram | type == "array")
    and ([.cpu, .gpu][] | . == null or (.available | type == "boolean"))' "$se"
  case $m in
    a-*) jcheck "$m: sensors: coretemp package, the amdgpu dGPU, two jc42" '.cpu.driver == "coretemp" and .cpu.available
           and .gpu.driver == "amdgpu" and .gpu.integrated == false and .gpu.available and (.ram | length) == 2 and .coolant == null' "$se" ;;
    b-*) jcheck "$m: sensors: zenpower Tdie, NVIDIA via nvidia-smi, coolant from the AIO" '.cpu.driver == "zenpower" and .cpu.label == "Tdie"
           and .cpu.available and .gpu.kind == "nvidia-smi" and .coolant.device_id == "hid:0416:7398:3-4" and .pump.field == "fan_rpms"' "$se" ;;
    c-*) jcheck "$m: sensors: nothing at all" '.cpu == null and .gpu == null and .gpus == [] and .ram == [] and .coolant == null' "$se" ;;
  esac

  # 4. install --dry-run: says what it would do, writes nothing.
  before=$(find "$H" -printf '%P %s %T@\n' | sort | sha256sum)
  for args in "--dry-run" "--all --dry-run"; do
    rc=0
    # shellcheck disable=SC2086
    pcl install $args >"$work/$m/install.out" 2>&1 || rc=$?
    if (( rc == 0 )) && grep -q 'dry run' "$work/$m/install.out" && grep -q 'would.*link .*/.local/bin/lumenaire -> .*/bin/lumenaire$' "$work/$m/install.out" \
         && grep -q 'would.*link .*/.local/bin/pc-lights -> .*/bin/lumenaire$' "$work/$m/install.out"; then
      ok "$m: install $args: exit 0, would link the engine as lumenaire and pc-lights"
    else bad "$m: install $args: exit $rc" "$(cat "$work/$m/install.out")"; fi
  done
  if grep -q "would.*link ~/.agents/skills/lumenaire -> .*/agents/skills/lumenaire$" "$work/$m/install.out"; then
    ok "$m: install --all --dry-run: would link the agent skill"
  else bad "$m: install --all --dry-run: no agent skill" "$(cat "$work/$m/install.out")"; fi
  if [[ $(find "$H" -printf '%P %s %T@\n' | sort | sha256sum) == "$before" ]]; then ok "$m: install --dry-run wrote nothing"
  else bad "$m: install --dry-run wrote into the fixture HOME"; fi
  if [[ -e $H/openrgb-real-calls.log ]]; then bad "$m: something tried to run the real openrgb"; else ok "$m: the real openrgb was never run"; fi
done

# ---- 5. the agent skill -------------------------------------------------------
echo "== install --agents"
root=$(dirname "$(dirname "$engine")") skill=$root/agents/skills/lumenaire
fxdir=$repo/tests/detect/fixtures/c-nothing
# ain <home> <command...>: the engine in that fixture home; output in $out, exit code in $rc.
ain() {
  local h=$1; shift
  rc=0
  out=$(HOME=$h PCL_REAL_HOME=$real_home PCL_DETECT_FX=$fxdir PCL_E2E_SYS=$work/c-nothing/fake \
    PCL_TEST_OVERRIDES=$here/overrides.sh "$engine" "$@" 2>&1) || rc=$?
}
ainst() { local h=$1; shift; ain "$h" install "$@"; }
# Everything in a home but the engine's cache folder, which any run may make.
tree() { find "$1" -path "$1/.cache" -prune -o -printf '%P %y %s %T@ %l\n' | sort | sha256sum; }
links() { [[ -L $1 && $(readlink "$1") == "$skill" && -f $1/SKILL.md ]]; }   # links <path>: it is our link, and it works

A=$work/agents; mkdir -p "$A/.claude" "$A/.pi/agent" "$A/.cache"
before=$(tree "$A"); ainst "$A" --agents --dry-run
if (( rc == 0 )) && [[ $(tree "$A") == "$before" ]] && [[ $(grep -c 'would.*link .*/skills/lumenaire -> ' <<<"$out") == 3 ]]; then
  ok "--agents --dry-run: names the 3 links it would make, writes nothing"
else bad "--agents --dry-run: exit $rc" "$out"; fi
ainst "$A"
if (( rc == 0 )) && [[ ! -e $A/.agents && ! -e $A/.claude/skills ]]; then ok "install without --agents: no skill"
else bad "install without --agents: exit $rc" "$out"; fi
ainst "$A" --agents
if (( rc == 0 )) && links "$A/.agents/skills/lumenaire" && links "$A/.claude/skills/lumenaire" && links "$A/.pi/agent/skills/lumenaire"; then
  ok "--agents: linked into ~/.agents/skills and the harnesses that are there"
else bad "--agents: exit $rc" "$out"; fi
if [[ ! -e $A/.codex && ! -e $A/.gemini && ! -e $A/.hermes && $(grep -c 'skip .*/skills/lumenaire (no ~/' <<<"$out") == 3 ]]; then
  ok "--agents: nothing is made for a harness that isn't there, and it says so"
else bad "--agents: harnesses that aren't there" "$(ls -A "$A"; echo "$out")"; fi
before=$(tree "$A"); ainst "$A" --agents
if (( rc == 0 )) && grep -q 'done *0 change(s)' <<<"$out" && [[ $(tree "$A") == "$before" ]]; then ok "--agents again: 0 changes"
else bad "--agents again: exit $rc" "$out"; fi

# A skill of the user's own by that name: a folder in one place, a link in another.
A=$work/agents-own; mkdir -p "$A/.claude/skills/lumenaire" "$A/.codex/skills" "$A/.gemini" "$A/mine" "$A/.cache/pc-lights"
echo "my own notes" >"$A/.claude/skills/lumenaire/SKILL.md"; ln -s "$A/mine" "$A/.codex/skills/lumenaire"
ainst "$A" --agents
if (( rc == 1 )) && [[ $(cat "$A/.claude/skills/lumenaire/SKILL.md") == "my own notes" && $(readlink "$A/.codex/skills/lumenaire") == "$A/mine" ]] \
     && [[ $(grep -c 'held .*/skills/lumenaire exists' <<<"$out") == 2 ]]; then
  ok "--agents: the user's own skill of that name is kept (folder and link), exit 1"
else bad "--agents: the user's own skill: exit $rc" "$out"; fi
if links "$A/.agents/skills/lumenaire" && links "$A/.gemini/config/skills/lumenaire"; then ok "--agents: the other harnesses still get theirs"
else bad "--agents: the other harnesses" "$out"; fi
# An apply that is running holds back the engine's links, never the skill's
# (they have the same name).
jq -n --argjson pid $$ '{v: 1, pid: $pid, op: "pick"}' >"$A/.cache/pc-lights/busy.json"
ainst "$A" --agents --replace
B=$A/.cache/pc-lights/install-backup
if (( rc == 0 )) && links "$A/.claude/skills/lumenaire" && links "$A/.codex/skills/lumenaire" \
     && [[ $(cat "$B/claude-skill-lumenaire.pre-install/SKILL.md") == "my own notes" && $(cat "$B/codex-skill-lumenaire.pre-install.link") == "$A/mine" ]]; then
  ok "--agents --replace: linked, the user's own backed up, also while an apply runs"
else bad "--agents --replace: exit $rc" "$out"; fi
rm "$A/.claude/skills/lumenaire"; mkdir "$A/.claude/skills/lumenaire"; echo "newer notes" >"$A/.claude/skills/lumenaire/SKILL.md"
ainst "$A" --agents --replace
if (( rc == 0 )) && [[ $(cat "$B/claude-skill-lumenaire.pre-install/SKILL.md") == "my own notes" ]] \
     && [[ $(cat "$B/claude-skill-lumenaire.pre-install.old/SKILL.md") == "newer notes" ]]; then ok "--agents --replace: a second backup never replaces the first"
else bad "--agents --replace, a second time: exit $rc" "$out"; fi

# the app's entry in the launcher, and its verb
echo "== install --app"
A=$work/app; mkdir -p "$A/.cache"
before=$(tree "$A"); ainst "$A" --app --dry-run
if (( rc == 0 )) && [[ $(tree "$A") == "$before" ]] && grep -q 'would.*applications/lumenaire.desktop' <<<"$out"; then ok "--app --dry-run: names its entry, writes nothing"
else bad "--app --dry-run: exit $rc" "$out"; fi
ainst "$A" --app
D=$A/.local/share/applications/lumenaire.desktop I=$A/.local/share/icons/hicolor/scalable/apps/lumenaire.svg
if (( rc == 0 )) && cmp -s "$D" "$root/app/lumenaire.desktop" && cmp -s "$I" "$root/app/dist/icon.svg"; then ok "--app: the entry and its icon are in the launcher"
else bad "--app: exit $rc" "$out"; fi
before=$(tree "$A"); ainst "$A" --app
if (( rc == 0 )) && [[ $(tree "$A") == "$before" ]]; then ok "--app again: 0 changes"
else bad "--app again: exit $rc" "$out"; fi
echo "Name=Mine" >"$D"; ainst "$A" --app
if (( rc == 1 )) && [[ $(cat "$D") == "Name=Mine" ]]; then ok "--app: an entry of the user's own is kept, exit 1"
else bad "--app: the user's own entry: exit $rc" "$out"; fi
ain "$A" app --nonsense
if (( rc == 2 )) && grep -q '^lumenaire: usage: lumenaire app' <<<"$out"; then ok "app --nonsense: says its usage, exit 2"
else bad "app --nonsense: exit $rc" "$out"; fi

# from the bar plugin (until December 2026) to the app
echo "== from the plugin, update, uninstall"
A=$work/moved old=$work/moved/.config/omarchy/plugins/io.github.nocstah.lumenaire
mkdir -p "$A/.cache" "$A/.local/bin" "$A/other/bin" "$old/bin" "$A/.config/omarchy"; : >"$old/bin/lumenaire"; : >"$A/other/bin/lumenaire"
ln -s "$old/bin/lumenaire" "$A/.local/bin/lumenaire"; ln -s "$A/other/bin/lumenaire" "$A/.local/bin/pc-lights"
ainst "$A"
if (( rc == 1 )) && [[ $(readlink "$A/.local/bin/lumenaire") == "$root/bin/lumenaire" && $(readlink "$A/.local/bin/pc-lights") == "$A/other/bin/lumenaire" ]] \
     && grep -q 'next .*omarchy plugin remove io.github.nocstah.lumenaire' <<<"$out"; then ok "a link into the old plugin moves to the app, any other link is held; it says how to take the plugin out"
else bad "from the plugin: exit $rc" "$out"; fi

G=$work/upstream; mkdir -p "$G"; cp -R "$root"/{bin,lib,systemd,hooks,workarounds,examples,agents} "$G/"; mkdir "$G/app"; cp -R "$root"/app/{dist,open.py,serve.py,ask.py,lumenaire.desktop} "$G/app/"
find "$G" -name __pycache__ -prune -exec rm -r {} +
printf '__pycache__/\n' >"$G/.gitignore"
gt() { git -C "$G" -c user.name=T -c user.email=t@example.invalid -c commit.gpgsign=false "$@" >/dev/null 2>&1; }
gt init -b main && gt add -A && gt commit -m one
A=$work/clone; mkdir -p "$A/.cache" "$A/.config/omarchy" "$A/.local/share"; C=$A/.local/share/lumenaire
git clone -q "$G" "$C"
engine_was=$engine engine=$C/bin/lumenaire
ainst "$A" --units --hook --app --desktop; U=$A/.config/systemd/user
ain "$A" update
if (( rc == 0 )) && grep -q 'up to date' <<<"$out"; then ok "update: nothing new, nothing done"; else bad "update, nothing new: exit $rc" "$out"; fi
echo "# mine" >>"$U/pc-lights-clips.timer"
for f in pc-lights.service pc-lights-clips.timer; do echo "# newer" >>"$G/systemd/$f"; done; gt commit -am two
ain "$A" update
if (( rc == 1 )) && grep -q '^# newer' "$U/pc-lights.service" && grep -q '^# mine' "$U/pc-lights-clips.timer" && ! grep -q '^# newer' "$U/pc-lights-clips.timer" \
     && grep -q 'held .*pc-lights-clips.timer' <<<"$out" && grep -q ' two$' <<<"$out"; then ok "update: pulls, renews a unit nobody touched, keeps the one that was changed and says so"
else bad "update: exit $rc" "$out"; fi
echo "# mine" >>"$C/lib/pc-lights/install.sh"; ain "$A" update
if (( rc == 1 )) && grep -q 'changes of your own' <<<"$out"; then ok "update: a clone with changes of its own is left alone"; else bad "update, a changed clone: exit $rc" "$out"; fi
git -C "$C" checkout -q -- lib
mkdir -p "$A/.config/pc-lights/themes/mine"; echo '{}' >"$A/.config/pc-lights/themes/mine/theme.json"
rm "$A/.local/bin/pcl-heavy"; ln -s /usr/bin/true "$A/.local/bin/pcl-heavy"
before=$(tree "$A"); ain "$A" uninstall --dry-run
if (( rc == 0 )) && [[ $(tree "$A") == "$before" ]] && grep -q 'would .*remove the link ~/.local/bin/lumenaire' <<<"$out"; then ok "uninstall --dry-run: says what it would do, changes nothing"
else bad "uninstall --dry-run: exit $rc" "$out"; fi
ain "$A" uninstall
left=$(find "$A" -path "$C" -prune -o -path "$A/.cache" -prune -o \( -type f -o -type l \) -printf '%P\n' | sort | tr '\n' ' ')
if (( rc == 0 )) && [[ $left == ".config/pc-lights/themes/mine/theme.json .local/bin/pcl-heavy " ]] && grep -q '^# mine' "$A/.cache/pc-lights/install-backup/pc-lights-clips.timer.uninstalled"; then
  ok "uninstall: everything of ours is gone; themes, a link that leads elsewhere and a changed unit (in the backup) stay"
else bad "uninstall: exit $rc, left: $left" "$out"; fi
engine=$engine_was

# ---- 6. the skill file --------------------------------------------------------
echo "== the agent skill itself"
md=$skill/SKILL.md
desc=$(sed -n '/^description: >$/,/^---$/p' "$md" | sed '1d;$d' | sed 's/^  //')
if [[ $(sed -n 1p "$md") == --- && $(sed -n 2p "$md") == "name: ${skill##*/}" ]] && (( ${#desc} > 0 && ${#desc} <= 1024 )); then
  ok "front matter: the folder's name, a description of at most 1024 characters"
else bad "front matter: the name, or a description of ${#desc} characters" "$(head -5 "$md")"; fi
n=$(wc -l <"$md")
if (( n < 200 )); then ok "under 200 lines ($n)"; else bad "$n lines: 200 is the limit"; fi
e=$(grep -niE 'claude|codex|gemini|hermes|copilot|cursor' "$md" || true)
if [[ -z $e ]]; then ok "names no harness"; else bad "names a harness" "$e"; fi
# Every "lumenaire <verb>" in it, and the second word of the verbs that have
# verbs of their own, must be in the engine's own usage texts.
declare -A usage=()
ain "$A" no-such-verb; usage[.]=$out
for g in "omarchy --help" theme media "clips no-such" "schedule no-such"; do
  # shellcheck disable=SC2086
  ain "$A" $g; usage[${g%% *}]=$out
done
e='' n=0
while read -r _ v v2 _; do
  if [[ $v == --detach ]]; then v=$v2 v2=''; fi
  n=$((n + 1))
  grep -qE "(^|[^a-z-])$v([^a-z-]|$)" <<<"${usage[.]}" || e+="lumenaire $v"$'\n'
  [[ -n ${usage[$v]:-} && $v2 =~ ^[a-z]+$ ]] || continue
  grep -qE "(^|[^a-z-])$v2([^a-z-]|$)" <<<"${usage[$v]}" || e+="lumenaire $v $v2"$'\n'
done < <(grep -oE '(^ *|`)lumenaire [a-z-][^`]*' "$md" | tr -d '`' | sort -u)
if (( n > 20 )) && [[ -z $e ]]; then ok "each of the $n commands in it uses verbs the engine has"
else bad "commands the engine doesn't have ($n looked at)" "$e"; fi

echo
echo "passed $passed, failed $failed"
(( failed == 0 ))
