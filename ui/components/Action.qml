pragma ComponentBehavior: Bound
import QtQuick
import qs.Commons as Commons
import qs.Ui as Ui
import "../../js/Look.js" as Look

// Panel action button with crisp machined corners (or capsule `pill: true`),
// subtle surface fill on secondary actions, and tactile press feedback:
//   primary    filled accent — main CTA (Save, Create, New)
//   danger     filled urgent — confirmed destructive action (Delete)
//   secondary  tinted subtle surface — secondary actions (Edit, Retry, Cancel)
//   ghost      quiet transparent pill — subtle inline actions
Ui.BorderSurface {
    id: root
    property string text: ""
    property string iconText: ""
    property string tooltipText: ""
    property string kind: "secondary"        // primary | danger | secondary | ghost
    property bool pill: false
    property bool hasCursor: false
    property bool focusable: true
    property real fontSize: Commons.Style.font.body
    property real horizontalPadding: Commons.Style.space(12)
    property real verticalPadding: Commons.Style.space(5)
    signal clicked()
    signal hovered(bool isHovered)

    readonly property bool filled: kind === "primary" || kind === "danger"
    readonly property color fill: kind === "danger" ? Commons.Color.urgent : Commons.Color.accent
    // Not `onFill`: QML takes on<Name> for the handler of a signal when the
    // item has a property of that name (`fill`), and the binding is lost.
    readonly property color textOnFill: Look.onFill(fill, Commons.Color.background, Commons.Color.foreground)
    readonly property color fg: filled ? textOnFill : Commons.Color.popups.text
    readonly property bool showFocus: focusable && activeFocus
    readonly property bool hot: enabled && (mouse.containsMouse || hasCursor)

    activeFocusOnTab: focusable && enabled
    Keys.onReturnPressed: if (enabled) root.clicked()
    Keys.onEnterPressed: if (enabled) root.clicked()
    Keys.onSpacePressed: if (enabled) root.clicked()

    implicitWidth: row.implicitWidth + horizontalPadding * 2 + 2
    implicitHeight: Math.max(Commons.Style.space(28), row.implicitHeight + verticalPadding * 2 + 2)
    radius: pill ? Look.pillRadius(height) : Look.controlRadius(Commons.Style.cornerRadius, Commons.Style.space(7))
    opacity: enabled ? 1 : 0.45

    color: filled
        ? (mouse.pressed ? Qt.tint(fill, Qt.rgba(textOnFill.r, textOnFill.g, textOnFill.b, 0.24))
           : (hot || showFocus) ? Qt.tint(fill, Qt.rgba(textOnFill.r, textOnFill.g, textOnFill.b, 0.14))
           : fill)
        : (mouse.pressed ? Commons.Style.pressedFillFor(fg, Commons.Color.accent)
           : showFocus ? Commons.Style.focusFillFor(fg, Commons.Color.accent)
           : hot ? Look.surfaceHoverFill(fg, Commons.Color.popups.background)
           : kind === "ghost" ? "transparent"
           : Look.pillFill(fg, Commons.Color.popups.background))

    borderSpec: filled
        ? Commons.Border.none()
        : kind === "ghost" && !hot && !showFocus
            ? Commons.Border.none()
            : Commons.Border.flat(
                showFocus ? Commons.Style.focusBorderFor(fg, Commons.Color.accent)
                : hot ? Look.strongBorder(fg, Commons.Color.popups.background)
                : Look.hairline(fg, Commons.Color.popups.background), 1)

    Behavior on color { ColorAnimation { duration: Commons.Style.duration(120) } }
    scale: enabled && mouse.pressed ? 0.97 : 1
    Behavior on scale { NumberAnimation { duration: Commons.Style.duration(140); easing.type: Easing.OutCubic } }

    Accessible.role: Accessible.Button
    Accessible.name: text || tooltipText
    Accessible.onPressAction: if (enabled) root.clicked()

    Rectangle {
        anchors.fill: parent
        anchors.margins: -Commons.Style.space(3)
        visible: root.filled && (root.hasCursor || root.showFocus)
        radius: Look.outerRadius(root.radius, Commons.Style.space(3))
        color: "transparent"
        border.width: Math.max(1, Commons.Style.space(2))
        border.color: root.fill
    }

    Row {
        id: row
        anchors.centerIn: parent
        spacing: Commons.Style.space(5)
        Text {
            visible: root.iconText !== ""
            text: root.iconText
            textFormat: Text.PlainText
            color: root.fg
            font.family: Commons.Style.fontFamily
            font.pixelSize: root.fontSize
            anchors.verticalCenter: parent.verticalCenter
        }
        Text {
            visible: root.text !== ""
            text: root.text
            textFormat: Text.PlainText
            color: root.fg
            font.family: Commons.Style.fontFamily
            font.pixelSize: root.fontSize
            font.bold: root.filled
            anchors.verticalCenter: parent.verticalCenter
        }
    }

    MouseArea {
        id: mouse
        anchors.fill: parent
        scale: 1 / root.scale
        hoverEnabled: true
        enabled: root.enabled
        cursorShape: Qt.PointingHandCursor
        onContainsMouseChanged: root.hovered(containsMouse)
        onClicked: {
            if (root.focusable) root.forceActiveFocus()
            root.clicked()
        }
    }

    Ui.PanelToolTip {
        visible: root.tooltipText !== "" && mouse.containsMouse
        text: root.tooltipText
    }
}
