.pragma library
// Contrast arithmetic and shared surface/border color helpers for Lumenaire.
// Every color originates from the active Omarchy theme (`Commons.Color`); tones
// that would fail WCAG AA on the popup background are stepped toward the popup
// text color and memoized so 100+ Label instances do not recompute gamma math.

const _readableCache = {}
let _readableCount = 0

function channel(u) { return u <= 0.03928 ? u / 12.92 : Math.pow((u + 0.055) / 1.055, 2.4) }
function luminance(c) { return 0.2126 * channel(c.r) + 0.7152 * channel(c.g) + 0.0722 * channel(c.b) }
function contrast(a, b) {
    const x = luminance(a), y = luminance(b)
    return (Math.max(x, y) + 0.05) / (Math.min(x, y) + 0.05)
}
function mix(a, b, t) {
    return Qt.rgba(a.r + (b.r - a.r) * t, a.g + (b.g - a.g) * t, a.b + (b.b - a.b) * t, 1)
}
function alpha(c, a) { return Qt.rgba(c.r, c.g, c.b, a) }
function _toColor(c) { return typeof c === "string" ? Qt.color(c) : c }
function _key(c) {
    return Math.round(c.r * 255) + "," + Math.round(c.g * 255) + "," + Math.round(c.b * 255)
}

// fg when it meets `min` contrast against bg, else the first 10% step from fg
// toward `toward` that passes (memoized across the active palette).
function readable(fg, bg, toward, min) {
    const f = _toColor(fg)
    const b = _toColor(bg)
    const tColor = toward !== undefined ? _toColor(toward)
        : (isLight(b) ? Qt.rgba(0.12, 0.12, 0.12, 1) : Qt.rgba(0.95, 0.95, 0.95, 1))
    const target = typeof min === "number" ? min : 4.5
    const k = _key(f) + "|" + _key(b) + "|" + _key(tColor) + "|" + target
    if (_readableCache[k] !== undefined) return _readableCache[k]
    if (_readableCount > 128) {
        for (const p in _readableCache) delete _readableCache[p]
        _readableCount = 0
    }
    let out = tColor
    for (let t = 0; t <= 1.0001; t += 0.1) {
        const c = mix(f, tColor, t)
        if (contrast(c, b) >= target) { out = c; break }
    }
    _readableCache[k] = out
    _readableCount += 1
    return out
}

// Text on a filled surface: whichever of a and b has higher contrast.
function onFill(fill, a, b) { return contrast(a, fill) >= contrast(b, fill) ? a : b }

// Elevated surface, border, and radius tokens derived from the active Omarchy
// theme (`Commons.Color`) so cards, pills, and thermal bars carry clear visual
// hierarchy on both dark and light desktops.
function isLight(bg) { return !!bg && bg.r !== undefined && luminance(bg) > 0.45 }
function _pickAlpha(bgOrAlpha, lightA, darkA) {
    if (typeof bgOrAlpha === "number") return bgOrAlpha
    if (bgOrAlpha && bgOrAlpha.r !== undefined) return isLight(bgOrAlpha) ? lightA : darkA
    return darkA
}
function surfaceFill(text, bgOrAlpha) { return alpha(text, _pickAlpha(bgOrAlpha, 0.055, 0.065)) }
function cardFill(text, bgOrAlpha) { return alpha(text, _pickAlpha(bgOrAlpha, 0.068, 0.078)) }
function surfaceHoverFill(text, bgOrAlpha) { return alpha(text, _pickAlpha(bgOrAlpha, 0.105, 0.12)) }
function pillFill(text, bgOrAlpha) { return alpha(text, _pickAlpha(bgOrAlpha, 0.085, 0.095)) }
function topSheen(bg) {
    return isLight(bg) ? Qt.rgba(1, 1, 1, 0.65) : Qt.rgba(1, 1, 1, 0.09)
}
function hairline(text, bgOrAlpha) { return alpha(text, _pickAlpha(bgOrAlpha, 0.15, 0.13)) }
function strongBorder(text, bgOrAlpha) { return alpha(text, _pickAlpha(bgOrAlpha, 0.26, 0.22)) }
function accentSurface(accent, bgOrAlpha) { return alpha(accent, _pickAlpha(bgOrAlpha, 0.13, 0.15)) }
function accentBorder(accent, a) { return alpha(accent, typeof a === "number" ? a : 0.44) }
function urgentSurface(urgent, bgOrAlpha) { return alpha(urgent, _pickAlpha(bgOrAlpha, 0.11, 0.15)) }
function urgentBorder(urgent, a) { return alpha(urgent, typeof a === "number" ? a : 0.42) }
function heatColor(ratio, accent, urgent) {
    if (ratio >= 0.86) return urgent
    if (ratio >= 0.66) return Qt.rgba(0.95, 0.62, 0.16, 1)
    return accent
}
function cappedRadius(cornerRadius, cap) { return Math.min(cornerRadius, cap) }
function cardRadius(cornerRadius, fallback) {
    const f = typeof fallback === "number" ? fallback : 10
    return cornerRadius > 0 ? Math.min(cornerRadius, Math.max(f, 12)) : f
}
function controlRadius(cornerRadius, fallback) {
    const f = typeof fallback === "number" ? fallback : 7
    return cornerRadius > 0 ? Math.min(cornerRadius, Math.max(f, 8)) : f
}
function pillRadius(h) { return Math.round(h / 2) }
function outerRadius(innerRadius, gap) { return innerRadius > 0 ? innerRadius + gap : 0 }
