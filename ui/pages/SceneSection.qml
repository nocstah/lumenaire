pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import qs.Commons as Commons
import qs.Ui as Ui
import "../../js/Effects.js" as Effects
import "../../js/Light.js" as Light
import "../components" as C

// One moving light for the whole case, at the top of the editor's lights:
// which one, how it looks in this theme's colours, and which parts follow it.
// Its colours and settings wait behind "Customise…".
ColumnLayout {
    id: root
    required property var editor

    readonly property var scene: editor.scene
    readonly property string pending: editor.kindPending(editor.sceneUnit, "all")
    readonly property string effect: pending !== "" ? (pending === "off" ? "" : pending) : scene && scene.effect ? String(scene.effect) : ""
    readonly property bool settled: pending === "" && effect !== ""
    readonly property var slot: editor.lightSlot(editor.sceneUnit, "all")
    readonly property var info: Light.effectInfo(editor.limits, effect)
    readonly property var note: editor.lightNoteFor(editor.sceneUnit)
    readonly property var own: scene && Array.isArray(scene.own) ? scene.own : []
    // Every part has a light of its own: picking one here changes nothing on
    // the case, so it is drawn dimmed and still until the parts follow it.
    readonly property bool unheard: effect !== "" && Light.unheard(scene, parts)
    readonly property var parts: editor.view && Array.isArray(editor.view.roles) ? editor.view.roles : []
    // Every answer of the engine brings the same list again: only new words make
    // new chips, so the one under the pointer stays.
    readonly property string words: JSON.stringify(Light.effectOptions(editor.limits.effects, "None", "Every light keeps still, or has its own"))
    readonly property var choices: JSON.parse(words)
    spacing: Commons.Style.space(8)

    C.SectionHeader {
        Layout.topMargin: Commons.Style.space(18)
        text: Light.MOVING
    }
    C.SurfaceCard {
        Layout.fillWidth: true
        implicitHeight: col.implicitHeight + Commons.Style.space(12) * 2

        ColumnLayout {
            id: col
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.top: parent.top
            anchors.margins: Commons.Style.space(12)
            spacing: Commons.Style.space(10)

            C.Segmented {
                id: chips
                Layout.fillWidth: true
                options: root.choices
                value: root.effect || "off"
                cursorIndex: root.editor.keyNav && root.editor.cursorKey === "scene" ? Math.max(0, options.findIndex(o => o.value === value)) : -1
                onChanged: function(v) { root.editor.cursorKey = "scene"; root.editor.setScene(v) }
                Component.onCompleted: root.editor.register("scene", chips)
                Component.onDestruction: root.editor.unregister("scene", chips)
            }

            C.EffectStrip {
                id: strip
                Layout.fillWidth: true
                visible: root.effect !== ""
                enabled: !root.unheard
                playing: root.editor.shown && !root.unheard
                // Before the engine's answer: the usual pace, in the theme's colours.
                readonly property var usual: root.info && root.info.defaults ? root.info.defaults : ({})
                function value(name) {
                    const s = root.settled && root.slot && root.slot.settings ? root.slot.settings[name] : null
                    return s && s.value !== null && s.value !== undefined ? s.value : usual[name]
                }
                period: Math.max(Number(value("period") || 40), root.settled && root.slot ? Light.shortestRound(root.slot, root.editor.limits, root.slot.colours.value.length) : 0)
                offsets: Light.sceneOffsets(root.scene, root.parts)
                light: root.effect === "" ? null : { effect: root.effect,
                    colors: root.settled && root.slot ? root.slot.colours.value : root.editor.movingColours(),
                    floor: value("floor"), spread: value("spread"), reverse: value("reverse") === true, blend: value("blend") }
                accessibleName: Light.title(root.effect) + " in this theme's colours"
            }

            ColumnLayout {
                Layout.fillWidth: true
                spacing: Commons.Style.space(4)
                C.Label {
                    Layout.fillWidth: true
                    visible: !!root.info && root.effect !== "" && !root.unheard
                    text: !root.info ? "" : Effects.faint(strip.light) ? Light.title(root.effect) + " hardly shows here: the colours are nearly alike. Add one under Customise…"
                        : String(root.info.text || "")
                    font.pixelSize: Commons.Style.font.bodySmall
                }
                C.Label {
                    id: whoLine
                    readonly property var who: Light.sceneWords(root.scene, root.parts)
                    Layout.fillWidth: true
                    visible: root.pending === ""
                    text: who.text
                    tone: root.unheard ? "text" : "muted"
                    font.pixelSize: Commons.Style.font.bodySmall
                    HoverHandler { id: whoHover }
                    Ui.PanelToolTip { visible: whoHover.hovered && whoLine.who.tip !== ""; text: whoLine.who.tip }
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
            }

            Flow {
                Layout.fillWidth: true
                visible: root.settled
                spacing: Commons.Style.space(8)
                C.Action {
                    id: followAction
                    visible: root.settled && root.own.length > 0
                    text: "Let every part follow"
                    kind: root.unheard ? "primary" : "secondary"
                    fontSize: Commons.Style.font.bodySmall
                    tooltipText: "Drops the lights this theme sets on " + Light.listed(Light.partWords(root.own, root.parts))
                    hasCursor: root.editor.keyNav && root.editor.cursorKey === "scene-follow"
                    onClicked: { root.editor.cursorKey = "scene-follow"; root.editor.followScene() }
                    Component.onCompleted: root.editor.register("scene-follow", followAction)
                    Component.onDestruction: root.editor.unregister("scene-follow", followAction)
                }
                C.MoreRow {
                    id: moreRow
                    least: followAction.implicitHeight
                    accessibleName: "Customise the moving light"
                    open: root.editor.sceneOpen
                    marked: root.editor.keyNav && root.editor.cursorKey === "scene-more"
                    onClicked: { root.editor.cursorKey = "scene-more"; root.editor.toggleSceneOpen() }
                    Component.onCompleted: root.editor.register("scene-more", moreRow)
                    Component.onDestruction: root.editor.unregister("scene-more", moreRow)
                }
            }

            Loader {
                Layout.fillWidth: true
                active: root.settled && root.editor.sceneOpen && !!root.slot
                visible: active
                sourceComponent: LightControls {
                    editor: root.editor
                    unit: root.editor.sceneUnit
                    tag: "all"
                    slot: root.slot
                    showStrip: false
                }
            }
        }
    }
}
