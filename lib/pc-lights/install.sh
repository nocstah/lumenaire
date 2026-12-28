# lib/pc-lights/install.sh — pc-lights install (plan §11)
#
# Sourced by bin/pc-lights right after its globals and traps, before the
# PCL_TEST_OVERRIDES hook (portability plan §11). It only defines functions
# and constants; nothing runs at source time. Globals it reads (CFG, CACHE,
# STATE_DIR, THEME_DIR, TMP, ...) and helpers (die, log, progress, put_json,
# nul_jq, ...) live in bin/pc-lights.
#
# Owner: WP8 (distribution)
# Public: install_cmd update_cmd uninstall_cmd
# The whole engine is checked from bin/pc-lights; checked alone, a module
# can't see the globals it shares with the core, hence the disables.
# shellcheck shell=bash disable=SC2034,SC2153,SC2154

# ---- install ------------------------------------------------------------------
# lumenaire install [--dry-run] [--units] [--hook] [--examples] [--agents] [--app]
#                   [--workarounds] [--desktop] [--replace] [--force] [--all]
#
# Puts this copy (the folder bin/ and lib/ sit in: a clone, usually
# ~/.local/share/lumenaire, or a package's /usr/share/lumenaire) to work for the
# current user:
#   always         check the requirements, then link ~/.local/bin/lumenaire and
#                  its old name ~/.local/bin/pc-lights (the units and the hook
#                  call that one) to bin/lumenaire, and pcl-heavy and
#                  pc-lights-feeds when bin/ has them
#   --units        the systemd user units in systemd/, then daemon-reload and
#                  enable the login unit and the timers
#   --hook         the Omarchy theme-set hook (Omarchy only)
#   --examples     copy examples/themes/* into the themes folder, never over a
#                  theme of the same name
#   --agents       the agent skill (agents/skills/lumenaire), so a coding agent on
#                  this PC knows the commands: a link in ~/.agents/skills, and in
#                  the skills folder of each harness that is here (~/.claude,
#                  ~/.codex, ~/.pi/agent, ~/.gemini, ~/.hermes)
#   --app          the app (`lumenaire app`) in the launcher: its entry in
#                  ~/.local/share/applications and its icon
#   --workarounds  the TL fan LCD wake drop-in for lianli-daemon, only when the
#                  hardware profile has TL fan LCDs (run `pc-lights detect` first)
#   --desktop      the desktop wallpaper follows the theme (Omarchy with the Motion
#                  Wallpaper plugin): ~/.local/bin/motion-wallpaper-theme (a link to
#                  the tools/ shim, `lumenaire desktop sync|toggle`), its theme-set
#                  hook, motion-wallpaper-theme.path (+ .service, enabled),
#                  motion-wallpaper-monitors.service (the monitor watcher, enabled),
#                  and the suggested key binding, printed: bindings.lua is never edited
#   --all          --units --hook --examples --agents --app (not --workarounds, not --desktop)
# Nothing that exists is overwritten by default: a file in the way of a link
# needs --replace (it is backed up to ~/.cache/pc-lights/install-backup/ and
# swapped atomically), a unit, hook or drop-in that differs from the shipped one
# is shown as a diff and needs --force. --dry-run prints every step and diff and
# writes nothing. It never installs a patched lianli-daemon (see
# workarounds/lianli/README-fixed-daemon.md), never restarts lianli-daemon and
# never changes the lighting.
#
# lumenaire update             a clone: pull, then install again what was installed.
#                              A unit, hook or entry nobody changed is replaced by the
#                              new one; one that was changed is kept, and shown
# lumenaire uninstall [--dry-run]
#                              everything install put in place, and nothing else: a
#                              file that was changed goes to install-backup/, links
#                              that lead elsewhere stay. Themes and settings stay, the
#                              lighting stays as it is
#
# Until December 2026 Lumenaire was a plugin of the Omarchy bar, with the engine in
# the plugin's folder. Links into that folder are ours and are moved without --replace.
#
# Paths are always under $HOME (like the rest of the engine; XDG_CONFIG_HOME is
# not used), so HOME=<scratch> installs into a scratch tree. systemctl is only
# called when HOME is the user's login home: a scratch HOME never reaches the
# real user manager.
#
# Exit: 0 done (or nothing to do), 1 a required tool is missing or something was
# left alone that needs --replace/--force, 2 bad usage.

INSTALL_USAGE="usage: pc-lights install [--dry-run] [--units] [--hook] [--examples] [--agents] [--app] [--workarounds] [--desktop] [--replace] [--force] [--all]"

# The units systemd/ ships; the feeds pair only goes in when pc-lights-feeds
# exists (bin/ or ~/.local/bin), the rest always.
INSTALL_UNITS=(pc-lights.service pc-lights-schedule.service pc-lights-schedule.timer
  pc-lights-clips.service pc-lights-clips.timer lumenaire-ram-drift.service)
