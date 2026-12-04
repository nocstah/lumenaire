pragma ComponentBehavior: Bound
import QtQuick
import qs.Commons as Commons
import qs.Ui as Ui
import "../../js/Look.js" as Look

// Square icon-only button with odd-pixel optical centering, optional opaque
// backdrop plate (for sitting over theme art or thumbnails), smooth state
// transitions, keyboard focus ring, and tooltip.
Ui.BorderSurface {
    id: root
    property string glyph: ""
    property string tooltipText: ""
    property bool backdrop: false
    property bool urgent: false
    property bool hasCursor: false
    property bool focusable: true
    property int side: (Math.round(Commons.Style.space(28)) | 1)
    property real iconSize: Commons.Style.font.heading
    signal clicked()
    signal hovered(bool isHovered)

    readonly property color fg: urgent
        ? Look.readable(Commons.Color.urgent, Commons.Color.background, Commons.Color.popups.text, 4.5)
        : Commons.Color.popups.text
    readonly property color hoverAccent: urgent ? Commons.Color.urgent : Commons.Color.accent
    readonly property bool showFocus: focusable && activeFocus
    readonly property bool hot: enabled && (mouse.containsMouse || hasCursor)
    readonly property color plate: backdrop
        ? Qt.rgba(0, 0, 0, 0.70)
        : "transparent"
    readonly property color glyphFg: backdrop && !urgent ? "#ffffff" : fg
    readonly property color stateFill: mouse.pressed ? Commons.Style.pressedFillFor(fg, hoverAccent)
        : showFocus ? Commons.Style.focusFillFor(fg, hoverAccent)
        : hot ? (backdrop ? Qt.rgba(0, 0, 0, 0.88) : Look.surfaceHoverFill(fg, Commons.Color.popups.background))
        : "transparent"

    activeFocusOnTab: focusable && enabled
    Keys.onReturnPressed: if (enabled) root.clicked()
    Keys.onEnterPressed: if (enabled) root.clicked()
    Keys.onSpacePressed: if (enabled) root.clicked()

    implicitWidth: side
    implicitHeight: side
    radius: backdrop ? Math.round(side / 2) : Look.controlRadius(Commons.Style.cornerRadius, Commons.Style.space(7))
    color: backdrop ? (hot ? stateFill : plate) : stateFill
    borderSpec: showFocus ? Commons.Border.controlSpec("focus", fg, hoverAccent)
        : hot ? Commons.Border.flat(backdrop ? Commons.Color.accent : Look.strongBorder(fg, Commons.Color.popups.background), 1)
        : backdrop ? Commons.Border.flat(Qt.rgba(1, 1, 1, 0.25), 1)
        : Commons.Border.none()
    opacity: enabled ? 1 : 0.45

    Behavior on color { ColorAnimation { duration: Commons.Style.duration(90) } }

    Accessible.role: Accessible.Button
    Accessible.name: tooltipText
    Accessible.onPressAction: if (enabled) root.clicked()

    Text {
        textFormat: Text.PlainText
        x: Math.round((root.width - width) / 2)
        y: Math.round((root.height - height) / 2)
        text: root.glyph
        color: root.glyphFg
        font.family: Commons.Style.fontFamily
        font.pixelSize: root.iconSize
    }

    MouseArea {
        id: mouse
        anchors.fill: parent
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
