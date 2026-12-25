#!/usr/bin/env node
// js/Effects.js <-> lib/pc-lights/effects.py: the panel's live strip must show
// the same colours as the case's loops are made of. One python run draws the
// whole sweep; a single differing channel fails.
//
//   node tests/effects/parity.mjs            # 600 random values, and the edges
//   PARITY_N=5000 node tests/effects/parity.mjs
import { readFileSync } from 'node:fs'
import { execFileSync } from 'node:child_process'
import { dirname, join } from 'node:path'
import { fileURLToPath } from 'node:url'

const root = join(dirname(fileURLToPath(import.meta.url)), '..', '..')
// Effects.js is a QML ".pragma library" script: drop the pragma and read its
// function and constant declarations as a module body.
const src = readFileSync(join(root, 'js', 'Effects.js'), 'utf8').replace(/^\.pragma library\s*$/m, '')
const names = [...src.matchAll(/^function (\w+)\(/gm), ...src.matchAll(/^const (\w+) =/gm)].map(m => m[1])
const F = new Function(src + '\nreturn {' + names.join(',') + '}')()

let seed = 0x5eed
const rnd = () => (seed = (seed * 1103515245 + 12345) >>> 0) / 4294967296
const colour = () => Math.floor(rnd() * 0x1000000).toString(16).padStart(6, '0')
const pick = xs => xs[Math.floor(rnd() * xs.length)]
const effects = Object.keys(F.FALLBACK)
const cases = []
for (const effect of effects)
  for (const phase of [0, 0.25, 0.5, 0.999999, 1, 1.75])
    cases.push({ effect, colors: ['ff4a9a', '#FF3A8A', 'ff1a70'], n: 60, phase }, { effect, colors: ['ff3000', '00d3ff', 'ffffff', '000000', '80ff00'], n: 60, phase, blend: 'wheel' })
for (let i = 0; i < Number(process.env.PARITY_N || 600); i++)
  cases.push({
    effect: pick(effects), colors: Array.from({ length: 2 + Math.floor(rnd() * 7) }, colour), floor: pick([null, 0, 1, rnd()]),
    spread: pick([null, 0, 1, rnd()]), offset: pick([0, rnd()]), reverse: rnd() < 0.3, n: pick([1, 16, 22, 29, 39, 60]), phase: rnd(),
    blend: pick([null, 'straight', 'wheel'])
  })
for (let i = 0; i < 60; i++)
  cases.push({ gradient: Array.from({ length: 2 + Math.floor(rnd() * 7) }, colour), closed: rnd() < 0.5, reverse: rnd() < 0.5, n: pick([1, 2, 13, 22, 29, 60]), blend: pick([null, 'wheel']) })

const py = `
import json, sys
sys.dont_write_bytecode = True
sys.path.insert(0, sys.argv[1])
import effects as E
hexed = lambda cs: ['#%02x%02x%02x' % tuple(c) for c in cs]
out = [hexed(E.gradient(c['gradient'], c['n'], c['closed'], c['reverse'], c['blend'])) if 'gradient' in c else hexed(E.frame(c, c['n'], c['phase']))
       for c in json.load(sys.stdin)]
print(json.dumps({'strips': out, 'defaults': {k: {x: e[x] for x in ('period', 'floor', 'spread')} for k, e in E.EFFECTS.items()}}))`
const want = JSON.parse(execFileSync('python3', ['-c', py, join(root, 'lib', 'pc-lights')], { input: JSON.stringify(cases), maxBuffer: 1 << 28 }))

let fails = 0
cases.forEach((c, i) => {
  const got = c.gradient ? F.gradient(c.gradient, c.n, c.closed, c.reverse, c.blend) : F.strip(c, c.n, c.phase)
  const at = want.strips[i].findIndex((x, j) => x !== got[j])
  if (got.length === want.strips[i].length && at < 0) return
  if (fails++ < 5) console.error(`FAIL ${JSON.stringify(c)}: LED ${at}: js ${got[at]}, python ${want.strips[i][at]}`)
})
const same = (what, a, b) => { if (JSON.stringify(a) !== JSON.stringify(b)) { fails++; console.error(`FAIL ${what}: ${JSON.stringify(a)}, not ${JSON.stringify(b)}`) } }
same('the defaults', F.FALLBACK, want.defaults)
same('no such effect', F.strip({ effect: 'disco' }, 60, 0), [])
same('no value', F.strip(null, 60, 0), [])
same('phase', [F.phase(0, 40), F.phase(10000, 40), F.phase(50000, 40)], [0, 0.25, 0.25])

// The strip is drawn 30 times a second while it is on screen.
const v = { effect: 'aurora', colors: ['00ff8a', '00d8ff', '7a1aff'] }, t0 = process.hrtime.bigint()
for (let i = 0; i < 3000; i++) F.strip(v, 60, i / 3000)
const ms = Number(process.hrtime.bigint() - t0) / 3000 / 1e6
if (ms > 1) { fails++; console.error(`FAIL a strip of 60 takes ${ms.toFixed(2)} ms`) }
console.log(`parity: ${cases.length} strips, ${fails} differ; 60 dots take ${(ms * 1000).toFixed(0)} us`)
process.exit(fails ? 1 : 0)
