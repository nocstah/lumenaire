pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls as Controls
import QtQuick.Layouts
import qs.Commons as Commons
import qs.Ui as Ui
import "../../js/Look.js" as Look

// Centered confirmation / rename dialog anchored safely to the page root.
// Supports Left/Right/Tab button focus and defaults focus to Cancel when
// `confirmKind === "danger"` so an accidental Enter cannot destroy a theme.
Controls.Popup {
    id: root
    property string title: ""
    property string question: ""
    property bool askName: false
    property string nameText: ""
    property var names: []
    property string current: ""
    property string confirmText: ""
    property string confirmKind: "primary"   // primary | danger | secondary
    property string cancelText: "Cancel"
    property bool confirmEnabled: true
    property int focusedBtn: 1               // 0 = cancel, 1 = confirm
    signal confirmed(string name)

    function openDialog() {
        if (askName) nameField.text = nameText
        focusedBtn = confirmKind === "danger" ? 0 : 1
        place()
        open()
    }
    function bottomY() { return opened ? y + height : 0 }
    function place() {
        const host = root.parent
        if (!host) return
        x = Math.max(Commons.Style.space(8), Math.round((host.width - implicitWidth) / 2))
        const winH = host.Window.window ? Math.min(host.height, host.Window.window.height - Commons.Style.space(28)) : host.height
        y = Math.max(Commons.Style.space(24), Math.round((winH - implicitHeight) * 0.35))
    }
    function submit() {
        if (!confirmEnabled || (askName && !nameField.ok)) return
        const n = askName ? nameField.slug : ""
        close()
        confirmed(n)
    }

    modal: true
    dim: true
    focus: true
    padding: Commons.Style.space(14)
    closePolicy: Controls.Popup.CloseOnEscape | Controls.Popup.CloseOnPressOutside
    implicitWidth: parent ? Math.min(Commons.Style.space(324), Math.max(Commons.Style.space(240), parent.width - Commons.Style.space(24))) : Commons.Style.space(308)
    onAboutToShow: place()
    onImplicitWidthChanged: if (opened) place()
    onImplicitHeightChanged: if (opened) place()
    onOpened: {
        place()
        if (askName) nameField.focusField()
        else dialogScope.forceActiveFocus()
    }

    Controls.Overlay.modal: Rectangle {
        color: Qt.rgba(0, 0, 0, 0.35)
    }

    background: Ui.BorderSurface {
        color: Commons.Color.background
        radius: Look.cardRadius(Commons.Style.cornerRadius, Commons.Style.space(12))
        borderSpec: Commons.Border.flat(
            root.confirmKind === "danger"
                ? Look.urgentBorder(Commons.Color.urgent, 0.55)
                : Qt.tint(Commons.Color.background, Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.22)),
            1)
    }

    contentItem: FocusScope {
        id: dialogScope
        implicitWidth: body.implicitWidth
        implicitHeight: body.implicitHeight
        Keys.onPressed: function(event) {
            if (event.key === Qt.Key_Left || event.text === "h" || event.key === Qt.Key_Backtab) {
                root.focusedBtn = 0; event.accepted = true
            } else if (event.key === Qt.Key_Right || event.text === "l" || event.key === Qt.Key_Tab) {
                root.focusedBtn = root.confirmText !== "" ? 1 : 0; event.accepted = true
            } else if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) {
                if (root.focusedBtn === 0 || root.confirmText === "") root.close()
                else root.submit()
                event.accepted = true
            }
        }

        ColumnLayout {
            id: body
            width: parent.width
            spacing: Commons.Style.space(12)

            Label {
                visible: root.title !== ""
                Layout.fillWidth: true
                text: root.title
                font.bold: true
                font.pixelSize: Commons.Style.font.subtitle
            }

            Label {
                Layout.fillWidth: true
                text: root.question
            }

            NameField {
                id: nameField
                Layout.fillWidth: true
                visible: root.askName
                names: root.names
                current: root.current
                onAccepted: root.submit()
            }

            RowLayout {
                Layout.fillWidth: true
                spacing: Commons.Style.space(8)
                Item { Layout.fillWidth: true }
                Action {
                    text: root.cancelText
                    hasCursor: !root.askName && root.focusedBtn === 0
                    onClicked: root.close()
                }
                Action {
                    text: root.confirmText
                    kind: root.confirmKind
                    visible: root.confirmText !== ""
                    enabled: root.confirmEnabled && (!root.askName || nameField.ok)
                    hasCursor: !root.askName && root.focusedBtn === 1
                    onClicked: root.submit()
                }
            }
        }
    }
}
