pragma ComponentBehavior: Bound
import QtQuick
import qs.Commons as Commons
import "../../js/Look.js" as Look

// Sleek hairline progress bar for media prepare jobs (determinate 0..1) and
// running theme applies (indeterminate pulse). Respects Style.reduceMotion.
Item {
    id: root
    property real value: -1          // 0..1 determinate, < 0 indeterminate
    property bool active: true
    property bool urgent: false
    property int barHeight: Math.max(2, Commons.Style.space(3))

    readonly property bool determinate: value >= 0
    readonly property real clamped: Math.max(0, Math.min(1, value))
    readonly property color fillTone: urgent ? Commons.Color.urgent : Commons.Color.accent

    implicitHeight: barHeight
    clip: true

    Rectangle {
        anchors.fill: parent
        radius: height / 2
        color: Look.hairline(Commons.Color.popups.text, 0.12)
    }

    // Determinate fill
    Rectangle {
        visible: root.active && root.determinate
        anchors.left: parent.left
        anchors.top: parent.top
        anchors.bottom: parent.bottom
        width: Math.round(parent.width * root.clamped)
        radius: height / 2
        color: root.fillTone
        Behavior on width {
            NumberAnimation {
                duration: Commons.Style.duration(160)
                easing.type: Easing.OutCubic
            }
        }
    }

    // Indeterminate sweep (static centered segment when reduceMotion is on)
    Rectangle {
        id: pulse
        visible: root.active && !root.determinate
        anchors.top: parent.top
        anchors.bottom: parent.bottom
        width: Math.max(Commons.Style.space(32), Math.round(parent.width * 0.34))
        radius: height / 2
        color: root.fillTone
        opacity: 0.9
        x: Commons.Style.reduceMotion ? Math.round((parent.width - width) / 2) : -width

        SequentialAnimation on x {
            running: root.visible && root.active && !root.determinate && !Commons.Style.reduceMotion && root.width > 0
            loops: Animation.Infinite
            NumberAnimation {
                from: -pulse.width
                to: root.width
                duration: 1400
                easing.type: Easing.InOutQuad
            }
        }
    }
}
