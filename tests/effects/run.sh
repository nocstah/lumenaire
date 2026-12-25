#!/usr/bin/env bash
# run.sh — the moving light (lib/pc-lights/effects.py, js/Effects.js,
# lib/pc-lights/lianli-modes.json; docs/THEMES.md "Moving light").
#
#   tests/effects/run.sh [<folder of effects.py>]
#
# 1. check.py: the maths, the loops for every device layout in case.json, the
#    ladder, the files and the messages.
# 2. parity.mjs: js/Effects.js against effects.py, colour by colour, in node;
#    and in Qt's own engine when "qml" is there.
# 3. modes.jq: lianli-modes.json is what a saved answer of the daemon gives.
#
# Nothing here talks to a device, the daemon or the network. Three checks need
# something this repo does not carry, and are skipped without it:
#   PCL_TEST_TUZ=<program>     prints the size the daemon's compressor (tinyuz,
#                              4096-byte window) makes of its input
#   PCL_TEST_IPC_RS=<file>     lian-li-linux's crates/lianli-shared/src/ipc.rs
#   PCL_TEST_CAPS=<file>       a saved GetRgbCapabilities answer
set -uo pipefail
here=$(cd "$(dirname "$0")" && pwd)
repo=$(cd "$here/../.." && pwd)
lib=$(readlink -f "${1:-$repo/lib/pc-lights}")
passed=0 failed=0
ok() { passed=$((passed + 1)); printf 'ok   %s\n' "$1"; }
bad() { failed=$((failed + 1)); printf 'FAIL %s\n' "$1"; [[ -z ${2:-} ]] || head -20 <<<"$2" | sed 's/^/     /'; }
T=$(mktemp -d); trap 'rm -rf "$T"' EXIT

# ---- 1. python --------------------------------------------------------------------------
if python3 -B "$here/check.py" "$lib"; then ok "check.py"; else bad "check.py (see above)"; fi

# ---- 2. the panel's copy ----------------------------------------------------------------
if out=$(node "$here/parity.mjs" 2>&1); then ok "$out"; else bad "parity.mjs" "$out"; fi
qml=$(command -v qml || command -v qml6 || echo /usr/lib/qt6/bin/qml)
if [[ -x $qml ]]; then
  cat >"$T/strip.qml" <<EOF
import QtQml
import "file://$repo/js/Effects.js" as Effects
QtObject {
  Component.onCompleted: {
    const out = []
    for (const effect of ["drift", "breathe", "aurora", "ember", "rain", "sea"])
      out.push(Effects.strip({ effect: effect, colors: ["ea6962", "d8a657", "a9b665", "7daea3"], offset: 0.4 }, 60, 0.37).join(""))
    console.log("STRIP " + out.join(""))
    Qt.exit(0)
  }
}
EOF
  want=$(python3 -B -c 'import sys; sys.path.insert(0, sys.argv[1]); import effects as E
print("STRIP " + "".join("#%02x%02x%02x" % tuple(c) for e in E.EFFECTS for c in E.frame({"effect": e, "colors": ["ea6962", "d8a657", "a9b665", "7daea3"], "offset": 0.4}, 60, 0.37)))' "$lib")
  got=$(HOME=$T QT_QPA_PLATFORM=offscreen QT_FORCE_STDERR_LOGGING=1 QT_LOGGING_RULES='' timeout 20 "$qml" "$T/strip.qml" 2>&1)
  if [[ $got == *"$want"* ]]; then ok "Qt's engine draws the same strip"; else bad "Qt's engine draws the same strip" "$(cut -c1-300 <<<"$got")"; fi
else
  echo "skip Qt's own engine: no qml program here"
fi

# ---- 3. the built-in modes --------------------------------------------------------------
if [[ -n ${PCL_TEST_CAPS:-} ]]; then
  source=$(jq -r '._source | split(",")[0]' "$lib/lianli-modes.json")
  if out=$(diff <(jq -r --arg daemon "$source" --from-file "$here/modes.jq" "$PCL_TEST_CAPS") "$lib/lianli-modes.json"); then
    ok "modes.jq gives lianli-modes.json"
  else
    bad "modes.jq gives lianli-modes.json" "$out"
  fi
else
  echo "skip modes.jq: set PCL_TEST_CAPS to a saved GetRgbCapabilities answer"
fi

echo "$passed passed, $failed failed"
[[ $failed == 0 ]]
