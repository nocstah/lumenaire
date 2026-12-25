#!/usr/bin/env python3
# check.py — the moving light's python half (lib/pc-lights/effects.py): the
# maths, the loops for every device layout, the ladder, the request files and
# the messages. Called by run.sh; prints "ok"/"FAIL" lines and a total.
#   check.py <lib dir>
# PCL_TEST_TUZ=<program>     the daemon's compressor: raw bytes in, the size on
#                            stdout; checks every loop against the real limit
# PCL_TEST_IPC_RS=<file>     lian-li-linux's crates/lianli-shared/src/ipc.rs:
#                            checks that SetRgbFrames is still what we send
import ast
import json
import math
import os
import random
import re
import subprocess
import sys
import tempfile
import time
from concurrent.futures import ProcessPoolExecutor

sys.dont_write_bytecode = True
LIB = os.path.abspath(sys.argv[1])
sys.path.insert(0, LIB)
import effects as E  # noqa: E402

HERE = os.path.dirname(os.path.abspath(__file__))
TOOL = os.path.join(LIB, 'effects.py')
with open(os.path.join(HERE, 'case.json')) as _f:
    CASE = json.load(_f)
DEVICES, PALETTES = CASE['devices'], CASE['palettes']
TUZ, IPC = os.environ.get('PCL_TEST_TUZ'), os.environ.get('PCL_TEST_IPC_RS')
passed = failed = 0


def ok(cond, msg, more=''):
    global passed, failed
    if cond:
        passed += 1
        print('ok   ' + msg)
    else:
        failed += 1
        print('FAIL ' + msg + (': %s' % (more,) if more != '' else ''))


def value(effect, palette='polar', **kw):
    return dict({'part': 'all', 'kind': 'loop', 'effect': effect, 'colors': PALETTES[palette], 'period': None,
                 'floor': None, 'spread': None, 'reverse': False, 'offset': 0.3}, **kw)


def case(paint, only=None):
    """(EFF, caps, bind) with the same paint for every device (or those in only)."""
    devs = [d for d in DEVICES if only is None or d['role'] in only]
    flat = {'fans': {'top': '112233', 'bottom': ['445566', '778899']}}
    paint = paint if callable(paint) else (lambda i, p=paint: p)
    return ({'_roles': {d['role']: flat for d in devs}, '_paint': {d['role']: paint(i) for i, d in enumerate(devs)}},
            {'status': 'ok', 'data': [{k: v for k, v in d.items() if k not in ('role', 'lines', 'lit')} for d in devs]},
            {d['device_id']: {'key': 'k', 'role': d['role'], 'managed': True, 'effect': None} for d in devs})


def dump(folder, parts):
    out = []
    for name, x in zip(('eff', 'caps', 'bind'), parts):
        out.append(os.path.join(folder, name + '.json'))
        with open(out[-1], 'w') as f:
            json.dump(x, f)
    return out


def tool(*args, **kw):
    return subprocess.run([sys.executable, '-B', TOOL, *args], capture_output=True, text=True, **kw)


def load(*path):
    with open(os.path.join(*path)) as f:
        return json.load(f)


def raw(frames):
    return b''.join(bytes(c) for f in frames for c in f)


def recipes(paint, only=None):
    eff, caps, bind = case(paint, only)
    return [E.recipe(eff, c, bind[c['device_id']]) for c in caps['data']]


