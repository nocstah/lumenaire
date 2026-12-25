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

// Per-theme desktop animated wallpaper settings page (contract v1.4) with
// sticky PageHeader, grouped SurfaceCard SwitchRows and wrapping Segmented
// controls. Changes take effect immediately.
FocusScope {
    id: root
    required property var service
    property string theme: ""
    property var initial: null
    signal backRequested()

    property string cursorKey: ""
    property bool keyNav: false
    property var items: ({})
    readonly property int overdraw: Commons.Style.space(8)

    implicitWidth: Commons.Style.space(Icons.PANEL_WIDTH)
    implicitHeight: header.implicitHeight + body.implicitHeight + Commons.Style.space(12)

    readonly property bool hasService: service !== null && service !== undefined
    readonly property var view: hasService && service.desktop && String(service.desktop.theme || "") === theme ? service.desktop : null
    readonly property bool home: hasService && theme !== "" && theme === String(service.desktopHome || "")
    readonly property string readState: hasService ? String(service.desktopState || "closed") : "closed"
    readonly property bool available: !!view && view.available === true
    readonly property var settings: view && view.settings ? view.settings : ({})
    readonly property bool animated: settings.animated !== false
    readonly property bool pauses: animated && settings.pause_while_active === true
    readonly property int resume: Number(settings.resume_after_idle) || 5
    readonly property string whileActive: settings.while_active === "still" ? "still" : "freeze"
    readonly property bool custom: available && Format.desktopCustom(view)
    readonly property string animatedLine: Format.desktopAnimatedLine(view, home)
    readonly property string errorText: hasService ? String(service.desktopError || "") : ""
    readonly property var line: {
        if (!view) return readState === "failed"
            ? { text: errorText || "Couldn't read the wallpaper settings.", level: "", tip: String(service.desktopErrorTip || "") }
            : { text: "Reading the settings…", level: "", tip: "" }
        if (!available) return { text: Format.desktopUnavailable(view.reason), level: "", tip: "" }
        if (errorText) return { text: errorText, level: "urgent", tip: String(service.desktopErrorTip || "") }
        return { text: "", level: "", tip: "" }
    }
    readonly property string themeTitle: Format.themeName(theme)

    function set(key, value) { if (hasService && available) service.setDesktop(key, value, theme) }
    function useDefaults() { if (hasService && custom) service.resetDesktop(theme) }
    function back() { backRequested() }
    function register(k, item) { items[k] = item }
    function popupBottom() { return 0 }
    function showItem(item) {
        if (!item || !item.mapToItem) return
        const y = item.mapToItem(scroller.contentItem, 0, 0).y
        if (y < scroller.contentY) scroller.contentY = Math.max(0, y - Commons.Style.space(4))
        else if (y + item.height > scroller.contentY + scroller.height)
            scroller.contentY = Math.min(y + item.height - scroller.height + Commons.Style.space(4), Math.max(0, scroller.contentHeight - scroller.height))
    }

    readonly property var rows: {
        if (!available) return []
        const r = ["animated"]
        if (animated) r.push("pause")
        if (pauses) r.push("resume", "while")
        if (custom) r.push("defaults")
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
        Qt.callLater(() => showItem(items[cursorKey] || null))
    }
    function stepRow(k, d) {
        if (k === "animated") { set("animated", d > 0); return true }
        if (k === "pause") { set("pause_while_active", d > 0); return true }
        if (k === "resume") { set("resume_after_idle", Format.resumeStep(resume, d)); return true }
        if (k === "while") { set("while_active", d > 0 ? "still" : "freeze"); return true }
        return false
    }
    function activateRow(k) {
        if (k === "animated") set("animated", !animated)
        else if (k === "pause") set("pause_while_active", !pauses)
        else if (k === "resume") { const c = Format.resumeOptions(resume).map(o => Number(o.value)); set("resume_after_idle", c[(c.indexOf(resume) + 1) % c.length]) }
        else if (k === "while") set("while_active", whileActive === "still" ? "freeze" : "still")
        else if (k === "defaults") useDefaults()
    }
    onRowsChanged: if (keyNav && cursorKey && rows.indexOf(cursorKey) < 0) cursorKey = rows.length ? rows[rows.length - 1] : ""
    Keys.onPressed: function(event) { handleKey(event) }
    function handleKey(event) {
        if (event.key === Qt.Key_Escape) { back(); event.accepted = true; return }
        const down = event.key === Qt.Key_Down || event.text === "j"
        const up = event.key === Qt.Key_Up || event.text === "k"
        if (down || up) { moveCursor(down ? 1 : -1); event.accepted = true; return }
        if (event.key === Qt.Key_Right || event.text === "l") { if (keyNav && stepRow(cursorKey, 1)) event.accepted = true; return }
        if (event.key === Qt.Key_Left || event.text === "h") { if (keyNav && stepRow(cursorKey, -1)) event.accepted = true; return }
        if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter || event.key === Qt.Key_Space) {
            if (!keyNav) moveCursor(1)
            else if (cursorKey) activateRow(cursorKey)
            event.accepted = true
            return
        }
        if (event.text === "r") { useDefaults(); event.accepted = true }
    }
    function replayKeys(list) {
        for (const k of (list || [])) handleKey({ key: Number(k.key || 0), text: String(k.text || ""), modifiers: Number(k.modifiers || 0), accepted: false })
    }

    Component.onCompleted: {
        const i = initial || {}
        if (i.cursor !== undefined) { keyNav = true; cursorKey = String(i.cursor) }
        if (Array.isArray(i.keys)) Qt.callLater(() => replayKeys(i.keys))
    }

    // ---- Sticky header ----------------------------------------------------
    C.PageHeader {
        id: header
        anchors.top: parent.top
        anchors.left: parent.left
        anchors.right: parent.right
        title: "Wallpaper"
        subtitle: root.themeTitle
        backTooltip: "Back to themes"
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
            spacing: Commons.Style.space(12)

            C.Notice {
                Layout.fillWidth: true
                visible: root.line.text !== ""
                text: root.line.text
                level: root.line.level === "urgent" ? "urgent" : "info"
                tooltipText: root.line.tip
            }

            C.SurfaceCard {
                Layout.fillWidth: true
                visible: root.available
                implicitHeight: settingsCol.implicitHeight + Commons.Style.space(6) * 2

                ColumnLayout {
                    id: settingsCol
                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.top: parent.top
                    anchors.margins: Commons.Style.space(6)
                    spacing: 0

                    C.SwitchRow {
                        id: animatedRow
                        Layout.fillWidth: true
                        glyph: Icons.WALLPAPER
                        title: "Animated wallpaper"
                        subtitle: root.animatedLine
                        tooltipText: root.home && !!root.view && root.view.user_clip === true
                            ? "For the theme's own wallpaper; the video you picked keeps playing"
                            : root.animated ? "The wallpaper moves while " + root.themeTitle + " is on"
                            : "The still wallpaper while " + root.themeTitle + " is on"
                        checked: root.animated
                        rowCursor: root.cursorOn && root.cursorKey === "animated"
                        onToggled: { root.cursorKey = "animated"; root.set("animated", !root.animated) }
                        Component.onCompleted: root.register("animated", animatedRow)
                    }

                    Rectangle {
                        Layout.fillWidth: true
                        Layout.leftMargin: Commons.Style.space(8)
                        Layout.rightMargin: Commons.Style.space(8)
                        height: 1
                        visible: root.animated
                        color: Look.hairline(Commons.Color.popups.text, 0.08)
                    }

                    C.SwitchRow {
                        id: pauseRow
                        Layout.fillWidth: true
                        visible: root.animated
                        glyph: Icons.PAUSE
                        title: "Pause while you work"
                        subtitle: "Holds still while you use the keyboard or mouse"
                        tooltipText: "It stops while you type or move the mouse, and goes on once you stop"
                        checked: root.pauses
                        rowCursor: root.cursorOn && root.cursorKey === "pause"
                        onToggled: { root.cursorKey = "pause"; root.set("pause_while_active", !root.pauses) }
                        Component.onCompleted: root.register("pause", pauseRow)
                    }

                    // Resume & While-active segmented controls
                    ColumnLayout {
                        Layout.fillWidth: true
                        Layout.margins: Commons.Style.space(8)
                        visible: root.pauses
                        spacing: Commons.Style.space(10)

                        ColumnLayout {
                            Layout.fillWidth: true
                            spacing: Commons.Style.space(6)
                            C.Label {
                                text: "Resume after"
                                tone: "muted"
                                font.pixelSize: Commons.Style.font.bodySmall
                                wrapMode: Text.NoWrap
                            }
                            C.Segmented {
                                id: resumeGroup
                                Layout.fillWidth: true
                                options: Format.resumeOptions(root.resume).map(o => Object.assign({}, o, { tooltip: "Goes on after " + o.label + " without typing or moving the mouse" }))
                                value: String(root.resume)
                                fontSize: Commons.Style.font.body
                                cursorIndex: root.cursorOn && root.cursorKey === "resume" ? Math.max(0, options.findIndex(o => o.value === value)) : -1
                                onChanged: function(v) { root.cursorKey = "resume"; root.set("resume_after_idle", Number(v)) }
                                Component.onCompleted: root.register("resume", resumeGroup)
                            }
                        }

                        ColumnLayout {
                            Layout.fillWidth: true
                            spacing: Commons.Style.space(6)
                            C.Label {
                                text: "While you work"
                                tone: "muted"
                                font.pixelSize: Commons.Style.font.bodySmall
                                wrapMode: Text.NoWrap
                            }
                            C.Segmented {
                                id: whileGroup
                                Layout.fillWidth: true
                                options: [
                                    { value: "freeze", label: "Freeze", tooltip: "Keeps the frame it was on" },
                                    { value: "still", label: "Show still image", tooltip: "Fades to the still wallpaper" }
                                ]
                                value: root.whileActive
                                fontSize: Commons.Style.font.body
                                cursorIndex: root.cursorOn && root.cursorKey === "while" ? (root.whileActive === "still" ? 1 : 0) : -1
                                onChanged: function(v) { root.cursorKey = "while"; root.set("while_active", v) }
                                Component.onCompleted: root.register("while", whileGroup)
                            }
                        }
                    }
                }
            }

            C.TextLink {
                id: defaultsLink
                visible: root.custom
                text: "Use defaults"
                tooltipText: "Back to the settings every theme starts with"
                hasCursor: root.cursorOn && root.cursorKey === "defaults"
                Layout.leftMargin: -inset
                onClicked: root.useDefaults()
                Component.onCompleted: root.register("defaults", defaultsLink)
            }

            Item { Layout.preferredHeight: Commons.Style.space(4) }
        }
    }
}
