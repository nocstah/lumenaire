pragma ComponentBehavior: Bound
import QtQuick
import qs.Commons as Commons
import qs.Ui as Ui
import "../../js/Icons.js" as Icons

// What a list opens from: the chosen value and a chevron, in the host
// dropdown's own look (Ui.SearchableDropdown), for a list that is ours.
Ui.BorderSurface {
    id: root
    property string text: ""
    property string accessibleName: text
    property bool hasCursor: false
    property bool open: false
    signal clicked()

    readonly property bool hot: enabled && (mouse.containsMouse || hasCursor || open)
    implicitWidth: words.implicitWidth + chevron.implicitWidth + Commons.Style.spacing.controlPaddingX * 2 + Commons.Style.space(10)
    implicitHeight: Commons.Style.spacing.controlHeight
    radius: Commons.Style.cornerRadius
    color: Commons.Style.controlFill(activeFocus, hot, Commons.Color.popups.text, Commons.Color.accent)
    borderSpec: Commons.Border.controlSpec(activeFocus ? "focus" : hot ? "hover-cursor" : "normal", Commons.Color.popups.text, Commons.Color.accent)
    opacity: enabled ? 1 : 0.6

    activeFocusOnTab: enabled
    Accessible.role: Accessible.ComboBox
    Accessible.name: accessibleName
    Accessible.onPressAction: if (enabled) root.clicked()
    Keys.onReturnPressed: if (enabled) root.clicked()
    Keys.onEnterPressed: if (enabled) root.clicked()
    Keys.onSpacePressed: if (enabled) root.clicked()

    Label {
        id: words
        anchors.left: parent.left
        anchors.right: chevron.left
        anchors.verticalCenter: parent.verticalCenter
        anchors.leftMargin: Commons.Style.spacing.controlPaddingX
        anchors.rightMargin: Commons.Style.space(6)
        text: root.text
        wrapMode: Text.NoWrap
        elide: Text.ElideRight
        Accessible.ignored: true
    }
    Label {
        id: chevron
        anchors.right: parent.right
        anchors.verticalCenter: parent.verticalCenter
        anchors.rightMargin: Commons.Style.spacing.controlGap
        text: Icons.CHEVRON_DOWN
        tone: "muted"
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
        visible: mouse.containsMouse && words.truncated
        text: root.text
    }
}
