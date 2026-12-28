import { Strip } from '@app/ui/Strip'
import * as Effects from '@js/Effects.js'
import { ArrowUpRight, Check, Copy, GithubLogo, ImageSquare } from '@phosphor-icons/react'
import { useCallback, useEffect, useMemo, useRef, useState, type CSSProperties } from 'react'
import { Desk } from './parts/Desk'
import { Room, Scene, useAlong, useSeen, useStage, Wall } from './parts/stage'
import { Choices, type Choice } from './parts/Swatches'
import { Switch } from './parts/Switch'
import { artOf, artOfDesk, moving, OMARCHY, own, viewOf, viewOfDesk } from './room/looks'
import type { Pose, Way, Wear } from './room/stage'

const HUB = 'https://github.com/nocstah/lumenaire'
const doc = (f: string) => `${HUB}/blob/main/docs/${f}.md`
/** At the top of a small window, to one side, so that the window behind it is seen. */
const top = (s: number, yaw = -.12, more: Partial<Pose> = {}): Pose => ({ x: .64, y: .255, s, yaw, pitch: .08, win: 40, ...more })
/** The colour a look gives a small window, where the words are not painted on the wall. */
const tint = ([a, b = a]: string[]) => `color-mix(in oklab, #${a} 74%, #${b})`
const still = (id: string): Wear => ({ look: own(id).look, art: artOf(id), view: viewOf(id), tint: tint(own(id).leds) })

const ease = (t: number) => { const x = Math.max(0, Math.min(1, t)); return x * x * (3 - 2 * x) }
/** A way of the eye by its places, each at its moment; from one to the next it starts and ends softly, and goes straight at `fix`. */
const by = (fix: [number, number], ...at: [number, Pose][]): Way => (t) => {
  const i = Math.max(1, at.findIndex(([m]) => m >= t)), [[m, a], [n, b]] = [at[i - 1], at[i]], k = ease((t - m) / (n - m)), mix = (p = 0, q = 0) => p + (q - p) * k, s = Math.exp(mix(Math.log(a.s), Math.log(b.s)))
  const to = (p = 0, q = 0, f: number) => f + mix((p - f) * a.s, (q - f) * b.s) / s
  return { x: mix(a.x, b.x), y: mix(a.y, b.y), s, yaw: mix(a.yaw, b.yaw), pitch: mix(a.pitch, b.pitch), px: to(a.px, b.px, fix[0]), py: to(a.py, b.py, fix[1]), win: mix(a.win, b.win), near: mix(a.near ?? 1, b.near ?? 1), hush: mix(a.hush, b.hush), books: mix(a.books, b.books), plant: mix(a.plant ?? 1, b.plant ?? 1), fix }
}

// ---- 1: the room
const THEMES = ['sakura-moonrise', 'red-cathedral', 'tiger-river', 'aurora', 'ember', 'glacier']
const THEME_CHOICES: Choice[] = THEMES.map((id) => { const o = own(id); return { id, name: o.name, light: { colors: o.leds.slice(0, 3) } } })
const HERO: [Pose, Pose] = [{ x: .785, y: .58, s: .60, yaw: -.30, pitch: .07, win: 150 }, { x: .64, y: .255, s: .70, yaw: -.16, pitch: .07, win: 40 }]
function Hero({ theme, onTheme }: { theme: string; onTheme: (id: string) => void }) {
  return (
    <Scene id="hero" label="hero-h" wide={HERO[0]} narrow={HERO[1]} wear={useMemo(() => still(theme), [theme])} className="hero">
      <div className="hero-say">
        <Wall as="h1" id="hero-h">Your PC is the best lamp in the room.</Wall>
        <p className="lead">Lumenaire is an app for Omarchy. It themes every light and screen in your case, and keeps them in step with your desktop.</p>
        <p className="go"><a className="button" href="#install">Install Lumenaire</a><a className="link" href={HUB}><GithubLogo weight="fill" aria-hidden />GitHub</a></p>
      </div>
      <div className="spot" data-spot />
      <Choices label="Try a theme on the case" all={THEME_CHOICES} value={theme} onChange={onTheme} className="shelf" />
    </Scene>
  )
}

