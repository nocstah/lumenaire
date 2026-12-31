# Changelog

## Unreleased

### Times of day

- The day has as many themes as you like, up to six and the day theme. Under
  **Automatic**, *Times of day*, **Add a time** has Morning, Midday, Afternoon, Twilight
  and Night, or a time with a name of your own, such as "Gaming". Choose its theme and it
  is on. Everything about it can be changed: the hours, the name, the icon, and whether it
  turns the lights on when they are off. The morning does that from the start.
- All of them are on one band, each to be dragged; two that meet share an end. Where two
  overlap, the one that began last is on, and the other goes on after it. The day theme has
  the rest of the day. Your night theme and its hours are in the list already.
- **A time can follow the sun.** It begins or ends at sunrise or sunset, or so long before
  or after it, and moves along with the seasons by itself. The small sun beside an hour has
  the choices, with today's time for each. On the band such an end is dragged like any
  other, and says "30 min after sunset". A new Twilight begins at sunset from the start.
  Your Morning and Night stay with the clock until you change them. In a terminal:
  `lumenaire schedule morning set --from sunrise --to sunrise+120`.
- Where you are comes from Omarchy's weather when you chose a place there, or else it is the
  city of your time zone. *Change the place* takes another city or coordinates, and so does
  `lumenaire schedule place <city>`. Nothing is asked over the network, and the place stays
  on this PC: the agent on the *Ask* page isn't told either.
- `lumenaire schedule add twilight --theme <theme>`, or `add "Gaming" --theme <theme> --from
  19:00 --to 22:00`; then `lumenaire schedule <time> set …`, `on`, `off` and `remove`.
  `schedule set --night …` and `schedule on` or `off` are still the night's.
