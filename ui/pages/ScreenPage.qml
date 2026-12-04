pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Window
import QtQuick.Layouts
import QtQuick.Controls as Controls
import qs.Commons as Commons
import qs.Ui as Ui
import "../../js/Format.js" as Format
import "../../js/Icons.js" as Icons
import "../components" as C

// Single LCD screen editor page (steps: screen | pick | crop) with sticky
// PageHeader, sticky MediaPicker tabs/search on pick step, themed brightness
// SliderRow, SwitchRow for Shuffle, and ProgressBar on media prepare jobs.
FocusScope {
    id: root
    required property var service
    property string role: ""
    property var initial: null
    signal backRequested()

    property string step: "screen"              // screen | pick | crop
    property var adding: ({ then: "set", at: null })
    property string tab: "theme"
    property bool tabDecided: false
    property var cropItem: null
    property string cropFrom: "pick"
    property string cursorKey: ""
    property bool keyNav: false
    property int grabbed: -1
    property var items: ({})
    property real localBrightness: -1
    readonly property int overdraw: Commons.Style.space(8)

    implicitWidth: Commons.Style.space(Icons.PANEL_WIDTH)
    implicitHeight: header.implicitHeight + Commons.Style.space(12)
        + (step === "pick" && pickerLoader.item ? pickerLoader.item.implicitHeight
           : body.implicitHeight)

    readonly property bool hasService: service !== null && service !== undefined
    readonly property var view: hasService ? service.screensView : null
    readonly property var scr: view && Array.isArray(view.screens) ? view.screens.find(s => s && s.role === role) || null : null
    readonly property var job: hasService && typeof service.jobFor === "function" ? service.jobFor(role) : null
    readonly property var pv: hasService && typeof service.screenPreview === "function" ? service.screenPreview(role) : null
    readonly property bool live: hasService && service.previewLive === true && !!service.preview && !!service.preview.screens
    readonly property bool screensOn: !hasService || service.screens !== "off"
    readonly property bool narrow: width < Commons.Style.space(Icons.NARROW_WIDTH)
    readonly property string kind: scr ? String(scr.kind || "") : ""
    readonly property string shape: scr ? String(scr.shape || "square") : "square"
    readonly property real aspect: Format.screenAspect(scr)
    readonly property string short: scr ? Format.screenShort(scr) : Format.screenShort(role)
    readonly property var media: scr && scr.media ? scr.media : null
    readonly property var probe: media && media.probe ? media.probe : ({})
    readonly property string mediaKind: String(probe.kind || (media ? media.type : "") || "")
    readonly property var clips: scr && scr.clips && Array.isArray(scr.clips.items) ? scr.clips : null
    readonly property var clipItems: clips ? clips.items : []
    readonly property bool listLayout: kind === "pump" && clipItems.length > 1
    readonly property int clipCount: clipItems.length || (media ? 1 : 0)
    readonly property bool templateMode: !!scr && !!scr.modes && scr.modes.current === "template"
    readonly property bool canModes: !!scr && !!scr.modes && Array.isArray(scr.modes.can) && scr.modes.can.indexOf("template") >= 0 && scr.modes.can.indexOf("media") >= 0
    readonly property bool isEmpty: !!scr && !media && !templateMode
    readonly property bool managed: !scr || scr.managed !== false
    readonly property bool listTarget: !!scr && !!scr.target && scr.target.kind === "list"
    readonly property var clipJob: job && Format.jobRunning(job) && job.then === "clip-add" ? job : null
    readonly property var line: Format.screenLine(scr, clipJob ? null : job, pv, { previewLive: live, screensOn: screensOn })
    readonly property var note: hasService && service.mediaNote && service.mediaNote.role === role ? service.mediaNote : null
    readonly property var bright: scr && scr.brightness ? scr.brightness : null
    readonly property int brightValue: localBrightness >= 0 ? Math.round(localBrightness)
        : bright && bright.value !== null && bright.value !== undefined ? Number(bright.value)
        : bright && isFinite(Number(bright.effective)) ? Number(bright.effective) : 100
    readonly property bool brightSet: localBrightness >= 0 ? true : !!bright && bright.value !== null && bright.value !== undefined
    readonly property var limits: view && view.limits ? view.limits : ({})
    readonly property bool canAddClip: kind === "pump" && !isEmpty && !templateMode && (listLayout || mediaKind === "video" || (media && media.type === "video"))
    readonly property string subtitle: step === "pick" ? (adding.then === "clip-add" ? "Add a clip" : "Choose what it shows")
        : step === "crop" ? "Crop to fit"
        : kind === "pump" && !isEmpty && (listLayout || mediaKind === "video") ? Format.clipsSummary(clips)
        : kind === "fan" ? Format.placeWords(scr ? scr.place : "").replace(/^./, c => c.toUpperCase()) : ""
    readonly property var setJob: job && Format.jobRunning(job) && !clipJob ? job : null
    readonly property string setJobThumb: setJob ? jobThumb(setJob) : ""
    readonly property bool misfit: !!media && ["poor", "cropped"].indexOf(Format.fitState(media.fit)) >= 0

    onClipItemsChanged: if (grabbed >= clipItems.length) grabbed = -1
    onBrightChanged: if (localBrightness >= 0 && (!hasService || service.editPending !== true || (bright && Number(bright.value) === Math.round(localBrightness)))) localBrightness = -1

    function register(k, item) { items[k] = item }
    function unregister(k, item) { if (items[k] === item) delete items[k] }
    function showItem(item) {
        if (!item || !item.mapToItem) return
        if (step === "pick" && pickerLoader.item) { pickerLoader.item.scrollToItem(item); return }
        const y = item.mapToItem(scroller.contentItem, 0, 0).y
        if (y < scroller.contentY) scroller.contentY = Math.max(0, y - Commons.Style.space(4))
        else if (y + item.height > scroller.contentY + scroller.height)
            scroller.contentY = Math.min(y + item.height - scroller.height + Commons.Style.space(4), Math.max(0, scroller.contentHeight - scroller.height))
    }

    // ---- steps ------------------------------------------------------------
    function openPick(then, at) {
        adding = { then: then || "set", at: at === undefined ? null : at }
        step = "pick"
        tabDecided = false
        cursorKey = ""
        if (hasService) service.listMedia(tab, role, "", 0)
        root.forceActiveFocus()
    }
    function setTab(t) {
        if (t !== "theme" && t !== "library" && t !== "files") return
        tab = t
        tabDecided = true
        if (hasService) service.listMedia(t, role, pickerLoader.item ? pickerLoader.item.searchText : "", 0)
    }
    Connections {
        target: root.hasService ? root.service : null
        ignoreUnknownSignals: true
        function onMediaListChanged() {
            const l = root.service.mediaList
            if (root.step !== "pick" || root.tabDecided || !l || root.service.mediaListState === "loading") return
            root.tabDecided = true
            if (root.tab === "theme" && !(l.items || []).some(it => it && Format.fitState(it.fit) !== "poor")) root.setTab("library")
        }
    }
    function openCrop(item, from) {
        cropItem = item
        cropFrom = from || "pick"
        step = "crop"
        cursorKey = ""
        scroller.contentY = 0
        if (hasService && item && item.path) service.frameAt(String(item.path), -1)
        root.forceActiveFocus()
    }
    function toScreen() {
        step = "screen"
        cropItem = null
        cursorKey = ""
        keyNav = false
        scroller.contentY = 0
        root.forceActiveFocus()
    }
    function choose(item) {
        if (!item || !hasService) return
        if (!Format.fitsAsIs(item.fit)) { openCrop(item, "pick"); return }
        const then = adding.then
        if (tab === "theme" && item.rel) {
            if (then === "clip-add") service.clipAdd(role, String(item.rel), adding.at)
            else service.setScreenMedia(role, String(item.rel), false)
        } else {
            service.prepareMedia(role, String(item.path), { then: then, at: adding.at, thumb: String(item.thumb || "") })
        }
        toScreen()
    }
    function useCrop(crop, time) {
        if (!cropItem || !hasService) return
        service.prepareMedia(role, String(cropItem.path), { crop: crop, time: time, then: adding.then, at: adding.at, thumb: String(cropItem.thumb || "") })
        toScreen()
    }
    function cropCurrent() {
        if (!media) return
        adding = { then: "set", at: null }
        openCrop({ path: String(media.abs || ""), kind: mediaKind, w: probe.w, h: probe.h, duration: probe.duration,
                   thumb: String(media.thumb || ""), title: String(media.title || "") }, "screen")
    }
    function back() {
        if (menu.opened) { menu.close(); return }
        if (grabbed >= 0) { grabbed = -1; return }
        if (step === "crop") { if (cropFrom === "pick") { step = "pick"; cursorKey = "" } else toScreen(); return }
        if (step === "pick") { toScreen(); return }
        backRequested()
    }

    // ---- screen actions ---------------------------------------------------
    function act(a) {
        if (a === "cancel") cancelJob()
        else if (a === "retry") { if (job && hasService) service.retryMedia(job.id) }
        else if (a === "choose") openPick("set")
        else if (a === "crop") cropCurrent()
    }
    function cancelJob() { const j = clipJob || job; if (j && hasService) service.cancelMedia(j.id) }
    function removeMedia() { if (hasService && !listTarget) service.setScreenMedia(role, "none", false) }
    function moveClip(from, to) { if (hasService) service.clipMove(role, from, to) }
    function removeClip(i) {
        if (!hasService) return
        grabbed = -1
        if (clipItems.length > 1) service.clipRemove(role, i)
        else removeMedia()
    }
    function jobThumb(j) { return hasService && j && typeof service.jobThumb === "function" ? String(service.jobThumb(j.id) || "") : "" }
    function setBrightness(v) {
        if (!hasService) return
        const n = Math.max(0, Math.min(100, Math.round(v / 5) * 5))
        localBrightness = n
        service.setScreenBrightness(role, n)
    }
    function resetBrightness() {
        const was = brightSet
        localBrightness = -1
        if (hasService && was) service.setScreenBrightness(role, null)
    }
    function setEvery(seconds) { if (hasService && clips) service.setRotation(role, Number(seconds), clips.shuffle === true) }
    function setShuffle(on) { if (hasService && clips) service.setRotation(role, Number(clips.rotate) || 0, !!on) }
    function setMode(m) {
        if (!hasService || !scr) return
        if (m === (templateMode ? "template" : "media")) return
        const cur = scr.target && scr.target.path ? Format.ptrGet(service.editorDraft || {}, String(scr.target.path)) : null
        const prev = cur && cur._prev ? cur._prev : scr.entry && scr.entry._prev ? scr.entry._prev : null
        if (m === "template" || (prev && prev.path)) service.setScreenMode(role, m)
        else openPick("set")
    }

    // ---- keys -------------------------------------------------------------
    readonly property var rows: {
        if (step !== "screen" || !scr) return []
        const r = []
        if (canModes) r.push("shows")
        if (line.action !== "") r.push("action")
        if (listLayout) {
            for (let i = 0; i < clipItems.length; i++) r.push("clip:" + i)
            if (clipJob) r.push("job")
            r.push("add", "every", "shuffle")
        } else if (managed) {
            r.push("change")
            if (!isEmpty && !listTarget) r.push("remove")
            if (canAddClip) r.push("add")
        }
        if (managed && !isEmpty) r.push("brightness")
        return r
    }
    function moveCursor(d) {
        keyNav = true
        const r = rows
        let i = r.indexOf(cursorKey)
        i = i < 0 ? (d > 0 ? 0 : r.length - 1) : Math.max(0, Math.min(r.length - 1, i + d))
        cursorKey = r[i] || ""
        Qt.callLater(() => showItem(items[cursorKey] || null))
    }
    function stepRow(k, d) {
        if (k === "brightness") { setBrightness(brightValue + d * 5); return true }
        if (k === "every" && clips) { setEvery(Format.rotateStep(clips.rotate, d, limits.rotate_choices)); return true }
        if (k === "shows") { setMode(d > 0 ? "media" : "template"); return true }
        if (k === "shuffle" && clips) { setShuffle(d > 0); return true }
        return false
    }
    function activateRow(k) {
        if (k === "shows") setMode(templateMode ? "media" : "template")
        else if (k === "action") act(line.action)
        else if (k === "change") openPick("set")
        else if (k === "remove") removeMedia()
        else if (k === "add") openPick(listLayout || canAddClip ? "clip-add" : "set", clipCount)
        else if (k === "shuffle" && clips) setShuffle(clips.shuffle !== true)
        else if (k === "job") cancelJob()
        else if (k.indexOf("clip:") === 0) { const n = Number(k.slice(5)); grabbed = grabbed === n ? -1 : n }
    }
    function textFocused() {
        const f = root.Window.activeFocusItem
        return !!f && f !== root && f.echoMode !== undefined && f.selectByMouse !== undefined
    }
    Keys.onPressed: function(event) { handleKey(event) }
    function handleKey(event) {
        const shift = (event.modifiers & Qt.ShiftModifier) !== 0
        const alt = (event.modifiers & Qt.AltModifier) !== 0
        if (textFocused()) {
            if (event.key === Qt.Key_Escape) { root.forceActiveFocus(); event.accepted = true }
            return
        }
        if (event.key === Qt.Key_Escape) { back(); event.accepted = true; return }
        if (step === "crop") {
            if (cropLoader.item && cropLoader.item.handleKey(event)) event.accepted = true
            return
        }
        if (step === "pick") {
            const p = pickerLoader.item
            if (!p) return
            const tabs = ["theme", "library", "files"]
            if (event.key === Qt.Key_Tab || event.key === Qt.Key_Backtab) {
                const d = event.key === Qt.Key_Backtab || shift ? -1 : 1
                setTab(tabs[(tabs.indexOf(tab) + d + 3) % 3]); event.accepted = true; return
            }
            if (event.text === "1" || event.text === "2" || event.text === "3") { setTab(tabs[Number(event.text) - 1]); event.accepted = true; return }
            if (event.text === "/") { p.focusSearch(); event.accepted = true; return }
            const dx = event.key === Qt.Key_Right || event.text === "l" ? 1 : event.key === Qt.Key_Left || event.text === "h" ? -1 : 0
            const dy = event.key === Qt.Key_Down || event.text === "j" ? 1 : event.key === Qt.Key_Up || event.text === "k" ? -1 : 0
            if (dx || dy) { p.moveCursor(dx, dy); Qt.callLater(() => showItem(items[p.cursor === -2 ? "media:more" : "media:" + p.cursor] || null)); event.accepted = true; return }
            if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter || event.key === Qt.Key_Space) { p.activateCursor(); event.accepted = true }
            return
        }
        if (event.key === Qt.Key_Menu || (event.key === Qt.Key_F10 && shift)) { if (kind === "fan") openMenu(); event.accepted = true; return }
        const down = event.key === Qt.Key_Down || event.text === "j" || event.text === "J"
        const up = event.key === Qt.Key_Up || event.text === "k" || event.text === "K"
        const onClip = cursorKey.indexOf("clip:") === 0
        const n = onClip ? Number(cursorKey.slice(5)) : -1
        if (onClip && (down || up) && (grabbed === n || shift || alt || event.text === "J" || event.text === "K")) {
            const to = Math.max(0, Math.min(clipItems.length - 1, n + (down ? 1 : -1)))
            if (to !== n) {
                if (clipLoader.item) clipLoader.item.move(n, to)
                if (grabbed === n) grabbed = to
                cursorKey = "clip:" + to
            }
            event.accepted = true
            return
        }
        if (onClip && (event.text === "x" || event.key === Qt.Key_Delete)) { removeClip(n); event.accepted = true; return }
        if (down) { grabbed = -1; moveCursor(1); event.accepted = true; return }
        if (up) { grabbed = -1; moveCursor(-1); event.accepted = true; return }
        if (event.key === Qt.Key_Right || event.text === "l") { if (stepRow(cursorKey, 1)) event.accepted = true; return }
        if (event.key === Qt.Key_Left || event.text === "h") { if (stepRow(cursorKey, -1)) event.accepted = true; return }
        if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter || event.key === Qt.Key_Space) {
            if (!keyNav) moveCursor(1)
            else if (cursorKey) activateRow(cursorKey)
            event.accepted = true
            return
        }
        if (event.text === "r") { resetBrightness(); event.accepted = true }
    }
    function replayKeys(list) {
        for (const k of (list || [])) handleKey({ key: Number(k.key || 0), text: String(k.text || ""), modifiers: Number(k.modifiers || 0), accepted: false })
    }

    function openMenu() {
        menu.items = [{ key: "allfans", label: "Use on every fan screen", glyph: Icons.FAN, enabled: !!media && !templateMode,
                        tip: media ? "Every fan screen shows this, and their own choices go" : "Choose something for this screen first" }]
        menu.openAt(menuButton)
    }
    function popupBottom() { return menu.bottomY() }

    Component.onCompleted: {
        const i = initial || {}
        if (i.tab) tab = String(i.tab)
        if (i.adding) adding = { then: String(i.adding.then || "set"), at: i.adding.at === undefined ? null : i.adding.at }
        if (i.step === "pick") { step = "pick"; tabDecided = true }
        if (i.step === "crop") {
            step = "crop"
            cropFrom = i.cropFrom ? String(i.cropFrom) : "pick"
            const list = hasService && service.mediaList && Array.isArray(service.mediaList.items) ? service.mediaList.items : []
            cropItem = i.cropItem && typeof i.cropItem === "object" ? i.cropItem : list[Number(i.cropIndex || 0)] || null
        }
        if (i.grabbed !== undefined) grabbed = Number(i.grabbed)
        if (i.cursor !== undefined) { keyNav = true; cursorKey = String(i.cursor) }
        if (i.brightness !== undefined) localBrightness = Number(i.brightness)
        Qt.callLater(() => {
            if (i.query !== undefined && pickerLoader.item) pickerLoader.item.presetQuery(String(i.query))
            if (i.pickCursor !== undefined && pickerLoader.item) { pickerLoader.item.keyNav = true; pickerLoader.item.cursor = Number(i.pickCursor) }
            if (i.crop && cropLoader.item) cropLoader.item.restore(i.crop)
            if (i.drag && clipLoader.item) clipLoader.item.dragState = i.drag
            if (Array.isArray(i.keys)) replayKeys(i.keys)
            if (i.menu) openMenu()
        })
    }

    // ---- Sticky header ----------------------------------------------------
    C.PageHeader {
        id: header
        anchors.top: parent.top
        anchors.left: parent.left
        anchors.right: parent.right
        title: root.short
        subtitle: root.subtitle
        backTooltip: root.step !== "screen" ? "Back"
            : root.hasService && root.service.editorName ? "Back to " + Format.themeName(root.service.editorName) : "Back to the theme"
        scrolled: root.step !== "pick" && scroller.contentY > 2
        onBackClicked: root.back()

        C.IconButton {
            id: menuButton
            visible: root.step === "screen" && root.kind === "fan" && root.managed
            glyph: Icons.MORE
            tooltipText: "More"
            onClicked: root.openMenu()
        }
    }

    // ---- Pick step (fills below header with sticky tabs + search) ---------
    Loader {
        id: pickerLoader
        anchors.top: header.bottom
        anchors.topMargin: Commons.Style.space(10)
        anchors.bottom: parent.bottom
        anchors.left: parent.left
        anchors.right: parent.right
        active: root.step === "pick" && !!root.scr
        visible: active
        sourceComponent: MediaPicker {
            page: root
            screen: root.scr
            tab: root.tab
            list: root.hasService ? root.service.mediaList : null
            listState: root.hasService ? String(root.service.mediaListState || "idle") : "idle"
            listError: root.hasService ? String(root.service.mediaListError || "") : ""
            onTabChosen: function(t) { root.setTab(t) }
            onQueryEdited: function(q) { if (root.hasService) root.service.listMedia(root.tab, root.role, q, 0) }
            onChosen: function(it) { root.choose(it) }
            onMoreRequested: if (root.hasService) root.service.moreMedia()
        }
    }

    // ---- Screen & Crop steps (scrollable below sticky header) -------------
    Flickable {
        id: scroller
        anchors.top: header.bottom
        anchors.bottom: parent.bottom
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.leftMargin: -root.overdraw
        anchors.rightMargin: -root.overdraw
        visible: root.step !== "pick"
        contentHeight: body.implicitHeight + Commons.Style.space(12)
        clip: true
        boundsBehavior: Flickable.StopAtBounds
        Controls.ScrollBar.vertical: Controls.ScrollBar {
            policy: scroller.contentHeight > scroller.height ? Controls.ScrollBar.AsNeeded : Controls.ScrollBar.AlwaysOff
        }

        ColumnLayout {
            id: body
            x: root.overdraw
            y: Commons.Style.space(10)
            width: scroller.width - root.overdraw * 2
            spacing: 0

            C.Label {
                Layout.fillWidth: true
                visible: !root.scr
                tone: "muted"
                text: root.hasService && root.service.screensState === "failed"
                    ? String(root.service.screensError || "Couldn't read the screens.") : "Reading the screens…"
            }

            C.Notice {
                Layout.fillWidth: true
                Layout.bottomMargin: Commons.Style.space(12)
                visible: root.step !== "crop" && !!root.view && !!root.view.disk && !!root.view.disk.warn
                glyph: Icons.HARDDISK
                text: root.view && root.view.disk && /stage/.test(String(root.view.disk.warn || ""))
                    ? "Media waiting to be saved takes a lot of room. Save or discard a theme to free it."
                    : "Your disk is nearly full. New media may not fit."
            }

            // ---- screen step
            ColumnLayout {
                Layout.fillWidth: true
                visible: root.step === "screen" && !!root.scr
                spacing: 0

                // Status & note banner
                C.SurfaceCard {
                    Layout.fillWidth: true
                    Layout.bottomMargin: Commons.Style.space(12)
                    visible: root.line.text !== "" || !!root.note
                    urgent: root.line.level === "urgent" || (!!root.note && root.note.level === "urgent")
                    implicitHeight: statusCol.implicitHeight + Commons.Style.space(10) * 2

                    ColumnLayout {
                        id: statusCol
                        anchors.left: parent.left
                        anchors.right: parent.right
                        anchors.top: parent.top
                        anchors.margins: Commons.Style.space(10)
                        spacing: Commons.Style.space(6)

                        RowLayout {
                            Layout.fillWidth: true
                            spacing: Commons.Style.space(8)
                            ColumnLayout {
                                Layout.fillWidth: true
                                Layout.alignment: Qt.AlignVCenter
                                spacing: Commons.Style.space(2)
                                C.Label {
                                    id: lineLabel
                                    Layout.fillWidth: true
                                    visible: text !== ""
                                    text: root.line.text
                                    tone: root.line.level === "urgent" ? "urgent" : "text"
                                    wrapMode: Text.NoWrap
                                    elide: Text.ElideRight
                                    MouseArea { id: lineMouse; anchors.fill: parent; hoverEnabled: true; acceptedButtons: Qt.NoButton }
                                    Ui.PanelToolTip {
                                        readonly property string full: [lineLabel.truncated ? root.line.text : "", root.line.tip].filter(x => x !== "").join("\n")
                                        visible: lineMouse.containsMouse && full !== ""
                                        text: full
                                    }
                                }
                                C.Label {
                                    Layout.fillWidth: true
                                    visible: !!root.note
                                    text: root.note ? String(root.note.text) : ""
                                    tone: root.note && root.note.level === "urgent" ? "urgent" : "muted"
                                    font.pixelSize: Commons.Style.font.bodySmall
                                    MouseArea { id: noteMouse; anchors.fill: parent; hoverEnabled: true; acceptedButtons: Qt.NoButton }
                                    Ui.PanelToolTip { visible: noteMouse.containsMouse && !!root.note && !!root.note.tip; text: root.note && root.note.tip ? String(root.note.tip) : "" }
                                }
                            }
                            C.Action {
                                id: lineAction
                                visible: root.line.action !== ""
                                text: ({ cancel: "Cancel", retry: "Try again", choose: "Choose another", crop: "Crop to fit" })[root.line.action] || ""
                                fontSize: Commons.Style.font.bodySmall
                                hasCursor: root.keyNav && root.cursorKey === "action"
                                Layout.alignment: Qt.AlignVCenter
                                onClicked: root.act(root.line.action)
                                Component.onCompleted: root.register("action", lineAction)
                                Component.onDestruction: root.unregister("action", lineAction)
                            }
                        }
                        C.ProgressBar {
                            Layout.fillWidth: true
                            visible: !!root.setJob
                            active: visible
                            value: root.setJob && ["probing", "estimating", "encoding", "finishing"].indexOf(String(root.setJob.state)) >= 0
                                ? Format.jobPercent(root.setJob) / 100 : -1
                        }
                    }
                }

                // 8.8" screen mode toggle
                ColumnLayout {
                    Layout.fillWidth: true
                    Layout.bottomMargin: Commons.Style.space(12)
                    visible: root.canModes
                    spacing: Commons.Style.space(6)
                    C.Label { text: "Shows"; tone: "muted"; font.pixelSize: Commons.Style.font.bodySmall }
                    C.Segmented {
                        id: showsGroup
                        Layout.fillWidth: true
                        options: [
                            { value: "template", label: "Clock and stats", tooltip: "The theme's clock, date and readings layout" },
                            { value: "media", label: "Picture or video", tooltip: "A picture or video of your choosing" }
                        ]
                        value: root.templateMode ? "template" : "media"
                        fontSize: Commons.Style.font.body
                        cursorIndex: root.keyNav && root.cursorKey === "shows" ? (root.templateMode ? 0 : 1) : -1
                        onChanged: function(v) { root.setMode(v) }
                        Component.onCompleted: root.register("shows", showsGroup)
                        Component.onDestruction: root.unregister("shows", showsGroup)
                    }
                }

                // Single media hero card
                C.SurfaceCard {
                    Layout.fillWidth: true
                    visible: !root.listLayout
                    implicitHeight: mediaBlock.implicitHeight + Commons.Style.space(12) * 2

                    GridLayout {
                        id: mediaBlock
                        anchors.left: parent.left
                        anchors.right: parent.right
                        anchors.top: parent.top
                        anchors.margins: Commons.Style.space(12)
                        readonly property bool stacked: root.shape === "strip"
                        columns: stacked ? 1 : 2
                        columnSpacing: Commons.Style.space(14)
                        rowSpacing: Commons.Style.space(12)
                        readonly property int picW: stacked ? Math.max(1, body.width - Commons.Style.space(24))
                            : root.shape === "wide-curve" || root.shape === "wide" ? Commons.Style.space(root.narrow ? 140 : 186)
                            : Commons.Style.space(root.narrow ? 96 : 114)

                        C.MediaThumb {
                            Layout.preferredWidth: mediaBlock.picW
                            Layout.preferredHeight: Math.round(mediaBlock.picW / Math.max(0.1, root.aspect))
                            Layout.alignment: Qt.AlignTop
                            source: root.setJobThumb !== "" ? root.setJobThumb
                                : root.templateMode && root.scr && root.scr.template ? String(root.scr.template.thumb || "")
                                : root.media ? String(root.media.thumb || "") : ""
                            thumbState: root.setJobThumb === "" && root.media ? String(root.media.thumb_state || "") : ""
                            fit: root.misfit && root.setJobThumb === "" ? "contain" : "cover"
                            round: root.shape === "round"
                            glyph: Format.screenGlyph(root.kind)
                            ring: root.scr && root.scr.changed ? "changed" : ""
                            dim: root.setJob ? 0.45 : 0
                            opacity: root.managed ? 1 : 0.45
                            MouseArea { id: picMouse; anchors.fill: parent; hoverEnabled: true; acceptedButtons: Qt.NoButton }
                            Ui.PanelToolTip {
                                readonly property string full: {
                                    if (!root.media || root.templateMode) return ""
                                    const dims = Number(root.probe.w) > 0 ? root.probe.w + "×" + root.probe.h : ""
                                    return [String(root.media.title || ""), dims, root.media.fit ? Format.fitTip(root.media.fit, root.short) : ""].filter(x => x).join("\n")
                                }
                                visible: picMouse.containsMouse && full !== ""
                                text: full
                            }
                        }

                        ColumnLayout {
                            Layout.fillWidth: true
                            Layout.alignment: mediaBlock.stacked ? Qt.AlignLeft : Qt.AlignVCenter
                            visible: !root.templateMode
                            spacing: Commons.Style.space(10)
                            C.Label {
                                Layout.fillWidth: true
                                readonly property var src: root.setJobThumb !== "" && root.setJob && root.setJob.source ? root.setJob.source : null
                                text: !root.managed ? "Not managed"
                                    : src ? [Format.mediaKindWord(src.kind), Format.clipLength(src.duration)].filter(x => x).join(" · ")
                                    : root.templateMode ? "Clock and stats"
                                    : root.isEmpty ? "Unchanged"
                                    : [Format.mediaKindWord(root.mediaKind), Format.clipLength(root.probe.duration)].filter(x => x).join(" · ")
                                tone: root.isEmpty || !root.managed ? "muted" : "text"
                                wrapMode: Text.NoWrap
                                elide: Text.ElideRight
                                MouseArea { id: metaMouse; anchors.fill: parent; hoverEnabled: true; acceptedButtons: Qt.NoButton }
                                Ui.PanelToolTip {
                                    visible: metaMouse.containsMouse && (root.isEmpty || !root.managed)
                                    text: !root.managed ? "The hardware profile leaves this screen alone" : "This theme leaves this screen as it is"
                                }
                            }
                            Flow {
                                Layout.fillWidth: true
                                visible: root.managed
                                spacing: Commons.Style.space(8)
                                C.Action {
                                    id: changeAction
                                    text: root.isEmpty ? "Choose…" : "Change…"
                                    tooltipText: "Pick a picture or video for the " + root.short.toLowerCase()
                                    hasCursor: root.keyNav && root.cursorKey === "change"
                                    onClicked: root.openPick("set")
                                    Component.onCompleted: root.register("change", changeAction)
                                    Component.onDestruction: root.unregister("change", changeAction)
                                }
                                C.Action {
                                    id: removeAction
                                    visible: !root.isEmpty && !root.listTarget
                                    text: "Remove"
                                    tooltipText: "This theme leaves the " + root.short.toLowerCase() + " as it is"
                                    hasCursor: root.keyNav && root.cursorKey === "remove"
                                    onClicked: root.removeMedia()
                                    Component.onCompleted: root.register("remove", removeAction)
                                    Component.onDestruction: root.unregister("remove", removeAction)
                                }
                            }
                        }
                    }
                }

                // Multi-clip list for pump
                Loader {
                    id: clipLoader
                    Layout.fillWidth: true
                    active: root.listLayout
                    visible: active
                    sourceComponent: ClipList {
                        page: root
                        items: root.clipItems
                        job: root.clipJob
                        aspect: root.aspect
                    }
                }

                C.Action {
                    id: addAction
                    Layout.topMargin: Commons.Style.space(10)
                    visible: root.canAddClip
                    text: "Add clip"
                    iconText: Icons.PLUS
                    fontSize: Commons.Style.font.bodySmall
                    enabled: !root.clipJob && root.clipCount < (root.clips && root.clips.max ? Number(root.clips.max) : Number(root.limits.clips_max) || 64)
                    tooltipText: root.clipJob ? "Waits for the clip being prepared"
                        : root.listLayout ? "Add a video to take turns with these"
                        : "Add a second video: they take turns on the pump"
                    hasCursor: root.keyNav && root.cursorKey === "add"
                    onClicked: root.openPick(root.listLayout || root.canAddClip ? "clip-add" : "set", root.clipCount)
                    Component.onCompleted: root.register("add", addAction)
                    Component.onDestruction: root.unregister("add", addAction)
                }

                // Rotation controls (for multi-clip pump)
                C.SurfaceCard {
                    Layout.fillWidth: true
                    Layout.topMargin: Commons.Style.space(14)
                    visible: root.listLayout
                    implicitHeight: rotCol.implicitHeight + Commons.Style.space(8) * 2

                    ColumnLayout {
                        id: rotCol
                        anchors.left: parent.left
                        anchors.right: parent.right
                        anchors.top: parent.top
                        anchors.margins: Commons.Style.space(8)
                        spacing: Commons.Style.space(8)

                        ColumnLayout {
                            Layout.fillWidth: true
                            Layout.leftMargin: Commons.Style.space(4)
                            Layout.rightMargin: Commons.Style.space(4)
                            spacing: Commons.Style.space(6)
                            C.Label { text: "Change every"; tone: "muted"; font.pixelSize: Commons.Style.font.bodySmall }
                            C.Segmented {
                                id: everyGroup
                                Layout.fillWidth: true
                                readonly property var opts: Format.rotateOptions(root.limits.rotate_choices)
                                options: opts.map(o => Object.assign({}, o, { tooltip: o.value === "0" ? "Stay on the first clip" : "Next clip every " + o.label }))
                                value: root.clips ? String(Number(root.clips.rotate) || 0) : ""
                                fontSize: Commons.Style.font.body
                                cursorIndex: root.keyNav && root.cursorKey === "every" ? Math.max(0, opts.findIndex(o => o.value === value)) : -1
                                onChanged: function(v) { root.setEvery(Number(v)) }
                                Component.onCompleted: root.register("every", everyGroup)
                                Component.onDestruction: root.unregister("every", everyGroup)
                            }
                        }

                        C.SwitchRow {
                            id: shuffleRow
                            Layout.fillWidth: true
                            compact: true
                            title: "Shuffle"
                            subtitle: "Take turns in a random order"
                            checked: !!root.clips && root.clips.shuffle === true
                            rowCursor: root.keyNav && root.cursorKey === "shuffle"
                            onToggled: root.setShuffle(!checked)
                            Component.onCompleted: root.register("shuffle", shuffleRow)
                            Component.onDestruction: root.unregister("shuffle", shuffleRow)
                        }
                    }
                }

                // Brightness slider (themed light/dark knob)
                C.SliderRow {
                    id: brightSlider
                    Layout.topMargin: Commons.Style.space(14)
                    visible: root.managed && !root.isEmpty
                    label: "Brightness"
                    valueText: root.brightValue + " %"
                    minimum: 0
                    maximum: 100
                    step: 5
                    integer: true
                    value: root.brightValue
                    hasCursor: root.keyNav && root.cursorKey === "brightness"
                    showReset: root.brightSet
                    resetText: "Use default"
                    resetTooltip: "Back to the screen's own brightness"
                    accessibleName: "Brightness"
                    onMoved: function(v) { if (Math.round(v / 5) * 5 !== root.brightValue) root.setBrightness(v) }
                    onResetClicked: root.resetBrightness()
                    Component.onCompleted: root.register("brightness", brightSlider)
                    Component.onDestruction: root.unregister("brightness", brightSlider)
                }
            }

            // ---- crop step
            Loader {
                id: cropLoader
                Layout.fillWidth: true
                active: root.step === "crop" && !!root.scr && !!root.cropItem
                visible: active
                sourceComponent: CropView {
                    page: root
                    item: root.cropItem
                    frame: root.hasService ? root.service.frame : null
                    frameState: root.hasService ? String(root.service.frameState || "idle") : "idle"
                    screen: root.scr
                    onUseRequested: function(crop, time) { root.useCrop(crop, time) }
                    onFrameWanted: function(t) { if (root.hasService && root.cropItem) root.service.frameAt(String(root.cropItem.path), t) }
                }
            }

            Item { Layout.preferredHeight: Commons.Style.space(4) }
        }
    }

    C.MenuPopup {
        id: menu
        onChosen: function(key) {
            if (key === "allfans" && root.media && root.hasService)
                root.service.setScreenMedia(root.role, String(root.media.rel || ""), true)
        }
        onClosed: root.forceActiveFocus()
    }
}
