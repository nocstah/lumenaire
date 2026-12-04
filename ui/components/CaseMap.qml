pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import qs.Commons as Commons
import "../../js/Format.js" as Format
import "../../js/Icons.js" as Icons
import "../../js/Look.js" as Look

// Interactive spatial PC case map framed inside a sculpted glass-chassis
// container so fans, pump and wide strip screens read clearly as a physical rig.
SurfaceCard {
    id: root
    property var view: null
    property string cursorRole: ""
    property var jobFor: null
    property var failedFor: null
    property var lineFor: null
    signal activated(string role)
    signal register(string role, Item item)

    readonly property int inset: Commons.Style.space(14)
    readonly property int chromeH: Commons.Style.space(28)
    readonly property var screens: view && Array.isArray(view.screens) ? view.screens : []
    readonly property var groupPlace: {
        const m = {}
        const gs = view && view.map && Array.isArray(view.map.groups) ? view.map.groups : []
        for (const g of gs) if (g && g.group) m[g.group] = String(g.place || "")
        return m
    }
    function placeOf(s) {
        const k = String(s.kind || "")
        if (k === "main" || s.wide === true || s.shape === "strip") return "main"
        const p = String(s.place || groupPlace[s.group] || "")
        if (p === "top" || p === "left" || p === "right" || p === "bottom") return p
        if (p === "centre" || p === "center") return "centre"
        return k === "fan" ? "bottom" : "centre"
    }
    readonly property var layout: {
        const W = Math.max(0, Math.floor(width - inset * 2))
        const g = Commons.Style.space(10)
        const sq = Math.round(Math.max(Commons.Style.space(42), Math.min(Commons.Style.space(72), W * 0.135)))
        const at = { top: [], left: [], right: [], centre: [], bottom: [], main: [] }
        for (const s of screens) if (s && s.role) at[placeOf(s)].push(s)
        const byIndex = (a, b) => (Number(a.index) || 0) - (Number(b.index) || 0)
        for (const k of Object.keys(at)) at[k].sort(byIndex)
        const hasL = at.left.length > 0, hasR = at.right.length > 0
        const x0 = hasL ? sq + g : 0
        const cw = Math.max(sq, W - x0 - (hasR ? sq + g : 0))
        const tiles = []
        const put = (s, x, y, w, h) => tiles.push({ role: String(s.role), screen: s, x: Math.round(x), y: Math.round(y), w: Math.round(w), h: Math.round(h) })
        const row = (list, y) => {
            const rw = list.length * sq + (list.length - 1) * g
            let x = x0 + (cw - rw) / 2
            for (const s of list) { put(s, x, y, sq, sq); x += sq + g }
        }
        let y = 0
        if (at.top.length) { row(at.top, 0); y = sq + g }
        const band = y
        let cy = band
        for (const s of at.centre) {
            const a = Format.screenAspect(s)
            let h = 2 * sq + g, w = h * a
            if (w > cw) { w = cw; h = w / a }
            put(s, x0 + (cw - w) / 2, cy, w, h)
            cy += Math.round(h) + g
        }
        if (at.bottom.length) { row(at.bottom, cy); cy += sq + g }
        for (const s of at.main) {
            const a = Format.screenAspect(s)
            const h = cw / a
            put(s, x0, cy, cw, h)
            cy += Math.round(h) + g
        }
        const stack = Math.max(0, cy - g - band)
        const col = n => n > 0 ? n * sq + (n - 1) * g : 0
        const bandH = Math.max(stack, col(at.left.length), col(at.right.length))
        const side = (list, x) => {
            const n = list.length
            const step = n > 1 ? (bandH - sq) / (n - 1) : 0
            list.forEach((s, i) => put(s, x, n > 1 ? band + i * step : band + (bandH - sq) / 2, sq, sq))
        }
        side(at.left, 0)
        side(at.right, W - sq)
        return { tiles: tiles, height: band + bandH }
    }

    implicitHeight: chromeH + layout.height + inset * 2
    Accessible.role: Accessible.Grouping
    Accessible.name: "Case screen map"

    // Subtle PC chassis bezel header bar
    RowLayout {
        anchors.top: parent.top
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.leftMargin: root.inset
        anchors.rightMargin: root.inset
        height: root.chromeH
        spacing: Commons.Style.space(6)

        Label {
            text: Icons.CASE
            tone: "muted"
            font.pixelSize: Commons.Style.font.bodySmall
            wrapMode: Text.NoWrap
            Layout.alignment: Qt.AlignVCenter
        }
        Label {
            text: "Case chassis"
            tone: "muted"
            font.bold: true
            font.pixelSize: Commons.Style.font.bodySmall
            wrapMode: Text.NoWrap
            Layout.alignment: Qt.AlignVCenter
        }
        Item { Layout.fillWidth: true }
        Label {
            text: root.screens.length + (root.screens.length === 1 ? " screen" : " screens")
            tone: "muted"
            font.pixelSize: Math.max(9, Commons.Style.font.bodySmall - 1)
            wrapMode: Text.NoWrap
            Layout.alignment: Qt.AlignVCenter
        }
    }

    Rectangle {
        anchors.top: parent.top
        anchors.topMargin: root.chromeH
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.leftMargin: root.inset
        anchors.rightMargin: root.inset
        height: 1
        color: Look.hairline(Commons.Color.popups.text, 0.08)
    }

    // Inner glass chamber frame
    Item {
        x: root.inset
        y: root.chromeH + root.inset
        width: Math.max(0, root.width - root.inset * 2)
        height: root.layout.height

        Repeater {
            model: root.layout.tiles
            ScreenTile {
                id: tile
                required property var modelData
                x: modelData.x
                y: modelData.y
                width: modelData.w
                height: modelData.h
                screen: modelData.screen
                job: root.jobFor ? root.jobFor(modelData.role) : null
                failed: root.failedFor ? root.failedFor(modelData.role) === true : false
                line: root.lineFor ? root.lineFor(modelData.role) : ""
                current: root.cursorRole === modelData.role
                onActivated: root.activated(modelData.role)
                Component.onCompleted: root.register(modelData.role, tile)
            }
        }
    }
}
