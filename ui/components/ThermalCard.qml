pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import qs.Commons as Commons
import qs.Ui as Ui
import "../../js/Format.js" as Format
import "../../js/Icons.js" as Icons
import "../../js/Look.js" as Look

// Visual Thermal & Cooling telemetry card: shows animated thermal progress bars
// for Coolant, CPU, and GPU (with warning threshold markers and heat color
// ramp) plus compact Pump and Fans RPM telemetry pills.
SurfaceCard {
    id: root
    property var service: null
    property var settings: ({})
    property bool hasPump: true
    property bool hasLianli: true
    property bool hasCpu: true
    property bool hasGpu: true
    property bool compact: false

    readonly property real coolantWarn: Number(settings.coolantWarn) || 40

    readonly property var tempRows: {
        const sv = root.service
        const out = []
        if (!sv) return out
        if (root.hasPump) {
            const c = sv.coolantC, age = sv.coolantAgeS
            const stale = c !== null && c !== undefined && (sv.coolantStale === true || Number(age) > 15)
            const ok = c !== null && c !== undefined && !stale
            const warn = root.coolantWarn
            const lo = 20, hi = Math.max(warn + 10, 50)
            const ratio = ok ? Math.max(0.06, Math.min(1, (Number(c) - lo) / (hi - lo))) : 0
            const warnMark = Math.max(0.1, Math.min(0.95, (warn - lo) / (hi - lo)))
            const hot = ok && Number(c) >= warn
            out.push({
                glyph: Icons.THERMOMETER, label: "Coolant",
                value: ok ? Format.fixed(c, 1) + " °C" : "—",
                sub: "", ok: ok, ratio: ratio, warnMark: warnMark, hot: hot,
                tip: stale ? "No fresh reading (last was " + Format.tempC(c, 1) + ", " + Format.ago(age) + ")"
                    : !ok ? "No coolant reading" : hot ? "At or over your " + warn + " °C warning" : "Coolant temperature"
            })
        }
        if (root.hasCpu) {
            const c = sv.cpuC
            const ok = c !== null && c !== undefined
            const alertTh = sv.alert && sv.alert.cpu && sv.alert.cpu.enabled ? Number(sv.alert.cpu.threshold) : 90
            const hot = ok && !!sv.alert && Format.overAlert(c, sv.alert.cpu)
            const ratio = ok ? Math.max(0.06, Math.min(1, (Number(c) - 25) / 70)) : 0
            out.push({
                glyph: Icons.CPU, label: "CPU",
                value: ok ? Format.fixed(c, 0) + " °C" : "—",
                sub: "", ok: ok, ratio: ratio, warnMark: 0, hot: hot,
                tip: !ok ? "No CPU reading" : "CPU temperature" + (hot ? ", over its " + Format.tempC(alertTh, 0) + " heat alert" : "")
            })
        }
        if (root.settings.showGpu !== false && root.hasGpu) {
            const c = sv.gpuC
            const ok = c !== null && c !== undefined
            const hot = ok && !!sv.alert && Format.overAlert(c, sv.alert.gpu)
            const ratio = ok ? Math.max(0.06, Math.min(1, (Number(c) - 25) / 70)) : 0
            const subBits = []
            if (sv.gpuUtil !== null && sv.gpuUtil !== undefined) subBits.push(Math.round(sv.gpuUtil) + "%")
            if (sv.gpuW !== null && sv.gpuW !== undefined) subBits.push(Format.fixed(sv.gpuW, 0) + "W")
            const tipBits = ["GPU " + Format.tempC(c, 0)]
            if (sv.gpuUtil !== null && sv.gpuUtil !== undefined) tipBits.push(Math.round(sv.gpuUtil) + " % load")
            if (sv.gpuW !== null && sv.gpuW !== undefined) tipBits.push(Format.fixed(sv.gpuW, 0) + " W")
            out.push({
                glyph: Icons.GPU, label: "GPU",
                value: ok ? Format.fixed(c, 0) + " °C" : "—",
                sub: subBits.join(" · "), ok: ok, ratio: ratio, warnMark: 0, hot: hot,
                tip: !ok ? "No GPU reading" : tipBits.join(" · ") + (hot ? "\nOver its " + Format.tempC(sv.alert.gpu.threshold, 0) + " heat alert" : "")
            })
        }
        return out
    }

    readonly property var rpmTiles: {
        const sv = root.service
        const out = []
        if (!sv) return out
        if (root.hasPump) {
            const rpm = sv.pumpRpm
            out.push({
                glyph: Icons.PUMP, label: "Pump",
                value: rpm === null || rpm === undefined ? "—" : Format.group(rpm),
                unit: "RPM", ok: rpm !== null && rpm !== undefined,
                tip: rpm === null || rpm === undefined ? "No pump reading" : "Pump speed " + Format.rpm(rpm)
            })
        }
        if (root.hasLianli) {
            const fans = sv.fans || []
            const avg = Format.fanAverage(fans)
            out.push({
                glyph: Icons.FAN, label: "Fans",
                value: avg === null ? "—" : Format.group(avg),
                unit: "RPM", ok: avg !== null,
                tip: fans.length ? "Average of every fan\n" + fans.map(f => f.label + ": " + (f.rpms || []).map(n => Format.group(n)).join(" · ") + " RPM").join("\n")
                                 : "No fan reading"
            })
        }
        return out
    }

    readonly property bool anyHot: tempRows.some(r => r.hot)
    readonly property bool anyOk: tempRows.some(r => r.ok) || rpmTiles.some(r => r.ok)
    readonly property bool hasContent: tempRows.length > 0 || rpmTiles.length > 0

    visible: hasContent
    urgent: anyHot
    implicitHeight: col.implicitHeight + Commons.Style.space(10) * 2

    ColumnLayout {
        id: col
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.top: parent.top
        anchors.margins: Commons.Style.space(10)
        spacing: Commons.Style.space(8)

        // Card header + health badge
        RowLayout {
            Layout.fillWidth: true
            spacing: Commons.Style.space(6)
            Label {
                text: "Thermals"
                font.bold: true
                font.pixelSize: Commons.Style.font.bodySmall
                tone: "muted"
                wrapMode: Text.NoWrap
                Layout.fillWidth: true
            }
            Rectangle {
                visible: root.anyOk
                implicitWidth: pillLbl.implicitWidth + Commons.Style.space(10)
                implicitHeight: Commons.Style.space(18)
                radius: Look.pillRadius(height)
                color: root.anyHot
                    ? Look.urgentSurface(Commons.Color.urgent, Commons.Color.popups.background)
                    : Look.accentSurface(Commons.Color.accent, Commons.Color.popups.background)
                border.width: 1
                border.color: root.anyHot ? Look.urgentBorder(Commons.Color.urgent, 0.45) : Look.accentBorder(Commons.Color.accent, 0.35)
                Label {
                    id: pillLbl
                    anchors.centerIn: parent
                    text: root.anyHot ? "Warm" : "Nominal"
                    tone: root.anyHot ? "urgent" : "accent"
                    font.pixelSize: Math.max(9, Commons.Style.font.bodySmall - 1)
                    font.bold: true
                    wrapMode: Text.NoWrap
                }
            }
        }

        // Thermal gauge bars
        ColumnLayout {
            Layout.fillWidth: true
            visible: root.tempRows.length > 0
            spacing: Commons.Style.space(7)

            Repeater {
                model: root.tempRows
                Item {
                    id: tRow
                    required property var modelData
                    Layout.fillWidth: true
                    implicitHeight: tCol.implicitHeight

                    readonly property color fillCol: !modelData.ok
                        ? Look.hairline(Commons.Color.popups.text)
                        : modelData.hot ? Commons.Color.urgent
                        : Look.heatColor(modelData.ratio, Commons.Color.accent, Commons.Color.urgent)

                    ColumnLayout {
                        id: tCol
                        anchors.left: parent.left
                        anchors.right: parent.right
                        spacing: Commons.Style.space(3)

                        RowLayout {
                            Layout.fillWidth: true
                            spacing: Commons.Style.space(5)
                            Label {
                                text: tRow.modelData.glyph
                                tone: tRow.modelData.hot ? "urgent" : "muted"
                                font.pixelSize: Commons.Style.font.bodySmall
                                wrapMode: Text.NoWrap
                                Accessible.ignored: true
                            }
                            Label {
                                text: tRow.modelData.label
                                font.pixelSize: Commons.Style.font.bodySmall
                                wrapMode: Text.NoWrap
                            }
                            Label {
                                visible: tRow.modelData.sub !== ""
                                text: tRow.modelData.sub
                                tone: "muted"
                                font.pixelSize: Math.max(9, Commons.Style.font.bodySmall - 1)
                                wrapMode: Text.NoWrap
                                elide: Text.ElideRight
                                Layout.fillWidth: true
                            }
                            Item { visible: tRow.modelData.sub === ""; Layout.fillWidth: true }
                            Label {
                                text: tRow.modelData.value
                                tone: !tRow.modelData.ok ? "muted" : tRow.modelData.hot ? "urgent" : "text"
                                font.bold: tRow.modelData.ok
                                font.pixelSize: Commons.Style.font.bodySmall
                                wrapMode: Text.NoWrap
                            }
                        }

                        // Gauge track
                        Rectangle {
                            id: track
                            Layout.fillWidth: true
                            height: Commons.Style.space(5)
                            radius: height / 2
                            color: Look.hairline(Commons.Color.popups.text, 0.14)
                            clip: true

                            Rectangle {
                                visible: tRow.modelData.ok
                                width: Math.max(height, Math.round(track.width * tRow.modelData.ratio))
                                height: track.height
                                radius: track.radius
                                color: tRow.fillCol
                                Behavior on width { NumberAnimation { duration: Commons.Style.duration(220); easing.type: Easing.OutCubic } }
                                Behavior on color { ColorAnimation { duration: Commons.Style.duration(160) } }
                            }

                            // Coolant warning tick marker
                            Rectangle {
                                visible: tRow.modelData.warnMark > 0
                                x: Math.round(track.width * tRow.modelData.warnMark)
                                width: 1
                                height: track.height
                                color: Look.alpha(Commons.Color.popups.text, 0.45)
                            }
                        }
                    }

                    MouseArea {
                        id: tMouse
                        anchors.fill: parent
                        hoverEnabled: true
                        acceptedButtons: Qt.NoButton
                    }
                    Ui.PanelToolTip {
                        visible: tMouse.containsMouse && tRow.modelData.tip !== ""
                        text: tRow.modelData.tip
                    }
                }
            }
        }

        // Cooling RPM chips (Pump + Fans)
        RowLayout {
            Layout.fillWidth: true
            Layout.topMargin: root.tempRows.length > 0 ? Commons.Style.space(2) : 0
            visible: root.rpmTiles.length > 0
            spacing: Commons.Style.space(6)

            Repeater {
                model: root.rpmTiles
                Rectangle {
                    id: rpmChip
                    required property var modelData
                    Layout.fillWidth: true
                    Layout.preferredWidth: 1
                    implicitHeight: rpmCol.implicitHeight + Commons.Style.space(6) * 2
                    radius: Look.controlRadius(Commons.Style.cornerRadius, Commons.Style.space(7))
                    color: Look.surfaceFill(Commons.Color.popups.text, Commons.Color.popups.background)
                    border.width: 1
                    border.color: Look.hairline(Commons.Color.popups.text, 0.10)

                    ColumnLayout {
                        id: rpmCol
                        anchors.left: parent.left
                        anchors.right: parent.right
                        anchors.verticalCenter: parent.verticalCenter
                        anchors.leftMargin: Commons.Style.space(8)
                        anchors.rightMargin: Commons.Style.space(8)
                        spacing: Commons.Style.space(1)

                        RowLayout {
                            Layout.fillWidth: true
                            spacing: Commons.Style.space(4)
                            Label {
                                text: rpmChip.modelData.glyph
                                tone: "muted"
                                font.pixelSize: Commons.Style.font.bodySmall
                                wrapMode: Text.NoWrap
                                Accessible.ignored: true
                            }
                            Label {
                                text: rpmChip.modelData.label
                                tone: "muted"
                                font.pixelSize: Math.max(9, Commons.Style.font.bodySmall - 1)
                                wrapMode: Text.NoWrap
                                Layout.fillWidth: true
                            }
                        }

                        Row {
                            spacing: Commons.Style.space(3)
                            Label {
                                text: rpmChip.modelData.value
                                tone: rpmChip.modelData.ok ? "text" : "muted"
                                font.bold: rpmChip.modelData.ok
                                font.pixelSize: Commons.Style.font.body
                                wrapMode: Text.NoWrap
                            }
                            Label {
                                visible: rpmChip.modelData.ok
                                text: rpmChip.modelData.unit
                                tone: "muted"
                                font.pixelSize: Math.max(9, Commons.Style.font.bodySmall - 2)
                                anchors.baseline: parent.children[0].baseline
                                wrapMode: Text.NoWrap
                            }
                        }
                    }

                    MouseArea {
                        id: rMouse
                        anchors.fill: parent
                        hoverEnabled: true
                        acceptedButtons: Qt.NoButton
                    }
                    Ui.PanelToolTip {
                        visible: rMouse.containsMouse && rpmChip.modelData.tip !== ""
                        text: rpmChip.modelData.tip
                    }
                }
            }
        }
    }
}
