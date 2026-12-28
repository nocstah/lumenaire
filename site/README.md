# The website

lumenaire.boraan.ai: one page, one dark room, and one case that lights it.

```bash
make site           # http://127.0.0.1:5194/, with live reload
make site-build     # site/dist
```

## The idea

The app's own rule, made into a page: **the case stands in a dark room, and it is the
lamp.** The headings are painted on the wall behind the case, and what lights them is the
case. Beside the case is a tall window with the world of the theme outside, dim enough
that the case stays the lamp, and a cat on its sill. The other things in the room are
dark, and only show where light catches them.
The switch on the wall works: turn it off and the page goes dark, until you read on.

- **It is the real thing.** The case, its LEDs and the moving light are the app's own code
  (`app/web/src/stage`, `js/Effects.js`), imported, not copied. A change there shows here.
- **The looks are the engine's.** `src/data/looks.json` is what `lumenaire` makes of
  Omarchy's own themes and of the themes in `tools/themes/`. Make it again with
  `tools/looks.sh`, which runs the engine in a scratch home, away from your case.
- **The page is one move of the eye.** It glides along the cables, flies into the pump's
  screen and comes out of the window, which shows the same place, and goes round the case
  as it comes apart. It follows your scrolling, both ways, and never runs by itself.
- **Claims are facts from the README**, and what is played back says so (the four answers
  of the agent). The case is a drawing, with the parts of a real one.

## Where what is

| Path | What |
| --- | --- |
| `src/Page.tsx` | the page: every section, its words, where the case stands and what it wears |
| `src/room/stage.ts` | the one case: brings the eye from section to section and along its ways, the cut through the screen, the switch, how much it may cost |
| `src/room/scene.ts` | what the site adds to the app's room: the plaster, the paint, the sun by the window |
| `src/room/window.ts` | the window: a picture far behind it, rain on the glass, petals, embers and snow, the sky by the clock |
| `src/room/air.ts` | haze that takes the light of the case, and dust |
| `src/room/things.ts` | the plant, the books, the window sill and the cat on it, which looks round when you turn the light off |
| `src/room/apart.ts` | the case taken apart: how far each part comes out |
| `src/room/words.ts` | a heading of the page as paint on the wall |
| `src/room/art.ts`, `screens.ts` | what the seven screens play |
| `src/parts/` | the switch, the strips to choose from, the drawn desktop |
| `public/art/` | three of Kaze's own paintings (Sakura Moonrise, Red Cathedral, Tiger River), cut to the shape of the screens |
| `public/views/` | ten more of Kaze's paintings, for the window |
| `public/share.jpg`, `room.webp` | screenshots of this page: for links to it, and for a browser without script |
| `tools/page.mjs` | writes the words into `dist/index.html` |

## Rules

- Every heading is a real one. The paint lies where the page has put it, so it wraps,
  scales and is read aloud like any other.
- A window under 900 px wide keeps the case at the top and lets the words go by under it.
  There the headings are not painted: they take a tint of the look's light (`--glow`),
  which also falls a little way below the case.
- On a larger window a section is as high as the window and stands still for a while, so
  everything in it has to fit: look at 1024x768 and 1280x720 after a change.
- The light changes from section to section until somebody picks a theme. Then it is theirs
  all the way down. Picking a light turns the lights on.
- Without WebGL 2 the app's flat drawing stands in; without script a picture does. With
  reduced motion everything holds still: no flights, and those sections are as short as
  the others. In a small window and in the flat drawing there are no flights either.
- **Nothing stands before the window**: from left to right it is words, window, case (or
  window, case, words). Its place follows from where the eye is (`beside` in `window.ts`),
  with room for the lean of the pointer, so the case never covers it. A wide page gets a
  wider window, a small one a lower one. `at` in `looks.ts` is what of a painting is in
  its middle: a tall window shows about a third of the width.
- What falls outside is few and far between: some petals that turn as they come down, not
  a shower. The same goes for snow, sparks, rain and the dust in the room.
- What is outside must never outshine the case: each view has a `gain` in `looks.ts`. When
  the case fills the page behind words, that side goes dark (`hush`).
- `pump` in `looks.ts` is the piece of a view that the pump's screen shows. The flight
  through the screen lines up by it; without one the pictures only fade over.
- It asks no other server for anything, and a picture you put on the screens stays in
  your browser. `vercel.json` holds the page to that.
- `public/art/`, `public/views/` and the pictures made with them are not under this
  repository's MIT licence. They are Kaze's theme artwork and stay its author's.
- Colours: `--bg` the dark, `--ink` words, `--dim` lesser words, `--solid` what stands on
  the wall. One filled button per view. No colour of its own.

## Putting it online

Its own Vercel project with this folder as the root. The build reads `../app/web` and
`../js`, so build here and send the result:

```bash
cd site
npx vercel build --prod && npx vercel deploy --prebuilt --prod
```
