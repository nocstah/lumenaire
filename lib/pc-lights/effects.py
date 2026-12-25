#!/usr/bin/env python3
# lib/pc-lights/effects.py — our own moving light: "drift", "breathe",
# "aurora", "ember", "rain" and "sea", and still gradients, drawn LED by LED
# (docs/THEMES.md "Moving light", docs/BACKENDS.md).
#
# An effect is a pure function of the time: the last frame of a loop runs into
# the first, nothing is remembered between frames, and the only randomness is a
# hash of the LED's number. So the same theme always gives the same bytes, and
# parts of the case that play loops of the same length stay in step.
#
# Wireless devices store a loop and play it by themselves, but only up to
# LIMIT compressed bytes. So a loop is drawn from a small table of colours and
# brightness levels: neighbouring LEDs and frames then repeat, which is what
# the compressor lives on. "paint" picks the finest table it expects to fit;
# if the daemon still says "exceeds", "smaller" takes the loop one step down.
#
# js/Effects.js holds the same maths for the panel's live strip.
# tests/effects/run.sh compares the two colour by colour, so change both. The
# maths uses only + - * /, floor and sqrt (the sine is our own), which give the
# same bits everywhere.
#
# CLI (the engine calls these; stdlib only):
#   effects.py paint <eff.json> <caps.json> <bind.json> <out-dir>
#       still.json, index.json and one loop-<n>.json per moving device (a whole
#       SetRgbFrames request); recipes.json is for "smaller" and "describe"
#   effects.py smaller <out-dir>/loop-<n>.json
#       draws that loop again one step down the ladder; exit 1 at the bottom
#   effects.py describe <out-dir>     one line per moving device, for render
#   effects.py list [--json]          the effects with their defaults and limits
#   effects.py check <value.json> [<path>]
#       problems with an effect or gradient value, one a line; exit 1 if any
import fcntl
import json
import math
import os
import re
import sys
import zlib

PERIOD = (8, 600)           # seconds for one whole loop
COLORS = (2, 8)
BLENDS = ('straight', 'wheel')      # how one colour runs into the next
BREATH = 3                  # seconds: no breath is ever shorter
FRAMES = 240                # in a loop, fewer when the period is short
MIN_INTERVAL = 50           # ms per frame: the daemon takes no less
LIMIT = 12288               # compressed bytes a wireless device can hold
# The ladder: colours, brightness levels, and what the number of frames is
# divided by (the time per frame grows by as much, so a loop keeps its length).
LADDER = ((192, 48, 1), (128, 24, 1), (96, 16, 1), (48, 12, 1), (32, 12, 1), (32, 8, 1), (32, 8, 2), (32, 8, 4))
ROLES = ('fans', 'strimers', 'rings', 'ram')

# least: the shortest period, in seconds: so many, and so many more per colour;
# wheel: the same for colours that go round the wheel, by way of bright yellow
# and dark blue, so that each change is a longer one.
# Nothing may flash, so no LED goes half of full light up and down again (or
# down and up) within a second, nor a tenth within a third, in any colours.
# tests/effects/check.py measures that on the finest drawing. The coarser
# tables below move in bigger steps, up to a sixth of full light.
# ram_fps: how often ramdrift.py should draw the RAM (every frame is a write to
# the sticks), enough for that effect's quickest change.
EFFECTS = {
    'drift': {'period': 60, 'floor': 1, 'spread': 0.5, 'least': (2, 1), 'wheel': (0, 3), 'ram_fps': 4,
              'text': 'The colours slide slowly along every light.'},
    'breathe': {'period': 24, 'floor': 0.45, 'spread': 0.5, 'least': (0, 3), 'wheel': (0, 7), 'ram_fps': 8,
                'text': 'The light breathes, and moves to the next colour at each low point.'},
    'aurora': {'period': 40, 'floor': 0.5, 'spread': 0.5, 'least': (7, 1), 'wheel': (34, 2), 'ram_fps': 6,
               'text': 'Slow curtains of colour cross, brighten and fade.'},
    'ember': {'period': 20, 'floor': 0.35, 'spread': 0.5, 'least': (18, 0), 'wheel': (34, 2), 'ram_fps': 8,
              'text': 'Every spot glows and dims on its own, like coals.'},
    'rain': {'period': 14, 'floor': 0.25, 'spread': 0.5, 'least': (11, 1), 'wheel': (13, 2), 'ram_fps': 10,
             'text': 'Soft drops light up here and there on a dim base, and fade.'},
    'sea': {'period': 30, 'floor': 0.3, 'spread': 0.5, 'least': (0, 6), 'wheel': (0, 10), 'ram_fps': 8,
            'text': 'Waves roll through each other: the first colour lies in the troughs, the last on the crests.'},
}


