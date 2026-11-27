import QtQuick
import qs.Commons
import qs.Ui

// The popup that hangs under the bar icon. The widget owns the button; this
// file only supplies the window and hands the content the service to read
// and command.
Panel {
  id: root
  moduleName: "drfreema.standup"
  // One IPC target is enough for the plugin and the service owns it, so the
  // panel's generic open/close handlers stay off.
  manageIpc: false

  property var anchorItem: null
  property var hostWidget: null
  property var service: null

  // The bar identifies the panel by the widget mounted in its slot, not this
  // nested item, so it has to be forwarded explicitly.
  readonly property var barIdentity: hostWidget || root

  KeyboardPanel {
    id: popup
    anchorItem: root.anchorItem
    owner: root.barIdentity
    bar: root.bar
    open: root.opened
    centerOnBar: false
    focusTarget: popup.loadedContent
    contentWidth: popup.fittedContentWidth(Style.space(360))
    contentHeight: popup.fittedContentHeight(popup.loadedContentHeight)

    content: PanelContent {
      bar: root.bar
      service: root.service
      onCloseRequested: root.close()
    }
  }
}
