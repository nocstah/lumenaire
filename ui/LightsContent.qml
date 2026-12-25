pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Window
import Quickshell.Io
import qs.Commons as Commons
import qs.Ui as Ui
import "../js/Format.js" as Format
import "../js/Icons.js" as Icons
import "components" as C
import "pages" as Pages

// Lightweight 6-page panel router hosted by Panel.qml (and tests/render.qml).
// Pages: "main" | "new" | "editor" | "screen" | "wallpaper" | "omarchy".
// Each page owns its own sticky header and scrollable body; shared context
// menus and confirmation overlays are anchored safely at this router root.
FocusScope {
    id: root
    required property var service
    signal closeRequested()
    signal tabRequested(int direction)

    property bool shown: true
    property int maxHeight: Commons.Style.space(Icons.PANEL_MAX_HEIGHT)
    property real fixedNow: 0
    property real tickNow: Date.now() / 1000
    readonly property real now: fixedNow > 0 ? fixedNow : tickNow

    property int cursor: 0
    property bool keyNav: false
    property var confirm: null
    property string renameTo: ""
    property string page: "main"
    property var editorUi: null
    property var wizardUi: null
    property var screenUi: null
    property var wallpaperUi: null
    property var omarchyUi: null
    property var savedOffer: null
    property var pendingSave: null
    property string lastEditorState: "closed"
    property string desktopName: omarchy && omarchy.current ? String(omarchy.current) : ""
    property string desktopColorsLive: ""
    property string desktopColors: desktopColorsLive

    readonly property bool hasService: service !== null && service !== undefined
    readonly property bool ready: hasService && service.ready === true
    readonly property string engineError: hasService ? (service.engineError || "") : ""
    readonly property bool engineUsable: ready && engineError === ""
    readonly property var status: hasService && service.status ? service.status : ({})
    readonly property var themes: hasService && service.themes ? service.themes : []
    readonly property string activeTheme: hasService ? (service.activeTheme || "") : ""
    readonly property string dayTheme: hasService ? (service.dayTheme || "") : ""
    readonly property string nightTheme: hasService ? (service.nightTheme || "") : ""
    readonly property var schedule: hasService && service.schedule ? service.schedule : null
    readonly property var omarchy: hasService && service.omarchy ? service.omarchy : null
    readonly property var busy: hasService ? service.busy : null
    readonly property bool lightsOn: hasService && service.lights === "on"
    readonly property bool screensOn: hasService && service.screens === "on"
    readonly property bool daemonOffline: hasService && service.daemonState === "offline"
    readonly property var settings: hasService && service.settings ? service.settings : ({})
    readonly property var ops: hasService && service.ops ? service.ops : ({})
    readonly property bool isNight: !!schedule && schedule.enabled === true && schedule.period === "night"
    readonly property bool hasLianli: !hasService || service.hasLianli !== false
    readonly property bool hasPump: !hasService || service.hasPump !== false
    readonly property bool hasCpu: !hasService || service.hasCpuSensor !== false
    readonly property bool hasGpu: !hasService || service.hasGpuSensor !== false
    readonly property var screensWant: hasService && service.screensWant !== undefined ? service.screensWant : null
    readonly property bool hasScreens: screensWant === null || Number(screensWant) > 0
    readonly property var powerDetail: hasService && service.powerDetail !== undefined ? service.powerDetail : Format.legacyGroups()

    readonly property var handThemes: themes.filter(t => !t.auto).sort(function(a, b) {
        const ra = rank(a.name), rb = rank(b.name)
        return ra !== rb ? ra - rb : (a.name < b.name ? -1 : a.name > b.name ? 1 : 0)
    })
    readonly property var autoThemes: themes.filter(t => t.auto).sort((a, b) => a.name < b.name ? -1 : a.name > b.name ? 1 : 0)
    readonly property var flatThemes: handThemes.concat(autoThemes)
    readonly property var unsavedDrafts: (hasService && service.drafts ? service.drafts : [])
        .filter(d => d && d.name && d.mode !== "edit" && !(service.themeByName && service.themeByName[d.name])).slice(0, 3)

    readonly property bool editorAvailable: hasService && service.editorAvailable === true
    readonly property string editBlockAll: editorAvailable ? String(service.canEdit("") || "") : "engine"
    readonly property var activeEntry: hasService && service.themeByName && activeTheme ? service.themeByName[activeTheme] || null : null
    readonly property bool canEditActive: !!activeEntry && editBlockOf(activeEntry) === ""
    readonly property bool canDuplicateActive: !!activeEntry && editBlockAll === ""
    readonly property bool desktopShown: hasService && service.desktopAvailable === true
    readonly property var desktopNow: hasService && service.desktopCurrent ? service.desktopCurrent : null
    readonly property string desktopHome: hasService ? String(service.desktopHome || "") : ""
    readonly property bool desktopNone: !!desktopNow && desktopNow.has_animated === false
    readonly property string desktopText: Format.desktopSummary(desktopNow)
    readonly property bool omarchyUsable: hasService && service.omarchyAvailable === true

    readonly property string waitReason: busy
        ? (Format.kindOf(busy.op, busy.target) === "theme" ? "Waits for the theme to finish applying."
           : busy.op === "detect" ? "Waits for hardware detection." : "Waits for the running change.")
        : daemonOffline ? "Waits for the Lian Li daemon." : "Waits for the running change."

    implicitWidth: Commons.Style.space(Icons.PANEL_WIDTH)
    implicitHeight: Math.min(
        page === "editor" && editorLoader.item ? editorLoader.item.implicitHeight
        : page === "new" && wizardLoader.item ? wizardLoader.item.implicitHeight
        : page === "screen" && screenLoader.item ? screenLoader.item.implicitHeight
        : page === "wallpaper" && wallpaperLoader.item ? wallpaperLoader.item.implicitHeight
        : page === "omarchy" && omarchyLoader.item ? omarchyLoader.item.implicitHeight
        : mainPage.implicitHeight, maxHeight)

    function rank(name) { return name === activeTheme ? 0 : name === dayTheme ? 1 : name === nightTheme ? 2 : 3 }
    function title(name) { return Format.themeName(name) }
    function opBusy(kind) { const op = ops[kind]; return !!op && (op.phase === "launching" || op.phase === "queued" || op.phase === "applying") }
    function canChange(kind) { return hasService && service.canChange(kind) }
    function opWants(kind) { const op = ops[kind]; return !!op && op.desired === true }
    function opQueued(kind) { const op = ops[kind]; return !!op && (op.phase === "launching" || op.phase === "queued") && busy !== null }
    function editBlockOf(t) {
        if (!editorAvailable || !t) return "engine"
        const b = String(service.canEdit(t.name) || "")
        return b === "auto" ? "" : b
    }
    function themeNames() {
        const n = themes.map(t => t.name)
        for (const d of (hasService && service.drafts ? service.drafts : [])) if (d && d.name) n.push(d.name)
        return n
    }
    function inUse(name) {
        const t = hasService && service.themeByName ? service.themeByName[name] : null
        if (name === activeTheme) return "your active theme"
        if (name === dayTheme) return "your day theme"
        if (name === nightTheme) return "the night theme"
        if (t && Array.isArray(t.omarchy_slugs) && t.omarchy_slugs.length) return "matched to Omarchy's " + t.omarchy_slugs.join(", ")
        return ""
    }

    // ---- navigation & lifecycle -------------------------------------------
    function back() {
        if (anyPopup()) { closePopups(); return }
        closeRequested()
    }
    function reset() {
        closePopups()
        confirm = null; keyNav = false; cursor = 0
        mainPage.scrollToTop()
        mainPage.resetFilters()
        savedOffer = null; renameTo = ""
    }
    function anyPopup() { return moreMenu.opened || cardMenu.opened || ask.opened }
    function closePopups() { moreMenu.close(); cardMenu.close(); ask.close() }
    function popupBottom() {
        let b = Math.max(moreMenu.bottomY(), cardMenu.bottomY(), ask.bottomY())
        const inner = page === "editor" ? editorLoader.item : page === "new" ? wizardLoader.item
            : page === "screen" ? screenLoader.item : page === "wallpaper" ? wallpaperLoader.item
            : page === "omarchy" ? omarchyLoader.item : null
        if (inner && typeof inner.popupBottom === "function") b = Math.max(b, inner.popupBottom())
        return b
    }
    function showEditor() {
        page = "editor"
        closePopups()
        Qt.callLater(() => { if (editorLoader.item) editorLoader.item.forceActiveFocus() })
    }
    function openEditor(name) {
        if (!editorAvailable || !name) return
        savedOffer = null
        const t = hasService && service.themeByName ? service.themeByName[name] : null
        const waiting = (t && t.draft && typeof t.draft === "object") || unsavedDrafts.some(d => d.name === name)
        editorUi = waiting ? { resumed: true } : null
        service.editTheme(name)
        showEditor()
    }
    function startNewTheme(copyFrom) {
        if (!editorAvailable || editBlockAll !== "") return
        closePopups()
        savedOffer = null
        wizardUi = copyFrom ? { step: 2, start: "copy", copyFrom: copyFrom } : null
        page = "new"
        Qt.callLater(() => { if (wizardLoader.item) wizardLoader.item.forceActiveFocus() })
    }
    function create(slug, fromName, palette) {
        if (fromName) service.duplicateTheme(fromName, slug)
        else service.newTheme(slug, "", palette)
        editorUi = { previewOnOpen: true }
        showEditor()
    }
    // The theme's variations, tried on a copy: the theme itself stays as it is.
    function openVariations(name) {
        if (!editorAvailable || !name || editBlockAll !== "") return
        const names = themeNames(), n = title(name), issue = Format.nameIssue(n, names)
        savedOffer = null
        service.duplicateTheme(name, Format.slugify(issue && issue.fix ? issue.fix : n))
        editorUi = { previewOnOpen: true, variationsOpen: true }
        showEditor()
    }
    function leavePage() {
        if (page === "wallpaper" && hasService) service.closeDesktop()
        if (page === "omarchy" && hasService) service.closeOmarchy()
        page = "main"
        editorUi = null; wizardUi = null; screenUi = null; wallpaperUi = null; omarchyUi = null
        keys.forceActiveFocus()
    }
    function openScreenPage(role, step) {
        if (!role || !hasService) return
        screenUi = { role: String(role) }
        service.openScreen(String(role))
        page = "screen"
        Qt.callLater(() => {
            if (!screenLoader.item) return
            screenLoader.item.forceActiveFocus()
            if (step === "pick") screenLoader.item.openPick("set")
        })
    }
    function openWallpaper(name) {
        if (!name || !hasService) return
        closePopups()
        wallpaperUi = { theme: String(name) }
        service.loadDesktop(String(name))
        page = "wallpaper"
        Qt.callLater(() => { if (wallpaperLoader.item) wallpaperLoader.item.forceActiveFocus() })
    }
    function openOmarchy() {
        if (!omarchyUsable) return
        closePopups()
        omarchyUi = {}
        service.openOmarchy()
        page = "omarchy"
        Qt.callLater(() => { if (omarchyLoader.item) omarchyLoader.item.forceActiveFocus() })
    }
    function closeScreenPage() {
        if (hasService) service.closeScreen()
        screenUi = null
        page = "editor"
        Qt.callLater(() => { if (editorLoader.item) editorLoader.item.forceActiveFocus() })
    }

    // ---- theme actions, menus & confirmations -----------------------------
    function activate(t) {
        if (!hasService || !t) return
        if (t.name === activeTheme && service.themeState(t.name) === "active")
            askAbout(t, { kind: "reapply", name: t.name })
        else if (isNight && t.name !== nightTheme)
            askAbout(t, { kind: "night", name: t.name })
        else { closePopups(); savedOffer = null; service.pick(t.name) }
    }
    function noticeAction(k) {
        if (k === "detect") service.detect()
        else if (k === "edit") openEditor(service.preview ? service.preview.theme : "")
        else if (k === "retry") service.retryLast()
        else if (k === "copy") service.copyInstallCommand()
        else if (k === "endpreview") service.endPreview("closed")
        else if (k === "log") service.showLog()
    }
    function lastRunText(r) {
        if (!r || !r.op) return ""
        const kind = Format.kindOf(r.op, r.target)
        const missed = r.missed_devices && r.missed_devices.length > 0
        const failed = r.rc !== 0
        let what = kind === "theme" ? title(r.theme) + (failed ? " failed" : r.skipped ? " skipped" : missed ? " partly applied" : " applied")
            : r.op === "on" || r.op === "off" ? Format.powerWhat(r.target).replace(/^./, c => c.toUpperCase()) + " " + r.op + (failed ? " failed" : "")
            : r.op === "clips-next" ? "Next video" + (failed ? " failed" : "")
            : r.op === "schedule-set" ? "Night theme " + (r.target || "") + (failed ? " failed" : "")
            : r.op === "detect" ? (failed ? "Hardware detection failed" : "Hardware detected")
            : Format.opShort(r.op, r.target, r.theme) + (failed ? " failed" : "")
        const took = r.ended && r.started ? r.ended - r.started : null
        return "Last change: " + what + " at " + Format.hhmm(r.ended)
            + (took !== null && !failed ? " · " + (took < 60 ? took + "\u00a0s" : Format.mmss(took)) : "")
    }
    function openMore() {
        const building = hasService && service.previewsBuilding === true
        moreMenu.note = engineUsable && hasService ? lastRunText(service.lastRun) : ""
        moreMenu.items = [
            { key: "refresh", label: "Refresh", glyph: Icons.REFRESH, enabled: hasService },
            { key: "previews", label: building ? "Building previews…" : "Rebuild previews", glyph: Icons.PREVIEWS,
              enabled: engineUsable && !building, tip: "Make every theme's preview picture again" },
            { key: "log", label: "Show log", glyph: Icons.LOG, enabled: hasService }
        ]
        moreMenu.openAt(mainPage.moreButtonItem)
    }
    function openMenu(t) {
        if (!t) return
        cursor = Math.max(0, flatThemes.indexOf(t))
        const block = editBlockOf(t)
        const auto = /^omarchy-/.test(t.name) || t.auto === true
        cardMenu.subject = t.name
        cardMenu.note = ""
        cardMenu.items = [
            { key: "edit", label: "Edit", glyph: Icons.EDIT, enabled: block === "", tip: block === "" ? "" : Format.editBlockText(block) },
            desktopShown ? { key: "wallpaper", label: "Wallpaper…", glyph: Icons.WALLPAPER } : null,
            omarchyUsable && omarchy.maps_to !== t.name
                ? { key: "omarchy", label: "Use with " + title(omarchy.current), glyph: Icons.LINK, enabled: !service.omarchyBusy,
                    tip: "The case wears " + title(t.name) + " while\nOmarchy is on " + title(omarchy.current) } : null,
            { key: "duplicate", label: "Duplicate", glyph: Icons.DUPLICATE, enabled: editBlockAll === "", tip: editBlockAll === "" ? "" : Format.editBlockText(editBlockAll) },
            { key: "variations", label: "Variations…", glyph: Icons.PALETTE, enabled: editBlockAll === "",
              tip: editBlockAll === "" ? "Try the theme in a few related colours, on a copy" : Format.editBlockText(editBlockAll) },
            { key: "rename", label: "Rename…", glyph: Icons.RENAME, enabled: editorAvailable && !auto, tip: auto ? "Themes made from Omarchy keep their name; duplicate it instead." : "" },
            { key: "delete", label: "Delete…", glyph: Icons.DELETE, danger: true, enabled: editorAvailable }
        ].filter(it => it !== null)
        const card = mainPage.cardFor(t.name)
        mainPage.showItem(card)
        Qt.callLater(() => cardMenu.openAt(card))
    }
    function menuChosen(name, key) {
        const t = hasService && service.themeByName ? service.themeByName[name] : null
        if (key === "edit") openEditor(name)
        else if (key === "wallpaper") openWallpaper(name)
        else if (key === "omarchy") service.mapOmarchy(name)
        else if (key === "duplicate") startNewTheme(name)
        else if (key === "variations") openVariations(name)
        else if (key === "rename") askAbout(t, { kind: "rename", name: name })
        else if (key === "delete") askAbout(t, { kind: "delete", name: name })
    }
    function askAbout(t, c) {
        const card = mainPage.cardFor(c.name) || mainPage.themesHeaderItem
        mainPage.showItem(card)
        const n = title(c.name)
        ask.subject = c
        ask.askName = c.kind === "rename"
        ask.nameText = c.kind === "rename" ? (renameTo ? Format.themeName(renameTo) : n) : ""
        ask.current = c.kind === "rename" ? c.name : ""
        ask.names = themeNames()
        ask.cancelText = "Cancel"
        ask.title = ""
        if (c.kind === "reapply") {
            ask.title = "Apply again?"
            ask.question = "Apply " + n + " to the case again?"
            ask.confirmText = "Apply again"
            ask.confirmKind = "primary"
        } else if (c.kind === "night") {
            ask.title = "Override night theme?"
            ask.question = title(nightTheme) + " is on until " + Format.clock(schedule ? schedule.next_boundary : "") + ". Apply " + n + " now?"
            ask.confirmText = "Apply now"
            ask.confirmKind = "primary"
        } else if (c.kind === "rename") {
            ask.title = "Rename " + n
            ask.question = "Choose a new name for this theme."
            ask.confirmText = "Rename"
            ask.confirmKind = "primary"
        } else if (c.kind === "delete") {
            const use = inUse(c.name)
            ask.title = use ? "Can't delete " + n : "Delete " + n + "?"
            ask.question = use ? n + " is " + use + ". Pick or match another theme first." : "It moves to the theme trash."
            ask.confirmText = use ? "" : "Delete"
            ask.confirmKind = "danger"
            ask.cancelText = use ? "OK" : "Cancel"
        }
        Qt.callLater(() => ask.openDialog())
    }
    function answered(c, slug) {
        if (!c) return
        if (c.kind === "reapply" || c.kind === "night") { savedOffer = null; service.pick(c.name) }
        else if (c.kind === "rename" && slug && slug !== c.name) service.renameTheme(c.name, slug)
        else if (c.kind === "delete") service.deleteTheme(c.name)
    }

    // ---- keyboard navigation (main page) ----------------------------------
    function moveCursor(dx, dy) {
        const list = mainPage.visibleThemes
        if (list.length === 0) return
        if (!keyNav) { keyNav = true; mainPage.showItem(mainPage.cardAt(cursor)); return }
        const step = dy !== 0 ? dy * mainPage.gridColumns : dx
        cursor = Math.max(0, Math.min(list.length - 1, cursor + step))
        mainPage.showItem(mainPage.cardAt(cursor))
    }
    function activateCursor() {
        const list = mainPage.visibleThemes
        if (keyNav && list[cursor]) activate(list[cursor])
    }
    function textKey(t) {
        if (page !== "main" || mainPage.searchFocused()) return
        if (t === "/") { mainPage.focusSearch(); return }
        if (t === "o") { openOmarchy(); return }
        if (!editorAvailable) return
        const list = mainPage.visibleThemes
        if (t === "e") {
            const card = keyNav ? list[cursor] : activeEntry
            if (card && editBlockOf(card) === "") openEditor(card.name)
        } else if (t === "d") {
            const card = keyNav ? list[cursor] : activeEntry
            if (card && editBlockAll === "") startNewTheme(card.name)
        } else if (t === "n") startNewTheme("")
    }
    function replayKeys(list) {
        for (const k of (list || [])) {
            const key = Number(k.key || 0), t = String(k.text || "")
            if (key === Qt.Key_Down || t === "j") moveCursor(0, 1)
            else if (key === Qt.Key_Up || t === "k") moveCursor(0, -1)
            else if (key === Qt.Key_Right || t === "l") moveCursor(1, 0)
            else if (key === Qt.Key_Left || t === "h") moveCursor(-1, 0)
            else if (key === Qt.Key_Return || key === Qt.Key_Enter || key === Qt.Key_Space) activateCursor()
            else if (key === Qt.Key_Escape) back()
            else if (key === Qt.Key_Menu) { if (keyNav && mainPage.visibleThemes[cursor]) openMenu(mainPage.visibleThemes[cursor]) }
            else if (t) textKey(t)
        }
    }

    Keys.onEscapePressed: back()
    Keys.onPressed: function(event) {
        if (page !== "main") return
        if (event.key === Qt.Key_Menu || (event.key === Qt.Key_F10 && (event.modifiers & Qt.ShiftModifier))) {
            if (keyNav && mainPage.visibleThemes[cursor]) openMenu(mainPage.visibleThemes[cursor])
            event.accepted = true
        }
    }

    onShownChanged: {
        if (!shown) reset()
        else {
            desktopColorsFile.reload()
            if (page === "editor") Qt.callLater(() => { if (editorLoader.item) editorLoader.item.forceActiveFocus() })
            else if (page === "new") Qt.callLater(() => { if (wizardLoader.item) wizardLoader.item.forceActiveFocus() })
            else if (page === "screen") Qt.callLater(() => { if (screenLoader.item) screenLoader.item.forceActiveFocus() })
            else if (page === "wallpaper") Qt.callLater(() => { if (wallpaperLoader.item) wallpaperLoader.item.forceActiveFocus() })
            else if (page === "omarchy") {
                service.openOmarchy()
                Qt.callLater(() => { if (omarchyLoader.item) omarchyLoader.item.forceActiveFocus() })
            }
        }
    }

    Connections {
        target: root.hasService ? root.service : null
        ignoreUnknownSignals: true
        function onEditorStateChanged() {
            const st = String(root.service.editorState || "closed")
            if (st === "closed" && root.lastEditorState === "saving" && root.pendingSave) {
                const s = root.pendingSave
                if (!s.apply && s.name !== root.activeTheme) root.savedOffer = { name: s.name }
            }
            // "idle" with a Save still waiting is only the edits before it landing.
            if (st === "closed" || (st === "idle" && root.service.saveWaiting !== true)) root.pendingSave = null
            root.lastEditorState = st
            if (st === "closed" && (root.page === "editor" || root.page === "screen")) root.leavePage()
        }
    }
    Connections {
        target: root.Window.window
        function onActiveFocusItemChanged() {
            if (root.Window.window && root.page === "main") mainPage.showItem(root.Window.window.activeFocusItem)
        }
    }
    Timer {
        interval: 1000
        repeat: true
        running: root.shown && root.fixedNow === 0
        onTriggered: root.tickNow = Date.now() / 1000
    }

    // Live watch on desktop colors.toml so "Match my desktop" reflects theme switches immediately.
    FileView {
        id: desktopColorsFile
        path: Commons.Color.currentThemePath + "/colors.toml"
        printErrors: false
        watchChanges: true
        onLoaded: root.desktopColorsLive = text()
        onFileChanged: reload()
    }

    // ---- pages ------------------------------------------------------------
    Ui.PanelKeyCatcher {
        id: keys
        anchors.fill: parent
        onCloseRequested: root.back()
        onMoveRequested: function(dx, dy) { root.moveCursor(dx, dy) }
        onActivateRequested: root.activateCursor()
        onTabRequested: function(direction) { root.tabRequested(direction) }
        onTextKey: function(t) { root.textKey(t) }
        blocked: root.page !== "main" || root.anyPopup() || mainPage.searchFocused()

        Pages.MainPage {
            id: mainPage
            anchors.fill: parent
            router: root
            visible: root.page === "main"
            opacity: visible ? 1 : 0
            Behavior on opacity { NumberAnimation { duration: Commons.Style.duration(120) } }
        }

        Loader {
            id: editorLoader
            anchors.fill: parent
            active: root.page === "editor" || root.page === "screen"
            visible: root.page === "editor"
            opacity: visible ? 1 : 0
            Behavior on opacity { NumberAnimation { duration: Commons.Style.duration(120) } }
            sourceComponent: Pages.ThemeEditor {
                anchors.fill: parent
                service: root.service
                initial: root.editorUi
                shown: root.shown && root.page === "editor" && root.fixedNow === 0
                onBackRequested: root.leavePage()
                onSaveRequested: function(name, apply) { root.pendingSave = { name: name, apply: apply } }
                onCopyRequested: function(name, keep) { root.service.closeEditor(keep); root.leavePage(); root.startNewTheme(name) }
                onScreenRequested: function(role, step) { root.openScreenPage(role, step) }
            }
        }

        Loader {
            id: screenLoader
            anchors.fill: parent
            active: root.page === "screen" && !!root.screenUi
            visible: active
            opacity: visible ? 1 : 0
            Behavior on opacity { NumberAnimation { duration: Commons.Style.duration(120) } }
            sourceComponent: Pages.ScreenPage {
                anchors.fill: parent
                service: root.service
                role: root.screenUi ? String(root.screenUi.role || "") : ""
                initial: root.screenUi
                onBackRequested: root.closeScreenPage()
            }
        }

        Loader {
            id: wallpaperLoader
            anchors.fill: parent
            active: root.page === "wallpaper" && !!root.wallpaperUi
            visible: active
            opacity: visible ? 1 : 0
            Behavior on opacity { NumberAnimation { duration: Commons.Style.duration(120) } }
            sourceComponent: Pages.WallpaperPage {
                anchors.fill: parent
                service: root.service
                theme: root.wallpaperUi ? String(root.wallpaperUi.theme || "") : ""
                initial: root.wallpaperUi
                onBackRequested: root.leavePage()
            }
        }

        Loader {
            id: omarchyLoader
            anchors.fill: parent
            active: root.page === "omarchy" && !!root.omarchyUi
            visible: active
            opacity: visible ? 1 : 0
            Behavior on opacity { NumberAnimation { duration: Commons.Style.duration(120) } }
            sourceComponent: Pages.OmarchyPage {
                anchors.fill: parent
                service: root.service
                initial: root.omarchyUi
                shown: root.shown && root.page === "omarchy" && root.fixedNow === 0
                onBackRequested: root.leavePage()
                onCloseRequested: { root.leavePage(); root.closeRequested() }
            }
        }

        Loader {
            id: wizardLoader
            anchors.fill: parent
            active: root.page === "new"
            visible: active
            opacity: visible ? 1 : 0
            Behavior on opacity { NumberAnimation { duration: Commons.Style.duration(120) } }
            sourceComponent: Pages.NewTheme {
                anchors.fill: parent
                service: root.service
                initial: root.wizardUi
                themes: root.flatThemes
                activeTheme: root.activeTheme
                names: root.themeNames()
                desktopName: root.desktopName
                desktopColors: root.desktopColors
                onBackRequested: root.leavePage()
                onCreateRequested: function(slug, fromName, palette) { root.create(slug, fromName, palette) }
            }
        }
    }

    // ---- router-rooted menus & confirmation dialogs -----------------------
    C.MenuPopup {
        id: moreMenu
        onChosen: function(key) {
            if (key === "refresh") root.service.refresh()
            else if (key === "previews") root.service.buildPreviews(true)
            else if (key === "log") root.service.showLog()
        }
        onClosed: if (root.page === "main") keys.forceActiveFocus()
    }
    C.MenuPopup {
        id: cardMenu
        property string subject: ""
        onChosen: function(key) { root.menuChosen(subject, key) }
        onClosed: if (root.page === "main" && !ask.opened) keys.forceActiveFocus()
    }
    C.ConfirmOverlay {
        id: ask
        property var subject: null
        onConfirmed: function(slug) { root.answered(subject, slug) }
        onClosed: if (root.page === "main") keys.forceActiveFocus()
    }
}
