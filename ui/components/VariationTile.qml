pragma ComponentBehavior: Bound
import QtQuick
import qs.Commons as Commons
import qs.Ui as Ui
import "../../js/Look.js" as Look

// One variation of a theme: its colours side by side, as the case would get them,
// and its name. Picked and marked like a swatch.
Item {
    id: root
    property var colours: []                 // hex, in the order the lights show them
    property string title: ""
    property string text: ""
    property bool selected: false
    property bool hasCursor: false
    signal clicked()

    readonly property int ring: Commons.Style.space(3)
    readonly property bool hot: mouse.containsMouse || hasCursor || activeFocus
    // Array.from: a list that came through a model isn't a plain array to JS.
    readonly property var shown: Array.from(colours || []).slice(0, 5)

    implicitWidth: Commons.Style.space(96)
    implicitHeight: plate.height + ring * 2 + caption.implicitHeight + Commons.Style.space(2)
    Accessible.role: Accessible.RadioButton
    Accessible.name: title
    Accessible.description: text
    Accessible.checkable: true
    Accessible.checked: selected
    Accessible.onPressAction: root.clicked()

    Rectangle {
        id: plate
        x: root.ring
        y: root.ring
        width: root.width - root.ring * 2
        height: Commons.Style.space(22)
        radius: Look.controlRadius(Commons.Style.cornerRadius, Commons.Style.space(5))
        // Unlit LEDs are black whatever the desktop's theme.
        color: "#0b0b0d"

        // One band per colour. The outer two carry the plate's corners.
        Repeater {
            model: root.shown
            Rectangle {
                required property var modelData
                required property int index
                readonly property int from: Math.round(plate.width * index / root.shown.length)
                x: from
                width: Math.round(plate.width * (index + 1) / root.shown.length) - from
                height: plate.height
                topLeftRadius: index === 0 ? plate.radius : 0
                bottomLeftRadius: topLeftRadius
                topRightRadius: index === root.shown.length - 1 ? plate.radius : 0
                bottomRightRadius: topRightRadius
                color: "#" + modelData
            }
        }
        Rectangle {
            anchors.fill: parent
            radius: plate.radius
            color: "transparent"
            border.width: 1
            border.color: Look.strongBorder(Commons.Color.popups.text, Commons.Color.popups.background)
        }
        Rectangle {
            anchors.fill: parent
            anchors.margins: -root.ring
            visible: root.selected || root.hot
            radius: Look.outerRadius(plate.radius, root.ring)
            color: "transparent"
            readonly property bool marked: root.hasCursor || root.activeFocus
            border.width: root.selected || marked ? Math.max(1, Commons.Style.space(2)) : 1
            border.color: marked ? Commons.Color.popups.text : root.selected ? Commons.Color.accent
                : Commons.Style.focusBorderFor(Commons.Color.popups.text, Commons.Color.accent)
        }
    }
    Label {
        id: caption
        x: root.ring
        y: plate.height + root.ring * 2 + Commons.Style.space(2)
        width: plate.width
        horizontalAlignment: Text.AlignHCenter
        elide: Text.ElideRight
        wrapMode: Text.NoWrap
        text: root.title
        tone: root.selected ? "text" : "muted"
        font.pixelSize: Commons.Style.font.bodySmall
        Accessible.ignored: true
    }
    MouseArea {
        id: mouse
        anchors.fill: parent
        hoverEnabled: true
        cursorShape: Qt.PointingHandCursor
        onClicked: root.clicked()
    }
    Ui.PanelToolTip { visible: mouse.containsMouse && root.text !== ""; text: root.text }
}
