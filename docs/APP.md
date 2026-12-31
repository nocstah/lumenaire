# The Lumenaire app

Lumenaire in a window of its own: the whole case in view on the left, your
themes and their editor on the right. It can put an agent on this PC to work on a
theme with you. The engine stays the only thing that touches the hardware.

```
lumenaire app          # the window, or the one that is already open
lumenaire app --url    # only start its server, and say where it is
lumenaire app --stop   # end the server
```

`lumenaire install --app` puts it in the launcher. It needs Python and a browser
of the Chromium family; on Omarchy it opens as a web app, elsewhere as an app
window of the browser it finds.

```
 window (a web page in its own window)        app/web   React, built into app/dist
   │  requests and a stream of changes
 local server                                 app/serve.py   Python, no packages
   │                 │  one agent at a time, our own tools only
   │                agent                     app/ask.py   Claude Code or Codex
   │  one command at a time, files, read-only socket
 engine                                       bin/lumenaire
```

Nothing here is needed to use the lights: themes, the schedule, Omarchy's hook
and the command line all work without the app.

## An app of Omarchy's kind

- **Its own window.** The page is at `/lumenaire`, not `/`: a browser names an app's
  window after its address without the port, so at `/` every page on this PC would be
  the same window to the launcher and the window rules. Its class is
  `chrome-127.0.0.1__lumenaire-Default` (Hyprland), which is also the `StartupWMClass`
  in its launcher entry. `lumenaire app` goes to the window that is open.
- **Its own install**, apart from Omarchy's plugins: a clone in
  `~/.local/share/lumenaire`, or a package in `/usr/share/lumenaire`
  ([the README](../README.md), "Install"). `lumenaire update` and `lumenaire
  uninstall` do the rest.
- **The desktop's colours**, light or dark, as they change.

## Why it is built this way

- **React** for the interface: text, lists, motion and forms are what browsers
  do best, and the design can be made and checked quickly.
- **three.js** for the case: about six hundred LEDs in their real order, with the
  maths that also draws them on the devices (`js/Effects.js`), and the light they
  throw on everything around them. The screens are the theme's own videos. Without
  WebGL 2, or with a graphics card that is only simulated, a plain canvas draws the
  same lights flat.
- **Python** for the server, because the engine needs Python already and the
  work is small: start a command, watch some folders, read a socket.
- **No Rust and no Electron.** Nothing here is slow enough to need the first,
  and a browser that is already running costs far less memory than a second
  one. The page doesn't know what shows it, so a shell of its own can still
  come later.
- **The wording and the colour maths** are plain functions in `js/*.js`, with tests of
  their own (`tests/ui/`, `tests/effects/`): what is said about a state doesn't depend
  on the view that says it.

## Rules

- **The app decides nothing about the lights.** It reads `status --json` and the
  other read commands, and every change is an engine command. What needs to be worked out belongs in the engine.
- **The server is closed by default.** It listens on 127.0.0.1, answers only its
  own page (Host, Origin, Sec-Fetch-Site) and only programs of the same user
  (`/proc/net/tcp`), and runs only the commands in `ALLOWED`. A command that
  installs, restores, restarts or measures stays on the command line. Add one
  to the list only when a view needs it, and a test with it.
- **The daemon's socket is read-only**: four methods, none of which changes
  anything.
