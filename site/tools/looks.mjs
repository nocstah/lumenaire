// node looks.mjs <views> <omarchy themes>: the lights of each view, as the drawing takes them, into src/data/looks.json.
import { readdirSync, readFileSync, writeFileSync } from 'node:fs'
import { fileURLToPath } from 'node:url'
import { createServer } from 'vite'

const [views, themes] = process.argv.slice(2), root = fileURLToPath(new URL('..', import.meta.url))
const vite = await createServer({ root, server: { middlewareMode: true }, appType: 'custom', optimizeDeps: { noDiscovery: true } })
const { Parts } = await vite.ssrLoadModule(fileURLToPath(new URL('../../app/web/src/core/parts.ts', import.meta.url)))
const { lookOf } = await vite.ssrLoadModule('@stage/look.ts')
const { planCase } = await vite.ssrLoadModule('@stage/plan.ts')
const read = (p) => JSON.parse(readFileSync(p, 'utf8')), json = (n) => read(new URL(`../../tests/fixtures/${n}.json`, import.meta.url))

const title = (s) => s.split('-').map((w) => w[0].toUpperCase() + w.slice(1)).join(' ')
const tidy = (look) => Object.fromEntries(Object.entries(look).map(([r, v]) => [r, { ...v, glows: v.glows.map((g) => Object.fromEntries(Object.entries(g).filter(([, x]) => x !== undefined))) }]))
const omarchy = [], own = []
let roles = null
for (const f of readdirSync(views).filter((x) => x.endsWith('.json')).sort()) {
  const v = read(`${views}/${f}`), p = new Parts({ editor: {} }, v, v.theme, false, {}), look = tidy(lookOf(p))
  roles ??= v.roles.map(({ role, kind, label }) => ({ role, kind, label }))
  const leds = ['primary', 'secondary', 'accent'].map((k) => v.palette[k].value)
  if (!v.name.startsWith('omarchy-')) { own.push({ id: v.name, name: title(v.name), leds, look }); continue }
  const id = v.name.slice(8), toml = readFileSync(`${themes}/${id}/colors.toml`, 'utf8')
  const c = Object.fromEntries([...toml.matchAll(/^(\w+)\s*=\s*"#?([0-9a-fA-F]{6})"/gm)].map((m) => [m[1], m[2].toLowerCase()]))
  const pick = (...k) => c[k.find((x) => c[x])] ?? '888888'
  omarchy.push({ id, name: title(id), light: /^mode\s*=\s*"light"/m.test(toml), leds, look,
    desk: { bg: pick('background'), up: pick('lighter_background', 'selection', 'background'), line: pick('muted', 'dark_foreground'), ink: pick('foreground'), dim: pick('dark_foreground', 'muted'), accent: pick('accent'), red: pick('red'), green: pick('green'), yellow: pick('yellow'), blue: pick('blue'), magenta: pick('magenta'), cyan: pick('cyan') } })
}
const screens = json('screens.sakura'), map = { screens: screens.screens.map(({ role, kind, shape }) => ({ role, kind, shape })), map: { groups: screens.map.groups.map(({ group, place, roles: r }) => ({ group, place, roles: r })) } }
const plan = planCase(roles, map)
writeFileSync(`${root}/src/data/looks.json`, `${JSON.stringify({ roles, screens: map, own, omarchy })}\n`)
console.log(`${omarchy.length} of Omarchy's themes, ${own.length} of ours; the case is ${plan.w} by ${plan.h}, with ${plan.lines.reduce((a, l) => a + l.n, 0)} LEDs`)
await vite.close()
