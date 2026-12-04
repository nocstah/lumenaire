pragma ComponentBehavior: Bound
import QtQuick
import qs.Commons as Commons
import qs.Ui as Ui

// Inline accent text link for lightweight resets ("Use theme colours",
// "Use defaults"). Underlines on hover/cursor/focus with a crisp focus ring.
Item {
    id: root
    property string text: ""
    property string tooltipText: ""
    property bool hasCursor: false
    signal clicked()

    readonly property bool hot: enabled && (mouse.containsMouse || hasCursor || activeFocus)
    readonly property int inset: Commons.Style.space(4)

    implicitWidth: words.implicitWidth + inset * 2
    implicitHeight: words.implicitHeight + Commons.Style.space(4)
    activeFocusOnTab: enabled
    opacity: enabled ? 1 : 0.45
    Accessible.role: Accessible.Link
    Accessible.name: text
    Accessible.onPressAction: if (enabled) root.clicked()
    Keys.onReturnPressed: if (enabled) root.clicked()
    Keys.onEnterPressed: if (enabled) root.clicked()
    Keys.onSpacePressed: if (enabled) root.clicked()

    Rectangle {
        anchors.fill: parent
        visible: root.hasCursor || root.activeFocus
        radius: Commons.Style.cornerRadius
        color: Commons.Style.hoverFillFor(Commons.Color.popups.text, Commons.Color.accent)
        border.width: 1
        border.color: Commons.Style.focusBorderFor(Commons.Color.popups.text, Commons.Color.accent)
    }
    Label {
        id: words
        anchors.centerIn: parent
        text: root.text
        tone: "accent"
        font.underline: root.hot
        wrapMode: Text.NoWrap
        Accessible.ignored: true
    }
    MouseArea {
        id: mouse
        anchors.fill: parent
        hoverEnabled: true
        enabled: root.enabled
        cursorShape: Qt.PointingHandCursor
        onClicked: root.clicked()
    }
    Ui.PanelToolTip {
        visible: root.tooltipText !== "" && mouse.containsMouse
        text: root.tooltipText
    }
}
