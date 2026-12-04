pragma ComponentBehavior: Bound
import QtQuick
import qs.Commons as Commons
import qs.Ui as Ui
import "../../js/Format.js" as Format
import "../../js/Look.js" as Look

// Single LCD screen tile on the case map: MediaThumb at the screen's aspect
// ratio, subtle bottom short-name badge for instant visual orientation, live
// progress bar & percentage while a prepare job runs, and hover/cursor ring.
Item {
    id: root
    property var screen: ({})
    property var job: null
    property bool failed: false
    property bool current: false
    property string line: ""
    signal activated()

    readonly property bool running: Format.jobRunning(job)
    readonly property bool hot: mouse.containsMouse || current
    readonly property bool managed: screen.managed !== false
    readonly property var media: screen.media || null
    readonly property string thumb: screen.modes && screen.modes.current === "template" && screen.template
        ? String(screen.template.thumb || "")
        : media ? String(media.thumb || "") : ""
    readonly property string shortLabel: Format.screenShort(screen)
    readonly property bool hasPct: running && job && ["probing", "estimating", "encoding", "finishing"].indexOf(String(job.state)) >= 0

    Accessible.role: Accessible.Button
    Accessible.name: shortLabel + " screen" + (screen.changed ? ", changed" : "") + (failed ? ", failed" : "")
        + (running ? ", " + Format.jobText(job).toLowerCase() : "")
    Accessible.onPressAction: root.activated()

    MediaThumb {
        id: pic
        anchors.fill: parent
        source: root.thumb
        thumbState: root.media ? String(root.media.thumb_state || "") : ""
        round: root.screen.shape === "round"
        glyph: Format.screenGlyph(root.screen.kind)
        ring: root.screen.changed ? "changed" : ""
        fit: root.media && ["poor", "cropped"].indexOf(Format.fitState(root.media.fit)) >= 0 ? "contain" : "cover"
        dim: root.running ? 0.62 : 0
        opacity: root.managed ? 1 : 0.45
    }

    // Subtle bottom short-name badge so every screen is identifiable at a glance.
    Rectangle {
        visible: !root.running && root.shortLabel !== "" && root.width >= Commons.Style.space(34)
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.bottom: parent.bottom
        anchors.bottomMargin: pic.round ? Commons.Style.space(4) : Commons.Style.space(3)
        width: Math.min(parent.width - Commons.Style.space(6), badgeText.implicitWidth + Commons.Style.space(8))
        height: badgeText.implicitHeight + Commons.Style.space(2)
        radius: Look.cappedRadius(Commons.Style.cornerRadius, height / 2)
        color: Qt.rgba(0, 0, 0, 0.64)
        Text {
            id: badgeText
            anchors.centerIn: parent
            width: parent.width - Commons.Style.space(4)
            text: root.shortLabel
            textFormat: Text.PlainText
            color: "#f5f5f5"
            font.family: Commons.Style.fontFamily
            font.pixelSize: Math.max(9, Commons.Style.font.bodySmall - 1)
            horizontalAlignment: Text.AlignHCenter
            elide: Text.ElideRight
        }
    }

    // Hover & keyboard cursor outer ring.
    Rectangle {
        anchors.fill: parent
        anchors.margins: -Commons.Style.space(3)
        visible: root.hot && root.managed
        radius: pic.round ? width / 2 : Look.outerRadius(pic.radius, Commons.Style.space(3))
        color: "transparent"
        border.width: root.current ? Math.max(1, Commons.Style.space(2)) : 1
        border.color: root.current
            ? Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.58)
            : Commons.Style.focusBorderFor(Commons.Color.popups.text, Commons.Color.accent)
    }

    // Running prepare job progress readout + hairline bar.
    Column {
        visible: root.running
        anchors.centerIn: parent
        width: parent.width - Commons.Style.space(8)
        spacing: Commons.Style.space(3)
        Label {
            anchors.horizontalCenter: parent.horizontalCenter
            text: root.hasPct ? Format.jobPercent(root.job) + " %" : "…"
            font.pixelSize: Commons.Style.font.bodySmall
            font.bold: true
            wrapMode: Text.NoWrap
            Accessible.ignored: true
        }
        ProgressBar {
            width: parent.width
            active: root.running
            value: root.hasPct ? Format.jobPercent(root.job) / 100 : -1
            barHeight: 2
        }
    }

    // Failure badge dot.
    Rectangle {
        visible: root.failed
        width: Commons.Style.space(8)
        height: width
        radius: width / 2
        x: pic.round ? parent.width * 0.85 - width / 2 : parent.width - width / 2 - Commons.Style.space(1)
        y: pic.round ? parent.height * 0.15 - height / 2 : -height / 2 + Commons.Style.space(1)
        color: Commons.Color.urgent
        border.width: 1
        border.color: Commons.Color.background
    }

    MouseArea {
        id: mouse
        anchors.fill: parent
        hoverEnabled: true
        enabled: root.managed
        cursorShape: Qt.PointingHandCursor
        onClicked: root.activated()
    }
    MouseArea {
        id: tipArea
        anchors.fill: parent
        visible: !root.managed
        hoverEnabled: true
        acceptedButtons: Qt.NoButton
    }
    Ui.PanelToolTip {
        visible: mouse.containsMouse || tipArea.containsMouse
        text: Format.tileTip(root.screen, root.line)
    }
}
