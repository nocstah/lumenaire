pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import qs.Commons as Commons
import qs.Ui as Ui
import "../../js/Icons.js" as Icons
import "../../js/Look.js" as Look

// One thing to do, inside a card: a glyph, what it does, one muted line on
// what comes of it, and its button on the right. Sits on SwitchRow's edges.
Item {
    id: root
    property string glyph: ""
    property string title: ""
    property string subtitle: ""
    property string buttonText: ""
    property string buttonTip: ""
    property string kind: "secondary"        // the button's: primary | secondary
    property bool rowCursor: false
    signal activated()

    implicitHeight: row.implicitHeight + Commons.Style.space(8) * 2

    Rectangle {
        anchors.fill: parent
        visible: root.rowCursor
        radius: Look.controlRadius(Commons.Style.cornerRadius, Commons.Style.space(7))
        color: Look.surfaceHoverFill(Commons.Color.popups.text, Commons.Color.popups.background)
        border.width: 1
        border.color: Commons.Style.focusBorderFor(Commons.Color.popups.text, Commons.Color.accent)
    }

    MouseArea { id: plate; anchors.fill: parent; hoverEnabled: true; acceptedButtons: Qt.NoButton }
    Ui.PanelToolTip { visible: plate.containsMouse && (titleLabel.truncated || subtitleLabel.truncated); text: root.title + "\n" + root.subtitle }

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
            font.pixelSize: Commons.Style.font.iconLarge
            opacity: root.enabled ? 1 : 0.45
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
            opacity: root.enabled ? 1 : 0.45
            Label {
                id: titleLabel
                Layout.fillWidth: true
                text: root.title
                maximumLineCount: 2
                elide: Text.ElideRight
            }
            Label {
                id: subtitleLabel
                Layout.fillWidth: true
                visible: root.subtitle !== ""
                text: root.subtitle
                tone: "muted"
                font.pixelSize: Commons.Style.font.bodySmall
                maximumLineCount: 2
                elide: Text.ElideRight
            }
        }
        Action {
            text: root.buttonText
            kind: root.kind
            tooltipText: root.buttonTip
            hasCursor: root.rowCursor
            focusable: false                 // the page walks its rows; Enter stays with its cursor
            enabled: root.enabled
            Layout.alignment: Qt.AlignVCenter
            Accessible.name: root.title
            onClicked: root.activated()
        }
    }
}
