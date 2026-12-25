pragma ComponentBehavior: Bound
import QtQuick
import qs.Commons as Commons
import qs.Ui as Ui
import "../../js/Look.js" as Look

// Interactive colour swatch chip with accent selection ring, hover/focus ring,
// optional LED warning dot, and optional caption.
Item {
    id: root
    property string hex: ""
    property string label: ""
    property int size: Commons.Style.space(28)
    property bool selected: false
    property bool hasCursor: false
    property bool warn: false
    property bool interactive: true
    property string tooltipText: label !== "" ? label + (hasValue ? " · #" + hex : "") : (hasValue ? "#" + hex : "")
    signal clicked()

    readonly property bool hasValue: /^[0-9a-f]{6}$/.test(hex)
    readonly property int ring: Commons.Style.space(3)
    readonly property bool hot: interactive && (mouse.containsMouse || hasCursor || activeFocus)

    implicitWidth: Math.max(size + ring * 2, caption.visible ? caption.implicitWidth : 0)
    implicitHeight: size + ring * 2 + (caption.visible ? caption.implicitHeight + Commons.Style.space(4) : 0)
    activeFocusOnTab: interactive
    Accessible.role: Accessible.Button
    Accessible.name: (label || "Colour") + " " + (hasValue ? hex : "not set")
    Accessible.onPressAction: if (interactive && enabled) root.clicked()
    Keys.onReturnPressed: if (interactive) root.clicked()
    Keys.onSpacePressed: if (interactive) root.clicked()

    Rectangle {
        id: chip
        x: Math.round((root.width - root.size) / 2)
        y: root.ring
        width: root.size
        height: root.size
        radius: Look.controlRadius(Commons.Style.cornerRadius, Math.max(Commons.Style.space(5), Math.round(root.size / 4)))
        color: root.hasValue ? "#" + root.hex : "transparent"
        border.width: 1
        border.color: Look.strongBorder(Commons.Color.popups.text, Commons.Color.popups.background)

        Rectangle {
            visible: !root.hasValue
            anchors.centerIn: parent
            width: parent.width * 1.2
            height: 1
            rotation: -45
            color: Commons.Style.normalBorderColor
        }
        Rectangle {
            anchors.fill: parent
            anchors.margins: -root.ring
            visible: root.selected || root.hot
            radius: Look.outerRadius(parent.radius, root.ring)
            color: "transparent"
            // The keyboard's place is as plain as the open one's: a thin tint of
            // the accent is lost beside a colour, on a light panel above all.
            readonly property bool marked: root.hasCursor || root.activeFocus
            border.width: root.selected || marked ? Math.max(1, Commons.Style.space(2)) : 1
            border.color: root.selected ? Commons.Color.accent
                : marked ? Commons.Color.popups.text : Commons.Style.focusBorderFor(Commons.Color.popups.text, Commons.Color.accent)
        }
        Rectangle {
            visible: root.warn
            width: Commons.Style.space(8)
            height: width
            radius: width / 2
            x: parent.width - width / 2 - Commons.Style.space(1)
            y: -height / 2 + Commons.Style.space(1)
            color: Commons.Color.urgent
            border.width: 1
            border.color: Commons.Color.background
        }
    }

    Label {
        id: caption
        visible: root.label !== ""
        anchors.horizontalCenter: parent.horizontalCenter
        y: root.size + root.ring * 2 + Commons.Style.space(4)
        text: root.label
        tone: root.selected ? "text" : "muted"
        font.pixelSize: Commons.Style.font.bodySmall
        wrapMode: Text.NoWrap
        Accessible.ignored: true
    }

    MouseArea {
        id: mouse
        anchors.fill: parent
        enabled: root.interactive
        hoverEnabled: true
        cursorShape: Qt.PointingHandCursor
        onClicked: root.clicked()
    }
    Ui.PanelToolTip {
        visible: mouse.containsMouse && root.tooltipText !== ""
        text: root.tooltipText
    }
}
