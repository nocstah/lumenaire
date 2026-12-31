#!/usr/bin/env node
// Unit checks for the Omarchy theme's pure helpers (Format.js, contract v1.5)
// against the engine's views and every status.omarchy the fixtures draw:
//
//   tests/fixtures/omarchy.list.json    omarchy list --json
//   tests/fixtures/omarchy.status.json  omarchy status --json
//
// It checks the views' shape, the words of the main page's row (plain, never a
// path or a slug) and its tooltip, what an engine without `source` still says,
// what the page offers by day and by night, when a theme can go in an Omarchy
// theme, and how a refusal reads.
//
//   node tests/ui/omarchy-parity.mjs
//
// Any failed check prints and exits 1.
import { readFileSync, readdirSync } from 'node:fs'
import { dirname, join } from 'node:path'
import { fileURLToPath } from 'node:url'

const root = join(dirname(fileURLToPath(import.meta.url)), '..', '..')
const fixtures = join(root, 'tests', 'fixtures')
function lib(name, deps = {}) {
  const src = readFileSync(join(root, name), 'utf8').replace(/^\.pragma library\s*$/m, '').replace(/^\.import .*$/mg, '')
  const names = [...src.matchAll(/^function (\w+)\(/gm), ...src.matchAll(/^const (\w+) =/gm)].map(m => m[1])
  return new Function(...Object.keys(deps), src + '\nreturn {' + names.join(',') + '}')(...Object.values(deps))
}
const F = lib('js/Format.js', { JsonPatch: lib('js/JsonPatch.js'), Icons: lib('js/Icons.js') })
const read = name => JSON.parse(readFileSync(join(fixtures, name), 'utf8'))

let fails = 0, checks = 0
const eq = (what, got, want) => {
  checks++
  if (JSON.stringify(got) !== JSON.stringify(want)) { fails++; console.error(`FAIL ${what}: got ${JSON.stringify(got)}, want ${JSON.stringify(want)}`) }
}
const ok = (what, cond) => { checks++; if (!cond) { fails++; console.error(`FAIL ${what}`) } }

// ---- the views' shape ----------------------------------------------------------------------------
const list = read('omarchy.list.json'), detail = read('omarchy.status.json')
eq('list: v', list.v, 1)
for (const t of list.themes)
  eq(`list ${t.slug}: keys`, Object.keys(t), ['slug', 'title', 'mode', 'stock', 'current', 'source', 'theme', 'built', 'bundled', 'note'])
eq('list: one current', list.themes.filter(t => t.current).length, 1)
eq('status: keys', Object.keys(detail), ['v', 'current', 'title', 'mode', 'theme', 'source', 'built', 'paired', 'day_theme', 'active_theme', 'night',
  'bundled', 'map_entry', 'hook_installed', 'agent', 'scene'])
eq('status: bundled keys', Object.keys(detail.bundled), ['present', 'ok', 'reason'])
ok('no home folder in the views', !/\/home\//.test(JSON.stringify([list, detail])))

// ---- the row ---------------------------------------------------------------------------------------
const om = o => ({ current: 'sakura-ink-pagoda', maps_to: 'sakura-light', paired: true, generating: false, ...o })
const row = o => [F.themeName(o.current), F.omarchyCase(o), F.omarchyHow(o)]
eq('your pairing', row(om({ source: 'map' })), ['Sakura Ink Pagoda', 'Sakura Light', 'Your pairing'])
eq('comes with the theme', row(om({ source: 'bundled', maps_to: 'omarchy-sakura-ink-pagoda' })), ['Sakura Ink Pagoda', '', 'Comes with the theme'])
eq('made from its colours', row(om({ source: 'auto', maps_to: 'omarchy-sakura-ink-pagoda' })), ['Sakura Ink Pagoda', '', 'Made from its colours'])
eq('the default', row(om({ source: 'default' })), ['Sakura Ink Pagoda', 'Sakura Light', 'Your default'])
eq('nothing', row(om({ source: 'none', maps_to: null })), ['Sakura Ink Pagoda', '', 'No case theme for it'])
eq('being made', F.omarchyHow(om({ source: 'auto', generating: true })), 'Getting its look ready…')
// An engine before v1.5: no source, its mapping as far as it goes.
eq('old engine', [['explicit', 'sakura'], ['default-auto', 'omarchy-x'], ['none', null]].map(([mapping, maps_to]) => F.omarchyHow(om({ mapping, maps_to }))),
   ['Your pairing', 'Made from its colours', 'No case theme for it'])
eq('no Omarchy: no row', [null, {}, om({ current: null, source: 'none' })].map(F.omarchySource), ['', '', ''])
const other = { maps_to: 'omarchy-sakura-ink-pagoda' }
eq('the line', [om({ source: 'map' }), om({ source: 'auto', ...other }), om({ source: 'bundled', ...other }), om({ source: 'default' }), om({ source: 'none', maps_to: null }),
  om({ source: 'auto', generating: true, ...other }), om({ source: 'map', current: 'sakura', maps_to: 'sakura' }), om({ source: 'map', ...other }), null].map(F.omarchyLine),
  ['Sakura Ink Pagoda → Sakura Light · your pairing', 'Sakura Ink Pagoda · made from its colours', 'Sakura Ink Pagoda · comes with the theme',
   'Sakura Ink Pagoda → Sakura Light · your default', 'Sakura Ink Pagoda · no case theme for it', 'Sakura Ink Pagoda · getting its look ready…',
   'Sakura · your pairing', 'Sakura Ink Pagoda · your pairing', ''])

// ---- what the case has on, by day and by night -----------------------------------------------------
const day = (o, more) => ({ theme: 'sakura-light', day_theme: 'sakura-light', schedule: { enabled: true, night_theme: 'stealth', night_start: '00:00', night_end: '07:00', period: 'day', next_boundary: '2026-09-25T00:00' }, omarchy: om(o), ...more })
const night = (o, more) => { const s = day(o, { theme: 'stealth', ...more }); s.schedule = { ...s.schedule, period: 'night', next_boundary: '2026-09-25T07:00' }; return s }
const now = st => { const n = F.omarchyNow(st); return [n.on, n.again, n.offer] }
const map = { source: 'map' }
eq('day: paired and on', now(day(map)), [true, '', ''])
eq('day: another theme is on', now(day(map, { theme: 'hellfire', day_theme: 'hellfire' })), [false, '', 'hellfire'])
eq('day: the night theme picked by hand', now(day(map, { theme: 'stealth', day_theme: 'stealth' })), [false, '', 'stealth'])
eq('night: the pairing waits for the morning', now(night(map)), [false, '07:00', ''])
eq('night: another day theme is offered, never the night theme', now(night(map, { day_theme: 'hellfire' })), [false, '', 'hellfire'])
eq('night: a pick over the night theme', now(night(map, { theme: 'hellfire' })), [false, '', 'hellfire'])
eq('night: paired with the night theme itself', now(night({ ...map, maps_to: 'stealth' })), [true, '', 'sakura-light'])
eq('night: the schedule is off', now(day(map, { theme: 'stealth', schedule: { enabled: false, night_theme: 'stealth', period: 'day' } })), [false, '', 'stealth'])
// The morning's hours, with the night theme's switched off as well: they are the morning's all the same.
const morning = (o, more) => { const s = day(o, { theme: 'sunrise', ...more }); s.schedule = { ...s.schedule, enabled: false, period: 'morning', theme: 'sunrise', next_boundary: '2026-09-25T09:00', morning: { enabled: true, theme: 'sunrise', start: '07:00', end: '09:00', wake: true } }; return s }
eq('morning: the pairing waits for the day', now(morning(map)), [false, '09:00', ''])
eq('morning: another day theme is offered, never the morning theme', now(morning(map, { day_theme: 'hellfire' })), [false, '', 'hellfire'])
eq('morning: a pick over the morning theme', now(morning(map, { theme: 'hellfire' })), [false, '', 'hellfire'])
eq('morning: paired with the morning theme itself', now(morning({ ...map, maps_to: 'sunrise' })), [true, '', 'sakura-light'])
eq('nothing read yet', [null, {}, { theme: 'x' }].map(now), [[false, '', ''], [false, '', ''], [false, '', 'x']])
// A time of one's own, as v1.11 tells it.
const game = (o, more) => { const s = day(o, { theme: 'neon', ...more }); s.schedule = { ...s.schedule, period: 'game-night', theme: 'neon', next_boundary: '2026-09-25T22:00' }; return s }
eq('a time of one\'s own: the pairing waits for its end', [now(game(map)), now(game(map, { theme: 'hellfire' }))], [[false, '22:00', ''], [false, '', 'hellfire']])
eq('the tooltip', [day(map), day(map, { theme: 'hellfire' }), night(map), night(map, { day_theme: 'hellfire' }), day({ source: 'auto', ...other }, { theme: 'omarchy-sakura-ink-pagoda' }),
  day({ source: 'none', maps_to: null }), day({ source: 'map', current: 'sakura', maps_to: 'sakura' }, { theme: 'sakura' })].map(st => F.omarchyTip(st).split('\n')),
  [['Sakura Ink Pagoda', 'Goes with Sakura Light · your pairing'], ['Sakura Ink Pagoda', 'Goes with Sakura Light · your pairing', "The case doesn't wear it now"],
   ['Sakura Ink Pagoda', 'Goes with Sakura Light · your pairing', 'On again at 07:00'], ['Sakura Ink Pagoda', 'Goes with Sakura Light · your pairing', "The case doesn't wear it now"],
   ['Sakura Ink Pagoda', 'Made from its colours'], ['Sakura Ink Pagoda', 'No case theme for it'], ['Sakura', 'Goes with Sakura · your pairing']])

// ---- the notice while Omarchy's theme is about to change the case ----------------------------------
eq('applying', [['sakura', 'sakura-ink-pagoda', 4], ['omarchy-oxblood-parchment', 'oxblood-parchment', 4], ['sakura', 'sakura', 0], ['sakura', null, 2]].map(a => F.omarchyApplying(...a)),
  ['Applying Sakura for Sakura Ink Pagoda in 4 s…', "Applying Oxblood Parchment's look in 4 s…", "Applying Sakura's look…", 'Applying Sakura for the new Omarchy theme in 2 s…'])

// ---- every fixture's row: short, plain words ----------------------------------------------------
for (const f of readdirSync(fixtures).filter(n => /^omarchy-.*\.json$/.test(n))) {
  const d = read(f)
  ok(`${f}: says what it shows`, typeof d.description === 'string' && d.description.length > 20)
  ok(`${f}: no real home folder`, !/\/home\/(?!you\/)/.test(JSON.stringify(d)))
  for (const op of (d.statusPatch || []).filter(p => p.path === '/omarchy')) {
    const how = F.omarchyHow(op.value)
    ok(`${f}: how is short (${how})`, how.length > 0 && how.length <= 23)
    ok(`${f}: no slug on screen`, !/[a-z]-[a-z]/.test(F.omarchyLine(op.value)))
  }
}

// ---- putting a look in the theme ----------------------------------------------------------------
const mine = { slug: 'x', stock: false }, hand = { name: 'sakura', auto: false }
eq('can bundle', [[mine, hand], [{ ...mine, stock: true }, hand], [null, hand], [{ slug: 'x' }, hand], [mine, null], [mine, { name: 'omarchy-x', auto: true }],
  [mine, { ...hand, edit_block: 'v2' }], [mine, { ...hand, edit_block: 'no-profile' }]].map(a => F.omarchyCanBundle(...a)),
  [true, false, false, false, false, false, false, true])

// ---- what travels with it, and what the person should know ----------------------------------------
eq('caution', [['led.calibrated_for was left out: it names this PC.'], ['a screen template names a device of this PC by its MAC address (a pump or coolant sensor): it reads nothing on another PC'], [], null]
  .map(n => F.omarchyCaution(n) !== ''), [false, true, false, false])

// ---- a refusal: plain words, the engine's own sentence (omarchy.sh) as the tooltip -----------------
const refuse = (error, message, verb = 'bundle') => F.omarchyError({ error, message }, 'pc-lights: ' + message, verb, 'neon-cyan', 'sakura-ink-pagoda')
const there = "sakura-ink-pagoda has a look already (/home/you/.config/omarchy/themes/sakura-ink-pagoda/lumenaire); --force replaces it, and keeps the old one in the trash"
eq('exists', refuse('exists', there), { text: 'Sakura Ink Pagoda has a look already.', tip: 'S' + there.slice(1) + '.' })
const said = [
  ['not-found', "there is no case theme 'neon-cyan' (lumenaire scheme lists them)", 'map', "That theme isn't there any more."],
  ['stock', 'tokyo-night is a stock Omarchy theme, and an update would drop a look put in it; use: lumenaire omarchy map tokyo-night neon-cyan', 'bundle', "This theme comes with Omarchy, so a look can't be added to it."],
  ['not-v3', 'neon-cyan is not a v3 theme; make a copy that is: lumenaire theme duplicate neon-cyan neon-cyan-2', 'bundle', 'Neon Cyan is in the old format. Duplicate it, then add the copy.'],
  ['invalid', "neon-cyan can't go into a theme: us88/a.template.json runs a command; a look is data only", 'bundle', "Neon Cyan can't go in the Omarchy theme: us88/a.template.json runs a command; a look is data only."],
  ['invalid', "neon-cyan can't go into a theme: no such file: /home/you/.config/pc-lights/themes/neon-cyan/media/a.mp4", 'bundle', "Neon Cyan can't go in the Omarchy theme."],
  ['invalid', '/home/you/.config/pc-lights/omarchy-map.json is not a JSON object; fix it first (nothing was changed)', 'map', "Your list of pairings can't be read."],
  ['busy', 'another run is writing /home/you/.config/pc-lights/omarchy-map.json; try again', 'map', 'Another change is being saved. Try again in a moment.'],
  ['write-failed', 'could not write /home/you/.config/pc-lights/omarchy-map.json', 'map', "That couldn't be saved."],
  ['pair-failed', 'auto-theme failed for sakura-ink-pagoda', 'unmap', "It's saved, but the case couldn't change."],
  ['usage', 'usage: lumenaire omarchy [status] [--json]', 'map', "That change didn't go through."]]
for (const [code, message, verb, text] of said) {
  const got = refuse(code, message, verb)
  eq(`${code} (${verb})`, got.text, text)
  ok(`${code}: the engine's own words are the tooltip`, got.tip.toLowerCase() === message.toLowerCase() + '.')
}
ok('no refusal shows a path, a flag or a command', ![refuse('exists', there).text, ...said.map(([c, m, v]) => refuse(c, m, v).text)].some(t => /\/home|--|lumenaire|pc-lights/.test(t)))
eq('no JSON: plain words, the last line of stderr for who asks', F.omarchyError(null, 'trace\npc-lights: something broke\n', 'map', 'x', 'y'), { text: "That change didn't go through.", tip: 'Something broke.' })
eq('nothing at all', F.omarchyError(null, ''), { text: "That change didn't go through.", tip: '' })

console.log(`omarchy: ${checks} checks, ${fails} failed`)
process.exit(fails ? 1 : 0)