# ---- the maths (js/Effects.js is the same, line by line) ---------------------------------
def rgb(s):
    s = str(s).strip().lstrip('#')
    return [int(s[i:i + 2], 16) for i in (0, 2, 4)]


def frac(t):
    return t - math.floor(t)


def sine(t):
    """sin(2 pi t) from a polynomial: the C library's differs per machine."""
    t = t - math.floor(t + 0.5)
    if t > 0.25:
        t = 0.5 - t
    elif t < -0.25:
        t = -0.5 - t
    z = 4 * t
    q = z * z
    return z * (1.5707963267948966 + q * (-0.6459640975062462 + q * (
        0.07969262624616704 + q * (-0.004681754135318687 + q * 0.00016044118478735984))))


def ease(t):
    t = 0.0 if t < 0 else 1.0 if t > 1 else t
    return t * t * (3 - 2 * t)


def noise(n):
    """A number in 0..1 for a whole number, the same every time."""
    n = (n + 0x9e3779b9) & 0xffffffff
    n = ((n ^ (n >> 16)) * 0x85ebca6b) & 0xffffffff
    n = ((n ^ (n >> 13)) * 0xc2b2ae35) & 0xffffffff
    return (n ^ (n >> 16)) / 4294967296


def widths(stops):
    """How much of the way from each stop to the next the change takes. Two
    colours that meet in grey (yellow and blue) change over a shorter stretch,
    so the grey is a seam and not half the light."""
    k = len(stops)
    least = max(0.45, min(1.0, 0.15 * k))
    out = []
    for j in range(k):
        a, b = stops[j], stops[(j + 1) % k]
        grey = min((a[c] + b[c]) / 2 for c in range(3)) - (min(a) + min(b)) / 2
        out.append(1 - min(1.0, grey / 100) * (1 - least))
    return out


def hsv(c):
    """[r, g, b] 0..255 -> hue in sixths of the wheel (0..6), saturation, value."""
    hi, lo = max(c), min(c)
    d = hi - lo
    if d == 0:
        return 0.0, 0.0, hi
    r, g, b = c
    h = (g - b) / d if hi == r else (b - r) / d + 2 if hi == g else (r - g) / d + 4
    return h + 6 if h < 0 else h, d / hi, hi


def arcs(stops):
    """For "wheel": the way round the colour wheel from each stop to the next, as
    (hue, saturation, value, and how much each changes). The shorter way; when
    both are about as long (within 15 degrees), the one through blue and pink and
    not through lime, so that two shades of a colour never go different ways."""
    out, k = [], len(stops)
    for j in range(k):
        (ha, sa, va), (hb, sb, vb) = hsv(stops[j]), hsv(stops[(j + 1) % k])
        # White and black have no hue: they take the other's.
        if sa == 0:
            ha = hb
        if sb == 0:
            hb = ha
        if va == 0:
            sa = sb
        if vb == 0:
            sb = sa
        up = frac((hb - ha) / 6) * 6
        if up > 3.25 or (up >= 2.75 and frac((1.5 - ha) / 6) * 6 < up):
            up -= 6
        out.append((ha, sa, va, up, sb - sa, vb - va))
    return out


def colour(stops, wide, u, way=None):
    """The colour at u of the closed loop of stops (the last runs into the
    first): straight from one to the next, or round the wheel (way: see arcs)."""
    k = len(stops)
    t = frac(u) * k
    j = min(int(t), k - 1)
    if way:
        h, s, v, dh, ds, dv = way[j]
        f = ease(t - j)
        h, s, v = frac((h + dh * f) / 6) * 6, s + ds * f, v + dv * f
        i = math.floor(h)
        p, q, r = v * (1 - s), v * (1 - s * (h - i)), v * (1 - s * (1 - (h - i)))
        return ([v, r, p], [q, v, p], [p, v, r], [p, q, v], [r, p, v], [v, p, q])[min(i, 5)]
    f = ease((t - j - 0.5) / wide[j] + 0.5)
    a, b = stops[j], stops[(j + 1) % k]
    return [a[c] + (b[c] - a[c]) * f for c in range(3)]