# ---- the maths ----------------------------------------------------------------------------
def maths():
    ok(max(abs(E.sine(t / 997) - math.sin(2 * math.pi * t / 997)) for t in range(-997, 1994)) < 1e-5, 'the sine is a sine')
    xs = [E.noise(i) for i in range(2000)]
    ok(0 <= min(xs) and max(xs) < 1 and abs(sum(xs) / 2000 - 0.5) < 0.02, 'the hash is spread over 0..1')
    for e in E.EFFECTS:
        v = E.fill(value(e))
        gap = max(abs(a[1] - b[1]) + abs(E.frac(a[0] - b[0] + 0.5) - 0.5) for a, b in zip(E.line(v, 39, 0.0), E.line(v, 39, 1.0)))
        ok(gap < 1e-9, '%s: the loop closes' % e, gap)
    for e in E.EFFECTS:
        bad = []
        for name, p in PALETTES.items():
            v, k = E.fill(value(e, name)), len(p)
            seen = {round(E.frac(u) * k) % k for t in range(240) for u, _ in E.line(v, 39, t / 240)
                    if abs(E.frac(u) * k - round(E.frac(u) * k)) < 0.15}
            if len(seen) < k:
                bad.append(name)
        ok(not bad, '%s: every colour of the palette is seen in one loop' % e, bad)
    bad = []
    for e in E.EFFECTS:
        for floor in (0, 0.2, 0.45, 1):
            v = E.fill(value(e, floor=floor))
            for n, m, _ in E.LADDER:
                full = {tuple(c) for c in E.table(dict(v, floor=1), n, m)}
                low = min(max(c) for c in E.table(v, n, m))
                if low < math.floor(floor * min(max(c) for c in full)):
                    bad.append((e, floor, low))
    ok(not bad, 'no colour of a table is darker than the floor', bad[:3])
    v = E.fill(value('rain'))
    lit = [sum(b > 0.5 for _, b in E.line(v, 174, t / 240)) / 174 for t in range(240)]
    ok(0.05 < sum(lit) / 240 < 1 / 6 and max(lit) < 0.2, 'rain: about one LED in ten is lit, never one in five', max(lit))
    # A breath: from one low point to the next.
    bad = []
    for k in range(1, 9):
        v = E.fill({'effect': 'breathe', 'colors': ['ff0000'] * k, 'period': 8})
        b = [E.line(v, 1, t / 2400)[0][1] for t in range(2400)]
        lows = sum(b[t] < b[t - 1] and b[t] <= b[(t + 1) % 2400] for t in range(2400))
        if lows != k or v['period'] / k < 3:
            bad.append((k, lows, v['period']))
    ok(not bad, 'breathe: one breath per colour, never shorter than 3 s', bad)
    one = [c for t in range(240) for c in E.frame({'effect': 'breathe', 'colors': ['00ff00'], 'floor': 0.2}, 5, t / 240)]
    ok(min(one) == [0, 51, 0] and max(one) == [0, 255, 0] and all(c[0] == c[2] == 0 for c in one), 'breathe: one colour is enough')
    # Reading a value's own floor from what is drawn: 0.45 of full, no less.
    v = value('breathe', colors=['ffffff', 'ffffff'], floor=0.45)
    ok(min(min(c) for t in range(240) for c in E.frame(v, 3, t / 240)) == math.floor(255 * 0.45 + 0.5), 'breathe: goes down to its floor')
    # The RAM: whole sticks, tuples, and the same maths.
    v = value('ember')
    a = E.ram_frame(v, 2, 8, 0.25)
    ok([len(s) for s in a] == [8, 8] and all(isinstance(c, tuple) and len(c) == 3 for s in a for c in s)
       and [list(c) for s in a for c in s] == E.frame(v, 16, 0.25), 'a RAM frame is the effect over all the sticks')
    ok(E.ram_frame(v, 2, 8, 1.25) == a and all(1 <= x['ram_fps'] <= 10 for x in E.EFFECTS.values()), 'and repeats after one period')
    g = E.gradient(['ff0000', '0000ff'], 13)
    ok(g[0] == [255, 0, 0] and g[-1] == [0, 0, 255] and len(g) == 13 and E.gradient(['ff0000', '0000ff'], 13, reverse=True) == g[::-1],
       'a gradient runs from the first colour to the last, or back')
    g = E.gradient(['ff0000', '0000ff'], 60, closed=True)
    ok(g[0] == [255, 0, 0] and g[30] == [0, 0, 255] and g[59] != g[30], 'round a ring it comes back to the first')
    m = E.colour([E.rgb('ffd900'), E.rgb('0055ff')], E.widths([E.rgb('ffd900'), E.rgb('0055ff')]), 0.125)
    ok(max(m) - min(m) > 200, 'yellow and blue meet in a narrow seam, not half a line of grey', m)

    def run(colors, n=41, closed=False):
        return E.gradient(colors, n, closed, blend='wheel')

    def dull(cs):
        return min((max(c) - min(c)) / max(max(c), 1) for c in cs)
    pairs = [('ff0000', '00ffff'), ('ffd900', '0055ff'), ('00ff97', 'ff000e'), ('ff3000', '00d3ff'), ('ff00ff', '00ff00')]
    ok(all(dull(run(p)) > 0.95 for p in pairs) and all(dull(E.gradient(p, 41)) < 0.4 for p in pairs),
       'round the wheel no two colours meet in grey; straight, these do', [(p, round(dull(run(p)), 2)) for p in pairs])
    ok(all(run(p)[0] == E.rgb(p[0]) and run(p)[-1] == E.rgb(p[1]) for p in pairs)
       and all(abs(x - y) <= 1 for p in pairs for a, b in zip(run(p), run(p[::-1])[::-1]) for x, y in zip(a, b)),
       'it starts and ends on the colours themselves, and goes back the way it came')
    ok(all(c[1] < 40 or c[2] > c[0] for c in run(['ff0000', '00ffff'])) and run(['ff2a00', '00ffff'])[20][2] > 200 and run(['ff0010', '00ffff'])[20][2] > 200,
       'opposite colours meet by way of pink and blue, and so do near shades of them')
    ok(run(['ffffff', '0000ff'])[20] == [127, 127, 255] or abs(run(['ffffff', '0000ff'])[20][0] - 128) < 2, 'white fades into a colour through its own tints', run(['ffffff', '0000ff'])[20])
    ok(all(c[0] == 0 and abs(c[1] - c[2]) < 2 for c in run(['000000', '00ffff'])) and run(['808080', 'ffffff'])[20] == [192, 192, 192],
       'black fades into one without a change of hue, and grey into white')
    ring = run(['ff0000', '00ffff'], 60, True)
    ok(ring[0] == [255, 0, 0] and ring[30] == [0, 255, 255] and dull(ring) > 0.95 and ring[1:30] == ring[31:][::-1], 'a ring comes back to the first colour the same way')
    # The sea: its height is its colour and its light.
    v = E.fill(value('sea', colors=['0000ff', '00ffff', 'ffffff'], floor=0))
    cells = [c for t in range(240) for c in E.line(v, 39, t / 240)]
    ok(all(abs(u - b * 2 / 3) < 1e-9 for u, b in cells) and min(b for _, b in cells) < 0.02 and max(b for _, b in cells) > 0.98
       and 0.08 < sum(b > 0.6 for _, b in cells) / len(cells) < 0.25, 'sea: from the first colour, dark, to the last on a few bright crests')
    waves = [max(range(39), key=lambda i: E.line(v, 39, t / 240)[i][1]) for t in range(240)]
    ok(len(set(waves)) > 12, 'sea: the highest crest wanders along the light', len(set(waves)))


