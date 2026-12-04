pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import qs.Commons as Commons
import qs.Ui as Ui
import "../../js/Format.js" as Format
import "../../js/Look.js" as Look

// Elevated "Show on case" live preview status card inside the theme editor.
SurfaceCard {
    id: root
    required property var service
    property string themeName: ""
    property string cursorKey: ""
    signal register(string key, Item item)

    readonly property bool hasService: service !== null && service !== undefined
    readonly property bool lightsOn: hasService && service.lights === "on"
    readonly property bool unmeasured: hasService && service.previewUnmeasured === true
    readonly property bool enabledPref: hasService && service.previewEnabled === true
    readonly property var line: !hasService ? { text: "", level: "", action: "", tip: "" }
        : Format.previewStatus(service.preview, {
            enabled: enabledPref, countdown: Number(service.previewCountdown), idleLeft: Number(service.previewIdleLeft),
            lightsOn: lightsOn, theme: themeName, busyLabel: service.busyLabel || "", unmeasured: unmeasured,
            command: String(service.previewCheckCommand || ""), editing: service.editPending === true })
    readonly property bool switchOn: enabledPref && lightsOn && !unmeasured
    readonly property bool isLive: line.text === "Live" || line.text.indexOf("Stops in ") === 0

    urgent: line.level === "urgent"
    accented: isLive
    implicitHeight: body.implicitHeight + Commons.Style.space(10) * 2
    Layout.fillWidth: true

    ColumnLayout {
        id: body
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.top: parent.top
        anchors.margins: Commons.Style.space(10)
        spacing: Commons.Style.space(8)

        RowLayout {
            Layout.fillWidth: true
            spacing: Commons.Style.space(8)

            Item {
                Layout.fillWidth: true
                implicitHeight: words.implicitHeight
                ColumnLayout {
                    id: words
                    width: parent.width
                    spacing: Commons.Style.space(2)
                    Label {
                        text: "Show on case"
                        font.bold: root.isLive
                        Layout.fillWidth: true
                        wrapMode: Text.NoWrap
                    }
                    RowLayout {
                        Layout.fillWidth: true
                        spacing: Commons.Style.space(5)
                        Rectangle {
                            visible: root.isLive || root.line.level === "urgent"
                            width: Commons.Style.space(6)
                            height: width
                            radius: width / 2
                            color: root.line.level === "urgent" ? Commons.Color.urgent : Commons.Color.accent
                            Layout.alignment: Qt.AlignVCenter
                        }
                        Label {
                            Layout.fillWidth: true
                            text: root.line.text
                            tone: root.line.level === "urgent" ? "urgent" : root.isLive ? "accent" : "muted"
                            font.pixelSize: Commons.Style.font.bodySmall
                            wrapMode: Text.NoWrap
                            elide: Text.ElideRight
                        }
                    }
                }
                MouseArea { id: lineMouse; anchors.fill: parent; hoverEnabled: true; acceptedButtons: Qt.NoButton }
                Ui.PanelToolTip { visible: lineMouse.containsMouse && root.line.tip !== ""; text: root.line.tip }
            }

            Item {
                id: previewSwitch
                implicitWidth: pvTrack.width
                implicitHeight: Math.max(pvTrack.height, Commons.Style.space(24))
                enabled: root.lightsOn && !root.unmeasured
                opacity: enabled ? 1 : 0.45
                Layout.alignment: Qt.AlignVCenter
                Accessible.role: Accessible.CheckBox
                Accessible.name: "Show on case" + (root.switchOn ? ", on" : ", off")
                Accessible.onPressAction: if (enabled) root.service.setPreviewEnabled(!root.enabledPref)
                Component.onCompleted: root.register("preview", previewSwitch)

                Rectangle {
                    id: pvTrack
                    anchors.centerIn: parent
                    width: Commons.Style.space(34)
                    height: Commons.Style.space(18)
                    radius: height / 2
                    color: root.switchOn ? Commons.Color.accent : Look.hairline(Commons.Color.popups.text, 0.24)
                    border.width: root.cursorKey === "preview" ? 1 : 0
                    border.color: Commons.Style.focusBorderFor(Commons.Color.popups.text, Commons.Color.accent)
                    Behavior on color { ColorAnimation { duration: Commons.Style.duration(140) } }

                    Rectangle {
                        readonly property color onAccent: Look.onFill(Commons.Color.accent, Commons.Color.background, Commons.Color.foreground)
                        width: pvTrack.height - 4
                        height: width
                        radius: width / 2
                        y: 2
                        x: root.switchOn ? pvTrack.width - width - 2 : 2
                        color: root.switchOn ? onAccent : Commons.Color.popups.text
                        Behavior on x { NumberAnimation { duration: Commons.Style.duration(150); easing.type: Easing.OutCubic } }
                    }
                }
                MouseArea {
                    anchors.fill: parent
                    anchors.margins: -Commons.Style.space(4)
                    enabled: previewSwitch.enabled
                    cursorShape: Qt.PointingHandCursor
                    onClicked: root.service.setPreviewEnabled(!root.enabledPref)
                }
            }
        }

        Action {
            visible: root.line.action !== ""
            text: root.line.action === "copy" ? "Copy command"
                : root.line.action === "keep" ? "Keep showing"
                : root.line.action === "again" ? (root.line.level === "urgent" ? "Try again" : "Show again") : ""
            enabled: root.line.action !== "again" || root.lightsOn
            tooltipText: root.line.action === "copy"
                ? String(root.service.previewCheckCommand || "") + "\nIt asks before each lighting step and puts your look back." : ""
            onClicked: {
                if (root.line.action === "copy") root.service.copyPreviewCheckCommand()
                else if (root.line.action === "keep") root.service.keepPreviewing()
                else if (root.line.action === "again") root.service.previewNow()
            }
        }
    }
}
