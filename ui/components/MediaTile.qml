pragma ComponentBehavior: Bound
import QtQuick
import qs.Commons as Commons
import qs.Ui as Ui
import "../../js/Format.js" as Format
import "../../js/Look.js" as Look

// Media library / files / theme picker tile with aspect-matched thumbnail,
// active ring when currently assigned, hover/cursor ring, and compact metadata.
Item {
    id: root
    property var item: ({})
    property real cellWidth: Commons.Style.space(104)
    property real aspect: 1
    property bool round: false
    property bool current: false
    property bool inUse: false
    property string screenName: ""
    signal chosen()

    readonly property bool hot: mouse.containsMouse || current
    readonly property string fit: Format.fitState(item.fit)
    readonly property string fullText: Format.tileLine(item)
    readonly property string line: metrics.advanceWidth(fullText) <= cellWidth ? fullText : Format.tileLineShort(item)
    readonly property string tip: {
        const bits = []
        if (item.title) bits.push(String(item.title))
        const dims = Number(item.w) > 0 && Number(item.h) > 0 ? item.w + "×" + item.h : ""
        const what = [Format.mediaKindWord(item.kind), Format.clipLength(item.duration), dims].filter(x => x).join(" · ")
        if (what) bits.push(what)
        if (fit !== "unknown") bits.push(Format.fitTip(item.fit, screenName))
        const used = Format.list(item.in_use) || []
        if (used.length) bits.push("In " + used.map(n => Format.themeName(n)).join(", "))
        if (inUse) bits.push("On this screen now")
        return bits.join("\n")
    }
    implicitHeight: pic.height + Commons.Style.space(4) + words.implicitHeight
    Accessible.role: Accessible.Button
    Accessible.name: (item.title ? String(item.title) + ", " : "") + line + (inUse ? ", on this screen now" : "")
    Accessible.onPressAction: root.chosen()

    MediaThumb {
        id: pic
        width: root.cellWidth
        height: Math.round(root.cellWidth / Math.max(0.1, root.aspect))
        source: String(root.item.thumb || "")
        thumbState: String(root.item.thumb_state || "")
        fit: root.fit === "poor" ? "contain" : "cover"
        round: root.round
        glyph: Format.mediaGlyph(root.item.kind)
        ring: root.inUse ? "changed" : ""

        Rectangle {
            anchors.fill: parent
            anchors.margins: -Commons.Style.space(3)
            visible: root.hot
            radius: pic.round ? width / 2 : Look.outerRadius(pic.radius, Commons.Style.space(3))
            color: "transparent"
            border.width: root.current ? Math.max(1, Commons.Style.space(2)) : 1
            border.color: root.current
                ? Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.58)
                : Commons.Style.focusBorderFor(Commons.Color.popups.text, Commons.Color.accent)
        }
    }

    FontMetrics {
        id: metrics
        font.family: Commons.Style.fontFamily
        font.pixelSize: Commons.Style.font.bodySmall
    }

    Label {
        id: words
        y: pic.height + Commons.Style.space(4)
        width: root.cellWidth
        text: root.line
        tone: root.inUse ? "accent" : "muted"
        font.pixelSize: Commons.Style.font.bodySmall
        wrapMode: Text.NoWrap
        elide: Text.ElideRight
        Accessible.ignored: true
    }

    MouseArea {
        id: mouse
        anchors.fill: parent
        hoverEnabled: true
        cursorShape: Qt.PointingHandCursor
        onClicked: root.chosen()
    }
    Ui.PanelToolTip {
        visible: mouse.containsMouse && root.tip !== ""
        text: root.tip
    }
}
