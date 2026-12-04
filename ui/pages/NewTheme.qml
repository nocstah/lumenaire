pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Window
import QtQuick.Layouts
import QtQuick.Controls as Controls
import qs.Commons as Commons
import qs.Ui as Ui
import "../../js/Format.js" as Format
import "../../js/Icons.js" as Icons
import "../../js/Look.js" as Look
import "../../js/Palette.js" as Palette
import "../components" as C

// Guided two-step New Theme flow with sticky header, start-method cards,
// LED preset strip, live palette preview card, and validated name step.
FocusScope {
    id: root
    required property var service
    property var initial: null
    property var themes: []
    property string activeTheme: ""
    property var names: []
    property string desktopName: ""
    property string desktopColors: ""
    signal backRequested()
    signal createRequested(string slug, string fromName, var palette)

    property int step: 1
    property string start: ""                // colour | desktop | copy | surprise
    property string colour: "00e5ff"
    property string copyFrom: ""
    property int seed: 1 + Math.floor(Math.random() * 2147483646)
    property bool pickerOpen: false
    property bool nameEdited: false
    property bool fromMenu: false
    property string cursorKey: ""
    property bool keyNav: false
    property int presetIndex: 0
    property int copyIndex: 0
    property Item pickerItem: null
    property var items: ({})
    readonly property int overdraw: Commons.Style.space(8)

    implicitWidth: Commons.Style.space(Icons.PANEL_WIDTH)
    implicitHeight: header.implicitHeight + body.implicitHeight + Commons.Style.space(12)

    readonly property var desktopPalette: Palette.fromDesktop(desktopColors)
    readonly property string desktopTitle: desktopName ? Format.themeName(desktopName) : "your desktop"
    readonly property var chosen: start === "colour" ? Palette.fromMain(colour)
        : start === "desktop" ? desktopPalette
        : start === "surprise" ? Palette.surprise(seed)
        : null
    readonly property var copyTheme: themes.find(t => t.name === copyFrom) || null
    readonly property bool ready: start === "copy" ? !!copyTheme : start !== "" && !!chosen
    readonly property string suggestion: start === "colour" ? Palette.colourName(colour)
        : start === "desktop" ? (desktopName ? Format.themeName(desktopName) : "My desktop")
        : start === "copy" ? (copyTheme ? Format.themeName(copyTheme.name) + " copy" : "Copy")
        : start === "surprise" && chosen ? Palette.colourName(chosen.primary)
        : "My theme"
    readonly property var starts: [
        { key: "colour", glyph: Icons.PALETTE, title: "A colour", sub: "Pick one colour" },
        { key: "desktop", glyph: Icons.DESKTOP, title: "Match my desktop", sub: "Use " + desktopTitle + "’s colours", off: !desktopPalette },
        { key: "copy", glyph: Icons.COPY, title: "Copy a theme", sub: "Start from one you have", off: themes.length === 0 },
        { key: "surprise", glyph: Icons.SURPRISE, title: "Surprise me", sub: "A random palette" }
    ]

    function register(k, item) { items[k] = item }
    function showItem(item) {
        if (!item || !item.mapToItem) return
        const y = item.mapToItem(scroller.contentItem, 0, 0).y
        if (y < scroller.contentY) scroller.contentY = Math.max(0, y - Commons.Style.space(4))
        else if (y + item.height > scroller.contentY + scroller.height)
            scroller.contentY = Math.min(y + item.height - scroller.height + Commons.Style.space(4), Math.max(0, scroller.contentHeight - scroller.height))
    }
    function popupBottom() { return 0 }

    function choose(k) {
        const s = starts.find(x => x.key === k)
        if (!s || s.off) return
        if (start !== k) { start = k; if (!nameEdited) nameField.text = "" }
        if (k === "copy" && !copyTheme) copyFrom = activeTheme && themes.some(t => t.name === activeTheme) ? activeTheme : (themes[0] ? themes[0].name : "")
        if (k !== "colour") pickerOpen = false
        cursorKey = k === "colour" ? "swatches" : k === "copy" ? "copy" : k === "surprise" ? "reroll" : "next"
        Qt.callLater(() => showItem(items[cursorKey] || null))
    }
    function next() {
        if (!ready) return
        pickerOpen = false
        step = 2
        scroller.contentY = 0
        if (!nameEdited || nameField.text.trim() === "") nameField.text = Format.freeDisplay(suggestion, names)
        cursorKey = "name"
        Qt.callLater(() => { nameField.focusField(); showItem(nameField) })
    }
    function create() {
        if (!ready || !nameField.ok) return
        if (start === "copy") createRequested(nameField.slug, copyFrom, null)
        else createRequested(nameField.slug, "", { primary: chosen.primary, secondary: chosen.secondary, accent: chosen.accent })
    }
    function back() {
        if (pickerOpen) { pickerOpen = false; root.forceActiveFocus(); return }
        if (step === 2 && !fromMenu) { step = 1; scroller.contentY = 0; cursorKey = "next"; root.forceActiveFocus(); return }
        backRequested()
    }

    Component.onCompleted: {
        const i = initial || {}
        if (i.start) start = String(i.start)
        if (i.colour) colour = String(i.colour)
        if (i.copyFrom) copyFrom = String(i.copyFrom)
        if (i.seed !== undefined) seed = Number(i.seed)
        if (i.picker) pickerOpen = true
        fromMenu = i.step === 2 && i.start === "copy" && i.fromMenu !== false
        if (i.step === 2) {
            step = 2
            nameField.text = i.name !== undefined ? String(i.name) : Format.freeDisplay(suggestion, names)
            nameEdited = i.name !== undefined
            cursorKey = "name"
            Qt.callLater(() => nameField.focusField())
        } else if (start === "colour") {
            presetIndex = Math.max(0, Palette.PRESETS.indexOf(colour))
        }
        if (start === "copy") copyIndex = Math.max(0, themes.findIndex(t => t.name === copyFrom))
        if (i.cursor !== undefined) { keyNav = true; cursorKey = String(i.cursor) }
        if (Array.isArray(i.keys)) Qt.callLater(() => { for (const k of i.keys) handleKey({ key: Number(k.key || 0), text: String(k.text || ""), modifiers: Number(k.modifiers || 0), accepted: false }) })
    }
    onSeedChanged: if (!nameEdited && step === 1) nameField.text = ""

    // ---- keys -------------------------------------------------------------
    readonly property var rows: step === 2 ? ["name", "create"]
        : ["colour", "desktop", "copy", "surprise"].concat(start === "colour" ? ["swatches", "more"] : start === "copy" ? ["copy"] : start === "surprise" ? ["reroll"] : []).concat(["next"])
    function moveRow(d) {
        keyNav = true
        let i = rows.indexOf(cursorKey)
        if (i < 0) i = d > 0 ? -1 : rows.length
        const grid = ["colour", "desktop", "copy", "surprise"]
        const g = grid.indexOf(cursorKey)
        if (startGrid.columns === 2 && g >= 0) {
            if ((d > 0 && g < 2) || (d < 0 && g >= 2)) { cursorKey = grid[g + d * 2]; return }
            if (d < 0) return
            i = grid.length - 1
        }
        cursorKey = rows[Math.max(0, Math.min(rows.length - 1, i + d))]
        Qt.callLater(() => showItem(items[cursorKey] || null))
    }
    function sideways(d) {
        keyNav = true
        const grid = ["colour", "desktop", "copy", "surprise"]
        const g = grid.indexOf(cursorKey)
        if (g >= 0) {
            const n = g + d
            if (startGrid.columns === 2 && n >= 0 && n < 4 && Math.floor(n / 2) === Math.floor(g / 2)) cursorKey = grid[n]
            return true
        }
        if (cursorKey === "swatches") {
            presetIndex = Math.max(0, Math.min(Palette.PRESETS.length - 1, presetIndex + d))
            colour = Palette.PRESETS[presetIndex]
            return true
        }
        if (cursorKey === "copy" && themes.length > 0) {
            copyIndex = Math.max(0, Math.min(themes.length - 1, copyIndex + d))
            copyFrom = themes[copyIndex].name
            return true
        }
        return false
    }
    function activateRow() {
        const k = cursorKey
        if (["colour", "desktop", "copy", "surprise"].indexOf(k) >= 0) { choose(k); return }
        if (k === "swatches") { colour = Palette.PRESETS[presetIndex]; return }
        if (k === "more") { pickerOpen = !pickerOpen; return }
        if (k === "copy") { if (themes[copyIndex]) copyFrom = themes[copyIndex].name; next(); return }
        if (k === "reroll") { seed = seed + 1; return }
        if (k === "next") { next(); return }
        if (k === "name") { nameField.focusField(); return }
        if (k === "create") create()
    }
    function textFocused() {
        const f = root.Window.activeFocusItem
        return !!f && f !== root && f.echoMode !== undefined && f.selectByMouse !== undefined
    }
    Keys.onPressed: function(event) { handleKey(event) }
    function handleKey(event) {
        if (textFocused()) {
            if (event.key === Qt.Key_Escape) { back(); event.accepted = true }
            return
        }
        if (pickerOpen && pickerItem && event.key !== Qt.Key_Escape && pickerItem.handleKey(event)) { event.accepted = true; return }
        if (event.key === Qt.Key_Escape) { back(); event.accepted = true; return }
        if (event.key === Qt.Key_Down || event.text === "j") { moveRow(1); event.accepted = true; return }
        if (event.key === Qt.Key_Up || event.text === "k") { moveRow(-1); event.accepted = true; return }
        if (event.key === Qt.Key_Right || event.text === "l") { if (sideways(1)) event.accepted = true; return }
        if (event.key === Qt.Key_Left || event.text === "h") { if (sideways(-1)) event.accepted = true; return }
        if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter || event.key === Qt.Key_Space) {
            if (!keyNav && step === 1 && start === "") { keyNav = true; cursorKey = "colour" }
            else activateRow()
            event.accepted = true
        }
    }

    component PalettePreview: Row {
        id: preview
        property var colours: null
        spacing: Commons.Style.space(16)
        Repeater {
            model: [["primary", "Main"], ["secondary", "Second"], ["accent", "Accent"]]
            C.Swatch {
                required property var modelData
                size: Commons.Style.space(36)
                interactive: false
                hex: preview.colours ? String(preview.colours[modelData[0]] || "") : ""
                label: modelData[1]
            }
        }
    }

    // ---- Sticky header ----------------------------------------------------
    C.PageHeader {
        id: header
        anchors.top: parent.top
        anchors.left: parent.left
        anchors.right: parent.right
        title: "New theme"
        backTooltip: root.step === 2 && !root.fromMenu ? "Back" : "Back to themes"
        badgeText: root.fromMenu ? "" : root.step + " of 2"
        badgeTone: "muted"
        scrolled: scroller.contentY > 2
        onBackClicked: root.back()
    }

    // ---- Scrollable body --------------------------------------------------
    Flickable {
        id: scroller
        anchors.top: header.bottom
        anchors.bottom: parent.bottom
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.leftMargin: -root.overdraw
        anchors.rightMargin: -root.overdraw
        contentHeight: body.implicitHeight + Commons.Style.space(12)
        clip: true
        boundsBehavior: Flickable.StopAtBounds
        Controls.ScrollBar.vertical: Controls.ScrollBar {
            policy: scroller.contentHeight > scroller.height ? Controls.ScrollBar.AsNeeded : Controls.ScrollBar.AlwaysOff
        }

        ColumnLayout {
            id: body
            x: root.overdraw
            y: Commons.Style.space(12)
            width: scroller.width - root.overdraw * 2
            spacing: 0

            // ---- step 1: start from
            C.SectionHeader {
                visible: root.step === 1
                text: "Start from"
            }

            GridLayout {
                id: startGrid
                Layout.fillWidth: true
                Layout.topMargin: Commons.Style.space(10)
                visible: root.step === 1
                columns: body.width < Commons.Style.space(Icons.NARROW_WIDTH) ? 1 : 2
                columnSpacing: Commons.Style.space(8)
                rowSpacing: Commons.Style.space(8)
                readonly property real cell: Math.floor((body.width - columnSpacing * (columns - 1)) / columns)

                Repeater {
                    model: root.starts
                    C.SurfaceCard {
                        id: card
                        required property var modelData
                        readonly property bool chosen: root.start === modelData.key
                        readonly property bool cur: root.keyNav && root.cursorKey === modelData.key
                        Layout.preferredWidth: startGrid.cell
                        Layout.fillHeight: true
                        implicitHeight: cardRow.implicitHeight + Commons.Style.space(12) * 2
                        interactive: !modelData.off
                        hovered: cardMouse.containsMouse
                        hasCursor: cur
                        accented: chosen
                        opacity: modelData.off ? 0.45 : 1
                        Accessible.role: Accessible.RadioButton
                        Accessible.name: modelData.title + ", " + modelData.sub + (chosen ? ", chosen" : "")
                        Accessible.onPressAction: root.choose(modelData.key)
                        Component.onCompleted: root.register(modelData.key, card)

                        RowLayout {
                            id: cardRow
                            anchors.left: parent.left
                            anchors.right: parent.right
                            anchors.top: parent.top
                            anchors.margins: Commons.Style.space(12)
                            spacing: Commons.Style.space(8)
                            C.Label {
                                text: card.modelData.glyph
                                tone: card.chosen ? "accent" : "muted"
                                font.pixelSize: Commons.Style.font.iconLarge
                                wrapMode: Text.NoWrap
                                Layout.alignment: Qt.AlignTop
                                Accessible.ignored: true
                            }
                            ColumnLayout {
                                Layout.fillWidth: true
                                spacing: Commons.Style.space(2)
                                C.Label {
                                    Layout.fillWidth: true
                                    text: card.modelData.title
                                    font.bold: card.chosen
                                    wrapMode: Text.NoWrap
                                    elide: Text.ElideRight
                                    Accessible.ignored: true
                                }
                                C.Label {
                                    Layout.fillWidth: true
                                    text: card.modelData.sub
                                    tone: "muted"
                                    font.pixelSize: Commons.Style.font.bodySmall
                                    Accessible.ignored: true
                                }
                            }
                        }
                        MouseArea {
                            id: cardMouse
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: card.modelData.off ? Qt.ArrowCursor : Qt.PointingHandCursor
                            onClicked: { root.keyNav = false; root.cursorKey = card.modelData.key; root.choose(card.modelData.key) }
                        }
                    }
                }
            }

            // A colour
            ColumnLayout {
                Layout.fillWidth: true
                Layout.topMargin: Commons.Style.space(16)
                visible: root.step === 1 && root.start === "colour"
                spacing: Commons.Style.space(10)

                C.Label {
                    text: "Main colour"
                    tone: "muted"
                    font.pixelSize: Commons.Style.font.bodySmall
                    MouseArea { id: presetTipArea; anchors.fill: parent; hoverEnabled: true; acceptedButtons: Qt.NoButton }
                    Ui.PanelToolTip { visible: presetTipArea.containsMouse; text: "Colours that look true on your LEDs" }
                }

                Grid {
                    id: presetFlow
                    Layout.fillWidth: true
                    columns: perRow
                    spacing: Commons.Style.space(4)
                    readonly property int perRow: body.width < Commons.Style.space(Icons.NARROW_WIDTH) ? 6 : 12
                    readonly property int chip: Math.min(Commons.Style.space(30), Math.floor((body.width - spacing * (perRow - 1)) / perRow) - Commons.Style.space(6))
                    Component.onCompleted: root.register("swatches", presetFlow)
                    Repeater {
                        model: Palette.PRESETS
                        C.Swatch {
                            required property string modelData
                            required property int index
                            size: presetFlow.chip
                            hex: modelData
                            label: ""
                            tooltipText: Palette.colourName(modelData)
                            selected: root.colour === modelData
                            hasCursor: root.keyNav && root.cursorKey === "swatches" && root.presetIndex === index
                            onClicked: { root.presetIndex = index; root.colour = modelData }
                        }
                    }
                }

                C.Action {
                    id: moreAction
                    text: root.pickerOpen ? "Hide colour picker" : "More colours…"
                    iconText: Icons.EYEDROPPER
                    fontSize: Commons.Style.font.bodySmall
                    hasCursor: root.keyNav && root.cursorKey === "more"
                    onClicked: root.pickerOpen = !root.pickerOpen
                    Component.onCompleted: root.register("more", moreAction)
                }

                Loader {
                    Layout.fillWidth: true
                    active: root.pickerOpen
                    visible: active
                    sourceComponent: C.ColorPicker {
                        id: picker
                        hex: root.colour
                        original: ""
                        swatches: []
                        recent: []
                        compact: true
                        onPicked: function(h) { root.colour = h }
                        onDoneRequested: { root.pickerOpen = false; root.forceActiveFocus() }
                        onEscapeRequested: root.forceActiveFocus()
                        Component.onCompleted: root.pickerItem = picker
                    }
                }
            }

            // Copy a theme
            GridLayout {
                id: copyGrid
                Layout.fillWidth: true
                Layout.topMargin: Commons.Style.space(16)
                visible: root.step === 1 && root.start === "copy"
                columns: 3
                columnSpacing: Commons.Style.space(8)
                rowSpacing: Commons.Style.space(12)
                readonly property real cell: Math.floor((body.width - columnSpacing * 2) / 3)
                Component.onCompleted: root.register("copy", copyGrid)
                Repeater {
                    model: root.start === "copy" ? root.themes : []
                    Item {
                        id: mini
                        required property var modelData
                        required property int index
                        readonly property bool chosen: root.copyFrom === modelData.name
                        readonly property bool cur: root.keyNav && root.cursorKey === "copy" && root.copyIndex === index
                        Layout.preferredWidth: copyGrid.cell
                        implicitHeight: miniArt.height + Commons.Style.space(4) + miniName.implicitHeight

                        C.ThemeArt {
                            id: miniArt
                            width: copyGrid.cell
                            height: Math.round(copyGrid.cell * Icons.PREVIEW_ASPECT)
                            theme: mini.modelData
                            ring: mini.chosen ? "active" : ""
                            Rectangle {
                                anchors.fill: parent
                                anchors.margins: -Commons.Style.space(3)
                                visible: miniMouse.containsMouse || mini.cur
                                radius: Look.outerRadius(miniArt.radius, Commons.Style.space(3))
                                color: "transparent"
                                border.width: mini.cur ? Math.max(1, Commons.Style.space(2)) : 1
                                border.color: mini.cur
                                    ? Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.58)
                                    : Commons.Style.focusBorderFor(Commons.Color.popups.text, Commons.Color.accent)
                            }
                        }
                        C.Label {
                            id: miniName
                            y: miniArt.height + Commons.Style.space(4)
                            width: parent.width
                            text: Format.themeName(mini.modelData.name)
                            tone: mini.chosen ? "text" : "muted"
                            font.bold: mini.chosen
                            font.pixelSize: Commons.Style.font.bodySmall
                            wrapMode: Text.NoWrap
                            elide: Text.ElideRight
                        }
                        MouseArea {
                            id: miniMouse
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: { root.copyIndex = mini.index; root.copyFrom = mini.modelData.name }
                            onDoubleClicked: { root.copyFrom = mini.modelData.name; root.next() }
                        }
                    }
                }
            }

            // Palette preview card
            C.SurfaceCard {
                Layout.fillWidth: true
                Layout.topMargin: Commons.Style.space(14)
                visible: root.step === 1 && root.chosen !== null && root.start !== "copy"
                implicitHeight: palCardCol.implicitHeight + Commons.Style.space(12) * 2
                ColumnLayout {
                    id: palCardCol
                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.top: parent.top
                    anchors.margins: Commons.Style.space(12)
                    spacing: Commons.Style.space(10)
                    C.Label {
                        text: root.start === "desktop" ? "From " + root.desktopTitle : "Your palette"
                        tone: "muted"
                        font.pixelSize: Commons.Style.font.bodySmall
                    }
                    RowLayout {
                        Layout.fillWidth: true
                        spacing: Commons.Style.space(16)
                        PalettePreview { colours: root.chosen }
                        Item { Layout.fillWidth: true }
                        C.Action {
                            id: rerollAction
                            visible: root.start === "surprise"
                            text: "Another"
                            iconText: Icons.DICE
                            fontSize: Commons.Style.font.bodySmall
                            tooltipText: "Roll a new palette"
                            hasCursor: root.keyNav && root.cursorKey === "reroll"
                            Layout.alignment: Qt.AlignVCenter
                            onClicked: root.seed = root.seed + 1
                            Component.onCompleted: root.register("reroll", rerollAction)
                        }
                    }
                }
            }

            RowLayout {
                Layout.fillWidth: true
                Layout.topMargin: Commons.Style.space(20)
                visible: root.step === 1
                Item { Layout.fillWidth: true }
                C.Action {
                    id: nextAction
                    kind: "primary"
                    pill: true
                    text: "Next"
                    enabled: root.ready
                    tooltipText: root.ready ? "Name your theme" : "Choose how to start"
                    hasCursor: root.keyNav && root.cursorKey === "next"
                    onClicked: root.next()
                    Component.onCompleted: root.register("next", nextAction)
                }
            }

            // ---- step 2: name it
            C.SectionHeader {
                visible: root.step === 2
                text: "Name it"
            }
            C.SurfaceCard {
                Layout.fillWidth: true
                Layout.topMargin: Commons.Style.space(10)
                visible: root.step === 2
                implicitHeight: step2Preview.implicitHeight + Commons.Style.space(12) * 2
                RowLayout {
                    id: step2Preview
                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.top: parent.top
                    anchors.margins: Commons.Style.space(12)
                    spacing: Commons.Style.space(12)
                    PalettePreview {
                        visible: root.start !== "copy"
                        colours: root.chosen
                    }
                    C.ThemeArt {
                        visible: root.start === "copy" && !!root.copyTheme
                        Layout.preferredWidth: Commons.Style.space(140)
                        Layout.preferredHeight: Math.round(Commons.Style.space(140) * Icons.PREVIEW_ASPECT)
                        theme: root.copyTheme || ({})
                    }
                    C.Label {
                        Layout.fillWidth: true
                        visible: root.start === "copy" && !!root.copyTheme
                        text: root.copyTheme ? "A copy of " + Format.themeName(root.copyTheme.name) : ""
                        tone: "muted"
                        font.pixelSize: Commons.Style.font.bodySmall
                    }
                }
            }
            C.NameField {
                id: nameField
                Layout.fillWidth: true
                Layout.topMargin: Commons.Style.space(14)
                visible: root.step === 2
                names: root.names
                hasCursor: root.keyNav && root.cursorKey === "name" && !activeFocus
                onAccepted: root.create()
                Component.onCompleted: root.register("name", nameField)
                onTextChanged: if (root.step === 2 && text !== Format.freeDisplay(root.suggestion, root.names)) root.nameEdited = true
            }
            RowLayout {
                Layout.fillWidth: true
                Layout.topMargin: Commons.Style.space(20)
                visible: root.step === 2
                Item { Layout.fillWidth: true }
                C.Action {
                    id: createAction
                    kind: "primary"
                    pill: true
                    text: "Create"
                    enabled: nameField.ok && root.ready
                    tooltipText: !nameField.ok ? "Give it a name first" : "Make the theme and open it in the editor"
                    hasCursor: root.keyNav && root.cursorKey === "create"
                    onClicked: root.create()
                    Component.onCompleted: root.register("create", createAction)
                }
            }
            Item { Layout.preferredHeight: Commons.Style.space(4) }
        }
    }
}
