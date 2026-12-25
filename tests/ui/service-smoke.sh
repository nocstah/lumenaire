#!/usr/bin/env bash
# The real Service.qml's screen-editor API (plan §5.4), desktop wallpaper API
# (contract v1.4), Omarchy pairing API (v1.5), kinds of light (v1.6)
# and variations (v1.7) against a canned engine.
#
#   tests/ui/service-smoke.sh
#
# The panel renders (tests/render.py) run on tests/FakeService.qml; this runs
# the Service itself, offscreen in quickshell, with LUMENAIRE_PCL_BIN pointed
# at tests/ui/fake-engine (the frozen contract views as replies). HOME and
# XDG_RUNTIME_DIR are scratch folders, so nothing reaches your config, the
# engine or the Lian Li daemon. It checks what the Service makes of each
# reply (service-smoke.qml logs a line per step) and the exact commands it
# sends, in order: one draft change at a time, --base-rev and --with-screens
# on each, edits waiting behind the change in flight; one wallpaper change at
# a time, shown at once and settled by the engine's view, a refusal in one
# line, "Use defaults" as the defaults, and a re-read when the engine's cache
# of the desktop changes; one pairing change at a time, `--now` unless the
# theme is on already and stays on, a failure that stays until someone sees
# it, a refusal in plain words, a question when the theme has a look, the
# engine's warning on what travels with it, and Design started on its own;
# a kind of light after the edits made before it, the last pick for a part and
# for the automatic themes the only one sent, a refusal as one line, and
# neither lost when the page closes; a Save waiting for a refused light is off;
# the theme's variations asked for once, only the last one picked sent;
# an edit that can't be kept is taken back, says so until the next one lands,
# and stops a waiting Save too; Discard opens the theme again without closing.
set -euo pipefail
here=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
repo=$(cd "$here/../.." && pwd)
command -v quickshell >/dev/null || { echo "service-smoke: quickshell not found; skipped"; exit 0; }
[[ -d /usr/share/omarchy/shell/Ui ]] || { echo "service-smoke: no Omarchy shell; skipped"; exit 0; }
w=$(mktemp -d)
trap 'rm -rf "$w"' EXIT
mkdir -p "$w/root/Lights" "$w/home/.cache/pc-lights/desktop" "$w/run"
chmod 700 "$w/run"
for n in Ui Commons; do ln -s "/usr/share/omarchy/shell/$n" "$w/root/$n"; done
cp -R "$repo/js" "$repo/service" "$w/root/Lights/"
cp "$here/service-smoke.qml" "$w/root/shell.qml"
: >"$w/calls.log"
env -u WAYLAND_DISPLAY -u DISPLAY -u HYPRLAND_INSTANCE_SIGNATURE \
  HOME="$w/home" XDG_RUNTIME_DIR="$w/run" XDG_CONFIG_HOME="$w/home/.config" XDG_CACHE_HOME="$w/home/.cache" \
  QT_QPA_PLATFORM=offscreen QT_QPA_PLATFORMTHEME= QT_QUICK_BACKEND=software LIBGL_ALWAYS_SOFTWARE=1 \
  LUMENAIRE_PCL_BIN="$here/fake-engine" SMOKE_LOG="$w/calls.log" \
  timeout 90 quickshell -p "$w/root" --no-color >"$w/out.log" 2>&1 || true

