# Design of the app

The app window (docs/APP.md).

## The idea

**The case stands in a dark room, and it is the lamp.** The left half is this PC's
own case, a real object: it has depth, it turns, its fans go round, and nothing
lights it but its own LEDs and screens. The right half is what you work with: a
solid sheet standing in the same room, close enough to catch some of that light on
its edge. You never choose a colour from a list of settings and wonder: you see it
on the thing it is for, before you choose it.

- **The stage is always dark**, also on a light desktop. LEDs only look like
  LEDs in a dark room. It takes a trace of the desktop's hue.
- **Colour belongs to the case.** The window's own colours come from the Omarchy
  theme (`web/src/core/palette.ts`). Its accent marks one thing: what is primary, chosen
  or on. A pink case never tints a button.
- **Looking changes nothing.** The drawing shows the theme you look at, and what the
  pointer rests on. The one filled button on the stage, *Put on the case*, is what
  changes the real one.
- **One light language.** What stands for light is drawn as light, everywhere: LEDs in
  a dark channel that takes on their colour (`Strip`), a disc of LEDs for every colour
  there is. An LED has exactly the colour it stands for. The channels are dark on a
  light desktop too. Nothing else on the page glows.
- **Say it once, in plain words.** No line above a title, no card inside a card,
  no command line where a button will do.

## Colors

Made from the desktop's theme, each checked for contrast (`readable`: at least
4.6 to 1 for words, also on a raised surface).

| Name | For |
| --- | --- |
| `--bg`, `--raised`, `--pop`, `--hover` | the page, a button or tile, a menu or dialog, the pointer over something |
| `--pick` | what the pointer or the arrow keys are at in a menu or a list on `--pop` |
| `--field`, `--well` | where you write; a groove, such as behind a row of choices |
| `--ink`, `--dim` | words; labels, hints and what is off |
| `--line`, `--line-2` | edges; stronger edges and the track of a slider |
| `--accent`, `--on-accent`, `--accent-ink`, `--accent-soft` | the filled button and switch, words on it, a link, a chosen row |
| `--warn`, `--danger` | what needs care; what failed, and Delete |
| `--s-…` | the same for the stage, which stays dark |

## Typography

Hanken Grotesk, in the app itself (no request leaves the PC for it). 28 for the
theme's name on the stage, 20 for the page, 17 for a section, 14 for names,
controls and sentences, 13 for a hint beside them, 12 for a caption. Figures line
up. Sentence case everywhere.

## Room

- The stage takes 45 parts and the pane 55. Under 900 px the case goes on
  top of the pane.
- A page of sections has two columns from 1060 px of pane, and one below that. A list
  that is read across, such as the times of the day, keeps the whole width.
- 28 px at the sides of the pane, one left edge for everything in it. A row that
  opens bleeds past that edge, so its words stay on it.
- Space separates sections; a line only separates rows of one list.
- Corners: 7 for a button or field, 10 to 12 for a tile or menu, 16 for a dialog, 20
  where the sheet stands beside the case.

## Components

- **Buttons**: one filled button per view, stage and pane together, the rest quiet:
  raised, or a word that gets its plate under the pointer. An icon alone only where
  its meaning is common, and always with a tip. What takes something away has a red
  button of its own, and *Cancel* has the focus there. A main button with nothing to do
  looks like a quiet one until there is.
- **Saving** is in reach wherever a theme can be changed: the editor, a screen's
  page and the talk all say what isn't saved yet, with *Undo* and *Save*.
- **The way back** is where the change was, in the line under the case: *Back to …* for a
  minute after another theme went on, whoever put it there, and *Undo* for twelve seconds
  after something was deleted or given to a time of the day. It brings back everything that
  changed with it, not only what is seen.
- **The theme on the case** has *Edit* in the place of *Put on the case*. To send it again
  is a repair, and in the menu.
- **What is refused says why**, where it was asked for, with a button for the way that does
  work. A key that does nothing is a fault.
- **Gallery card**: the theme's own screens and lights as they look on the case,
  then its name, and its colours beside that when there is a picture above. Its actions
  come with the pointer or the keyboard.
- **A part's row** says what its light does and shows its colours; it opens in
  place. Clicking the part in the drawing opens the same row.
