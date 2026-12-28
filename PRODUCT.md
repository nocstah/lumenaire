# Lumenaire

Lumenaire is an app and an Omarchy bar panel for `lumenaire` (alias
`pc-lights`), the engine behind the
desktop's case lighting: Lian Li TL fans, Strimer cables, the HydroShift pump
ring and screen, the 8.8" screen, and the GPU, board and RAM through OpenRGB.
People use it to pick a case theme, turn the lights or the LCD screens off and
on, move the pump clip along, choose what the case wears with each Omarchy
theme, set how each theme's desktop wallpaper moves (with the Motion Wallpaper
plugin), and glance at pump and coolant readings.

`lumenaire` owns everything that changes the hardware: themes and their files,
the lock, the Lian Li daemon and OpenRGB writes, the night schedule, the
Omarchy theme pairing and the preview images. Neither the app nor the plugin
writes a colour, a daemon setting or a theme file. They start engine commands, read
`lumenaire status --json` and `themes --json`, and read telemetry from the
daemon's socket with a fixed whitelist of read-only methods.

A theme apply takes 20 s to three minutes and can fall back to a daemon
restart. So every change runs as its own detached systemd unit, never as a
child of the shell, and the panel follows it from the engine's bookkeeping
files. Closing the panel, reloading the plugin or restarting the shell never
interrupts it. The interface is explicit about what is happening: which step
an apply is on and for how long, what is queued behind it, what failed and
which devices missed it. A failure stays visible until it has been seen.

The app (`lumenaire app`) is where people design: a window with their own case
in view on the left, drawn light by light, and what they work with on the right.
The bar panel is for a glance and a quick change. Both do the same things; the
app also sets the night theme's hours and has an agent to ask.

Asking an agent is a way to work, not a machine that decides. The person says
what they want in their own words; the agent, one that is already on the PC,
builds it on a draft while they watch the drawing. Their saved themes stay as
they were until they save, and only their own click changes the case.

Behaviour rules:

- A pick also becomes the day theme. Picking during the night overrides the
  night theme until the next boundary, and asks first.
- Re-applying the active theme asks first.
- Repeated picks coalesce; the last one wins and the others never start.
- Lights, screens and the schedule wait while an apply holds the lock; the
  panel says so rather than queueing them silently.
- With the lights off, a pick is saved and applies at lights on; the panel says
  which theme the screens still show.
- The daemon going away is shown, not hidden; nothing is retried behind the
  user's back except reconnecting.
- Missing values show "—", never a stale number presented as fresh.

Themes are made and edited in the panel too: a short New theme flow (start
from one colour, the desktop's colours, a copy or a surprise, then name it)
and an editor with a live preview on the case. Every edit lands in an engine
draft, so leaving never loses work, and nothing reaches the saved theme until
Save.

Any theme can be seen in a few related colours before anyone picks a colour by
hand: neighbours, opposites, three-way, one colour, night. Click through them on
the case, keep one, or go back to the original.

Light can move. A theme can have one moving light for the whole case (Drift,
Breathe, Aurora, Ember, Rain or Sea, in its own colours), and any part can have a
light of its own instead: a still colour, a gradient, one of those six, or an
effect built into the device, down to one bar of a fan or one strand of a
cable. The person picks what they want to see and gets only the settings that
light has, in plain words, with a strip that plays it before the case does.
The engine draws the light and knows what each part can take; the panel offers
only that. A part that couldn't play its light holds still, and the main page
says so.

Each screen's media is edited from the same editor: a map of the case shows
what every screen plays; a screen's page picks media from the theme, the
library or your own files, crops anything that doesn't fit, sets brightness,
and for the pump manages the clips it takes turns with. Preparing runs in
the background with progress, and the case previews the change before Save.

The case follows the desktop. The main page says which case theme goes with the
Omarchy theme that is on and why: the person paired them, the theme brings a
look of its own, or one was made from its colours. From there they can use the
theme that is on the case, go back to automatic, hand the design to their own
coding agent (whichever Omarchy opens), or put a look in the Omarchy theme so
it travels with it. The looks made from colours can all have a moving light,
one choice for every one of them. The engine decides the pairing; the panel only words it,
and an engine too old to say shows the pairing without the ways to change it.

The panel leaves out editing the night hours, or the pairing of an Omarchy
theme that isn't on (those stay on the `lumenaire` command line), trimming video and editing the 8.8"
screen's widgets (planned), telemetry history, and any direct write to the
daemon or OpenRGB.