fails=0 checks=0
want() {   # want <file> <fixed string>
  checks=$((checks + 1))
  grep -qF -- "$2" "$1" || { fails=$((fails + 1)); echo "FAIL: no \"$2\" in $(basename "$1")"; }
}
for line in 'SMOKE ready v_minor=7' 'SMOKE view roles=7 editable=true state=idle' 'SMOKE list items=7' \
            'SMOKE frame for=/x/planet37.mp4 src=1920x1080' 'SMOKE job j-1790000400123-4821 state=encoding thumb=/t.webp' \
            "\"text\":\"Rotation turned off: pictures can't take turns.\"" 'SMOKE cancelled jobFor=null' \
            'SMOKE light queue=fans:ember,scene:drift pending=true' 'SMOKE light done note=null state=idle' \
            'SMOKE light note={"where":"fans.side","text":"The outer bar changed too: a fan can'"'"'t show an effect built into it beside a painted one.","level":"","tip":""}' \
            'SMOKE light refused={"where":"fans","text":"That light didn'"'"'t go through.","level":"urgent"' \
            'SMOKE edit waiting=true note=null primary=bad000' \
            "SMOKE edit failed error=A change didn't go through, so nothing is saved yet. detail=could not write the draft of sakura-2. waiting=false primary=ffd0e6" \
            'SMOKE edit landed error="" detail=""' 'SMOKE discard state=opening' 'SMOKE light save waiting=true' \
            'SMOKE variations available=true list=null' 'SMOKE variations n=8 first=original' \
            'SMOKE variation now=close queue=variation:triad' 'SMOKE variation in=triad note=null' \
            'SMOKE variation refused={"where":"variation","text":"That variation didn'"'"'t go through.","level":"urgent"' \
            'SMOKE variations closed=null' \
            'SMOKE closed screensView=null state=closed' \
            'SMOKE desktop available=true home=sakura stub=null' \
            'SMOKE desktop view theme=hellfire has_animated=null pause=true line=Applies when Hellfire is on' \
            'SMOKE desktop optimistic pause=false' 'SMOKE desktop invalid=false,false' \
            'SMOKE desktop settled settings={"animated":true,"pause_while_active":false,"resume_after_idle":10,"while_active":"still"} custom=true' \
            "SMOKE desktop error=That theme isn't there any more. local={}" \
            'SMOKE desktop reset settings={"animated":true,"pause_while_active":true,"resume_after_idle":5,"while_active":"freeze"} custom=false error=""' \
            'SMOKE desktop watch reread=true' 'SMOKE desktop closed state=closed view=null' \
            'SMOKE omarchy available=true agent=true how=Your pairing to=Sakura' \
            'SMOKE omarchy night now={"on":false,"night":true,"again":"00:00","offer":""}' \
            "SMOKE omarchy held notice=That theme isn't there any more. level=urgent actions=dismiss" 'SMOKE omarchy notice gone=true' \
            'SMOKE omarchy map=true second=false busy=map' 'SMOKE omarchy mapped how=Your pairing entry=null' \
            'SMOKE omarchy page slug=sakura-ink-pagoda stock=false hook=true' \
            "SMOKE omarchy error=That theme isn't there any more. tip=There is no case theme 'nope' (lumenaire scheme lists them)." \
            'SMOKE omarchy error after leaving the page=""' \
            "SMOKE omarchy invalid=Toxic can't go in the Omarchy theme: us88/clock.template.json runs a command; a look is data only." \
            "SMOKE omarchy write=That couldn't be saved. tip=Could not write in /home/you/.config/omarchy/themes/sakura-ink-pagoda." \
            'SMOKE omarchy bundle error="" replace=sakura done=null' \
            'SMOKE omarchy bundled error="" caution=true done=Sakura is in Sakura Ink Pagoda now. It names a sensor of this PC: remove that before you share the theme.' \
            'SMOKE omarchy added={"sakura-ink-pagoda":"sakura"} done=null' \
            'SMOKE omarchy unmapped how=Made from its colours to=""' 'SMOKE omarchy design=true' \
            'SMOKE omarchy scene=off effects=6 drift=true aurora=true shown=aurora' 'SMOKE omarchy scene settled=aurora again=false error=""' \
            "SMOKE omarchy scene back=aurora error=That couldn't be saved." \
            'SMOKE omarchy closed entry=null detail=null' 'SMOKE DONE'; do
  want "$w/out.log" "$line"