# ---- nothing flashes ----------------------------------------------------------------------
def there_and_back(y, most, by):
    """Whether y (a closed loop) goes up by "by" and down again, or down and up, within "most" steps."""
    if max(y) - min(y) < by:
        return False
    n = len(y)
    for z in (y + y, [-x for x in y + y]):
        for i in range(n):
            top = low = z[i]
            for x in z[i + 1:i + most + 1]:
                if x > top:
                    top = x
                elif top - low >= by and top - x >= by:
                    return True
    return False


def flash(job):
    """The drawn loop of the parts on one device, measured the way flashing is:
    by relative luminance. An LED's number is its light, so nothing is decoded."""
    parts, role, name = job
    r = recipes(parts, [role])[0]
    frames, ms = E.draw(r, 0, {})
    light = [(0.2126 * c[0] + 0.7152 * c[1] + 0.0722 * c[2]) / 255 for f in frames for c in f]
    total = sum(r['zones'])
    # A cable's strands are one line, turned: one of them is enough. So are a
    # few LEDs of each bar.
    leds = range(29) if role.startswith('strimer') else [i for i in range(total) if i % 26 in (0, 6, 13, 19)]
    for i in leds:
        y = light[i::total]
        for by, within in ((0.5, 1), (0.1, 1 / 3)):
            if there_and_back(y, math.ceil(within * 1000 / ms) - 1, by):
                return name + (i, by)
    return None


def flashes():
    jobs = []
    for e in E.EFFECTS:
        for k in range(1 if e == 'breathe' else 2, 9):
            for a, b in (('ffffff', '000000'), ('000000', 'ffffff'), ('ffffff', '000040'), ('ffff00', '0000ff'), ('ffffff', 'ffffff')):
                for floor in (0, 0.25, 1):
                    jobs.append(([value(e, colors=([a, b] * 4)[:k], period=8, floor=floor, spread=1)], 'strimer.gpu', (e, k, a, b, floor)))
    # Round the wheel every change passes through other colours, bright and dark.
    rnd = random.Random(5)
    far = [[a, b] for a, b in (('ff0000', '00ffff'), ('0000ff', 'ffff00'), ('ff00ff', '00ff00'), ('ff6a00', '0094ff'), ('000000', 'ffff00'))]
    far += [['ff0000', '00ff00', '0000ff'], ['ffff00', '00ffff', 'ff00ff'], ['0000ff', 'ff4300', '00daff']]
    # The worst there are: from light to light the long way, through blue.
    far += [['e6a08a', '00ffff'], ['00ff99', 'ff7389'], ['ff3e00', '00ffff'], ['56001e', '00ffff', 'e8a28c', 'f000ff', 'ffff00']]
    far += [['%02x%02x%02x' % tuple(rnd.choice((0, rnd.randrange(256), 255)) for _ in 'rgb') for _ in range(8)] for _ in range(8)]
    jobs += [([value(e, colors=(cs * 4)[:k], period=8, floor=floor, spread=1, blend='wheel')], 'strimer.gpu', (e, 'wheel', cs[:k], floor))
             for e in E.EFFECTS for k in range(2, 9) for cs in far for floor in (0, 1)]
    with ProcessPoolExecutor(max_workers=min(8, os.cpu_count() or 1)) as ex:
        bad = [x for x in ex.map(flash, jobs, chunksize=8) if x]
    ok(not bad, 'nothing flashes: %d loops at their shortest period, 1 to 8 colours, floor 0 to 1' % len(jobs), bad[:4])


