#!/usr/bin/env bash
# looks.sh — what Lumenaire makes of each of Omarchy's own themes, for the page.
#
# The engine builds them in a scratch home, for the made-up PC of the tests, and
# looks.mjs keeps their lights and colours in src/data/looks.json. No picture of
# a theme is taken over. Nothing here reaches hardware or your own themes.
#
#   site/tools/looks.sh          (needs Omarchy's themes, ffmpeg and magick)
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd)
repo=$(cd "$here/../.." && pwd)
omarchy=${OMARCHY_PATH:-/usr/share/omarchy}
work=$(mktemp -d "${TMPDIR:-/tmp}/lumenaire-looks.XXXX")
trap 'rm -rf "$work"' EXIT
mkdir -p "$work"/{bin,views,home/run,home/.config/pc-lights,home/.cache/pc-lights}
for n in openrgb systemctl systemd-run omarchy-shell logger notify-send; do
  printf '#!/bin/sh\nexit 1\n' >"$work/bin/$n"; chmod +x "$work/bin/$n"
done
cp "$repo/tests/fixtures/profile.example-desktop.json" "$work/home/.config/pc-lights/profile.json"
cp -r "$repo/examples/themes" "$work/home/.config/pc-lights/themes"
cp -r "$here"/themes/* "$work/home/.config/pc-lights/themes/"   # the page's own
lum() {
  env HOME="$work/home" XDG_RUNTIME_DIR="$work/home/run" PATH="$work/bin:$PATH" OMARCHY_PATH="$omarchy" \
    AUTO_THEME_INNER=1 PCL_NOTIFY=/bin/true "$repo/bin/lumenaire" "$@"
}
export -f lum; export work repo omarchy
find "$omarchy/themes" -mindepth 1 -maxdepth 1 -type d -printf '%f\n' | sort |
  xargs -P 4 -I{} bash -c 'lum omarchy build {} --json >/dev/null 2>"$work/{}.log" || { cat "$work/{}.log" >&2; exit 1; }'
for t in "$work"/home/.config/pc-lights/themes/*/; do
  t=$(basename "$t"); lum theme show "$t" --json >"$work/views/$t.json"
done
node "$here/looks.mjs" "$work/views" "$omarchy/themes"
