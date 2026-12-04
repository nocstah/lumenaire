pragma ComponentBehavior: Bound
import QtQuick
import qs.Commons as Commons
import qs.Ui as Ui

// Single live telemetry reading inside the grouped telemetry strip: muted
// caption over a crisp tabular number and baseline-aligned unit.
Item {
    id: root
    property string caption: ""
    property string value: ""
    property string unit: ""
    property string level: "fresh"           // fresh | hot | missing
    property string tooltipText: ""
    readonly property bool hasValue: level !== "missing" && value !== "" && value !== "—"

    implicitWidth: Math.max(capRow.implicitWidth, line.implicitWidth)
    implicitHeight: capRow.implicitHeight + Commons.Style.space(2) + line.implicitHeight
    Accessible.role: Accessible.StaticText
    Accessible.name: caption + " " + (hasValue ? value + " " + unit : "not available")

    Row {
        id: capRow
        width: parent.width
        spacing: Commons.Style.space(4)
        Rectangle {
            visible: root.hasValue && root.level === "hot"
            width: Commons.Style.space(6)
            height: width
            radius: width / 2
            anchors.verticalCenter: parent.verticalCenter
            color: Commons.Color.urgent
        }
        Label {
            width: parent.width - (root.hasValue && root.level === "hot" ? Commons.Style.space(10) : 0)
            text: root.caption
            tone: root.level === "hot" ? "urgent" : "muted"
            font.pixelSize: Commons.Style.font.bodySmall
            wrapMode: Text.NoWrap
            elide: Text.ElideRight
            Accessible.ignored: true
        }
    }

    Row {
        id: line
        y: capRow.implicitHeight + Commons.Style.space(2)
        spacing: Commons.Style.space(3)
        Label {
            id: number
            text: root.hasValue ? root.value : "—"
            tone: !root.hasValue ? "muted" : root.level === "hot" ? "urgent" : "text"
            font.pixelSize: Commons.Style.font.subtitle
            font.bold: true
            wrapMode: Text.NoWrap
            Accessible.ignored: true
        }
        Label {
            anchors.baseline: number.baseline
            visible: root.hasValue && root.unit !== ""
            text: root.unit
            tone: root.level === "hot" ? "urgent" : "muted"
            font.pixelSize: Commons.Style.font.bodySmall
            wrapMode: Text.NoWrap
            Accessible.ignored: true
        }
    }

    MouseArea {
        id: mouse
        anchors.fill: parent
        hoverEnabled: true
        acceptedButtons: Qt.NoButton
    }
    Ui.PanelToolTip {
        visible: mouse.containsMouse && root.tooltipText !== ""
        text: root.tooltipText
    }
}
