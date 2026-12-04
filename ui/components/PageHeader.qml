pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import qs.Commons as Commons
import qs.Ui as Ui
import "../../js/Icons.js" as Icons
import "../../js/Look.js" as Look

// Shared sticky page header used by every page (Main, New Theme, Theme Editor,
// Screen Editor, Wallpaper). Eliminates duplicated manual width math and keeps
// Back, Title, Status pill, Subtitle and primary/overflow actions pinned cleanly
// above scrolled content.
Item {
    id: root
    property bool showBack: true
    property string backTooltip: "Back"
    property bool backHasCursor: false
    property string title: ""
    property string subtitle: ""
    property string subtitleTone: "muted"    // muted | accent | urgent
    property string subtitleTip: ""
    property string badgeText: ""            // e.g. "Unsaved", "1 of 2", "Active"
    property string badgeTone: "accent"      // accent | muted | urgent
    property bool scrolled: false
    default property alias trailing: tail.data
    signal backClicked()

    readonly property alias backButton: backBtn
    implicitHeight: headerRow.implicitHeight + Commons.Style.space(10)

    RowLayout {
        id: headerRow
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.top: parent.top
        spacing: Commons.Style.space(8)

        IconButton {
            id: backBtn
            visible: root.showBack
            glyph: Icons.BACK
            tooltipText: root.backTooltip
            hasCursor: root.backHasCursor
            Layout.alignment: Qt.AlignVCenter
            onClicked: root.backClicked()
        }

        ColumnLayout {
            id: titleCol
            Layout.fillWidth: true
            Layout.alignment: Qt.AlignVCenter
            spacing: Commons.Style.space(1)

            TextMetrics {
                id: titleMetrics
                font: titleLabel.font
                text: root.title
            }

            RowLayout {
                Layout.fillWidth: true
                spacing: Commons.Style.space(6)
                Label {
                    id: titleLabel
                    text: root.title
                    font.bold: true
                    font.pixelSize: Commons.Style.font.subtitle
                    wrapMode: Text.NoWrap
                    elide: Text.ElideRight
                    Layout.fillWidth: true
                    Layout.minimumWidth: 0
                    Layout.preferredWidth: Math.ceil(titleMetrics.advanceWidth) + 4
                    Layout.maximumWidth: root.badgeText !== "" ? Math.ceil(titleMetrics.advanceWidth) + 4 : Number.POSITIVE_INFINITY
                    Layout.alignment: Qt.AlignVCenter
                    Accessible.role: Accessible.Heading
                }
                Rectangle {
                    id: badgePill
                    visible: root.badgeText !== ""
                    readonly property color tint: root.badgeTone === "urgent" ? Commons.Color.urgent
                        : root.badgeTone === "accent" ? Commons.Color.accent
                        : Commons.Color.popups.text
                    implicitWidth: badgeRow.implicitWidth + Commons.Style.space(10)
                    implicitHeight: badgeRow.implicitHeight + Commons.Style.space(4)
                    radius: Look.pillRadius(height)
                    color: root.badgeTone === "urgent" ? Look.urgentSurface(Commons.Color.urgent, Commons.Color.popups.background)
                         : root.badgeTone === "accent" ? Look.accentSurface(Commons.Color.accent, Commons.Color.popups.background)
                         : Look.pillFill(Commons.Color.popups.text, Commons.Color.popups.background)
                    border.width: 1
                    border.color: root.badgeTone === "urgent" ? Look.urgentBorder(Commons.Color.urgent)
                                : root.badgeTone === "accent" ? Look.accentBorder(Commons.Color.accent)
                                : Look.hairline(Commons.Color.popups.text, Commons.Color.popups.background)
                    Layout.alignment: Qt.AlignVCenter
                    Row {
                        id: badgeRow
                        anchors.centerIn: parent
                        spacing: Commons.Style.space(4)
                        Rectangle {
                            visible: root.badgeTone === "accent" || root.badgeTone === "urgent"
                            width: Commons.Style.space(5)
                            height: width
                            radius: width / 2
                            anchors.verticalCenter: parent.verticalCenter
                            color: root.badgeTone === "urgent" ? Commons.Color.urgent : Commons.Color.accent
                        }
                        Label {
                            text: root.badgeText
                            tone: root.badgeTone
                            font.pixelSize: Commons.Style.font.bodySmall
                            font.bold: root.badgeTone !== "muted"
                            wrapMode: Text.NoWrap
                        }
                    }
                }
                Item {
                    visible: root.badgeText !== ""
                    Layout.fillWidth: true
                    Layout.minimumWidth: 0
                    Layout.preferredWidth: 0
                }
            }

            Item {
                visible: root.subtitle !== ""
                Layout.fillWidth: true
                implicitHeight: subLabel.implicitHeight
                Label {
                    id: subLabel
                    anchors.left: parent.left
                    anchors.right: parent.right
                    text: root.subtitle
                    tone: root.subtitleTone
                    font.pixelSize: Commons.Style.font.bodySmall
                    wrapMode: Text.NoWrap
                    elide: Text.ElideRight
                }
                MouseArea {
                    id: subMouse
                    anchors.fill: parent
                    hoverEnabled: true
                    acceptedButtons: Qt.NoButton
                }
                Ui.PanelToolTip {
                    visible: subMouse.containsMouse && (root.subtitleTip !== "" || subLabel.truncated)
                    text: root.subtitleTip !== "" ? root.subtitleTip : root.subtitle
                }
            }
        }

        RowLayout {
            id: tail
            spacing: Commons.Style.space(4)
            Layout.alignment: Qt.AlignVCenter | Qt.AlignRight
        }
    }

    // Subtle hairline separator that reinforces sticky hierarchy when scrolled.
    Rectangle {
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.bottom: parent.bottom
        height: 1
        color: Look.hairline(Commons.Color.popups.text, root.scrolled ? 0.16 : 0.08)
        Behavior on color { ColorAnimation { duration: Commons.Style.duration(140) } }
    }
}
