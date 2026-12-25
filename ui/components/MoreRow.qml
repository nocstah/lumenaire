pragma ComponentBehavior: Bound
import QtQuick
import qs.Commons as Commons
import qs.Ui as Ui
import "../../js/Icons.js" as Icons

// The quiet way to more: a chevron and a few words, and what they open is
// drawn under them by whoever uses it.
Ui.CursorSurface {
    id: root
    property string text: "Customise…"
    property string accessibleName: text
    property bool open: false
    property bool marked: false              // the keyboard cursor is on it
    property real least: 0                   // as tall as a button beside it
    signal clicked()

    implicitWidth: line.implicitWidth + Commons.Style.space(16)
    implicitHeight: Math.max(least, line.implicitHeight + Commons.Style.space(8))
    hasCursor: mouse.containsMouse || marked
    Accessible.role: Accessible.Button
    Accessible.name: accessibleName + (open ? ", open" : "")
    Accessible.onPressAction: root.clicked()

    Row {
        id: line
        anchors.centerIn: parent
        spacing: Commons.Style.space(4)
        Label {
            text: root.open ? Icons.CHEVRON_DOWN : Icons.CHEVRON_RIGHT
            tone: "muted"
            wrapMode: Text.NoWrap
            anchors.verticalCenter: parent.verticalCenter
        }
        Label {
            text: root.text
            wrapMode: Text.NoWrap
            anchors.verticalCenter: parent.verticalCenter
        }
    }
    MouseArea {
        id: mouse
        anchors.fill: parent
        hoverEnabled: true
        cursorShape: Qt.PointingHandCursor
        onClicked: root.clicked()
    }
}