INSTALL_FEEDS_UNITS=(pc-lights-feeds.service pc-lights-feeds.timer)
# --desktop: the watcher that syncs the desktop wallpaper when the wallpaper
# changes within a theme (the hook covers theme switches), and the one that
# syncs it when a monitor comes or goes (a portrait monitor's own clip).
INSTALL_DESKTOP_UNITS=(motion-wallpaper-theme.service motion-wallpaper-theme.path motion-wallpaper-monitors.service)
# Services started with --now like the timers and path units: watchers, which
# change nothing but the desktop wallpaper.
INSTALL_START_NOW=(motion-wallpaper-monitors.service)
# --agents: where each harness reads its skills, under $HOME, as "<the
# harness's own folder>:<its skills folder>" (the folders Omarchy links its own
# skills into, omarchy-agent-skills-link). ~/.agents/skills, which any harness
# may read, always gets the link; these only when the harness's folder exists.
INSTALL_SKILL_DIRS=(.claude:.claude/skills .codex:.codex/skills .pi/agent:.pi/agent/skills
  .gemini:.gemini/config/skills .hermes:.hermes/skills)

# The bar plugin the app took the place of.
INSTALL_OLD_PLUGIN=.config/omarchy/plugins/io.github.nocstah.lumenaire

# Per run: dry run, overwrite switches, and what happened (for the summary).
INST_DRY='' INST_REPLACE='' INST_FORCE='' INST_ROOT='' INST_CHANGES=0 INST_HELD=0 INST_MISSING=0
INST_RELOAD='' INST_DROPIN='' INST_ENABLE=()
# Files as an earlier version shipped them, one path a line (update_cmd): those are replaced without --force.
INST_OURS=${PCL_INST_OURS:-}

