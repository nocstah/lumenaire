# Lumenaire

**Your PC case lighting, in an app for Omarchy.**
Lumenaire themes every light in your case (fans, Strimer cables, the pump ring, GPU, motherboard and RAM)
and the Lian Li LCD screens, from one theme file, and keeps them in step with
your Omarchy theme and the hours: one look for the night, one to wake up to, one for when you play.

![The app: a case in a dark room, lit by the Sakura Moonrise theme, with the list of themes beside it](media/app-themes.webp)

It comes in two parts:

- **The app** (`lumenaire app`, or Lumenaire in the launcher): your own case in a dark
  room, with every light and screen as it will be, and beside it your themes, their
  editor and an agent to ask. It wears the colours of your Omarchy theme.
- **`lumenaire`**, the engine: a command-line tool that turns a theme into
  lighting through [lian-li-linux](https://github.com/sgtaziz/lian-li-linux)
  and [OpenRGB](https://openrgb.org), plays media on the LCD screens, and runs
  the schedule, the clip rotation and the Omarchy pairing. It works on its own, and
  the app never changes anything itself: every change goes through it.

Until December 2026 there was also a plugin for the Omarchy bar. The app replaces
it: [Coming from the bar plugin](#coming-from-the-bar-plugin).

**Naming.** The engine's first name, `pc-lights`, stays as a working alias of
`lumenaire`, and everything already on disk keeps it: the systemd units
(`pc-lights*.service`/`.timer`), the Omarchy hook (`theme-set.d/pc-lights`), the
journal tag (`journalctl --user -t pc-lights`), the state folders
`~/.config/pc-lights/` and `~/.cache/pc-lights/`, and the `PCL_*` environment
variables.

- [Supported hardware](#supported-hardware)
- [Requirements](#requirements)
- [Install](#install)
- [First run](#first-run)
- [Themes](#themes)
- [Omarchy themes and your agent](#omarchy-themes-and-your-agent)
- [The app](#the-app)
- [Keys and scripts](#keys-and-scripts)
- [Workarounds](#workarounds)
- [Documentation](#documentation)
- [Development and checks](#development-and-checks)

## Supported hardware

Anything one of the two backends can drive. You don't need both: a PC with
only OpenRGB devices, or only Lian Li gear, works, and the missing half is
skipped.

| Backend | Devices | Notes |
| --- | --- | --- |
| lian-li-linux | Lian Li wireless fans (UNI FAN TL, SL, SL-INF), Strimer Plus Wireless, HydroShift and Galahad AIO pump rings, TL fan LCDs, pump LCDs (HydroShift II OLED Curve, round HydroShift/Galahad), the Universal Screen 8.8" and its ring | tested most on TL V3 LCD fans, Strimers, a HydroShift II OLED Curve and a Universal Screen 8.8" |
| OpenRGB | GPUs, motherboards and their addressable RGB headers, RAM, and (only if you opt in) keyboards, mice, mousepads, headsets | whatever your OpenRGB version supports; RAM on AMD boards usually needs the SMBus set up (see below) |

The pump and coolant readings need a Lian Li AIO that reports them;
CPU and GPU temperatures come from hwmon or `nvidia-smi` on any PC.

## Requirements

- **Omarchy 4** for the theme pairing and the colours of the window. The app and the
  engine run on any systemd Linux desktop.
- `jq`, `socat`, `python3`, `flock` and `systemd-run` (util-linux and
  systemd; already there on most systems).
- `ffmpeg` and ImageMagick (`magick`) for theme previews, generated themes
  and putting your own pictures and videos on the screens, and optionally
  `nvidia-smi` for an NVIDIA GPU temperature.
- A browser of the Chromium family for the app (Omarchy comes with one). To ask
  an agent in it, Claude Code or Codex, signed in.
- For Lian Li gear: the **lian-li-linux** user daemon (`lianli-daemon.service`)
  1.1.3 or newer, on Arch the AUR package `lianli-linux` (releases) or
  `lianli-linux-git`, running and with its udev rules installed.
- For everything else: **OpenRGB** with its udev rules
  (`60-openrgb.rules`) and the `i2c-dev` module loaded
  (`echo i2c-dev | sudo tee /etc/modules-load.d/i2c-dev.conf`). On AMD, RAM
  lighting also needs `i2c-piix4`, and many boards need
  `acpi_enforce_resources=lax` on the kernel command line before OpenRGB
  lists the RAM sticks. Turn **off** OpenRGB's Lian Li detectors (Settings,
  Supported Devices) when you use lian-li-linux, so the two never fight.

On Omarchy / Arch:

```bash
sudo pacman -S --needed jq socat python ffmpeg imagemagick openrgb
yay -S lianli-linux-git          # if you have Lian Li gear
```

`lumenaire install` checks all of this and tells you what is missing.

## Install

```bash
git clone https://github.com/nocstah/lumenaire ~/.local/share/lumenaire
~/.local/share/lumenaire/bin/lumenaire install --dry-run --all    # what it would do
~/.local/share/lumenaire/bin/lumenaire install --all
```

This links `~/.local/bin/lumenaire` (and its old name `~/.local/bin/pc-lights`)
to that folder and puts the app in the launcher. It installs the systemd user units
(login re-apply, the timers for the times of the day and the clips), the Omarchy theme-set hook, the
example themes and the agent skill, and enables the timers. Then open Lumenaire: it
looks for your hardware when you press **Detect hardware**.

```bash
lumenaire update                   # the newest version, with the parts you installed
lumenaire uninstall --dry-run      # what taking it off would remove
lumenaire uninstall
```

`update` keeps what you changed in a unit or a hook and says so. An open window of the
app moves to the new version by itself. `uninstall` takes out what `install` put in
and nothing else: your themes and settings stay in `~/.config/pc-lights`, and the
lights as they are. Last, delete the folder `~/.local/share/lumenaire`.

### Coming from the bar plugin

The app does all that the plugin did, and more: your themes, settings and schedule
stay where they are. Install as above, then take the plugin out of the bar:

```bash
omarchy plugin remove io.github.nocstah.lumenaire
```

In this order, because `install` moves the command from the plugin's folder to the new
one. What was on the bar is now in the app: the readings are under the case, and a
message on your desktop tells you when something goes wrong
([Messages](#messages)). For switching from the keyboard, see
[Keys and scripts](#keys-and-scripts). `omarchy plugin update` can't bring the plugin
over: it stays at its last version.

### What `install` can do

| Option | Does |
| --- | --- |
| *(none)* | check the requirements and link `~/.local/bin/lumenaire` and `~/.local/bin/pc-lights` |
| `--units` | the systemd user units, then `daemon-reload` and enable (the login unit is enabled, not started) |
| `--hook` | `~/.config/omarchy/hooks/theme-set.d/pc-lights` |
| `--examples` | copy the example themes, never over a theme of the same name |
| `--agents` | the agent skill: a link in `~/.agents/skills`, and in the skills folder of each agent you have (`~/.claude`, `~/.codex`, `~/.pi/agent`, `~/.gemini`, `~/.hermes`) |
| `--app` | the app in the launcher: `~/.local/share/applications/lumenaire.desktop` and its icon |
| `--workarounds` | the TL fan LCD wake step, only if your profile has TL fan LCDs |
| `--desktop` | the desktop wallpaper follows the theme (with the Motion Wallpaper plugin): `~/.local/bin/motion-wallpaper-theme`, its theme-set hook, `motion-wallpaper-theme.path` and `motion-wallpaper-monitors.service` (a theme's portrait clip on portrait monitors, followed across hot-plugs); prints a key binding for moving/still (docs/ENGINE.md, "Desktop wallpaper") |
| `--all` | `--units --hook --examples --agents --app` |
| `--dry-run` | print every step and diff, write nothing |
| `--replace` | replace a file or folder that is in the way of a link (it is backed up first) |
| `--force` | replace a unit, hook or drop-in that differs from the shipped one (after showing the diff and a backup) |

Nothing you already have is overwritten without `--replace` or `--force`, and
the backups go to `~/.cache/pc-lights/install-backup/`. The folder can be any
clone: what you edit there goes live at once.

**A package.** `make PREFIX=/usr DESTDIR=… install` puts everything under
`/usr/share/lumenaire`, and [packaging/PKGBUILD](packaging/PKGBUILD) makes an Arch
package with it. Each person then runs `lumenaire install --all` once, and the
package manager does the updates.

**What it writes.** The engine keeps its state in
`~/.config/pc-lights/` and `~/.cache/pc-lights/`, and writes lian-li-linux's
config (`~/.config/lianli/config.json`) for you: don't edit that file by hand
while lumenaire is in use.

## First run

```bash
lumenaire detect --dry-run     # what it found; writes nothing
lumenaire detect               # writes ~/.config/pc-lights/profile.json
lumenaire explain aurora       # which colour goes to which device
lumenaire render aurora        # the exact result, without touching anything
lumenaire pick aurora          # apply it; it also becomes your day theme
```

`detect` finds your devices and names their places in the case (roles such as
`fans.side`, `strimer.gpu`, `pump.ring`, `screen.fan1`). Fan positions are a
guess; correct one with `lumenaire profile set fans.top <device>` or by
editing the profile, and detect keeps your edits next time. See
[docs/PROFILE.md](docs/PROFILE.md). The app offers **Detect hardware** until
a profile exists, and in its menu after that.

Other useful commands:

```bash
lumenaire status               # what is set, what is running, screens on USB
lumenaire off | on             # all lights; "off screens", "on all"
lumenaire schedule set --night abyss --from 23:00 --to 07:00   # the night theme
lumenaire schedule on          # the night theme, or off
lumenaire schedule add morning --theme sunrise --from 07:00 --to 09:00   # one to wake up to: it turns the lights on
lumenaire schedule add "Gaming" --theme neon --from 19:00 --to 22:00     # any time, six at most
lumenaire schedule add twilight --theme ember --from sunset --to sunset+120   # with the sun, all year
lumenaire schedule gaming off  # or on, "set --from 20:00", "remove"
```

## Themes

A theme is one folder, `~/.config/pc-lights/themes/<name>/`. The smallest
one is a palette:

```json
{
  "v": 3,
  "_about": "Ember: a banked fire.",
  "palette": {"primary": "ff4a00", "secondary": "ff1400", "accent": "ff6a0a", "alert": "00b4ff"}
}
```

lumenaire derives every light from it on any PC. Add `roles` to set a device
group exactly (fans' inner and outer edges, the Strimer effect, a GPU
gradient, a RAM gradient), and `screens` to put images, videos or a Universal
Screen template on the LCDs. Screens are keyed by role (`screen.fan`,
`screen.pump`, `screen.main`), never by serial, and media only goes to a
screen of the shape it was made for, so a theme made on one PC works on
another. The app's editor sets them too.

For light that moves, add a `scene`: `"scene": {"effect": "aurora"}` runs one
slow light through the fans, Strimers, rings and RAM in the palette's colours.
`lumenaire effects` lists them all, and a role can have its own.

To see a theme in other colours, ask for its variations: `lumenaire theme vary
sakura` lists a few that go with its main colour, and `lumenaire theme duplicate
sakura dusk --vary split` makes a copy in one of them.

LEDs aren't monitors: green is much brighter, so warm colours need little
green and pastels read white. [docs/THEMES.md](docs/THEMES.md) has the full
schema and the colour rules, and [docs/CALIBRATION.md](docs/CALIBRATION.md)
explains the per-PC colour correction.

## Omarchy themes and your agent

With the hook installed, switching your Omarchy theme switches the case too. It
starts a few seconds later and takes from about 20 seconds to a few minutes. The
case theme is the first of these that exists:

1. the one you paired with it: `lumenaire omarchy map tokyo-night glacier`
2. the look the Omarchy theme brings, in a `lumenaire/` folder of its own
3. your default for every theme, if you set one
4. one made in a few seconds from its palette and wallpaper

`lumenaire omarchy status` says which one you have and why (`status nord`: what
you would get there), `lumenaire omarchy list` does so for every Omarchy theme,
and `lumenaire omarchy unmap tokyo-night` goes back to automatic. During the
hours of a time of the day, such as the night, the new look waits until those are over. `lumenaire undo` takes the
last change back, the pictures on the screens included.

`lumenaire omarchy scene aurora` gives every look of the fourth kind a moving
light; `lumenaire omarchy scene off` takes it out again.

**Let your agent design it.** This opens your default Omarchy agent on the job,
with your wishes in your own words:

```bash
lumenaire omarchy design tokyo-night -- "neon rain, and keep the pump calm"
```

`lumenaire install --agents` (part of `--all`) gives every agent on the PC that
reads Agent Skills the [lumenaire skill](agents/skills/lumenaire/SKILL.md), so
you can also just ask the one you use: "make my case match this theme", "use
glacier whenever I'm on Nord", "lights off". It works from `lumenaire omarchy
brief`, which holds the palette, the wallpapers, your lights and screens and
the LED colour rules, and it checks a look with a dry run before anything
reaches the case.

**Put the look in the theme.** `lumenaire omarchy bundle my-look my-theme`
copies a saved case theme into `~/.config/omarchy/themes/my-theme/lumenaire/`.
Publish the Omarchy theme and everyone with Lumenaire gets its case look too:
the colours fit any PC, and media goes to the screens of the shape it was made
for. `lumenaire omarchy unbundle my-theme` takes it out again. A look from
someone else's theme is checked first and can't run commands; one that fails the
check is left out, and the case gets the automatic look.

Don't add an `[rgb]` table to a theme's `colors.toml` instead: Omarchy reads
the keys in a table as its own, so an `accent` in there changes the desktop's.

## The app

```bash
lumenaire app
```

Or choose Lumenaire in the launcher. It opens a window of its own in the colours
of your Omarchy theme:

- **Your case, always in view.** It stands in a dark room, lit only by its own
  lights, which sit in their real order and move as they will move, and by the
  screens, playing what they play. Drag to turn it, scroll to go closer, click a part
  to change it. It shows the theme you look at. Looking changes nothing; **Put on
  the case** does.
- **See it before you choose it.** Rest on a variation, a moving light or an idea,
  and the case in the window wears it.
- **Themes**: the gallery, with search and drafts. Edit, duplicate, rename, delete (and
  undo that), try variations, or pair a theme with your desktop. A theme that doesn't
  fit all of this PC says so on its card.
- **The editor**: colours, variations, moving light, each part down to one strand
  of a cable, and the screens, with undo for every step and **Live on the case**
  for the live preview. Your changes are kept as a draft until you save.
- **Screens**: a video or picture from the theme, your other themes, L-Connect clips or
  your own folders, framed for the screen it goes to. The pump can take turns between
  clips, and the 8.8" screen has its clock and stats. Your files are only read: the
  theme keeps its own copy.
- **Ask**: say what you want ("a rainy night in Tokyo", "calmer, less pink") and
  an agent already on your PC (Claude Code or Codex) builds it while you watch the
  case in the window. It works on a draft with Lumenaire's own tools and nothing
  else, and asks before anything reaches the case. No extra key or account; what you
  write and the theme go to that agent's maker, as ever.
- **Automatic**: themes for times of the day, such as one that lights the case in the
  morning and a dim one for the night, by the clock or with sunrise and sunset, the pairing with Omarchy (or a look
  designed by your agent), the moving light of themes made from Omarchy, the wallpaper
  of each theme, and messages when something goes wrong.
- **Under the case**: the lights and the screens on or off, the pump's videos, and
  coolant, CPU, GPU, pump and fans. A change takes seconds to a few minutes, and a line
  there says which step it is on. A failure stays until you have seen it.

The app starts when you open it and ends a while after you close it: nothing
stays behind, and no service is installed. Keys: `Ctrl K` find a theme or something
to do, `/` search, arrows and Enter, `E` edit, `D` duplicate, `N` new, `A` ask,
`Ctrl Z` undo, `Ctrl S` save, `Esc` back, `?` for all of them.
How it is built and kept safe: [docs/APP.md](docs/APP.md).

### Messages

With the window closed, Lumenaire says on your desktop when something goes wrong: a
change that didn't go through (at night, at login, or with a new Omarchy theme), a
Lian Li daemon that stopped, a screen whose video won't start again, and hot coolant.
Click the message to open the app. **Automatic**, *When something goes wrong*,
switches it off and sets from how many degrees coolant is hot; so does the command:

```bash
lumenaire notices              # on or off, and the limit
lumenaire notices off
lumenaire notices coolant 40   # 30 to 60 °C, or off; 45 by itself
```

## Keys and scripts

Every change is an engine command, so a key can have any of them. In
`~/.config/hypr/bindings.lua` (check first that the combination is free):

```lua
o.bind("SUPER + SHIFT + ALT + L", "Lumenaire", "lumenaire app")
o.bind("SUPER + SHIFT + ALT + K", "Case lights on or off", "lumenaire toggle lights")
o.bind("SUPER + SHIFT + ALT + J", "Next pump video", "lumenaire clips next --nowait")
```

`toggle` takes `lights`, `screens` or `all`. A change that fails under a key is told
in a message, as above. For a bar or a script of your own, `lumenaire status --json`
gives everything the app shows about the case in about 20 ms, and
`lumenaire --detach pick hellfire` queues a change without waiting for it
([docs/ENGINE.md](docs/ENGINE.md), "The JSON interface").

## Workarounds

- **TL fan LCDs stay dark after a shutdown** (the fans show their built-in CPU
  temperature instead of your media): the wireless receivers keep the LCDs
  off USB, and lian-li-linux doesn't wake them. `lumenaire install
  --workarounds` adds a small wake step that runs before lianli-daemon starts
  (needs `uv`). It is only offered when your profile has TL fan LCDs.
- **Changes land late, or no pump RPM/coolant on a HydroShift II OLED Curve**:
  update lian-li-linux. Both were bugs in 1.1.2 and older, fixed in 1.1.3
  (September 2026). If you set up a patched daemon for them, remove its
  drop-in: it keeps the old daemon running after every upgrade. See
  [workarounds/lianli/README-fixed-daemon.md](workarounds/lianli/README-fixed-daemon.md).

## Documentation

- [docs/ENGINE.md](docs/ENGINE.md): commands, how an apply works, files,
  units, the JSON interface, the code layout
- [docs/APP.md](docs/APP.md): the app, the agent in it, and how both are held to
  what they may do
- [docs/PROFILE.md](docs/PROFILE.md): `detect`, roles, correcting the
  profile, screens and mounting, sensors
- [docs/THEMES.md](docs/THEMES.md): the theme schema, palette derivation,
  screens and models, LED colour rules, migrating v2 themes
- [docs/CALIBRATION.md](docs/CALIBRATION.md): per-PC LED colour correction
- [docs/BACKENDS.md](docs/BACKENDS.md): the backend interface, adding one

## Development and checks

Changing the code with an agent? [AGENTS.md](AGENTS.md) has the layout, the
hard rules and what each test suite covers.

```bash
make app-test                          # the app: types, state, its server
make dev                               # the app from this folder, on http://127.0.0.1:5192/lumenaire
tests/engine-contract.sh               # engine contract, against a fixture $HOME
tests/golden/run.sh                    # render output byte for byte against captured goldens
```

`tests/engine-contract.sh` runs the real engine
against a scratch `$HOME` with its hardware calls stubbed out. Every engine
command honours `HOME`, so `HOME=$(mktemp -d) bin/lumenaire install
--dry-run --all` shows a fresh install without touching yours.

## License

MIT. See [LICENSE](LICENSE). The app's page carries a few libraries (MIT) and the
font Hanken Grotesk (SIL Open Font License); their licences are in
[app/dist](app/dist/).
