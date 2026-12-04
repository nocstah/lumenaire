pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import qs.Commons as Commons
import qs.Ui as Ui
import "../../js/Look.js" as Look

// Tactile master power tile (Lights / Screens) with sculpted circular icon
// badge, accent state wash when on, and a smooth pill toggle indicator.
SurfaceCard {
    id: root
    property string glyph: ""
    property string title: ""
    property bool checked: false
    property bool busy: false
    property bool allowed: true
    property string status: ""
    property string detail: ""
    property bool compact: false
    signal toggled()

    readonly property bool hot: allowed && (mouse.containsMouse || hasCursor || activeFocus)
    interactive: allowed
    hovered: mouse.containsMouse
    accented: checked && allowed
    activeFocusOnTab: allowed
    Keys.onReturnPressed: if (allowed && !busy) toggled()
    Keys.onEnterPressed: if (allowed && !busy) toggled()
    Keys.onSpacePressed: if (allowed && !busy) toggled()

    implicitHeight: compact
        ? compactCol.implicitHeight + Commons.Style.space(9) * 2
        : row.implicitHeight + Commons.Style.space(10) * 2

    Accessible.role: Accessible.CheckBox
    Accessible.name: title + ", " + (checked ? "on" : "off") + (allowed ? "" : ", " + detail)
    Accessible.onPressAction: if (root.allowed && !root.busy) root.toggled()

    // Compact vertical layout (ideal for side-by-side master tiles in the left rail)
    ColumnLayout {
        id: compactCol
        visible: root.compact
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.verticalCenter: parent.verticalCenter
        anchors.leftMargin: Commons.Style.space(9)
        anchors.rightMargin: Commons.Style.space(9)
        spacing: Commons.Style.space(6)

        RowLayout {
            Layout.fillWidth: true
            spacing: Commons.Style.space(6)

            Rectangle {
                width: Commons.Style.space(26)
                height: width
                radius: width / 2
                color: root.checked
                    ? Look.accentSurface(Commons.Color.accent, 0.24)
                    : Look.surfaceFill(Commons.Color.popups.text, Commons.Color.popups.background)
                border.width: 1
                border.color: root.checked ? Look.accentBorder(Commons.Color.accent, 0.45) : Look.hairline(Commons.Color.popups.text, 0.10)
                Label {
                    anchors.centerIn: parent
                    text: root.glyph
                    tone: root.checked ? "accent" : "muted"
                    font.pixelSize: Commons.Style.font.body
                    wrapMode: Text.NoWrap
                    Accessible.ignored: true
                }
            }

            Item { Layout.fillWidth: true }

            // Sleek pill switch indicator
            Rectangle {
                id: cTrack
                width: Commons.Style.space(30)
                height: Commons.Style.space(16)
                radius: height / 2
                opacity: root.allowed ? (root.busy ? 0.65 : 1) : 0.4
                color: root.checked ? Commons.Color.accent : Look.hairline(Commons.Color.popups.text, 0.22)
                Behavior on color { ColorAnimation { duration: Commons.Style.duration(140) } }

                Rectangle {
                    readonly property color onAccent: Look.onFill(Commons.Color.accent, Commons.Color.background, Commons.Color.foreground)
                    width: cTrack.height - 4
                    height: width
                    radius: width / 2
                    y: 2
                    x: root.checked ? cTrack.width - width - 2 : 2
                    color: root.checked ? onAccent : Commons.Color.popups.text
                    Behavior on x { NumberAnimation { duration: Commons.Style.duration(150); easing.type: Easing.OutCubic } }
                }
            }
        }

        ColumnLayout {
            Layout.fillWidth: true
            spacing: Commons.Style.space(1)
            Label {
                Layout.fillWidth: true
                text: root.title
                font.bold: true
                font.pixelSize: Commons.Style.font.body
                wrapMode: Text.NoWrap
                elide: Text.ElideRight
                Accessible.ignored: true
            }
            Label {
                Layout.fillWidth: true
                text: root.status
                tone: root.checked && root.allowed ? "accent" : "muted"
                font.pixelSize: Commons.Style.font.bodySmall
                wrapMode: Text.NoWrap
                elide: Text.ElideRight
                Accessible.ignored: true
            }
        }
    }

    // Standard horizontal layout (for narrow single-column mode)
    RowLayout {
        id: row
        visible: !root.compact
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.verticalCenter: parent.verticalCenter
        anchors.leftMargin: Commons.Style.space(10)
        anchors.rightMargin: Commons.Style.space(10)
        spacing: Commons.Style.space(8)

        Rectangle {
            width: Commons.Style.space(28)
            height: width
            radius: width / 2
            Layout.alignment: Qt.AlignVCenter
            color: root.checked
                ? Look.accentSurface(Commons.Color.accent, 0.24)
                : Look.surfaceFill(Commons.Color.popups.text, Commons.Color.popups.background)
            border.width: 1
            border.color: root.checked ? Look.accentBorder(Commons.Color.accent, 0.45) : Look.hairline(Commons.Color.popups.text, 0.10)
            Label {
                anchors.centerIn: parent
                text: root.glyph
                tone: root.checked ? "accent" : "muted"
                font.pixelSize: Commons.Style.font.body
                wrapMode: Text.NoWrap
                Accessible.ignored: true
            }
        }

        ColumnLayout {
            Layout.fillWidth: true
            Layout.alignment: Qt.AlignVCenter
            spacing: Commons.Style.space(1)
            Label {
                Layout.fillWidth: true
                text: root.title
                font.bold: root.checked
                wrapMode: Text.NoWrap
                elide: Text.ElideRight
                Accessible.ignored: true
            }
            Label {
                Layout.fillWidth: true
                text: root.status
                tone: root.checked && root.allowed ? "accent" : "muted"
                font.pixelSize: Commons.Style.font.bodySmall
                wrapMode: Text.NoWrap
                elide: Text.ElideRight
                Accessible.ignored: true
            }
        }

        Rectangle {
            id: wTrack
            width: Commons.Style.space(32)
            height: Commons.Style.space(18)
            radius: height / 2
            Layout.alignment: Qt.AlignVCenter
            opacity: root.allowed ? (root.busy ? 0.65 : 1) : 0.4
            color: root.checked ? Commons.Color.accent : Look.hairline(Commons.Color.popups.text, 0.22)
            Behavior on color { ColorAnimation { duration: Commons.Style.duration(140) } }

            Rectangle {
                readonly property color onAccent: Look.onFill(Commons.Color.accent, Commons.Color.background, Commons.Color.foreground)
                width: wTrack.height - 4
                height: width
                radius: width / 2
                y: 2
                x: root.checked ? wTrack.width - width - 2 : 2
                color: root.checked ? onAccent : Commons.Color.popups.text
                Behavior on x { NumberAnimation { duration: Commons.Style.duration(150); easing.type: Easing.OutCubic } }
            }
        }
    }

    MouseArea {
        id: mouse
        anchors.fill: parent
        hoverEnabled: true
        cursorShape: root.allowed ? Qt.PointingHandCursor : Qt.ArrowCursor
        onClicked: if (root.allowed && !root.busy) root.toggled()
    }

    Ui.PanelToolTip {
        visible: mouse.containsMouse && root.detail !== ""
        text: root.detail
    }
}
