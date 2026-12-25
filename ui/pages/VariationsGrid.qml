pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import qs.Commons as Commons
import qs.Ui as Ui
import "../components" as C

// The theme in a few related colours, in the editor's Colours card. A click
// gives the draft that one, so it shows on the case like any other edit;
// "Original" brings back the lights as they were.
ColumnLayout {
    id: root
    required property var editor

    readonly property var variations: editor.variations
    readonly property string now: editor.variationNow
    readonly property var info: (variations || []).find(v => v && v.name === now) || null
    readonly property var note: editor.variationNote
    readonly property bool none: variations !== null && variations.length < 2
    spacing: Commons.Style.space(8)

    GridLayout {
        id: grid
        Layout.fillWidth: true
        visible: root.variations !== null && !root.none
        columns: Math.max(2, Math.min(4, Math.floor((root.width + columnSpacing) / (Commons.Style.space(92) + columnSpacing))))
        columnSpacing: Commons.Style.space(6)
        rowSpacing: Commons.Style.space(8)
        uniformCellWidths: true
        Component.onCompleted: root.editor.register("variations", grid)
        Component.onDestruction: root.editor.unregister("variations", grid)

        Repeater {
            model: root.variations || []
            C.VariationTile {
                required property var modelData
                Layout.fillWidth: true
                colours: modelData.colors || []
                title: String(modelData.title || "")
                text: String(modelData.text || "")
                selected: modelData.name === root.now
                hasCursor: selected && root.editor.keyNav && root.editor.cursorKey === "variations"
                onClicked: { root.editor.cursorKey = "variations"; root.editor.setVariation(String(modelData.name)) }
            }
        }
    }
    C.Label {
        Layout.fillWidth: true
        text: root.note ? String(root.note.text || "") : root.variations === null ? "Working them out…"
            : root.none ? "These colours have no variations to offer." : root.info ? String(root.info.text || "")
            : "Changed since you picked one. The next one keeps your changes."
        tone: root.note && root.note.level === "urgent" ? "urgent" : "muted"
        font.pixelSize: Commons.Style.font.bodySmall
        HoverHandler { id: noteHover }
        Ui.PanelToolTip {
            visible: noteHover.hovered && !!root.note && String(root.note.tip || "") !== ""
            text: root.note ? String(root.note.tip || "") : ""
        }
    }
}
