pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import QtQuick.Controls as Controls
import qs.Commons as Commons
import "../../js/Format.js" as Format
import "../../js/Icons.js" as Icons
import "../../js/LedColor.js" as LedColor
import "../../js/Light.js" as Light
import "../../js/Look.js" as Look
import "../components" as C

// What the case wears with the desktop's Omarchy theme (contract v1.5), and
// the few ways to change it: pair it with the theme that is on, let the
// person's own agent design one, add the look to the Omarchy theme, or go back
// to automatic. Below it, the moving light every automatic look gets (v1.6).
// The engine decides the pairing; this page only words it and asks.
FocusScope {
    id: root
    required property var service
    property var initial: null
    property bool shown: true                // the panel is open on this page
    signal backRequested()
    signal closeRequested()

    property string cursorKey: ""
    property bool keyNav: false
    property var items: ({})
    readonly property int overdraw: Commons.Style.space(8)

    implicitWidth: Commons.Style.space(Icons.PANEL_WIDTH)
    implicitHeight: header.implicitHeight + body.implicitHeight + Commons.Style.space(12)

    readonly property bool hasService: service !== null && service !== undefined
    readonly property var omarchy: hasService && service.omarchy ? service.omarchy : null
    readonly property bool available: hasService && service.omarchyAvailable === true
    readonly property string current: omarchy && omarchy.current ? String(omarchy.current) : ""
    readonly property string currentTitle: current ? Format.themeName(current) : ""
    readonly property string source: Format.omarchySource(omarchy)
    readonly property bool making: !!omarchy && omarchy.generating === true
    readonly property var entry: hasService && service.omarchyEntry && service.omarchyEntry.slug === current ? service.omarchyEntry : null
    readonly property var detail: hasService && service.omarchyDetail && service.omarchyDetail.current === current ? service.omarchyDetail : null
    readonly property string busy: hasService ? String(service.omarchyBusy || "") : ""
    readonly property string errorText: hasService ? String(service.omarchyError || "") : ""
    readonly property string replaceAsked: hasService ? String(service.omarchyReplace || "") : ""
    readonly property var done: hasService && service.omarchyDone ? service.omarchyDone : null

    // The case theme it goes with, and the one that is on now.
    readonly property string caseTheme: omarchy && omarchy.maps_to ? String(omarchy.maps_to) : ""
    readonly property string caseTitle: caseTheme ? Format.themeName(caseTheme) : ""
    readonly property var caseEntry: hasService && service.themeByName && caseTheme ? service.themeByName[caseTheme] || null : null
    readonly property var now: Format.omarchyNow(hasService ? service.status : null)
    readonly property bool onCase: now.on === true

    readonly property bool canPair: available && now.offer !== ""
    readonly property bool canDesign: available && service.omarchyAgent === true
    readonly property bool inTheme: !!omarchy && omarchy.bundled === true
    // The look in the theme is the one that was put there from here.
    readonly property bool isOurs: inTheme && caseTheme !== "" && (service.omarchyAdded || {})[current] === caseTheme
    readonly property bool canBundle: available && Format.omarchyCanBundle(entry, caseEntry) && !(done && done.verb === "bundle" && done.theme === caseTheme)
    readonly property bool canReset: available && source === "map"
    readonly property bool anyAction: canPair || canDesign || canBundle

    // The moving light of every look made from a theme's colours: "off", an
    // effect, or "" when the engine has none to give.
    readonly property string scene: hasService && service.omarchyScene ? String(service.omarchyScene) : ""
    readonly property var effects: hasService && service.effects ? service.effects.effects || [] : []
    readonly property var effect: effects.find(e => e && e.name === scene) || null
    readonly property string sceneWords: JSON.stringify(Light.effectOptions(effects, "Off", "Automatic themes hold still"))
    readonly property var sceneChoices: JSON.parse(sceneWords)
    // Shown in the colours of the look at hand, as the light gets them, when that is an automatic one.
    readonly property var sceneColours: source === "auto" && caseEntry && caseEntry.palette ? LedColor.moving(caseEntry.palette) : []

    readonly property string howText: busy === "map" ? "Changing…" : busy === "unmap" ? "Getting its look ready…" : Format.omarchyHow(omarchy)
    readonly property var line: {
        const say = (text, more) => Object.assign({ text: text, detail: "", level: "", glyph: "", tip: "", copy: "" }, more)
        if (errorText) return say(errorText, { level: "urgent", tip: String(service.omarchyErrorTip || "") })
        if (done) return say(String(done.text || ""), { glyph: done.caution === true ? Icons.ALERT : Icons.CHECK })
        if (!available) return say("Update the Lumenaire engine to change this here.")
        if (detail && detail.hook_installed === false)
            return say("The case doesn't follow Omarchy yet.", { tip: hookCommand, copy: hookCommand })
        const b = detail && detail.bundled ? detail.bundled : null
        if (b && b.present === true && b.ok === false && source !== "map")
            return say("The look this theme brings can't be used.", { detail: Format.cleanError(b.reason).replace(/^[a-z]+(?= )/, w => w.charAt(0).toUpperCase() + w.slice(1)) })
        return say("")
    }
    readonly property string hookCommand: "lumenaire install --hook"

    function pair() { if (canPair && busy === "") service.mapOmarchy(now.offer) }
    function design() { if (canDesign && service.designOmarchy() !== false) closeRequested() }
    function bundle() {
        if (!canBundle || busy !== "") return
        if (!inTheme || isOurs) service.bundleOmarchy(caseTheme, isOurs)
        else askReplace(caseTheme)
    }
    function askReplace(theme) {
        ask.subject = theme
        ask.title = "Replace the theme's look?"
        ask.question = currentTitle + " has a look already. " + Format.themeName(theme) + " takes its place; the old one is kept as a backup."
        ask.confirmText = "Replace"
        Qt.callLater(() => ask.openDialog())
    }
    onReplaceAskedChanged: if (replaceAsked !== "") askReplace(replaceAsked)
    function reset() { if (canReset && busy === "") service.unmapOmarchy() }
    function setScene(name) { service.setOmarchyScene(name) }
    function stepScene(d) {
        const i = sceneChoices.findIndex(o => o.value === scene) + d
        if (i >= 0 && i < sceneChoices.length) setScene(sceneChoices[i].value)
    }
    function back() { backRequested() }
    function register(k, item) { items[k] = item }
    function popupBottom() { return ask.bottomY() }
    function showItem(item) {
        if (!item || !item.mapToItem) return
        const y = item.mapToItem(scroller.contentItem, 0, 0).y
        if (y < scroller.contentY) scroller.contentY = Math.max(0, y - Commons.Style.space(4))
        else if (y + item.height > scroller.contentY + scroller.height)
            scroller.contentY = Math.min(y + item.height - scroller.height + Commons.Style.space(4), Math.max(0, scroller.contentHeight - scroller.height))
    }

    // Runs a turn later, when the page may be on its way out (j then Esc).
    function showCursor() { if (root && root.showItem) root.showItem(root.items[root.cursorKey] || null) }

    // ---- keyboard ---------------------------------------------------------
    readonly property var rows: {
        const r = []
        if (canPair) r.push("pair")
        if (canDesign) r.push("design")
        if (canBundle) r.push("bundle")
        if (canReset) r.push("reset")
        if (scene !== "") r.push("scene")
        return r
    }
    // Where the keys go while the page's own cursor has them. A button that was
    // reached with Tab keeps Enter for itself, and the cursor is not drawn then:
    // two marks would promise two things.
    Item { id: rest; focus: true }
    readonly property bool tabbed: activeFocus && !rest.activeFocus
    readonly property bool cursorOn: keyNav && !tabbed

    function moveCursor(d) {
        const r = rows
        if (r.length === 0) return
        rest.forceActiveFocus()
        if (!keyNav) { keyNav = true; cursorKey = r.indexOf(cursorKey) >= 0 ? cursorKey : r[0] }
        else {
            let i = r.indexOf(cursorKey)
            i = i < 0 ? (d > 0 ? 0 : r.length - 1) : Math.max(0, Math.min(r.length - 1, i + d))
            cursorKey = r[i]
        }
        Qt.callLater(root.showCursor)
    }
    function activateRow(k) {
        if (k === "pair") pair()
        else if (k === "design") design()
        else if (k === "bundle") bundle()
        else if (k === "reset") reset()
        else if (k === "scene") setScene(sceneChoices[(sceneChoices.findIndex(o => o.value === scene) + 1) % sceneChoices.length].value)
    }
    onRowsChanged: if (keyNav && cursorKey && rows.indexOf(cursorKey) < 0) cursorKey = rows.length ? rows[0] : ""
    Keys.onPressed: function(event) { handleKey(event) }
    function handleKey(event) {
        if (event.key === Qt.Key_Escape) { back(); event.accepted = true; return }
        const down = event.key === Qt.Key_Down || event.text === "j"
        const up = event.key === Qt.Key_Up || event.text === "k"
        if (down || up) { moveCursor(down ? 1 : -1); event.accepted = true; return }
        const left = event.key === Qt.Key_Left || event.text === "h"
        const right = event.key === Qt.Key_Right || event.text === "l"
        if ((left || right) && keyNav && cursorKey === "scene") { stepScene(right ? 1 : -1); event.accepted = true; return }
        if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter || event.key === Qt.Key_Space) {
            if (!keyNav) moveCursor(1)
            else if (cursorKey) activateRow(cursorKey)
            event.accepted = true
            return
        }
        if (event.text === "r") { reset(); event.accepted = true }
    }
    function replayKeys(list) {
        for (const k of (list || [])) handleKey({ key: Number(k.key || 0), text: String(k.text || ""), modifiers: Number(k.modifiers || 0), accepted: false })
    }

    Component.onCompleted: {
        const i = initial || {}
        if (i.cursor !== undefined) { keyNav = true; cursorKey = String(i.cursor) }
        if (Array.isArray(i.keys)) Qt.callLater(() => replayKeys(i.keys))
    }

    // ---- sticky header ----------------------------------------------------
    C.PageHeader {
        id: header
        anchors.top: parent.top
        anchors.left: parent.left
        anchors.right: parent.right
        title: "Omarchy theme"
        subtitle: root.currentTitle
        backTooltip: "Back to themes"
        scrolled: scroller.contentY > 2
        onBackClicked: root.back()
    }

    // ---- scrollable body --------------------------------------------------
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
            spacing: Commons.Style.space(12)

            C.Notice {
                Layout.fillWidth: true
                visible: root.line.text !== ""
                text: root.line.text
                detail: root.line.detail
                level: root.line.level === "urgent" ? "urgent" : "info"
                glyph: root.line.glyph
                tooltipText: root.line.tip
                actions: root.line.copy ? [{ key: "copy", label: "Copy command", tip: root.line.copy }] : []
                onAction: function(k) { if (k === "copy") root.service.copyCommand(root.line.copy) }
            }

            // What the case wears with it.
            C.SurfaceCard {
                Layout.fillWidth: true
                visible: root.caseTheme !== ""
                accented: root.onCase
                implicitHeight: caseRow.implicitHeight + Commons.Style.space(10) * 2

                RowLayout {
                    id: caseRow
                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.verticalCenter: parent.verticalCenter
                    anchors.leftMargin: Commons.Style.space(10)
                    anchors.rightMargin: Commons.Style.space(12)
                    spacing: Commons.Style.space(12)

                    C.ThemeArt {
                        readonly property int w: Math.round(Math.min(Commons.Style.space(220), body.width * 0.4))
                        Layout.preferredWidth: w
                        Layout.preferredHeight: Math.round(w * Icons.PREVIEW_ASPECT)
                        Layout.alignment: Qt.AlignVCenter
                        theme: root.caseEntry || ({})
                        C.Label {
                            anchors.centerIn: parent
                            visible: !root.caseEntry
                            text: Icons.CASE
                            tone: "muted"
                            font.pixelSize: Commons.Style.font.iconLarge
                            wrapMode: Text.NoWrap
                            Accessible.ignored: true
                        }
                    }
                    ColumnLayout {
                        Layout.fillWidth: true
                        Layout.alignment: Qt.AlignVCenter
                        spacing: Commons.Style.space(2)
                        C.Label {
                            Layout.fillWidth: true
                            text: root.caseTitle
                            font.bold: true
                            maximumLineCount: 2
                            elide: Text.ElideRight
                        }
                        C.Label {
                            Layout.fillWidth: true
                            text: root.howText
                            tone: "muted"
                            font.pixelSize: Commons.Style.font.bodySmall
                        }
                        C.Label {
                            Layout.fillWidth: true
                            visible: root.onCase
                            text: Icons.CHECK + " Active"
                            tone: "accent"
                            font.pixelSize: Commons.Style.font.bodySmall
                            wrapMode: Text.NoWrap
                        }
                        C.Label {
                            Layout.fillWidth: true
                            visible: root.now.again !== ""
                            text: Icons.NIGHT + " On again at " + root.now.again
                            tone: "muted"
                            font.pixelSize: Commons.Style.font.bodySmall
                        }
                    }
                }
            }

            C.SurfaceCard {
                Layout.fillWidth: true
                visible: root.anyAction
                implicitHeight: actionsCol.implicitHeight + Commons.Style.space(6) * 2

                ColumnLayout {
                    id: actionsCol
                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.top: parent.top
                    anchors.margins: Commons.Style.space(6)
                    spacing: 0

                    C.ActionRow {
                        id: pairRow
                        Layout.fillWidth: true
                        visible: root.canPair
                        glyph: Icons.LINK
                        title: "Pair with " + Format.themeName(root.now.offer)
                        subtitle: root.now.night ? "Your day theme" : "The theme on the case now"
                        buttonText: "Pair"
                        kind: "primary"
                        enabled: root.busy === ""
                        rowCursor: root.cursorOn && root.cursorKey === "pair"
                        onActivated: { root.cursorKey = "pair"; root.pair() }
                        Component.onCompleted: root.register("pair", pairRow)
                    }
                    Rectangle {
                        Layout.fillWidth: true
                        Layout.leftMargin: Commons.Style.space(8)
                        Layout.rightMargin: Commons.Style.space(8)
                        implicitHeight: 1
                        visible: root.canPair && (root.canDesign || root.canBundle)
                        color: Look.hairline(Commons.Color.popups.text, 0.08)
                    }
                    C.ActionRow {
                        id: designRow
                        Layout.fillWidth: true
                        visible: root.canDesign
                        glyph: Icons.AGENT
                        title: "Design with your agent"
                        subtitle: "A look made for this theme"
                        buttonText: "Design"
                        buttonTip: "Opens a terminal with your agent on the job"
                        rowCursor: root.cursorOn && root.cursorKey === "design"
                        onActivated: { root.cursorKey = "design"; root.design() }
                        Component.onCompleted: root.register("design", designRow)
                    }
                    Rectangle {
                        Layout.fillWidth: true
                        Layout.leftMargin: Commons.Style.space(8)
                        Layout.rightMargin: Commons.Style.space(8)
                        implicitHeight: 1
                        visible: root.canDesign && root.canBundle
                        color: Look.hairline(Commons.Color.popups.text, 0.08)
                    }
                    C.ActionRow {
                        id: bundleRow
                        Layout.fillWidth: true
                        visible: root.canBundle
                        glyph: Icons.PACKAGE
                        title: root.isOurs ? "Update the theme's copy" : root.inTheme ? "Replace the theme's own look" : "Add to the Omarchy theme"
                        subtitle: root.isOurs ? root.caseTitle + " is in " + root.currentTitle
                            : root.inTheme ? "With a copy of " + root.caseTitle
                            : "Copies " + root.caseTitle + " into " + root.currentTitle
                        buttonText: root.busy === "bundle" ? "Copying…" : root.isOurs ? "Update" : root.inTheme ? "Replace…" : "Add"
                        enabled: root.busy === ""
                        rowCursor: root.cursorOn && root.cursorKey === "bundle"
                        onActivated: { root.cursorKey = "bundle"; root.bundle() }
                        Component.onCompleted: root.register("bundle", bundleRow)
                    }
                }
            }

            C.TextLink {
                id: resetLink
                visible: root.canReset
                enabled: root.busy === ""
                text: "Back to automatic"
                tooltipText: "The look the theme brings, or one made from its colours"
                hasCursor: root.cursorOn && root.cursorKey === "reset"
                Layout.leftMargin: -inset
                onClicked: root.reset()
                Component.onCompleted: root.register("reset", resetLink)
            }

            C.SurfaceCard {
                id: sceneCard
                Layout.fillWidth: true
                visible: root.scene !== ""
                implicitHeight: sceneCol.implicitHeight + Commons.Style.space(12) * 2
                Component.onCompleted: root.register("scene", sceneCard)

                ColumnLayout {
                    id: sceneCol
                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.top: parent.top
                    anchors.margins: Commons.Style.space(12)
                    spacing: Commons.Style.space(10)

                    ColumnLayout {
                        Layout.fillWidth: true
                        spacing: Commons.Style.space(2)
                        C.Label {
                            Layout.fillWidth: true
                            text: "Moving light for automatic themes"
                            font.bold: true
                        }
                        C.Label {
                            Layout.fillWidth: true
                            text: root.busy === "scene" ? "Making the looks again…" : "Every look made from an Omarchy theme's colours gets it."
                            tone: "muted"
                            font.pixelSize: Commons.Style.font.bodySmall
                        }
                    }
                    C.Segmented {
                        Layout.fillWidth: true
                        options: root.sceneChoices
                        value: root.scene
                        cursorIndex: root.cursorOn && root.cursorKey === "scene" ? Math.max(0, options.findIndex(o => o.value === value)) : -1
                        onChanged: function(v) { root.cursorKey = "scene"; root.setScene(v) }
                    }
                    C.EffectStrip {
                        Layout.fillWidth: true
                        visible: !!root.effect && root.sceneColours.length > 1
                        playing: root.shown
                        readonly property var usual: root.effect && root.effect.defaults ? root.effect.defaults : ({})
                        period: Number(usual.period || 40)
                        offsets: [0, 0.25, 0.5, 0.75]
                        light: root.effect && root.sceneColours.length > 1
                            ? { effect: root.effect.name, colors: root.sceneColours, floor: usual.floor, spread: usual.spread, reverse: usual.reverse === true } : null
                        accessibleName: Light.title(root.scene) + " in this look's colours"
                    }
                    C.Label {
                        Layout.fillWidth: true
                        visible: !!root.effect
                        text: root.effect ? String(root.effect.text || "") : ""
                        font.pixelSize: Commons.Style.font.bodySmall
                    }
                }
            }

            Item { Layout.preferredHeight: Commons.Style.space(4) }
        }
    }

    C.ConfirmOverlay {
        id: ask
        property string subject: ""
        onConfirmed: root.service.bundleOmarchy(subject, true)
        onClosed: rest.forceActiveFocus()
    }
}