def bright(floor, v):
    """v 0..1 -> floor..1 in steps the eye sees as even."""
    s = math.sqrt(floor)
    s = s + (1 - s) * v
    return s * s


# Each effect gives (u, v) for one LED: its place in the loop of colours, and
# its brightness 0..1 (0 = the floor). x: the LED's place along its line (0..1,
# a ring closes); i: its number on the line; o: how far this part of the case
# is ahead; p: the time, 0..1 of the loop; k: how many colours.
def drift(x, i, o, p, k):
    # With a floor under 1 a slow wave of brightness runs the other way.
    return x + o - p, 0.5 + 0.5 * sine(2 * (x + o) + p)


def breathe(x, i, o, p, k):
    q = k * p + o
    j = math.floor(q)
    f = q - j
    return (j + ease((f - 0.75) / 0.5) + ease((f + 0.25) / 0.5) - 1) / k, 0.5 - 0.5 * sine(f + 0.25)


def aurora(x, i, o, p, k):
    x = x + o
    w = (sine(x + p) + sine(2 * x - p + 0.37) + 0.6 * sine(x + 2 * p + 0.65)) / 2.6
    v = (sine(2 * x + p + 0.1) + 0.7 * sine(x - p + 0.45)) / 1.7
    return p + 0.9 / max(k, 3) * w, 0.5 + 0.5 * v


def coals(k):
    """Ember: how many colours one spot glows through, and how many choices of
    first colour that leaves."""
    span = min(2, k - 1)
    return span, k - span


STEP = 0.6180339887498949


def ember(x, i, o, p, k):
    n = i // 2
    span, homes = coals(k)
    p = p + (2 + STEP) * o          # far enough ahead that no one sees the echo
    # Each speed's spots start a step of the golden ratio apart, a little shaken:
    # as many are bright as dim at any moment, so a cable never dims at once.
    a, b = STEP * n / 2 + 0.25 * noise(n * 2), (1 + STEP) * n / 3 + 0.25 * noise(n * 2 + 1)
    v = 0.5 + (sine((1 + n % 2) * p + a) + 0.6 * sine((3 + n % 3) * p + b)) / 3.2
    return (n % homes + (1 - v) * span) / k, v


def rain(x, i, o, p, k):
    age = frac(p - STEP * i - 0.4 * noise(i * 3) - o * (1 + 8 * noise(i * 3 + 2)))
    v = ease(age / 0.06) * (1 - ease((age - 0.06) / 0.2))
    # A drop has the colour of its place, up to half a stop to either side: it
    # must not run through the colours while it lights up.
    return x + p + (noise(i * 3 + 1) - 0.5) / k, v


def sea(x, i, o, p, k):
    # Four waves of different lengths, two running each way. The height is the
    # colour and the light, as it is in water; squaring it narrows the crests.
    x = x + o
    h = (sine(x + p) + 0.7 * sine(2 * x - p + 0.31) + 0.5 * sine(3 * x + 2 * p + 0.62) + 0.35 * sine(5 * x - 3 * p + 0.13)) / 2.55
    h = (h + 0.75) / 1.55
    h = 0.0 if h < 0 else 1.0 if h > 1 else h
    h = h * (0.35 + 0.65 * h)
    return h * (k - 1) / k, h


DRAW = {'drift': drift, 'breathe': breathe, 'aurora': aurora, 'ember': ember, 'rain': rain, 'sea': sea}


def least(effect, k, blend=None):
    """The shortest period of an effect with k colours."""
    a, b = EFFECTS[effect]['wheel' if blend == 'wheel' else 'least']
    return max(PERIOD[0], a + b * k)


def fill(v):
    """An effect value with the defaults filled in, and a period that's too
    short for it lengthened (theme.jq's light_fill does the same)."""
    d, colors = EFFECTS[v['effect']], v.get('colors') or ['ffffff', 'ffffff']
    out = {k: d[k] if v.get(k) is None else v[k] for k in ('period', 'floor', 'spread')}
    out['period'] = max(out['period'], least(v['effect'], len(colors), v.get('blend')))
    return dict(out, effect=v['effect'], colors=colors, reverse=bool(v.get('reverse')), offset=v.get('offset') or 0,
                **({'blend': 'wheel'} if v.get('blend') == 'wheel' else {}))


