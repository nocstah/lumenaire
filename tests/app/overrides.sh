# Sourced by the engine (PCL_TEST_OVERRIDES): no hardware, no daemon, no units.
# shellcheck shell=bash
logger() { :; }
systemctl() { echo "blocked: systemctl $*" >>"$HOME/stub.log"; return 1; }
systemd-run() { echo "blocked: systemd-run $*" >>"$HOME/stub.log"; return 1; }
openrgb() { echo "blocked: openrgb" >&2; return 1; }
daemon_call() { return 1; }
# shellcheck disable=SC2034  # the engine reads it
daemon_guarded() { LIVE_ERR=blocked-in-test; return 1; }
lianli_lights() { echo "lianli_lights $*" >>"$HOME/stub.log"; }
apply_openrgb() { echo "apply_openrgb" >>"$HOME/stub.log"; }
