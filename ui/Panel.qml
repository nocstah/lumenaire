pragma ComponentBehavior: Bound
import QtQuick
import qs.Commons as Commons
import qs.Ui as Ui
import "../js/Icons.js" as Icons

// Bar-anchored popup using Ui.KeyboardPanel's lazy `content` Component so
// multi-monitor setups instantiate zero panel QML until first open.
Ui.Panel {
    id: root
    moduleName: "io.github.nocstah.lumenaire"
    manageIpc: false
    property var anchorItem: null
    property var hostWidget: null
    property var service: null
    property bool counted: false
    readonly property Item contentView: popup.loadedContent

    function syncCount() {
        if (!service) return
        if (opened && !counted) { counted = true; service.panelOpened(); service.ackFailure() }
        else if (!opened && counted) { counted = false; service.panelClosed() }
    }
    onOpenedChanged: syncCount()
    onServiceChanged: { counted = false; syncCount() }
    Component.onDestruction: if (counted && service) service.panelClosed()

    Ui.KeyboardPanel {
        id: popup
        anchorItem: root.anchorItem
        owner: root.hostWidget || root
        bar: root.bar
        open: root.opened
        focusTarget: popup.loadedContent
        contentWidth: popup.fittedContentWidth(Commons.Style.space(Icons.PANEL_WIDTH))
        contentHeight: popup.fittedContentHeight(popup.loadedContentHeight, Commons.Style.space(Icons.PANEL_MAX_HEIGHT))
        content: Component {
            LightsContent {
                anchors.fill: parent
                service: root.service
                shown: root.opened
                onCloseRequested: root.close()
                onTabRequested: function(direction) { root.switchPanel(direction) }
            }
        }
    }
}
