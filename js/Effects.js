.pragma library
// Our own moving light, for the app's drawing and its strips: the same maths as
// lib/pc-lights/effects.py, line by line, so the strip shows what the case
// will do. The engine's loops are drawn from a small table of colours; the
// strip is not, so it is only a little smoother than the case.
// tests/effects/parity.mjs compares the two colour by colour: change both.
//
// Only + - * /, floor and sqrt are used (the sine is our own), which give the
// same bits in Python, Qt's engine and node. The names, limits and texts to
// show come from the engine (`lumenaire effects --json`), never from here.
//
//   strip({effect, colors, floor, spread, reverse, offset, blend}, n, phase)
//       n colours ("#rrggbb") at a phase, the time divided by the period
//   gradient(colors, n, closed, reverse, blend)    a still gradient, the same way
//   phase(ms, period)                       the phase after ms milliseconds

const FALLBACK = {
    drift: { period: 60, floor: 1, spread: 0.5 },
    breathe: { period: 24, floor: 0.45, spread: 0.5 },
    aurora: { period: 40, floor: 0.5, spread: 0.5 },
    ember: { period: 20, floor: 0.35, spread: 0.5 },
    rain: { period: 14, floor: 0.25, spread: 0.5 },
    sea: { period: 30, floor: 0.3, spread: 0.5 }
}