done
calls=(
  'theme edit sakura-2 --json'
  'theme screens sakura-2 --json'
  'media jobs --draft sakura-2 --json'
  'media list --for screen.fan3 --source library --draft sakura-2 --limit 60 --json'
  'media frame /x/planet37.mp4 --time 12.4 --max 960 --json'
  'media prepare /x/planet37.mp4 --for screen.fan3 --draft sakura-2 --then set --crop 656,236,608,608 --time 12.4 --json'
  'theme media set sakura-2 screen.fan3 media/fan-a.mp4 --base-rev 3 --with-screens --json'
  'theme set sakura-2 --patch-json [{"op":"add","path":"/screens/@screen.fan3/brightness","value":60}] --base-rev 3 --with-screens --json'
  'theme media clips sakura-2 screen.pump move 0 1 --base-rev 3 --with-screens --json'
  'theme media rotate sakura-2 screen.pump 900 --shuffle on --base-rev 3 --with-screens --json'
  'theme media mode sakura-2 screen.main template --base-rev 3 --with-screens --json'
  'theme media clips sakura-2 screen.pump add media/x.mp4 --at 2 --base-rev 3 --with-screens --json'
  'theme media clips sakura-2 screen.pump remove 1 --base-rev 3 --with-screens --json'
  'media cancel j-1790000400123-4821 --json'
  'theme set sakura-2 --patch-json [{"op":"remove","path":"/screens/@screen.fan3/brightness"}] --base-rev 3 --with-screens --json'
  'theme set sakura-2 --patch-json [{"op":"add","path":"/palette/primary","value":"ff0000"}] --base-rev 3 --json'
  'theme light sakura-2 fans ember --json'
  'theme light sakura-2 scene drift --json'
  'theme light sakura-2 fans.side Meteor --bar inner --json'
  'theme light sakura-2 fans nope --json'
  'theme set sakura-2 --patch-json [{"op":"add","path":"/palette/primary","value":"bad000"}] --base-rev 3 --json'
  'theme set sakura-2 --patch-json [{"op":"add","path":"/palette/primary","value":"00ff00"}] --base-rev 3 --json'
  'theme edit sakura-2 --fresh --json'
  'theme vary sakura-2 --json'
  'theme vary sakura-2 close --json'
  'theme vary sakura-2 triad --json'
  'theme vary sakura-2 nope --json'
  'theme light sakura-2 rings breathe --json'
  'theme vary sakura-2 night --json'
  'desktop --theme hellfire --json'
  'desktop set --theme hellfire pause false'
  'desktop set --theme hellfire resume 10'
  'desktop set --theme hellfire while still'
  'desktop set --theme nope animated false'
  'desktop --theme nope --json'
  'desktop reset --theme hellfire'
  'desktop --theme hellfire --json'
  'omarchy map sakura-ink-pagoda sakura --json'
  'omarchy map sakura-ink-pagoda stealth --now --json'
  'omarchy map sakura-ink-pagoda sakura --now --json'
  'omarchy map sakura-ink-pagoda hellfire --now --json'
  'omarchy map sakura-ink-pagoda nope --now --json'
  'omarchy status --json'
  'omarchy map sakura-ink-pagoda sakura --json'
  'omarchy map sakura-ink-pagoda nope --now --json'
  'omarchy bundle toxic sakura-ink-pagoda --json'
  'omarchy bundle matrix sakura-ink-pagoda --json'
  'omarchy bundle sakura sakura-ink-pagoda --json'
  'omarchy bundle sakura sakura-ink-pagoda --force --json'
  'omarchy unmap sakura-ink-pagoda --now --json'
  'omarchy design'
  'omarchy scene aurora --json'
  'omarchy scene rain --json'
  'omarchy scene off --json'
  'theme light sakura-2 ram rain --json'
  'theme save sakura-2 --no-apply --json'
)
for c in "${calls[@]}"; do want "$w/calls.log" "$c"; done
want "$w/calls.log" 'omarchy list --json'   # beside "omarchy status", so in either order
# A Save that waited for a refused light or edit was dropped: the only one is the last.
checks=$((checks + 1))
[[ $(grep -c '^theme save' "$w/calls.log") == 1 ]] || { fails=$((fails + 1)); echo "FAIL: not one save"; }
for c in 'fans aurora' 'omarchy scene drift'; do   # passed over on the way to the last pick
  checks=$((checks + 1))
  if grep -qF -- "$c" "$w/calls.log"; then fails=$((fails + 1)); echo "FAIL: \"$c\" reached the engine"; fi
done
# In order: the lines above appear in the log in this sequence.
checks=$((checks + 1))
if ! python3 - "$w/calls.log" "${calls[@]}" <<'EOF'
import sys
log = open(sys.argv[1]).read().splitlines()
at = -1
for c in sys.argv[2:]:
    try:
        i = next(k for k in range(at + 1, len(log)) if log[k] == c)
    except StopIteration:
        sys.exit(f'out of order: {c}')
    at = i
EOF
then fails=$((fails + 1)); echo "FAIL: the engine calls are out of order"; fi
checks=$((checks + 1))
if grep -E 'TypeError|ReferenceError|is not a function|Cannot read property' "$w/out.log"; then fails=$((fails + 1)); echo "FAIL: script errors"; fi
if (( fails )); then echo "--- quickshell"; grep -v 'Socket error\|IPC server' "$w/out.log" | tail -30; echo "--- engine calls"; cat "$w/calls.log"; fi
echo "service-smoke: $checks checks, $fails failed"
exit $(( fails > 0 ))