// ---- 2: the desktop
const DESKTOP: [Pose, Pose] = [{ x: .82, y: .70, s: .475, yaw: -.22, pitch: .08, win: 130 }, top(.70, -.3)]
function Desktop() {
  const s = useStage(), here = useSeen((x) => x.active === 'desktop', false), [id, setId] = useState('tokyo-night'), [held, hold] = useState(false), o = OMARCHY.find((x) => x.id === id)!
  // It goes through a few by itself until you choose.
  useEffect(() => {
    if (!here || held || s?.quiet) return
    const tour = ['tokyo-night', 'gruvbox', 'catppuccin-latte', 'nord', 'retro-82', 'everforest', 'hackerman', 'rose-pine'], t = setInterval(() => setId((was) => tour[(tour.indexOf(was) + 1) % tour.length]), 3400)
    return () => clearInterval(t)
  }, [here, held, s])
  return (
    <Scene id="desktop" label="desktop-h" wide={DESKTOP[0]} narrow={DESKTOP[1]} wear={useMemo(() => ({ look: o.look, art: artOfDesk(o), view: viewOfDesk(o), tint: tint(o.leds) }), [o])}>
      <Wall id="desktop-h">Change your desktop. The case follows.</Wall>
      <div className="desk-side"><Desk c={o.desk} name={o.name} id={o.id} light={o.light} /></div>
      <ul className="names" aria-label="Omarchy's themes">
        {OMARCHY.map((x) => <li key={x.id}><button type="button" aria-pressed={x.id === id} onClick={() => { hold(true); setId(x.id); s?.light(true) }}>{x.name}</button></li>)}
      </ul>
      <div className="after">
        <p>Switch themes in Omarchy, and the lights and screens follow by themselves. The look is made from the theme’s own colours, so all of these work, and so does the one you wrote yourself.</p>
        <figure className="pair" style={{ '--a': `#${o.desk.accent}`, '--b': `#${o.leds[0]}` } as CSSProperties}>
          <span><i />#{o.desk.accent}<small>on your monitor</small></span><span><i />#{o.leds[0]}<small>on the LEDs</small></span>
          <figcaption>An LED is no monitor: a soft colour comes out almost white. So each one is mixed again for LEDs.</figcaption>
        </figure>
      </div>
    </Scene>
  )
}

// ---- 3: moving light
const EFFECTS = [
  { id: 'aurora', theme: 'aurora', period: 26, floor: .4, name: 'Aurora', text: 'Slow curtains of colour cross, brighten and fade.' },
  { id: 'ember', theme: 'banked-fire', period: 16, floor: .3, name: 'Ember', text: 'Every spot glows and dims on its own, like coals.' },
  { id: 'rain', theme: 'rainy-night', period: 14, floor: .2, name: 'Rain', text: 'Soft drops light up on a dim base, and fade.' },
  { id: 'sea', theme: 'quiet-water', period: 20, floor: .3, name: 'Sea', text: 'Waves roll through each other, trough to crest.' },
  { id: 'breathe', theme: 'glacier', period: 12, floor: .35, name: 'Breathe', text: 'The light breathes, and changes colour at each low point.' },
  { id: 'drift', theme: 'sakura-moonrise', period: 24, floor: 1, name: 'Drift', text: 'The colours slide slowly along every light.' },
]
const light = (e: (typeof EFFECTS)[number]) => ({ effect: e.id, colors: own(e.theme).leds, period: e.period, floor: e.floor, spread: .5 })
const EFFECT_CHOICES: Choice[] = EFFECTS.map((e) => ({ id: e.id, name: e.name, light: light(e) }))
const MOVING: [Pose, Pose] = [{ x: .205, y: .60, s: .60, yaw: .30, pitch: .07, win: -230, books: 1, plant: 0 }, top(.70, -.2)]
/** Down to the cables, along them to the pump, and back. */
const GLIDE = by([118, -112], [0, MOVING[0]], [.12, { ...MOVING[0], hush: .5 }], [.42, { x: .25, y: .5, s: 2.5, yaw: .66, pitch: .17, px: 118, py: -112, win: -230, near: .40, hush: .97, books: 1, plant: 0 }], [.72, { x: .25, y: .52, s: 2.0, yaw: .10, pitch: .02, px: -170, py: -110, win: -230, near: .40, hush: .97, books: 1, plant: 0 }], [.93, { ...MOVING[0], yaw: .24, hush: .9 }], [1, { ...MOVING[0], yaw: .24 }])
function Moving() {
  const [id, setId] = useState('aurora'), e = EFFECTS.find((x) => x.id === id)!
  return (
    <Scene id="moving" label="moving-h" wide={MOVING[0]} narrow={MOVING[1]} way={GLIDE} className="right" wear={useMemo(() => ({ look: moving(e.theme, own(e.theme).leds, { name: e.id, period: e.period, floor: e.floor, spread: .5 }), art: artOf(e.theme), view: viewOf(e.theme), tint: tint(own(e.theme).leds) }), [e])}>
      <Wall id="moving-h">Light that takes its time.</Wall>
      <p className="lead">Six ways to move, all of them slow. One light runs through the whole case, fans and cables and all, and nothing ever flashes.</p>
      <Choices label="Moving light" all={EFFECT_CHOICES} value={id} onChange={setId} className="runs" n={48}>
        {(c) => <span className="run-name"><b>{c.name}</b> {EFFECTS.find((x) => x.id === c.id)!.text}</span>}
      </Choices>
    </Scene>
  )
}

