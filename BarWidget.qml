import QtQuick
import Quickshell
import qs.Commons
import qs.Commons as Commons
import qs.Ui

// The bar icon. It never owns the schedule; it reads the single service and
// opens a panel that talks to the same object. Left click opens the panel,
// right click pauses or resumes, middle click sends a reminder right away so
// the notification can be tried without waiting half an hour.
BarWidget {
  id: root
  moduleName: "drfreema.standup"

  readonly property string pluginId: "drfreema.standup"
  readonly property string icon: "\uF0583"

  // serviceFor() reads the shell's service map, so this binding fills in as
  // soon as the service has been created.
  readonly property var service: root.bar && root.bar.shell
    ? root.bar.shell.serviceFor(root.pluginId)
    : null

  readonly property bool running: !!root.service && root.service.enabled === true
  readonly property bool due: !!root.service && root.service.due === true

  property var strings: Commons.Translations {
    directory: Qt.resolvedUrl("i18n")
  }

  readonly property string tooltip: {
    if (!root.service) return root.strings.t("bar.loading", "Stand Up")
    if (root.service.due)
      return root.strings.t("bar.due", "Time to get up and walk")
    if (!root.service.enabled)
      return root.strings.t("bar.paused", "Paused — right-click to turn on")
    var minutes = Math.max(1, Math.ceil(Number(root.service.remainingSeconds) / 60))
    return root.strings.tn("bar.tooltip", minutes)
      .arg(Commons.I18n.formatNumber(minutes))
  }

  // The bar's panel contract: shell.summon/hide/toggle routes a bar-widget
  // through these four members.
  property bool openPending: false

  readonly property bool opened: panelLoader.item ? panelLoader.item.opened === true : false

  function open() {
    if (panelLoader.item) panelLoader.item.open()
    else openPending = true
  }

  function close() {
    openPending = false
    if (panelLoader.item) panelLoader.item.close()
  }

  function togglePanel() {
    if (root.opened) root.close()
    else root.open()
  }

  function injectPanel() {
    var target = panelLoader.item
    if (!target) return
    if ("bar" in target) target.bar = root.bar
    if ("service" in target) target.service = root.service
    if ("settings" in target) target.settings = root.settings
    if ("anchorItem" in target) target.anchorItem = button
    if ("hostWidget" in target) target.hostWidget = root
  }

  onBarChanged: injectPanel()
  onSettingsChanged: injectPanel()
  onServiceChanged: injectPanel()

  implicitWidth: button.implicitWidth
  implicitHeight: button.implicitHeight

  Loader {
    id: panelLoader
    active: true
    source: Qt.resolvedUrl("Panel.qml")
    visible: false
    onLoaded: {
      root.injectPanel()
      Qt.callLater(root.injectPanel)
      if (root.openPending) {
        root.openPending = false
        root.open()
      }
    }
  }

  BarIconButton {
    id: button
    anchors.fill: parent
    bar: root.bar
    text: root.icon
    active: root.due
    dimmed: !!root.service && !root.running
    slotSize: Style.bar.statusSlot
    tooltipText: root.tooltip

    onPressed: function(b) {
      if (!root.service) {
        root.togglePanel()
        return
      }
      if (b === Qt.RightButton) root.service.setEnabled(!root.service.enabled)
      else if (b === Qt.MiddleButton) root.service.remindNow()
      else root.togglePanel()
    }
  }
}
