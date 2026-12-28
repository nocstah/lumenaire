// Writes the page's words into dist/index.html, after `vite build` made it and the server half of the page.
import { readFileSync, writeFileSync } from 'node:fs'
import { fileURLToPath } from 'node:url'

const at = (p) => fileURLToPath(new URL(p, import.meta.url)), file = at('../dist/index.html'), html = readFileSync(file, 'utf8')
// The app's strips ask how much movement is wanted; on paper there is none to have.
globalThis.matchMedia = () => ({ matches: false })
const { page } = await import(at('../node_modules/.page/server.js'))
if (!html.includes('<!--page-->')) throw new Error('dist/index.html has no place for the page')
writeFileSync(file, html.replace('<!--page-->', () => page()))