# ---- every layout -----------------------------------------------------------------------------
def loops():
    for e in E.EFFECTS:
        cache, bad, spans = {}, [], set()
        for d, r in zip(DEVICES, recipes(lambda i, e=e: [value(e, offset=i / 10)])):
            rung, frames, ms = E.fit(r, cache)
            total = sum(z['led_count'] for z in d['zones'])
            lines = E.lay(r)
            allowed = set(E.table(r['parts'][0], *E.LADDER[rung][:2]))
            steps = [sum(abs(x - y) for a, b in zip(f, g) for x, y in zip(a, b)) / total / 3 for f, g in zip(frames, frames[1:] + frames[:1])]
            spans.add(len(frames) * ms)
            if any(len(f) != total for f in frames):
                bad.append((d['role'], 'frame length'))
            if len(lines) != d['lines'] or sorted(x for _, _, leds in lines for x in leds) != list(range(d.get('lit', total))):
                bad.append((d['role'], 'lines', len(lines)))
            if not {c for f in frames for c in f[:d.get('lit', total)]} <= allowed:
                bad.append((d['role'], 'a colour outside the table'))
            if max(steps) > 8 or steps[-1] > max(steps[:-1]) + 1:
                bad.append((d['role'], 'a jump', max(steps), steps[-1]))
            if r['wireless'] and E.packed(frames) > E.LIMIT:
                bad.append((d['role'], 'too big', E.packed(frames)))
        ok(not bad, '%s: whole frames, table colours, small steps and it fits, on all %d layouts' % (e, len(DEVICES)), bad)
        ok(len(spans) == 1, '%s: every device has a loop of the same length' % e, spans)
    bad = []
    for p in (8, 8.5, 9, 13.7, 24, 40, 59.9, 60, 333, 600):
        n, ms = E.timing(p)
        if ms < 50 or ms * 4 > 40959 or n % 4 or not 1 <= n <= 2048 or abs(n * ms / 1000 - p) > 0.02 * p or n < 160:
            bad.append((p, n, ms))
    ok(not bad, 'periods of 8 to 600 s: 50 ms or more a frame, the period kept', bad)
    # Two bars with periods of their own: one loop, and the fast one moves in as
    # small steps as it would alone.
    bw = ['ffffff', '000000', 'ffffff', '000000']

    def bars(outer, **kw):
        r = recipes([value('rain', part='top', colors=bw, period=15), dict(outer, part='bottom', **kw)], ['fans.side'])[0]
        f, ms = E.draw(r, 0, {})
        return r['period'], len(f), max(abs(a[i][1] - b[i][1]) for a, b in zip(f, f[1:] + f[:1]) for i in range(13)) / 255
    alone, beside = bars(value('rain', colors=bw, period=15)), bars(value('drift', period=60))
    ok(alone[:2] == (15, 240) and beside[:2] == (60, 240) and beside[2] <= alone[2] * 1.01, "a fan's two bars go round in the time of the slower one", (alone, beside))
    r = recipes([value('drift', part='top', period=10), value('breathe', 'eight', part='bottom')], ['fans.side'])[0]
    ok(r['period'] == 24, 'a breath under 3 s is lengthened, whatever the file says', r['period'])
    # The pump of a HydroShift II OLED takes 45 LEDs, and 35 of them light.
    r = recipes([value('drift')], ['pump.ring'])[0]
    pump = [E.draw(r, 0, {})[0][60], E.still(dict(r, parts=[{'part': 'all', 'kind': 'gradient', 'colors': ['ff0000', '0000ff'], 'reverse': False}]))]
    ok(all(any(c) for x in pump for c in x[:35]) and all(c == (0, 0, 0) for x in pump for c in x[35:]) and [len(x) for x in pump] == [45, 45]
       and pump[1][:35] == [tuple(c) for c in E.gradient(['ff0000', '0000ff'], 35, True)], 'the pump ring is drawn on the 35 LEDs that light')
    a, b = [recipes([value('rain', spread=0, offset=o)], ['strimer.gpu'])[0] for o in (0, 0.9)]
    ok(E.draw(a, 0, {})[0] == E.draw(b, 0, {})[0], 'spread 0: every part of the case alike')
    a = E.draw(recipes([value('rain')], ['strimer.gpu'])[0], 0, {})[0][60]
    ok(a[:29] != a[29:58] and sorted(a[:29]) == sorted(a[29:58]), "a cable's strands are one line, turned")

    # Hubs that take no picture LED by LED, or none that moves: a plain colour is better than an error.
    def with_cap(paint, **more):
        eff, caps, bind = case(paint, ['fans.side'])
        cap = dict(caps['data'][0], **more)
        return E.recipe(eff, cap, bind[cap['device_id']])
    grad = [{'part': 'all', 'kind': 'gradient', 'effect': None, 'colors': ['ff0000', '0000ff'], 'reverse': False, 'offset': 0}]
    ok(with_cap([value('drift')], supports_direct=False) is None and with_cap(grad, supports_direct=False) is None,
       'a device that takes no single LEDs is left its plain colour')
    ok(with_cap([value('drift')], software_modes=[]) is None and with_cap(grad, software_modes=[]) is not None,
       'one that plays no loop still shows a gradient')
    ok(with_cap([value('drift')], supports_direct=True, software_modes=['Static']) is not None, '... and one that does plays it')