- **Moving light** is chosen from strips that move, not from names, and variations from
  strips in their colours. The case wears the one you rest on. Where it is one setting
  among others, the strips are in a menu.
- **The colour wheel** has the three colours as knobs, the main one largest and one that
  follows it smallest, joined by a line so that their relation is a shape. LEDs near a
  knob are lit; the rest stay dim, each hue as easy to see as the next, so that every
  colour can be aimed for and the wheel never shouts over the case. Beside it is a run
  of LEDs for each of the three, which opens. When no part follows them there is no wheel:
  a sentence says so, with the button that lets the parts follow, and *Parts* comes first.
  That order stays while the theme is open.
- **The day band** is a whole day, a quarter of an hour per LED, each in the colours of the
  theme that is on then. It begins at noon, or at the nearest hour that cuts through none of
  the times, so that a night lies in one piece. What the day theme has is without an
  outline. Where two times meet there is one handle, not two to miss. A time that is off is a
  faint outline that can't be dragged. Only the end that is held says its hour.
  An end that follows the sun says its rule too, and only then a small sun over the band shows
  where it rises and sets.
- **The times of the day** are rows in the order of the band. Closed, a row has what is
  changed often: the theme and the switch. It opens for the rest, one at a time. Its small
  line says what will really happen: where another time cuts it short, that hour. An end is
  a field for the clock or a button for the sun, never both; a choice that depends on the
  sun shows today's hour beside it. The day
  theme is the last row, without a switch: it has the hours no other row has.
- **A list of themes** is the same everywhere: strips and names, a field to search in, and
  the case wears the one rested on or found. Choosing for the hours it is now puts it on.
- **The finder** (Ctrl K) lies over the page and never over the case, which wears what is
  found. Nothing in it is chosen until a letter, an arrow or the pointer does: Enter alone
  must not turn the lights off.
- **The talk with an agent** has no frame of its own. Your words sit in a soft
  bubble, its words are plain text, what it did is one quiet line, and an offer
  is one row with one button. The place to write in stays at the bottom, with the
  draft's name and *Undo*, *Discard* and *Save* just above it.
- **Errors** say what happened and what to do, where it happened, and stay until
  they are seen. What will come right by itself (a busy engine, a server that starts
  again) is not one: it is tried again, and only said when somebody waits for it.
- **A field that can't take what was written** keeps it, and says how to write it.

## Motion

It explains a change, and is short: 0.12 to 0.28 s for controls and pages, under
a second for light.

- **Light travels.** Another theme comes in as a wave from the side where you chose
  it. While a theme goes on the real case, quiet rings run through the drawing, and a
  bright one when it is there; an agent at work sends one for each thing it did.
- **What is chosen glides** (`Glide`): the ring on a tile or card, the line under a
  tab, the plate of a segment. Moved with the arrow keys it is there at once.
- **A page comes in from the side it lies on**, along the tabs or further in. The tabs
  themselves stay where they are. A list that gets shorter closes up; nothing flies
  across its neighbours (`useSettle`).
- **The case answers the hand**: it leans a little towards the pointer, turns when
  dragged, gets heavier past its end, and keeps the speed it had when let go. A part
  that is opened stays lit while the rest goes dark for a moment.
- **Resting on a choice** shows it after 0.13 s, so that passing over does nothing.
- Hovering never moves a neighbour. Words that come and go have a line kept for them.
- Only what is on screen and has something to show moves, on one clock.
- With reduced motion the case and its fans hold still, light changes without a wave, and
  everything else is there at once.

## The drawing

- LEDs in their real number and order, drawn with the maths that also draws them
  on the devices.
- In depth (`stage/room`): all the light there is comes from the LEDs and the screens,
  blurred to three widths and thrown on every surface by where it faces, on the floor
  too. Bright light keeps its hue instead of turning white. Behind the words at the top
  and the bottom the room is kept quiet enough to read them.
- Flat (`paint.ts`): a core, a glow close by, and what the metal throws back. The
  strands of a cable lie so close that their glow is turned down, or they would all
  look white.
- Dim colours are lifted a little, their hue kept: an LED at a third of its power is
  still a bright spot in a dark case.
- The screens play the theme's own media. A theme without any leaves what the
  case's screens show now.
