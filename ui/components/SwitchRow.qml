pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import qs.Commons as Commons
import qs.Ui as Ui
import "../../js/Icons.js" as Icons
import "../../js/Look.js" as Look

// Whole-row switch control used across Main, Editor, Screen and Wallpaper pages.
// Uses a smooth accent capsule toggle and crisp rounded hover highlight so
// switches match the Command Center's visual language everywhere.
Item {
    id: root
    property string glyph: ""
    property string glyphFamily: Commons.Style.fontFamily
    property real glyphSize: Commons.Style.font.iconLarge
    property string title: ""
    property string subtitle: ""
    property string subtitleTone: "muted"
    property string tooltipText: ""
    property bool checked: false
    property bool busy: false
    property bool switchEnabled: true
    property bool switchVisible: true
    property bool navigable: false
    property bool rowCursor: false
    property bool compact: false
    signal toggled()
    signal rowClicked()
    signal hovered(bool isHovered)

    readonly property bool interactiveRow: enabled && (navigable || switchEnabled)
    readonly property bool hot: rowCursor || (interactiveRow && rowMouse.containsMouse)
    implicitHeight: row.implicitHeight + Commons.Style.space(compact ? 6 : 8) * 2
    opacity: enabled ? 1 : 0.45

    Accessible.role: navigable ? Accessible.Button : switchVisible ? Accessible.CheckBox : Accessible.StaticText
    Accessible.name: title + (subtitle ? ", " + subtitle : "") + (switchVisible ? (checked ? ", on" : ", off") : "")
    Accessible.onPressAction: {
        if (navigable) root.rowClicked()
        else if (root.enabled && root.switchEnabled && !root.busy) root.toggled()
    }

    Rectangle {
        anchors.fill: parent
        radius: Look.controlRadius(Commons.Style.cornerRadius, Commons.Style.space(7))
        color: root.hot ? Look.surfaceHoverFill(Commons.Color.popups.text, Commons.Color.popups.background) : "transparent"
        border.width: root.rowCursor ? 1 : 0
        border.color: Commons.Style.focusBorderFor(Commons.Color.popups.text, Commons.Color.accent)
        Behavior on color { ColorAnimation { duration: Commons.Style.duration(110) } }
    }

    MouseArea {
        id: rowMouse
        anchors.fill: parent
        hoverEnabled: true
        enabled: root.enabled
        cursorShape: root.interactiveRow ? Qt.PointingHandCursor : Qt.ArrowCursor
        onContainsMouseChanged: root.hovered(containsMouse)
        onClicked: {
            if (root.navigable) root.rowClicked()
            else if (root.switchEnabled && !root.busy) root.toggled()
        }
    }

    RowLayout {
        id: row
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.verticalCenter: parent.verticalCenter
        anchors.leftMargin: Commons.Style.space(8)
        anchors.rightMargin: Commons.Style.space(8)
        spacing: Commons.Style.space(8)

        Label {
            visible: root.glyph !== ""
            text: root.glyph
            tone: root.checked ? "accent" : root.navigable ? "text" : "muted"
            font.family: root.glyphFamily
            font.pixelSize: root.glyphSize
            wrapMode: Text.NoWrap
            horizontalAlignment: Text.AlignHCenter
            Layout.preferredWidth: Commons.Style.space(Icons.ROW_GLYPH)
            Layout.alignment: Qt.AlignVCenter
            Accessible.ignored: true
        }

        ColumnLayout {
            Layout.fillWidth: true
            Layout.alignment: Qt.AlignVCenter
            spacing: Commons.Style.space(1)

            Label {
                Layout.fillWidth: true
                text: root.title
                font.bold: root.checked && !root.compact
                wrapMode: Text.NoWrap
                elide: Text.ElideRight
                Accessible.ignored: true
            }
            Label {
                visible: root.subtitle !== ""
                Layout.fillWidth: true
                text: root.subtitle
                tone: root.subtitleTone
                font.pixelSize: Commons.Style.font.bodySmall
                wrapMode: Text.NoWrap
                elide: Text.ElideRight
                Accessible.ignored: true
            }
        }

        Label {
            visible: root.navigable
            text: Icons.CHEVRON_RIGHT
            tone: "muted"
            font.pixelSize: Commons.Style.font.body
            wrapMode: Text.NoWrap
            Layout.alignment: Qt.AlignVCenter
            Accessible.ignored: true
        }

        // Capsule toggle switch (independent hit target when `navigable: true`).
        Item {
            visible: root.switchVisible
            implicitWidth: swTrack.width
            implicitHeight: Math.max(swTrack.height, Commons.Style.space(24))
            Layout.alignment: Qt.AlignVCenter
            opacity: root.enabled && root.switchEnabled ? (root.busy ? 0.65 : 1) : 0.4

            Rectangle {
                id: swTrack
                anchors.centerIn: parent
                width: Commons.Style.space(32)
                height: Commons.Style.space(18)
                radius: height / 2
                color: root.checked ? Commons.Color.accent : Look.hairline(Commons.Color.popups.text, 0.24)
                Behavior on color { ColorAnimation { duration: Commons.Style.duration(140) } }

                Rectangle {
                    readonly property color onAccent: Look.onFill(Commons.Color.accent, Commons.Color.background, Commons.Color.foreground)
                    width: swTrack.height - 4
                    height: width
                    radius: width / 2
                    y: 2
                    x: root.checked ? swTrack.width - width - 2 : 2
                    color: root.checked ? onAccent : Commons.Color.popups.text
                    Behavior on x { NumberAnimation { duration: Commons.Style.duration(150); easing.type: Easing.OutCubic } }
                }
            }

            MouseArea {
                visible: root.navigable
                anchors.fill: parent
                anchors.margins: -Commons.Style.space(4)
                enabled: root.enabled && root.switchEnabled
                cursorShape: Qt.PointingHandCursor
                onClicked: if (!root.busy) root.toggled()
            }
        }
    }

    Ui.PanelToolTip {
        visible: rowMouse.containsMouse && root.tooltipText !== ""
        text: root.tooltipText
    }
}
