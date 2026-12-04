pragma ComponentBehavior: Bound
import QtQuick
import qs.Commons as Commons
import qs.Ui as Ui
import "../../js/Look.js" as Look

// Sculpted elevated card container with soft machined corners, clear surface
// separation from the popup backdrop, subtle top inner sheen, and optional
// Omarchy accent/urgent wash gradients.
Ui.BorderSurface {
    id: root
    property bool urgent: false
    property bool accented: false
    property bool interactive: false
    property bool hovered: false
    property bool hasCursor: false
    property bool recessed: false

    radius: Look.cardRadius(Commons.Style.cornerRadius, Commons.Style.space(10))
    color: urgent ? Look.urgentSurface(Commons.Color.urgent, Commons.Color.popups.background)
         : accented ? Look.accentSurface(Commons.Color.accent, Commons.Color.popups.background)
         : interactive && (hovered || hasCursor) ? Look.surfaceHoverFill(Commons.Color.popups.text, Commons.Color.popups.background)
         : recessed ? Look.surfaceFill(Commons.Color.popups.text, Commons.Color.popups.background)
         : Look.cardFill(Commons.Color.popups.text, Commons.Color.popups.background)
    borderSpec: Commons.Border.flat(
        hasCursor ? Commons.Style.focusBorderFor(Commons.Color.popups.text, Commons.Color.accent)
        : urgent ? Look.urgentBorder(Commons.Color.urgent)
        : accented ? Look.accentBorder(Commons.Color.accent, 0.48)
        : Look.hairline(Commons.Color.popups.text, Commons.Color.popups.background), 1)

    Behavior on color { ColorAnimation { duration: Commons.Style.duration(130) } }

    // Subtle vertical wash on accented/urgent cards for tactile depth.
    Rectangle {
        anchors.fill: parent
        anchors.margins: 1
        visible: root.accented || root.urgent
        radius: Math.max(0, root.radius - 1)
        z: -1
        gradient: Gradient {
            GradientStop {
                position: 0.0
                color: Look.alpha(root.urgent ? Commons.Color.urgent : Commons.Color.accent, 0.10)
            }
            GradientStop { position: 1.0; color: "transparent" }
        }
    }

    // Subtle 1 px top edge highlight giving physical elevation without heavy shadows.
    Rectangle {
        visible: !root.recessed
        anchors.top: parent.top
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.topMargin: 1
        anchors.leftMargin: Math.max(2, root.radius * 0.6)
        anchors.rightMargin: Math.max(2, root.radius * 0.6)
        height: 1
        color: Look.topSheen(Commons.Color.popups.background)
    }
}
