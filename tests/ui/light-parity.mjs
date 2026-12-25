#!/usr/bin/env node
// Unit checks for the light editor's pure helpers (js/Light.js, contract v1.6)
// on the engine's own views:
//
//   tests/fixtures/editor.sakura.json  theme get --json (a slot per light)
//   tests/fixtures/effects.json        effects --json
//
// It checks the words for every kind of light and setting (plain, no path and
// no engine word), what a part can take, the patch each edit makes, that a
// patch lands where the engine reads it, a fan's two bars, a cable's strands,
// the steps of "One round", who follows the moving light, what the case plays
// now, what stops a save in plain words, whether a light can be seen to move
// (js/Effects.js), and an engine without any of it.
//
//   node tests/ui/light-parity.mjs
//
// Any failed check prints and exits 1.
import { readFileSync } from 'node:fs'
import { dirname, join } from 'node:path'
import { fileURLToPath } from 'node:url'

const root = join(dirname(fileURLToPath(import.meta.url)), '..', '..')
function lib(name, deps = {}) {
  const src = readFileSync(join(root, name), 'utf8').replace(/^\.pragma library\s*$/m, '').replace(/^\.import .*$/mg, '')
  const names = [...src.matchAll(/^function (\w+)\(/gm), ...src.matchAll(/^const (\w+) =/gm)].map(m => m[1])
  return new Function(...Object.keys(deps), src + '\nreturn {' + names.join(',') + '}')(...Object.values(deps))
}
const J = lib('js/JsonPatch.js'), L = lib('js/Light.js', { JsonPatch: J })
const E = lib('js/Effects.js'), C = lib('js/LedColor.js')
const F = lib('js/Format.js', { JsonPatch: J, Icons: lib('js/Icons.js') })
const read = name => JSON.parse(readFileSync(join(root, 'tests', 'fixtures', name), 'utf8'))
const view = read('editor.sakura.json'), effects = read('effects.json'), limits = view.limits

let fails = 0, checks = 0
const eq = (what, got, want) => {
  checks++
  if (JSON.stringify(got) !== JSON.stringify(want)) { fails++; console.error(`FAIL ${what}: got ${JSON.stringify(got)}, want ${JSON.stringify(want)}`) }
}
const ok = (what, cond) => { checks++; if (!cond) { fails++; console.error(`FAIL ${what}`) } }
const plain = s => typeof s === 'string' && s !== '' && !/[/{}_]|null|undefined|NaN/.test(s)

// ---- the views -------------------------------------------------------------------------------------
eq('the draft and "effects" name the same lights', limits.effects.map(e => e.name), effects.effects.map(e => e.name))
eq('and the same modes', Object.keys(limits.modes), Object.keys(effects.modes))
ok('no home folder in the view', !/\/home\//.test(JSON.stringify(effects)))
const role = id => view.roles.find(r => r.role === id), group = id => view.groups.find(g => g.group === id)
const lit = view.roles.concat(view.groups).filter(r => r.light)
ok('fans, Strimers, rings and RAM have a light', ['fan', 'strimer', 'ring', 'ram'].every(k => lit.some(r => r.kind === k)))

// ---- words -----------------------------------------------------------------------------------------
eq('kinds', ['colour', 'gradient', 'aurora', 'strands', 'ElectricCurrent', 'Meteor', 'Static', 'ColorTransfer', 'ColorfulCity'].map(L.choiceTitle),
   ['Still colour', 'Gradient', 'Aurora', 'Strand by strand', 'Electric current', 'Meteor', 'Still colour', 'Colour transfer', 'Colourful city'])
eq('one round', [8, 40, 59.6, 60, 90, 120, 605].map(L.roundText), ['8 s', '40 s', '1 min', '1 min', '1:30 min', '2 min', '10:05 min'])
eq('how dark', [1, 0.6, 0.35, 0, null].map(L.darkText), ['Not at all', 'Down to 60 %', 'Down to 35 %', 'Fully dark', 'Not at all'])
eq('across the case', [0, 0.2, 0.5, 1].map(L.spreadText), ['Same everywhere', 'Slightly spread', 'Partly spread', 'Spread through the case'])
eq('speed', [0, 1, 2, 3, 4].map(v => L.speedText(v, [0, 4])), ['Slowest', 'Slow', 'Medium', 'Fast', 'Fastest'])
for (const k of ['fan', 'ring', 'strimer', 'strand'])
  for (const m of L.modesOf(limits, k)) ok(`${k} ${m.mode}: a readable name`, plain(L.modeTitle(m.mode)) && !/[a-z][A-Z]/.test(L.modeTitle(m.mode)))
for (const n of L.SETTINGS) ok(`${n}: a title`, plain(L.settingTitle(n)))
eq('settings in one order', L.settingsOf({ settings: { spread: {}, reverse: {}, period: {}, floor: {} } }), ['period', 'floor', 'spread', 'reverse'])
// One part by itself: nothing to be apart from, and a breath is the same both ways.
const moves = (name, part) => ({ kind: 'effect', name, part, settings: { period: {}, floor: {}, spread: {}, reverse: {} } })
eq('no dead controls in one part', [L.settingsOf(moves('breathe', 'one')), L.settingsOf(moves('rain', 'one')), L.settingsOf(moves('breathe', 'group')), L.settingsOf(moves('breathe'))].map(x => x.join(' ')),
   ['period floor', 'period floor reverse', 'period floor spread reverse', 'period floor spread reverse'])
eq('how it moves waits in a part, not in the card of the whole case or a mode', [moves('rain', 'one'), moves('rain', 'group'), moves('rain'), { ...moves('Wave', 'one'), kind: 'mode' }].map(L.folds), [true, true, false, false])
eq('directions have words for the pointer', L.settingOptions('direction', { options: ['Clockwise', 'CounterClockwise', 'Up'] }).map(o => [o.value, o.label, o.tooltip]),
   [['Clockwise', '', 'Clockwise'], ['CounterClockwise', '', 'Anticlockwise'], ['Up', 'Up', '']])

// ---- what a part can take -----------------------------------------------------------------------------
const values = r => L.options(r.light.choices, limits).map(o => o.value)
for (const r of lit) {
  const v = values(r), o = L.options(r.light.choices, limits)
  eq(`${r.role || r.group}: no choice twice`, new Set(v).size, v.length)
  eq(`${r.role || r.group}: starts with the still ones, then ours`, v.filter(x => x !== 'strands').slice(0, 8), ['colour', 'gradient', 'drift', 'breathe', 'aurora', 'ember', 'rain', 'sea'])
  ok(`${r.role || r.group}: every choice has words`, o.every(x => plain(x.label)) && o.filter(x => x.effect).every(x => plain(x.text)))
  eq(`${r.role || r.group}: the groups stand together`, o.map(x => x.group).filter((g, i, a) => i === 0 || a[i - 1] !== g).length, new Set(o.map(x => x.group)).size)
  eq(`${r.role || r.group}: no name twice`, new Set(o.map(x => x.label)).size, o.length)
  eq(`${r.role || r.group}: its own modes, behind one row; Static is Still colour`, o.filter(x => x.fold).map(x => x.value),
     L.modesOf(limits, r.light.choices.modes).map(m => m.mode).filter(m => m !== 'Static'))
}
ok('only a Strimer goes strand by strand', values(group('strimers')).includes('strands') && !values(group('fans')).includes('strands'))
ok('the RAM has no modes', values(role('ram')).length === 8)
eq('a part that has Static keeps it, once', L.options(group('fans').light.choices, limits, 'Static').filter(o => o.label === 'Still colour').map(o => o.value), ['Static'])
eq('the chips of the whole case', L.effectOptions(limits.effects, 'None', 'x').map(o => o.label), ['None', 'Drift', 'Breathe', 'Aurora', 'Ember', 'Rain', 'Sea'])
eq('and without a list', L.effectOptions(undefined, 'Off', 'x').length, 1)

// ---- edits: the patch, and where it lands ----------------------------------------------------------------
const slot = (more) => ({ slot: 'all', kind: 'effect', name: 'aurora', path: '/roles/fans', source: 'group', strand: undefined,
  colours: { path: '/roles/fans/colors', value: ['ff0000', '00ff00'], source: 'group', source_path: '/roles/fans/colors', min: 2, max: 8 },
  settings: { period: { path: '/roles/fans/period', value: 40, range: [8, 600] }, floor: { path: '/roles/fans/floor', value: 0.5, range: [0, 1] },
              spread: { path: '/roles/fans/spread', value: 0.5, range: [0, 1] }, reverse: { path: '/roles/fans/reverse', value: false } }, ...more })
const own = { roles: { fans: { effect: 'aurora', colors: ['ff0000', '00ff00'] } } }
eq('its own light: only the setting', L.patch(own, '/roles/fans', [slot()], 0, { settings: { period: 60 } }, limits),
   [{ op: 'add', path: '/roles/fans/period', value: 60 }])
eq('its own light: only the colours', L.patch(own, '/roles/fans', [slot()], 0, { colours: ['0000ff', '00ff00'] }, limits),
   [{ op: 'add', path: '/roles/fans/colors', value: ['0000ff', '00ff00'] }])
eq('a followed light: the whole of it, without what is usual', L.patch({ roles: {} }, '/roles/fans', [slot({ source: 'scene' })], 0, { settings: { period: 60 } }, limits),
   [{ op: 'add', path: '/roles/fans', value: { effect: 'aurora', colors: ['ff0000', '00ff00'], period: 60 } }])
eq('back at the usual pace: still written, so it shows at once', L.patch({ roles: {} }, '/roles/fans', [slot({ source: 'scene', settings: { period: { path: '/roles/fans/period', value: 60 } } })], 0, { settings: { period: 40 } }, limits),
   [{ op: 'add', path: '/roles/fans', value: { effect: 'aurora', colors: ['ff0000', '00ff00'], period: 40 } }])
eq('in the theme\'s colours: none are spelled out', L.compose(slot({ colours: { value: ['ff0000', '00ff00'], source: 'palette' } }), limits), { effect: 'aurora' })
eq('a still colour is a colour', L.compose({ kind: 'colour', colours: { value: ['#FF00AA'] }, settings: {} }, limits), 'ff00aa')
eq('a gradient', L.compose({ kind: 'gradient', colours: { value: ['ff0000', '00ff00'] }, settings: { reverse: { value: true } } }, limits), { gradient: ['ff0000', '00ff00'], reverse: true })
eq('a mode', L.compose({ kind: 'mode', name: 'Meteor', colours: { value: ['ff0000'] }, settings: { speed: { value: 2 }, direction: { value: 'Clockwise' } } }, limits),
   { mode: 'Meteor', colors: ['ff0000'], speed: 2, direction: 'Clockwise' })
const bars = [L.moved(slot(), '/roles/fans/inner', 'inner'), L.moved({ ...slot(), kind: 'colour', name: null, colours: { path: '/roles/fans', value: ['112233'] }, settings: {} }, '/roles/fans/outer', 'outer')]
eq('moved: every path along', [bars[0].path, bars[0].colours.path, bars[0].settings.period.path], ['/roles/fans/inner', '/roles/fans/inner/colors', '/roles/fans/inner/period'])
const split = L.patch(own, '/roles/fans', bars, 1, { colours: ['445566'] }, limits)
eq('two bars out of one light: both spelled out', split, [{ op: 'add', path: '/roles/fans', value: { inner: { effect: 'aurora', colors: ['ff0000', '00ff00'] }, outer: '445566' } }])
eq('one bar of two: its own place', L.patch(J.applyOps(own, split), '/roles/fans', bars, 0, { settings: { reverse: true } }, limits), [{ op: 'add', path: '/roles/fans/inner/reverse', value: true }])
eq('together again: the first bar\'s light', L.join('/roles/fans', bars, limits), [{ op: 'add', path: '/roles/fans', value: { effect: 'aurora', colors: ['ff0000', '00ff00'] } }])
// What an unanswered edit shows is what the engine will read.
const over = L.overlay(slot(), J.applyOps(own, [J.setOp('/roles/fans/period', 90), J.setOp('/roles/fans/colors', ['0000ff', 'ffffff'])]), null)
eq('an unanswered edit shows at once', [over.settings.period.value, over.colours.value, over.colours.source], [90, ['0000ff', 'ffffff'], 'role'])
eq('a slot in the theme\'s colours follows them', L.overlay(slot({ colours: { path: '/x', value: ['ff0000'], source: 'palette' } }), {}, ['00ff00', '0000ff']).colours.value, ['00ff00', '0000ff'])
for (const r of lit) for (const s of r.light.slots) {
  const v = L.compose(s, limits), at = `${r.role || r.group} ${s.slot}`
  ok(`${at}: its path is in the theme`, s.path.startsWith('/roles/'))
  ok(`${at}: a value for it`, s.kind === 'colour' ? /^[0-9a-f]{6}$/.test(v) : typeof v === 'object' && !Array.isArray(v) || s.kind === 'list')
  ok(`${at}: its colours are within reach`, s.colours.value.length >= L.colourRange(s)[0] && s.colours.value.length <= L.colourRange(s)[1])
}

// ---- one round ----------------------------------------------------------------------------------------------
const span = [8, 600]
eq('the ends of the slider', [L.roundAt(0, span), L.roundAt(1, span), L.roundPlace(8, span), L.roundPlace(600, span)], [8, 600, 0, 1])
ok('the slider only gives round numbers, upwards', [...Array(101).keys()].map(i => L.roundAt(i / 100, span)).every((s, i, a) => L.rounds(span).includes(s) && (i === 0 || s >= a[i - 1])))
eq('a key is one step', [L.stepSetting('period', 40, 1, { range: span }), L.stepSetting('period', 40, -1, { range: span }), L.stepSetting('period', 600, 1, { range: span }), L.stepSetting('period', 43, 1, { range: span })], [50, 30, 600, 50])
eq('right is darker', [L.stepSetting('floor', 0.5, 1, { range: [0, 1] }), L.stepSetting('floor', 0, 1, { range: [0, 1] })], [0.45, 0])
eq('right is further apart', L.stepSetting('spread', 0.5, 1, { range: [0, 1] }), 0.55)
eq('the other way round', L.stepSetting('reverse', false, 1, {}), true)
eq('directions go round', L.stepSetting('direction', 'CounterClockwise', 1, { options: ['Clockwise', 'CounterClockwise'] }), 'Clockwise')
const breathe = slot({ name: 'breathe', settings: { period: { path: '/roles/fans/period', value: 8, range: span } } })
eq('more colours, a longer breath', L.withColours(breathe, Array(6).fill('ff0000'), limits).settings, { period: limits.light.breath * 6 })
const least = { effects: [{ name: 'breathe', least: [0, 3] }, { name: 'aurora', least: [7, 1] }], light: { breath: 9 } }
eq('nothing flashes: each light has its shortest round', [L.shortestRound(breathe, least, 4), L.shortestRound(slot(), least, 4), L.shortestRound(slot(), {}, 4)], [12, 11, 8])
eq('room enough: the round stays', L.withColours(breathe, ['ff0000', '00ff00'], limits).settings, undefined)

// ---- strands ------------------------------------------------------------------------------------------------
const cable = { slot: 'all', kind: 'strands', path: '/roles/strimers', source: 'group', colours: { value: [] }, settings: {},
  strands: [{ mode: 'Static', colors: ['ff0000'] }, { mode: 'Wave', colors: ['ff0000', '00ff00'], speed: 1 }] }
const wave = L.strandSlot(cable, 1, limits, ['0000ff'])
eq('a strand has the controls of a mode', [wave.kind, wave.name, wave.path, L.settingsOf(wave).includes('speed')], ['mode', 'Wave', '/roles/strimers/strands/1', true])
const one = L.strandsWith(cable, 1, { settings: { speed: 3 } }, limits, ['0000ff'])
eq('one strand changes, the others stay', [one[0], one[1].speed, one[1].mode], [cable.strands[0], 3, 'Wave'])
for (const m of L.modesOf(limits, 'strand')) {
  const s = L.strandsWith(cable, 0, { mode: m.mode }, limits, ['0000ff'])[0], n = (s.colors || []).length
  ok(`strand ${m.mode}: as many colours as it takes`, n >= m.min_colors && n <= m.max_colors)
}

const spare = ['0000ff', '00ff00', '0000ff']
const wavy = colors => L.strandsWith({ ...cable, strands: [{ mode: 'Static', colors }] }, 0, { mode: 'Wave' }, limits, spare)[0].colors
eq('one colour has nothing to move to: the theme lends one', wavy(['ff0000']), ['ff0000', '0000ff', 'ff0000', '0000ff', 'ff0000', '0000ff'])
eq('not the one it has', L.strandsWith({ ...cable, strands: [{ mode: 'Static', colors: ['0000ff'] }] }, 0, { mode: 'Wave' }, limits, spare)[0].colors.slice(0, 2), ['0000ff', '00ff00'])
eq('two are its own', wavy(['ff0000', 'ffff00']).slice(0, 3), ['ff0000', 'ffff00', 'ff0000'])
eq('and back to one', L.strandsWith({ ...cable, strands: [{ mode: 'Wave', colors: ['ff0000', '00ff00', 'ff0000', '00ff00', 'ff0000', '00ff00'] }] }, 0, { mode: 'Static' }, limits, spare)[0].colors, ['ff0000'])
eq('six of three are three', [L.once(['a', 'b', 'c', 'a', 'b', 'c']), L.once(['a', 'a']), L.once(['a', 'b', 'a'])], [['a', 'b', 'c'], ['a'], ['a', 'b', 'a']])

// ---- who follows the moving light -----------------------------------------------------------------------------
const parts = [{ role: 'fans.side', kind: 'fan', label: 'Side 3-fan column' }, { role: 'fans.top', kind: 'fan', label: '3-fan group' }, { role: 'strimer.gpu', kind: 'strimer', label: 'GPU Strimer' },
  { role: 'pump.ring', kind: 'ring', label: 'Pump ring' }, { role: 'screen.main.ring', kind: 'ring', label: 'Screen ring' }, { role: 'ram', kind: 'ram', label: 'RAM' }]
const line = (covers, own) => L.sceneLine({ effect: 'aurora', covers, own }, parts)
eq('none', L.sceneLine({ effect: null, covers: [], own: ['ram'] }, parts), 'Pick one for the whole case. Parts with a light of their own keep it.')
eq('everything follows', line(parts.map(p => p.role), []), 'Fans, Strimers, rings and RAM follow it.')
eq('one ring doesn\'t', line(['fans.side', 'fans.top', 'pump.ring'], ['screen.main.ring']), 'Fans and the pump ring follow it. The screen ring has a light of its own.')
eq('one part follows', line(['ram'], ['fans.side', 'fans.top']), 'RAM follows it. Fans have a light of their own.')
eq('a name that starts with a number', line(['fans.top'], []), 'The 3-fan group follows it.')
eq('names keep their capitals', L.partWords(['a', 'b', 'c', 'd'], [['a', 'HydroShift II ring'], ['b', 'GPU Strimer'], ['c', 'Pump ring'], ['d', '8.8" screen ring']].map(([role, label]) => ({ role, label, kind: 'x' }))),
   ['the HydroShift II ring', 'the GPU Strimer', 'the pump ring', 'the 8.8" screen ring'])
const longer = parts.map((p, i) => p.role === 'fans.side' ? { ...p, label: 'Right three-fan LCD column behind the tempered glass' } : p)
eq('names that fit stay', L.sceneWords({ effect: 'aurora', covers: ['ram'], own: ['pump.ring'] }, parts).tip, '')
const brief = L.sceneWords({ effect: 'aurora', covers: ['fans.side', 'strimer.gpu', 'ram'], own: ['fans.top', 'pump.ring', 'screen.main.ring'] }, longer)
eq('long ones wait in the tip', brief, { text: 'One fan group, Strimers and RAM follow it. One fan group and rings have a light of their own.',
  tip: 'The right three-fan LCD column behind the tempered glass, Strimers and RAM follow it. The 3-fan group and rings have a light of their own.' })
eq('nothing follows', line([], ['ram']), "Every part has a light of its own, so the case doesn't play it yet.")
const both = parts.map(p => ({ ...p, light: {} })), all = parts.map(p => p.role)
eq('nobody hears it: only when no part can follow', [L.unheard({ effect: 'aurora', covers: [], own: all }, both), L.unheard({ effect: 'aurora', covers: ['ram'], own: ['fans.top'] }, both),
   L.unheard({ effect: null, covers: [], own: all }, both), L.unheard({ effect: null, covers: [], own: ['ram'] }, both), L.unheard({ effect: null, covers: [], own: [] }, both), L.unheard(null, both)],
   [true, false, true, false, false, false])
eq('nothing can', line([], []), 'No part of this case can play it.')
const theme = { roles: { fans: { inner: 'ff0000' }, 'fans.top': '00ff00', rings: 'ff0000', ram: { gradient: ['ff0000', '00ff00'] } } }
const groups = [{ group: 'fans', roles: ['fans.side', 'fans.top'] }, { group: 'rings', roles: ['pump.ring', 'screen.main.ring'] }]
eq('let every part follow: only what stands in the way', L.followOps(theme, { covers: ['ram'], own: ['fans.side', 'fans.top'] }, groups),
   [{ op: 'remove', path: '/roles/fans.top' }, { op: 'remove', path: '/roles/fans' }])
eq('a group with a part out of reach keeps its light', L.followOps(theme, { covers: [], own: ['pump.ring'] }, groups), [])
eq('a run of the strip per part', L.sceneOffsets({ covers: ['fans.side', 'fans.top'] }, parts), [0, 0.5])

// ---- the engine's notes, in the panel's words -------------------------------------------------------------------
const because = "a fan can't mix a built-in light with a moving one or a gradient."
const why = "a fan can't show an effect built into it beside a painted one."
eq('the other bar', L.noteText('The outer bar changed too: ' + why, 'fans'), 'The outer bar changed too: ' + because)
eq('a bar out of the moving light', L.noteText("The inner bar leaves the scene and shows the palette's colour: " + why, 'fans'), "The inner bar has the theme's colour now: " + because)
eq('back to the group', L.noteText('Both bars follow the group now: ' + why, 'fans.side'), 'Both bars follow the other fans now: ' + because)
eq('one fan of the group', L.noteText("fans.side keeps the inner bar it had: its other bar has a light that can't stand beside Meteor.", 'fans', () => 'Side 3-fan column'),
   "The side 3-fan column kept its inner bar: the other one has a light of its own that this can't stand beside.")
eq('the moving light\'s own line says it already', L.noteText('ram keeps a light of its own. Turn one "off" to let it follow the scene.', 'scene'), '')
eq('a new one: as it is', L.noteText('The scene is brighter now.', 'fans'), 'The moving light is brighter now.')

const warned = message => L.warningText({ path: '/roles/x', message })
eq('what a light really does', [warned('roles.rings.mode: Runway stands still in one colour; give it two or more'),
   warned("roles.fans: a fan's two bars go round in the same time, the slower one's: 90 s, not 20 s for the inner bar"),
   warned('scene.period: 9 s is too short for ember with 3 colours: a round takes 18 s, or it would flash'), warned('scene.roles: there is no fans.top on this PC')],
   ['Runway stands still in one colour. Give it another.', "Both bars go round in the same time, the slower one's: 1:30 min.", '', ''])

// ---- what the case plays (status --json) --------------------------------------------------------------------------
const now = more => L.caseNow({ effect: 'aurora', theme: 'x', playing: 5, failed: [], ...more }, F.roleName)
eq('still', [null, undefined, 'x'].map(x => L.caseNow(x, F.roleName).word), ['', '', ''])
eq('moving', [now().word, now().line], ['Aurora', ''])
eq('several lights', now({ effect: null }).word, 'Moving')
eq('nothing took it', [now({ playing: 0, failed: [{ role: 'ram', reason: 'x' }] }).word, now({ playing: 0, failed: [{ role: 'ram', reason: 'x' }] }).line], ['', 'RAM holds still.'])
eq('why waits in the tip', now({ playing: 0, failed: [{ role: 'ram', reason: 'no answer.' }] }).tip, "RAM couldn't play Aurora: no answer.")
eq('and without a reason', now({ failed: [{ role: 'ram' }] }).tip, "RAM couldn't play Aurora.")
const two = now({ effect: null, failed: [{ role: 'pump.ring', reason: 'no answer' }, { role: 'strimer.atx24', reason: 'no answer' }] })
eq('two parts', [two.line, two.tip], ['2 parts hold still.', "The pump ring and the 24-pin Strimer couldn't play the moving light: no answer."])
eq('nothing moves, for one reason', now({ playing: 0, failed: ['fans.side', 'pump.ring', 'ram'].map(role => ({ role, reason: 'a heat alert has the lights' })) }).line,
   'Aurora holds still: a heat alert has the lights.')

// A device that shows the change but holds still didn't miss it.
const live = failed => F.previewStatus({ state: 'live', lianli: { failed } }, { lightsOn: true, enabled: true, countdown: -1, idleLeft: -1 }).tip
const held = { device_id: 'a', error: 'moving light: no answer' }
ok('all well', !/device/.test(live([])))
ok('missed', live([{ device_id: 'a', error: 'no answer' }]).endsWith(' 1 device missed it.'))
ok('held still', live([held, { ...held, device_id: 'b' }]).endsWith(" 2 devices hold still: they couldn't play the moving light.") && !/missed/.test(live([held])))
ok('one of each', live([held, { device_id: 'b', error: 'x' }]).endsWith(" 1 device missed it. 1 device holds still: it couldn't play the moving light."))

// ---- can it be seen to move -------------------------------------------------------------------------------------------
const pinks = ['ff0071', 'ff0068', 'ff0060'], wide = ['ff0000', '00ff00', '0000ff']
eq('three pinks: Drift hardly shows, a light that dims does', ['drift', 'breathe', 'aurora', 'ember', 'rain', 'sea'].map(effect => E.faint({ effect, colors: pinks })), [true, false, false, false, false, false])
eq('nor does Drift in one that dims', [E.faint({ effect: 'drift', colors: pinks, floor: 0.3 }), E.faint({ effect: 'drift', colors: wide }), E.faint({ effect: 'colour', colors: pinks }), E.faint(null)], [false, false, false, false])
eq('the colours it gets: pushed to the LEDs, the accent out of the others', C.moving({ primary: '#0054FF', secondary: '00b7ff' }), ['0054ff', '0086ff', '00b7ff'])
eq('unless the theme says not to', C.moving({ primary: '804040', secondary: '408040', accent: '404080', led_safe: false }), ['804040', '404080', '408040'])

// ---- what stops a save -------------------------------------------------------------------------------------------------
const stops = (path, message, where) => L.problemText({ path, message }, where === undefined ? 'Rings' : where)
eq('both bars', stops('/roles/fans', "roles.fans: both bars must be the same kind, or one a plain colour: a fan can't show a built-in mode beside an effect or a gradient", 'Fans'),
   "Fans: a fan can't mix a built-in light with a moving one or a gradient.")
eq('a round too short', [stops('/scene/period', 'scene.period must be at least 9 for 3 colours: a breath takes 3 s or more', 'Moving light'),
   stops('/roles/rings/period', 'roles.rings.period: 8 s is too short for aurora with 3 colours: a round takes 10 s, or it would flash'), stops('/scene/period', 'scene.period must be a number 8-600', 'Moving light')],
   ['Moving light: one round must be 9 s or longer for 3 colours.', 'Rings: one round must be 10 s or longer for 3 colours.', 'Moving light: one round must be 8 s to 10 min.'])
eq('colours', [stops('/roles/rings/colors', 'roles.rings.colors must be a list of 2-8 colours, each a 6-digit hex'), stops('/roles/strimers/colors', 'roles.strimers.colors must be a list of 1-6 colours, 6 hex digits each', 'Strimers'),
   stops('/palette/accent', 'palette.accent must be 6 hex digits', 'Accent')],
   ['Rings: it needs 2-8 valid colours.', 'Strimers: it needs 1-6 valid colours.', "Accent: that isn't a colour."])
eq('a setting, a mode, a name', [stops('/roles/rings/floor', 'roles.rings.floor must be a number 0-1'), stops('/roles/rings/mode', 'roles.rings.mode "PacMan" is not built into this ring; "lumenaire effects" lists what is'),
   stops('/roles/rings/mode', 'roles.rings.mode "Zap" is not a lian-li-linux RgbMode'), stops('/scene/effect', 'scene.effect must be drift, breathe, aurora, ember, rain or sea', 'Moving light'),
   stops('/roles/rings/glow', 'roles.rings.glow is not a key of an effect (effect, colors, period)'), stops('/roles/rings/direction', 'roles.rings.direction must be Clockwise or CounterClockwise')],
   ['Rings: how dark it gets is out of range.', "Rings: Pac man isn't built into this ring.", 'Rings: the device has no light called Zap.', 'Moving light: it must be Drift, Breathe, Aurora, Ember, Rain or Sea.',
    "Rings: it can't have a setting called glow.", 'Rings: direction must be Clockwise or CounterClockwise.'])
eq('nothing raw gets through', [stops('/roles', 'roles must be an object', ''), stops('/roles/fans', 'roles.fans must be {inner, outer} colours', 'Fans'), stops(null, 'missing file /home/you/x.mp4', ''), stops('/x', '', '')],
   ["A value here can't be used.", "Fans: a value here can't be used.", "A value here can't be used.", "A value here can't be used."])

eq('why an edit failed: on the page when it is plain, else in the tip', [F.plainReason('could not write the draft of sakura.'), F.plainReason('bash: lumenaire: command not found.'), F.plainReason('no room in /home/you/.cache'), F.plainReason('')],
   ['Could not write the draft of sakura.', '', '', ''])

// ---- an engine without any of it -------------------------------------------------------------------------------------
const strimer = view.roles.find(r => r.kind === 'strimer')
const old = L.slotFromFields(strimer.fields, { strimer_modes: ['Drizzling', 'Wave'], speed: [0, 4] }, '/roles/strimers')
eq('a Strimer\'s old fields, the same editor', [old.kind, old.name, old.colours.value.length, L.colourRange(old), L.settingsOf(old)], ['mode', 'Drizzling', 6, [6, 6], ['speed', 'direction']])
eq('and its old list of modes', L.legacyOptions({ strimer_modes: ['Drizzling', 'ColorCycle'] }).map(o => o.label), ['Drizzling', 'Colour cycle'])

console.log(`light-parity: ${checks} checks, ${fails} failed`)
process.exit(fails ? 1 : 0)
