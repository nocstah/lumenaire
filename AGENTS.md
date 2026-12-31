# Working on Lumenaire

For agents changing this code. To *use* Lumenaire (design a case look, pair an
Omarchy theme, switch the lights), follow
[agents/skills/lumenaire/SKILL.md](agents/skills/lumenaire/SKILL.md) instead.

This repo is an app for Omarchy and the engine under it. The engine
drives real lights, and may be running from this very checkout: when
`readlink -f ~/.local/bin/lumenaire` points here, a saved edit is live.

## Layout

| Path | What |
| --- | --- |
| `bin/lumenaire` | the engine: globals, lock, bookkeeping, schedule, Omarchy pairing, the dispatcher (`bin/pc-lights` is a wrapper) |
| `lib/pc-lights/*.sh`, `*.jq` | its modules, sourced by the core; the list is in docs/ENGINE.md, "Layout of the code" |
| `lib/pc-lights/theme.jq`, `theme-check.jq` | what a theme compiles to; and, apart so that `themes --json` stays quick, what checks and explains one. jq reads the second as text after `include "theme";` |
| `lib/pc-lights/editor.jq`, `vary.jq` | the theme editor's maths, and a theme in a few related colours (`theme vary`); read as text too |
| `lib/pc-lights/effects.py`, `js/Effects.js` | the maths of the moving light, twice: for the devices and for the app's drawing. A test holds them equal, so change both |
| `lib/pc-lights/tools/auto-theme` | builds a case theme from an Omarchy theme, and checks a look that comes with one |
| `lib/pc-lights/place.sh` | where this PC is, for the times that follow the sun; never asked over the network, never in `status --json` as coordinates |
| `lib/pc-lights/notify.sh` | what is told on the desktop when something goes wrong with the app closed |
| `js/` | the app's words and colour maths. `.pragma library` and `.import` are from the time of the bar plugin; `app/web/vite.config.ts` reads them as modules, and the tests as they are |
| `app/` | the app in its own window: `serve.py` (the server), `ask.py` (the agent in it), `open.py` (`lumenaire app`), `web/` (React; `make app` builds it into `dist/`, which is committed) |
| `site/` | the website, lumenaire.boraan.ai (`make site`; site/README.md). It draws the case with the app's own `app/web/src/stage`, so a change there shows on both. No part of an install or a package |
| `hooks/`, `systemd/`, `workarounds/`, `examples/`, `agents/` | what `lumenaire install` puts in place |
| `packaging/`, `make install` | an Arch package of it |
| `docs/`, `app/DESIGN.md`, `PRODUCT.md` | the engine's behaviour, the app's design rules, what the product does |
| `tests/` | below; `tests/fixtures/` holds frozen, made-up engine views |

Read docs/ENGINE.md before touching the engine, docs/THEMES.md for themes,
and docs/APP.md and app/DESIGN.md before touching the app.

## Hard rules

- **No hardware in tests, and none by hand.** Never run `openrgb`, talk to the
  lianli-daemon socket, or restart a service to try a change. Every engine
  command honours `HOME`, so use a scratch one, with the stubs below.
- **Never test on the person's own state**: `~/.config/pc-lights`,
  `~/.cache/pc-lights`, `~/.config/lianli`, `~/.config/omarchy`.
- **No symlinks in this repo**: it is copied, packed and linked into, and older
  installs live in a folder where Omarchy refuses one.
- **No message reaches a real desktop from a test**: `lib/pc-lights/notify.sh` stays
  quiet with another `HOME` than the user's; `PCL_NOTIFY` takes the messages instead.
- **Nothing personal in a committed file**: no real serial numbers, MAC
  addresses, host names or `/home/<user>` paths. Fixtures use made-up ones
  (`02:00:00:…`, `example-desktop`, `/home/you`).
- **Goldens are byte-exact.** `render` output may only change on purpose, and
  then you say so; never recapture to make a failure go away.
- **Both names keep working**: `lumenaire` and `pc-lights`. The state folders,
  units, journal tag and `PCL_*` variables keep the old one, and so do the
  engine's own messages (docs/ENGINE.md, "Names").
- **The JSON contract only grows.** Add keys and raise `v_minor`; never rename
  or drop one. `status --json` has a budget of about 20 ms.
- **The app never works out engine logic**: it reads
  `status --json`, and each change it makes is an engine command.
- **An agent in the app never changes the case.** Its tools write drafts and make
  offers; the person's click does the rest. Test the app with the stand-in agent
  (`tests/app/bin`) and never against your own home: its buttons are real.
- **Docs and `CHANGELOG.md` move with every change** a person can notice, the
  agent skill too when a command it names changes.

## Style

Bash with `set -euo pipefail`, jq 1.7 or newer, clean under `shellcheck -x`.
State files are written to a temp name and renamed. A change to the case takes
the engine's lock; a read never waits for it. Comments explain why, not what.
Plain words and short sentences in messages, docs and the app.

## Tests

Each prints one line per check and exits non-zero on a failure. Run the ones
your change touches, and `engine-contract.sh` after any change to the engine.
Up to four at once is fine; they use scratch homes.

| Suite | Covers | Takes |
| --- | --- | --- |
| `tests/engine-contract.sh <engine>` | the CLI and JSON contract, bookkeeping, `--detach` | 60 s |
| `tests/golden/run.sh --engine <engine>` | `render`, byte for byte | 5 s |
| `tests/theme/run.sh` | compile, calibration, coverage, moving light in a theme; every example in docs/THEMES.md | 2 s |
| `tests/effects/run.sh` | the maths of the effects, the loops and that none flashes, `js/Effects.js` against `effects.py` | 6 s |
| `tests/lianli/run.sh` | daemon helpers, screen templates, sending the loops and bringing them back, a screen whose video stopped | 40 s |
| `tests/e2e/run.sh` | detect, render, JSON and `install` on three made-up PCs; the agent skill; from the old plugin, `update`, `uninstall` | 5 s |
| `tests/schedule/run.sh` | the times of the day: boundaries, overlaps, waking the lights, the clocks changing, an older file, sunrise and sunset | 9 s |
| `tests/detect/run.sh`, `tests/migrate/run.sh` | the hardware profile; v2 to v3 themes | 5 s each |
| `tests/omarchy/run.sh` | the Omarchy pairing, `lumenaire omarchy`, looks that come with a theme, `undo` | 90 s |
| `tests/desktop/run.sh` | the desktop wallpaper | 10 s |
| `tests/editor/run.sh`, `tests/ramdrift/run.sh`, `tests/preview/run.sh` | theme editing; RAM drift and effects on the RAM; the live preview, moving light too | 50, 40 and 90 s |
| `tests/media/run.sh` | screen media: finding, cropping, encoding | minutes |
| `tests/notices/run.sh` | what is told on the desktop and when, `lumenaire notices`, `toggle` | 3 s |
| `node tests/ui/<name>.mjs` | the words and the colour maths in `js/` | seconds |
| `tests/app/run.sh` | the app: types, its state against a fake engine, that `app/dist` is what the source builds, its server and the agent's tools with a stand-in agent | 20 s |

`<engine>` is the full path of `bin/lumenaire` in this checkout: without it the
first two test the *installed* engine. `golden`, `engine-contract`, `detect` and
`migrate` read captures in `~/.cache/pc-lights/golden/` (tests/golden/README.md)
and stop with a message on a PC that has none. `PCL_TEST_OVERRIDES=<file>` is
sourced before a command runs, so a test can replace any engine function;
`tests/e2e/overrides.sh` stands in for a whole machine.
