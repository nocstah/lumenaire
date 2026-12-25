pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import qs.Commons as Commons
import qs.Ui as Ui
import "../../js/Icons.js" as Icons
import "../../js/Look.js" as Look

// Calm status notice plate: glyph, one clear sentence, up to two actions,
// optional dismiss icon, and optional inline progress bar (for running applies
// or media preparation jobs).
SurfaceCard {
    id: root
    property string text: ""
    property string level: "info"            // info | urgent
    property string glyph: ""
    property string detail: ""               // one muted line under it: why
    property string tooltipText: ""          // the rest, for who asks
    property var actions: []
    property bool dismissable: false
    property bool busy: false
    property real progress: -1               // 0..1 determinate, or -1 indeterminate when busy
    signal action(string key)
    signal dismissed()

    readonly property var shown: (actions || []).slice(0, 2)
    readonly property int pad: Commons.Style.space(12)

    urgent: level === "urgent"
    implicitHeight: body.implicitHeight + Commons.Style.space(12) * 2
    Accessible.role: Accessible.AlertMessage
    Accessible.name: text
    Accessible.description: [detail, tooltipText].filter(x => x !== "").join("\n")

    MouseArea { id: plate; anchors.fill: parent; hoverEnabled: true; acceptedButtons: Qt.NoButton }
    Ui.PanelToolTip { visible: plate.containsMouse && root.tooltipText !== ""; text: root.tooltipText }

    RowLayout {
        id: body
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.top: parent.top
        anchors.leftMargin: root.pad
        anchors.rightMargin: root.dismissable ? Commons.Style.space(4) : root.pad
        anchors.topMargin: Commons.Style.space(12)
        spacing: Commons.Style.space(8)

        Label {
            text: root.glyph !== "" ? root.glyph : root.urgent ? Icons.ALERT : Icons.INFO
            tone: root.urgent ? "urgent" : root.busy ? "accent" : "muted"
            font.pixelSize: Commons.Style.font.title
            wrapMode: Text.NoWrap
            Layout.alignment: Qt.AlignTop
            Accessible.ignored: true
        }

        ColumnLayout {
            Layout.fillWidth: true
            Layout.alignment: Qt.AlignTop
            spacing: Commons.Style.space(8)

            ColumnLayout {
                Layout.fillWidth: true
                spacing: Commons.Style.space(2)
                Label {
                    Layout.fillWidth: true
                    text: root.text
                }
                Label {
                    Layout.fillWidth: true
                    visible: root.detail !== ""
                    text: root.detail
                    tone: "muted"
                    font.pixelSize: Commons.Style.font.bodySmall
                    maximumLineCount: 3
                    elide: Text.ElideRight
                }
            }
            ProgressBar {
                Layout.fillWidth: true
                visible: root.busy || root.progress >= 0
                active: root.busy || root.progress >= 0
                value: root.progress
                urgent: root.urgent
            }
            Flow {
                Layout.fillWidth: true
                visible: root.shown.length > 0
                spacing: Commons.Style.space(8)
                Repeater {
                    model: root.shown
                    Action {
                        required property var modelData
                        pill: true
                        text: String(modelData.label || "")
                        kind: String(modelData.kind || "secondary")
                        fontSize: Commons.Style.font.bodySmall
                        horizontalPadding: Commons.Style.space(11)
                        verticalPadding: Commons.Style.space(4)
                        enabled: modelData.enabled !== false
                        tooltipText: String(modelData.tip || "")
                        onClicked: root.action(String(modelData.key))
                    }
                }
            }
        }

        IconButton {
            visible: root.dismissable
            glyph: Icons.CLOSE
            tooltipText: "Dismiss"
            Layout.alignment: Qt.AlignTop
            Layout.topMargin: -Commons.Style.space(4)
            onClicked: root.dismissed()
        }
    }
}
