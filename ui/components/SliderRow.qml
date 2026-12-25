pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import qs.Commons as Commons
import qs.Ui as Ui

// Unified slider row: caption + tabular readout + optional Reset TextLink over
// a Ui.CursorSurface wrapping Ui.PanelSlider. Passes a real QtObject `bar`
// theme adapter so the slider knob border matches light and dark popup surfaces
// instead of falling back to Ui.PanelSlider's dark "#101315" default.
ColumnLayout {
    id: root
    property string label: ""
    property string valueText: ""
    property string tooltipText: ""          // what it does, a hover away from its label
    property real value: 0
    property real minimum: 0
    property real maximum: 100
    property real step: 1
    property bool integer: true
    property bool hasCursor: false
    property bool showReset: false
    property string resetText: "Reset"
    property string resetTooltip: ""
    property int tickCount: 0
    property string accessibleName: label
    signal moved(real val)
    signal released(real val)
    signal resetClicked()

    readonly property alias liveValue: slider.liveValue
    readonly property alias dragging: slider.dragging

    spacing: Commons.Style.space(4)
    Layout.fillWidth: true

    QtObject {
        id: sliderTheme
        readonly property color background: Commons.Color.popups.background
        readonly property color foreground: Commons.Color.popups.text
    }

    RowLayout {
        Layout.fillWidth: true
        spacing: Commons.Style.space(8)
        visible: root.label !== "" || root.valueText !== "" || root.showReset

        Label {
            text: root.label
            tone: "muted"
            font.pixelSize: Commons.Style.font.bodySmall
            wrapMode: Text.NoWrap
            Layout.alignment: Qt.AlignVCenter
            HoverHandler { id: labelHover }
            Ui.PanelToolTip { visible: labelHover.hovered && root.tooltipText !== ""; text: root.tooltipText }
        }
        Label {
            text: root.valueText
            font.pixelSize: Commons.Style.font.bodySmall
            wrapMode: Text.NoWrap
            Layout.alignment: Qt.AlignVCenter
        }
        Item { Layout.fillWidth: true }
        TextLink {
            visible: root.showReset
            text: root.resetText
            tooltipText: root.resetTooltip
            Layout.alignment: Qt.AlignVCenter
            onClicked: root.resetClicked()
        }
    }

    Ui.CursorSurface {
        Layout.fillWidth: true
        implicitHeight: slider.implicitHeight + Commons.Style.space(4)
        hasCursor: root.hasCursor

        Ui.PanelSlider {
            id: slider
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            anchors.leftMargin: Commons.Style.space(4)
            anchors.rightMargin: Commons.Style.space(4)
            bar: sliderTheme
            minimum: root.minimum
            maximum: root.maximum
            step: root.step
            integer: root.integer
            value: root.value
            tickCount: root.tickCount
            fillColor: Commons.Color.accent
            knobColor: Commons.Color.accent
            trackColor: Commons.Style.selectedFillFor(Commons.Color.popups.text, Commons.Color.accent)
            tickColor: Commons.Color.popups.background
            Accessible.role: Accessible.Slider
            Accessible.name: root.accessibleName + (root.valueText ? " " + root.valueText : "")
            onMoved: function(v) { root.moved(v) }
            onReleased: function(v) { root.released(v) }
        }
    }
}