- An Omarchy theme switched to in the hours of one of them reaches the case when they are
  over. *Ask* can offer a theme for any time ("something bright to wake up to", "neon for
  when I play").
- `schedule.json` is a list now. An older one is read as it is, and written anew with the
  first change to it.
- On a PC without Lian Li gear the night theme never came on: the schedule waited for
  the Lian Li daemon. It no longer does.
- *Automatic* went blank when a theme of a single colour had hours that weren't on a quarter,
  such as 18:20. It no longer does.
- An earlier start for the night leaves its end where it was, in the app too.
- A night that ends in the hour the clocks skip in spring now ends that day too.
- When the schedule or an Omarchy theme ends a live preview, the line in the editor says
  which. It said "another change".
- `status --json` is v1.11: `schedule.times`, and the id of any of them as a `period`
  (v1.10: `schedule.morning`). `themes --json` has `times` for each theme. v1.12 has `sun`,
  and `start_sun`, `end_sun` and `today` in a time that follows it.

### Easier to find your way in the app

- **The day theme has a row of its own** under *Times of day*, last in the list, and is
  changed there. A row says so when something else is on in its hours, with a button that
  puts its own theme on.
- ***Back to …* brings back what was**, for a minute after any change of theme: the theme
  on the case, and the day theme or the time of the day that changed with it. Until now
  a theme put on in the morning quietly took the day theme's place, and *Back to* left it
  there. The line also comes after a save, a pairing, and a theme that came with your
  desktop's.
- In the hours of the morning, or of another time, *Put on the case* asks which you mean:
  that theme now, or as your morning theme from now on.
- What you choose for the hours it is now goes on the case at once, wherever you choose it.
- **A theme's menu has *For a time of day***: make it the theme of the morning, the night or
  the day, or add a time for it.
- **The case wears what you rest on** in every list of themes, and on the band.
- Moving light for looks made from an Omarchy theme is one menu with its strips. The
  pairing is set up with a button, *Set it up…*, no longer with a command to copy.
- The editor begins with *Parts* for a theme in which no part follows the theme's three
  colours, and says what *Let every part follow* does. The dead colour wheel is gone there.
- Themes in the old format can be edited as they are, when they were made for this PC's
  screens. They are saved in the new format. One from another PC is duplicated first, and
  the app says so when you press `E`.
- The theme on the case has *Edit* where the others have *Put on the case*. *Apply again…*
  is in its menu.
- In a wide window *Automatic* has two columns. The arrow keys work in the gallery from the
  start.
- On a light desktop the lights in the menus have their dark channel too, as everywhere else.
- `lumenaire schedule day set --theme <theme>` sets the day theme and leaves the case alone.

### The app instead of the bar

- The plugin for the Omarchy bar is gone from this repo, and Lumenaire installs as an
  app: `git clone https://github.com/nocstah/lumenaire ~/.local/share/lumenaire`, then
  `~/.local/share/lumenaire/bin/lumenaire install --all`. If you have the plugin, do
  that first and then `omarchy plugin remove io.github.nocstah.lumenaire`. Your themes,
  settings and schedule stay. `install` moves the links out of the plugin's folder by
  itself. A plugin that you keep stays at its last version.
- `lumenaire update` gets the newest version and installs the parts you have again.
  `lumenaire uninstall` takes out what `install` put in, and leaves your themes and
  anything you changed; `--dry-run` shows it first.
- With the window closed, a message on the desktop says when something goes wrong: a
  change that didn't go through, a Lian Li daemon that stopped, a screen that stands
  still, hot coolant. A click opens the app. Under **Automatic** you switch them off
  and set from when coolant is hot (45 °C; the bar's limit was 40), or with `lumenaire
  notices`.
- `lumenaire toggle lights`, `screens` or `all`: one key for on and off.
- In the app: **Design a look with your agent**, for the Omarchy theme that is on. A
  theme that doesn't fit all of this PC says so on its card, and the line under the
  theme on the case says which parts hold still, with the reason when you rest on it.
- The window has an address of its own. Before, the launcher and window rules could take
  it for another app on this PC, or another for it.
- The strips of light on the cards and the colour wheel come back by themselves when the
  graphics card has started over, as it can after sleep. They stayed empty before.
- `install` renews a unit or hook that is still as an earlier version put it there,
  without `--force`. What you changed yourself is still kept.
- `make install` and `packaging/PKGBUILD` for an Arch package.
- `status --json` is v1.9: `notices`.
- Scripts that called `omarchy-shell lumenaire …` have a command for each: `lumenaire
  status --json`, `--detach pick`, `toggle`, `clips next --nowait`, `clips pause`,
  `app`.

### A website

- `site/`: the website, one dark room lit by a drawn case that runs the app's own light,
  with the world of each theme outside its window. The page flies along the cables and
  through the pump's screen as you scroll.
  `make site` shows it on http://127.0.0.1:5194/. It is no part of an install.

### An app of its own

- `lumenaire app` opens Lumenaire in a window of its own, in your Omarchy
  theme's colours. The left half is your own case in a dark room, lit by nothing
  but its own lights and screens: every LED in its real order, moving as it will
  move, the fans turning as fast as they do now. Drag to turn it, scroll to go
  closer. The right half has your themes, their editor and what happens by itself.
- Rest on a variation, a moving light or an idea on the Ask page, and the case in
  the window wears it before you choose anything. The theme's three colours sit on
  a colour wheel, to be dragged. The night is a stretch on a band from noon to noon,
  to be dragged too. `Ctrl K` finds a theme or something to do by a few letters.
- Without a graphics card for it, or with **Draw the case flat** in the menu, the
  case is a flat drawing.
- **Ask**: say what you want in your own words and an agent already on your PC,
  Claude Code or Codex, builds the theme while you watch. It gets Lumenaire's own
  tools and nothing else, works on a draft, and asks before anything reaches the
  case. No extra key or account.
- The night theme and its hours can be set in the app, and with `lumenaire
  schedule set --night abyss --from 23:00 --to 07:00`. Until now that took an
  editor and a JSON file.
- `lumenaire install --app` (part of `--all`) puts the app in the launcher.
- With a theme open in two windows, closing
  the one where nothing was changed no longer throws away the unsaved changes of
  the other. `lumenaire theme discard <name> --if-clean` does the same by hand.
- `lumenaire theme undelete <name>` brings a deleted theme back. In the app that is
  *Undo*, right after.
- A PC that went to sleep while a theme was going on no longer wakes up to "the
  request ended without a result".
- Nothing runs in the background for it: its server starts with the window and
  ends after it (docs/APP.md).

### A theme in other colours

- Every theme now comes with a few variations: its neighbours on the colour
  wheel, its opposite, split, three-way, one colour, swapped and a dimmer,
  slower night. Choose **Variations…** in a theme card's menu to try them on a
  copy, or open **Variations** under Colours in the editor. Click through them
  with the live preview on, and **Original** brings back what you had. They
  never add up, and what you change by hand goes along into the next one. The
  screens stay as they are.
- `lumenaire theme vary <name>` lists them, `theme vary <name> split` puts a
  draft in one, and `theme new` and `theme duplicate` take `--vary`
  (docs/THEMES.md, "Editing themes").
- Colours that lie far apart no longer have to meet in grey. **Blend:
  Round the wheel** (`"blend": "wheel"`) takes a moving light or a gradient
  through the colours between them. Themes blend as before unless you choose it.

### Light that moves, and every light down to one strand

- Six effects in your theme's own colours: Drift, Breathe, Aurora, Ember, Rain
  and Sea. One scene moves the whole case, the pattern running through the fans,
  Strimers, rings and RAM: `"scene": {"effect": "aurora"}` in a theme,
  `lumenaire theme light <name> scene aurora`, or **Moving light** in the
  editor. The GPU and the motherboard keep their colours.
- Each of those parts can also have a light of its own, on a fan each bar: one
  of those six, a gradient LED by LED, any effect built into the device with its
  speed, direction and brightness, or, on a Strimer, another effect per strand
  (docs/THEMES.md, "Moving light").
- `lumenaire theme light` turns a part into another kind of light in one step,
  keeps its colours and always leaves a theme that works. `lumenaire effects`
  lists what there is. The panel's choices and limits come from there too.
- `lumenaire omarchy scene aurora` moves every look made from an Omarchy theme's
  colours, also on the Omarchy page of the panel. The look on the case follows
  at once, and its pictures and videos are not made again. A look that comes
  with a theme keeps the light it came with, which may be moving light: it is
  held to the same limits.
- It never flashes: no spot goes half its light up and down within a second. A
  round that is too short for that is made longer, and the editor says so. The
  heat warning always wins. The devices store the light and play it alone. When
  one can't, it stands still in the right colours. After a restart of the
  daemon, a heat warning or sleep the light moves again within a minute or two.
- `lumenaire status` has a line for the moving light, and the panel shows it on
  the main page ("On · Aurora") and in a theme card's tooltip. Both say which
  light stands still, and why.
- The live preview shows gradients, strands and moving light too. The loops
  follow when you stop dragging, and your own look comes back moving. The
  preview also shows a Strimer on `Wave`, `Static` and the other modes only
  strands have; it left those out. One more edit while the preview is being sent
  no longer ends it with an error.
- The RAM can have the effects, through the animator of the RAM drift (`lumenaire
  install --units`).
- A theme without any of this gives the lights the very same bytes as before.
  `lumenaire explain` lists only as many colours as a built-in effect takes: one
  for a Strimer's `Breathing`, where it printed all six.
- One colour is enough for a Strimer, and its list may hold 1 to 6. A built-in
  effect your lights don't have is refused in the editor and in a look that comes
  with a theme, by name. In an older theme it shows a still colour, a Strimer's
  too, and the log says so; such a theme can still be edited and saved.
- "RGB sync" in the Lian Li app drew over every theme, and over `off`. An apply
  turns it off now, and says so.
- `status --json` is v1.6: `lights_scene`. `themes --json` gains `moving`, `theme
  show --json` gains `scene`, `warnings` and, per part, `light`; `explain --json`
  gains `notes`; `omarchy status --json` gains `scene`, `shown` and `lights`. New:
  `effects --json` (docs/ENGINE.md, "The JSON interface").

### Fan screens that stood still

- Now and then a fan screen kept showing one still picture instead of its video,
  until the next theme change. lianli-daemon gives a video up when the screen
  takes nothing new for 30 seconds, and a dark, calm video could get there: it is
  so small that the screen had more than 30 seconds of it waiting. Lumenaire
  caused part of that. It sent every screen its brightness twice after each
  change, and each time the daemon began all the videos again. Now it sends only
  a brightness that differs, so a theme change is about five seconds shorter too.
- When a video does stop, Lumenaire starts it again within a few minutes, and
  only that one. `lumenaire status` and the log name the screen.

### Header sizes with OpenRGB 1.1

- OpenRGB 1.1 moved the LED counts of the addressable headers to another file,
  so `lumenaire detect` no longer found them. It reads that file now, and the
  older one where there is none. A motherboard that got another `hidraw` number
  since the sizes were saved keeps them.

### Omarchy themes and the case, for you and your agent

- An Omarchy theme can bring its own case look, in a `lumenaire/` folder: a
  v3 `theme.json`, and media if it has screens of its own. Without screens, it
  gets the ones made from the wallpaper. Your own map still comes first, then
  the theme's look, then `_default`, then the look made from its colours.
- Such a look comes off the internet, so it is data only. A link, a path out of
  the folder, a script, a template that runs a command or anything else that
  doesn't belong gets the whole look refused, with the reason in `lumenaire
  omarchy status`; the case then takes the theme's colours, as before.
- `lumenaire omarchy` is now a family of commands: `status` and `list` (which
  case theme goes with which Omarchy theme, and why; `status <slug>` tells what a
  switch would bring), `map` and `unmap`, `pair`, `build` (make a theme's
  automatic look and leave the case alone), `bundle` and `unbundle` (put a case
  theme into your Omarchy theme, and take it out), `brief` (everything needed to
  design a look for one theme) and `design` (hand that job to your default
  agent). All but `design` take `--json`. `lumenaire omarchy <slug>` still pairs,
  and an Omarchy theme called `list` or `design` pairs too, with the hook you
  have or the new one.
- A word after `lumenaire omarchy` that is neither a command nor an Omarchy
  theme is refused. It used to count as a theme's name: it could change the
  case, or cancel a change that was on its way.
- The panel has a row and a page for the Omarchy theme (key `o`), and "Use with
  …" in a card's menu pairs that case theme with it. `lumenaire install --agents`
  puts a skill for coding agents in place.
- What the panel or you pair with `--now` goes on when the shell or the terminal
  goes away; before, the map could be changed and the case not.
- An Omarchy theme can't do more than look good on the case. A template may only
  have the widgets, sensors and files lian-li-linux has; it gets a name of its
  own beside yours; the heat warning's temperature stays yours; a "video" or
  "wallpaper" must be one by its first bytes (a PostScript file started
  Ghostscript); Python files in the folder you stand in are never run; and the
  names of files and colours can't write lines into `omarchy brief`, which an
  agent reads.
- A theme of your own called `omarchy-<slug>`, and a generated one you edited
  with a slip in it, are kept. Pairing used to replace them.
- At night, pairing with the theme that is also the night theme now saves it as
  the day theme; it said so before and didn't.
- `tools/lcd-preview` is back (a picture of a screen template, drawn by the
  daemon); the docs named it while it was gone. It now finds files by their path
  in the theme.
- `status --json` is v1.5: `omarchy` gains `source`, `bundled` and `agent`
  (docs/ENGINE.md, "Omarchy themes").

### Undo, and commands that say what happened

- `lumenaire undo` goes back to how the case was before the last change of
  theme: lights, day theme and what each screen shows. Picking the old theme
  again could not do that for a theme that leaves the screens alone. A pairing
  that still waits is only dropped. Undo twice is a redo.
- After an edit of the theme that is on the case, `undo` brings the version
  before back. `lumenaire theme restore` says how to show what it restored.
- An Omarchy theme whose look was made again under the same name (its colours, a
  look it brings now, `omarchy scene`) reaches the case. It used to be left as
  "already active", and `omarchy status` said that the case showed it.
- `lumenaire theme delete` refuses a theme whose pictures a screen still shows;
  that screen went dark. `--force` deletes it all the same.
- `lumenaire theme set` says which value doesn't fit, with its path, and
  `theme show` prints what the LEDs get beside what you wrote (`b01000 ->
  ff1700`: a palette colour is made bright on its way to the lights).
- `theme` and `media` commands that fail print one line, and the JSON object only
  with `--json`. A program that reads the object without asking for it needs
  `--json` now.
- `lumenaire theme history` without any history says so and exits 0.
- `lumenaire theme rename` waits for another change to the Omarchy map, and
  writes through a map that is a link.
- `lumenaire status` leaves out what the PC doesn't have, where it printed jq
  errors before; `lumenaire schedule on` without a `schedule.json` says what to
  put in one.

### Sensors without a hardware profile

- On a PC that had not run `lumenaire detect` yet, `lumenaire sensors --json`
  found no sensor at all: it needed a temporary folder that was no longer made.

### The patched lian-li-linux daemon is retired

- lian-li-linux 1.1.3 has both fixes; `workarounds/lianli/README-fixed-daemon.md` says how to go back.

### Screens and lighting follow a renumbered USB bus

- A reboot can renumber the USB bus, and the Lian Li config names devices by
  it. The old names matched nothing: the screens kept their old theme and
  ignored on and off, and lights on waited about a minute and a half for
  devices that never came, blaming weak RF. Each apply now renames them by
  model and port, and drops a stale lighting entry beside its new name.

### RAM drift: a gradient that moves

- A theme's RAM gradient can drift: `"ram": {"gradient": [...], "drift":
  {"period": 120}}` slides the colours slowly along the sticks as one closed
  loop, one whole loop per period (docs/THEMES.md "RAM drift"). The sticks'
  own effects can't do this in your colours.
- `lumenaire-ram-drift.service` does it with a private OpenRGB that sees
  only the RAM. The engine stops it before every OpenRGB call (so two
  OpenRGBs never share the SMBus) and starts it after an apply only when the
  lights are on and the theme drifts. `lumenaire install --units` installs
  it; it is never enabled on its own. `lumenaire ram-drift status` shows it.
- Themes without `drift` apply exactly as before.

### Lian Li screens: off really goes dark, and images show up

- Turning the screens off left them at full brightness: the daemon saves
  the brightness in a live reload but never sends it to the panel. Every
  live reload now sends each screen its brightness directly.
- A fan screen that goes from a video to a still image on a theme switch
  kept the old picture (the daemon wipes the panel while stopping the old
  video and never re-sends the image). Those screens are now refreshed
  once the switch settles.

### Portrait monitors get their own animated wallpaper

- A theme can ship a portrait version of an animated wallpaper beside it,
  `backgrounds/.animated/<still>.portrait.mp4`: it plays on every monitor
  turned a quarter, the main clip on the rest. Without one a portrait
  monitor shows the main clip, as before. A clip you gave one monitor in
  Motion Wallpaper's panel stays yours.
- `lumenaire install --desktop` adds `motion-wallpaper-monitors.service`,
  which follows monitors being plugged in, unplugged or turned.

### Wallpaper settings per theme in the panel

- A **Wallpaper** row under the night theme, with the Motion Wallpaper
  plugin: "Animated · pauses while you work", "Animated", "Still" or "No
  animated version" for the theme the desktop follows, and a switch between
  animated and still. It opens the theme's **Wallpaper page**; so does
  Wallpaper… in any card's right-click menu.
- The page sets the theme's own: Animated wallpaper, Pause while you work
  (it holds still while you use the keyboard or mouse), Resume after 3 s ·
  5 s · 10 s · 30 s, and While you work: Freeze or Show still image. Every
  change applies at once, no Save; Use defaults takes the theme back. The
  engine's `lumenaire desktop` does the work (contract v1.4).

### Screens in the editor

- The editor has a **Screens** section: the case's LCDs as a small map (the
  top fans in a row, the side column, the pump in the middle, the 8.8" screen
  under it; another PC gets its own layout, a round pump drawn round), each
  showing its media as a picture. A changed screen has the accent outline;
  one line under the map says the first thing that matters ("Fan 3 couldn't
  be prepared", "Pump: preparing… 42 %", "Updating…", "On the case").
- A tile opens that **screen's page**: its picture with Change… and Remove,
  its brightness (in steps of 5, "Use default" to go back), for the pump a
  list of clips that take turns (reorder by dragging, ↑ ↓ or the keyboard,
  add and remove, Change every 1 min · 5 min · 15 min · 1 h · Off, Shuffle),
  and for the 8.8" screen Shows: Clock and stats or Picture or video.
- **Change…** opens a picker with three places to look: This theme, Library
  (your other themes and the L-Connect clips) and My files (Videos and
  Pictures), with search, best fits first and one short line per file ("0:12",
  "Picture", "0:42 · cropped", "Doesn't fit"). A file that fits is prepared
  at once; one of another shape opens a **crop page**: drag the frame, zoom,
  pick the moment of a video, and Use.
- Preparing runs in the engine's own capped unit, never in the shell:
  "Preparing… 42 %" with Cancel, or "Couldn't prepare it" with Try again or
  Choose another (why is the tooltip). Save waits until it's done. When no
  editor shows it, the main page says so in one notice.
- Your files are only read. File names, sizes and paths stay in tooltips.

### A calmer panel, and new themes in two steps

- The main page reads top to bottom: the name and the active theme with
  **Edit**, ⋯ (Refresh, Rebuild previews, Show log under the last change) and
  ✕; calm notices; one row of readings (coolant, pump, the mean fan speed,
  CPU, GPU, with the detail in their tooltips); Lights and Screens as tiles,
  with one row for the pump video and one for the night theme under them, so
  every quick control shows without scrolling; then the themes in two
  columns without swatch strips. The footer and the command-line
  instructions are gone.
- Corners follow Omarchy: square when Hyprland's rounding is 0, rounded like
  the rest of the shell when a theme rounds, switches included. Swatches,
  colour chips and previews cap theirs so they keep their shape.
- **New theme** is a two-step page: start from one colour, your desktop's
  colours, a copy of a theme or a surprise palette, then name it (the name as
  you type it; a one-click fix when it's taken). The editor opens on the new
  draft with the preview on the case at once.
- **Editing** starts from Edit in the header, the pencil on a card or its
  right-click menu (Edit, Duplicate, Rename…, Delete…); the "Edit…" mode is
  gone. The editor shows Show on case, the three theme colours (Main, Second,
  Accent) and one row per part of the case, with Advanced (vivid LED colours,
  this PC's colour correction, the heat warning colour) folded away.
- Leaving the editor never asks: the draft is kept, the card says "Draft", and
  reopening it says so in one line. Save on the theme that is on the case
  also applies it; saving another offers "Use it now?".
- Three kinds of button (primary, outlined, icon) and plain words throughout;
  see DESIGN.md.

### Renamed to Lumenaire

- The product is now **Lumenaire** (OmaLights is retired: the name was taken).
  The Omarchy plugin is "Lumenaire for Omarchy".
- **The plugin id changes** from `io.github.nocstah.omalights` to
  `io.github.nocstah.lumenaire`, so Omarchy sees a new plugin: disable the old
  id, add the new one and enable it in the same bar slot (its bar settings
  move with it only if you copy them), then remove the old folder. The IPC
  target is now `lumenaire` (`omarchy-shell lumenaire status`), the log prefix
  `[lumenaire]`, the repository `github.com/nocstah/lumenaire`.
- The engine command is `lumenaire` (`bin/lumenaire`); `pc-lights` keeps
  working as an alias (`bin/pc-lights` execs it), and `install` links both
  `~/.local/bin/lumenaire` and `~/.local/bin/pc-lights`. The plugin looks for
  `lumenaire` first, then `pc-lights`, then its bundled copy.
- Unchanged, so nothing on disk has to move: the units and the hook, the
  journal tag `pc-lights`, `~/.config/pc-lights/`, `~/.cache/pc-lights/`, the
  `PCL_*` environment variables and the engine's own output.

### Works on any PC (engine)

- The `pc-lights` engine now ships in this repository (`bin/pc-lights` plus
  `lib/pc-lights/`), and `pc-lights install` sets it up: it checks the
  requirements, links `~/.local/bin/pc-lights`, and with `--units`, `--hook`,
  `--examples` and `--workarounds` installs the systemd user units, the
  Omarchy theme-set hook, the example themes and the TL fan LCD wake step.
  Nothing existing is overwritten without `--replace`/`--force`, every
  replaced file is backed up, and `--dry-run` shows each step and diff.
- A hardware profile (`pc-lights detect`) names the devices in your case by
  role, so themes no longer carry serials; you can correct its guesses and
  re-detect without losing them.
- Detect reads the ARGB header size from OpenRGB's saved sizes
  (`~/.config/OpenRGB/sizes.ors`), so a fresh profile resizes the headers
  the way OpenRGB does; without that file the size stays unset. A size you
  set, or one `migrate` seeded, still wins.
- Theme format v3: a palette is enough for a complete theme, roles override
  it, screens are keyed by role and only get media of their shape. v2 themes
  keep working; `pc-lights migrate` converts them. See `docs/THEMES.md`.
- Per-PC LED colour calibration for themes that weren't tuned on this PC
  (`docs/CALIBRATION.md`).
- Three palette-only example themes: aurora, ember and glacier.
- `tools/auto-theme` writes v3 themes with no serials, skips screen media on a
  PC without LCDs, and takes its 8.8" CPU widget from the detected sensor
  (`--schema 2` keeps the old output).
- Documentation in `docs/` (engine, profile, themes, calibration, backends),
  and the README now covers installing the engine on another PC.

### Plugin

- The daemon link reconnects after the daemon was down for more than 2 s (a
  fresh socket per attempt), and pump, fan and missing-device readings clear
  while it is offline.
- A pick superseded from a terminal or script clears quietly instead of
  failing (uses `ui_requested_ns` from `status --json`).
- The header and bar tooltip name lights, screens, skip and schedule changes
  instead of a blank or stale theme; failure tooltips name the failed change.
- Scheduled night/day switches show as theme applies; Retry only shows when
  there is something to retry; one Dismiss clears a failed pick.
- Skip refuses at once while clips are paused, the screens are off or the
  daemon is down; the clip name refreshes after every rotation.
- Theme edits are picked up when the panel opens; the inotify watch and
  nvidia-smi die with the shell.
- Disabled or threshold-less thermal alerts never turn readings red; the
  tooltip says when a CPU/GPU alert does. Theme names are spelled one way.
- The inline confirm scrolls into view and ignores a second click for 400 ms.

## 0.1.0 — 2026-09-24

First version, tested with Omarchy 4 on Hyprland with the `pc-lights` engine
(contract v1) and the `lian-li-linux` daemon.

- Bar widget with the case theme's colour dot, a coolant or pump readout that
  turns red when hot, and "…" while a change runs.
- Panel with a theme grid built from cached previews of each theme's fan,
  pump and 8.8" screens, plus its LED colours; a pick also becomes the day
  theme, re-applies and night overrides ask first.
- Lights and screens switches, clip rotation with Skip and Pause / Resume,
  the night schedule and the Omarchy theme pairing.
- Live pump RPM, coolant, CPU and GPU temperature and per-group fan RPM,
  read-only from the Lian Li daemon's socket, with out-of-range wireless
  devices and screens missing from USB called out.
- Every change runs as a detached systemd unit through `pc-lights --detach`,
  so a shell restart or plugin reload never interrupts an apply; repeated
  picks coalesce and the last one wins.
- Progress, queued, partial and failed states with Retry and Show log; a
  failure stays flagged on the bar until the panel has been opened.
- `omalights` IPC target: status, pick, lights, screens, skip, pause, resume,
  refresh, open and close.
