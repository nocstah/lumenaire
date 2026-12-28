import { StrictMode } from 'react'
import { renderToString } from 'react-dom/server'
import { Page } from './Page'

/** The page as text, for the build (tools/page.mjs). */
export const page = () => renderToString(<StrictMode><Page /></StrictMode>)