# ---- the files ---------------------------------------------------------------------------------
def shape(q):
    p = q.get('params', {})
    return (list(q) == ['method', 'params'] and q['method'] == 'SetRgbFrames' and list(p) == ['device_id', 'frames', 'interval_ms']
            and isinstance(p['device_id'], str) and isinstance(p['interval_ms'], int) and 50 <= p['interval_ms'] <= 65535
            and 1 <= len(p['frames']) <= 2048
            and all(isinstance(c, list) and len(c) == 3 and all(type(x) is int and 0 <= x <= 255 for x in c) for f in p['frames'] for c in f))


def files(tmp):
    args = dump(tmp, case([value('aurora')]))
    a, b = os.path.join(tmp, 'a'), os.path.join(tmp, 'b')
    t = time.monotonic()
    p = tool('paint', *args, a, env=dict(os.environ, PYTHONHASHSEED='1'))
    t = time.monotonic() - t
    ok(p.returncode == 0 and not p.stderr, 'paint', p.stderr)
    print('     %d devices painted in %.2f s' % (len(DEVICES), t))
    tool('paint', *args, b, env=dict(os.environ, PYTHONHASHSEED='2'))
    names = sorted(os.listdir(a))
    ok(names == sorted(['still.json', 'index.json', 'recipes.json'] + ['loop-%d.json' % i for i in range(len(DEVICES))]), 'the files', names)
    ok(all(open(os.path.join(a, n), 'rb').read() == open(os.path.join(b, n), 'rb').read() for n in names), 'the same input gives the same bytes')
    index, still = load(a, 'index.json'), load(a, 'still.json')
    ok(all(list(x) == ['device_id', 'file', 'frames', 'interval_ms', 'effect', 'table', 'wireless'] for x in index)
       and [x['wireless'] for x in index] == [d['device_id'].startswith('wireless:') for d in DEVICES]
       and all(re.fullmatch(r'\d+x\d+', x['table']) and x['effect'] == 'aurora' for x in index), 'index.json has the agreed keys')
    good, first = True, True
    for x, d in zip(index, DEVICES):
        text = open(os.path.join(a, x['file'])).read()
        q = json.loads(text)
        good &= shape(q) and text.count('\n') == 1 and text.endswith('\n') and q['params']['device_id'] == d['device_id'] \
            and len(q['params']['frames']) == x['frames'] and q['params']['interval_ms'] == x['interval_ms']
        zones = still[d['device_id']]['zones']
        first &= [len(z) for z in zones] == [z['led_count'] for z in d['zones']] and [c for z in zones for c in z] == q['params']['frames'][0]
    ok(good, 'each loop file is one SetRgbFrames request on one line')
    ok(first and len(still) == len(DEVICES), "still.json holds each loop's first frame, zone by zone")
    if IPC:
        m = re.search(r'\bSetRgbFrames \{(.*?)\n    \}', open(IPC).read(), re.S)
        fields = re.findall(r'^\s+(\w+): ([^\n]+),$', m.group(1), re.M) if m else None
        ok(fields == [('device_id', 'String'), ('frames', 'Vec<Vec<[u8; 3]>>'), ('interval_ms', 'u16')], "the daemon's own SetRgbFrames has these fields", fields)
    else:
        print("skip the daemon's own SetRgbFrames type: set PCL_TEST_IPC_RS to its ipc.rs")
    lines = tool('describe', a).stdout.splitlines()
    ok(len(lines) == len(DEVICES) and lines[2].startswith('# light loop: fans.side aurora 00ff8a 00d8ff 7a1aff, 40 s, 240 frames every 167 ms, table ')
       and lines[2].endswith('(the device plays it)') and lines[0].endswith('(lianli-daemon plays it)'), 'describe: one line a device', lines[2:3])
    # The ladder.
    name = [x['file'] for x in index if x['device_id'].endswith(':05')][0]
    path, sizes, tables, span, ends = os.path.join(a, name), [], [], set(), None
    for _ in range(12):
        x = [x for x in load(a, 'index.json') if x['file'] == name][0]
        q = load(path)
        if not shape(q) or len(q['params']['frames']) != x['frames'] or q['params']['interval_ms'] != x['interval_ms']:
            ok(False, 'smaller: the index follows the file', x)
        sizes.append(E.packed(q['params']['frames']))
        tables.append((x['table'], x['frames']))
        span.add(x['frames'] * x['interval_ms'])
        ends = tool('smaller', path).returncode
        if ends:
            break
    ok(ends == 1 and tables[-4:] == [('32x12', 240), ('32x8', 240), ('32x8', 120), ('32x8', 60)] and tables == tables[-len(tables):],
       'smaller: down the ladder, exit 1 at the bottom', tables)
    ok(all(x > y for x, y in zip(sizes, sizes[1:])) and len(span) == 1, 'every step is smaller and as long as before', (sizes, span))
    ok(tool('smaller', os.path.join(a, 'nothing.json')).returncode == 2, 'smaller: a file it does not know is an error, not the bottom')
    # Still gradients, flat bars, and what is left alone.
    def mixed(i):
        role = DEVICES[i]['role']
        if role == 'fans.side':
            return [{'part': 'top', 'kind': 'gradient', 'effect': None, 'colors': ['ff0000', '0000ff'], 'reverse': False, 'offset': 0}]
        if role == 'fans.top':
            return [value('drift', part='bottom')]
        if role == 'fans.rear':
            return [value('drift', part='top')]
        return [{'part': 'all', 'kind': 'gradient', 'effect': None, 'colors': ['ff0000', '0000ff'], 'reverse': True, 'offset': 0}]
    parts = case(mixed)
    parts[2]['wireless:02:00:00:00:00:04']['managed'] = False
    p = tool('paint', *dump(tmp, parts), a)
    index, still = load(a, 'index.json'), load(a, 'still.json')
    ok(p.returncode == 0 and [x['device_id'][-2:] for x in index] == ['02'] and 'loop-1.json' not in os.listdir(a), 'only what moves has a loop; old loops are gone', p.stderr)
    fans = still['wireless:02:00:00:00:00:01']['zones']
    g = E.gradient(['ff0000', '0000ff'], 13)
    ok(all(z[:13] == g for z in fans) and [z[13] for z in fans] == [[0x44, 0x55, 0x66], [0x77, 0x88, 0x99], [0x77, 0x88, 0x99]],
       'a gradient is the same on every fan; the other bar keeps its flat colours, fan by fan')
    q = load(a, 'loop-0.json')['params']['frames']
    ok(all(c == [0x11, 0x22, 0x33] for f in q for c in f[:13]) and len({tuple(f[13]) for f in q}) > 20, 'a flat bar beside a moving one stays flat')
    ok(still['hid:0000:0000:1-1']['zones'][0] == E.gradient(['ff0000', '0000ff'], 60, True, True), 'a ring gets a closed gradient')
    ok(still['wireless:02:00:00:00:00:05']['zones'][0] == E.gradient(['ff0000', '0000ff'], 29, False, True) * 6, 'a cable gets it on every strand')
    ok('wireless:02:00:00:00:00:04' not in still and 'wireless:02:00:00:00:00:07' not in still, 'unmanaged devices, and an inner bar a fan does not have, are left alone')
    p = tool('paint', *dump(tmp, ({'_roles': {}}, parts[1], parts[2])), a)
    ok(p.returncode == 0 and load(a, 'still.json') == {} and load(a, 'index.json') == [], 'a theme without paint draws nothing')
    p = tool('paint', *dump(tmp, ({'_paint': {'fans.side': [{'part': 'all'}]}}, parts[1], parts[2])), a)
    ok(p.returncode == 2 and p.stderr.startswith('pc-lights: effects.py paint: ') and 'Traceback' not in p.stderr, 'broken input: a message, exit 2', p.stderr)


