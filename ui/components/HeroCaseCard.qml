pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import qs.Commons as Commons
import qs.Ui as Ui
import "../../js/Format.js" as Format
import "../../js/Icons.js" as Icons
import "../../js/Look.js" as Look

// Sculpted Active Case Hero card: displays the full uncropped widescreen rig
// preview at its true aspect ratio on top (with floating live status & Edit
// pills) over an integrated theme-info footer strip with LED palette dots.
SurfaceCard {
    id: root
    property var theme: null
    property string themeName: ""
    property string subtitle: ""
    property bool lightsOn: true
    property bool busy: false
    property string busyText: ""
    property bool previewLive: false
    property bool editable: false
    property bool duplicable: false
    property bool offline: false
    property real heroHeight: 0
    signal editRequested()
    signal duplicateRequested()

    readonly property var swatch: {
        const s = theme && theme.swatch
        if (!s || !s.length) return []
        const out = []
        for (let i = 0; i < Math.min(4, s.length); i++) out.push(String(s[i]))
        return out
    }
    readonly property string displayName: themeName !== "" ? Format.themeName(themeName) : "No theme"
    readonly property string statusText: offline ? "Offline"
        : busy ? (busyText || "Applying…")
        : previewLive ? "Preview"
        : lightsOn ? "Active" : "Lights off"
    readonly property color statusDot: offline ? Commons.Color.urgent
        : (busy || previewLive || lightsOn) ? Commons.Color.accent : Qt.rgba(1, 1, 1, 0.55)
    readonly property int artH: Math.max(Commons.Style.space(86), Math.round(Math.max(180, width - 2) * Icons.PREVIEW_ASPECT))

    accented: lightsOn || busy || previewLive
    urgent: offline
    implicitHeight: artWrap.height + footerRow.implicitHeight + Commons.Style.space(8) * 2 + 2

    Item {
        id: artWrap
        anchors.top: parent.top
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.topMargin: 1
        anchors.leftMargin: 1
        anchors.rightMargin: 1
        height: root.artH

        ThemeArt {
            anchors.fill: parent
            theme: root.theme || ({})
            customRadius: Math.max(0, root.radius - 1)
            topOnly: true
            borderless: true
            cover: false
            opacity: root.lightsOn || root.busy || root.previewLive ? 1 : 0.62
            Behavior on opacity { NumberAnimation { duration: Commons.Style.duration(160) } }
        }

        // Subtle top vignette so floating status/Edit pills always stay crisp.
        Rectangle {
            anchors.top: parent.top
            anchors.left: parent.left
            anchors.right: parent.right
            height: Commons.Style.space(38)
            radius: Math.max(0, root.radius - 1)
            gradient: Gradient {
                GradientStop { position: 0.0; color: Qt.rgba(0, 0, 0, 0.45) }
                GradientStop { position: 1.0; color: "transparent" }
            }
        }

        // Top floating status pill + Edit pill
        RowLayout {
            anchors.top: parent.top
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.margins: Commons.Style.space(6)
            spacing: Commons.Style.space(6)

            Rectangle {
                implicitWidth: statusRow.implicitWidth + Commons.Style.space(12)
                implicitHeight: Commons.Style.space(20)
                radius: Look.pillRadius(height)
                color: Qt.rgba(0, 0, 0, 0.68)
                border.width: 1
                border.color: root.lightsOn || root.busy || root.previewLive
                    ? Look.alpha(Commons.Color.accent, 0.6) : Qt.rgba(1, 1, 1, 0.2)

                Row {
                    id: statusRow
                    anchors.centerIn: parent
                    spacing: Commons.Style.space(5)
                    Rectangle {
                        width: Commons.Style.space(6)
                        height: width
                        radius: width / 2
                        anchors.verticalCenter: parent.verticalCenter
                        color: root.statusDot
                    }
                    Text {
                        text: root.statusText
                        textFormat: Text.PlainText
                        color: "#ffffff"
                        font.family: Commons.Style.fontFamily
                        font.pixelSize: Math.max(9, Commons.Style.font.bodySmall - 1)
                        font.bold: true
                        anchors.verticalCenter: parent.verticalCenter
                    }
                }
            }

            Item { Layout.fillWidth: true }

            Rectangle {
                visible: root.duplicable
                implicitHeight: Commons.Style.space(20)
                implicitWidth: root.editable ? Math.max(implicitHeight, dupRow.implicitWidth + Commons.Style.space(10)) : dupRow.implicitWidth + Commons.Style.space(12)
                radius: Look.pillRadius(height)
                color: dupMouse.containsMouse ? Qt.rgba(0, 0, 0, 0.88) : Qt.rgba(0, 0, 0, 0.66)
                border.width: 1
                border.color: dupMouse.containsMouse ? Commons.Color.accent : Qt.rgba(1, 1, 1, 0.26)
                Behavior on color { ColorAnimation { duration: Commons.Style.duration(110) } }

                Row {
                    id: dupRow
                    anchors.centerIn: parent
                    spacing: Commons.Style.space(4)
                    Text {
                        text: Icons.DUPLICATE
                        textFormat: Text.PlainText
                        color: "#ffffff"
                        font.family: Commons.Style.fontFamily
                        font.pixelSize: Math.max(9, Commons.Style.font.bodySmall - 1)
                        anchors.verticalCenter: parent.verticalCenter
                    }
                    Text {
                        visible: !root.editable
                        text: "Duplicate"
                        textFormat: Text.PlainText
                        color: "#ffffff"
                        font.family: Commons.Style.fontFamily
                        font.pixelSize: Math.max(9, Commons.Style.font.bodySmall - 1)
                        font.bold: true
                        anchors.verticalCenter: parent.verticalCenter
                    }
                }
                MouseArea {
                    id: dupMouse
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: root.duplicateRequested()
                }
                Ui.PanelToolTip {
                    visible: dupMouse.containsMouse
                    text: "Duplicate " + root.displayName + " as new theme"
                }
            }

            Rectangle {
                visible: root.editable
                implicitWidth: editRow.implicitWidth + Commons.Style.space(12)
                implicitHeight: Commons.Style.space(20)
                radius: Look.pillRadius(height)
                color: editMouse.containsMouse ? Qt.rgba(0, 0, 0, 0.88) : Qt.rgba(0, 0, 0, 0.66)
                border.width: 1
                border.color: editMouse.containsMouse ? Commons.Color.accent : Qt.rgba(1, 1, 1, 0.26)
                Behavior on color { ColorAnimation { duration: Commons.Style.duration(110) } }

                Row {
                    id: editRow
                    anchors.centerIn: parent
                    spacing: Commons.Style.space(4)
                    Text {
                        text: Icons.EDIT
                        textFormat: Text.PlainText
                        color: "#ffffff"
                        font.family: Commons.Style.fontFamily
                        font.pixelSize: Math.max(9, Commons.Style.font.bodySmall - 1)
                        anchors.verticalCenter: parent.verticalCenter
                    }
                    Text {
                        text: "Edit"
                        textFormat: Text.PlainText
                        color: "#ffffff"
                        font.family: Commons.Style.fontFamily
                        font.pixelSize: Math.max(9, Commons.Style.font.bodySmall - 1)
                        font.bold: true
                        anchors.verticalCenter: parent.verticalCenter
                    }
                }
                MouseArea {
                    id: editMouse
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: root.editRequested()
                }
                Ui.PanelToolTip {
                    visible: editMouse.containsMouse
                    text: "Edit " + root.displayName
                }
            }
        }

        ProgressBar {
            visible: root.busy
            active: visible
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.bottom: parent.bottom
            anchors.margins: Commons.Style.space(4)
            barHeight: Commons.Style.space(3)
        }
    }

    // Subtle hairline separator between artwork and info strip
    Rectangle {
        anchors.top: artWrap.bottom
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.leftMargin: 1
        anchors.rightMargin: 1
        height: 1
        color: Look.hairline(Commons.Color.popups.text, 0.10)
    }

    // Integrated Hero Info Footer: Active theme title, subtitle, and LED dots
    Item {
        id: footerWrap
        anchors.top: artWrap.bottom
        anchors.topMargin: 1
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.bottom: parent.bottom

        RowLayout {
            id: footerRow
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            anchors.leftMargin: Commons.Style.space(10)
            anchors.rightMargin: Commons.Style.space(10)
            spacing: Commons.Style.space(8)

            ColumnLayout {
                Layout.fillWidth: true
                spacing: Commons.Style.space(1)
                Label {
                    Layout.fillWidth: true
                    text: root.displayName
                    font.pixelSize: Commons.Style.font.body
                    font.bold: true
                    wrapMode: Text.NoWrap
                    elide: Text.ElideRight
                }
                Label {
                    Layout.fillWidth: true
                    visible: root.subtitle !== ""
                    text: root.subtitle
                    tone: "muted"
                    font.pixelSize: Math.max(9, Commons.Style.font.bodySmall - 1)
                    wrapMode: Text.NoWrap
                    elide: Text.ElideRight
                }
            }

            Row {
                id: heroDots
                visible: root.swatch.length > 0
                spacing: Commons.Style.space(4)
                Layout.preferredWidth: implicitWidth
                Layout.alignment: Qt.AlignVCenter
                Repeater {
                    model: root.swatch
                    Rectangle {
                        required property var modelData
                        width: Commons.Style.space(9)
                        height: width
                        radius: width / 2
                        color: String(modelData)
                        border.width: 1
                        border.color: Look.strongBorder(Commons.Color.popups.text, Commons.Color.popups.background)
                    }
                }
            }
        }
    }
}
