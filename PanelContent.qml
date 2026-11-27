import QtQuick
import qs.Commons
import qs.Commons as Commons
import qs.Ui

// The panel's contents, free of any window or IPC plumbing. Panel.qml puts it
// inside a KeyboardPanel; keeping it a plain item also makes it easy to render
// on its own while working on the visuals.
PanelKeyCatcher {
  id: root

  property var bar: null
  property var service: null

  property var strings: Commons.Translations {
    directory: Qt.resolvedUrl("i18n")
  }

  readonly property color foreground: root.bar ? root.bar.foreground : Commons.Color.foreground
  readonly property color accent: Commons.Color.accent
  readonly property string fontFamily: root.bar ? root.bar.fontFamily : Style.font.family

  readonly property bool running: !!root.service && root.service.enabled === true
  readonly property bool due: !!root.service && root.service.due === true
  readonly property int interval: root.service ? root.service.intervalMinutes : 30
  readonly property int remaining: root.service ? root.service.remainingSeconds : 0
  readonly property string glyph: "\uF0583"

  // The spin box's inline editor needs the arrow keys and digits, so the
  // panel's key dispatcher steps aside while it has focus.
  readonly property bool editingInterval: intervalField.field.activeFocus
    || (intervalField.field.contentItem && intervalField.field.contentItem.activeFocus)

  implicitHeight: contentColumn.implicitHeight
  anchors.fill: parent
  blocked: root.editingInterval

  function minutesLabel(minutes) {
    var count = Math.max(1, Math.floor(Number(minutes)))
    return root.strings.tn("panel.minutes", count)
      .arg(Commons.I18n.formatNumber(count))
  }

  readonly property string statusText: {
    if (!root.service) return root.strings.t("panel.loading", "Loading…")
    if (root.due) return root.strings.t("panel.due", "Time to get up and walk")
    if (!root.running) return root.strings.t("panel.paused", "Paused")
    var minutes = Math.max(1, Math.ceil(root.remaining / 60))
    return root.strings.t("panel.next", "Next walk in %1")
      .arg(root.minutesLabel(minutes))
  }

  readonly property string nextAtText: {
    if (!root.service || !root.running || Number(root.service.nextAt) <= 0) return ""
    // Read the format locale so the line follows a language switch. Time only:
    // "Next at 10:03 AM" is clearer than a full date for a same-day reminder.
    var locale = Qt.locale(Commons.I18n.formatLocale)
    var when = new Date(Number(root.service.nextAt))
    return root.strings.t("panel.nextAt", "Next at %1")
      .arg(when.toLocaleTimeString(locale, Locale.ShortFormat))
  }

  Column {
    id: contentColumn
    anchors.left: parent.left
    anchors.right: parent.right
    anchors.top: parent.top
    spacing: Style.space(14)

    Row {
      width: parent.width
      spacing: Style.space(14)

      Item {
        width: Style.space(52)
        height: width

        Text {
          anchors.centerIn: parent
          text: root.glyph
          font.family: root.fontFamily
          font.pixelSize: Style.font.displayLarge
          color: root.due ? Commons.Color.urgent : root.foreground
          opacity: root.running || root.due ? 1 : 0.45
        }
      }

      Column {
        width: parent.width - parent.spacing - Style.space(52)
        spacing: Style.space(2)

        Text {
          width: parent.width
          textFormat: Text.PlainText
          text: root.strings.t("panel.title", "Stand Up")
          color: root.foreground
          font.family: root.fontFamily
          font.pixelSize: Style.font.title
          font.bold: true
          elide: Text.ElideRight
        }

        Text {
          width: parent.width
          textFormat: Text.PlainText
          text: root.statusText
          color: root.due ? Commons.Color.urgent : root.foreground
          font.family: root.fontFamily
          font.pixelSize: Style.font.body
          elide: Text.ElideRight
        }

        Text {
          width: parent.width
          visible: text !== ""
          textFormat: Text.PlainText
          text: root.nextAtText
          color: root.foreground
          opacity: 0.6
          font.family: root.fontFamily
          font.pixelSize: Style.font.caption
          elide: Text.ElideRight
        }
      }
    }

    PanelSeparator {
      foreground: root.foreground
    }

    Toggle {
      width: parent.width
      label: root.strings.t("panel.toggle", "Remind me to move")
      description: root.strings.t("panel.toggleBody", "A nudge to stand up and walk around.")
      checked: root.running
      foreground: root.foreground
      accent: root.accent
      fontFamily: root.fontFamily
      onClicked: if (root.service) root.service.setEnabled(!root.running)
    }

    Toggle {
      width: parent.width
      label: root.strings.t("panel.sound", "Play a chime")
      description: root.strings.t("panel.soundBody", "A short sound with the reminder.")
      checked: root.service ? root.service.sound === true : true
      foreground: root.foreground
      accent: root.accent
      fontFamily: root.fontFamily
      onClicked: if (root.service) root.service.setSound(!root.service.sound)
    }

    Toggle {
      width: parent.width
      label: root.strings.t("panel.lock", "Lock the screen")
      description: root.strings.t("panel.lockBody", "Locks the session if you haven't marked the walk as done.")
      checked: root.service ? root.service.lockScreen === true : false
      foreground: root.foreground
      accent: root.accent
      fontFamily: root.fontFamily
      onClicked: if (root.service) root.service.setLockScreen(!root.service.lockScreen)
    }

    PanelSeparator {
      foreground: root.foreground
    }

    Column {
      width: parent.width
      spacing: Style.space(8)

      PanelSectionHeader {
        text: root.strings.t("panel.interval", "Remind me every")
        foreground: root.foreground
        fontFamily: root.fontFamily
      }

      Row {
        id: presets
        width: parent.width
        spacing: Style.space(6)

        readonly property real cellWidth: (width - spacing * 3) / 4

        Repeater {
          model: [15, 30, 45, 60]

          Button {
            required property int modelData
            width: presets.cellWidth
            text: root.minutesLabel(modelData)
            active: root.interval === modelData
            bordered: true
            foreground: root.foreground
            accent: root.accent
            fontFamily: root.fontFamily
            fontSize: Style.font.bodySmall
            horizontalPadding: Style.spacing.controlPaddingX
            verticalPadding: Style.spacing.controlPaddingY
            onClicked: if (root.service) root.service.setInterval(modelData)
          }
        }
      }

      NumberField {
        id: intervalField
        label: root.strings.t("panel.custom", "Custom (minutes)")
        from: 1
        to: 480
        stepSize: 5
        value: root.interval
        foreground: root.foreground
        accent: root.accent
        fontFamily: root.fontFamily
        fieldWidth: Style.space(120)
        onModified: function(value) {
          if (root.service) root.service.setInterval(value)
        }
      }
    }

    PanelSeparator {
      foreground: root.foreground
    }

    Row {
      width: parent.width
      spacing: Style.space(8)

      readonly property real cellWidth: (width - spacing) / 2

      Button {
        width: parent.cellWidth
        text: root.due
          ? root.strings.t("panel.walked", "I walked")
          : root.strings.t("panel.remindNow", "Remind me now")
        iconText: root.due ? "󰄬" : root.glyph
        bordered: true
        active: root.due
        foreground: root.foreground
        accent: root.accent
        fontFamily: root.fontFamily
        horizontalPadding: Style.spacing.controlPaddingX
        verticalPadding: Style.spacing.controlPaddingY
        onClicked: {
          if (!root.service) return
          if (root.due) root.service.done()
          else root.service.remindNow()
        }
      }

      Button {
        width: parent.cellWidth
        text: root.due
          ? root.strings.t("panel.snooze", "Snooze 5 min")
          : root.strings.t("panel.reset", "Reset timer")
        iconText: root.due ? "󰔛" : "󰑓"
        bordered: true
        foreground: root.foreground
        accent: root.accent
        fontFamily: root.fontFamily
        horizontalPadding: Style.spacing.controlPaddingX
        verticalPadding: Style.spacing.controlPaddingY
        onClicked: {
          if (!root.service) return
          if (root.due) root.service.snooze(5)
          else root.service.done()
        }
      }
    }

    Text {
      width: parent.width
      textFormat: Text.PlainText
      text: root.strings.t("panel.hint", "Right-click the bar icon to pause without opening this panel.")
      color: root.foreground
      opacity: 0.55
      font.family: root.fontFamily
      font.pixelSize: Style.font.caption
      wrapMode: Text.WordWrap
    }
  }
}
