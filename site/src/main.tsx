import '@fontsource-variable/hanken-grotesk/index.css'
import { StrictMode } from 'react'
import { createRoot, hydrateRoot } from 'react-dom/client'
import { Page } from './Page'
import './styles/page.css'

const root = document.getElementById('root')!, page = <StrictMode><Page /></StrictMode>
document.documentElement.classList.add('script')
// The build writes the words into the page, so that it reads before (and without) any script.
if (root.firstElementChild) hydrateRoot(root, page); else createRoot(root).render(page)
