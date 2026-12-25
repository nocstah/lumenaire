pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import qs.Commons as Commons
import "../../js/Effects.js" as Effects
import "../../js/Icons.js" as Icons
import "../../js/Light.js" as Light
import "../components" as C

// What one light can be set to besides its kind: its colours and only the
// settings that kind has, in the engine's own limits. The same controls serve
// a whole part, one bar of a fan, one strand of a cable and the moving light
// of the whole case. A moving light of one part shows its strip and colours;
// "How it moves" opens the rest.
ColumnLayout {
    id: root
    required property var editor
    required property var unit
    required property string tag             // the slot: all, inner, outer, or s0… for a strand
    required property var slot
    property bool showStrip: true
    property var offsets: [slot && slot.offset !== null && slot.offset !== undefined ? Number(slot.offset) : 0]
    property bool closedLoop: unit.kind === "ring"

    readonly property string base: "field:" + unit.id + ":" + tag + "."
    readonly property string kind: slot ? String(slot.kind || "") : ""
    readonly property var colours: slot && slot.colours && Array.isArray(slot.colours.value) ? slot.colours.value : []
    readonly property var range: Light.colourRange(slot)
    readonly property bool takesColours: kind !== "colour" && kind !== "list" && kind !== "strands" && range[1] > 0
    readonly property int openColour: {
        const k = String(editor.pickerKey), b = base + "colours/"
        return k.indexOf(b) === 0 ? Number(k.slice(b.length)) : -1
    }
    // Names only: the controls stay while their values change under them.
    readonly property string settingNames: Light.settingsOf(slot).join(" ")
    readonly property var sliders: settingNames === "" ? [] : settingNames.split(" ").filter(Light.isSlider)
    readonly property var choices: settingNames === "" ? [] : settingNames.split(" ").filter(n => !Light.isSlider(n))
    readonly property int labelWidth: Commons.Style.space(64)
    readonly property bool twoColumns: width >= Commons.Style.space(420)
    readonly property bool drawn: showStrip && (kind === "effect" || (kind === "gradient" && colours.length > 1))
    readonly property bool hasContent: drawn || takesColours || settingNames !== "" || openColour >= 0

    readonly property bool folds: Light.folds(slot)
    readonly property bool settingsOpen: !folds || editor.isSettingsOpen(unit, tag)

    function setting(name) { return slot && slot.settings ? slot.settings[name] || null : null }
    function settingRange(name) {
        const s = setting(name), r = s && s.range ? s.range.map(Number) : name === "speed" || name === "brightness" ? [0, 4] : [0, 1]
        return name === "period" ? [Math.max(r[0], Light.shortestRound(slot, editor.limits, colours.length)), r[1]] : r
    }
    spacing: Commons.Style.space(10)
    visible: hasContent

    component Caption: C.Label {
        tone: "muted"
        font.pixelSize: Commons.Style.font.bodySmall
        wrapMode: Text.NoWrap
        Layout.preferredWidth: root.labelWidth
        Layout.alignment: Qt.AlignVCenter
    }

    C.EffectStrip {
        id: strip
        Layout.fillWidth: true
        visible: root.drawn
        playing: root.editor.shown
        period: root.setting("period") ? Math.max(Number(root.setting("period").value), root.settingRange("period")[0]) : 40
        offsets: root.offsets
        light: !root.drawn ? null
            : root.kind === "gradient" ? { gradient: root.colours, reverse: !!root.setting("reverse") && root.setting("reverse").value === true, closed: root.closedLoop, blend: root.setting("blend") ? String(root.setting("blend").value) : "" }
            : { effect: root.slot.name, colors: root.colours,
                floor: root.setting("floor") ? Number(root.setting("floor").value) : null,
                spread: root.setting("spread") ? Number(root.setting("spread").value) : null,
                reverse: !!root.setting("reverse") && root.setting("reverse").value === true,
                blend: root.setting("blend") ? String(root.setting("blend").value) : "" }
        accessibleName: Light.kindTitle(root.kind, root.slot ? root.slot.name : "") + " in this light's colours"
    }

    C.Label {
        Layout.fillWidth: true
        visible: root.drawn && root.kind === "effect" && Effects.faint(strip.light)
        text: Light.title(root.slot ? root.slot.name : "") + " hardly shows here: the colours are nearly alike."
        tone: "muted"
        font.pixelSize: Commons.Style.font.bodySmall
    }

    // colours
    RowLayout {
        Layout.fillWidth: true
        visible: root.takesColours
        spacing: Commons.Style.space(8)
        Caption {
            text: root.range[1] === 1 ? "Colour" : "Colours"
            Layout.alignment: Qt.AlignTop
            Layout.topMargin: Commons.Style.space(8)
        }
        Flow {
            Layout.fillWidth: true
            spacing: Commons.Style.space(4)
            Repeater {
                model: root.takesColours ? root.colours.length : 0
                C.Swatch {
                    id: cell
                    required property int index
                    readonly property string fkey: root.base + "colours/" + index
                    readonly property var hints: root.slot && root.slot.colours && Array.isArray(root.slot.colours.hints) ? root.slot.colours.hints[index] : null
                    size: Commons.Style.space(26)
                    hex: String(root.colours[index] || "")
                    tooltipText: (root.colours.length > 1 ? "Colour " + (index + 1) : "Colour") + (hex ? " · #" + hex : "")
                    warn: root.editor.warnCount(hints) > 0
                    selected: root.editor.pickerKey === fkey
                    hasCursor: root.editor.keyNav && root.editor.cursorKey === fkey
                    onClicked: { root.editor.cursorKey = fkey; root.editor.togglePicker(fkey) }
                    Component.onCompleted: root.editor.register(fkey, cell)
                    Component.onDestruction: root.editor.unregister(fkey, cell)
                }
            }
            C.IconButton {
                id: addButton
                readonly property string fkey: root.base + "add"
                visible: root.range[1] > root.range[0]
                glyph: Icons.PLUS
                tooltipText: enabled ? "Add a colour" : "At most " + root.range[1] + " colours"
                enabled: root.colours.length < root.range[1]
                hasCursor: root.editor.keyNav && root.editor.cursorKey === fkey
                onClicked: { root.editor.cursorKey = fkey; root.editor.addColour(root.unit, root.tag) }
                Component.onCompleted: root.editor.register(fkey, addButton)
                Component.onDestruction: root.editor.unregister(fkey, addButton)
            }
            C.TextLink {
                id: colourReset
                readonly property string fkey: root.base + "palette"
                visible: root.editor.canFollowPalette(root.unit, root.tag)
                height: addButton.visible ? addButton.height : implicitHeight
                text: "Use theme colours"
                tooltipText: "Drop the colours picked here and follow Main, Second and Accent"
                hasCursor: root.editor.keyNav && root.editor.cursorKey === fkey
                onClicked: root.editor.followPalette(root.unit, root.tag)
                Component.onCompleted: root.editor.register(fkey, colourReset)
                Component.onDestruction: root.editor.unregister(fkey, colourReset)
            }
        }
    }

    Loader {
        Layout.fillWidth: true
        active: root.openColour >= 0
        visible: active
        sourceComponent: root.editor.pickerComponent
    }
    RowLayout {
        Layout.fillWidth: true
        visible: root.takesColours && root.openColour >= 0 && root.colours.length > 1
        spacing: Commons.Style.space(8)
        C.Action {
            text: "Remove this colour"
            fontSize: Commons.Style.font.bodySmall
            visible: root.range[1] > root.range[0]
            enabled: root.colours.length > root.range[0]
            tooltipText: enabled ? "" : "It needs at least " + root.range[0] + (root.range[0] === 1 ? " colour" : " colours")
            onClicked: root.editor.removeColour(root.unit, root.tag, root.openColour)
        }
        C.IconButton {
            glyph: Icons.ARROW_LEFT
            tooltipText: "Move it earlier"
            enabled: root.openColour > 0
            onClicked: root.editor.moveColour(root.unit, root.tag, root.openColour, -1)
        }
        C.IconButton {
            glyph: Icons.ARROW_RIGHT
            tooltipText: "Move it later"
            enabled: root.openColour < root.colours.length - 1
            onClicked: root.editor.moveColour(root.unit, root.tag, root.openColour, 1)
        }
        Item { Layout.fillWidth: true }
    }
    C.MoreRow {
        id: moreRow
        readonly property string fkey: root.base + "more"
        visible: root.folds
        Layout.leftMargin: -Commons.Style.space(8)
        text: "How it moves"
        open: root.settingsOpen
        marked: root.editor.keyNav && root.editor.cursorKey === fkey
        onClicked: { root.editor.cursorKey = fkey; root.editor.toggleSettings(root.unit, root.tag) }
        Component.onCompleted: root.editor.register(fkey, moreRow)
        Component.onDestruction: root.editor.unregister(fkey, moreRow)
    }

    // speed and the like
    GridLayout {
        Layout.fillWidth: true
        visible: root.sliders.length > 0 && root.settingsOpen
        columns: root.twoColumns && root.sliders.length > 1 ? 2 : 1
        columnSpacing: Commons.Style.space(20)
        rowSpacing: Commons.Style.space(8)
        Repeater {
            model: root.sliders
            C.SliderRow {
                id: line
                required property string modelData
                readonly property string fkey: root.base + modelData
                readonly property var setting: root.setting(modelData)
                readonly property var bounds: root.settingRange(modelData)
                readonly property bool stepped: modelData === "speed" || modelData === "brightness"
                // A round shorter than the light can go plays at the shortest.
                readonly property real now: setting && setting.value !== null && setting.value !== undefined ? Math.max(Number(setting.value), modelData === "period" ? bounds[0] : -1)
                    : modelData === "brightness" ? bounds[1] : bounds[0]
                Layout.fillWidth: true
                Layout.preferredWidth: 1
                Layout.maximumWidth: Commons.Style.space(320)
                label: Light.settingTitle(modelData)
                valueText: Light.settingText(modelData, now, bounds)
                tooltipText: Light.settingTip(modelData)
                integer: stepped
                step: stepped ? 1 : 0.05
                minimum: stepped ? bounds[0] : 0
                maximum: stepped ? bounds[1] : 1
                tickCount: stepped ? bounds[1] - bounds[0] + 1 : 0
                value: modelData === "period" ? Light.roundPlace(now, bounds) : modelData === "floor" ? 1 - now : now
                hasCursor: root.editor.keyNav && root.editor.cursorKey === fkey
                onMoved: function(v) {
                    const next = modelData === "period" ? Light.roundAt(v, bounds) : stepped ? Math.round(v)
                        : Math.round((modelData === "floor" ? 1 - v : v) * 20) / 20
                    if (next !== now) root.editor.setLightSetting(root.unit, root.tag, modelData, next)
                }
                Component.onCompleted: root.editor.register(fkey, line)
                Component.onDestruction: root.editor.unregister(fkey, line)
            }
        }
    }

    // direction, and how a blend runs over the RAM
    Repeater {
        model: root.settingsOpen ? root.choices : []
        RowLayout {
            id: choiceRow
            required property string modelData
            readonly property string fkey: root.base + modelData
            readonly property var setting: root.setting(modelData)
            Layout.fillWidth: true
            spacing: Commons.Style.space(8)
            Caption { text: Light.settingTitle(choiceRow.modelData) }
            C.Segmented {
                id: group
                Layout.fillWidth: true
                readonly property var glyphs: ({ clockwise: Icons.ROTATE_RIGHT, anticlockwise: Icons.ROTATE_LEFT, right: Icons.ARROW_RIGHT, left: Icons.ARROW_LEFT })
                options: Light.settingOptions(choiceRow.modelData, choiceRow.setting).map(o => Object.assign({}, o, { icon: glyphs[o.icon] || "" }))
                value: choiceRow.setting ? String(choiceRow.setting.value === null ? "" : choiceRow.setting.value) : ""
                cursorIndex: root.editor.keyNav && root.editor.cursorKey === choiceRow.fkey ? Math.max(0, options.findIndex(o => o.value === value)) : -1
                onChanged: function(v) {
                    root.editor.cursorKey = choiceRow.fkey
                    root.editor.setLightSetting(root.unit, root.tag, choiceRow.modelData, choiceRow.modelData === "reverse" ? v === "true" : v)
                }
                Component.onCompleted: root.editor.register(choiceRow.fkey, choiceRow)
                Component.onDestruction: root.editor.unregister(choiceRow.fkey, choiceRow)
            }
        }
    }
}
