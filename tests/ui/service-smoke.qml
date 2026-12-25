import QtQuick
import Quickshell
import "Lights/service" as Service
import "Lights/js/Format.js" as Format

// tests/ui/service-smoke.sh: the real Service.qml, its screen-editor API
// (plan §5.4), its desktop wallpaper API (contract v1.4), its Omarchy pairing
// API (v1.5) and its kinds of light and variations (v1.6, v1.7) driven step by step against
// tests/ui/fake-engine. Each step logs one "SMOKE" line the script checks.
ShellRoot {
    id: t
    property int stage: 0
    property int waited: 0
    property var s: svc
    property var before: null
    property int watchTicks: 0
    property int asked: 0
    Service.Service { id: svc }
    function log(m) { console.log("SMOKE " + m) }
    function caseIs(word) { Quickshell.execDetached(["sh", "-c", "printf %s \"$1\" > \"${SMOKE_LOG%/*}/case\"", "sh", word]) }
    Component.onCompleted: { svc.manifest = ({ barWidget: { defaults: {} } }); tick.start() }
    Timer {
        id: tick
        interval: 200
        repeat: true
        onTriggered: {
            t.waited += 1
            if (t.waited > 300) { t.log("TIMEOUT at stage " + t.stage); Qt.quit(); return }
            const s = svc
            switch (t.stage) {
            case 0: if (s.ready && s.editorAvailable) { t.log("ready v_minor=" + s.status.v_minor); s.editTheme("sakura-2"); t.stage = 1 } break
            case 1: if (s.editor && s.screensView) { t.log("view roles=" + s.screensView.screens.length + " editable=" + s.screensEditable + " state=" + s.screensState + " jobs=" + s.mediaJobs.length); s.openScreen("screen.fan3"); s.listMedia("library", "screen.fan3", "", 0); t.stage = 2 } break
            case 2: if (s.mediaList && s.mediaListState === "idle") { t.log("list items=" + s.mediaList.items.length + " query=" + JSON.stringify(s.mediaQuery)); s.frameAt("/x/planet37.mp4", 12.4); t.stage = 3 } break
            case 3: if (s.frame) { t.log("frame for=" + s.frame.for + " src=" + s.frame.src_w + "x" + s.frame.src_h); s.prepareMedia("screen.fan3", "/x/planet37.mp4", { crop: [656, 236, 608, 608], time: 12.4, then: "set", thumb: "/t.webp" }); t.stage = 4 } break
            case 4: { const j = s.jobFor("screen.fan3"); if (j) { t.log("job " + j.id + " state=" + j.state + " thumb=" + s.jobThumb(j.id)); s.setScreenMedia("screen.fan3", "media/fan-a.mp4", false); s.clipMove("screen.pump", 0, 1); s.setRotation("screen.pump", 900, true); s.setScreenMode("screen.main", "template"); s.clipAdd("screen.pump", "media/x.mp4", 2); s.clipRemove("screen.pump", 1); s.setScreenBrightness("screen.fan3", 60); t.stage = 5 } } break
            case 5: if (!s.editPending && s.draftQueue.length === 0) { t.log("drained note=" + JSON.stringify(s.mediaNote) + " state=" + s.editorState); s.cancelMedia("j-1790000400123-4821"); s.setScreenBrightness("screen.fan3", null); t.stage = 6 } break
            case 6: if (!s.editPending) { t.log("cancelled jobFor=" + JSON.stringify(s.jobFor("screen.fan3"))); s.closeScreen(); t.stage = 40 } break
            // Another kind of light: the edit before it goes first, the last
            // choice for a part is the one that counts.
            case 40: {
                s.editSet("/palette/primary", "ff0000")
                s.setLight("fans", "aurora", ""); s.setLight("fans", "ember", ""); s.setLight("scene", "drift", "")
                t.log("light queue=" + s.lightQueue.map(x => x.where + ":" + x.choice).join(",") + " pending=" + s.editPending)
                t.stage = 41
            } break
            case 41: if (!s.editPending) {
                t.log("light done note=" + s.lightNote + " state=" + s.editorState)
                s.setLight("fans.side", "Meteor", "inner"); t.stage = 42
            } break
            case 42: if (!s.editPending) { t.log("light note=" + JSON.stringify(s.lightNote)); s.setLight("fans", "nope", ""); s.saveTheme({}); t.stage = 43 } break
            case 43: if (!s.editPending) {
                t.log("light refused=" + JSON.stringify(s.lightNote) + " state=" + s.editorState)
                // An edit the engine doesn't keep: the draft goes back to what it
                // knows, and the Save that waited for it is off. The line about
                // the refused light went with the edit.
                s.editSet("/palette/primary", "bad000"); s.saveTheme({})
                t.log("edit waiting=" + s.saveWaiting + " note=" + s.lightNote + " primary=" + s.editorDraft.palette.primary)
                t.stage = 44
            } break
            case 44: if (!s.editPending && s.editorState === "idle") {
                t.log("edit failed error=" + s.editorError + " detail=" + s.editorErrorDetail + " waiting=" + s.saveWaiting + " primary=" + s.editorDraft.palette.primary)
                s.editSet("/palette/primary", "00ff00"); t.stage = 45
            } break
            case 45: if (!s.editPending) {
                t.log("edit landed error=" + JSON.stringify(s.editorError) + " detail=" + JSON.stringify(s.editorErrorDetail))
                // Discard opens the theme again; "closed" would send the person to the main page.
                s.revertEdits()
                t.log("discard state=" + s.editorState); t.stage = 46
            } break
            // The theme in related colours: asked for when the page wants them,
            // and of several picked quickly the last one counts.
            case 46: if (s.editor && s.editorState === "idle") { s.wantVariations(true); t.log("variations available=" + s.variationsAvailable + " list=" + s.variations); t.stage = 47 } break
            case 47: if (s.variations) {
                t.log("variations n=" + s.variations.length + " first=" + s.variations[0].name)
                s.setVariation("close"); s.setVariation("split"); s.setVariation("triad")
                t.log("variation now=" + (s.lightNow || {}).choice + " queue=" + s.lightQueue.map(x => x.where + ":" + x.choice).join(",")); t.stage = 48
            } break
            case 48: if (!s.editPending) { t.log("variation in=" + s.editor.vary.name + " note=" + s.lightNote); s.setVariation("nope"); t.stage = 49 } break
            case 49: if (!s.editPending) {
                t.log("variation refused=" + JSON.stringify(s.lightNote) + " in=" + s.editor.vary.name)
                // Closed at once: the choices still reach the draft.
                s.setLight("rings", "breathe", ""); s.setVariation("night"); s.closeEditor(true)
                t.log("variations closed=" + s.variations); t.stage = 7
            } break
            case 7: {
                t.log("closed screensView=" + s.screensView + " state=" + s.screensState)
                // The desktop wallpaper: the status as the row's view, then another theme's page.
                t.log("desktop available=" + s.desktopAvailable + " home=" + s.desktopHome + " stub=" + JSON.stringify(s.desktopCurrent ? s.desktopCurrent.has_animated : "none"))
                s.loadDesktop("hellfire")
                t.stage = 8
            } break
            case 8: if (s.desktop && s.desktopState === "idle") {
                t.log("desktop view theme=" + s.desktop.theme + " has_animated=" + s.desktop.has_animated + " pause=" + s.desktop.settings.pause_while_active
                      + " line=" + Format.desktopAnimatedLine(s.desktop, s.desktop.theme === s.desktopHome))
                s.setDesktop("pause", false, "hellfire")
                t.log("desktop optimistic pause=" + s.desktop.settings.pause_while_active)
                s.setDesktop("resume_after_idle", 10, "hellfire")
                s.setDesktop("while", "still", "hellfire")
                t.log("desktop invalid=" + s.setDesktop("resume", 999, "hellfire") + "," + s.setDesktop("colour", "red", "hellfire"))
                t.stage = 9
            } break
            case 9: if (!s.desktopBusy && s.desktopQueue.length === 0 && Object.keys(s.desktopLocal).length === 0) {
                t.log("desktop settled settings=" + JSON.stringify(s.desktop.settings) + " custom=" + Format.desktopCustom(s.desktop))
                s.setDesktop("animated", false, "nope")
                t.stage = 10
            } break
            case 10: if (!s.desktopBusy && s.desktopError !== "") {
                t.log("desktop error=" + s.desktopError + " local=" + JSON.stringify(s.desktopLocal))
                s.resetDesktop("hellfire")
                t.stage = 11
            } break
            case 11: if (!s.desktopBusy && s.desktopQueue.length === 0 && Object.keys(s.desktopLocal).length === 0) {
                t.log("desktop reset settings=" + JSON.stringify(s.desktop.settings) + " custom=" + Format.desktopCustom(s.desktop) + " error=" + JSON.stringify(s.desktopError))
                // The engine rewrites its cache of the desktop: the watcher reads the page's view again.
                t.before = s.desktopRead
                Quickshell.execDetached(["sh", "-c", "echo '{}' > \"$0\"", s.cacheDir + "/desktop/state.json"])
                t.stage = 12
            } break
            case 12: {
                t.watchTicks += 1
                if (s.desktopRead !== t.before || t.watchTicks > 25) {
                    t.log("desktop watch reread=" + (s.desktopRead !== t.before))
                    s.closeDesktop()
                    t.log("desktop closed state=" + s.desktopState + " view=" + s.desktop)
                    t.log("omarchy available=" + s.omarchyAvailable + " agent=" + s.omarchyAgent + " how=" + Format.omarchyHow(s.omarchy) + " to=" + Format.omarchyCase(s.omarchy))
                    // The theme that is on and stays on: no --now, the case keeps still.
                    s.mapOmarchy("sakura")
                    t.stage = 21
                }
            } break
            // At night the theme on the case is the night theme's; and with an
            // apply on its way it won't stay on: --now for both.
            case 21: if (s.omarchyBusy === "") { t.caseIs("night"); s.refresh(); t.stage = 22 } break
            case 22: if (s.activeTheme === "stealth" && s.status.ts > t.asked) {
                t.log("omarchy night now=" + JSON.stringify(Format.omarchyNow(s.status)))
                s.mapOmarchy("stealth"); t.stage = 23
            } else s.refresh(); break
            case 23: if (s.omarchyBusy === "") { t.asked = s.status.ts + 1; t.caseIs("queued"); t.stage = 24 } break
            case 24: if (s.activeTheme === "sakura" && s.pending.length === 1 && s.status.ts > t.asked) {
                s.mapOmarchy("sakura"); t.stage = 25
            } else s.refresh(); break
            case 25: if (s.omarchyBusy === "") { t.caseIs(""); t.stage = 26 } break
            case 26: if (s.pending.length === 0) {
                // From a card, no page open: the result is the main page's flash.
                t.log("omarchy map=" + s.mapOmarchy("hellfire") + " second=" + s.mapOmarchy("abyss") + " busy=" + s.omarchyBusy)
                t.stage = 13
            } else s.refresh(); break
            case 13: if (s.omarchyBusy === "" && s.omarchy.maps_to === "hellfire") {
                t.log("omarchy mapped how=" + Format.omarchyHow(s.omarchy) + " entry=" + s.omarchyEntry)
                // A failure from a card with the panel closed waits for it to open.
                s.mapOmarchy("nope")
                t.stage = 27
            } break
            case 27: if (s.omarchyBusy === "") { t.caseIs("no-lianli"); s.refresh(); t.watchTicks = 0; t.stage = 28 } break
            case 28: t.watchTicks += 1; if (t.watchTicks > 33 && !s.hasLianli) {
                t.log("omarchy held notice=" + s.notice + " level=" + s.noticeLevel + " actions=" + s.noticeActions)
                t.caseIs("")
                s.openOmarchy()
                t.stage = 14
            } else if (t.watchTicks % 5 === 0) s.refresh(); break
            case 14: if (s.omarchyEntry && s.omarchyDetail) {
                t.log("omarchy page slug=" + s.omarchyEntry.slug + " stock=" + s.omarchyEntry.stock + " hook=" + s.omarchyDetail.hook_installed)
                s.mapOmarchy("sakura")        // on, nothing on its way: no --now again
                t.stage = 15
            } break
            case 15: if (s.omarchyBusy === "" && s.omarchy.maps_to === "sakura") { t.log("omarchy notice gone=" + (s.notice.indexOf("That theme") < 0)); s.mapOmarchy("nope"); t.stage = 16 } break
            case 16: if (s.omarchyBusy === "") {
                // The panel was closed on the page and opens again: the error is still there.
                s.openOmarchy()
                t.log("omarchy error=" + s.omarchyError + " tip=" + s.omarchyErrorTip)
                s.closeOmarchy(); s.openOmarchy()
                t.log("omarchy error after leaving the page=" + JSON.stringify(s.omarchyError))
                s.bundleOmarchy("toxic", false)
                t.stage = 29
            } break
            case 29: if (s.omarchyBusy === "") { t.log("omarchy invalid=" + s.omarchyError); s.bundleOmarchy("matrix", false); t.stage = 30 } break
            case 30: if (s.omarchyBusy === "") { t.log("omarchy write=" + s.omarchyError + " tip=" + s.omarchyErrorTip); s.bundleOmarchy("sakura", false); t.stage = 17 } break
            case 17: if (s.omarchyBusy === "") { t.log("omarchy bundle error=" + JSON.stringify(s.omarchyError) + " replace=" + s.omarchyReplace + " done=" + s.omarchyDone); s.bundleOmarchy("sakura", true); t.stage = 18 } break
            case 18: if (s.omarchyBusy === "") {
                t.log("omarchy bundled error=" + JSON.stringify(s.omarchyError) + " caution=" + s.omarchyDone.caution + " done=" + s.omarchyDone.text)
                s.closeOmarchy(); s.openOmarchy()
                t.log("omarchy added=" + JSON.stringify(s.omarchyAdded) + " done=" + s.omarchyDone)
                s.unmapOmarchy(); t.stage = 19
            } break
            case 19: if (s.omarchyBusy === "" && s.omarchy.source === "auto") {
                t.log("omarchy unmapped how=" + Format.omarchyHow(s.omarchy) + " to=" + JSON.stringify(Format.omarchyCase(s.omarchy)))
                t.log("omarchy design=" + s.designOmarchy())
                t.stage = 31
            } break
            // The moving light of automatic themes: the last pick is the one that is sent.
            case 31: if (s.omarchyScene !== "") {
                t.log("omarchy scene=" + s.omarchyScene + " effects=" + s.effects.effects.length + " drift=" + s.setOmarchyScene("drift") + " aurora=" + s.setOmarchyScene("aurora") + " shown=" + s.omarchyScene)
                t.watchTicks = 0; t.stage = 32
            } break
            case 32: t.watchTicks += 1; if (t.watchTicks > 5 && s.omarchyBusy === "") {
                t.log("omarchy scene settled=" + s.omarchyScene + " again=" + s.setOmarchyScene("aurora") + " error=" + JSON.stringify(s.omarchyError))
                s.setOmarchyScene("rain"); t.watchTicks = 0; t.stage = 33
            } break
            case 33: t.watchTicks += 1; if (t.watchTicks > 5 && s.omarchyBusy === "") {
                t.log("omarchy scene back=" + s.omarchyScene + " error=" + s.omarchyError)
                // Leaving the page doesn't lose the choice.
                s.setOmarchyScene("off")
                s.closeOmarchy()
                t.log("omarchy closed entry=" + s.omarchyEntry + " detail=" + s.omarchyDetail)
                t.watchTicks = 0
                t.stage = 20
            } break
            case 20: t.watchTicks += 1; if (t.watchTicks > 5) { s.editTheme("sakura-2"); t.stage = 34 } break
            // Save pressed before the light has gone through: the light first, then the save.
            case 34: if (s.editor) { s.setLight("ram", "rain", ""); s.saveTheme({ apply: false }); t.log("light save waiting=" + s.saveWaiting); t.stage = 35 } break
            case 35: if (s.editorState === "closed") { t.log("light saved"); t.log("DONE"); Qt.quit() } break
            }
        }
    }
}
