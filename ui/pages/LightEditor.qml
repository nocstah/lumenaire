pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import qs.Commons as Commons
import qs.Ui as Ui
import "../../js/Icons.js" as Icons
import "../../js/Light.js" as Light
import "../../js/Look.js" as Look
import "../components" as C

// The light of one part: first its kind (a still colour, a gradient, one of
// our moving lights, or a mode built into the device), then what that kind can
// be set to. A fan's two bars share one light, or have one each; a cable can
// be told strand by strand. A part that follows the moving light of the case
// only says so: its settings are in one place, the card at the top.
ColumnLayout {
    id: root
    required property var unit
    required property var editor

    readonly property var slots: editor.lightSlots(unit)
    // Names only, so the controls outlive the engine's next answer.
    readonly property string slotNames: slots.map(s => s.slot).join(" ")
    readonly property var tags: slotNames === "" ? [] : slotNames.split(" ")
    readonly property string base: "field:" + unit.id + ":"
    readonly property bool canSplit: editor.canSplit(unit)
    readonly property var note: editor.lightNoteFor(unit) || editor.lightWarning(unit)
    readonly property int labelWidth: Commons.Style.space(64)
    spacing: Commons.Style.space(tags.length > 1 && slots.some(s => s.kind !== "colour" && s.kind !== "list") ? 18 : 12)

    component Caption: C.Label {
        tone: "muted"
        font.pixelSize: Commons.Style.font.bodySmall
        wrapMode: Text.NoWrap
        elide: Text.ElideRight
        Layout.preferredWidth: root.labelWidth
        Layout.alignment: Qt.AlignVCenter
    }

    RowLayout {
        id: barsRow
        readonly property string fkey: root.base + "bars"
        Layout.fillWidth: true
        visible: root.canSplit
        spacing: Commons.Style.space(8)
        Caption { text: "Bars" }
        C.Segmented {
            Layout.fillWidth: true
            options: [{ value: "one", label: "Together", tooltip: "The inner and the outer bar have the same light" },
                      { value: "two", label: "Separate", tooltip: "The inner and the outer bar each have their own" }]
            value: root.tags.length > 1 ? "two" : "one"
            cursorIndex: root.editor.keyNav && root.editor.cursorKey === barsRow.fkey ? (root.tags.length > 1 ? 1 : 0) : -1
            onChanged: function(v) { root.editor.cursorKey = barsRow.fkey; root.editor.setSplit(root.unit, v === "two") }
        }
        Component.onCompleted: root.editor.register(fkey, barsRow)
        Component.onDestruction: root.editor.unregister(fkey, barsRow)
    }

    Repeater {
        model: root.tags
        ColumnLayout {
            id: slotBox
            required property string modelData
            readonly property string tag: modelData
            readonly property var slot: root.slots.find(s => s.slot === tag) || root.slots[0] || null
            readonly property string kind: slot ? String(slot.kind || "") : ""
            readonly property string pending: root.editor.kindPending(root.unit, tag)
            readonly property bool follows: !!slot && slot.source === "scene"
            readonly property string sbase: root.base + tag + "."
            Layout.fillWidth: true
            spacing: Commons.Style.space(10)

            RowLayout {
                Layout.fillWidth: true
                spacing: Commons.Style.space(8)
                Caption { text: slotBox.tag === "inner" ? "Inner" : slotBox.tag === "outer" ? "Outer" : "Light" }
                C.DropButton {
                    id: kindButton
                    readonly property string fkey: slotBox.sbase + "kind"
                    Layout.fillWidth: true
                    Layout.maximumWidth: Commons.Style.space(220)
                    text: slotBox.pending !== "" ? Light.choiceTitle(slotBox.pending) : slotBox.slot ? Light.kindTitle(slotBox.kind, slotBox.slot.name) : ""
                    accessibleName: (slotBox.tag === "all" ? "Light" : slotBox.tag === "inner" ? "Inner light" : "Outer light") + ": " + text
                    open: root.editor.lightMenuKey === fkey
                    hasCursor: root.editor.keyNav && root.editor.cursorKey === fkey
                    onClicked: { root.editor.cursorKey = fkey; root.editor.openKinds(root.unit, slotBox.tag, kindButton) }
                    Component.onCompleted: root.editor.register(fkey, kindButton)
                    Component.onDestruction: root.editor.unregister(fkey, kindButton)
                }
                C.Swatch {
                    id: colourCell
                    readonly property string fkey: slotBox.sbase + "colours/0"
                    visible: slotBox.kind === "colour"
                    enabled: slotBox.pending === ""
                    size: Commons.Style.space(26)
                    hex: slotBox.kind === "colour" && slotBox.slot.colours ? String(slotBox.slot.colours.value[0] || "") : ""
                    tooltipText: "Colour" + (hex ? " · #" + hex : "")
                    warn: slotBox.kind === "colour" && slotBox.slot.colours && Array.isArray(slotBox.slot.colours.hints) ? root.editor.warnCount(slotBox.slot.colours.hints[0]) > 0 : false
                    selected: root.editor.pickerKey === fkey
                    hasCursor: root.editor.keyNav && root.editor.cursorKey === fkey
                    onClicked: { root.editor.cursorKey = fkey; root.editor.togglePicker(fkey) }
                    onVisibleChanged: if (visible) root.editor.register(fkey, colourCell); else root.editor.unregister(fkey, colourCell)
                    Component.onCompleted: if (visible) root.editor.register(fkey, colourCell)
                    Component.onDestruction: root.editor.unregister(fkey, colourCell)
                }
                // One colour per fan: the picture of it, not a control.
                Row {
                    visible: slotBox.kind === "list"
                    spacing: Commons.Style.space(3)
                    Repeater {
                        model: slotBox.kind === "list" ? slotBox.slot.colours.value : []
                        Rectangle {
                            required property var modelData
                            width: Commons.Style.space(14)
                            height: width
                            radius: Look.cappedRadius(Commons.Style.cornerRadius, width / 4)
                            color: "#" + Light.norm(modelData)
                            border.width: 1
                            border.color: Commons.Style.normalBorderColor
                        }
                    }
                }
                Item { Layout.fillWidth: true }
            }

            C.Label {
                Layout.fillWidth: true
                visible: text !== ""
                text: slotBox.follows ? "Follows the moving light of the whole case. Pick a light here to give it its own."
                    : slotBox.kind === "list" ? "Each fan has its own colour here. Pick a light to give them one." : ""
                tone: "muted"
                font.pixelSize: Commons.Style.font.bodySmall
            }

            LightControls {
                Layout.fillWidth: true
                visible: hasContent && !slotBox.follows
                enabled: slotBox.pending === ""
                editor: root.editor
                unit: root.unit
                tag: slotBox.tag
                slot: slotBox.follows ? null : slotBox.slot
            }

            Loader {
                Layout.fillWidth: true
                active: slotBox.kind === "strands"
                visible: active
                sourceComponent: Strands { slot: slotBox.slot }
            }
        }
    }

    C.Label {
        Layout.fillWidth: true
        visible: !!root.note
        text: root.note ? String(root.note.text || "") : ""
        tone: root.note && root.note.level === "urgent" ? "urgent" : "muted"
        font.pixelSize: Commons.Style.font.bodySmall
        HoverHandler { id: noteHover }
        Ui.PanelToolTip {
            visible: noteHover.hovered && !!root.note && String(root.note.tip || "") !== ""
            text: root.note ? String(root.note.tip || "") : ""
        }
    }

    // A cable's strands: a small row for each, opened to its own light.
    component Strands: ColumnLayout {
        id: strands
        required property var slot
        spacing: Commons.Style.space(2)
        Repeater {
            model: strands.slot && Array.isArray(strands.slot.strands) ? strands.slot.strands.length : 0
            ColumnLayout {
                id: strand
                required property int index
                readonly property string tag: "s" + index
                readonly property var one: root.editor.lightSlot(root.unit, tag)
                readonly property string fkey: root.base + tag + ".open"
                readonly property bool open: root.editor.isStrandOpen(root.unit, index)
                Layout.fillWidth: true
                spacing: Commons.Style.space(8)

                Ui.CursorSurface {
                    id: head
                    Layout.fillWidth: true
                    Layout.leftMargin: -Commons.Style.space(8)
                    Layout.rightMargin: -Commons.Style.space(8)
                    implicitHeight: headLine.implicitHeight + Commons.Style.space(10)
                    hasCursor: headMouse.containsMouse || (root.editor.keyNav && root.editor.cursorKey === strand.fkey)
                    Accessible.role: Accessible.Button
                    Accessible.name: "Strand " + (strand.index + 1) + ", " + Light.modeTitle(strand.one ? strand.one.name : "") + (strand.open ? ", expanded" : ", collapsed")
                    Accessible.onPressAction: root.editor.toggleStrand(root.unit, strand.index)
                    Component.onCompleted: root.editor.register(strand.fkey, head)
                    Component.onDestruction: root.editor.unregister(strand.fkey, head)
                    RowLayout {
                        id: headLine
                        anchors.left: parent.left
                        anchors.right: parent.right
                        anchors.verticalCenter: parent.verticalCenter
                        anchors.leftMargin: Commons.Style.space(8)
                        anchors.rightMargin: Commons.Style.space(8)
                        spacing: Commons.Style.space(8)
                        Caption { text: "Strand " + (strand.index + 1) }
                        C.Label {
                            text: Light.modeTitle(strand.one ? strand.one.name : "")
                            wrapMode: Text.NoWrap
                            elide: Text.ElideRight
                            Layout.fillWidth: true
                        }
                        Row {
                            spacing: Commons.Style.space(3)
                            Repeater {
                                model: strand.one ? strand.one.colours.value : []
                                Rectangle {
                                    required property var modelData
                                    width: Commons.Style.space(11)
                                    height: width
                                    radius: Look.cappedRadius(Commons.Style.cornerRadius, width / 4)
                                    color: "#" + modelData
                                    border.width: 1
                                    border.color: Commons.Style.normalBorderColor
                                }
                            }
                        }
                        C.Label {
                            text: strand.open ? Icons.CHEVRON_DOWN : Icons.CHEVRON_RIGHT
                            tone: "muted"
                            font.pixelSize: Commons.Style.font.bodySmall
                            wrapMode: Text.NoWrap
                            Accessible.ignored: true
                        }
                    }
                    MouseArea {
                        id: headMouse
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: { root.editor.cursorKey = strand.fkey; root.editor.toggleStrand(root.unit, strand.index) }
                    }
                }
                Loader {
                    Layout.fillWidth: true
                    Layout.leftMargin: Commons.Style.space(12)
                    Layout.bottomMargin: Commons.Style.space(8)
                    active: strand.open && !!strand.one
                    visible: active
                    sourceComponent: ColumnLayout {
                        spacing: Commons.Style.space(10)
                        RowLayout {
                            Layout.fillWidth: true
                            spacing: Commons.Style.space(8)
                            Caption { text: "Light" }
                            C.DropButton {
                                id: modeButton
                                readonly property string mkey: root.base + strand.tag + ".kind"
                                Layout.fillWidth: true
                                Layout.maximumWidth: Commons.Style.space(220)
                                text: Light.modeTitle(strand.one.name)
                                accessibleName: "Strand " + (strand.index + 1) + " light: " + text
                                open: root.editor.lightMenuKey === mkey
                                hasCursor: root.editor.keyNav && root.editor.cursorKey === mkey
                                onClicked: { root.editor.cursorKey = mkey; root.editor.openKinds(root.unit, strand.tag, modeButton) }
                                Component.onCompleted: root.editor.register(mkey, modeButton)
                                Component.onDestruction: root.editor.unregister(mkey, modeButton)
                            }
                            Item { Layout.fillWidth: true }
                        }
                        LightControls {
                            Layout.fillWidth: true
                            editor: root.editor
                            unit: root.unit
                            tag: strand.tag
                            slot: strand.one
                        }
                    }
                }
            }
        }
    }
}