def scheme(v, colors):
    """What colour() needs to blend these colours the way v wants."""
    stops = [rgb(c) for c in colors]
    return stops, widths(stops), arcs(stops) if v.get('blend') == 'wheel' else None


def line(v, n, p):
    """(u, v) for the n LEDs of one line at time p (0..1). Every line is drawn
    as a ring, its end running into its start, so it can be turned (see turn)."""
    draw, k = DRAW[v['effect']], len(v['colors'])
    o = v['offset'] * v['spread']
    if v['reverse']:
        return [draw(i / n, i, -o, p, k) for i in range(n - 1, -1, -1)]
    return [draw(i / n, i, o, p, k) for i in range(n)]


def frame(v, n, phase):
    """n colours ([r, g, b], whole numbers) of effect value v at phase (0..1 of
    its period), not drawn from a table: the RAM and the panel's strip."""
    v = fill(v)
    (stops, wide, way), out = scheme(v, v['colors']), []
    for u, b in line(v, n, frac(phase)):
        s = bright(v['floor'], b)
        out.append([math.floor(c * s + 0.5) for c in colour(stops, wide, u, way)])
    return out


def ram_frame(v, sticks, leds, phase):
    """One list of colours (tuples) per RAM stick, for ramdrift.py: the pattern
    runs over all the sticks as one line. phase is the time / the period, mod 1."""
    cs = [tuple(c) for c in frame(v, sticks * leds, phase)]
    return [cs[leds * i:leds * i + leds] for i in range(sticks)]


def gradient(colors, n, closed=False, reverse=False, blend=None):
    """A still gradient over n LEDs: from the first colour to the last, or once
    round a ring and back to the first."""
    stops, wide, way = scheme({'blend': blend}, colors)
    k, out = len(stops), []
    for i in range(n):
        x = i / n if closed else (i / (n - 1) if n > 1 else 0) * (k - 1) / k
        out.append([math.floor(c + 0.5) for c in colour(stops, wide, x, way)])
    return out[::-1] if reverse else out


# ---- where the LEDs are ------------------------------------------------------------------
STRANDS = {88: 4, 116: 4, 132: 6, 174: 6}      # a Strimer's LEDs -> its strands
# The HydroShift II OLED's pump takes 45 LEDs, and its ring is the first 35: the
# rest light nothing (lian-li-linux, rgb/hs2_oled/geometry.rs).
LIT = {'HydroShiftIIOled': (45, 35)}


def layout(cap, role):
    """bars (TL fans: 13 LEDs along the inner bar, then 13 along the outer),
    strands (a cable: strand after strand), ring (a closed loop) or line (any
    other device: one line per zone)."""
    zones = [int(z.get('led_count') or 0) for z in cap.get('zones') or []]
    family = (cap.get('render_profile') or {}).get('family')
    regions = cap.get('effect_regions') or []
    if role.startswith('strimer.'):
        kind = 'strands' if sum(zones) in STRANDS and len(zones) == 1 else 'line'
    elif role.endswith('.ring') or role == 'pump.logo':
        kind = 'ring'
    elif zones and set(zones) == {26} and (family == 'Tl' or 'Top' in regions):
        kind = 'bars'
    else:
        kind = 'line'
    return kind, zones


