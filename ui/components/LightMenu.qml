pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Window
import QtQuick.Controls as Controls
import qs.Commons as Commons
import qs.Ui as Ui
import "../../js/Icons.js" as Icons
import "../../js/Look.js" as Look

// The list of kinds of light a part can have: still ones, our moving ones
// with their own strip playing in the part's colours, then what is built into
// the device: some twenty names, behind one row that opens in place. One per
// page, opened under the control that asked, above it when there is more room
// there. Typing looks through all of it; Down goes into the list.
Controls.Popup {
    id: root
    property var options: []                 // [{value, label, text, effect, group, fold}]
    property string current: ""
    property var colours: []                 // for the strips
    property var defaults: ({})              // effect -> {period, floor, spread, reverse}
    property bool playing: true
    property string placeholder: "Search lights…"
    property Item anchorItem: null
    property int cursor: -1
    property var done: null
    property bool unfolded: false            // the device's own ones are shown

    readonly property bool searchable: options.length > 9
    readonly property string query: searchable ? field.text.trim().toLowerCase() : ""
    readonly property int folded: unfolded || query !== "" ? -1 : options.findIndex(o => o.fold === true)
    readonly property var shownOptions: query !== "" ? options.filter(o => (o.label + " " + o.text + " " + o.group).toLowerCase().indexOf(query) >= 0)
        : folded < 0 ? options
        : options.filter(o => o.fold !== true).concat([{ value: "", label: options[folded].group, text: "", effect: "", group: "", opens: true }])
    readonly property int gap: Commons.Style.space(4)

    // `done(value)` is called with what was picked.
    function openAt(item, list, value, more) {
        const m = more || {}
        anchorItem = item
        options = list
        current = String(value || "")
        unfolded = list.some(o => o.fold === true && o.value === current)
        colours = m.colours || []
        defaults = m.defaults || ({})
        placeholder = m.placeholder || "Search lights…"
        done = m.done || null
        field.text = ""
        cursor = options.findIndex(o => o.value === current)
        open()
    }
    function pick(i) {
        const o = shownOptions[i], f = done
        if (!o) return
        if (o.opens === true) {
            unfolded = true
            cursor = i
            list.positionViewAtIndex(i, ListView.Beginning)
            list.forceActiveFocus()
            return
        }
        close()
        if (f) f(o.value)
    }
    function move(d) {
        const n = shownOptions.length
        if (n === 0) return
        if (cursor <= 0 && d < 0 && searchable) { field.forceActiveFocus(); return }
        cursor = Math.max(0, Math.min(n - 1, cursor + d))
        list.positionViewAtIndex(cursor, cursor === 0 ? ListView.Beginning : ListView.Contain)
    }
    function bottomY() { return opened ? y + height : 0 }

    // Room under and over the control, inside the window.
    readonly property real winH: parent && parent.Window.window ? parent.Window.window.height : 0
    property real roomBelow: 0
    property real roomAbove: 0
    readonly property real want: (searchable ? search.height : 0) + list.contentHeight + topPadding + bottomPadding
    readonly property real tallest: Commons.Style.space(392)
    readonly property bool above: roomBelow < Math.min(want, tallest) && roomAbove > roomBelow
    function place() {
        const host = root.parent
        if (!host || !anchorItem) return
        const at = anchorItem.mapToItem(host, 0, 0), inWin = anchorItem.mapToItem(null, 0, 0)
        roomBelow = winH - inWin.y - anchorItem.height - gap - Commons.Style.space(8)
        roomAbove = inWin.y - gap - Commons.Style.space(8)
        width = Math.min(host.width - gap * 2, Math.max(anchorItem.width, Commons.Style.space(340)))
        x = Math.max(gap, Math.min(host.width - width - gap, at.x))
        height = Math.max(Commons.Style.space(120), Math.min(want, tallest, above ? roomAbove : roomBelow))
        y = above ? at.y - height - gap : at.y + anchorItem.height + gap
    }

    modal: false
    focus: true
    padding: Commons.Style.space(4)
    margins: Commons.Style.space(4)
    closePolicy: Controls.Popup.CloseOnEscape | Controls.Popup.CloseOnPressOutside
    onWantChanged: if (visible) place()
    onWinHChanged: if (visible) place()
    onAboutToShow: place()
    onOpened: {
        place()
        if (cursor >= 0) list.positionViewAtIndex(cursor, ListView.Center)
        if (searchable) field.forceActiveFocus()
        else list.forceActiveFocus()
    }

    background: Ui.BorderSurface {
        color: Commons.Color.background
        radius: Look.cardRadius(Commons.Style.cornerRadius, Commons.Style.space(10))
        borderSpec: Commons.Border.flat(Qt.tint(Commons.Color.background, Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.2)), 1)
    }

    contentItem: FocusScope {
        Item {
            id: search
            visible: root.searchable
            anchors.top: parent.top
            anchors.left: parent.left
            anchors.right: parent.right
            height: visible ? field.implicitHeight + Commons.Style.space(6) : 0
            Ui.TextField {
                id: field
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.top: parent.top
                placeholderText: root.placeholder
                foreground: Commons.Color.popups.text
                accent: Commons.Color.accent
                font.family: Commons.Style.fontFamily
                font.pixelSize: Commons.Style.font.body
                Accessible.name: root.placeholder
                onTextChanged: if (root.opened) { root.cursor = root.query === "" ? root.options.findIndex(o => o.value === root.current) : 0; list.positionViewAtBeginning() }
                Keys.onPressed: function(event) {
                    if (event.key === Qt.Key_Down || event.key === Qt.Key_Tab) {
                        if (root.cursor < 0) root.cursor = 0
                        list.forceActiveFocus()
                        event.accepted = true
                    } else if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) {
                        if (root.query !== "") root.pick(0)
                        else if (root.cursor >= 0) root.pick(root.cursor)
                        event.accepted = true
                    }
                }
            }
        }
        Label {
            anchors.centerIn: list
            visible: list.count === 0
            text: "Nothing matches"
            tone: "muted"
        }
        ListView {
            id: list
            anchors.top: search.bottom
            anchors.bottom: parent.bottom
            anchors.left: parent.left
            anchors.right: parent.right
            clip: true
            boundsBehavior: Flickable.StopAtBounds
            keyNavigationEnabled: false
            // Few enough rows to have them all, so the height is known.
            cacheBuffer: 4000
            model: root.shownOptions
            Controls.ScrollBar.vertical: Controls.ScrollBar {
                policy: list.contentHeight > list.height ? Controls.ScrollBar.AsNeeded : Controls.ScrollBar.AlwaysOff
            }
            Keys.onPressed: function(event) {
                if (event.key === Qt.Key_Down || event.text === "j") root.move(1)
                else if (event.key === Qt.Key_Up || event.text === "k") root.move(-1)
                else if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter || event.key === Qt.Key_Space) root.pick(root.cursor)
                else if (event.key === Qt.Key_Tab || event.key === Qt.Key_Backtab) { if (root.searchable) field.forceActiveFocus() }
                else if (event.text === "/" && root.searchable) field.forceActiveFocus()
                else return
                event.accepted = true
            }

            delegate: Column {
                id: entry
                required property var modelData
                required property int index
                readonly property bool heads: modelData.group !== "" && (index === 0 || !root.shownOptions[index - 1] || root.shownOptions[index - 1].group !== modelData.group)
                readonly property bool chosen: modelData.value !== "" && modelData.value === root.current
                width: ListView.view ? ListView.view.width : 0

                Label {
                    visible: entry.heads
                    width: parent.width
                    leftPadding: Commons.Style.space(8)
                    topPadding: Commons.Style.space(entry.index === 0 ? 4 : 10)
                    bottomPadding: Commons.Style.space(4)
                    text: entry.modelData.group
                    tone: "muted"
                    font.pixelSize: Commons.Style.font.bodySmall
                    wrapMode: Text.NoWrap
                    elide: Text.ElideRight
                    Accessible.role: Accessible.Heading
                }
                Ui.CursorSurface {
                    id: row
                    width: parent.width
                    implicitHeight: lines.implicitHeight + Commons.Style.space(10)
                    height: implicitHeight
                    hasCursor: rowMouse.containsMouse || (root.cursor === entry.index && (list.activeFocus || root.query !== ""))
                    Accessible.role: entry.modelData.opens === true ? Accessible.Button : Accessible.ListItem
                    Accessible.name: entry.modelData.label + (entry.chosen ? ", chosen" : "") + (entry.modelData.text ? ". " + entry.modelData.text : "")
                    Accessible.onPressAction: root.pick(entry.index)

                    Column {
                        id: lines
                        anchors.left: parent.left
                        anchors.right: parent.right
                        anchors.verticalCenter: parent.verticalCenter
                        anchors.leftMargin: Commons.Style.space(8)
                        anchors.rightMargin: Commons.Style.space(8)
                        spacing: Commons.Style.space(2)
                        Item {
                            width: parent.width
                            implicitHeight: name.implicitHeight
                            Label {
                                id: name
                                anchors.left: parent.left
                                anchors.right: strip.visible ? strip.left : opener.visible ? opener.left : parent.right
                                anchors.rightMargin: strip.visible ? Commons.Style.space(8) : 0
                                text: entry.modelData.label
                                tone: entry.chosen ? "accent" : "text"
                                font.bold: entry.chosen
                                wrapMode: Text.NoWrap
                                elide: Text.ElideRight
                                Accessible.ignored: true
                            }
                            Label {
                                id: opener
                                visible: entry.modelData.opens === true
                                anchors.right: parent.right
                                text: Icons.CHEVRON_RIGHT
                                tone: "muted"
                                wrapMode: Text.NoWrap
                                Accessible.ignored: true
                            }
                            EffectStrip {
                                id: strip
                                readonly property var usual: root.defaults[entry.modelData.effect] || ({})
                                visible: entry.modelData.effect !== "" && root.colours.length > 0
                                anchors.right: parent.right
                                anchors.verticalCenter: parent.verticalCenter
                                width: Math.min(Commons.Style.space(136), Math.round(parent.width * 0.5))
                                height: Commons.Style.space(14)
                                most: 20
                                playing: root.playing && root.opened
                                period: Number(usual.period || 30)
                                light: visible ? Object.assign({}, usual, { effect: entry.modelData.effect, colors: root.colours }) : null
                                view: list
                                Accessible.ignored: true
                            }
                        }
                        Label {
                            width: parent.width
                            visible: entry.modelData.text !== ""
                            text: entry.modelData.text
                            tone: "muted"
                            font.pixelSize: Commons.Style.font.bodySmall
                            Accessible.ignored: true
                        }
                    }
                    MouseArea {
                        id: rowMouse
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: root.pick(entry.index)
                    }
                }
            }
        }
    }
}
