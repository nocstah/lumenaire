.pragma library
// RFC 6901 JSON Pointer helpers and the RFC 6902 patch subset shared by
// EditorService and ThemeEditor for optimistic draft updates.

function ptrTokens(path) {
    if (!path || path === "/") return []
    return String(path).replace(/^\//, "").split("/").map(t => t.replace(/~1/g, "/").replace(/~0/g, "~"))
}

function ptrEscape(token) {
    return String(token).replace(/~/g, "~0").replace(/\//g, "~1")
}

// The value at a pointer, or undefined.
function ptrGet(obj, path) {
    let cur = obj
    for (const t of ptrTokens(path)) {
        if (cur === null || cur === undefined || typeof cur !== "object") return undefined
        cur = Array.isArray(cur) ? cur[Number(t)] : cur[t]
    }
    return cur
}

function clone(v) {
    return v === undefined ? undefined : JSON.parse(JSON.stringify(v))
}

// Drop empty objects (and empty "roles") after an edit, matching `theme set`.
function prune(obj) {
    if (!obj || typeof obj !== "object" || Array.isArray(obj)) return obj
    for (const k of Object.keys(obj)) {
        const v = obj[k]
        if (v && typeof v === "object" && !Array.isArray(v)) {
            prune(v)
            if (Object.keys(v).length === 0) delete obj[k]
        }
    }
    return obj
}

// A role-alias pointer ("/screens/@screen.fan3/brightness"): the engine
// resolves it against the draft when applied, so the optimistic copy leaves it alone.
function isAliasPtr(path) {
    return ptrTokens(path).some(t => t.charAt(0) === "@")
}

// Apply [{op: add|replace|remove, path, value}] to a copy of obj.
function applyOps(obj, ops) {
    const root = clone(obj) || {}
    for (const o of ops || []) {
        const toks = ptrTokens(o.path)
        if (toks.length === 0 || isAliasPtr(o.path)) continue
        let cur = root
        for (let i = 0; i < toks.length - 1; i++) {
            const t = toks[i]
            const key = Array.isArray(cur) ? Number(t) : t
            if (cur[key] === null || cur[key] === undefined || typeof cur[key] !== "object") {
                if (o.op === "remove") { cur = null; break }
                cur[key] = /^\d+$/.test(toks[i + 1]) ? [] : {}
            }
            cur = cur[key]
        }
        if (cur === null) continue
        const last = toks[toks.length - 1]
        if (o.op === "remove") {
            if (Array.isArray(cur)) cur.splice(Number(last), 1)
            else delete cur[last]
        } else if (Array.isArray(cur)) {
            if (last === "-") cur.push(clone(o.value))
            else if (o.op === "add") cur.splice(Number(last), 0, clone(o.value))
            else cur[Number(last)] = clone(o.value)
        } else {
            cur[last] = clone(o.value)
        }
    }
    return prune(root)
}

// The op `theme set` expects for "set this value" (null = remove): "replace"
// on an array element, else "add" (creates or overwrites a member).
function setOp(path, value) {
    if (value === null || value === undefined) return { op: "remove", path: path }
    const toks = ptrTokens(path)
    return { op: /^\d+$/.test(toks[toks.length - 1] || "") ? "replace" : "add", path: path, value: value }
}

// Queue an op, dropping earlier ops it overwrites (the same path or below).
function queueOp(queue, op) {
    const p = String(op.path)
    return (queue || []).filter(q => q.path !== p && String(q.path).indexOf(p + "/") !== 0).concat([op])
}