def lay(r, still=False):
    """The device's lines: [(part, copy, [LED numbers])]. Lines of one length are
    the same line, turned a little per copy. A still gradient is the same on
    every fan; a loop runs through all the fans of a group. LEDs in no line stay
    black."""
    kind, zones = r['layout'], r['zones']
    if kind == 'bars':
        bars = [('top', 0), ('bottom', 13)]
        if still:
            return [(part, 0, [f * 26 + at + i for i in range(13)]) for f in range(len(zones)) for part, at in bars]
        return [(part, at // 13, [f * 26 + at + i for f in range(len(zones)) for i in range(13)]) for part, at in bars]
    if kind == 'strands':
        n = STRANDS[sum(zones)]
        size = sum(zones) // n
        return [('all', s, list(range(s * size, s * size + size))) for s in range(n)]
    out, at = [], 0
    for z, n in enumerate(zones):
        out.append(('all', z, list(range(at, at + min(n, r['lit'] or n)))))
        at += n
    return out


def turn(v, kind, copy, n):
    """How many LEDs a copy of a line is turned: it makes strands and bars differ
    (no drop falls on all six strands at once) and still compresses well."""
    if v['effect'] in ('ember', 'rain'):
        return 8 * copy % n
    # A cable's strands lag one LED each, so colours cross it at a slant.
    return copy % n if kind == 'strands' and v['effect'] in ('drift', 'sea') and v['spread'] > 0 else 0


# ---- loops -------------------------------------------------------------------------------
def timing(period):
    """(frames, ms per frame) of a loop. Only the period decides, so every
    device with the same period has a loop of the same length."""
    ms = period * 1000
    n = min(FRAMES, int(ms // MIN_INTERVAL)) // 8 * 8
    return n, math.floor(ms / n + 0.5)


def heights(colours, levels):
    """The steps from the sea's troughs to its crests, fewer at every step of the ladder."""
    return colours + levels - 1


def table(v, colours, levels):
    """Every colour a loop of v may hold, by number. Ember's colour follows its
    brightness, so its table is a row of twice the levels per first colour; the
    sea's does from the first colour to the last, in one row."""
    stops, wide, way = scheme(v, v['colors'])
    k = len(stops)
    if v['effect'] == 'sea':
        m = heights(colours, levels)
        at = [(b / m * (k - 1) / k, b / m) for b in range(m + 1)]
    elif v['effect'] == 'ember':
        m, (span, homes) = 2 * levels - 1, coals(k)
        at = [((h + (1 - b / m) * span) / k, b / m) for h in range(homes) for b in range(m + 1)]
    else:
        at = [(c / colours, b / (levels - 1)) for c in range(colours) for b in range(levels)]
    return [tuple(math.floor(c * bright(v['floor'], b) + 0.5) for c in colour(stops, wide, u, way)) for u, b in at]


def numbers(v, cells, colours, levels):
    """The table numbers of a line's (u, v) values."""
    if v['effect'] == 'sea':
        m = heights(colours, levels)
        return [int(b * m + 0.5) for _, b in cells]
    if v['effect'] == 'ember':
        m, k = 2 * levels - 1, len(v['colors'])
        return [int(u * k - (1 - b) * coals(k)[0] + 0.5) * (m + 1) + int(b * m + 0.5) for u, b in cells]
    m = levels - 1
    return [int(frac(u) * colours + 0.5) % colours * levels + int(b * m + 0.5) for u, b in cells]


def still(r):
    """What does not move of recipe r: one (r, g, b) per LED."""
    out = [(0, 0, 0)] * sum(r['zones'])
    for p in r['parts']:
        if p['kind'] == 'loop':
            continue
        lines = [x for x in lay(r, True) if p['part'] in ('all', x[0])]
        for fan, (_, _, leds) in enumerate(lines):
            if p['kind'] == 'flat':
                cs = [rgb(p['colors'][min(fan, len(p['colors']) - 1)])] * len(leds)
            else:
                cs = gradient(p['colors'], len(leds), r['layout'] == 'ring', p['reverse'], p.get('blend'))
            for at, c in zip(leds, cs):
                out[at] = tuple(c)
    return out


def draw(r, rung, cache):
    """The frames of recipe r at a step of the ladder: (frames, interval_ms), a
    frame being one (r, g, b) per LED. cache keeps lines that come up again."""
    colours, levels, every = LADDER[rung]
    n, ms = timing(r['period'])
    base = still(r)
    frames = [list(base) for _ in range(n // every)]
    for p in r['parts']:
        if p['kind'] != 'loop':
            continue
        look = table(p, colours, levels)
        for part, copy, leds in lay(r):
            if p['part'] not in ('all', part):
                continue
            key = json.dumps([p, len(leds), n], sort_keys=True)
            if key not in cache:
                cache[key] = [line(p, len(leds), t / n) for t in range(n)]
            step = (key, rung)
            if step not in cache:
                cache[step] = [[look[x] for x in numbers(p, cells, colours, levels)] for cells in cache[key][::every]]
            by = turn(p, r['layout'], copy, len(leds))
            for f, cs in zip(frames, cache[step]):
                for at, c in zip(leds, cs[by:] + cs[:by]):
                    f[at] = c
    return frames, ms * every


def packed(frames):
    """A little more than the daemon's compressor makes of the frames (measured:
    3-30 % more near the limit). Both look back 4096 bytes."""
    z = zlib.compressobj(9, zlib.DEFLATED, -12, 9, zlib.Z_FIXED)
    raw = b''.join(bytes(c) for f in frames for c in f)
    return len(z.compress(raw)) + len(z.flush())


def fit(r, cache):
    """The finest step that should fit the device, as (step, frames, interval)."""
    for rung in range(len(LADDER)):
        frames, ms = draw(r, rung, cache)
        if not r['wireless'] or rung == len(LADDER) - 1 or packed(frames) <= LIMIT:
            return rung, frames, ms


# ---- files -------------------------------------------------------------------------------
def read(path):
    with open(path, encoding='utf-8') as f:
        return json.load(f)


def write(path, text):
    with open(path + '.tmp', 'w', encoding='utf-8') as f:
        f.write(text)
    os.replace(path + '.tmp', path)


def request(r, frames, ms):
    """The SetRgbFrames request, on one line: the daemon reads one a line."""
    seen = {}
    body = ','.join('[' + ','.join(seen.get(c) or seen.setdefault(c, '[%d,%d,%d]' % c) for c in f) + ']' for f in frames)
    return '{"method":"SetRgbFrames","params":{"device_id":%s,"frames":[%s],"interval_ms":%d}}\n' % (
        json.dumps(r['device_id']), body, ms)


def entry(r, name, frames, ms):
    names = dict.fromkeys(p['effect'] for p in r['parts'] if p['kind'] == 'loop')
    return {'device_id': r['device_id'], 'file': name, 'frames': len(frames), 'interval_ms': ms,
            'effect': '+'.join(names), 'table': '%dx%d' % LADDER[r['rung']][:2], 'wireless': r['wireless']}


def flat(eff, role, bar):
    """The plain colours (one per fan) of a fan bar that is not painted."""
    v = ((((eff.get('_roles') or {}).get(role) or {}).get('fans') or {}).get(bar))
    v = [c for c in (v if isinstance(v, list) else [v]) if isinstance(c, str)]
    return v or ['000000']


def recipe(eff, cap, bound):
    """What one device shows, or None when nothing paints it."""
    role = bound.get('role') or ''
    paint = (eff.get('_paint') or {}).get(role)
    if not paint or bound.get('managed') is False:
        return None
    # Some wired hubs take no picture LED by LED, or take one but play no loop
    # (they only know their own effects): those keep the plain colour.
    if cap.get('supports_direct') is False or (cap.get('software_modes') == [] and any(p['kind'] == 'loop' for p in paint)):
        return None
    kind, zones = layout(cap, role)
    parts = {p['part']: p for p in paint}
    if 'all' in parts:
        use = [parts['all']]
    elif kind == 'bars':
        use = [parts.get(b) or {'part': b, 'kind': 'flat', 'colors': flat(eff, role, b)} for b in ('top', 'bottom')]
    elif 'bottom' in parts:             # fans without bars show the outer colour
        use = [dict(parts['bottom'], part='all')]
    else:
        return None
    out = []
    for p in use:
        q = {'part': p['part'], 'kind': p['kind'], 'colors': list(p['colors']), 'reverse': bool(p.get('reverse')),
             **({'blend': 'wheel'} if p.get('blend') == 'wheel' else {})}
        if p['kind'] == 'loop':
            q = dict(fill(p), part=p['part'], kind='loop')
        out.append(q)
    takes, lit = LIT.get((cap.get('render_profile') or {}).get('family'), (0, 0))
    # Two bars share one loop: the slower one's (theme.jq's light_beside). Room
    # for a second, faster round is not there: a group of four fans fills its
    # memory with one.
    return {'device_id': cap['device_id'], 'role': role, 'layout': kind, 'zones': zones, 'parts': out,
            'lit': lit if zones == [takes] and kind == 'ring' else None,
            'period': max([p['period'] for p in out if p['kind'] == 'loop'] or [0]),
            'wireless': cap['device_id'].startswith('wireless:')}


def paint(eff, caps, bind, out):
    caps = caps.get('data', caps) if isinstance(caps, dict) else caps
    os.makedirs(out, exist_ok=True)
    for name in os.listdir(out):
        if re.match(r'(loop-[0-9]+|still|index|recipes)\.json\Z', name):
            os.remove(os.path.join(out, name))
    stills, index, recipes, cache = {}, [], {}, {}
    for cap in caps:
        r = recipe(eff, cap, bind.get(cap['device_id']) or {})
        if r is None or not sum(r['zones']):
            continue
        if r['period']:
            r['rung'], frames, ms = fit(r, cache)
            name = 'loop-%d.json' % len(index)
            write(os.path.join(out, name), request(r, frames, ms))
            index.append(entry(r, name, frames, ms))
            recipes[name] = r
            first = frames[0]
        else:
            first = still(r)
        at, zones = 0, []
        for n in r['zones']:
            zones.append(first[at:at + n])
            at += n
        stills[r['device_id']] = {'zones': zones}
    write(os.path.join(out, 'still.json'), json.dumps(stills) + '\n')
    write(os.path.join(out, 'recipes.json'), json.dumps(recipes) + '\n')
    write(os.path.join(out, 'index.json'), json.dumps(index) + '\n')


def smaller(path):
    """Draws a loop one step down the ladder. False: it is at the bottom."""
    out, name = os.path.split(os.path.abspath(path))
    lock = os.open(out, os.O_RDONLY)            # two loops may be stepped down at once
    try:
        fcntl.flock(lock, fcntl.LOCK_EX)
        recipes = read(os.path.join(out, 'recipes.json'))
        r = recipes[name]
        if r['rung'] + 1 >= len(LADDER):
            return False
        r['rung'] += 1
        frames, ms = draw(r, r['rung'], {})
        write(path, request(r, frames, ms))
        index = [entry(r, name, frames, ms) if e['file'] == name else e for e in read(os.path.join(out, 'index.json'))]
        write(os.path.join(out, 'index.json'), json.dumps(index) + '\n')
        write(os.path.join(out, 'recipes.json'), json.dumps(recipes) + '\n')
    finally:
        os.close(lock)
    return True


def describe(out):
    recipes = read(os.path.join(out, 'recipes.json'))
    lines = []
    for e in read(os.path.join(out, 'index.json')):
        r = recipes[e['file']]
        parts = [p for p in r['parts'] if p['kind'] == 'loop']
        what = ' and '.join('%s%s %s%s' % ({'top': 'inner ', 'bottom': 'outer '}.get(p['part'], ''), p['effect'],
                                           ' '.join(str(c).lstrip('#').lower() for c in p['colors']),
                                           ' round the wheel' if p.get('blend') == 'wheel' else '') for p in parts)
        lines.append('# light loop: %s %s, %g s, %d frames every %d ms, table %s (%s)' % (
            r['role'], what, r['period'], e['frames'], e['interval_ms'], e['table'],
            'the device plays it' if e['wireless'] else 'lianli-daemon plays it'))
    return lines


# ---- the values a theme may hold ---------------------------------------------------------
def names(xs, last='or'):
    return '%s %s %s' % (', '.join(xs[:-1]), last, xs[-1])


def check(v, path='', scene=False):
    """Problems with an effect or gradient value, one string each (empty = fine)."""
    at = path + '.' if path else ''
    keys = ['effect', 'colors', 'period', 'floor', 'spread', 'reverse', 'blend'] + (['roles'] if scene else [])
    if not isinstance(v, dict) or not ('effect' in v or ('gradient' in v and not scene)):
        return ['%s must be an object {%s}%s' % (path or 'the value', ', '.join(keys),
                                                 '' if scene else ' or {gradient, reverse, blend}')]
    errs = []

    def colours(k):
        c = v[k]
        lo = 1 if v.get('effect') == 'breathe' and k == 'colors' else COLORS[0]     # one colour can breathe
        if not isinstance(c, list) or not lo <= len(c) <= COLORS[1] or \
                not all(isinstance(h, str) and re.match(r'#?[0-9a-fA-F]{6}\Z', h) for h in c):
            errs.append('%s%s must be a list of %d-%d colours, each a 6-digit hex' % (at, k, lo, COLORS[1]))

    def number(k, lo, hi):
        x = v.get(k)
        if x is None:
            return
        if isinstance(x, bool) or not isinstance(x, (int, float)) or not lo <= x <= hi:
            errs.append('%s%s must be a number %s-%s' % (at, k, lo, hi))
    if 'gradient' in v:
        if 'effect' in v:
            errs.append('%s has both effect and gradient: keep one' % (path or 'the value'))
        colours('gradient')
        keys, what = ['gradient', 'reverse', 'blend'], 'a gradient'
    else:
        what = 'an effect'
        if v['effect'] not in list(EFFECTS):
            errs.append('%seffect must be %s' % (at, names(list(EFFECTS))))
        if v.get('colors') is not None:
            colours('colors')
        number('period', *PERIOD)
        number('floor', 0, 1)
        number('spread', 0, 1)
        if scene and v.get('roles') is not None:
            r = v['roles']
            if not isinstance(r, list) or not r:
                errs.append('%sroles must be a list of lighting roles or groups (%s)' % (at, ', '.join(ROLES)))
            for x in r if isinstance(r, list) else []:
                if not isinstance(x, str) or not (x in ROLES or x == 'pump.logo' or re.match(r'(fans|strimer)\.|.*\.ring\Z', x)):
                    errs.append('%sroles: %s is not a light an effect can reach (%s, or a role such as fans.side)' % (at, json.dumps(x), ', '.join(ROLES)))
    for k in v:
        if not k.startswith('_') and k not in keys and k not in ('effect', 'gradient'):
            errs.append('%s%s is not a key of %s (%s)' % (at, k, what, ', '.join(keys)))
    if v.get('reverse') is not None and not isinstance(v['reverse'], bool):
        errs.append('%sreverse must be true or false' % at)
    if v.get('blend') is not None and v['blend'] not in BLENDS:
        errs.append('%sblend must be %s' % (at, ' or '.join(BLENDS)))
    return errs


def listing():
    return {'v': 1,
            'effects': [{'name': k, 'text': e['text'],
                         'defaults': {'period': e['period'], 'floor': e['floor'], 'spread': e['spread'], 'reverse': False, 'blend': BLENDS[0]},
                         'least': list(e['least']), 'least_wheel': list(e['wheel'])}
                        for k, e in EFFECTS.items()],
            'gradient': {'text': 'A still blend of colours, LED by LED.', 'defaults': {'reverse': False, 'blend': BLENDS[0]}},
            'limits': {'colors': list(COLORS), 'period': list(PERIOD), 'floor': [0, 1], 'spread': [0, 1], 'breath': BREATH,
                       'blend': list(BLENDS)}}


def main(argv):
    cmd, args = (argv[1] if len(argv) > 1 else ''), argv[2:]
    try:
        if cmd == 'paint' and len(args) == 4:
            paint(read(args[0]), read(args[1]), read(args[2]), args[3])
            return 0
        if cmd == 'smaller' and len(args) == 1:
            return 0 if smaller(args[0]) else 1
        if cmd == 'describe' and len(args) == 1:
            for text in describe(args[0]):
                print(text)
            return 0
        if cmd == 'list' and args in ([], ['--json']):
            if args:
                print(json.dumps(listing()))
            else:
                for k, e in EFFECTS.items():
                    print('%-8s %s (one loop %g s, floor %g, spread %g)' % (k, e['text'], e['period'], e['floor'], e['spread']))
            return 0
        if cmd == 'check' and len(args) in (1, 2):
            path = args[1] if len(args) == 2 else ''
            errs = check(read(args[0]), path, path.split('.')[-1] == 'scene')
            for text in errs:
                print(text)
            return 1 if errs else 0
    except (OSError, ValueError, KeyError, TypeError, AttributeError, IndexError) as e:
        print('pc-lights: effects.py %s: %s: %s' % (cmd, type(e).__name__, e), file=sys.stderr)
        return 2
    print('usage: effects.py paint <eff> <caps> <bind> <out-dir> | smaller <loop> | describe <out-dir> | '
          'list [--json] | check <value.json> [path]', file=sys.stderr)
    return 2


if __name__ == '__main__':
    sys.exit(main(sys.argv))
