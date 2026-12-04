pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import qs.Commons as Commons
import qs.Ui as Ui
import "../../js/Format.js" as Format
import "../../js/Icons.js" as Icons
import "../../js/Look.js" as Look
import "../components" as C

// One expandable lighting part (or individual device) in the editor's Parts
// list. Tightens nested indentation and drops fixed status column width on
// narrow 360 px panels so labels and colour chips never crowd.
ColumnLayout {
    id: root
    required property var unit
    required property var editor
    property int depth: 0

    readonly property string key: "unit:" + unit.id
    readonly property bool expanded: editor.isExpanded(unit.id)
    readonly property var look: editor.partState(unit)
    readonly property var colours: editor.unitColours(unit)
    readonly property string name: editor.partTitle(unit)
    readonly property bool narrow: width < Commons.Style.space(Icons.NARROW_WIDTH)
    readonly property int indent: depth * Commons.Style.space(narrow ? 14 : 20)
    readonly property int textX: indent + Commons.Style.space(narrow ? 18 : 26)
    readonly property int bleed: Commons.Style.space(8)
    readonly property var kids: editor.childrenOf(unit.id)

    spacing: Commons.Style.space(8)

    Ui.CursorSurface {
        id: header
        Layout.fillWidth: true
        Layout.leftMargin: -root.bleed
        Layout.rightMargin: -root.bleed
        implicitHeight: Math.max(Commons.Style.space(36), headRow.implicitHeight + Commons.Style.space(8))
        hasCursor: headMouse.containsMouse || (root.editor.keyNav && root.editor.cursorKey === root.key)
        activeFocusOnTab: false
        Accessible.role: Accessible.Button
        Accessible.name: root.name + ", " + root.look.text + (root.expanded ? ", expanded" : ", collapsed")
        Accessible.onPressAction: root.editor.toggleExpand(root.unit.id)
        Component.onCompleted: root.editor.register(root.key, header)
        Component.onDestruction: root.editor.unregister(root.key, header)

        RowLayout {
            id: headRow
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            anchors.leftMargin: root.bleed + root.indent
            anchors.rightMargin: root.bleed
            spacing: Commons.Style.space(8)

            C.Label {
                text: Format.partGlyph(root.unit.kind)
                tone: root.expanded ? "accent" : "muted"
                font.pixelSize: Commons.Style.font.title
                wrapMode: Text.NoWrap
                horizontalAlignment: Text.AlignHCenter
                Layout.preferredWidth: Commons.Style.space(18)
                Layout.alignment: Qt.AlignVCenter
                Accessible.ignored: true
            }
            C.Label {
                id: nameLabel
                text: root.name
                font.bold: root.expanded
                wrapMode: Text.NoWrap
                elide: Text.ElideRight
                Layout.fillWidth: true
                Layout.alignment: Qt.AlignVCenter
            }
            Row {
                spacing: Commons.Style.space(3)
                Layout.alignment: Qt.AlignVCenter
                Repeater {
                    model: root.colours.slice(0, 6)
                    Rectangle {
                        required property var modelData
                        width: Commons.Style.space(11)
                        height: Commons.Style.space(11)
                        radius: Look.cappedRadius(Commons.Style.cornerRadius, width / 4)
                        color: "#" + modelData
                        border.width: 1
                        border.color: Commons.Style.normalBorderColor
                    }
                }
            }
            C.Label {
                text: root.look.text
                visible: text !== ""
                tone: root.look.tone
                font.pixelSize: Commons.Style.font.bodySmall
                wrapMode: Text.NoWrap
                horizontalAlignment: Text.AlignRight
                Layout.minimumWidth: root.depth === 0 && !root.narrow ? Commons.Style.space(84) : 0
                Layout.alignment: Qt.AlignVCenter
            }
            C.Label {
                text: root.expanded ? Icons.CHEVRON_DOWN : Icons.CHEVRON_RIGHT
                tone: "muted"
                font.pixelSize: Commons.Style.font.bodySmall
                wrapMode: Text.NoWrap
                Layout.alignment: Qt.AlignVCenter
                Accessible.ignored: true
            }
        }
        MouseArea {
            id: headMouse
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: { root.editor.cursorKey = root.key; root.editor.toggleExpand(root.unit.id) }
        }
        Ui.PanelToolTip {
            readonly property string full: [nameLabel.truncated ? root.name : "", root.look.tip].filter(x => x !== "").join("\n")
            visible: headMouse.containsMouse && full !== ""
            text: full
        }
    }

    Loader {
        Layout.fillWidth: true
        Layout.leftMargin: root.textX
        Layout.bottomMargin: Commons.Style.space(4)
        active: root.expanded
        visible: active
        sourceComponent: root.unit.form === "fan" ? fanForm
            : root.unit.form === "strimer" ? strimerForm
            : root.unit.form === "gradient" ? gradientForm
            : root.unit.form === "readonly" ? readonlyForm
            : colourForm
    }

    C.TextLink {
        id: resetLink
        readonly property string rkey: "reset:" + root.unit.id
        visible: root.expanded && root.look.custom && root.unit.form !== "readonly"
        Layout.leftMargin: root.textX - inset
        text: root.editor.resetLabel(root.unit)
        tooltipText: root.depth > 0 ? "Drop this device's own colours" : "Drop the colours set here and follow Main, Second and Accent"
        hasCursor: root.editor.keyNav && root.editor.cursorKey === rkey
        onClicked: root.editor.resetPart(root.unit.id)
        Component.onCompleted: root.editor.register(rkey, resetLink)
        Component.onDestruction: root.editor.unregister(rkey, resetLink)
    }

    Ui.CursorSurface {
        id: moreRow
        readonly property string mkey: "more:" + root.unit.id
        readonly property bool open: root.editor.isMore(root.unit.id)
        visible: root.expanded && root.kids.length > 0
        Layout.leftMargin: root.textX - Commons.Style.space(8)
        implicitWidth: moreLine.implicitWidth + Commons.Style.space(16)
        implicitHeight: moreLine.implicitHeight + Commons.Style.space(8)
        hasCursor: moreMouse.containsMouse || (root.editor.keyNav && root.editor.cursorKey === mkey)
        Accessible.role: Accessible.Button
        Accessible.name: "Customise each " + (open ? ", open" : "")
        Component.onCompleted: root.editor.register(mkey, moreRow)
        Component.onDestruction: root.editor.unregister(mkey, moreRow)

        Row {
            id: moreLine
            anchors.centerIn: parent
            spacing: Commons.Style.space(4)
            C.Label {
                text: moreRow.open ? Icons.CHEVRON_DOWN : Icons.CHEVRON_RIGHT
                tone: "muted"
                wrapMode: Text.NoWrap
                anchors.verticalCenter: parent.verticalCenter
            }
            C.Label {
                text: "Customise each…"
                wrapMode: Text.NoWrap
                anchors.verticalCenter: parent.verticalCenter
            }
        }
        MouseArea {
            id: moreMouse
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: { root.editor.cursorKey = moreRow.mkey; root.editor.toggleMore(root.unit.id) }
        }
    }

    component Swatches: ColumnLayout {
        id: sw
        required property var names
        spacing: Commons.Style.space(10)
        RowLayout {
            spacing: Commons.Style.space(16)
            Repeater {
                model: sw.names
                C.Swatch {
                    id: cell
                    required property var modelData
                    readonly property string fname: modelData[0]
                    readonly property var view: root.editor.fieldView(root.unit, fname)
                    readonly property string fkey: "field:" + root.unit.id + ":" + fname
                    size: Commons.Style.space(30)
                    hex: view ? String(view.value || "") : ""
                    label: modelData[1]
                    warn: view ? root.editor.warnCount(view.hints) > 0 : false
                    selected: root.editor.pickerKey === fkey
                    hasCursor: root.editor.keyNav && root.editor.cursorKey === fkey
                    onClicked: { root.editor.cursorKey = fkey; root.editor.togglePicker(fkey) }
                    Component.onCompleted: root.editor.register(fkey, cell)
                    Component.onDestruction: root.editor.unregister(fkey, cell)
                }
            }
        }
        Loader {
            Layout.fillWidth: true
            active: sw.names.some(n => root.editor.pickerKey === "field:" + root.unit.id + ":" + n[0])
            visible: active
            sourceComponent: root.editor.pickerComponent
        }
    }

    Component { id: fanForm; Swatches { names: [["inner", "Inner"], ["outer", "Outer"]] } }
    Component { id: colourForm; Swatches { names: [["colour", "Colour"]] } }
    Component { id: strimerForm; StrimerEditor { unit: root.unit; editor: root.editor } }
    Component { id: gradientForm; GradientEditor { unit: root.unit; editor: root.editor } }
    Component {
        id: readonlyForm
        ColumnLayout {
            spacing: Commons.Style.space(8)
            C.Label {
                Layout.fillWidth: true
                readonly property string why: String(root.unit.readonly_reason || "")
                text: /per-fan/i.test(why) ? "Each fan has its own colour here, so they can't be edited as one."
                    : /mode/i.test(why) ? "This part runs a lighting mode the editor can't change."
                    : "The editor can't change this part's colours."
                tone: "muted"
                font.pixelSize: Commons.Style.font.bodySmall
            }
            C.Action {
                id: replaceAction
                readonly property string rkey: "field:" + root.unit.id + ":replace"
                text: "Replace with one colour"
                hasCursor: root.editor.keyNav && root.editor.cursorKey === rkey
                onClicked: root.editor.replaceWithOne(root.unit)
                Component.onCompleted: root.editor.register(rkey, replaceAction)
                Component.onDestruction: root.editor.unregister(rkey, replaceAction)
            }
        }
    }
}