inst_say() { printf '  %-9s %s\n' "$1" "$2"; }
inst_head() { printf '\n%s\n' "$1"; }
inst_tilde() { local p=$1; [[ $p == "$HOME"/* ]] && p="~${p#"$HOME"}"; printf '%s' "$p"; }

# inst_do <description> <cmd...>: run it, or in a dry run only say it would.
inst_do() {
  local what=$1; shift
  INST_CHANGES=$((INST_CHANGES + 1))
  if [[ -n $INST_DRY ]]; then inst_say "would" "$what"; return 0; fi
  "$@" || die "install: $what failed"
  inst_say "done" "$what"
}

# The user manager only belongs to the login HOME; anything else is a scratch
# tree (tests, a chroot-like staging dir) and must never enable real units.
inst_real_home() {
  local h
  h=$(getent passwd "$(id -un)" 2>/dev/null | cut -d: -f6)
  [[ -n $h && $(readlink -f "$h") == "$(readlink -f "$HOME")" ]]
}

# inst_systemctl <args...>: systemctl --user, or a note when HOME is scratch.
inst_systemctl() {
  if [[ -n $INST_DRY ]]; then inst_say "would" "systemctl --user $*"; return 0; fi
  if ! inst_real_home; then
    inst_say "skip" "systemctl --user $* (HOME is not your login home)"
    return 0
  fi
  systemctl --user "$@" || { inst_say "FAILED" "systemctl --user $*"; return 1; }
  inst_say "done" "systemctl --user $*"
}

# ---- requirements -------------------------------------------------------------
# inst_need <group> <command> <package hint>: one line per tool. Group
# "required" counts towards the exit status; the rest only inform.
inst_need() {
  local group=$1 cmd=$2 pkg=$3 p
  if p=$(command -v "$cmd" 2>/dev/null); then
    inst_say "ok" "$(printf '%-14s %s' "$cmd" "$p")"
  else
    [[ $group == required ]] && INST_MISSING=$((INST_MISSING + 1))
    inst_say "missing" "$(printf '%-14s %s (%s)' "$cmd" "$group" "$pkg")"
  fi
}

inst_any() {   # inst_any <path...>: "yes" when any of them exists (unmatched globs don't)
  local p
  for p in "$@"; do [[ -e $p ]] && { echo yes; return 0; }; done
  echo no
}

inst_check() {   # inst_check <ok?> <label> <hint when not ok>
  if [[ $1 == yes ]]; then inst_say "ok" "$2"; else inst_say "missing" "$2: $3"; fi
}

inst_requirements() {
  local amd='' f
  inst_head "requirements (engine)"
  inst_need required jq jq
  inst_need required socat socat
  inst_need required python3 python
  inst_need required flock util-linux
  inst_need required systemd-run systemd
  inst_head "requirements (screen editing, theme previews, auto-themes)"
  inst_need media ffmpeg "ffmpeg; screen editing needs ffmpeg and ImageMagick"
  inst_need media ffprobe ffmpeg
  inst_need media magick imagemagick
  inst_need optional nvidia-smi "nvidia-utils; only for an NVIDIA GPU temperature"

  inst_head "backend: lian-li-linux (Lian Li fans, Strimers, pumps, LCDs)"
  if command -v lianli-daemon >/dev/null 2>&1 || [[ -f /usr/lib/systemd/user/lianli-daemon.service ]]; then
    inst_say "ok" "lianli-daemon $(command -v lianli-daemon 2>/dev/null || echo '(unit only)')"
    inst_check "$([[ -S $SOCK ]] && echo yes || echo no)" "daemon socket $(inst_tilde "$SOCK")" \
      "not running; systemctl --user enable --now lianli-daemon"
    inst_check "$(inst_any /usr/lib/udev/rules.d/*lianli* /etc/udev/rules.d/*lianli*)" \
      "udev rules for the Lian Li USB devices" "reinstall lian-li-linux (it ships 60-lianli.rules)"
  else
    inst_say "absent" "lianli-daemon (the lian-li-linux package, e.g. AUR lianli-linux-git); without it pc-lights skips Lian Li gear"
  fi

  inst_head "backend: OpenRGB (GPU, motherboard, RAM, peripherals)"
  if command -v openrgb >/dev/null 2>&1; then
    inst_say "ok" "openrgb $(command -v openrgb)"
    inst_check "$([[ -d /sys/module/i2c_dev ]] && echo yes || echo no)" "i2c-dev module loaded" \
      "sudo modprobe i2c-dev; echo i2c-dev | sudo tee /etc/modules-load.d/i2c-dev.conf"
    inst_check "$(inst_any /usr/lib/udev/rules.d/60-openrgb.rules /etc/udev/rules.d/60-openrgb.rules)" \
      "OpenRGB udev rules (60-openrgb.rules)" "reinstall openrgb, or install its udev rules package"
    grep -q AuthenticAMD /proc/cpuinfo 2>/dev/null && amd=1
    if [[ -n $amd ]]; then
      inst_check "$([[ -d /sys/module/i2c_piix4 ]] && echo yes || echo no)" "i2c-piix4 module (AMD SMBus)" \
        "sudo modprobe i2c-piix4"
      inst_check "$(grep -qw 'acpi_enforce_resources=lax' /proc/cmdline 2>/dev/null && echo yes || echo no)" \
        "acpi_enforce_resources=lax on the kernel command line (RAM lighting on many AMD boards)" \
        "add it to your boot entry if OpenRGB lists no DRAM devices"
    fi
    # Two drivers for the same Lian Li gear fight each other.
    f=$HOME/.config/OpenRGB/OpenRGB.json
    if command -v lianli-daemon >/dev/null 2>&1 && [[ -f $f ]] &&
      [[ $(jq '[.Detectors.detectors // {} | to_entries[] | select((.key | test("Lian Li")) and .value != false)] | length' "$f" 2>/dev/null || echo 0) != 0 ]]; then
      inst_say "warn" "OpenRGB's Lian Li detectors are on: turn them off in OpenRGB (Settings > Supported Devices), lian-li-linux drives that gear"
    fi
  else
    inst_say "absent" "openrgb (package openrgb); without it pc-lights skips the GPU, board and RAM"
  fi
}

# ---- links (~/.local/bin, the agent skill) ------------------------------------
# inst_link <src> <dest> [backup name]: dest -> src as a symlink. An existing
# link to the same file is fine; anything else in the way needs --replace, is
# backed up first, and is swapped with one rename (a unit running the old engine
# keeps its open file; bash reads a script as it goes, so it is never edited in
# place). A folder in the way is moved to the backup: a rename can't replace it.
inst_link() {
  local src=$1 dest=$2 name tmp bak what='a file'
  name=$(basename "$dest")
  if [[ -L $dest && $(readlink -f "$dest") == "$(readlink -f "$src")" ]]; then
    inst_say "ok" "$(inst_tilde "$dest") -> $src"; return 0
  fi
  if [[ -e $dest || -L $dest ]]; then
    if [[ -L $dest ]]; then what="a link to $(readlink "$dest")"; elif [[ -d $dest ]]; then what='a folder'; fi
    if [[ -z $INST_REPLACE ]] && ! inst_from_plugin "$dest"; then
      INST_HELD=$((INST_HELD + 1))
      inst_say "held" "$(inst_tilde "$dest") exists ($what); --replace swaps it for a link to $src"
      return 0
    fi
    if [[ $src == */bin/lumenaire ]] && ! inst_engine_idle; then
      INST_HELD=$((INST_HELD + 1))
      inst_say "held" "$(inst_tilde "$dest"): a pc-lights run is busy or queued; try again when it is idle"
      return 0
    fi
    bak=$CACHE/install-backup/${3:-$name}.pre-install
    if [[ -L $dest ]]; then
      inst_do "save the old link target of $(inst_tilde "$dest") in $(inst_tilde "$bak.link")" \
        inst_write_text "$bak.link" "$(readlink "$dest")"
    elif [[ -d $dest ]]; then
      while [[ -e $bak ]]; do bak+=.old; done
      inst_do "move $(inst_tilde "$dest") to $(inst_tilde "$bak")" inst_move "$dest" "$bak"
    else
      inst_do "back up $(inst_tilde "$dest") to $(inst_tilde "$bak")" inst_backup "$dest" "$bak"
    fi
  fi
  tmp=$(dirname "$dest")/.$name.pcl-install.$$
  inst_do "link $(inst_tilde "$dest") -> $src" inst_swap_link "$src" "$tmp" "$dest"
}