# ---- the messages --------------------------------------------------------------------------------
def messages(tmp):
    c = ['ff0000', '#00FF00']
    good = [{'effect': 'drift'}, {'effect': 'rain', 'colors': c, 'period': 8, 'floor': 0, 'spread': 1, 'reverse': True, '_note': 'x'},
            {'effect': 'breathe', 'colors': c * 4, 'period': 8}, {'effect': 'breathe', 'colors': c[:1]}, {'gradient': c}, {'gradient': c, 'reverse': False, 'blend': 'wheel'}, {'effect': 'sea', 'blend': 'straight'}, {'effect': 'ember', 'period': None}]
    ok(all(E.check(v) == [] for v in good), 'good values pass', [E.check(v) for v in good])
    keys = 'effect, colors, period, floor, spread, reverse, blend'
    for v, path, want in (
            ('ff0000', '', ['the value must be an object {%s} or {gradient, reverse, blend}' % keys]),
            ({'colors': c}, 'roles.rings', ['roles.rings must be an object {%s} or {gradient, reverse, blend}' % keys]),
            ({'effect': 'disco'}, 'roles.rings', ['roles.rings.effect must be drift, breathe, aurora, ember, rain or sea']),
            ({'effect': 'drift', 'colors': ['ff0000']}, 'x', ['x.colors must be a list of 2-8 colours, each a 6-digit hex']),
            ({'effect': 'drift', 'colors': ['ff0000', 'red']}, 'x', ['x.colors must be a list of 2-8 colours, each a 6-digit hex']),
            ({'gradient': c * 5}, 'x', ['x.gradient must be a list of 2-8 colours, each a 6-digit hex']),
            ({'gradient': c, 'effect': 'rain'}, 'x', ['x has both effect and gradient: keep one']),
            ({'effect': 'drift', 'period': 7}, 'x', ['x.period must be a number 8-600']),
            ({'effect': 'drift', 'period': True}, 'x', ['x.period must be a number 8-600']),
            ({'effect': 'drift', 'floor': 1.5, 'spread': '1'}, 'x', ['x.floor must be a number 0-1', 'x.spread must be a number 0-1']),
            ({'effect': 'drift', 'speed': 2}, 'x', ['x.speed is not a key of an effect (%s)' % keys]),
            ({'gradient': c, 'period': 9}, 'x', ['x.period is not a key of a gradient (gradient, reverse, blend)']),
            ({'effect': 'rain', 'reverse': 'yes'}, '', ['reverse must be true or false']),
            ({'effect': 'rain', 'blend': 'rainbow'}, 'x', ['x.blend must be straight or wheel']),
            ({'gradient': c, 'blend': True}, 'x', ['x.blend must be straight or wheel']),
            ({'effect': 'breathe', 'colors': []}, 'x', ['x.colors must be a list of 1-8 colours, each a 6-digit hex']),
            ({'effect': 'drift', 'colors': ['ff0000\n', 'ff0000']}, 'x', ['x.colors must be a list of 2-8 colours, each a 6-digit hex']),
            ({'effect': 'drift', 'roles': ['fans']}, 'x', ['x.roles is not a key of an effect (%s)' % keys]),
            ({'effect': 'drift', 'roles': []}, 'scene', ['scene.roles must be a list of lighting roles or groups (fans, strimers, rings, ram)']),
            ({'effect': 'drift', 'roles': ['fans', 'gpu']}, 'scene', ['scene.roles: "gpu" is not a light an effect can reach (fans, strimers, rings, ram, or a role such as fans.side)']),
            ({'gradient': c}, 'scene', ['scene must be an object {%s, roles}' % keys])):
        got = E.check(v, path, path == 'scene')
        ok(got == want, 'message: ' + want[0], got)
    ok(E.check({'effect': 'drift', 'roles': ['fans', 'strimer.gpu', 'pump.ring', 'ram']}, 'scene', True) == [], 'a scene may name roles and groups')
    f = os.path.join(tmp, 'v.json')
    with open(f, 'w') as h:
        json.dump({'effect': 'rain', 'period': 1, 'floor': 9}, h)
    p = tool('check', f, 'scene')
    ok(p.returncode == 1 and p.stdout == 'scene.period must be a number 8-600\nscene.floor must be a number 0-1\n', 'check: one message a line, exit 1', p.stdout)
    with open(f, 'w') as h:
        json.dump({'effect': 'rain'}, h)
    p = tool('check', f)
    ok(p.returncode == 0 and p.stdout == '', 'check: nothing and exit 0 for a good value')
    p = tool('check', os.path.join(tmp, 'none.json'))
    ok(p.returncode == 2 and p.stderr.startswith('pc-lights: '), 'check: exit 2 without a file')
    x = json.loads(tool('list', '--json').stdout)
    ok([e['name'] for e in x['effects']] == ['drift', 'breathe', 'aurora', 'ember', 'rain', 'sea'] and x['limits'] ==
       {'colors': [2, 8], 'period': [8, 600], 'floor': [0, 1], 'spread': [0, 1], 'breath': 3, 'blend': ['straight', 'wheel']}
       and {e['name']: (e['defaults']['period'], e['defaults']['floor'], e['defaults']['spread']) for e in x['effects']} ==
       {'drift': (60, 1, 0.5), 'breathe': (24, 0.45, 0.5), 'aurora': (40, 0.5, 0.5), 'ember': (20, 0.35, 0.5), 'rain': (14, 0.25, 0.5), 'sea': (30, 0.3, 0.5)}
       and all(E.least(e['name'], 3) <= e['defaults']['period'] and E.least(e['name'], 8) == max(8, e['least'][0] + 8 * e['least'][1]) for e in x['effects'])
       and all(E.least(e['name'], 8, 'wheel') == max(8, e['least_wheel'][0] + 8 * e['least_wheel'][1]) >= E.least(e['name'], 8)
               and e['defaults']['blend'] == 'straight' for e in x['effects'])
       and all(e['text'].endswith('.') and e['defaults']['reverse'] is False for e in x['effects']), 'list --json: names, defaults, limits, one sentence each', x)
    ok(len(tool('list').stdout.splitlines()) == 6 and tool('paint').returncode == 2, 'list in plain words; a wrong call prints the usage')


