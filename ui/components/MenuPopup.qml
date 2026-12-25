pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls as Controls
import QtQuick.Layouts
import qs.Commons as Commons
import qs.Ui as Ui
import "../../js/Look.js" as Look

// Context menu anchored safely to a persistent container (NEVER reparents to
// Repeater delegates that could be destroyed during a model refresh). Computes
// coordinates via `anchorItem.mapToItem(root.parent, ...)` and flips above if
// there is not enough room below.
Controls.Popup {
    id: root
    property var items: []
    property string note: ""
    property int cursor: 0
    property bool keyNav: false
    property Item anchorItem: null
    signal chosen(string key)

    readonly property var enabledItems: (items || []).map((it, i) => ({ it: it, i: i })).filter(x => x && x.it && x.it.enabled !== false)

    function openAt(item) {
        anchorItem = item || null
        cursor = 0
        keyNav = false
        place()
        open()
    }
    function bottomY() { return opened ? y + height : 0 }
    function place() {
        const host = root.parent
        if (!host) return
        const w = implicitWidth, h = implicitHeight
        const gap = Commons.Style.space(4)
        const margin = Commons.Style.space(4)
        if (!anchorItem || !anchorItem.visible) {
            x = Math.max(margin, host.width - w - margin)
            y = Commons.Style.space(36)
            return
        }
        const pt = anchorItem.mapToItem(host, 0, 0)
        const winH = host.Window.window ? host.Window.window.height : host.height
        const winPt = anchorItem.mapToItem(null, 0, 0)
        const desiredX = pt.x + anchorItem.width - w
        x = Math.max(margin, Math.min(host.width - w - margin, desiredX))
        const belowWinY = winPt.y + anchorItem.height + gap
        if (belowWinY + h > winH - Commons.Style.space(8) && winPt.y - h - gap > Commons.Style.space(4)) {
            y = Math.max(margin, pt.y - h - gap)
        } else {
            y = pt.y + anchorItem.height + gap
        }
    }
    function move(d) {
        const list = enabledItems
        if (list.length === 0) return
        if (!keyNav) { keyNav = true; cursor = list[0].i; return }
        let k = list.findIndex(x => x.i === cursor)
        k = Math.max(0, Math.min(list.length - 1, (k < 0 ? 0 : k) + d))
        cursor = list[k].i
    }
    function pick(i) {
        const it = items[i]
        if (!it || it.enabled === false) return
        close()
        chosen(String(it.key))
    }

    modal: false
    focus: true
    padding: Commons.Style.space(4)
    margins: Commons.Style.space(4)
    closePolicy: Controls.Popup.CloseOnEscape | Controls.Popup.CloseOnPressOutside
    implicitWidth: Math.min(Commons.Style.space(264), Math.max(Commons.Style.space(184), content.implicitWidth + leftPadding + rightPadding))
    onAboutToShow: place()
    onImplicitWidthChanged: if (opened) place()
    onImplicitHeightChanged: if (opened) place()
    onOpened: { place(); keys.forceActiveFocus() }

    background: Ui.BorderSurface {
        color: Commons.Color.background
        radius: Look.cardRadius(Commons.Style.cornerRadius, Commons.Style.space(10))
        borderSpec: Commons.Border.flat(Qt.tint(Commons.Color.background, Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.2)), 1)
    }

    contentItem: FocusScope {
        id: keys
        implicitWidth: content.implicitWidth
        implicitHeight: content.implicitHeight
        Keys.onPressed: function(event) {
            if (event.key === Qt.Key_Down || event.text === "j" || event.key === Qt.Key_Tab) { root.move(1); event.accepted = true }
            else if (event.key === Qt.Key_Up || event.text === "k" || event.key === Qt.Key_Backtab) { root.move(-1); event.accepted = true }
            else if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter || event.key === Qt.Key_Space) {
                if (root.keyNav) root.pick(root.cursor)
                else root.move(1)
                event.accepted = true
            }
        }

        ColumnLayout {
            id: content
            width: parent.width
            spacing: Commons.Style.space(2)

            Label {
                Layout.fillWidth: true
                Layout.leftMargin: Commons.Style.space(8)
                Layout.rightMargin: Commons.Style.space(8)
                Layout.topMargin: Commons.Style.space(4)
                Layout.bottomMargin: Commons.Style.space(4)
                visible: root.note !== ""
                text: root.note
                tone: "muted"
                font.pixelSize: Commons.Style.font.bodySmall
            }

            Repeater {
                model: root.items
                Ui.CursorSurface {
                    id: row
                    required property var modelData
                    required property int index
                    readonly property bool on: modelData.enabled !== false
                    Layout.fillWidth: true
                    implicitWidth: rowLine.implicitWidth + Commons.Style.space(16)
                    implicitHeight: Commons.Style.spacing.controlHeight
                    hasCursor: on && (rowMouse.containsMouse || (root.keyNav && root.cursor === index))
                    opacity: on ? 1 : 0.45
                    Accessible.role: Accessible.MenuItem
                    Accessible.name: String(modelData.label || "")
                    Accessible.onPressAction: root.pick(index)

                    RowLayout {
                        id: rowLine
                        anchors.left: parent.left
                        anchors.right: parent.right
                        anchors.verticalCenter: parent.verticalCenter
                        anchors.leftMargin: Commons.Style.space(8)
                        anchors.rightMargin: Commons.Style.space(8)
                        spacing: Commons.Style.space(8)
                        Label {
                            text: String(row.modelData.glyph || "")
                            visible: text !== ""
                            tone: row.modelData.danger ? "urgent" : "muted"
                            font.pixelSize: Commons.Style.font.title
                            wrapMode: Text.NoWrap
                            Layout.preferredWidth: Commons.Style.space(16)
                            Accessible.ignored: true
                        }
                        Label {
                            text: String(row.modelData.label || "")
                            tone: row.modelData.danger ? "urgent" : "text"
                            wrapMode: Text.NoWrap
                            elide: Text.ElideRight
                            Layout.fillWidth: true
                            Accessible.ignored: true
                        }
                    }

                    MouseArea {
                        id: rowMouse
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: row.on ? Qt.PointingHandCursor : Qt.ArrowCursor
                        onEntered: if (row.on) { root.keyNav = false; root.cursor = row.index }
                        onClicked: root.pick(row.index)
                    }
                    Ui.PanelToolTip {
                        visible: rowMouse.containsMouse && String(row.modelData.tip || "") !== ""
                        text: String(row.modelData.tip || "")
                    }
                }
            }
        }
    }
}
