#!/usr/bin/env bash
# run.sh — the app (docs/APP.md): its types and unit tests, the page that is
# committed, and its server with a stand-in agent. Nothing reaches the case:
# scratch homes, no daemon, no units, no real agent.
#
#   tests/app/run.sh [types|unit|dist|server ...]   (default: all, side by side)
#
# types, unit and dist need the app's packages ("make app" installs them) and are
# skipped, with a word, when they aren't there. The server's tests need Python only.
# shellcheck disable=SC2329  # the four parts are called by name
set -uo pipefail
here=$(cd "$(dirname "$0")" && pwd)
repo=$(cd "$here/../.." && pwd)
web=$repo/app/web
work=$(mktemp -d)
trap 'rm -r -- "${work:?}"' EXIT

types() { "$web/node_modules/.bin/tsc" --noEmit -p "$web" && echo "ok   types"; }
unit() { (cd "$web" && node_modules/.bin/vitest run --reporter=verbose) 2>&1 | grep -v 'localStorage\|trace-warnings'; }
# The committed page is what its source gives.
dist() {
  (cd "$web" && node_modules/.bin/vite build --logLevel error --outDir "$work/dist") || return 1
  diff -r "$work/dist" "$repo/app/dist" >"$work/diff" && echo "ok   app/dist is what app/web builds" && return 0
  echo 'FAIL app/dist is not what app/web builds: run "make app" and commit it'
  head -5 "$work/diff"
  return 1
}
server() { python3 "$here/server.py"; }

(( $# )) || set -- types unit dist server
failed=0 pids=() names=()
for part in "$@"; do
  case $part in
    types | unit | dist)
      if [[ ! -x $web/node_modules/.bin/vite ]]; then echo "skip $part: the app's packages are not installed (make app)"; continue; fi ;;
    server) ;;
    *) sed -n '2,/^set -uo/{/^#/s/^# \{0,1\}//p}' "$0" >&2; exit 2 ;;
  esac
  "$part" >"$work/$part.log" 2>&1 &
  pids+=($!) names+=("$part")
done
for i in "${!pids[@]}"; do
  if wait "${pids[i]}"; then rc=0; else rc=1 failed=$((failed + 1)); fi
  echo "== ${names[i]}$( ((rc)) && echo ' FAILED')"
  cat "$work/${names[i]}.log"
done
echo "app: ${#pids[@]} parts, $failed failed"
exit $((failed > 0))
