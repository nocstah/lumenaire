pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import qs.Commons as Commons
import qs.Ui as Ui
import "../../js/Format.js" as Format
import "../../js/Icons.js" as Icons
import "../../js/Light.js" as Light
import "../../js/Look.js" as Look

// Sculpted Theme Card: full uncropped widescreen ThemeArt on top (showing all
// 5 fans, 10:00 clock & screen readouts intact) with floating top-left status
// pill + hover Edit/More action pills, over an integrated sleek footer bar
// displaying the theme name, optional coverage note, and LED swatch dots.
Item {
    id: root
    property var theme: ({})
    property string themeState: ""
    property int busyElapsed: 0
    property bool selected: false
    property bool current: false
    property bool editable: false
    property bool duplicable: false
    property real cardWidth: Commons.Style.space(190)
    signal activated()
    signal editRequested()
    signal duplicateRequested()
    signal menuRequested()

    readonly property string displayName: Format.themeName(theme.name)
    readonly property var fit: Format.coverageChip(theme.coverage)
    readonly property var swatch: {
        const s = theme && theme.swatch
        if (!s || !s.length) return []
        const out = []
        for (let i = 0; i < Math.min(4, s.length); i++) out.push(String(s[i]))
        return out
    }
    readonly property bool hasDraft: !!theme.draft && typeof theme.draft === "object"
    readonly property string stateText: themeState === "active" ? Icons.CHECK + " Active"
        : themeState === "applying" ? "Applying… " + Format.mmss(busyElapsed, true)
        : themeState === "queued" ? "Queued"
        : themeState === "saved" ? "Applies later"
        : themeState === "failed" ? "Failed"
        : themeState === "night" ? Icons.MOON + " Night"
        : hasDraft ? "Draft"
        : ""
    readonly property string stateTip: themeState === "saved" ? "Saved: it goes on when the lights come back on."
        : themeState === "failed" ? "The last apply failed. Click to try again."
        : themeState === "night" ? "Your night theme." : ""
    // `moving` (v1.6): the effect this theme moves with.
    readonly property string movingTip: theme.moving ? "Moving light: " + Light.title(theme.moving) : ""
    readonly property string note: fit ? fit.text : ""
    readonly property bool hot: mouse.containsMouse || current || editBtn.over || dupBtn.over || moreBtn.over
    readonly property int cardR: Look.cardRadius(Commons.Style.cornerRadius, Commons.Style.space(10))
    readonly property int artH: Math.max(Commons.Style.space(68), Math.round((cardWidth - 2) * Icons.PREVIEW_ASPECT))
    readonly property int footerH: footerCol.implicitHeight + Commons.Style.space(7) * 2
    readonly property color onAccent: Look.onFill(Commons.Color.accent, Commons.Color.background, Commons.Color.foreground)
    readonly property color onUrgent: Look.onFill(Commons.Color.urgent, Commons.Color.background, Commons.Color.foreground)

    implicitWidth: cardWidth
    implicitHeight: artH + footerH + 3
    Accessible.role: Accessible.Button
    Accessible.name: displayName + " theme" + (stateText ? ", " + stateText.replace(/^\S+ /, "").toLowerCase() : "")
        + (hasDraft ? ", draft" : "") + (fit ? ", " + fit.text.toLowerCase() : "")
    Accessible.description: [movingTip, fit ? fit.tip : ""].filter(x => x !== "").join(". ")
    Accessible.onPressAction: root.activated()

    // Outer sculpted card surface
    SurfaceCard {
        id: cardBg
        anchors.fill: parent
        accented: root.selected
        interactive: true
        hovered: root.hot
        hasCursor: root.current
    }

    // Top uncropped preview artwork
    Item {
        id: artWrap
        x: 1
        y: 1
        width: root.cardWidth - 2
        height: root.artH

        ThemeArt {
            anchors.fill: parent
            theme: root.theme
            customRadius: Math.max(0, root.cardR - 1)
            topOnly: true
            borderless: true
            cover: false
        }

        // Subtle scrim only when hovered/applying so badges & action pills pop
        Rectangle {
            anchors.fill: parent
            radius: Math.max(0, root.cardR - 1)
            color: Qt.rgba(0, 0, 0, root.themeState === "applying" ? 0.28 : root.hot ? 0.16 : 0)
            Behavior on color { ColorAnimation { duration: Commons.Style.duration(120) } }
        }

        // Top-left floating status badge pill
        Rectangle {
            visible: root.stateText !== ""
            anchors.top: parent.top
            anchors.left: parent.left
            anchors.margins: Commons.Style.space(5)
            implicitWidth: badgeTxt.implicitWidth + Commons.Style.space(10)
            implicitHeight: Commons.Style.space(19)
            radius: Look.pillRadius(height)
            color: root.themeState === "active" || root.themeState === "applying" ? Commons.Color.accent
                 : root.themeState === "failed" ? Commons.Color.urgent
                 : Qt.rgba(0, 0, 0, 0.72)
            border.width: root.themeState === "active" || root.themeState === "applying" || root.themeState === "failed" ? 0 : 1
            border.color: root.hasDraft ? Look.alpha(Commons.Color.accent, 0.78) : Qt.rgba(1, 1, 1, 0.24)

            Text {
                id: badgeTxt
                anchors.centerIn: parent
                text: root.stateText
                textFormat: Text.PlainText
                color: root.themeState === "active" || root.themeState === "applying" ? root.onAccent
                     : root.themeState === "failed" ? root.onUrgent
                     : "#ffffff"
                font.family: Commons.Style.fontFamily
                font.pixelSize: Math.max(9, Commons.Style.font.bodySmall - 1)
                font.bold: true
                wrapMode: Text.NoWrap
            }
        }

        // Integrated progress bar at bottom edge of preview while applying
        ProgressBar {
            visible: root.themeState === "applying"
            active: visible
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.bottom: parent.bottom
            anchors.margins: Commons.Style.space(4)
            barHeight: Commons.Style.space(3)
        }
    }

    // Crisp hairline between art and footer strip
    Rectangle {
        x: 1
        y: artWrap.y + artWrap.height
        width: root.cardWidth - 2
        height: 1
        color: Look.hairline(Commons.Color.popups.text, 0.09)
    }

    // Integrated Card Footer Strip: Theme Name + LED Swatch Dots
    Item {
        x: 1
        y: artWrap.y + artWrap.height + 1
        width: root.cardWidth - 2
        height: root.footerH

        Row {
            id: swatchDots
            visible: root.swatch.length > 0
            anchors.right: parent.right
            anchors.rightMargin: Commons.Style.space(8)
            anchors.verticalCenter: parent.verticalCenter
            spacing: Commons.Style.space(3)
            Repeater {
                model: root.swatch
                Rectangle {
                    required property var modelData
                    width: Commons.Style.space(7)
                    height: width
                    radius: width / 2
                    color: String(modelData)
                    border.width: 1
                    border.color: Look.strongBorder(Commons.Color.popups.text, Commons.Color.popups.background)
                }
            }
        }

        ColumnLayout {
            id: footerCol
            anchors.left: parent.left
            anchors.leftMargin: Commons.Style.space(8)
            anchors.right: swatchDots.visible ? swatchDots.left : parent.right
            anchors.rightMargin: Commons.Style.space(6)
            anchors.verticalCenter: parent.verticalCenter
            spacing: 0

            Label {
                id: nameLabel
                Layout.fillWidth: true
                text: root.displayName
                tone: root.selected ? "accent" : "text"
                font.pixelSize: Commons.Style.font.bodySmall
                font.bold: true
                wrapMode: Text.NoWrap
                elide: Text.ElideRight
            }
            Label {
                Layout.fillWidth: true
                visible: root.note !== ""
                text: root.note
                tone: "muted"
                font.pixelSize: Math.max(9, Commons.Style.font.bodySmall - 1)
                wrapMode: Text.NoWrap
                elide: Text.ElideRight
            }
        }
    }

    // Active / cursor outer border ring
    Rectangle {
        anchors.fill: parent
        visible: root.selected
        radius: root.cardR
        color: "transparent"
        border.width: Math.max(2, Commons.Style.space(2))
        border.color: Commons.Color.accent
    }
    Rectangle {
        anchors.fill: parent
        anchors.margins: -Commons.Style.space(3)
        visible: root.current
        radius: Look.outerRadius(root.cardR, Commons.Style.space(3))
        color: "transparent"
        border.width: Math.max(2, Commons.Style.space(2))
        border.color: Commons.Color.accent
    }

    MouseArea {
        id: mouse
        anchors.fill: parent
        hoverEnabled: true
        acceptedButtons: Qt.LeftButton | Qt.RightButton
        cursorShape: Qt.PointingHandCursor
        onClicked: function(m) {
            if (m.button === Qt.RightButton) root.menuRequested()
            else root.activated()
        }
    }

    // Frosted top-right quick actions on hover / cursor
    Row {
        anchors.top: artWrap.top
        anchors.right: artWrap.right
        anchors.margins: Commons.Style.space(5)
        spacing: Commons.Style.space(4)

        IconButton {
            id: editBtn
            property bool over: false
            visible: root.editable && root.hot
            backdrop: true
            side: (Math.round(Commons.Style.space(23)) | 1)
            iconSize: Commons.Style.font.bodySmall
            glyph: Icons.EDIT
            tooltipText: "Edit " + root.displayName
            onHovered: function(h) { over = h }
            onClicked: root.editRequested()
        }
        IconButton {
            id: dupBtn
            property bool over: false
            visible: root.duplicable && root.hot
            backdrop: true
            side: (Math.round(Commons.Style.space(23)) | 1)
            iconSize: Commons.Style.font.bodySmall
            glyph: Icons.DUPLICATE
            tooltipText: "Duplicate " + root.displayName + " as new theme"
            onHovered: function(h) { over = h }
            onClicked: root.duplicateRequested()
        }
        IconButton {
            id: moreBtn
            property bool over: false
            visible: root.hot
            backdrop: true
            side: (Math.round(Commons.Style.space(23)) | 1)
            iconSize: Commons.Style.font.bodySmall
            glyph: Icons.MORE
            tooltipText: "More options for " + root.displayName
            onHovered: function(h) { over = h }
            onClicked: root.menuRequested()
        }
    }

    Ui.PanelToolTip {
        readonly property string full: [nameLabel.truncated ? root.displayName : "", root.stateTip, root.movingTip, root.fit ? root.fit.tip : ""].filter(x => x !== "").join("\n")
        visible: mouse.containsMouse && !editBtn.over && !dupBtn.over && !moreBtn.over && full !== ""
        text: full
    }
}
