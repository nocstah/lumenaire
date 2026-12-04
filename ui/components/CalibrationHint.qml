pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import qs.Commons as Commons
import qs.Ui as Ui
import "../../js/Format.js" as Format
import "../../js/Icons.js" as Icons
import "../../js/Look.js" as Look

// Compact LED fidelity note under the colour picker: shows actual LED output
// when calibration shifts a hue ("On the LEDs ■ → ■") and at most one warning
// with a one-click nearest-vivid fix button.
ColumnLayout {
    id: root
    property string hex: ""
    property string shows: ""
    property var hints: []
    signal useColour(string hex)

    readonly property bool corrected: shows !== "" && shows !== hex
    readonly property var warn: (hints || []).find(h => h && h.level === "warn") || null
    readonly property string warnText: warn ? (Format.ledHintShort(warn.code) || String(warn.text || "")) : ""
    readonly property string fix: warn && warn.fix && warn.fix !== hex ? String(warn.fix) : ""
    readonly property bool shown: corrected || warn !== null
    spacing: Commons.Style.space(8)

    component Chip: Rectangle {
        property string hex: ""
        implicitWidth: Commons.Style.space(14)
        implicitHeight: Commons.Style.space(14)
        radius: Look.cappedRadius(Commons.Style.cornerRadius, width / 4)
        color: "#" + (hex || "000000")
        border.width: 1
        border.color: Commons.Style.normalBorderColor
    }

    RowLayout {
        Layout.fillWidth: true
        visible: root.corrected
        spacing: Commons.Style.space(4)
        Label { text: "On the LEDs"; tone: "muted"; font.pixelSize: Commons.Style.font.bodySmall; wrapMode: Text.NoWrap; Layout.alignment: Qt.AlignVCenter }
        Chip { hex: root.hex; Layout.alignment: Qt.AlignVCenter; Layout.leftMargin: Commons.Style.space(2) }
        Label { text: "→"; tone: "muted"; font.pixelSize: Commons.Style.font.bodySmall; wrapMode: Text.NoWrap; Layout.alignment: Qt.AlignVCenter }
        Chip { hex: root.shows; Layout.alignment: Qt.AlignVCenter }
        Item { Layout.fillWidth: true }
    }

    RowLayout {
        Layout.fillWidth: true
        visible: root.warn !== null
        spacing: Commons.Style.space(8)
        Label {
            text: Icons.ALERT
            tone: "accent"
            font.pixelSize: Commons.Style.font.body
            wrapMode: Text.NoWrap
            Layout.alignment: Qt.AlignVCenter
            Accessible.ignored: true
        }
        Label {
            Layout.fillWidth: true
            Layout.alignment: Qt.AlignVCenter
            text: root.warnText
            font.pixelSize: Commons.Style.font.bodySmall
        }
        Ui.BorderSurface {
            id: fixButton
            visible: root.fix !== ""
            readonly property bool hot: fixMouse.containsMouse
            implicitWidth: fixRow.implicitWidth + Commons.Style.space(8) * 2
            implicitHeight: fixRow.implicitHeight + Commons.Style.space(4) * 2
            radius: Commons.Style.cornerRadius
            color: hot ? Commons.Style.hoverFillFor(Commons.Color.popups.text, Commons.Color.accent) : "transparent"
            borderSpec: Commons.Border.controlSpec(hot ? "hover-cursor" : "normal", Commons.Color.popups.text, Commons.Color.accent)
            Behavior on color { ColorAnimation { duration: Commons.Style.duration(90) } }
            Layout.alignment: Qt.AlignVCenter
            Accessible.role: Accessible.Button
            Accessible.name: "Use " + root.fix
            Accessible.onPressAction: root.useColour(root.fix)

            RowLayout {
                id: fixRow
                anchors.centerIn: parent
                spacing: Commons.Style.space(4)
                Chip { hex: root.fix; Layout.alignment: Qt.AlignVCenter }
                Label { text: "Use"; font.pixelSize: Commons.Style.font.bodySmall; wrapMode: Text.NoWrap; Layout.alignment: Qt.AlignVCenter }
            }
            MouseArea { id: fixMouse; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: root.useColour(root.fix) }
            Ui.PanelToolTip { visible: fixMouse.containsMouse; text: "Use #" + root.fix + ", the nearest colour that looks right on LEDs" }
        }
    }
}