def sources():
    tree = ast.parse(open(TOOL).read())
    mods = {n.name for x in ast.walk(tree) if isinstance(x, ast.Import) for n in x.names} | {x.module for x in ast.walk(tree) if isinstance(x, ast.ImportFrom)}
    ok(mods <= set(sys.stdlib_module_names), 'only the standard library', mods)
    m = load(LIB, 'lianli-modes.json')
    kinds = {k: v for k, v in m.items() if not k.startswith('_')}
    ok(list(kinds) == ['fan', 'ring', 'strimer', 'strand'] and all(k in m for k in ('_about', '_source', '_refresh')), 'lianli-modes.json: four kinds, and where it comes from')
    ok(all(set(x) - {'per_fan'} == {'min_colors', 'max_colors', 'speed', 'directions'} and 0 <= x['min_colors'] <= x['max_colors'] <= 6
           and x['directions'] in ([], ['Clockwise', 'CounterClockwise']) for k in kinds.values() for x in k.values()), 'every mode has its limits')
    strand = {'Off', 'Rainbow', 'Wave', 'Static', 'Breathing', 'RainbowMorph', 'Paint'}
    ok(set(kinds['strand']) == strand and set(kinds['strimer']) & strand == {'Off'}, 'the six strand modes are not whole-cable modes')
    text = open(os.path.join(LIB, 'lianli-modes.json')).read() + open(TOOL).read()
    ok(not re.search(r'([0-9a-fA-F]{2}:){5}|hid:|/home/', text), 'no serial, MAC, device id or home folder')


