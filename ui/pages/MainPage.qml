pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import QtQuick.Controls as Controls
import qs.Commons as Commons
import qs.Ui as Ui
import "../../js/Format.js" as Format
import "../../js/Icons.js" as Icons
import "../../js/Light.js" as Light
import "../../js/Look.js" as Look
import "../components" as C

// Lumenaire Command Center dashboard:
// - Wide (>= 560 px, default 660 px desktop popout): two-column studio with a
//   left hardware rail (HeroCaseCard, tactile Lights/Screens tiles, visual
//   ThermalCard gauges, Quick Controls) and a right scrollable Theme Gallery
//   with pinned search, category filter pills, and rich overlay ThemeCards.
// - Narrow (< 560 px, 468/360 px): smoothly collapses into one unified scroll.
Item {
    id: root
    required property var router         // LightsContent

    readonly property var service: router.service
    readonly property bool hasService: router.hasService
    readonly property bool ready: router.ready
    readonly property string engineError: router.engineError
    readonly property bool engineUsable: router.engineUsable
    readonly property var status: router.status
    readonly property var themes: router.themes
    readonly property string activeTheme: router.activeTheme
    readonly property var schedule: router.schedule
    readonly property var omarchy: router.omarchy
    readonly property var busy: router.busy
    readonly property bool lightsOn: router.lightsOn
    readonly property bool screensOn: router.screensOn
    readonly property bool daemonOffline: router.daemonOffline
    readonly property var settings: router.settings
    readonly property var ops: router.ops
    readonly property bool hasLianli: router.hasLianli
    readonly property bool hasPump: router.hasPump
    readonly property bool hasCpu: router.hasCpu
    readonly property bool hasGpu: router.hasGpu
    readonly property var screensWant: router.screensWant
    readonly property bool hasScreens: router.hasScreens
    readonly property var powerDetail: router.powerDetail
    // The moving light on the case (v1.6): the tile says which, and a line under
    // it names the parts that couldn't play it. Neither while the lights are off.
    readonly property var moving: Light.caseNow(lightsOn && hasService && service.status ? service.status.lights_scene : null, Format.roleName)
    readonly property string lightsWord: moving.word ? "On · " + moving.word : "On"

    component StillLine: RowLayout {
        Layout.fillWidth: true
        Layout.leftMargin: Commons.Style.space(4)
        Layout.rightMargin: Commons.Style.space(4)
        visible: root.engineUsable && root.powerDetail !== null && root.moving.line !== ""
        spacing: Commons.Style.space(8)
        C.Label {
            text: Icons.ALERT
            tone: "muted"
            font.pixelSize: Commons.Style.font.bodySmall
            wrapMode: Text.NoWrap
            Layout.alignment: Qt.AlignTop
            Accessible.ignored: true
        }
        C.Label {
            Layout.fillWidth: true
            text: root.moving.line
            tone: "muted"
            font.pixelSize: Commons.Style.font.bodySmall
        }
        HoverHandler { id: lineHover }
        Ui.PanelToolTip { visible: lineHover.hovered && root.moving.tip !== ""; text: root.moving.tip }
    }

    readonly property int overdraw: Commons.Style.space(6)
    readonly property bool wide: width >= Commons.Style.space(Icons.WIDE_WIDTH)
    readonly property bool narrow: width < Commons.Style.space(Icons.NARROW_WIDTH)
    readonly property int railWidth: Commons.Style.space(236)
    readonly property int gridColumns: 2
    readonly property int gridGap: Commons.Style.space(10)

    // Gallery search & category filter state
    property string filterCategory: "all"    // all | saved | omarchy
    property string searchQuery: ""
    readonly property string trimmedQuery: searchQuery.trim().toLowerCase()
    readonly property bool hasBothGroups: router.handThemes.length > 0 && router.autoThemes.length > 0

    function matchesQuery(t) {
        if (trimmedQuery === "") return true
        const slug = String(t.name || "").toLowerCase()
        const pretty = Format.themeName(t.name).toLowerCase()
        return slug.indexOf(trimmedQuery) >= 0 || pretty.indexOf(trimmedQuery) >= 0
    }
    readonly property var filteredHand: filterCategory === "omarchy" ? [] : router.handThemes.filter(matchesQuery)
    readonly property var filteredAuto: filterCategory === "saved" ? [] : router.autoThemes.filter(matchesQuery)
    readonly property var visibleThemes: filteredHand.concat(filteredAuto)

    readonly property alias moreButtonItem: moreButton
    readonly property alias themesHeaderItem: galleryAnchor

    readonly property int noticesH: noticesBlock.visible ? noticesBlock.implicitHeight + Commons.Style.space(8) : 0
    readonly property int wideBodyH: Math.max(
        leftBody.implicitHeight + Commons.Style.space(10),
        wideGalleryToolbar.implicitHeight + Commons.Style.space(10) + rightBody.implicitHeight + Commons.Style.space(10))
    implicitHeight: header.implicitHeight + noticesH + (wide ? wideBodyH : narrowBody.implicitHeight + Commons.Style.space(10)) + Commons.Style.space(8)

    function scrollToTop() {
        leftScroller.contentY = 0
        rightScroller.contentY = 0
        narrowScroller.contentY = 0
    }
    function resetFilters() {
        searchQuery = ""
        filterCategory = "all"
    }
    function searchFocused() {
        return wideSearchInput.activeFocus || narrowSearchInput.activeFocus
    }
    function focusSearch() {
        if (wide) wideSearchInput.forceActiveFocus()
        else narrowSearchInput.forceActiveFocus()
    }
    function cardAt(i) {
        if (wide) return i < filteredHand.length ? wideHandRepeater.itemAt(i) : wideAutoRepeater.itemAt(i - filteredHand.length)
        return i < filteredHand.length ? narrowHandRepeater.itemAt(i) : narrowAutoRepeater.itemAt(i - filteredHand.length)
    }
    function cardFor(name) {
        const i = visibleThemes.findIndex(t => t.name === name)
        return i < 0 ? null : cardAt(i)
    }
    function showItem(item) {
        if (!item || !item.mapToItem) return
        const sc = wide ? rightScroller : narrowScroller
        const y = item.mapToItem(sc.contentItem, 0, 0).y
        if (y < sc.contentY) sc.contentY = Math.max(0, y - Commons.Style.space(6))
        else if (y + item.height > sc.contentY + sc.height)
            sc.contentY = Math.min(y + item.height - sc.height + Commons.Style.space(6), Math.max(0, sc.contentHeight - sc.height))
    }

    // ---- derived text & state ---------------------------------------------
    readonly property var rotationList: hasService && service.rotation ? service.rotation : []
    readonly property bool clipsPaused: hasService && service.clipsPaused === true
    readonly property var nextClip: {
        let best = null
        for (const r of rotationList) if (!best || Number(r.next_in || 0) < Number(best.next_in || 0)) best = r
        return best
    }
    readonly property string clipsTitle: rotationList.length === 1 ? Format.screenName(rotationList[0].where) + " video" : "Screen videos"
    readonly property string clipsText: {
        const r = nextClip
        if (!r) return ""
        const pos = ((r.index || 0) + 1) + " of " + (r.count || 0)
        if (!screensOn) return "Screens off"
        if (r.paused || clipsPaused) return pos + " · paused"
        return pos
    }
    readonly property string clipsCountdown: {
        const r = nextClip
        if (!r || !screensOn || r.paused || clipsPaused) return ""
        const left = Math.max(0, (r.next_in || 0) - Math.max(0, router.now - (status.ts || router.now)))
        return "next " + Format.mmss(left)
    }
    readonly property string clipsTip: rotationList.map(r => {
        const clip = (hasService && service.nowPlaying && service.nowPlaying[r.serial]) || r.clip || "—"
        return Format.screenName(r.where) + ": " + clip + " (" + ((r.index || 0) + 1) + " of " + (r.count || 0) + ")"
    }).join("\n")

    readonly property string nightText: {
        if (!schedule) return ""
        const range = Format.clock(schedule.night_start) + "–" + Format.clock(schedule.night_end)
        let s = router.title(schedule.night_theme) + " · " + range
        if (schedule.enabled && schedule.override)
            s += schedule.period === "night" ? " · skipped" : " · until " + Format.clock(schedule.next_boundary)
        return s
    }
    readonly property string nightTip: {
        const t = []
        if (ops.schedule && ops.schedule.desired === true && schedule && !schedule.enabled)
            t.push("Takes effect at " + (schedule.period === "night" ? schedule.night_end : schedule.night_start) + ".")
        if (!router.canChange("schedule")) t.push(router.waitReason)
        return t.join("\n")
    }
    readonly property string heroSubtitle: {
        if (daemonOffline) return "Lian Li daemon offline"
        if (busy && busy.theme) return "Switching to " + router.title(busy.theme) + "…"
        if (!lightsOn) return screensOn ? "LEDs off · Screens on" : "Case dark"
        if (omarchy && omarchy.paired && omarchy.current && omarchy.maps_to === activeTheme) return "Paired with " + Format.themeName(omarchy.current)
        if (router.isNight) return "Night schedule active"
        return router.dayTheme === activeTheme ? "Day theme" : ""
    }

    readonly property var noticeActions: {
        const a = hasService && service.noticeActions ? service.noticeActions : []
        const out = []
        const add = (k, label, kind, tip, enabled) => { if (a.indexOf(k) >= 0) out.push({ key: k, label: label, kind: kind || "secondary", tip: tip || "", enabled: enabled !== false }) }
        add("detect", "Detect hardware", "primary", "Find the fans, screens, RGB and sensors in this PC. The lights keep their look.", router.canChange("detect"))
        add("edit", "Edit", "primary", "Back to the theme editor")
        add("retry", "Retry")
        add("copy", "Copy command")
        add("endpreview", "End preview", "secondary", "The case goes back to the saved look; your edits stay in a draft")
        add("log", "Show log")
        return out
    }
    readonly property bool noticeShown: hasService ? !!service.notice && !(router.savedOffer && service.noticeKey === "saved") : true
    readonly property bool noticeBusy: hasService && service.noticeLevel !== "urgent"
        && (service.busy !== null || service.noticeKey === "busy" || service.noticeKey === "queued" || service.noticeKey === "media-run")
    readonly property string devicesText: {
        const m = hasService && service.missingDevices ? service.missingDevices : []
        if (!m.length) return ""
        const names = m.map(d => d.label)
        return Format.listWords(names) + (names.length === 1 ? " is" : " are") + " out of range and keep their last look."
    }
    readonly property string usbText: {
        const u = hasService && service.screensOnUsb ? service.screensOnUsb : null
        if (!u || !(u.want > 0) || u.have >= u.want || daemonOffline || !hasLianli) return ""
        return u.have + " of " + u.want + " screens answer. Restarting the Lian Li daemon wakes the rest."
    }

    readonly property bool showClips: engineUsable && rotationList.length > 0 && hasScreens
    readonly property bool showNight: engineUsable && schedule !== null
    readonly property bool showWallpaper: engineUsable && router.desktopShown
    readonly property bool showOmarchy: engineUsable && Format.omarchySource(omarchy) !== ""
    readonly property bool showQuickControls: showClips || showNight || showOmarchy || showWallpaper

    readonly property var filterOptions: {
        const opts = [{ value: "all", label: "All (" + router.flatThemes.length + ")" }]
        if (router.handThemes.length > 0 && router.autoThemes.length > 0) {
            opts.push({ value: "saved", label: "Saved (" + router.handThemes.length + ")" })
            opts.push({ value: "omarchy", label: "Omarchy (" + router.autoThemes.length + ")" })
        }
        return opts
    }

    // ---- 1. Sticky Command Center Header ----------------------------------
    C.PageHeader {
        id: header
        anchors.top: parent.top
        anchors.left: parent.left
        anchors.right: parent.right
        showBack: false
        title: "Lumenaire"
        badgeText: root.daemonOffline ? "Offline"
            : root.busy ? "Applying…"
            : root.lightsOn ? (root.wide ? "Case live" : root.router.title(root.activeTheme))
            : "Lights off"
        badgeTone: root.daemonOffline ? "urgent" : (root.lightsOn || root.busy) ? "accent" : "muted"
        scrolled: root.wide ? (leftScroller.contentY > 2 || rightScroller.contentY > 2) : (narrowScroller.contentY > 2)

        C.IconButton {
            id: moreButton
            glyph: Icons.MORE
            tooltipText: "More"
            onClicked: root.router.openMore()
        }
        C.IconButton {
            glyph: Icons.CLOSE
            tooltipText: "Close"
            onClicked: root.router.closeRequested()
        }
    }

    // ---- 2. Full-Width Notices Strip (only shown when active) -------------
    ColumnLayout {
        id: noticesBlock
        anchors.top: header.bottom
        anchors.topMargin: Commons.Style.space(8)
        anchors.left: parent.left
        anchors.right: parent.right
        visible: root.noticeShown || !!root.router.savedOffer || root.devicesText !== "" || root.usbText !== ""
        spacing: Commons.Style.space(6)

        C.Notice {
            Layout.fillWidth: true
            visible: root.noticeShown
            text: root.hasService ? String(root.service.notice || "") : "Starting Lumenaire…"
            level: root.hasService && root.service.noticeLevel === "urgent" ? "urgent" : "info"
            busy: root.noticeBusy
            actions: root.noticeActions
            dismissable: root.hasService && (root.service.noticeActions || []).indexOf("dismiss") >= 0
            onAction: function(k) { root.router.noticeAction(k) }
            onDismissed: root.service.dismissNotice()
        }
        C.Notice {
            Layout.fillWidth: true
            visible: !!root.router.savedOffer
            glyph: Icons.CHECK
            text: root.router.savedOffer ? "Saved " + root.router.title(root.router.savedOffer.name) + ". Use it now?" : ""
            actions: [{ key: "use", label: "Use", kind: "primary" }]
            dismissable: true
            onAction: function(k) {
                const name = root.router.savedOffer ? String(root.router.savedOffer.name || "") : ""
                const t = root.hasService && root.service.themeByName && name ? root.service.themeByName[name] : null
                root.router.savedOffer = null
                if (t) root.router.activate(t)
                else if (name && root.hasService) root.service.pick(name)
            }
            onDismissed: root.router.savedOffer = null
        }
        C.Notice {
            Layout.fillWidth: true
            visible: text !== ""
            glyph: Icons.WIFI_OFF
            text: root.devicesText
        }
        C.Notice {
            Layout.fillWidth: true
            visible: text !== ""
            glyph: Icons.MONITOR
            text: root.usbText
        }
    }

    // Anchor target for fallback confirm/menu positioning
    Item { id: galleryAnchor; anchors.top: noticesBlock.visible ? noticesBlock.bottom : header.bottom; anchors.left: parent.left; width: 1; height: 1 }

    // =======================================================================
    // WIDE TWO-COLUMN COMMAND CENTER (>= 560 px)
    // =======================================================================
    Item {
        id: wideArea
        visible: root.wide
        anchors.top: noticesBlock.visible ? noticesBlock.bottom : header.bottom
        anchors.topMargin: Commons.Style.space(10)
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.bottom: parent.bottom

        // ---- Left Hardware Rail (~236 px) ---------------------------------
        Flickable {
            id: leftScroller
            anchors.top: parent.top
            anchors.bottom: parent.bottom
            anchors.left: parent.left
            width: root.railWidth
            contentHeight: leftBody.implicitHeight + Commons.Style.space(8)
            clip: true
            boundsBehavior: Flickable.StopAtBounds
            Controls.ScrollBar.vertical: Controls.ScrollBar {
                policy: leftScroller.contentHeight > leftScroller.height ? Controls.ScrollBar.AsNeeded : Controls.ScrollBar.AlwaysOff
            }

            ColumnLayout {
                id: leftBody
                width: leftScroller.width
                spacing: Commons.Style.space(10)

                // Active Case Hero Banner
                C.HeroCaseCard {
                    Layout.fillWidth: true
                    visible: root.engineUsable || !!root.router.activeEntry
                    theme: root.router.activeEntry
                    themeName: root.activeTheme
                    subtitle: root.heroSubtitle
                    lightsOn: root.lightsOn
                    busy: root.busy !== null
                    busyText: root.hasService && root.service.busyLabel ? root.service.busyLabel : "Applying…"
                    previewLive: root.hasService && root.service.previewLive === true
                    editable: root.router.canEditActive && root.engineUsable
                    duplicable: root.router.canDuplicateActive && root.engineUsable
                    offline: root.daemonOffline
                    onEditRequested: root.router.openEditor(root.activeTheme)
                    onDuplicateRequested: root.router.startNewTheme(root.activeTheme)
                }

                // Master Power Tiles (Lights + Screens)
                RowLayout {
                    Layout.fillWidth: true
                    visible: root.engineUsable && (root.powerDetail !== null || root.hasScreens)
                    spacing: Commons.Style.space(8)

                    C.PowerTile {
                        Layout.fillWidth: true
                        Layout.preferredWidth: 1
                        visible: root.powerDetail !== null
                        compact: true
                        glyph: root.lightsOn ? Icons.BULB_ON : Icons.BULB_OFF
                        title: "Lights"
                        checked: root.lightsOn
                        busy: root.router.opBusy("lights")
                        allowed: root.router.canChange("lights")
                        status: !allowed ? "Waiting…" : busy ? (root.router.opWants("lights") ? "On…" : "Off…") : checked ? root.lightsWord : "Off"
                        detail: !allowed ? root.router.waitReason
                            : busy ? (root.router.opQueued("lights") ? (root.router.opWants("lights") ? "Turns the lights on after the running change." : "Turns the lights off after the running change.")
                                    : root.router.opWants("lights") ? "Turning the lights on…" : "Turning the lights off…")
                            : String(root.powerDetail || "") + (!root.lightsOn && root.hasLianli ? "\nThe heat warning is off while the lights are dark." : "")
                        onToggled: root.service.setLights(!root.lightsOn)
                    }
                    C.PowerTile {
                        Layout.fillWidth: true
                        Layout.preferredWidth: 1
                        visible: root.hasScreens
                        compact: true
                        glyph: Icons.MONITOR
                        title: "Screens"
                        checked: root.screensOn
                        busy: root.router.opBusy("screens")
                        allowed: root.router.canChange("screens")
                        status: !allowed ? "Waiting…" : busy ? (root.router.opWants("screens") ? "On…" : "Off…") : checked ? "On" : "Off"
                        detail: !allowed ? root.router.waitReason
                            : busy ? (root.router.opQueued("screens") ? (root.router.opWants("screens") ? "Turns the screens on after the running change." : "Turns the screens off after the running change.")
                                    : root.router.opWants("screens") ? "Turning the screens on…" : "Turning the screens off…")
                            : "The " + Format.lcds(root.screensWant) + " in the case"
                        onToggled: root.service.setScreens(!root.screensOn)
                    }
                }
                StillLine {}

                // Visual Thermal & Cooling Dashboard
                C.ThermalCard {
                    Layout.fillWidth: true
                    service: root.service
                    settings: root.settings
                    hasPump: root.hasPump
                    hasLianli: root.hasLianli
                    hasCpu: root.hasCpu
                    hasGpu: root.hasGpu
                }

                // Compact Quick Controls Deck (Pump video, Night theme, Omarchy theme, Wallpaper)
                C.SurfaceCard {
                    Layout.fillWidth: true
                    visible: root.showQuickControls
                    implicitHeight: wideQuickCol.implicitHeight + Commons.Style.space(4) * 2

                    ColumnLayout {
                        id: wideQuickCol
                        anchors.left: parent.left
                        anchors.right: parent.right
                        anchors.top: parent.top
                        anchors.margins: Commons.Style.space(4)
                        spacing: 0

                        // Pump video transport
                        Item {
                            Layout.fillWidth: true
                            visible: root.showClips
                            implicitHeight: wClipsRow.implicitHeight + Commons.Style.space(5) * 2

                            RowLayout {
                                id: wClipsRow
                                anchors.left: parent.left
                                anchors.right: parent.right
                                anchors.verticalCenter: parent.verticalCenter
                                anchors.leftMargin: Commons.Style.space(8)
                                anchors.rightMargin: Commons.Style.space(4)
                                spacing: Commons.Style.space(4)

                                C.Label {
                                    text: Icons.VIDEO
                                    tone: root.screensOn && !root.clipsPaused ? "accent" : "muted"
                                    font.pixelSize: Commons.Style.font.body
                                    wrapMode: Text.NoWrap
                                    horizontalAlignment: Text.AlignHCenter
                                    Layout.preferredWidth: Commons.Style.space(Icons.ROW_GLYPH)
                                    Layout.rightMargin: Commons.Style.space(8) - wClipsRow.spacing
                                    Layout.alignment: Qt.AlignVCenter
                                    Accessible.ignored: true
                                }
                                ColumnLayout {
                                    Layout.fillWidth: true
                                    Layout.alignment: Qt.AlignVCenter
                                    spacing: 0
                                    C.Label {
                                        Layout.fillWidth: true
                                        text: root.clipsTitle
                                        font.pixelSize: Commons.Style.font.bodySmall
                                        font.bold: true
                                        wrapMode: Text.NoWrap
                                        elide: Text.ElideRight
                                    }
                                    C.Label {
                                        Layout.fillWidth: true
                                        text: [root.clipsText, root.clipsCountdown].filter(x => x !== "").join(" · ")
                                        tone: "muted"
                                        font.pixelSize: Math.max(9, Commons.Style.font.bodySmall - 1)
                                        wrapMode: Text.NoWrap
                                        elide: Text.ElideRight
                                    }
                                }
                                C.IconButton {
                                    side: (Math.round(Commons.Style.space(24)) | 1)
                                    iconSize: Commons.Style.font.body
                                    glyph: Icons.SKIP_NEXT
                                    tooltipText: "Next video"
                                    enabled: root.screensOn && !root.clipsPaused && root.router.canChange("clips") && !root.router.opBusy("clips")
                                    Layout.alignment: Qt.AlignVCenter
                                    onClicked: root.service.skipClip()
                                }
                                C.IconButton {
                                    side: (Math.round(Commons.Style.space(24)) | 1)
                                    iconSize: Commons.Style.font.body
                                    glyph: root.clipsPaused ? Icons.PLAY : Icons.PAUSE
                                    tooltipText: root.clipsPaused ? "Resume" : "Pause"
                                    enabled: root.screensOn
                                    Layout.alignment: Qt.AlignVCenter
                                    onClicked: root.service.setClipsPaused(!root.clipsPaused)
                                }
                            }
                            MouseArea { id: wClipsHover; anchors.fill: parent; z: -1; hoverEnabled: true; acceptedButtons: Qt.NoButton }
                            Ui.PanelToolTip { visible: wClipsHover.containsMouse && root.clipsTip !== ""; text: root.clipsTip }
                        }

                        Rectangle {
                            Layout.fillWidth: true
                            Layout.leftMargin: Commons.Style.space(8)
                            Layout.rightMargin: Commons.Style.space(8)
                            height: 1
                            visible: root.showClips && (root.showNight || root.showOmarchy || root.showWallpaper)
                            color: Look.hairline(Commons.Color.popups.text, 0.08)
                        }

                        C.SwitchRow {
                            Layout.fillWidth: true
                            visible: root.showNight
                            compact: true
                            glyph: Icons.MOON
                            title: "Night theme"
                            subtitle: root.nightText
                            tooltipText: root.nightTip
                            readonly property var schedOp: root.ops.schedule
                            checked: schedOp && schedOp.phase !== "failed" && schedOp.phase !== "done" && schedOp.phase !== "partial"
                                ? schedOp.desired === true : (!!root.schedule && root.schedule.enabled === true)
                            busy: root.router.opBusy("schedule")
                            switchEnabled: root.router.canChange("schedule")
                            onToggled: root.service.setSchedule(!checked)
                        }

                        Rectangle {
                            Layout.fillWidth: true
                            Layout.leftMargin: Commons.Style.space(8)
                            Layout.rightMargin: Commons.Style.space(8)
                            height: 1
                            visible: root.showNight && (root.showOmarchy || root.showWallpaper)
                            color: Look.hairline(Commons.Color.popups.text, 0.08)
                        }

                        C.SwitchRow {
                            Layout.fillWidth: true
                            visible: root.showOmarchy
                            compact: true
                            glyph: Icons.OMARCHY
                            glyphFamily: Icons.OMARCHY_FAMILY
                            glyphSize: Commons.Style.font.title
                            title: "Omarchy theme"
                            subtitle: Format.omarchyLine(root.omarchy)
                            tooltipText: Format.omarchyTip(root.status)
                            switchVisible: false
                            switchEnabled: false
                            navigable: root.router.omarchyUsable
                            onRowClicked: root.router.openOmarchy()
                        }

                        Rectangle {
                            Layout.fillWidth: true
                            Layout.leftMargin: Commons.Style.space(8)
                            Layout.rightMargin: Commons.Style.space(8)
                            height: 1
                            visible: root.showOmarchy && root.showWallpaper
                            color: Look.hairline(Commons.Color.popups.text, 0.08)
                        }

                        C.SwitchRow {
                            Layout.fillWidth: true
                            visible: root.showWallpaper
                            compact: true
                            glyph: Icons.WALLPAPER
                            title: "Wallpaper"
                            subtitle: root.router.desktopText
                            tooltipText: "Wallpaper settings for " + root.router.title(root.router.desktopHome)
                            navigable: true
                            checked: !!root.router.desktopNow && (root.router.desktopNow.settings || {}).animated !== false
                            switchEnabled: !root.router.desktopNone
                            onRowClicked: root.router.openWallpaper(root.router.desktopHome)
                            onToggled: root.service.setDesktop("animated", !checked, root.router.desktopHome)
                        }
                    }
                }
            }
        }

        // Subtle vertical column divider
        Rectangle {
            id: railDivider
            anchors.top: parent.top
            anchors.bottom: parent.bottom
            anchors.left: leftScroller.right
            anchors.leftMargin: Commons.Style.space(10)
            width: 1
            color: Look.hairline(Commons.Color.popups.text, 0.10)
        }

        // ---- Right Theme Gallery Column -----------------------------------
        Item {
            id: rightColumn
            anchors.top: parent.top
            anchors.bottom: parent.bottom
            anchors.left: railDivider.right
            anchors.leftMargin: Commons.Style.space(10)
            anchors.right: parent.right

            // Pinned Search + Filter + New Toolbar
            ColumnLayout {
                id: wideGalleryToolbar
                anchors.top: parent.top
                anchors.left: parent.left
                anchors.right: parent.right
                spacing: Commons.Style.space(8)

                RowLayout {
                    Layout.fillWidth: true
                    spacing: Commons.Style.space(8)

                    // Pill search input
                    Rectangle {
                        Layout.fillWidth: true
                        implicitHeight: Commons.Style.space(30)
                        radius: Look.pillRadius(height)
                        color: wideSearchInput.activeFocus
                            ? Look.surfaceHoverFill(Commons.Color.popups.text, Commons.Color.popups.background)
                            : Look.pillFill(Commons.Color.popups.text, Commons.Color.popups.background)
                        border.width: 1
                        border.color: wideSearchInput.activeFocus
                            ? Commons.Color.accent
                            : Look.hairline(Commons.Color.popups.text, Commons.Color.popups.background)
                        Behavior on border.color { ColorAnimation { duration: Commons.Style.duration(120) } }

                        RowLayout {
                            anchors.fill: parent
                            anchors.leftMargin: Commons.Style.space(10)
                            anchors.rightMargin: Commons.Style.space(6)
                            spacing: Commons.Style.space(6)

                            C.Label {
                                text: Icons.SEARCH
                                tone: wideSearchInput.activeFocus ? "accent" : "muted"
                                font.pixelSize: Commons.Style.font.bodySmall
                                wrapMode: Text.NoWrap
                                Layout.alignment: Qt.AlignVCenter
                                Accessible.ignored: true
                            }
                            TextInput {
                                id: wideSearchInput
                                Layout.fillWidth: true
                                Layout.alignment: Qt.AlignVCenter
                                text: root.searchQuery
                                color: Commons.Color.popups.text
                                selectionColor: Commons.Color.accent
                                selectedTextColor: Look.onFill(Commons.Color.accent, Commons.Color.background, Commons.Color.foreground)
                                font.family: Commons.Style.fontFamily
                                font.pixelSize: Commons.Style.font.bodySmall
                                clip: true
                                onTextEdited: root.searchQuery = text
                                Keys.onEscapePressed: {
                                    if (root.searchQuery !== "") root.searchQuery = ""
                                    else root.router.forceActiveFocus()
                                }
                                C.Label {
                                    anchors.verticalCenter: parent.verticalCenter
                                    visible: wideSearchInput.text === ""
                                    text: "Filter themes…"
                                    tone: "muted"
                                    font.pixelSize: Commons.Style.font.bodySmall
                                    wrapMode: Text.NoWrap
                                    Accessible.ignored: true
                                }
                            }
                            C.IconButton {
                                visible: root.searchQuery !== ""
                                side: (Math.round(Commons.Style.space(20)) | 1)
                                iconSize: Commons.Style.font.bodySmall
                                glyph: Icons.CLOSE
                                tooltipText: "Clear filter"
                                Layout.alignment: Qt.AlignVCenter
                                onClicked: root.searchQuery = ""
                            }
                        }
                    }

                    // Primary + New pill button
                    C.Action {
                        visible: root.router.editorAvailable
                        kind: "primary"
                        pill: true
                        text: "New"
                        iconText: Icons.PLUS
                        fontSize: Commons.Style.font.bodySmall
                        horizontalPadding: Commons.Style.space(12)
                        verticalPadding: Commons.Style.space(5)
                        enabled: root.router.editBlockAll === ""
                        tooltipText: enabled ? "Make a new theme" : Format.editBlockText(root.router.editBlockAll)
                        onClicked: root.router.startNewTheme("")
                    }
                }

                // Category filter pills + optional preview building status
                RowLayout {
                    Layout.fillWidth: true
                    visible: root.hasBothGroups || (root.hasService && root.service.previewsBuilding === true)
                    spacing: Commons.Style.space(6)

                    C.Segmented {
                        visible: root.hasBothGroups
                        Layout.fillWidth: true
                        options: root.filterOptions
                        value: root.filterCategory
                        pill: true
                        onChanged: function(v) { root.filterCategory = v }
                    }

                    C.Label {
                        visible: root.hasService && root.service.previewsBuilding === true
                        text: "Building previews…"
                        tone: "muted"
                        font.pixelSize: Math.max(9, Commons.Style.font.bodySmall - 1)
                        wrapMode: Text.NoWrap
                    }
                }
            }

            // Scrollable Rich Theme Card Gallery
            Flickable {
                id: rightScroller
                anchors.top: wideGalleryToolbar.bottom
                anchors.topMargin: Commons.Style.space(10)
                anchors.bottom: parent.bottom
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.leftMargin: -root.overdraw
                anchors.rightMargin: -root.overdraw
                contentHeight: rightBody.implicitHeight + Commons.Style.space(8)
                clip: true
                boundsBehavior: Flickable.StopAtBounds
                Controls.ScrollBar.vertical: Controls.ScrollBar {
                    policy: rightScroller.contentHeight > rightScroller.height ? Controls.ScrollBar.AsNeeded : Controls.ScrollBar.AlwaysOff
                }

                ColumnLayout {
                    id: rightBody
                    x: root.overdraw
                    y: Commons.Style.space(2)
                    width: rightScroller.width - root.overdraw * 2
                    spacing: Commons.Style.space(10)

                    // Empty / loading / no-match states
                    C.Label {
                        Layout.fillWidth: true
                        visible: text !== ""
                        tone: "muted"
                        text: !root.hasService || (!root.ready && root.engineError === "") ? "Reading your themes…"
                            : root.engineError === "" && root.themes.length === 0
                                ? "No themes yet." + (root.router.editorAvailable && root.router.editBlockAll === "" ? " Make one with New." : "")
                            : ""
                    }

                    C.SurfaceCard {
                        Layout.fillWidth: true
                        visible: root.themes.length > 0 && root.visibleThemes.length === 0
                        recessed: true
                        implicitHeight: noMatchCol.implicitHeight + Commons.Style.space(16) * 2
                        ColumnLayout {
                            id: noMatchCol
                            anchors.centerIn: parent
                            spacing: Commons.Style.space(8)
                            C.Label {
                                Layout.alignment: Qt.AlignHCenter
                                text: "No themes match “" + root.searchQuery.trim() + "”"
                                tone: "muted"
                                font.pixelSize: Commons.Style.font.bodySmall
                                wrapMode: Text.NoWrap
                            }
                            C.Action {
                                Layout.alignment: Qt.AlignHCenter
                                pill: true
                                text: "Clear filter"
                                fontSize: Commons.Style.font.bodySmall
                                onClicked: root.resetFilters()
                            }
                        }
                    }

                    // Unsaved drafts banners
                    Repeater {
                        model: root.router.page === "main" ? root.router.unsavedDrafts : []
                        C.SurfaceCard {
                            id: wDraftCard
                            required property var modelData
                            Layout.fillWidth: true
                            accented: true
                            implicitHeight: wDraftRow.implicitHeight + Commons.Style.space(7) * 2
                            RowLayout {
                                id: wDraftRow
                                anchors.left: parent.left
                                anchors.right: parent.right
                                anchors.verticalCenter: parent.verticalCenter
                                anchors.leftMargin: Commons.Style.space(10)
                                anchors.rightMargin: Commons.Style.space(8)
                                spacing: Commons.Style.space(8)
                                C.Label { text: Icons.EDIT; tone: "accent"; wrapMode: Text.NoWrap; Layout.alignment: Qt.AlignVCenter }
                                C.Label {
                                    Layout.fillWidth: true
                                    Layout.alignment: Qt.AlignVCenter
                                    text: root.router.title(wDraftCard.modelData.name) + " isn't saved yet"
                                    font.pixelSize: Commons.Style.font.bodySmall
                                    wrapMode: Text.NoWrap
                                    elide: Text.ElideRight
                                }
                                C.Action {
                                    pill: true
                                    text: "Continue"
                                    fontSize: Commons.Style.font.bodySmall
                                    horizontalPadding: Commons.Style.space(10)
                                    verticalPadding: Commons.Style.space(4)
                                    onClicked: root.router.openEditor(wDraftCard.modelData.name)
                                }
                            }
                        }
                    }

                    // Saved / Hand-crafted themes grid
                    GridLayout {
                        id: wideHandGrid
                        Layout.fillWidth: true
                        visible: root.filteredHand.length > 0
                        columns: root.gridColumns
                        columnSpacing: root.gridGap
                        rowSpacing: root.gridGap
                        readonly property real cell: Math.max(100, Math.floor((rightBody.width - columnSpacing * (columns - 1)) / columns))

                        Repeater {
                            id: wideHandRepeater
                            model: root.filteredHand
                            C.ThemeCard {
                                required property var modelData
                                required property int index
                                Layout.preferredWidth: wideHandGrid.cell
                                Layout.alignment: Qt.AlignTop
                                cardWidth: wideHandGrid.cell
                                theme: modelData
                                themeState: root.hasService ? root.service.themeState(modelData.name) : ""
                                busyElapsed: root.hasService ? root.service.busyElapsed : 0
                                selected: modelData.name === root.activeTheme
                                current: root.router.keyNav && root.router.cursor === index
                                editable: root.router.editBlockOf(modelData) === ""
                                duplicable: root.router.editBlockAll === ""
                                onActivated: { root.router.cursor = index; root.router.activate(modelData) }
                                onEditRequested: root.router.openEditor(modelData.name)
                                onDuplicateRequested: root.router.startNewTheme(modelData.name)
                                onMenuRequested: root.router.openMenu(modelData)
                            }
                        }
                    }

                    // From Omarchy sub-header when showing both
                    RowLayout {
                        Layout.fillWidth: true
                        Layout.topMargin: root.filteredHand.length > 0 ? Commons.Style.space(4) : 0
                        visible: root.filteredAuto.length > 0 && root.filterCategory === "all"
                        spacing: Commons.Style.space(8)
                        C.Label {
                            text: "From Omarchy"
                            tone: "muted"
                            font.bold: true
                            font.pixelSize: Commons.Style.font.bodySmall
                            wrapMode: Text.NoWrap
                        }
                        Rectangle {
                            Layout.fillWidth: true
                            height: 1
                            color: Look.hairline(Commons.Color.popups.text, 0.08)
                        }
                    }

                    GridLayout {
                        id: wideAutoGrid
                        Layout.fillWidth: true
                        visible: root.filteredAuto.length > 0
                        columns: root.gridColumns
                        columnSpacing: root.gridGap
                        rowSpacing: root.gridGap
                        readonly property real cell: Math.max(100, Math.floor((rightBody.width - columnSpacing * (columns - 1)) / columns))

                        Repeater {
                            id: wideAutoRepeater
                            model: root.filteredAuto
                            C.ThemeCard {
                                required property var modelData
                                required property int index
                                Layout.preferredWidth: wideAutoGrid.cell
                                Layout.alignment: Qt.AlignTop
                                cardWidth: wideAutoGrid.cell
                                theme: modelData
                                themeState: root.hasService ? root.service.themeState(modelData.name) : ""
                                busyElapsed: root.hasService ? root.service.busyElapsed : 0
                                selected: modelData.name === root.activeTheme
                                current: root.router.keyNav && root.router.cursor === root.filteredHand.length + index
                                editable: root.router.editBlockOf(modelData) === ""
                                duplicable: root.router.editBlockAll === ""
                                onActivated: { root.router.cursor = root.filteredHand.length + index; root.router.activate(modelData) }
                                onEditRequested: root.router.openEditor(modelData.name)
                                onDuplicateRequested: root.router.startNewTheme(modelData.name)
                                onMenuRequested: root.router.openMenu(modelData)
                            }
                        }
                    }

                    Item { Layout.preferredHeight: Commons.Style.space(4) }
                }
            }
        }
    }

    // =======================================================================
    // NARROW SINGLE-COLUMN COLLAPSE (< 560 px, e.g. 468 / 360 px)
    // =======================================================================
    Flickable {
        id: narrowScroller
        visible: !root.wide
        anchors.top: noticesBlock.visible ? noticesBlock.bottom : header.bottom
        anchors.topMargin: Commons.Style.space(8)
        anchors.bottom: parent.bottom
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.leftMargin: -root.overdraw
        anchors.rightMargin: -root.overdraw
        contentHeight: narrowBody.implicitHeight + Commons.Style.space(8)
        clip: true
        boundsBehavior: Flickable.StopAtBounds
        Controls.ScrollBar.vertical: Controls.ScrollBar {
            policy: narrowScroller.contentHeight > narrowScroller.height ? Controls.ScrollBar.AsNeeded : Controls.ScrollBar.AlwaysOff
        }

        ColumnLayout {
            id: narrowBody
            x: root.overdraw
            y: Commons.Style.space(2)
            width: narrowScroller.width - root.overdraw * 2
            spacing: Commons.Style.space(10)

            C.HeroCaseCard {
                Layout.fillWidth: true
                heroHeight: Commons.Style.space(114)
                visible: root.engineUsable || !!root.router.activeEntry
                theme: root.router.activeEntry
                themeName: root.activeTheme
                subtitle: root.heroSubtitle
                lightsOn: root.lightsOn
                busy: root.busy !== null
                busyText: root.hasService && root.service.busyLabel ? root.service.busyLabel : "Applying…"
                previewLive: root.hasService && root.service.previewLive === true
                editable: root.router.canEditActive && root.engineUsable
                duplicable: root.router.canDuplicateActive && root.engineUsable
                offline: root.daemonOffline
                onEditRequested: root.router.openEditor(root.activeTheme)
                onDuplicateRequested: root.router.startNewTheme(root.activeTheme)
            }

            RowLayout {
                Layout.fillWidth: true
                visible: root.engineUsable && (root.powerDetail !== null || root.hasScreens)
                spacing: Commons.Style.space(8)

                C.PowerTile {
                    Layout.fillWidth: true
                    Layout.preferredWidth: 1
                    visible: root.powerDetail !== null
                    compact: root.narrow
                    glyph: root.lightsOn ? Icons.BULB_ON : Icons.BULB_OFF
                    title: "Lights"
                    checked: root.lightsOn
                    busy: root.router.opBusy("lights")
                    allowed: root.router.canChange("lights")
                    status: !allowed ? "Waiting…" : busy ? (root.router.opWants("lights") ? "On…" : "Off…") : checked ? root.lightsWord : "Off"
                    detail: !allowed ? root.router.waitReason
                        : busy ? (root.router.opQueued("lights") ? (root.router.opWants("lights") ? "Turns the lights on after the running change." : "Turns the lights off after the running change.")
                                : root.router.opWants("lights") ? "Turning the lights on…" : "Turning the lights off…")
                        : String(root.powerDetail || "") + (!root.lightsOn && root.hasLianli ? "\nThe heat warning is off while the lights are dark." : "")
                    onToggled: root.service.setLights(!root.lightsOn)
                }
                C.PowerTile {
                    Layout.fillWidth: true
                    Layout.preferredWidth: 1
                    visible: root.hasScreens
                    compact: root.narrow
                    glyph: Icons.MONITOR
                    title: "Screens"
                    checked: root.screensOn
                    busy: root.router.opBusy("screens")
                    allowed: root.router.canChange("screens")
                    status: !allowed ? "Waiting…" : busy ? (root.router.opWants("screens") ? "On…" : "Off…") : checked ? "On" : "Off"
                    detail: !allowed ? root.router.waitReason
                        : busy ? (root.router.opQueued("screens") ? (root.router.opWants("screens") ? "Turns the screens on after the running change." : "Turns the screens off after the running change.")
                                : root.router.opWants("screens") ? "Turning the screens on…" : "Turning the screens off…")
                        : "The " + Format.lcds(root.screensWant) + " in the case"
                    onToggled: root.service.setScreens(!root.screensOn)
                }
            }
            StillLine {}

            C.ThermalCard {
                Layout.fillWidth: true
                service: root.service
                settings: root.settings
                hasPump: root.hasPump
                hasLianli: root.hasLianli
                hasCpu: root.hasCpu
                hasGpu: root.hasGpu
                compact: true
            }

            C.SurfaceCard {
                Layout.fillWidth: true
                visible: root.showQuickControls
                implicitHeight: nQuickCol.implicitHeight + Commons.Style.space(4) * 2
                ColumnLayout {
                    id: nQuickCol
                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.top: parent.top
                    anchors.margins: Commons.Style.space(4)
                    spacing: 0

                    Item {
                        Layout.fillWidth: true
                        visible: root.showClips
                        implicitHeight: nClipsRow.implicitHeight + Commons.Style.space(6) * 2
                        RowLayout {
                            id: nClipsRow
                            anchors.left: parent.left
                            anchors.right: parent.right
                            anchors.verticalCenter: parent.verticalCenter
                            anchors.leftMargin: Commons.Style.space(8)
                            anchors.rightMargin: Commons.Style.space(4)
                            spacing: Commons.Style.space(6)
                            C.Label { text: Icons.VIDEO; tone: root.screensOn && !root.clipsPaused ? "accent" : "muted"; font.pixelSize: Commons.Style.font.iconLarge; wrapMode: Text.NoWrap; horizontalAlignment: Text.AlignHCenter; Layout.preferredWidth: Commons.Style.space(Icons.ROW_GLYPH); Layout.rightMargin: Commons.Style.space(8) - nClipsRow.spacing; Layout.alignment: Qt.AlignVCenter }
                            ColumnLayout {
                                Layout.fillWidth: true
                                Layout.alignment: Qt.AlignVCenter
                                spacing: 1
                                C.Label { Layout.fillWidth: true; text: root.clipsTitle; wrapMode: Text.NoWrap; elide: Text.ElideRight }
                                C.Label { Layout.fillWidth: true; text: [root.clipsText, root.clipsCountdown].filter(x => x !== "").join(" · "); tone: "muted"; font.pixelSize: Commons.Style.font.bodySmall; wrapMode: Text.NoWrap; elide: Text.ElideRight }
                            }
                            C.IconButton { glyph: Icons.SKIP_NEXT; tooltipText: "Next video"; enabled: root.screensOn && !root.clipsPaused && root.router.canChange("clips") && !root.router.opBusy("clips"); onClicked: root.service.skipClip() }
                            C.IconButton { glyph: root.clipsPaused ? Icons.PLAY : Icons.PAUSE; tooltipText: root.clipsPaused ? "Resume" : "Pause"; enabled: root.screensOn; onClicked: root.service.setClipsPaused(!root.clipsPaused) }
                        }
                    }
                    Rectangle { Layout.fillWidth: true; Layout.leftMargin: Commons.Style.space(8); Layout.rightMargin: Commons.Style.space(8); height: 1; visible: root.showClips && (root.showNight || root.showOmarchy || root.showWallpaper); color: Look.hairline(Commons.Color.popups.text, 0.08) }
                    C.SwitchRow {
                        Layout.fillWidth: true
                        visible: root.showNight
                        compact: true
                        glyph: Icons.MOON
                        title: "Night theme"
                        subtitle: root.nightText
                        tooltipText: root.nightTip
                        readonly property var schedOp: root.ops.schedule
                        checked: schedOp && schedOp.phase !== "failed" && schedOp.phase !== "done" && schedOp.phase !== "partial" ? schedOp.desired === true : (!!root.schedule && root.schedule.enabled === true)
                        busy: root.router.opBusy("schedule")
                        switchEnabled: root.router.canChange("schedule")
                        onToggled: root.service.setSchedule(!checked)
                    }
                    Rectangle { Layout.fillWidth: true; Layout.leftMargin: Commons.Style.space(8); Layout.rightMargin: Commons.Style.space(8); height: 1; visible: root.showNight && (root.showOmarchy || root.showWallpaper); color: Look.hairline(Commons.Color.popups.text, 0.08) }
                    C.SwitchRow {
                        Layout.fillWidth: true
                        visible: root.showOmarchy
                        compact: true
                        glyph: Icons.OMARCHY
                        glyphFamily: Icons.OMARCHY_FAMILY
                        glyphSize: Commons.Style.font.title
                        title: "Omarchy theme"
                        subtitle: Format.omarchyLine(root.omarchy)
                        tooltipText: Format.omarchyTip(root.status)
                        switchVisible: false
                        switchEnabled: false
                        navigable: root.router.omarchyUsable
                        onRowClicked: root.router.openOmarchy()
                    }
                    Rectangle { Layout.fillWidth: true; Layout.leftMargin: Commons.Style.space(8); Layout.rightMargin: Commons.Style.space(8); height: 1; visible: root.showOmarchy && root.showWallpaper; color: Look.hairline(Commons.Color.popups.text, 0.08) }
                    C.SwitchRow {
                        Layout.fillWidth: true
                        visible: root.showWallpaper
                        compact: true
                        glyph: Icons.WALLPAPER
                        title: "Wallpaper"
                        subtitle: root.router.desktopText
                        tooltipText: "Wallpaper settings for " + root.router.title(root.router.desktopHome)
                        navigable: true
                        checked: !!root.router.desktopNow && (root.router.desktopNow.settings || {}).animated !== false
                        switchEnabled: !root.router.desktopNone
                        onRowClicked: root.router.openWallpaper(root.router.desktopHome)
                        onToggled: root.service.setDesktop("animated", !checked, root.router.desktopHome)
                    }
                }
            }

            // Narrow gallery toolbar
            RowLayout {
                Layout.fillWidth: true
                Layout.topMargin: Commons.Style.space(4)
                visible: root.engineError === "" || root.themes.length > 0
                spacing: Commons.Style.space(8)

                Rectangle {
                    Layout.fillWidth: true
                    implicitHeight: Commons.Style.space(30)
                    radius: Look.pillRadius(height)
                    color: narrowSearchInput.activeFocus
                        ? Look.surfaceHoverFill(Commons.Color.popups.text, Commons.Color.popups.background)
                        : Look.pillFill(Commons.Color.popups.text, Commons.Color.popups.background)
                    border.width: 1
                    border.color: narrowSearchInput.activeFocus ? Commons.Color.accent : Look.hairline(Commons.Color.popups.text, Commons.Color.popups.background)
                    RowLayout {
                        anchors.fill: parent
                        anchors.leftMargin: Commons.Style.space(10)
                        anchors.rightMargin: Commons.Style.space(6)
                        spacing: Commons.Style.space(6)
                        C.Label { text: Icons.SEARCH; tone: "muted"; font.pixelSize: Commons.Style.font.bodySmall; wrapMode: Text.NoWrap; Layout.alignment: Qt.AlignVCenter }
                        TextInput {
                            id: narrowSearchInput
                            Layout.fillWidth: true
                            Layout.alignment: Qt.AlignVCenter
                            text: root.searchQuery
                            color: Commons.Color.popups.text
                            font.family: Commons.Style.fontFamily
                            font.pixelSize: Commons.Style.font.bodySmall
                            clip: true
                            onTextEdited: root.searchQuery = text
                            C.Label { anchors.verticalCenter: parent.verticalCenter; visible: narrowSearchInput.text === ""; text: "Filter themes…"; tone: "muted"; font.pixelSize: Commons.Style.font.bodySmall; wrapMode: Text.NoWrap }
                        }
                        C.IconButton { visible: root.searchQuery !== ""; side: (Math.round(Commons.Style.space(20)) | 1); iconSize: Commons.Style.font.bodySmall; glyph: Icons.CLOSE; tooltipText: "Clear filter"; onClicked: root.searchQuery = "" }
                    }
                }

                C.Action {
                    visible: root.router.editorAvailable
                    kind: "primary"
                    pill: true
                    text: "New"
                    iconText: Icons.PLUS
                    fontSize: Commons.Style.font.bodySmall
                    horizontalPadding: Commons.Style.space(11)
                    verticalPadding: Commons.Style.space(5)
                    enabled: root.router.editBlockAll === ""
                    tooltipText: enabled ? "Make a new theme" : Format.editBlockText(root.router.editBlockAll)
                    onClicked: root.router.startNewTheme("")
                }
            }

            C.Segmented {
                visible: root.hasBothGroups
                Layout.fillWidth: true
                options: root.filterOptions
                value: root.filterCategory
                pill: true
                onChanged: function(v) { root.filterCategory = v }
            }

            Repeater {
                model: root.router.page === "main" ? root.router.unsavedDrafts : []
                C.SurfaceCard {
                    id: nDraftCard
                    required property var modelData
                    Layout.fillWidth: true
                    accented: true
                    implicitHeight: nDraftRow.implicitHeight + Commons.Style.space(7) * 2
                    RowLayout {
                        id: nDraftRow
                        anchors.left: parent.left; anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter
                        anchors.leftMargin: Commons.Style.space(10); anchors.rightMargin: Commons.Style.space(8)
                        spacing: Commons.Style.space(8)
                        C.Label { text: Icons.EDIT; tone: "accent"; wrapMode: Text.NoWrap }
                        C.Label { Layout.fillWidth: true; text: root.router.title(nDraftCard.modelData.name) + " isn't saved yet"; font.pixelSize: Commons.Style.font.bodySmall; wrapMode: Text.NoWrap; elide: Text.ElideRight }
                        C.Action { pill: true; text: "Continue"; fontSize: Commons.Style.font.bodySmall; onClicked: root.router.openEditor(nDraftCard.modelData.name) }
                    }
                }
            }

            GridLayout {
                id: narrowHandGrid
                Layout.fillWidth: true
                visible: root.filteredHand.length > 0
                columns: root.gridColumns
                columnSpacing: root.gridGap
                rowSpacing: root.gridGap
                readonly property real cell: Math.max(100, Math.floor((narrowBody.width - columnSpacing * (columns - 1)) / columns))

                Repeater {
                    id: narrowHandRepeater
                    model: root.filteredHand
                    C.ThemeCard {
                        required property var modelData
                        required property int index
                        Layout.preferredWidth: narrowHandGrid.cell
                        Layout.alignment: Qt.AlignTop
                        cardWidth: narrowHandGrid.cell
                        theme: modelData
                        themeState: root.hasService ? root.service.themeState(modelData.name) : ""
                        busyElapsed: root.hasService ? root.service.busyElapsed : 0
                        selected: modelData.name === root.activeTheme
                        current: root.router.keyNav && root.router.cursor === index
                        editable: root.router.editBlockOf(modelData) === ""
                        duplicable: root.router.editBlockAll === ""
                        onActivated: { root.router.cursor = index; root.router.activate(modelData) }
                        onEditRequested: root.router.openEditor(modelData.name)
                        onDuplicateRequested: root.router.startNewTheme(modelData.name)
                        onMenuRequested: root.router.openMenu(modelData)
                    }
                }
            }

            RowLayout {
                Layout.fillWidth: true
                visible: root.filteredAuto.length > 0 && root.filterCategory === "all"
                spacing: Commons.Style.space(8)
                C.Label { text: "From Omarchy"; tone: "muted"; font.bold: true; font.pixelSize: Commons.Style.font.bodySmall; wrapMode: Text.NoWrap }
                Rectangle { Layout.fillWidth: true; height: 1; color: Look.hairline(Commons.Color.popups.text, 0.08) }
            }

            GridLayout {
                id: narrowAutoGrid
                Layout.fillWidth: true
                visible: root.filteredAuto.length > 0
                columns: root.gridColumns
                columnSpacing: root.gridGap
                rowSpacing: root.gridGap
                readonly property real cell: Math.max(100, Math.floor((narrowBody.width - columnSpacing * (columns - 1)) / columns))

                Repeater {
                    id: narrowAutoRepeater
                    model: root.filteredAuto
                    C.ThemeCard {
                        required property var modelData
                        required property int index
                        Layout.preferredWidth: narrowAutoGrid.cell
                        Layout.alignment: Qt.AlignTop
                        cardWidth: narrowAutoGrid.cell
                        theme: modelData
                        themeState: root.hasService ? root.service.themeState(modelData.name) : ""
                        busyElapsed: root.hasService ? root.service.busyElapsed : 0
                        selected: modelData.name === root.activeTheme
                        current: root.router.keyNav && root.router.cursor === root.filteredHand.length + index
                        editable: root.router.editBlockOf(modelData) === ""
                        duplicable: root.router.editBlockAll === ""
                        onActivated: { root.router.cursor = root.filteredHand.length + index; root.router.activate(modelData) }
                        onEditRequested: root.router.openEditor(modelData.name)
                        onDuplicateRequested: root.router.startNewTheme(modelData.name)
                        onMenuRequested: root.router.openMenu(modelData)
                    }
                }
            }

            Item { Layout.preferredHeight: Commons.Style.space(4) }
        }
    }
}
