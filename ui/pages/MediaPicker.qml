pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import QtQuick.Controls as Controls
import qs.Commons as Commons
import qs.Ui as Ui
import "../../js/Format.js" as Format
import "../../js/Icons.js" as Icons
import "../../js/Look.js" as Look
import "../components" as C

// Media picker with sticky source tabs + Search field pinned above the
// scrollable tile grid, so filtering stays reachable even across 60+ items.
Item {
    id: root
    required property var page
    property var screen: null
    property string tab: "theme"
    property var list: null
    property string listState: "idle"
    property string listError: ""
    property int cursor: -1                   // flat index; -2 is Show more
    property bool keyNav: false
    readonly property alias searchText: search.text
    signal tabChosen(string tab)
    signal queryEdited(string text)
    signal chosen(var item)
    signal moreRequested()

    readonly property int overdraw: Commons.Style.space(8)
    readonly property var items: list && Array.isArray(list.items) ? list.items : []
    readonly property var groups: list && Array.isArray(list.groups) ? list.groups : []
    readonly property string shape: screen ? String(screen.shape || "square") : "square"
    readonly property real aspect: Format.screenAspect(screen)
    readonly property int columns: width >= Commons.Style.space(Icons.WIDE_WIDTH)
        ? (shape === "strip" ? 2 : shape === "wide" ? 3 : 4)
        : Format.mediaColumns(shape, width < Commons.Style.space(Icons.NARROW_WIDTH))
    readonly property int gap: Commons.Style.space(8)
    readonly property int cell: Math.floor((Math.max(1, width) - gap * (columns - 1)) / Math.max(1, columns))
    readonly property bool indexing: !!list && !!list.indexing && list.indexing.state === "running"
    readonly property var toolsMissing: list && Array.isArray(list.tools_missing) ? list.tools_missing : []
    readonly property bool hasMore: !!list && Number(list.total) > items.length

    implicitHeight: stickyBar.implicitHeight + Commons.Style.space(10) + gridBody.implicitHeight + Commons.Style.space(12)

    readonly property var sections: {
        const out = []
        const seen = {}
        for (const g of groups) {
            const its = []
            items.forEach((it, i) => { if (String(it.group || "") === String(g.id)) { its.push({ item: it, index: i }); seen[i] = true } })
            if (its.length) out.push({ id: String(g.id), label: String(g.label || ""), items: its })
        }
        const rest = []
        items.forEach((it, i) => { if (!seen[i]) rest.push({ item: it, index: i }) })
        if (rest.length) out.push({ id: "", label: out.length ? "Other files" : "", items: rest })
        if (out.length === 1) out[0].label = ""
        return out
    }
    readonly property var places: {
        const p = []
        sections.forEach((s, si) => s.items.forEach((x, k) => { p[x.index] = { s: si, r: Math.floor(k / columns), c: k % columns } }))
        return p
    }
    readonly property string emptyText: listState === "failed" ? (listError || "This folder can't be read")
        : toolsMissing.length && items.length === 0 ? "Screen editing needs ffmpeg and ImageMagick."
        : items.length > 0 || (listState === "loading" && !list) ? ""
        : search.text.trim() !== "" ? "Nothing matches"
        : indexing ? "Looking through your files…"
        : "Nothing here yet"

    function inUse(it) {
        const m = screen ? screen.media : null
        if (!m) return false
        return (!!it.rel && it.rel === m.rel) || (!!it.path && it.path === m.abs)
    }
    function focusSearch() { search.forceActiveFocus(); search.selectAll() }
    function presetQuery(q) { search.text = q }
    function searchFocused() { return search.activeFocus }
    function scrollToItem(item) {
        if (!item || !item.mapToItem) return
        const y = item.mapToItem(gridScroll.contentItem, 0, 0).y
        if (y < gridScroll.contentY) gridScroll.contentY = Math.max(0, y - Commons.Style.space(4))
        else if (y + item.height > gridScroll.contentY + gridScroll.height)
            gridScroll.contentY = Math.min(y + item.height - gridScroll.height + Commons.Style.space(4), Math.max(0, gridScroll.contentHeight - gridScroll.height))
    }
    function moveCursor(dx, dy) {
        keyNav = true
        if (items.length === 0) { cursor = hasMore ? -2 : -1; return }
        if (cursor < 0) { cursor = cursor === -2 && dy < 0 ? items.length - 1 : 0; return }
        if (dx !== 0) { cursor = Math.max(0, Math.min(items.length - 1, cursor + dx)); return }
        const at = places[cursor]
        if (!at) { cursor = 0; return }
        const order = []
        sections.forEach((s, si) => s.items.forEach((x, k) => order.push({ i: x.index, s: si, r: Math.floor(k / columns), c: k % columns })))
        const rows = []
        for (const o of order) { const key = o.s + ":" + o.r; if (!rows.length || rows[rows.length - 1].key !== key) rows.push({ key: key, cells: [] }); rows[rows.length - 1].cells.push(o) }
        const ri = rows.findIndex(r => r.key === at.s + ":" + at.r)
        const next = ri + dy
        if (next >= rows.length) { if (hasMore) cursor = -2; return }
        if (next < 0) return
        const cells = rows[next].cells
        const best = cells.reduce((b, o) => Math.abs(o.c - at.c) < Math.abs(b.c - at.c) ? o : b, cells[0])
        cursor = best.i
    }
    function activateCursor() {
        if (cursor === -2) { root.moreRequested(); return }
        if (cursor >= 0 && items[cursor]) root.chosen(items[cursor])
    }

    // ---- Sticky tabs + Search bar -----------------------------------------
    ColumnLayout {
        id: stickyBar
        anchors.top: parent.top
        anchors.left: parent.left
        anchors.right: parent.right
        spacing: Commons.Style.space(10)

        C.Segmented {
            id: tabs
            Layout.fillWidth: true
            options: [
                { value: "theme", label: "This theme", tooltip: "Media already in this theme" },
                { value: "library", label: "Library", tooltip: "Your other themes and the L-Connect clips" },
                { value: "files", label: "My files", tooltip: "Your Videos and Pictures folders" }
            ]
            value: root.tab
            fontSize: Commons.Style.font.body
            onChanged: function(v) { root.tabChosen(v) }
        }
        Ui.TextField {
            id: search
            Layout.fillWidth: true
            placeholderText: "Search"
            maximumLength: 80
            inputMethodHints: Qt.ImhNoPredictiveText
            Accessible.name: "Search media"
            onTextEdited: root.queryEdited(text)
            Keys.onDownPressed: { root.page.forceActiveFocus(); root.moveCursor(0, 1) }
            onAccepted: { root.page.forceActiveFocus(); if (root.items.length) { root.keyNav = true; root.cursor = 0 } }
        }
        C.Label {
            Layout.fillWidth: true
            visible: text !== ""
            text: root.indexing && root.items.length > 0
                ? "Looking through your files… " + Number(root.list.indexing.done || 0) + " of " + Number(root.list.indexing.of || 0) : ""
            tone: "muted"
            font.pixelSize: Commons.Style.font.bodySmall
            wrapMode: Text.NoWrap
            elide: Text.ElideRight
        }
        Rectangle {
            Layout.fillWidth: true
            height: 1
            visible: gridScroll.contentY > 2
            color: Look.hairline(Commons.Color.popups.text, 0.14)
        }
    }

    // ---- Scrollable tile grid ---------------------------------------------
    Flickable {
        id: gridScroll
        anchors.top: stickyBar.bottom
        anchors.topMargin: Commons.Style.space(10)
        anchors.bottom: parent.bottom
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.leftMargin: -root.overdraw
        anchors.rightMargin: -root.overdraw
        contentHeight: gridBody.implicitHeight + Commons.Style.space(12)
        clip: true
        boundsBehavior: Flickable.StopAtBounds
        Controls.ScrollBar.vertical: Controls.ScrollBar {
            policy: gridScroll.contentHeight > gridScroll.height ? Controls.ScrollBar.AsNeeded : Controls.ScrollBar.AlwaysOff
        }

        ColumnLayout {
            id: gridBody
            x: root.overdraw
            y: Commons.Style.space(4)
            width: gridScroll.width - root.overdraw * 2
            spacing: 0

            Repeater {
                model: root.sections
                ColumnLayout {
                    id: section
                    required property var modelData
                    required property int index
                    Layout.fillWidth: true
                    Layout.topMargin: Commons.Style.space(index === 0 ? 0 : 18)
                    spacing: Commons.Style.space(8)
                    C.Label {
                        Layout.fillWidth: true
                        visible: section.modelData.label !== ""
                        text: section.modelData.label
                        tone: "muted"
                        font.bold: true
                        font.pixelSize: Commons.Style.font.bodySmall
                        wrapMode: Text.NoWrap
                        elide: Text.ElideRight
                    }
                    GridLayout {
                        Layout.fillWidth: true
                        columns: root.columns
                        columnSpacing: root.gap
                        rowSpacing: Commons.Style.space(12)
                        Repeater {
                            model: section.modelData.items
                            C.MediaTile {
                                id: tile
                                required property var modelData
                                Layout.preferredWidth: root.cell
                                Layout.alignment: Qt.AlignTop
                                implicitWidth: root.cell
                                cellWidth: root.cell
                                item: modelData.item
                                aspect: root.aspect
                                round: root.shape === "round"
                                screenName: root.screen ? Format.screenShort(root.screen) : ""
                                current: root.keyNav && root.cursor === modelData.index
                                inUse: root.inUse(modelData.item)
                                onChosen: { root.cursor = modelData.index; root.chosen(modelData.item) }
                                Component.onCompleted: root.page.register("media:" + modelData.index, tile)
                                Component.onDestruction: root.page.unregister("media:" + modelData.index, tile)
                            }
                        }
                    }
                }
            }

            C.Label {
                Layout.fillWidth: true
                Layout.topMargin: Commons.Style.space(12)
                visible: root.emptyText !== ""
                text: root.emptyText
                tone: "muted"
            }
            C.Label {
                Layout.fillWidth: true
                Layout.topMargin: Commons.Style.space(12)
                visible: !!root.list && root.list.truncated === true && !root.hasMore
                text: "Only the first 5 000 files are listed. Search to find others."
                tone: "muted"
                font.pixelSize: Commons.Style.font.bodySmall
            }
            C.Action {
                id: moreAction
                Layout.topMargin: Commons.Style.space(14)
                visible: root.hasMore
                text: root.listState === "loading" ? "Loading…" : "Show more"
                enabled: root.listState !== "loading"
                tooltipText: root.list ? root.items.length + " of " + Number(root.list.total) + " shown" : ""
                hasCursor: root.keyNav && root.cursor === -2
                onClicked: root.moreRequested()
                Component.onCompleted: root.page.register("media:more", moreAction)
                Component.onDestruction: root.page.unregister("media:more", moreAction)
            }
            Item { Layout.preferredHeight: Commons.Style.space(4) }
        }
    }
}
