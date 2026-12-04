pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import qs.Commons as Commons

// Consistent section header across all pages: bold title on the left (with
// subtle glyph overshoot room), optional muted count/badge, and optional
// right-aligned trailing controls.
RowLayout {
    id: root
    property string text: ""
    property string badge: ""
    default property alias trailing: tail.data

    spacing: Commons.Style.space(8)
    Layout.fillWidth: true

    RowLayout {
        Layout.fillWidth: true
        Layout.alignment: Qt.AlignVCenter
        spacing: Commons.Style.space(6)
        Label {
            text: root.text
            font.bold: true
            font.pixelSize: Commons.Style.font.subtitle
            topPadding: 1
            wrapMode: Text.NoWrap
            elide: Text.ElideRight
            Layout.fillWidth: root.badge === ""
            Layout.alignment: Qt.AlignVCenter
            Accessible.role: Accessible.Heading
        }
        Label {
            visible: root.badge !== ""
            text: root.badge
            tone: "muted"
            font.pixelSize: Commons.Style.font.bodySmall
            wrapMode: Text.NoWrap
            elide: Text.ElideRight
            Layout.fillWidth: true
            Layout.alignment: Qt.AlignVCenter
        }
    }
    RowLayout {
        id: tail
        spacing: Commons.Style.space(8)
        Layout.alignment: Qt.AlignVCenter | Qt.AlignRight
    }
}