// ---- 4: asking
const ASKED = [
  { id: 'rainy-night', say: 'a rainy night in Tokyo', got: 'Street-lamp blue with one pink sign in it. Drops light up here and there on every fan and cable, and fade.' },
  { id: 'banked-fire', say: 'the last hour of a campfire', got: 'Deep orange over red. Each spot glows and dims by itself, and the screens show the coals.' },
  { id: 'quiet-water', say: 'calmer, and nothing pink', got: 'Two blues with green on the crests, rolling slowly through each other. The screens go still with it.' },
  { id: 'sakura-moonrise', say: 'spring, just after the moon came up', got: 'Rose on the inside of the fans, violet round them, and petals falling across all seven screens.' },
]
const ASK: [Pose, Pose] = [{ x: .795, y: .59, s: .60, yaw: -.24, pitch: .07, win: 90 }, top(.70, -.16)]
function Ask() {
  const s = useStage(), [id, setId] = useState('rainy-night'), a = ASKED.find((x) => x.id === id)!
  return (
    <Scene id="ask" label="ask-h" wide={ASK[0]} narrow={ASK[1]} wear={useMemo(() => still(id), [id])}>
      <Wall id="ask-h">Or just say what you want.</Wall>
      <ul className="asked">
        {ASKED.map((x) => (
          <li key={x.id} className={x.id === id ? 'on' : ''}>
            <button type="button" aria-expanded={x.id === id} onClick={() => { setId(x.id); s?.light(true); s?.pulse() }}>“{x.say}”</button>
            <div className="got"><p>{x.got}</p></div>
          </li>
        ))}
      </ul>
      <p className="note" key={a.id}>These four are played back. In the app, the agent you already have answers, Claude Code or Codex. It works on a draft, and nothing reaches the case until you say so.</p>
    </Scene>
  )
}

