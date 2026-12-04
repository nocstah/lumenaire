pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import qs.Commons as Commons
import qs.Ui as Ui
import "../../js/Format.js" as Format

// Theme name input with live slug validation and one-click conflict resolution.
ColumnLayout {
    id: root
    property alias text: field.text
    property var names: []
    property string current: ""
    property string placeholder: "Name"
    property bool hasCursor: false
    readonly property string slug: Format.slugify(field.text)
    readonly property var issue: Format.nameIssue(field.text, names, current)
    readonly property bool ok: issue === null && slug !== "" && slug !== current
    signal accepted()

    function focusField() { field.forceActiveFocus(); field.selectAll() }
    spacing: Commons.Style.space(8)

    Ui.TextField {
        id: field
        Layout.fillWidth: true
        placeholderText: root.placeholder
        maximumLength: 64
        hasCursor: root.hasCursor
        inputMethodHints: Qt.ImhNoPredictiveText
        Accessible.name: "Theme name"
        onAccepted: if (root.ok) root.accepted()
    }

    Flow {
        Layout.fillWidth: true
        visible: root.issue !== null && root.issue.text !== ""
        spacing: Commons.Style.space(8)
        Label {
            width: Math.min(implicitWidth, parent.width)
            height: Math.max(implicitHeight, fixButton.visible ? fixButton.implicitHeight : 0)
            verticalAlignment: Text.AlignVCenter
            text: root.issue ? root.issue.text : ""
            tone: "urgent"
            font.pixelSize: Commons.Style.font.bodySmall
        }
        Action {
            id: fixButton
            visible: !!root.issue && root.issue.fix !== ""
            text: root.issue ? "Use “" + root.issue.fix + "”" : ""
            fontSize: Commons.Style.font.bodySmall
            tooltipText: "Name it " + (root.issue ? root.issue.fix : "")
            onClicked: { field.text = root.issue.fix; root.focusField() }
        }
    }
}
