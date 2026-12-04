pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import qs.Commons as Commons
import qs.Ui as Ui
import "../../js/LedColor.js" as LedColor
import "../../js/Look.js" as Look
import "../../js/Palette.js" as Palette

// Inline colour picker: SV square, hue strip, hex input + "Was" rollback chip,
// cleanly grouped preset rows (no wrap-indent quirk), and LED calibration hint.
ColumnLayout {
    id: root
    property string hex: "ff0000"
    property string original: ""
    property var swatches: []          // [{hex, label}]
    property var recent: []            // ["ff4a9a", …]
    property string shows: ""
    property var hints: []
    property bool compact: false
    signal picked(string hex)
    signal doneRequested()
    signal escapeRequested()

    property real h: 0
    property real s: 1
    property real v: 1
    property string emitted: ""
    property int part: 0               // 0 square, 1 hue, 2 hex, 3 presets
    property int presetIndex: 0
    property bool keyFocus: false

    readonly property var presetGroups: {
        if (compact) return []
        const groups = []
        let idx = 0
        const addGroup = (title, entries) => {
            if (!entries.length) return
            const items = entries.map(e => Object.assign({}, e, { flatIndex: idx++ }))
            groups.push({ title: title, items: items })
        }
        addGroup("Theme", (swatches || []).filter(p => p && LedColor.isHex(p.hex))
            .map(p => ({ hex: LedColor.norm(p.hex), tip: "This theme: " + p.label })))
        addGroup("LED presets", Palette.PRESETS.map(c => ({ hex: c, tip: "Looks true on LEDs: " + Palette.colourName(c) })))
        addGroup("Recent", (recent || []).filter(c => LedColor.isHex(c))
            .map(c => ({ hex: LedColor.norm(c), tip: "Recent: " + Palette.colourName(c) })))
        return groups
    }
    readonly property var presetList: {
        const out = []
        for (const g of presetGroups) for (const it of g.items) out.push(it)
        return out
    }
    readonly property bool changed: original !== "" && original !== LedColor.norm(hex)

    spacing: Commons.Style.space(10)

    function syncFromHex() {
        const n = LedColor.norm(hex)
        if (!n || n === emitted) return
        const c = LedColor.hexToHsv(n)
        if (c[1] > 0 && c[2] > 0) h = c[0]
        s = c[1]
        v = c[2]
        emitted = n
        if (!hexField.activeFocus) hexField.text = n
    }
    onHexChanged: syncFromHex()
    Component.onCompleted: { emitted = ""; syncFromHex() }

    function emit() {
        const n = LedColor.hsvToHex(h, s, v)
        emitted = n
        if (!hexField.activeFocus) hexField.text = n
        if (n !== LedColor.norm(hex)) picked(n)
    }
    function setSV(ns, nv) { s = Math.max(0, Math.min(1, ns)); v = Math.max(0, Math.min(1, nv)); emit() }
    function setHue(nh) { h = Math.max(0, Math.min(359.9, nh)); emit() }
    function pickHex(n) {
        n = LedColor.norm(n)
        if (!n) return
        const c = LedColor.hexToHsv(n)
        if (c[1] > 0 && c[2] > 0) h = c[0]
        s = c[1]
        v = c[2]
        emitted = n
        if (!hexField.activeFocus) hexField.text = n
        if (n !== LedColor.norm(hex)) picked(n)
    }
    function focusPart(p) {
        const parts = compact ? 3 : 4
        part = (p + parts) % parts
        keyFocus = true
        if (part === 2) { hexField.forceActiveFocus(); hexField.selectAll() }
        else if (hexField.activeFocus) root.escapeRequested()
    }
    function handleKey(event) {
        const shift = (event.modifiers & Qt.ShiftModifier) !== 0
        if (event.key === Qt.Key_Tab || event.key === Qt.Key_Backtab) {
            focusPart(part + ((shift || event.key === Qt.Key_Backtab) ? -1 : 1))
            return true
        }
        const left = event.key === Qt.Key_Left || event.text === "h"
        const right = event.key === Qt.Key_Right || event.text === "l"
        const up = event.key === Qt.Key_Up || event.text === "k"
        const down = event.key === Qt.Key_Down || event.text === "j"
        keyFocus = true
        if (part === 0) {
            const d = shift ? 0.1 : 0.02
            if (left) { setSV(s - d, v); return true }
            if (right) { setSV(s + d, v); return true }
            if (up) { setSV(s, v + d); return true }
            if (down) { setSV(s, v - d); return true }
        } else if (part === 1) {
            const d = shift ? 10 : 2
            if (left || down) { setHue(h - d); return true }
            if (right || up) { setHue(h + d); return true }
        } else if (part === 3) {
            if (left) { presetIndex = Math.max(0, presetIndex - 1); return true }
            if (right) { presetIndex = Math.min(presetList.length - 1, presetIndex + 1); return true }
            if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter || event.key === Qt.Key_Space) {
                if (presetList[presetIndex]) pickHex(presetList[presetIndex].hex)
                return true
            }
        }
        if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) { doneRequested(); return true }
        return false
    }

    component PartRing: Ui.BorderSurface {
        property bool on: false
        property int gap: Commons.Style.space(3)
        property real inner: 0
        anchors.fill: parent
        anchors.margins: -gap
        visible: on
        color: "transparent"
        radius: Look.outerRadius(inner, gap)
        borderSpec: Commons.Border.controlSpec("focus", Commons.Color.foreground, Commons.Color.accent)
    }

    // ---- SV square
    Item {
        id: square
        Layout.fillWidth: true
        Layout.preferredHeight: Commons.Style.space(root.compact ? 110 : 124)
        Accessible.role: Accessible.Slider
        Accessible.name: "Saturation " + Math.round(root.s * 100) + " %, brightness " + Math.round(root.v * 100) + " %"

        Rectangle {
            id: sv
            anchors.fill: parent
            radius: Look.cardRadius(Commons.Style.cornerRadius, Commons.Style.space(8))
            color: "#" + LedColor.hsvToHex(root.h, 1, 1)
            Rectangle {
                anchors.fill: parent
                radius: parent.radius
                gradient: Gradient {
                    orientation: Gradient.Horizontal
                    GradientStop { position: 0; color: "#ffffffff" }
                    GradientStop { position: 1; color: "#00ffffff" }
                }
            }
            Rectangle {
                anchors.fill: parent
                radius: parent.radius
                gradient: Gradient {
                    GradientStop { position: 0; color: "#00000000" }
                    GradientStop { position: 1; color: "#ff000000" }
                }
            }
            Rectangle {
                anchors.fill: parent
                radius: parent.radius
                color: "transparent"
                border.width: 1
                border.color: Commons.Style.normalBorderColor
            }
        }
        Rectangle {
            readonly property int d: Commons.Style.space(14)
            x: Math.round(root.s * (square.width - 1) - d / 2)
            y: Math.round((1 - root.v) * (square.height - 1) - d / 2)
            width: d
            height: d
            radius: d / 2
            color: "transparent"
            border.width: Math.max(1, Commons.Style.space(2))
            border.color: "#ffffff"
            Rectangle {
                anchors.fill: parent
                anchors.margins: -1
                radius: width / 2
                color: "transparent"
                border.width: 1
                border.color: "#000000"
            }
        }
        PartRing { inner: sv.radius; on: root.keyFocus && root.part === 0 }
        MouseArea {
            anchors.fill: parent
            cursorShape: Qt.CrossCursor
            function at(mx, my) { root.part = 0; root.setSV(mx / Math.max(1, width - 1), 1 - my / Math.max(1, height - 1)) }
            onPressed: function(mouse) { root.keyFocus = false; at(mouse.x, mouse.y) }
            onPositionChanged: function(mouse) { if (pressed) at(mouse.x, mouse.y) }
        }
    }

    // ---- hue strip
    Item {
        id: hue
        Layout.fillWidth: true
        Layout.preferredHeight: Commons.Style.space(14)
        Accessible.role: Accessible.Slider
        Accessible.name: "Hue " + Math.round(root.h) + " degrees"

        Rectangle {
            id: hueTrack
            anchors.fill: parent
            radius: height / 2
            border.width: 1
            border.color: Commons.Style.normalBorderColor
            gradient: Gradient {
                orientation: Gradient.Horizontal
                GradientStop { position: 0 / 6; color: "#ff0000" }
                GradientStop { position: 1 / 6; color: "#ffff00" }
                GradientStop { position: 2 / 6; color: "#00ff00" }
                GradientStop { position: 3 / 6; color: "#00ffff" }
                GradientStop { position: 4 / 6; color: "#0000ff" }
                GradientStop { position: 5 / 6; color: "#ff00ff" }
                GradientStop { position: 6 / 6; color: "#ff0000" }
            }
        }
        Rectangle {
            readonly property int d: Commons.Style.space(16)
            x: Math.round(root.h / 360 * (hue.width - 1) - d / 2)
            y: Math.round((hue.height - d) / 2)
            width: d
            height: d
            radius: d / 2
            color: "#" + LedColor.hsvToHex(root.h, 1, 1)
            border.width: Math.max(1, Commons.Style.space(2))
            border.color: "#ffffff"
            Rectangle {
                anchors.fill: parent
                anchors.margins: -1
                radius: width / 2
                color: "transparent"
                border.width: 1
                border.color: "#000000"
            }
        }
        PartRing { gap: Commons.Style.space(4); inner: hueTrack.radius; on: root.keyFocus && root.part === 1 }
        MouseArea {
            anchors.fill: parent
            anchors.topMargin: -Commons.Style.space(4)
            anchors.bottomMargin: -Commons.Style.space(4)
            cursorShape: Qt.PointingHandCursor
            function at(mx) { root.part = 1; root.setHue(mx / Math.max(1, width - 1) * 360) }
            onPressed: function(mouse) { root.keyFocus = false; at(mouse.x) }
            onPositionChanged: function(mouse) { if (pressed) at(mouse.x) }
        }
    }

    // ---- hex input & rollback chip
    RowLayout {
        Layout.fillWidth: true
        spacing: Commons.Style.space(8)
        Label { text: "#"; tone: "muted"; wrapMode: Text.NoWrap; Layout.alignment: Qt.AlignVCenter }
        Ui.TextField {
            id: hexField
            Layout.preferredWidth: Commons.Style.space(96)
            Layout.alignment: Qt.AlignVCenter
            hasCursor: root.keyFocus && root.part === 2
            maximumLength: 7
            inputMethodHints: Qt.ImhNoPredictiveText
            validator: RegularExpressionValidator { regularExpression: /^#?[0-9a-fA-F]{0,6}$/ }
            Accessible.name: "Hex colour"
            onActiveFocusChanged: if (activeFocus) root.part = 2
            onAccepted: {
                const n = LedColor.norm(text)
                if (n) { root.pickHex(n); root.escapeRequested() }
            }
            Keys.onEscapePressed: function(event) {
                text = LedColor.norm(root.hex)
                root.escapeRequested()
                event.accepted = true
            }
            Keys.onTabPressed: function(event) { root.focusPart(3); event.accepted = true }
            Keys.onBacktabPressed: function(event) { root.focusPart(1); event.accepted = true }
        }
        Item { Layout.fillWidth: true }
        Label {
            visible: root.changed
            text: "Was"
            tone: "muted"
            font.pixelSize: Commons.Style.font.bodySmall
            wrapMode: Text.NoWrap
            Layout.alignment: Qt.AlignVCenter
        }
        Swatch {
            visible: root.changed
            size: Commons.Style.space(22)
            hex: root.original
            tooltipText: "Back to the colour it had"
            Layout.alignment: Qt.AlignVCenter
            onClicked: root.pickHex(root.original)
        }
    }

    // ---- cleanly separated preset groups (zero wrap-indent bugs)
    ColumnLayout {
        Layout.fillWidth: true
        visible: root.presetGroups.length > 0
        spacing: Commons.Style.space(6)
        Repeater {
            model: root.presetGroups
            ColumnLayout {
                id: grp
                required property var modelData
                Layout.fillWidth: true
                spacing: Commons.Style.space(3)
                Label {
                    text: String(grp.modelData.title || "")
                    tone: "muted"
                    font.pixelSize: Commons.Style.font.bodySmall
                    wrapMode: Text.NoWrap
                }
                Flow {
                    Layout.fillWidth: true
                    spacing: Commons.Style.space(4)
                    Repeater {
                        model: grp.modelData.items
                        Swatch {
                            id: chip
                            required property var modelData
                            size: Commons.Style.space(22)
                            hex: modelData.hex
                            tooltipText: modelData.tip
                            selected: LedColor.norm(root.hex) === modelData.hex
                            hasCursor: root.keyFocus && root.part === 3 && root.presetIndex === modelData.flatIndex
                            onClicked: { root.part = 3; root.presetIndex = modelData.flatIndex; root.pickHex(modelData.hex) }
                        }
                    }
                }
            }
        }
    }

    CalibrationHint {
        Layout.fillWidth: true
        visible: !root.compact && shown
        hex: LedColor.norm(root.hex)
        shows: root.shows
        hints: root.hints
        onUseColour: function(c) { root.pickHex(c) }
    }
}