# A link into the bar plugin's folder: Lumenaire's own, from before it was an app.
inst_from_plugin() { [[ -L $1 && $(readlink "$1") == "$HOME/$INSTALL_OLD_PLUGIN"/* ]]; }

inst_swap_link() {   # <src> <tmp> <dest>: ln -s to a temp name, then one rename
  mkdir -p "$(dirname "$3")" && ln -sfn "$1" "$2" && mv -Tf "$2" "$3"
}
inst_backup() { mkdir -p "$(dirname "$2")" && cp -p "$1" "$2"; }
inst_move() { mkdir -p "$(dirname "$2")" && mv -T "$1" "$2"; }
inst_write_text() { mkdir -p "$(dirname "$1")" && printf '%s\n' "$2" >"$1"; }

# Replacing the engine is only safe when nothing is running or queued (plan
# §12.9): busy.json with a live pid, or a pending request.
inst_engine_idle() {
  local pid
  pid=$(jq -r '.pid // empty' "$CACHE/busy.json" 2>/dev/null || true)
  if [[ -n $pid ]] && kill -0 "$pid" 2>/dev/null; then return 1; fi
  compgen -G "$PENDING/*.json" >/dev/null && return 1
  return 0
}

# ---- files (units, hook, drop-in) ---------------------------------------------
# inst_file <src> <dest> [mode]: copy when missing; identical is fine; a
# different file is shown as a diff and only replaced with --force (after a
# backup). Always a copy to a temp name in the same folder, then a rename.
inst_file() {
  local src=$1 dest=$2 mode=${3:-644} name bak
  name=$(basename "$dest")
  if [[ -f $dest ]] && cmp -s "$src" "$dest"; then
    inst_say "ok" "$(inst_tilde "$dest")"; return 1
  fi
  if [[ -e $dest ]]; then
    inst_say "differs" "$(inst_tilde "$dest") (- installed, + shipped):"
    diff -u --label installed --label shipped "$dest" "$src" | sed 's/^/            /' || true
    if [[ -z $INST_FORCE && $'\n'"$INST_OURS"$'\n' != *$'\n'"$dest"$'\n'* ]]; then
      INST_HELD=$((INST_HELD + 1))
      inst_say "held" "$(inst_tilde "$dest") kept; --force replaces it"
      return 1
    fi
    bak=$CACHE/install-backup/$name.pre-install
    inst_do "back up $(inst_tilde "$dest") to $(inst_tilde "$bak")" inst_backup "$dest" "$bak"
  fi
  inst_do "install $(inst_tilde "$dest")" inst_put_file "$src" "$dest" "$mode"
  return 0
}

inst_put_file() {   # <src> <dest> <mode>
  local tmp
  tmp=$(dirname "$2")/.$(basename "$2").pcl-install.$$
  mkdir -p "$(dirname "$2")" && cp "$1" "$tmp" && chmod "$3" "$tmp" && mv -f "$tmp" "$2"
}

# ---- parts --------------------------------------------------------------------
inst_bin() {
  local b feeds
  inst_head "engine"
  if [[ -d $INST_ROOT/.git ]]; then
    inst_say "note" "$INST_ROOT is a git checkout: its edits go live as soon as they are saved"
  fi
  # Both names point at the real script (bin/pc-lights is only a wrapper for
  # callers inside the checkout).
  inst_link "$INST_ROOT/bin/lumenaire" "$HOME/.local/bin/lumenaire"
  inst_link "$INST_ROOT/bin/lumenaire" "$HOME/.local/bin/pc-lights"
  for b in pcl-heavy pc-lights-feeds; do
    if [[ -x $INST_ROOT/bin/$b ]]; then inst_link "$INST_ROOT/bin/$b" "$HOME/.local/bin/$b"; fi
  done
  if ! command -v pcl-heavy >/dev/null 2>&1 && [[ ! -x $HOME/.local/bin/pcl-heavy && ! -x $INST_ROOT/bin/pcl-heavy ]]; then
    inst_say "missing" "pcl-heavy (previews and auto-themes run their media jobs through it; without it they run in a capped systemd scope)"
  fi
  case ":$PATH:" in
    *":$HOME/.local/bin:"*) ;;
    *) inst_say "note" "$HOME/.local/bin is not on PATH; the units and hooks use the full path, add it for your shell" ;;
  esac
}

inst_units() {
  local u dir=$HOME/.config/systemd/user units=("${INSTALL_UNITS[@]}") changed=''
  inst_head "systemd user units"
  if [[ -x $INST_ROOT/bin/pc-lights-feeds || -x $HOME/.local/bin/pc-lights-feeds ]]; then
    units+=("${INSTALL_FEEDS_UNITS[@]}")
  else
    inst_say "skip" "pc-lights-feeds.{service,timer} (no pc-lights-feeds; only LCD templates with live feeds use it)"
  fi
  for u in "${units[@]}"; do
    [[ -f $INST_ROOT/systemd/$u ]] || die "install: missing $INST_ROOT/systemd/$u"
    if inst_file "$INST_ROOT/systemd/$u" "$dir/$u"; then changed=1; fi
  done
  [[ -n $changed ]] && INST_RELOAD=1
  INST_ENABLE=(pc-lights.service)
  for u in "${units[@]}"; do
    if [[ $u == *.timer ]]; then INST_ENABLE+=("$u"); fi
  done
}

# One daemon-reload for everything installed above, then enable what isn't
# yet. The login unit is enabled, never started: starting it applies the saved
# lighting. The timers, path units and the desktop's monitor watcher start now. lianli-daemon is never restarted.
inst_activate() {
  local u todo=() timers=()
  [[ -n $INST_RELOAD || ${#INST_ENABLE[@]} -gt 0 ]] || return 0
  inst_head "activate"
  if [[ -n $INST_RELOAD ]]; then inst_systemctl daemon-reload || true; fi
  for u in "${INST_ENABLE[@]}"; do
    if inst_real_home && [[ $(systemctl --user is-enabled "$u" 2>/dev/null) == enabled ]]; then
      inst_say "ok" "$u enabled"
    elif [[ $u == *.timer || $u == *.path || " ${INSTALL_START_NOW[*]} " == *" $u "* ]]; then timers+=("$u")
    else todo+=("$u"); fi
  done
  if (( ${#todo[@]} )); then inst_systemctl enable "${todo[@]}" || true; fi
  if (( ${#timers[@]} )); then inst_systemctl enable --now "${timers[@]}" || true; fi
  if [[ -n $INST_DROPIN ]]; then
    inst_say "note" "lianli-daemon drop-ins take effect the next time it starts (not restarted now)"
  fi
}

inst_hook() {
  local dir=$HOME/.config/omarchy/hooks/theme-set.d
  inst_head "Omarchy theme-set hook"
  if [[ ! -d $HOME/.config/omarchy ]]; then
    inst_say "skip" "no ~/.config/omarchy (not an Omarchy desktop)"; return 0
  fi
  inst_file "$INST_ROOT/hooks/omarchy/theme-set.d/pc-lights" "$dir/pc-lights" 755 || true
  if [[ ! -f $STATE_DIR/omarchy-map.json ]]; then
    inst_say "note" "every Omarchy theme gets the case look it brings, or one made from its colours; to pair one with a theme of yours: lumenaire omarchy map <omarchy-theme> <case-theme>"
  fi
}

inst_examples() {
  local d n
  inst_head "example themes"
  for d in "$INST_ROOT"/examples/themes/*/; do
    [[ -f $d/theme.json ]] || continue
    n=$(basename "$d")
    if [[ -e $THEME_DIR/$n ]]; then
      inst_say "ok" "$n (a theme of that name exists; kept)"
      continue
    fi
    inst_do "copy example theme $n to $(inst_tilde "$THEME_DIR/$n")" inst_copy_dir "$d" "$THEME_DIR/$n"
  done
}

# The agent skill: every harness reads the same file, from this checkout, so an
# update of Lumenaire updates what the agents know. A skill of the user's own
# by that name stays without --replace, like anything else in the way.
inst_agents() {
  local src=$INST_ROOT/agents/skills/lumenaire d own dest
  inst_head "agent skill"
  [[ -f $src/SKILL.md ]] || die "install: missing $src/SKILL.md"
  inst_link "$src" "$HOME/.agents/skills/lumenaire" agents-skill-lumenaire
  for d in "${INSTALL_SKILL_DIRS[@]}"; do
    own=$HOME/${d%%:*} dest=$HOME/${d#*:}/lumenaire
    if [[ -d $own ]]; then
      d=${d%%:*} d=${d#.}
      inst_link "$src" "$dest" "${d//\//-}-skill-lumenaire"
    else
      inst_say "skip" "$(inst_tilde "$dest") (no $(inst_tilde "$own"))"
    fi
  done
}

# The app in the launcher. The entry starts ~/.local/bin/lumenaire, so it stays
# right when the checkout moves and install links it again.
inst_app() {
  local data=$HOME/.local/share
  inst_head "app"
  [[ -f $INST_ROOT/app/dist/index.html ]] || die "install: the app is not built (make app)"
  if [[ $INST_ROOT == /usr/share/* && -f /usr/share/applications/lumenaire.desktop ]]; then
    inst_say "ok" "the package put it in the launcher"; return 0
  fi
  inst_file "$INST_ROOT/app/lumenaire.desktop" "$data/applications/lumenaire.desktop" || true
  inst_file "$INST_ROOT/app/dist/icon.svg" "$data/icons/hicolor/scalable/apps/lumenaire.svg" || true
}

inst_copy_dir() {   # <src dir> <dest dir>: copy to a hidden temp name, then rename
  local tmp
  tmp=$(dirname "$2")/.$(basename "$2").pcl-install.$$
  mkdir -p "$(dirname "$2")" && rm -rf "$tmp" && cp -r "$1" "$tmp" && mv -T "$tmp" "$2"
}

# The desktop wallpaper (desktop.sh): the shim the hook, the watcher and the
# key call, the theme-set hook, the path unit. Omarchy only; the Motion
# Wallpaper plugin can come later (until then every sync is a no-op).
inst_desktop() {
  local u dir=$HOME/.config/systemd/user changed=''
  inst_head "desktop wallpaper (the Motion Wallpaper follows the theme)"
  if [[ ! -d $HOME/.config/omarchy ]]; then
    inst_say "skip" "no ~/.config/omarchy (not an Omarchy desktop)"; return 0
  fi
  if [[ ! -d $HOME/.config/omarchy/plugins/nosignal.motion-wallpaper ]]; then
    inst_say "note" "the Motion Wallpaper plugin (nosignal.motion-wallpaper) is not installed: nothing plays until it is"
  fi
  inst_link "$INST_ROOT/lib/pc-lights/tools/motion-wallpaper-theme" "$HOME/.local/bin/motion-wallpaper-theme"
  inst_file "$INST_ROOT/hooks/omarchy/theme-set.d/motion-wallpaper-theme" \
    "$HOME/.config/omarchy/hooks/theme-set.d/motion-wallpaper-theme" 755 || true
  for u in "${INSTALL_DESKTOP_UNITS[@]}"; do
    [[ -f $INST_ROOT/systemd/$u ]] || die "install: missing $INST_ROOT/systemd/$u"
    if inst_file "$INST_ROOT/systemd/$u" "$dir/$u"; then changed=1; fi
  done
  [[ -n $changed ]] && INST_RELOAD=1
  INST_ENABLE+=(motion-wallpaper-theme.path motion-wallpaper-monitors.service)
  inst_say "binding" "not added for you; for a key that flips the wallpaper between moving and still, put in ~/.config/hypr/bindings.lua:"
  # shellcheck disable=SC2016 # Lua, printed as it is
  printf '            %s\n' 'o.bind("SUPER + SHIFT + ALT + SPACE", "Toggle animated wallpaper",' \
    '              os.getenv("HOME") .. "/.local/bin/motion-wallpaper-theme toggle")'
}

inst_wake_conf() { sed "s|@WAKE_BIN@|%h/.local/bin/lianli-wake-fan-lcds|" "$INST_ROOT/workarounds/lianli/wake-fan-lcds.conf.in"; }

# The TL fan LCD wake (see workarounds/lianli/wake-fan-lcds): only for a
# profile with TL fan LCDs, and only the ExecStartPre drop-in plus the script.
# It takes effect at the next lianli-daemon start; nothing is restarted here.
inst_workarounds() {
  local prof=$STATE_DIR/profile.json n dropin=$HOME/.config/systemd/user/lianli-daemon.service.d
  local wake=$HOME/.local/bin/lianli-wake-fan-lcds conf=$TMP/wake-fan-lcds.conf
  inst_head "workarounds"
  if [[ ! -f $prof ]]; then
    inst_say "skip" "no hardware profile yet; run \`pc-lights detect\` first"; return 0
  fi
  n=$(jq '[.devices // {} | .[] | select(.family == "TlFlexLcd" or .family == "TlLcd")] | length' "$prof" 2>/dev/null || echo 0)
  if [[ $n == 0 ]]; then
    inst_say "skip" "lianli.wake_fan_lcds: the profile has no TL fan LCDs, nothing to wake"
  else
    inst_say "note" "lianli.wake_fan_lcds: $n TL fan LCD(s); after a shutdown their receivers keep them off USB"
    command -v uv >/dev/null 2>&1 || inst_say "missing" "uv (the wake script runs with uv run --script; package uv)"
    inst_link "$INST_ROOT/workarounds/lianli/wake-fan-lcds" "$wake"
    inst_wake_conf >"$conf"
    if inst_file "$conf" "$dropin/wake-fan-lcds.conf"; then INST_RELOAD=1 INST_DROPIN=1; fi
  fi
  if [[ $(jq -r '.workarounds["lianli.fixed_binary"].present // false' "$prof" 2>/dev/null) == true ]]; then
    inst_say "note" "a patched lianli-daemon drop-in is in use; lian-li-linux 1.1.3 has both fixes, so remove it (workarounds/lianli/README-fixed-daemon.md)"
  fi
}

install_cmd() {
  local a want_units='' want_hook='' want_examples='' want_agents='' want_app='' want_workarounds='' want_desktop=''
  for a in "$@"; do
    case $a in
      --dry-run) INST_DRY=1 ;;
      --units) want_units=1 ;;
      --hook) want_hook=1 ;;
      --examples) want_examples=1 ;;
      --agents) want_agents=1 ;;
      --app) want_app=1 ;;
      --workarounds) want_workarounds=1 ;;
      --desktop) want_desktop=1 ;;
      --all) want_units=1 want_hook=1 want_examples=1 want_agents=1 want_app=1 ;;
      --replace) INST_REPLACE=1 ;;
      --force) INST_FORCE=1 ;;
      -h | --help) echo "$INSTALL_USAGE"; return 0 ;;
      *) echo "pc-lights: $INSTALL_USAGE" >&2; exit 2 ;;
    esac
  done
  INST_ROOT=$(readlink -f "$PCL_LIB/../..")
  [[ -x $INST_ROOT/bin/lumenaire ]] || die "install: no bin/lumenaire under $INST_ROOT"

  echo "lumenaire install from $INST_ROOT${INST_DRY:+ (dry run: nothing is written)}"
  inst_requirements
  if (( INST_MISSING )) && [[ -z $INST_DRY ]]; then
    die "install: $INST_MISSING required tool(s) missing (see above); install them and run it again"
  fi
  inst_bin
  if [[ -n $want_units ]]; then inst_units; fi
  if [[ -n $want_hook ]]; then inst_hook; fi
  if [[ -n $want_examples ]]; then inst_examples; fi
  if [[ -n $want_agents ]]; then inst_agents; fi
  if [[ -n $want_app ]]; then inst_app; fi
  if [[ -n $want_workarounds ]]; then inst_workarounds; fi
  if [[ -n $want_desktop ]]; then inst_desktop; fi
  inst_activate

  inst_head "summary"
  if [[ -n $INST_DRY ]]; then inst_say "dry run" "$INST_CHANGES change(s) would be made"
  else inst_say "done" "$INST_CHANGES change(s)"; fi
  if [[ -e $HOME/$INSTALL_OLD_PLUGIN && $INST_ROOT != "$(readlink -f "$HOME/$INSTALL_OLD_PLUGIN")" ]]; then
    inst_say "next" "the app has taken the bar plugin's place; take it out with: omarchy plugin remove ${INSTALL_OLD_PLUGIN##*/}"
  fi
  (( INST_HELD )) && inst_say "held" "$INST_HELD item(s) left as they are (see above: --replace for links, --force for files)"
  (( INST_MISSING )) && inst_say "missing" "$INST_MISSING required tool(s)"
  if [[ ! -f $STATE_DIR/profile.json ]]; then
    inst_say "next" "lumenaire detect    (finds your devices and writes ~/.config/pc-lights/profile.json)"
  fi
  if [[ -z $want_examples ]] && ! compgen -G "$THEME_DIR/*/theme.json" >/dev/null; then
    inst_say "next" "lumenaire install --examples, or make a theme (docs/THEMES.md)"
  fi
  (( INST_HELD || INST_MISSING )) && exit 1
  exit 0
}

# ---- update, uninstall ---------------------------------------------------------
# inst_shipped: "<file in this copy>\t<where install puts it>" for every file (not
# link) of ours, so that update and uninstall know them all.
inst_shipped() {
  local u unitdir=$HOME/.config/systemd/user hooks=$HOME/.config/omarchy/hooks/theme-set.d share=$HOME/.local/share
  for u in "${INSTALL_UNITS[@]}" "${INSTALL_FEEDS_UNITS[@]}" "${INSTALL_DESKTOP_UNITS[@]}"; do
    printf '%s\t%s\n' "$INST_ROOT/systemd/$u" "$unitdir/$u"
  done
  for u in pc-lights motion-wallpaper-theme; do printf '%s\t%s\n' "$INST_ROOT/hooks/omarchy/theme-set.d/$u" "$hooks/$u"; done
  printf '%s\t%s\n' "$INST_ROOT/app/lumenaire.desktop" "$share/applications/lumenaire.desktop" \
    "$INST_ROOT/app/dist/icon.svg" "$share/icons/hicolor/scalable/apps/lumenaire.svg"
  # The workaround's drop-in, only beside its link: without that the script it starts is somebody else's.
  if [[ -L $HOME/.local/bin/lianli-wake-fan-lcds ]]; then
    inst_wake_conf >"$TMP/wake.conf"
    printf '%s\t%s\n' "$TMP/wake.conf" "$HOME/.config/systemd/user/lianli-daemon.service.d/wake-fan-lcds.conf"
  fi
}

# inst_links: every link install may have made.
inst_links() {
  local d
  for d in lumenaire pc-lights pcl-heavy pc-lights-feeds motion-wallpaper-theme lianli-wake-fan-lcds; do echo "$HOME/.local/bin/$d"; done
  echo "$HOME/.agents/skills/lumenaire"
  for d in "${INSTALL_SKILL_DIRS[@]}"; do echo "$HOME/${d#*:}/lumenaire"; done
}

# inst_parts: the options that put in place what is there now.
inst_parts() {
  [[ -e $HOME/.config/systemd/user/pc-lights.service ]] && echo --units
  [[ -e $HOME/.config/omarchy/hooks/theme-set.d/pc-lights ]] && echo --hook
  [[ -L $HOME/.agents/skills/lumenaire ]] && echo --agents
  [[ -e $HOME/.local/share/applications/lumenaire.desktop ]] && echo --app
  [[ -L $HOME/.local/bin/motion-wallpaper-theme ]] && echo --desktop
  [[ -L $HOME/.local/bin/lianli-wake-fan-lcds ]] && echo --workarounds
  return 0
}

update_cmd() {
  local src dest unchanged='' before parts
  (( $# == 0 )) || { echo "pc-lights: usage: pc-lights update" >&2; exit 2; }
  INST_ROOT=$(readlink -f "$PCL_LIB/../..")
  if [[ ! -e $INST_ROOT/.git ]]; then
    die "update: $INST_ROOT is not a git clone; it is updated the way it was installed (a package: omarchy update)"
  fi
  command -v git >/dev/null 2>&1 || die "update: git is missing"
  [[ -z $(git -C "$INST_ROOT" status --porcelain 2>/dev/null) ]] ||
    die "update: there are changes of your own in $INST_ROOT (git status shows them); commit or undo them first"
  inst_engine_idle || die "update: a pc-lights run is busy or queued; try again when it is idle"
  while IFS=$'\t' read -r src dest; do
    if [[ -f $dest ]] && cmp -s "$src" "$dest"; then unchanged+=$dest$'\n'; fi
  done < <(inst_shipped)
  mapfile -t parts < <(inst_parts)
  before=$(git -C "$INST_ROOT" rev-parse HEAD)
  git -C "$INST_ROOT" pull --ff-only --quiet || die "update: git pull failed (see above); nothing has changed"
  if [[ $(git -C "$INST_ROOT" rev-parse HEAD) == "$before" ]]; then echo "lumenaire is up to date"; return 0; fi
  git -C "$INST_ROOT" log --oneline --no-decorate "$before..HEAD" | sed 's/^/  /'
  # The new version installs itself: this one's functions are of the old one.
  rm -rf "$TMP"; trap - EXIT
  PCL_INST_OURS=$unchanged exec "$INST_ROOT/bin/lumenaire" install "${parts[@]}"
}

inst_gone() { rm -f "$1"; }   # <path>: a link, or a file that is the shipped one

uninstall_cmd() {
  local a src dest bak u on=() real
  for a in "$@"; do
    case $a in
      --dry-run) INST_DRY=1 ;;
      *) echo "pc-lights: usage: pc-lights uninstall [--dry-run]" >&2; exit 2 ;;
    esac
  done
  INST_ROOT=$(readlink -f "$PCL_LIB/../..")
  inst_engine_idle || die "uninstall: a pc-lights run is busy or queued; try again when it is idle"
  echo "lumenaire uninstall, of $INST_ROOT${INST_DRY:+ (dry run: nothing is changed)}"

  inst_head "stop"
  if [[ -z $INST_DRY ]]; then python3 "$INST_ROOT/app/open.py" --stop || true; fi
  for u in "${INSTALL_UNITS[@]}" "${INSTALL_FEEDS_UNITS[@]}" "${INSTALL_DESKTOP_UNITS[@]}"; do
    if [[ -e $HOME/.config/systemd/user/$u ]]; then on+=("$u"); fi
  done
  if (( ${#on[@]} )); then inst_systemctl disable --now "${on[@]}" || true; else inst_say "ok" "no units of ours"; fi

  inst_head "files"
  while IFS=$'\t' read -r src dest; do
    [[ -e $dest || -L $dest ]] || continue
    if [[ -f $dest ]] && cmp -s "$src" "$dest"; then
      inst_do "remove $(inst_tilde "$dest")" inst_gone "$dest"
    else
      bak=$CACHE/install-backup/$(basename "$dest").uninstalled
      while [[ -e $bak ]]; do bak+=.old; done
      inst_do "move $(inst_tilde "$dest"), which was changed, to $(inst_tilde "$bak")" inst_move "$dest" "$bak"
    fi
  done < <(inst_shipped)
  while IFS= read -r dest; do
    [[ -L $dest ]] || continue
    real=$(readlink -f "$dest" || true)
    if [[ $real == "$INST_ROOT"/* ]]; then inst_do "remove the link $(inst_tilde "$dest")" inst_gone "$dest"
    else inst_say "kept" "$(inst_tilde "$dest") (it leads to $(readlink "$dest"))"; fi
  done < <(inst_links)
  if (( INST_CHANGES )); then inst_systemctl daemon-reload || true; fi

  inst_head "summary"
  if [[ -n $INST_DRY ]]; then inst_say "dry run" "$INST_CHANGES change(s) would be made"
  else inst_say "done" "$INST_CHANGES change(s); the lighting stays as it is"; fi
  inst_say "kept" "your themes and settings: ~/.config/pc-lights (and ~/.cache/pc-lights)"
  if [[ $INST_ROOT == /usr/* ]]; then inst_say "next" "remove the package to remove the app itself"
  else inst_say "next" "the app itself is the folder $(inst_tilde "$INST_ROOT"); delete it when you want it gone"; fi
}