- **Nothing runs without a window.** Watching, readings and the socket stop when
  the last window closes, a live preview is taken off the case three seconds
  later, and the server itself ends after a minute and a half. What goes wrong while no
  window is open is told on the desktop by the engine (ENGINE.md, "Messages on the
  desktop"); a click on such a message opens the app.
- **An agent gets our tools and nothing else** (see "Ask").
- **`app/dist` is committed**, so that using the app needs no Node. Build it with
  every change to `app/web` (`make app`); a test holds the two together.

## Layout

| Path | What |
| --- | --- |
| `app/open.py` | `lumenaire app`: starts the server, opens or finds the window |
| `app/serve.py` | the server: the page, the engine's commands, what changes, the readings |
| `app/ask.py` | the agent: how it is started, its tools, what it is told |
| `app/lumenaire.desktop` | the launcher's entry (`install --app`) |
| `app/dist/` | the built page (generated), with the licences of what is in it |
| `app/web/src/core/` | state: the engine's snapshots and running changes (`engine.ts`), the editor's queue (`editor.ts`), the talk with the agent (`ask.ts`), screens and media (`media.ts`), readings (`readings.ts`), wallpaper, Omarchy, colours |
| `app/web/src/core/parts.ts` | what a theme's parts are and how each is changed |
| `app/web/src/stage/` | the case: where things sit (`plan.ts`), what every LED shows (`leds.ts`, `look.ts`), the flat drawing (`paint.ts`) |
| `app/web/src/stage/room/` | the case in depth: its shapes (`model.ts`), light and surfaces (`shaders.ts`, `scene.ts`), the screens (`screens.ts`), turning and going closer (`rig.ts`), its light on the page beside it (`spill.ts`) |
| `app/web/src/ui/` | buttons, menus, sliders, the colour picker and wheel, strips of LEDs, the mark on what is chosen |
| `app/web/src/views/` | the pages |
| `app/web/src/fake/` | made-up answers for tests |
| `app/DESIGN.md` | how it looks, and why |
| `tests/app/` | its tests |

`js/*.js` begin with lines for QML (`.pragma library`, `.import`), from the time when
a bar plugin used them too. A few lines in `vite.config.ts` turn them into modules, and
the tests in `tests/` read them without a build.

## The window

- **Left, always there: the case.** This PC's own case, from the hardware
  profile, in a room with no other light. It shows the theme you look at, not only
  the one that is on. Click a part to edit it, drag to turn the case, scroll to go
  closer; a double-click beside the parts, or the button that then shows, turns it
  back. The fans turn as fast as the real ones do. Below it: lights and screens on
  and off, the temperatures and speeds, the pump's videos.
- **Right: what you work with.** *Themes* is the gallery. *Ask* is a talk with an
  agent. *Automatic* is what happens by itself: the times of the day, each with its theme and hours,
  the pairing with Omarchy, the wallpaper, and the messages for when something goes
  wrong. The editor, a new theme and a screen's
  own page open in the same place.
- **Rest on it to see it.** A variation, a moving light, an idea on the Ask page, a theme
  in any list, a time on the band: the case in the window wears it while the pointer (or
  the keyboard) is there, and a line above it says so. Leaving takes it off, a click
  keeps it.
- **Colours** are on a wheel of LEDs, all three at once, and one by one in the runs
  of LEDs beside it, which open for the exact code, the brightness and what your LEDs make of
  it. **The times of the day** are stretches on one band: drag an
  end, or a whole stretch. Two that meet share an end, which moves both. Under it is the
  list: a theme and a switch for each, and a click on the name opens its hours, its name and
  icon, and whether it turns the lights on. The small sun beside an hour lets that end follow
  the sunrise or the sunset; under the hours is where the sun is looked up for, and *Change
  the place*. The day theme is last, for all other hours.
  *Add a time* has a few to choose from, and room for your own; its list of themes opens by
  itself. Wheel and band also take the arrow keys, and each time can be typed. *For a time
  of day*, in a theme's menu, does the same from the theme's side.
- *Draw the case flat*, in the menu, is for a PC whose graphics card has something
  better to do. The app does it by itself when the card can't keep up. A window that
  you are not using draws less: half as often after fifteen seconds, and a quarter
  as often behind another window.
- Looking changes nothing. *Put on the case* does, and so does choosing another theme for
  the hours it is now. For a minute there is a button that brings back what was: the theme
  before it, and the day theme or the time that changed with it. In the hours of a time of
  the day, *Put on the case* asks whether you mean now, or that time from now on.
- *Live on the case*, in the editor,
  shows your changes on the case as you make them; that needs a check of a few
  minutes the first time, which *Start it* opens in a terminal.
- *Set it up…* puts in the hook for Omarchy's themes (`lumenaire install --hook`), in a
  terminal where you see what it does.
- It wears the colours of the Omarchy theme, light or dark, and changes with it.

### What you change stays

- Every change goes into the theme's draft at once, and the theme itself only
  changes with *Save*. After a save the editor stays open. Leave it, close the
  window or restart the PC, and the draft waits: its card says *Not saved*, and
  putting that theme on asks whether to take the changes along.
- Undo goes back through colours, lights, moving light and screens alike, one
  drag of a slider or one answer of an agent at a time. A deleted theme can be
  brought back with *Undo* in the line that says it is gone, or later with
  `lumenaire theme undelete <name>`.
- While the engine is busy, or the app's server is away, what you do waits here and
  is sent again. A result is only called failed after a new look at the engine, so
  a PC that slept in the middle of a change doesn't wake up to an error.
- Two windows with the same theme don't throw away each other's changes. One that
  was saved, renamed or deleted in the other says so.
- When Lumenaire is updated while the window is open, the window reads itself again,
  or offers to when there is something in it that would be lost.

## Ask

Say what you want ("a rainy night in Tokyo", "calmer, less pink", "make it dim
after eleven") and an agent that is already on this PC, Claude Code or Codex,
does it with Lumenaire's own tools. There is no key to enter: it runs with the
login it has. The drawing changes while it works.

What it can do, and what it can't:

- **It works on a draft.** Its tools make or change a theme's draft, the same
  as the editor. One answer is one step of undo, with what it put on the screens.
  *Discard* throws it all away, and a saved theme stays as it was until you press
  *Save*. Opening a theme that has unsaved changes of yours, it leaves them in.
  *Edit by hand* opens the same draft in the editor, and *Back* there leads to the
  conversation again.
- **It can't touch the case.** To put a theme on, use one at a time of the day,
  or pair one with Omarchy, it makes an offer: a line with a button, and only your click does
  it. A live preview of your own edits ends when you ask it for something, and
  stays off while it works, until you turn it on for that theme.
- **It has no other tools.** No files, no shell, no web, none of your own
  connectors: only the list in `ask.py` (`TOOLS`). Your home folder's path is
  taken out of what it is told.
- **What it sees goes to its maker**, as with everything else you do in that
  agent: your words, your themes and their names, the kind of parts in your case,
  the titles of the pictures and videos you could choose for a screen yourself
  (those of your themes, the clips folder and the folders in `media.json`; see
  docs/MEDIA.md), and one of them when it looks at it. Never where your files
  are, serial numbers or the PC's name.
- One talk at a time. It ends when you close the window or press *Stop*; *New
  conversation* starts it afresh. Switching between the agents keeps the talk.
  When the app's server was started again you still see what was said, with a line
  that the agent doesn't remember it.

How it is held to that: each run gets its own random key, passed in the
environment, for `POST /mcp` on the app's server. After *Stop* that key is worth
nothing, and a tool that was still at it does nothing more. A request there must
come from a program of the same user, with that key, and without the headers a
browser adds. Each tool runs an engine command on a draft, or makes an offer.
Without an agent on the PC the page says so and the rest of the app works as
ever.

`LUMENAIRE_AGENTS` says which agents the app may use: `claude`, `codex`, both
with a comma, or `none`.

## Keys

`Ctrl K` find a theme or something to do, by a few letters: the case wears what is
found, Enter puts it on, Esc goes back · `/` search · arrows and Enter in the gallery · `E` or a double-click edit · `D`
duplicate · `N` new · `A` ask · `Ctrl S` save · `Ctrl Z` and `Ctrl Shift Z` undo and
redo in the editor · `Esc` back · `?` all of them in the window

The drawing is one stop for the Tab key: the arrows go from part to part there, and
Enter opens one.

## Working on it

```
make dev        # the app on http://127.0.0.1:5192/ until Ctrl C
make dev-web    # the same with live reload, on http://127.0.0.1:5191/
make app        # build app/dist
make app-test   # types, unit tests, the committed page, the server's tests
```

`make dev` starts the real engine of this checkout, so the buttons are real. To
work without a case, set `LUMENAIRE_PCL_BIN` to a stand-in, or run it with a
scratch `HOME`. `LUMENAIRE_APP_PORT` moves the server to another port.

The tests (`tests/app/run.sh`, twenty seconds) need no case, no browser and no
agent: a fake engine for the page's state, the real engine in a scratch home for
the server, and a stand-in agent that does as it is told.