// ---- 5: the screens
const GLASS: [Pose, Pose] = [{ x: .70, y: .5, s: 1.0, yaw: -.24, pitch: .11, px: 0, py: 100, win: 430 }, top(1.3, -.2, { px: 0, py: 170, x: .56 })]
const NIGHT: [Pose, Pose] = [{ x: .80, y: .53, s: .52, yaw: -.18, pitch: .08, win: -20, books: 1 }, top(.70, -.12)]
/** Into the pump's screen until there is only its picture, and out again by the window, which shows the same place. */
const PUMP: Pose = { x: .5, y: .5, s: 7.6, yaw: 0, pitch: 0, px: -183, py: -159, win: 430, near: .42 }, PANE: Pose = { x: .5, y: .5, s: 1.32, yaw: 0, pitch: 0, px: -1500, py: -425, win: -1500 }
const CUT = .47, IN = by([-183, -159], [0, GLASS[0]], [.12, GLASS[0]], [.42, PUMP], [CUT, PUMP]), OUT = by([-1500, -425], [CUT, PANE], [.70, PANE], [1, NIGHT[0]])
const FLY: Way = (t) => ({ ...(t < CUT ? IN : OUT)(t), cut: t < CUT ? 0 : 1, into: ease((t - .36) / .07) * (1 - ease((t - .62) / .09)), wide: ease((t - CUT) / .17) })
function Glass({ theme }: { theme: string }) {
  const s = useStage(), pick = useRef<HTMLInputElement>(null), [mine, setMine] = useState(false), [over, setOver] = useState(false), [no, setNo] = useState('')
  const [away, setAway] = useState(false); useAlong('screens', (t) => setAway(t > .27))
  const take = useCallback((f: File | null | undefined) => {
    if (!f || !s) return
    const video = f.type.startsWith('video/')
    if (!video && !f.type.startsWith('image/')) { setNo('That is no picture or video. A JPG, PNG, WebP or MP4 will do.'); return }
    setNo(''); const src = URL.createObjectURL(f)
    for (const r of ['screen.main', 'screen.pump', 'screen.fan1', 'screen.fan2', 'screen.fan3', 'screen.fan4', 'screen.fan5']) s.screens.mine(r, src, video)
    setMine(true); s.light(true)
  }, [s])
  return (
    <Scene id="screens" label="screens-h" wide={GLASS[0]} narrow={GLASS[1]} way={FLY} wear={useMemo(() => still(theme), [theme])} className="glass">
      <div onDragOver={(e) => { e.preventDefault(); setOver(true) }} onDragLeave={() => setOver(false)} onDrop={(e) => { e.preventDefault(); setOver(false); take(e.dataTransfer.files[0]) }} className={`drop ${over ? 'over' : ''}`} inert={away}>
        <Wall id="screens-h">The screens join in.</Wall>
        <p className="lead">On the fans, the pump and the long 8.8-inch one: a picture or a video from the theme, cropped to the shape of each screen, or a clock and your temperatures.</p>
        {s?.deep !== false && <>
          <p className="go">
            <button type="button" className="button quiet" onClick={() => pick.current?.click()}><ImageSquare aria-hidden />{mine ? 'Another picture' : 'Put your own picture on them'}</button>
            {mine && <button type="button" className="link" onClick={() => { s?.screens.back(); s?.again(); setMine(false); setNo('') }}>Take it off</button>}
          </p>
          <p className="note" role="status">{no || <><span className="can-drop">Or drop one here. </span>It stays in your browser.</>}</p>
          <input ref={pick} type="file" accept="image/*,video/*" hidden onChange={(e) => { take(e.target.files?.[0]); e.target.value = '' }} />
        </>}
      </div>
    </Scene>
  )
}

// ---- 6: the night
const QUARTERS = 96, clock = (q: number) => { const m = ((q * 15 + 720) % 1440); return `${String(Math.floor(m / 60)).padStart(2, '0')}:${String(m % 60).padStart(2, '0')}` }
/** The night theme's hours, in quarters after noon: 23:00 to 07:00, the hours the README has too. */
const FROM = 44, TO = 76
function Night({ theme }: { theme: string }) {
  const s = useStage(), [q, setQ] = useState(30), at = useRef<HTMLDivElement>(null), night = q >= FROM && q < TO
  useEffect(() => {
    const e = at.current?.closest<HTMLElement>('.scene')
    if (!e || !s) return
    // On a large window the hours go by as you scroll.
    const read = () => { if (s.narrow) return; const r = e.getBoundingClientRect(), room = r.height - innerHeight; if (room > 80 && r.top < innerHeight * .4 && r.bottom > innerHeight * .4) setQ(Math.max(0, Math.min(QUARTERS - 1, Math.round(4 + (Math.max(0, Math.min(1, -r.top / room))) * 86)))) }
    read(); addEventListener('scroll', read, { passive: true })
    return () => removeEventListener('scroll', read)
  }, [s])
  const slide = (n: number) => {
    const e = at.current!.closest<HTMLElement>('.scene')!, r = e.getBoundingClientRect(), room = r.height - innerHeight
    if (s && !s.narrow && room > 80) scrollTo({ top: r.top + scrollY + ((n - 4) / 86) * room, behavior: 'instant' })
    setQ(n)
  }
  const wear = useMemo<Wear>(() => ({ ...still(night ? 'deep-night' : theme), clock: (q * 15 + 720) % 1440 }), [night, theme, q])
  const row = useMemo(() => { const run = (n: number): string[] => Effects.gradient(own(theme).leds, n, false); return [...run(FROM), ...Array<string>(TO - FROM).fill('161c6e'), ...run(QUARTERS - TO)] }, [theme])
  return (
    <Scene id="night" label="night-h" wide={NIGHT[0]} narrow={NIGHT[1]} wear={wear} className="night">
      <Wall id="night-h">It knows when to be quiet.</Wall>
      <p className="lead">Give the night a theme of its own. At eleven the case sinks to a deep blue, at seven it is back, and you never touch it.</p>
      <div className="hours" ref={at} data-solid>
        <output htmlFor="hour" className="hour">{clock(q)}</output>
        <div className="band"><Strip light={{ colors: [], row }} n={QUARTERS} lit /><input id="hour" type="range" min={0} max={QUARTERS - 1} value={q} aria-label="Time of day" aria-valuetext={`${clock(q)}, ${night ? 'the night theme' : 'the day theme'}`} onChange={(e) => slide(Number(e.target.value))} /><i style={{ left: `${((q + .5) / QUARTERS) * 100}%` }} /></div>
        <p className="ticks" aria-hidden>{['12:00', '18:00', '00:00', '06:00', '12:00'].map((t, i) => <span key={i}>{t}</span>)}</p>
      </div>
    </Scene>
  )
}