# ---- the daemon's compressor --------------------------------------------------------------------------
def squeeze(job):
    e, name, period = job
    cache, out = {}, []
    if '+' in e:            # one per bar
        inner, outer = e.split('+')
        paint = lambda i: [value(inner, name, part='top', offset=i / 10), value(outer, name, part='bottom', period=period, offset=i / 10)]
    else:
        paint = lambda i: [value(e, name, period=period, offset=i / 10)]
    for r in recipes(paint, None if '+' not in e else ['fans.side', 'fans.top', 'fans.bottom']):
        if r['wireless']:
            rung, frames, _ = E.fit(r, cache)
            size = int(subprocess.run([TUZ], input=raw(frames), capture_output=True, check=True).stdout)
            out.append((size, E.packed(frames), sum(r['zones']), e, name, period, rung))
    return out


def compressed():
    if not TUZ:
        print("skip the real compressed sizes: set PCL_TEST_TUZ to a program that prints the daemon's compressed size of its input")
        return
    jobs = [(e, n, p) for e in E.EFFECTS for n in PALETTES for p in (8, None, 600)]
    # Two effects on a fan.
    pairs = ('rain+drift', 'ember+aurora', 'breathe+aurora', 'rain+breathe')
    jobs += [(e, n, p) for e in pairs for n in PALETTES for p in (None, 60)]
    with ProcessPoolExecutor(max_workers=min(8, os.cpu_count() or 1)) as ex:
        rows = [x for out in ex.map(squeeze, jobs) for x in out]
    for e in (*E.EFFECTS, *pairs):
        size, _, leds, _, name, period, rung = max((x for x in rows if x[3] == e), key=lambda x: x[0])
        ok(size <= E.LIMIT, '%s: %d loops, the largest %d of %d bytes' % (e, len([x for x in rows if x[3] == e]), size, E.LIMIT),
           (leds, name, period, rung))
        print('     (%d LEDs, %s, period %s, table %dx%d, frames / %d)' % ((leds, name, period or 'default') + E.LADDER[rung]))
    ok(all(g >= s for s, g, *_ in rows if s > E.LIMIT * 0.6), 'our own estimate is never under the real size near the limit',
       [x[:2] for x in rows if x[1] < x[0]][:3])


if __name__ == '__main__':
    with tempfile.TemporaryDirectory() as T:
        maths()
        flashes()
        loops()
        files(T)
        messages(T)
    sources()
    compressed()
    print('%d passed, %d failed' % (passed, failed))
    sys.exit(1 if failed else 0)
