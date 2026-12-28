import { MotionConfig } from 'motion/react'
import { StrictMode, useEffect, useLayoutEffect, useMemo, useRef } from 'react'
import { createRoot } from 'react-dom/client'
import { app, useApp } from './core/app'
import { keys } from './core/keys'
import { appColours } from './core/palette'
import { Console, StageHead } from './stage/Around'
import { Stage } from './stage/Stage'
import './styles/base.css'
import './styles/window.css'
import './styles/views.css'
import { Tooltip } from './ui/kit'
import { Ask } from './views/Ask'
import { Automatic } from './views/Automatic'
import { Editor } from './views/Editor'
import { Finder } from './views/Finder'
import { Gallery } from './views/Gallery'
import { NewTheme } from './views/NewTheme'
import { ScreenPage } from './views/Screen'
import { Safe } from './ui/Safe'
import { Asking, Keys } from './views/Shell'

const PAGES = { themes: Gallery, ask: Ask, automatic: Automatic, editor: Editor, new: NewTheme, screen: ScreenPage }

const DEPTH = { themes: 0, ask: 1, automatic: 2, new: 3, editor: 4, screen: 5 }

function Window() {
  const toml = useApp((a) => a.palette?.colors ?? '')
  const look = useMemo(() => appColours(toml), [toml])
  useLayoutEffect(() => {
    const e = document.documentElement
    for (const [k, v] of Object.entries(look.vars)) e.style.setProperty(k, v)
    e.style.colorScheme = look.light ? 'light' : 'dark'
  }, [look])
  const tone = useMemo(() => ({ ground: look.ground, edge: look.edge }), [look])
  useEffect(() => app.start(), [])
  useEffect(() => keys(app), [])
  useEffect(() => { const last = () => app.editor.last(); addEventListener('pagehide', last); return () => removeEventListener('pagehide', last) }, [])
  const page = useApp((a) => a.ui.page), Page = PAGES[page]
  // Which way it goes: along the tabs, and further in.
  const last = useRef(page), way = useRef(0)
  if (last.current !== page) { way.current = Math.sign(DEPTH[page] - DEPTH[last.current]); last.current = page }
  // The button that opened this page went with the page before it: the keyboard goes on from here.
  useEffect(() => { if (document.activeElement === document.body) document.querySelector<HTMLElement>('.pane')?.focus({ preventScroll: true }) }, [page])
  return (
    <main className="window" data-way={way.current || undefined}>
      <section className="stage" aria-label="The case"><Safe what="The top of the case" className="stage-head"><StageHead /></Safe><Safe what="The drawing" className="case-box"><Stage tone={tone} /></Safe><Safe what="This part" className="console"><Console /></Safe></section>
      <Safe what="This page" at={page} className="pane" leave={page === 'themes' ? undefined : () => app.ui.home()}><Page /></Safe>
      <Asking />
      <Keys />
      <Finder />
    </main>
  )
}
createRoot(document.getElementById('root')!).render(<StrictMode><MotionConfig reducedMotion="user"><Tooltip.Provider closeDelay={80}><Window /></Tooltip.Provider></MotionConfig></StrictMode>)