// ---- 7: what it reaches
const PARTS = [
  { name: 'Fans', text: 'Lian Li wireless: UNI FAN TL, SL and SL-INF', roles: ['fans.side', 'fans.bottom', 'fans.top'] },
  { name: 'Cables', text: 'Strimer Plus Wireless, strand by strand', roles: ['strimer.atx24', 'strimer.gpu'] },
  { name: 'Pump', text: 'the ring and the screen of HydroShift and Galahad coolers', roles: ['pump.ring', 'screen.pump'] },
  { name: 'Screens', text: 'TL fan screens, and the 8.8-inch Universal Screen with its ring', roles: ['screen.main.ring', 'screen.main'] },
  { name: 'Graphics card, motherboard, memory', text: 'whatever OpenRGB can drive on your PC', roles: ['gpu', 'board', 'board.argb', 'ram'] },
]
const REACH: [Pose, Pose] = [{ x: .205, y: .60, s: .58, yaw: .28, pitch: .08, win: -250, books: 1, plant: 0 }, top(.70, -.12)]
/** Round to the side as it comes apart, and back. */
const ROUND = by([0, 0], [0, REACH[0]], [.16, { x: .25, y: .60, s: .58, yaw: .62, pitch: .18, win: -330, near: .85, hush: .4, books: 1, plant: 0 }], [.84, { x: .25, y: .60, s: .58, yaw: .48, pitch: .16, win: -260, near: .85, hush: .4, books: 1, plant: 0 }], [1, REACH[0]])
function Reach({ theme }: { theme: string }) {
  // It comes apart as you read on, and each part gets its turn; the one that you point at goes first.
  const [mine, setI] = useState(-1), [turn, setTurn] = useState(-1), [apart, setApart] = useState(0), i = mine >= 0 ? mine : turn, roles = i < 0 ? null : PARTS[i].roles
  useAlong('reach', (t) => { setApart(t > .05 && t < .88 ? 1 : 0); setTurn(t > .14 && t < .84 ? Math.min(PARTS.length - 1, Math.floor(((t - .14) / .70) * PARTS.length)) : -1) })
  return (
    <Scene id="reach" label="reach-h" wide={REACH[0]} narrow={REACH[1]} way={ROUND} className="right" wear={useMemo(() => ({ ...still(theme), spot: roles, apart: apart || (roles ? 1 : 0) }), [theme, roles, apart])}>
      <Wall id="reach-h">One theme for all of it.</Wall>
      <p className="lead">Lian Li gear answers through <a href="https://github.com/sgtaziz/lian-li-linux">lian-li-linux</a>, everything else through <a href="https://openrgb.org">OpenRGB</a>. You need only the one your PC has parts for.</p>
      <ul className="parts" onPointerLeave={() => setI(-1)}>
        {PARTS.map((p, n) => <li key={p.name}><button type="button" aria-pressed={n === i} onPointerEnter={(e) => { if (e.pointerType === 'mouse') setI(n) }} onFocus={() => setI(n)} onBlur={() => setI(-1)} onClick={() => setI(n)}><b>{p.name}</b><span>{p.text}</span></button></li>)}
      </ul>
    </Scene>
  )
}

