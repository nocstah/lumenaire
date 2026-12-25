pragma ComponentBehavior: Bound
import QtQuick
import qs.Commons as Commons
import qs.Ui as Ui
import "../../js/Look.js" as Look

// Pill-style segmented selector in a Flow so narrow panels wrap cleanly.
// options: [{value, label, icon, tooltip}].
Flow {
    id: root
    property var options: []
    property string value: ""
    property int cursorIndex: -1
    property real fontSize: Commons.Style.font.bodySmall
    property bool pill: true
    signal changed(string value)

    spacing: Commons.Style.space(5)

    Repeater {
        model: root.options
        Ui.BorderSurface {
            id: chip
            required property var modelData
            required property int index
            readonly property string val: String(modelData.value)
            readonly property string lbl: String(modelData.label || "")
            readonly property string ico: String(modelData.icon || "")
            readonly property string tip: String(modelData.tooltip || "")
            readonly property bool selected: val === root.value
            readonly property bool hasCursor: root.cursorIndex === index
            readonly property bool hot: chipMouse.containsMouse || hasCursor
            readonly property color onAccent: Look.onFill(Commons.Color.accent, Commons.Color.background, Commons.Color.foreground)

            implicitWidth: chipRow.implicitWidth + Commons.Style.space(lbl === "" ? 14 : 20)
            implicitHeight: Math.max(Commons.Style.space(26), chipRow.implicitHeight + Commons.Style.space(8))
            radius: root.pill ? Look.pillRadius(height) : Look.controlRadius(Commons.Style.cornerRadius, Commons.Style.space(6))
            color: selected
                ? (chipMouse.pressed ? Qt.tint(Commons.Color.accent, Qt.rgba(onAccent.r, onAccent.g, onAccent.b, 0.22)) : Commons.Color.accent)
                : hot ? Look.surfaceHoverFill(Commons.Color.popups.text, Commons.Color.popups.background)
                : Look.pillFill(Commons.Color.popups.text, Commons.Color.popups.background)
            // The cursor on the chosen chip: an edge in the text's colour, as the
            // accent one would sink into its fill.
            borderSpec: selected
                ? (hasCursor ? Commons.Border.flat(Commons.Color.popups.text, 2) : Commons.Border.none())
                : Commons.Border.flat(
                    hasCursor ? Commons.Style.focusBorderFor(Commons.Color.popups.text, Commons.Color.accent)
                    : hot ? Look.strongBorder(Commons.Color.popups.text, Commons.Color.popups.background)
                    : Look.hairline(Commons.Color.popups.text, Commons.Color.popups.background), 1)
            Behavior on color { ColorAnimation { duration: Commons.Style.duration(120) } }

            Accessible.role: Accessible.RadioButton
            Accessible.name: lbl || tip
            Accessible.checkable: true
            Accessible.checked: selected
            Accessible.onPressAction: root.changed(val)

            Row {
                id: chipRow
                anchors.centerIn: parent
                spacing: Commons.Style.space(5)
                Text {
                    visible: chip.ico !== ""
                    text: chip.ico
                    textFormat: Text.PlainText
                    color: chip.selected ? chip.onAccent : Commons.Color.popups.text
                    font.family: Commons.Style.fontFamily
                    font.pixelSize: Commons.Style.font.title
                    anchors.verticalCenter: parent.verticalCenter
                }
                Text {
                    visible: chip.lbl !== ""
                    text: chip.lbl
                    textFormat: Text.PlainText
                    color: chip.selected ? chip.onAccent : Commons.Color.popups.text
                    font.family: Commons.Style.fontFamily
                    font.pixelSize: root.fontSize
                    font.bold: chip.selected
                    anchors.verticalCenter: parent.verticalCenter
                }
            }

            MouseArea {
                id: chipMouse
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onClicked: root.changed(chip.val)
            }

            Ui.PanelToolTip {
                visible: chip.tip !== "" && chipMouse.containsMouse
                text: chip.tip
            }
        }
    }
}
