pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import qs.Commons as Commons
import qs.Ui as Ui
import "../../js/Format.js" as Format
import "../../js/Icons.js" as Icons
import "../../js/Look.js" as Look

// Visual Thermal & Cooling telemetry card: uses persistent static rows and RPM
// chips (never recreating Repeater delegates on sensor polls) so thermal bars
// update smoothly in place with zero blinking or reload flicker.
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
    readonly property bool showGpu: settings.showGpu !== false && hasGpu

    // ---- Coolant derived values -------------------------------------------
    readonly property var rawCoolant: service ? service.coolantC : null
    readonly property var coolantAge: service ? service.coolantAgeS : null
    readonly property bool coolantStale: rawCoolant !== null && rawCoolant !== undefined
        && (service.coolantStale === true || Number(coolantAge) > 15)
    readonly property bool coolantOk: rawCoolant !== null && rawCoolant !== undefined && !coolantStale
    readonly property real coolantHi: Math.max(coolantWarn + 10, 50)
    readonly property real coolantRatio: coolantOk ? Math.max(0.06, Math.min(1, (Number(rawCoolant) - 20) / (coolantHi - 20))) : 0
    readonly property real coolantWarnMark: Math.max(0.1, Math.min(0.95, (coolantWarn - 20) / (coolantHi - 20)))
    readonly property bool coolantHot: coolantOk && Number(rawCoolant) >= coolantWarn
    readonly property string coolantTip: coolantStale
        ? "No fresh reading (last was " + Format.tempC(rawCoolant, 1) + ", " + Format.ago(coolantAge) + ")"
        : !coolantOk ? "No coolant reading"
        : coolantHot ? "At or over your " + coolantWarn + " °C warning"
        : "Coolant temperature"

    // ---- CPU derived values -----------------------------------------------
    readonly property var rawCpu: service ? service.cpuC : null
    readonly property bool cpuOk: rawCpu !== null && rawCpu !== undefined
    readonly property real cpuRatio: cpuOk ? Math.max(0.06, Math.min(1, (Number(rawCpu) - 25) / 70)) : 0
    readonly property bool cpuHot: cpuOk && !!service && !!service.alert && Format.overAlert(rawCpu, service.alert.cpu)
    readonly property real cpuAlertTh: service && service.alert && service.alert.cpu ? Number(service.alert.cpu.threshold) : 90
    readonly property string cpuTip: !cpuOk ? "No CPU reading"
        : "CPU temperature" + (cpuHot ? ", over its " + Format.tempC(cpuAlertTh, 0) + " heat alert" : "")

    // ---- GPU derived values -----------------------------------------------
    readonly property var rawGpu: service ? service.gpuC : null
    readonly property bool gpuOk: rawGpu !== null && rawGpu !== undefined
    readonly property real gpuRatio: gpuOk ? Math.max(0.06, Math.min(1, (Number(rawGpu) - 25) / 70)) : 0
    readonly property bool gpuHot: gpuOk && !!service && !!service.alert && Format.overAlert(rawGpu, service.alert.gpu)
    readonly property string gpuSub: {
        if (!service) return ""
        const bits = []
        if (service.gpuUtil !== null && service.gpuUtil !== undefined) bits.push(Math.round(service.gpuUtil) + "%")
        if (service.gpuW !== null && service.gpuW !== undefined) bits.push(Format.fixed(service.gpuW, 0) + "W")
        return bits.join(" · ")
    }
    readonly property string gpuTip: {
        if (!gpuOk || !service) return "No GPU reading"
        const bits = ["GPU " + Format.tempC(rawGpu, 0)]
        if (service.gpuUtil !== null && service.gpuUtil !== undefined) bits.push(Math.round(service.gpuUtil) + " % load")
        if (service.gpuW !== null && service.gpuW !== undefined) bits.push(Format.fixed(service.gpuW, 0) + " W")
        return bits.join(" · ") + (gpuHot ? "\nOver its " + Format.tempC(service.alert.gpu.threshold, 0) + " heat alert" : "")
    }

    // ---- Pump & Fans RPM derived values -----------------------------------
    readonly property var rawPumpRpm: service ? service.pumpRpm : null
    readonly property bool pumpOk: rawPumpRpm !== null && rawPumpRpm !== undefined
    readonly property string pumpTip: !pumpOk ? "No pump reading" : "Pump speed " + Format.rpm(rawPumpRpm)

    readonly property var fanList: service && service.fans ? service.fans : []
    readonly property var fanAvg: Format.fanAverage(fanList)
    readonly property bool fansOk: fanAvg !== null
    readonly property string fansTip: fanList.length
        ? "Average of every fan\n" + fanList.map(f => f.label + ": " + (f.rpms || []).map(n => Format.group(n)).join(" · ") + " RPM").join("\n")
        : "No fan reading"

    readonly property bool anyTempVisible: !!service && (hasPump || hasCpu || showGpu)
    readonly property bool anyRpmVisible: !!service && (hasPump || hasLianli)
    readonly property bool anyHot: (hasPump && coolantHot) || (hasCpu && cpuHot) || (showGpu && gpuHot)
    readonly property bool anyOk: (hasPump && (coolantOk || pumpOk)) || (hasCpu && cpuOk) || (showGpu && gpuOk) || (hasLianli && fansOk)
    readonly property bool hasContent: anyTempVisible || anyRpmVisible

    visible: hasContent
    urgent: anyHot
    implicitHeight: col.implicitHeight + Commons.Style.space(10) * 2

    component ThermalRow: Item {
        id: tRow
        property string glyph: ""
        property string label: ""
        property string value: "—"
        property string sub: ""
        property bool ok: false
        property real ratio: 0
        property real warnMark: 0
        property bool hot: false
        property string tip: ""

        Layout.fillWidth: true
        implicitHeight: tCol.implicitHeight

        readonly property color fillCol: !ok
            ? Look.hairline(Commons.Color.popups.text)
            : hot ? Commons.Color.urgent
            : Look.heatColor(ratio, Commons.Color.accent, Commons.Color.urgent)

        ColumnLayout {
            id: tCol
            anchors.left: parent.left
            anchors.right: parent.right
            spacing: Commons.Style.space(3)

            RowLayout {
                Layout.fillWidth: true
                spacing: Commons.Style.space(5)
                Label {
                    text: tRow.glyph
                    tone: tRow.hot ? "urgent" : "muted"
                    font.pixelSize: Commons.Style.font.bodySmall
                    wrapMode: Text.NoWrap
                    Accessible.ignored: true
                }
                Label {
                    text: tRow.label
                    font.pixelSize: Commons.Style.font.bodySmall
                    wrapMode: Text.NoWrap
                }
                Label {
                    visible: tRow.sub !== ""
                    text: tRow.sub
                    tone: "muted"
                    font.pixelSize: Math.max(9, Commons.Style.font.bodySmall - 1)
                    wrapMode: Text.NoWrap
                    elide: Text.ElideRight
                    Layout.fillWidth: true
                }
                Item { visible: tRow.sub === ""; Layout.fillWidth: true }
                Label {
                    text: tRow.value
                    tone: !tRow.ok ? "muted" : tRow.hot ? "urgent" : "text"
                    font.bold: tRow.ok
                    font.pixelSize: Commons.Style.font.bodySmall
                    wrapMode: Text.NoWrap
                }
            }

            Rectangle {
                id: track
                Layout.fillWidth: true
                height: Commons.Style.space(5)
                radius: height / 2
                color: Look.hairline(Commons.Color.popups.text, 0.14)
                clip: true

                Rectangle {
                    visible: tRow.ok
                    width: Math.max(height, Math.round(track.width * tRow.ratio))
                    height: track.height
                    radius: track.radius
                    color: tRow.fillCol
                    Behavior on width {
                        enabled: track.width > 0
                        NumberAnimation { duration: Commons.Style.duration(180); easing.type: Easing.OutCubic }
                    }
                    Behavior on color { ColorAnimation { duration: Commons.Style.duration(160) } }
                }

                Rectangle {
                    visible: tRow.warnMark > 0
                    x: Math.round(track.width * tRow.warnMark)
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
            visible: tMouse.containsMouse && tRow.tip !== ""
            text: tRow.tip
        }
    }

    component RpmChip: Rectangle {
        id: rpmChip
        property string glyph: ""
        property string label: ""
        property string value: "—"
        property bool ok: false
        property string tip: ""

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
                    text: rpmChip.glyph
                    tone: "muted"
                    font.pixelSize: Commons.Style.font.bodySmall
                    wrapMode: Text.NoWrap
                    Accessible.ignored: true
                }
                Label {
                    text: rpmChip.label
                    tone: "muted"
                    font.pixelSize: Math.max(9, Commons.Style.font.bodySmall - 1)
                    wrapMode: Text.NoWrap
                    Layout.fillWidth: true
                }
            }

            Row {
                spacing: Commons.Style.space(3)
                Label {
                    id: valLbl
                    text: rpmChip.value
                    tone: rpmChip.ok ? "text" : "muted"
                    font.bold: rpmChip.ok
                    font.pixelSize: Commons.Style.font.body
                    wrapMode: Text.NoWrap
                }
                Label {
                    visible: rpmChip.ok
                    text: "RPM"
                    tone: "muted"
                    font.pixelSize: Math.max(9, Commons.Style.font.bodySmall - 2)
                    anchors.baseline: valLbl.baseline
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
            visible: rMouse.containsMouse && rpmChip.tip !== ""
            text: rpmChip.tip
        }
    }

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

        // Static persistent thermal gauge bars
        ColumnLayout {
            Layout.fillWidth: true
            visible: root.anyTempVisible
            spacing: Commons.Style.space(7)

            ThermalRow {
                visible: !!root.service && root.hasPump
                glyph: Icons.THERMOMETER
                label: "Coolant"
                value: root.coolantOk ? Format.fixed(root.rawCoolant, 1) + " °C" : "—"
                ok: root.coolantOk
                ratio: root.coolantRatio
                warnMark: root.coolantWarnMark
                hot: root.coolantHot
                tip: root.coolantTip
            }
            ThermalRow {
                visible: !!root.service && root.hasCpu
                glyph: Icons.CPU
                label: "CPU"
                value: root.cpuOk ? Format.fixed(root.rawCpu, 0) + " °C" : "—"
                ok: root.cpuOk
                ratio: root.cpuRatio
                hot: root.cpuHot
                tip: root.cpuTip
            }
            ThermalRow {
                visible: !!root.service && root.showGpu
                glyph: Icons.GPU
                label: "GPU"
                value: root.gpuOk ? Format.fixed(root.rawGpu, 0) + " °C" : "—"
                sub: root.gpuSub
                ok: root.gpuOk
                ratio: root.gpuRatio
                hot: root.gpuHot
                tip: root.gpuTip
            }
        }

        // Static persistent cooling RPM chips
        RowLayout {
            Layout.fillWidth: true
            Layout.topMargin: root.anyTempVisible ? Commons.Style.space(2) : 0
            visible: root.anyRpmVisible
            spacing: Commons.Style.space(6)

            RpmChip {
                visible: !!root.service && root.hasPump
                glyph: Icons.PUMP
                label: "Pump"
                value: root.pumpOk ? Format.group(root.rawPumpRpm) : "—"
                ok: root.pumpOk
                tip: root.pumpTip
            }
            RpmChip {
                visible: !!root.service && root.hasLianli
                glyph: Icons.FAN
                label: "Fans"
                value: root.fansOk ? Format.group(root.fanAvg) : "—"
                ok: root.fansOk
                tip: root.fansTip
            }
        }
    }
}