// ---- 8: having it
const LINES = ['git clone https://github.com/nocstah/lumenaire ~/.local/share/lumenaire', '~/.local/share/lumenaire/bin/lumenaire install --all']
const HAVE: [Pose, Pose] = [{ x: .825, y: .61, s: .54, yaw: -.36, pitch: .09, win: 270 }, top(.70, -.3)]
function Install({ theme }: { theme: string }) {
  const [done, setDone] = useState(false)
  const copy = () => { void navigator.clipboard.writeText(LINES.join('\n')).then(() => { setDone(true); setTimeout(() => setDone(false), 2200) }).catch(() => {}) }
  return (
    <Scene id="install" label="install-h" wide={HAVE[0]} narrow={HAVE[1]} wear={useMemo(() => still(theme), [theme])} className="have">
      <Wall id="install-h">Put it on your PC.</Wall>
      <div className="lines" data-solid>
        <pre tabIndex={0} aria-label="Commands to install Lumenaire"><code>{LINES.map((l) => <span key={l}>{l}{'\n'}</span>)}</code></pre>
        <button type="button" onClick={copy}>{done ? <Check aria-hidden /> : <Copy aria-hidden />}{done ? 'Copied' : 'Copy'}</button>
      </div>
      <p className="lead">It checks what your PC has and says what is missing. Then open Lumenaire from the launcher and press <b>Detect hardware</b>.</p>
      <dl>
        <div><dt>Made for</dt><dd>Omarchy 4. The app runs on any Linux desktop with systemd.</dd></div>
        <div><dt>Keeps to itself</dt><dd>It runs on your PC and asks for no account.</dd></div>
        <div><dt>Leaves cleanly</dt><dd><code>lumenaire uninstall</code> takes out what it put in, and nothing else.</dd></div>
        <div><dt>Free</dt><dd>MIT licence. <a href={HUB}>Read all of it</a>, or start with <a href={doc('THEMES')}>how a theme is written</a>.</dd></div>
      </dl>
    </Scene>
  )
}

// ---- 9: the end
const CLOSE: [Pose, Pose] = [{ x: .5, y: .685, s: .42, yaw: -.10, pitch: .05, win: 60, books: 1 }, top(.66, -.1)]
function Close({ theme }: { theme: string }) {
  return (
    <Scene id="close" label="close-h" wide={CLOSE[0]} narrow={CLOSE[1]} wear={useMemo(() => still(theme), [theme])} className="close">
      <Wall id="close-h">Good night.</Wall>
      <Switch className="big" words />
      <footer>
        <span>Lumenaire</span>
        <nav aria-label="More"><a href="#install">Install</a><a href={HUB}>GitHub</a><a href={`${HUB}#readme`}>Docs</a><a href="https://kaze.boraan.ai">Kaze, live wallpapers</a><a href="https://www.boraan.ai/">A Boraan project</a></nav>
      </footer>
    </Scene>
  )
}

/** The switch beside you all the way down, until the big one takes over. */
function Door() { const end = useSeen((x) => x.active === 'close', false); return <Switch className={`door ${end ? 'gone' : ''}`} /> }

export function Page() {
  const [picked, pick] = useState<string | null>(null), theme = picked ?? 'sakura-moonrise'
  // Until somebody picks one, the light goes on changing down the page. After that it is theirs.
  const or = (id: string) => picked ?? id
  return (
    <Room>
      <a className="skip" href="#install">Skip to the install</a>
      <header>
        <a className="brand" href="#hero">Lumenaire</a>
        <nav aria-label="Page"><a href="#install">Install</a><a href={HUB}>GitHub<ArrowUpRight aria-hidden /></a><a href="https://www.boraan.ai/">Boraan<ArrowUpRight aria-hidden /></a></nav>
      </header>
      <Door />
      <main>
        <Hero theme={theme} onTheme={pick} />
        <Desktop />
        <Moving />
        <Ask />
        <Glass theme={or('tiger-river')} />
        <Night theme={theme} />
        <Reach theme={or('glacier')} />
        <Install theme={or('red-cathedral')} />
        <Close theme={theme} />
      </main>
    </Room>
  )
}