function rgb(s) {
    const h = String(s).trim().replace(/^#/, "")
    return [parseInt(h.slice(0, 2), 16), parseInt(h.slice(2, 4), 16), parseInt(h.slice(4, 6), 16)]
}

const HEX = "0123456789abcdef"
function hex(c) {
    let out = "#"
    for (let i = 0; i < 3; i++)
        out += HEX.charAt(c[i] >> 4) + HEX.charAt(c[i] & 15)
    return out
}

function frac(t) { return t - Math.floor(t) }

// sin(2 pi t)
function sine(t) {
    t = t - Math.floor(t + 0.5)
    if (t > 0.25) t = 0.5 - t
    else if (t < -0.25) t = -0.5 - t
    const z = 4 * t, q = z * z
    return z * (1.5707963267948966 + q * (-0.6459640975062462 + q * (
        0.07969262624616704 + q * (-0.004681754135318687 + q * 0.00016044118478735984))))
}

function ease(t) {
    t = t < 0 ? 0 : t > 1 ? 1 : t
    return t * t * (3 - 2 * t)
}

// A number in 0..1 for a whole number, the same every time.
function noise(n) {
    n = (n + 0x9e3779b9) >>> 0
    n = Math.imul(n ^ (n >>> 16), 0x85ebca6b) >>> 0
    n = Math.imul(n ^ (n >>> 13), 0xc2b2ae35) >>> 0
    return ((n ^ (n >>> 16)) >>> 0) / 4294967296
}

// How much of the way from each stop to the next the change takes: less when
// the two meet in grey.
function widths(stops) {
    const k = stops.length, least = Math.max(0.45, Math.min(1, 0.15 * k)), out = []
    for (let j = 0; j < k; j++) {
        const a = stops[j], b = stops[(j + 1) % k]
        const mid = Math.min((a[0] + b[0]) / 2, (a[1] + b[1]) / 2, (a[2] + b[2]) / 2)
        const grey = mid - (Math.min(a[0], a[1], a[2]) + Math.min(b[0], b[1], b[2])) / 2
        out.push(1 - Math.min(1, grey / 100) * (1 - least))
    }
    return out
}

// [r, g, b] 0..255 -> hue in sixths of the wheel (0..6), saturation, value.
function hsv(c) {
    const r = c[0], g = c[1], b = c[2], hi = Math.max(r, g, b), d = hi - Math.min(r, g, b)
    if (d === 0) return [0, 0, hi]
    const h = hi === r ? (g - b) / d : hi === g ? (b - r) / d + 2 : (r - g) / d + 4
    return [h < 0 ? h + 6 : h, d / hi, hi]
}

// The way round the colour wheel from each stop to the next: the shorter one, or,
// when both are about as long, the one through blue and pink and not through lime.
function arcs(stops) {
    const k = stops.length, out = []
    for (let j = 0; j < k; j++) {
        const a = hsv(stops[j]), b = hsv(stops[(j + 1) % k])
        // White and black have no hue: they take the other's.
        if (a[1] === 0) a[0] = b[0]
        if (b[1] === 0) b[0] = a[0]
        if (a[2] === 0) a[1] = b[1]
        if (b[2] === 0) b[1] = a[1]
        let up = frac((b[0] - a[0]) / 6) * 6
        if (up > 3.25 || (up >= 2.75 && frac((1.5 - a[0]) / 6) * 6 < up)) up -= 6
        out.push([a[0], a[1], a[2], up, b[1] - a[1], b[2] - a[2]])
    }
    return out
}

// The colour at u of the closed loop of stops, s bright (0..1), as whole numbers.
function colour(stops, wide, u, s, way) {
    const k = stops.length, t = frac(u) * k, j = Math.min(Math.floor(t), k - 1)
    if (way) {
        const w = way[j], f = ease(t - j), h = frac((w[0] + w[3] * f) / 6) * 6, z = w[1] + w[4] * f, v = w[2] + w[5] * f
        const i = Math.floor(h), p = v * (1 - z), q = v * (1 - z * (h - i)), r = v * (1 - z * (1 - (h - i)))
        const c = [[v, r, p], [q, v, p], [p, v, r], [p, q, v], [r, p, v], [v, p, q]][Math.min(i, 5)]
        return [Math.floor(c[0] * s + 0.5), Math.floor(c[1] * s + 0.5), Math.floor(c[2] * s + 0.5)]
    }
    const f = ease((t - j - 0.5) / wide[j] + 0.5), a = stops[j], b = stops[(j + 1) % k]
    return [Math.floor((a[0] + (b[0] - a[0]) * f) * s + 0.5),
            Math.floor((a[1] + (b[1] - a[1]) * f) * s + 0.5),
            Math.floor((a[2] + (b[2] - a[2]) * f) * s + 0.5)]
}

// v 0..1 -> floor..1 in steps the eye sees as even.
function bright(floor, v) {
    let s = Math.sqrt(floor)
    s = s + (1 - s) * v
    return s * s
}

// Ember: how many colours one spot glows through.
function span(k) { return Math.min(2, k - 1) }
// The golden ratio: steps of it spread the spots evenly over the time.
const STEP = 0.6180339887498949

// [u, v] for one LED: its place in the loop of colours, and its brightness.
const DRAW = {
    drift: function (x, i, o, p, k) { return [x + o - p, 0.5 + 0.5 * sine(2 * (x + o) + p)] },
    breathe: function (x, i, o, p, k) {
        const q = k * p + o, j = Math.floor(q), f = q - j
        return [(j + ease((f - 0.75) / 0.5) + ease((f + 0.25) / 0.5) - 1) / k, 0.5 - 0.5 * sine(f + 0.25)]
    },
    aurora: function (x, i, o, p, k) {
        x = x + o
        const w = (sine(x + p) + sine(2 * x - p + 0.37) + 0.6 * sine(x + 2 * p + 0.65)) / 2.6
        const v = (sine(2 * x + p + 0.1) + 0.7 * sine(x - p + 0.45)) / 1.7
        return [p + 0.9 / Math.max(k, 3) * w, 0.5 + 0.5 * v]
    },
    ember: function (x, i, o, p, k) {
        const n = Math.floor(i / 2), w = span(k)
        p = p + (2 + STEP) * o
        const a = STEP * n / 2 + 0.25 * noise(n * 2), b = (1 + STEP) * n / 3 + 0.25 * noise(n * 2 + 1)
        const v = 0.5 + (sine((1 + n % 2) * p + a) + 0.6 * sine((3 + n % 3) * p + b)) / 3.2
        return [(n % (k - w) + (1 - v) * w) / k, v]
    },
    rain: function (x, i, o, p, k) {
        const age = frac(p - STEP * i - 0.4 * noise(i * 3) - o * (1 + 8 * noise(i * 3 + 2)))
        const v = ease(age / 0.06) * (1 - ease((age - 0.06) / 0.2))
        // A drop has the colour of its place, up to half a stop to either side.
        return [x + p + (noise(i * 3 + 1) - 0.5) / k, v]
    },
    // Four waves of different lengths, two running each way.
    sea: function (x, i, o, p, k) {
        x = x + o
        let h = (sine(x + p) + 0.7 * sine(2 * x - p + 0.31) + 0.5 * sine(3 * x + 2 * p + 0.62) + 0.35 * sine(5 * x - 3 * p + 0.13)) / 2.55
        h = (h + 0.75) / 1.55
        h = h < 0 ? 0 : h > 1 ? 1 : h
        h = h * (0.35 + 0.65 * h)
        return [h * (k - 1) / k, h]
    }
}

function known(effect) { return Object.prototype.hasOwnProperty.call(DRAW, effect) }
function or(v, d) { return v === null || v === undefined ? d : v }

function strip(v, n, phase) {
    if (!v || !known(v.effect)) return []
    const d = FALLBACK[v.effect], draw = DRAW[v.effect]
    const given = v.colors && v.colors.length ? v.colors : ["ffffff", "ffffff"]
    const stops = [], out = []
    for (let i = 0; i < given.length; i++) stops.push(rgb(given[i]))
    const wide = widths(stops), way = v.blend === "wheel" ? arcs(stops) : null, k = stops.length, p = frac(phase)
    const floor = or(v.floor, d.floor), o = or(v.offset, 0) * or(v.spread, d.spread)
    for (let j = 0; j < n; j++) {
        const i = v.reverse ? n - 1 - j : j
        const at = draw(i / n, i, v.reverse ? -o : o, p, k)
        out.push(hex(colour(stops, wide, at[0], bright(floor, at[1]), way)))
    }
    return out
}

// Only here: the most any LED changes over one round, 0-255. Colours
// that are nearly alike, at a floor near 1, change too little to be seen: `faint`.
function swing(v) {
    const n = 24, steps = 12, low = [], high = []
    let most = 0
    for (let t = 0; t < steps; t++) {
        const row = strip(v, n, t / steps)
        for (let i = 0; i < row.length; i++) {
            const c = rgb(row[i])
            for (let j = 0; j < 3; j++) {
                const a = i * 3 + j
                low[a] = t === 0 ? c[j] : Math.min(low[a], c[j])
                high[a] = t === 0 ? c[j] : Math.max(high[a], c[j])
                most = Math.max(most, high[a] - low[a])
            }
        }
    }
    return most
}
function faint(v) { return !!v && known(v.effect) && swing(v) < 40 }

function gradient(colors, n, closed, reverse, blend) {
    const stops = [], out = []
    for (let i = 0; i < (colors || []).length; i++) stops.push(rgb(colors[i]))
    if (stops.length < 2) return out
    const wide = widths(stops), way = blend === "wheel" ? arcs(stops) : null, k = stops.length
    for (let i = 0; i < n; i++)
        out.push(hex(colour(stops, wide, closed ? i / n : (n > 1 ? i / (n - 1) : 0) * (k - 1) / k, 1, way)))
    return reverse ? out.reverse() : out
}

function phase(ms, period) { return frac(ms / 1000 / Math.max(1, period || 0)) }
