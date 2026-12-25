# stubs.sh — PCL_TEST_OVERRIDES for the moving-light tests (loops.sh here and
# tests/preview/moving.sh). The whole engine runs, against a made-up case:
# the daemon is tests/preview/fake-socat, and $HOME/bin (tests/lianli/bin) goes
# first in PATH. The clock stands still at $HOME/now, so a test moves it.
# shellcheck shell=bash disable=SC2034
[[ -f $HOME/now && -x $HOME/bin/socat ]] || { echo "stubs.sh: not a fixture home: $HOME" >&2; exit 97; }
SOCK=$HOME/fake-lianli.sock
PATH=$HOME/bin:$PATH
unset EPOCHSECONDS; EPOCHSECONDS=$(<"$HOME/now")
# Nobody waits here. A test can have something happen in a wait ($HOME/on-sleep).
sleep() { if [[ -x $HOME/on-sleep ]]; then "$HOME/on-sleep" >/dev/null 2>&1 || true; fi; }
logger() { :; }
pkill() { echo "blocked: pkill $*" >>"$HOME/blocked.log"; }
log() { echo "$*" >>"$HOME/log"; }
usb_serial_map() { echo '{}' >"$TMP/usbmap.json"; echo "$TMP/usbmap.json"; }
usb_screens() { echo 0; }
# OpenRGB has suites of its own.
backend_skipped() { [[ $1 != lianli ]]; }
apply_openrgb() { echo apply_openrgb >>"$HOME/log"; }
be_openrgb_preview() { :; }
if [[ -n ${PV_CALL:-} ]]; then eval "$PV_CALL"; exit $?; fi
