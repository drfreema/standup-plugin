import QtQuick
import Quickshell
import Quickshell.Io
import qs.Commons
import qs.Commons as Commons
import "Model.js" as Model

// Owns the one timer the whole plugin shares. The bar widget is instantiated
// once per monitor, so a timer living there would fire once per screen; this
// service is loaded once by the shell and the widgets read it through
// bar.shell.serviceFor().
//
// Runtime state lives in ~/.local/state/omarchy/standup.json, not in
// shell.json. Writing inline bar settings makes the shell rebuild the bar,
// which can re-enter the write and take the whole desktop down; reading the
// bar entry is safe, so the plugin only ever reads it. An edit made there
// (`omarchy bar set drfreema.standup intervalMinutes 20`) is picked up on the
// next beat and stored in the state file.
QtObject {
  id: root

  property string pluginId: "drfreema.standup"
  property string ipcTarget: "standup"

  // Injected by omarchy-shell.
  property string omarchyPath: ""
  property var shell: null
  property var manifest: null

  readonly property string home: Quickshell.env("HOME") || ""
  readonly property string stateDir: (Quickshell.env("XDG_STATE_HOME") || root.home + "/.local/state") + "/omarchy"
  readonly property string statePath: root.stateDir + "/standup.json"

  readonly property int defaultMinutes: Model.DEFAULT_MINUTES
  readonly property int snoozeMinutes: Model.SNOOZE_MINUTES

  property bool enabled: true
  property int intervalMinutes: Model.DEFAULT_MINUTES
  property bool sound: true
  property bool lockScreen: false
  // True while the session is locked. The countdown is frozen and the chime
  // stays quiet; unlocking shifts the deadline forward by the time spent
  // locked, so a break is paused rather than skipped.
  property bool screenLocked: false
  // Set from the moment a reminder fires until the lock actually engages. The
  // countdown is frozen for the whole grace period: with a one-minute interval
  // it would otherwise become due again exactly as the screen locks.
  property bool lockPending: false
  // Wall-clock time the countdown was frozen, 0 when it is running.
  property real pausedAt: 0
  property real lockedAt: 0
  // A single "unlocked" probe during the lock transition is not proof; require
  // two in a row, and give the lock surface time to appear first.
  property int unlockVotes: 0
  // Epoch milliseconds, persisted so the countdown survives a shell restart.
  property real nextAt: 0
  // True from the moment a reminder fires until it is walked or snoozed.
  property bool due: false
  property int remainingSeconds: 0

  property bool loaded: false
  // The last state written to the state file, as JSON, so an unchanged state
  // does not touch the disk.
  property string lastSaved: ""
  // The settings the bar entry carried last time we looked. The entry holds
  // the install-time defaults and is where `omarchy bar set` writes; when it
  // changes, that is a new instruction from outside this plugin.
  property string lastEntryCore: ""

  property var strings: Commons.Translations {
    directory: Qt.resolvedUrl("i18n")
  }

  Component.onCompleted: Qt.callLater(root.load)

  // A five-second beat is enough for a minute-granularity countdown and keeps
  // the bar from repainting every second. A wake from suspend is caught on the
  // first tick after it, because the comparison is against the wall clock.
  //
  // It also runs while the reminder is off: that is how an enable or an
  // interval change made through the bar (`omarchy bar set`) is noticed.
  property Timer beat: Timer {
    interval: 5000
    repeat: true
    running: root.loaded
    onTriggered: root.check()
  }

  // The grace period between the reminder and the lock. It gives the owner
  // time to press "I walked" or "Snooze", so the notification's actions still
  // mean something when locking is on. Deliberately not persisted: a shell
  // restart during the grace period drops the pending lock, which is the safe
  // direction to fail in.
  property Timer lockTimer: Timer {
    interval: 60000
    repeat: false
    onTriggered: root.lockNow()
  }

  // Omarchy's own lock detector: exit 0 when an ext-session-lock is active,
  // 1 when it is not, 2 when Hyprland cannot tell (treated as unlocked). A
  // five-second poll matches the beat and costs about a millisecond of CPU.
  property Process lockProbe: Process {
    command: ["omarchy-hyprland-session-locked"]
    running: false
    onExited: function(code) {
      if (code === 0) {
        root.unlockVotes = 0
        root.setScreenLocked(true)
        return
      }
      if (!root.screenLocked) {
        root.unlockVotes = 0
        return
      }
      // Do not resume on the first "unlocked" reading: the lock surface may
      // still be coming up, and the helper can miss it for a beat.
      if (Date.now() - root.lockedAt < 15000) return
      root.unlockVotes = root.unlockVotes + 1
      if (root.unlockVotes >= 2) {
        root.unlockVotes = 0
        root.setScreenLocked(false)
      }
    }
  }

  // Written with setText() and read once at startup. watchChanges stays off:
  // this plugin is the only writer, so there is no echo to chase.
  property FileView stateFile: FileView {
    id: stateFile

    path: root.statePath
    blockLoading: true
    watchChanges: false
    atomicWrites: true
    printErrors: false
  }

  function readSaved() {
    var raw = stateFile ? stateFile.text() : ""
    if (!raw) return null
    var parsed = null
    try { parsed = JSON.parse(raw) } catch (e) { return null }
    if (!parsed || typeof parsed !== "object") return null
    return parsed
  }

  function load() {
    if (root.loaded) return

    var saved = root.readSaved()
    var entry = root.entrySettings()
    var entryCore = root.coreOf(entry)
    var entryJson = root.coreJson(entryCore)
    var previousCore = null

    root.loaded = true

    if (saved) {
      root.enabled = Model.boolSetting(saved.enabled, true)
      root.intervalMinutes = Model.clampMinutes(saved.intervalMinutes)
      root.sound = Model.boolSetting(saved.sound, true)
      root.lockScreen = Model.boolSetting(saved.lockScreen, false)
      root.due = saved.due === true
      root.nextAt = Number(saved.nextAt) || 0
      root.lastEntryCore = typeof saved.entry === "string"
        ? saved.entry : root.coreJson(saved.entry)
      previousCore = root.parseCore(root.lastEntryCore)
    } else {
      root.enabled = entryCore && entryCore.enabled !== undefined
        ? entryCore.enabled : true
      root.intervalMinutes = entryCore && entryCore.intervalMinutes !== undefined
        ? entryCore.intervalMinutes : root.defaultMinutes
      root.sound = entryCore && entryCore.sound !== undefined
        ? entryCore.sound : true
      root.lockScreen = entryCore && entryCore.lockScreen !== undefined
        ? entryCore.lockScreen : false
      root.due = !!(entry && entry.due === true)
      root.nextAt = Number(entry && entry.nextAt) || 0
      root.lastEntryCore = entryJson
    }

    // An edit made while the shell was stopped — `omarchy bar set`, or a hand
    // edit of shell.json — wins over the remembered entry. Only the settings
    // that actually differ are taken, so an old entry cannot quietly undo a
    // change made in the panel.
    if (entryJson && entryJson !== root.lastEntryCore) {
      root.applyEntryCore(entryCore, previousCore)
      root.lastEntryCore = entryJson
    } else if (entryJson) {
      root.lastEntryCore = entryJson
    }

    var now = Date.now()
    if (!root.enabled) {
      root.remainingSeconds = 0
    } else if (!root.nextAt) {
      root.nextAt = Model.nextAtAfter(now, root.intervalMinutes)
      root.remainingSeconds = Model.remainingSeconds(root.nextAt, now)
    } else if (Model.isOverdue(root.nextAt, now)) {
      if (root.due) {
        // A reminder that was already nagging when the shell restarted keeps
        // the icon lit. Do not re-send the notification: a shell that reloads
        // repeatedly must not turn into a notification storm.
        root.remainingSeconds = 0
      } else {
        // Past its time, but never shown: this is a fresh start, not a
        // missed walk, so begin the interval again rather than nagging.
        root.nextAt = Model.nextAtAfter(now, root.intervalMinutes)
        root.remainingSeconds = Model.remainingSeconds(root.nextAt, now)
      }
    } else {
      root.remainingSeconds = Model.remainingSeconds(root.nextAt, now)
    }

    // Compare the next save against what is actually on disk, not against the
    // state we just computed: adopting an external settings change during load
    // must still reach the file.
    root.lastSaved = saved ? String(stateFile.text()).trim() : ""
    Qt.callLater(root.save)
    // Learn the lock state before the first beat, so a reminder due seconds
    // after a shell restart does not chime at a locked screen.
    if (root.enabled) Qt.callLater(root.probeLock)
  }

  function entrySettings() {
    var config = root.shell && root.shell.barConfig ? root.shell.barConfig : null
    if (!config || !config.layout) return null
    var sections = ["left", "centerBegin", "center", "centerEnd", "tray", "right"]
    for (var s = 0; s < sections.length; s++) {
      var entries = config.layout[sections[s]]
      if (!Array.isArray(entries)) continue
      for (var i = 0; i < entries.length; i++) {
        if (entries[i] && entries[i].id === root.pluginId) return entries[i]
      }
    }
    return null
  }

  // Only the keys the bar entry actually carries, normalized. Missing keys are
  // left out rather than filled with defaults: `omarchy bar set` writes one key
  // at a time, and a default-filled core would read the untouched keys as
  // instructions to reset them, wiping values set in the panel.
  function coreOf(entry) {
    if (!entry) return null
    var core = {}
    if (entry.enabled !== undefined) core.enabled = Model.boolSetting(entry.enabled, true)
    if (entry.intervalMinutes !== undefined) core.intervalMinutes = Model.clampMinutes(entry.intervalMinutes)
    if (entry.sound !== undefined) core.sound = Model.boolSetting(entry.sound, true)
    if (entry.lockScreen !== undefined) core.lockScreen = Model.boolSetting(entry.lockScreen, false)
    return core
  }

  function coreJson(core) {
    if (!core) return ""
    var encoded = {}
    if (core.enabled !== undefined) encoded.enabled = Model.boolSetting(core.enabled, true)
    if (core.intervalMinutes !== undefined) encoded.intervalMinutes = Model.clampMinutes(core.intervalMinutes)
    if (core.sound !== undefined) encoded.sound = Model.boolSetting(core.sound, true)
    if (core.lockScreen !== undefined) encoded.lockScreen = Model.boolSetting(core.lockScreen, false)
    return JSON.stringify(encoded)
  }

  function parseCore(text) {
    if (!text) return null
    var parsed = null
    try { parsed = JSON.parse(text) } catch (e) { return null }
    return parsed && typeof parsed === "object" ? parsed : null
  }

  // Apply only the keys the entry actually carries and that differ from the
  // entry we saw last. Keys the entry does not mention are left alone, so
  // `omarchy bar set intervalMinutes 20` cannot reset the chime or lock toggles
  // that were set from the panel.
  function applyEntryCore(core, previous) {
    if (!core) return false
    var prev = previous || null
    var enabledChanged = core.enabled !== undefined && (!prev || core.enabled !== prev.enabled)
    var intervalChanged = core.intervalMinutes !== undefined && (!prev || core.intervalMinutes !== prev.intervalMinutes)
    var soundChanged = core.sound !== undefined && (!prev || core.sound !== prev.sound)
    var lockChanged = core.lockScreen !== undefined && (!prev || core.lockScreen !== prev.lockScreen)
    if (!enabledChanged && !intervalChanged && !soundChanged && !lockChanged) return false

    if (intervalChanged) root.intervalMinutes = core.intervalMinutes
    if (soundChanged) root.sound = core.sound
    root.cancelPendingLock()
    if (lockChanged) root.lockScreen = core.lockScreen
    if (enabledChanged) root.enabled = core.enabled
    if (enabledChanged || intervalChanged) {
      root.due = false
      if (root.enabled) {
        root.nextAt = Model.nextAtAfter(Date.now(), root.intervalMinutes)
        root.remainingSeconds = Model.remainingSeconds(root.nextAt, Date.now())
        root.anchorSchedule()
      } else {
        root.remainingSeconds = 0
      }
    } else if (!root.enabled) {
      root.remainingSeconds = 0
    }
    return true
  }

  function stateObject() {
    var entry = null
    if (root.lastEntryCore) {
      try { entry = JSON.parse(root.lastEntryCore) } catch (e) { entry = null }
    }
    return {
      enabled: root.enabled,
      intervalMinutes: root.intervalMinutes,
      sound: root.sound,
      lockScreen: root.lockScreen,
      due: root.due,
      nextAt: Math.round(root.nextAt),
      entry: entry
    }
  }

  function snapshotJson() {
    return JSON.stringify(root.stateObject())
  }

  function save() {
    if (!root.loaded || !stateFile) return
    var encoded = root.snapshotJson()
    if (encoded === root.lastSaved) return
    root.lastSaved = encoded
    stateFile.setText(encoded + "\n")
  }

  // The bar entry is read-only to this plugin; adopt a change made to it by
  // `omarchy bar set` or by the plugin settings form.
  function syncEntry() {
    if (!root.loaded) return
    var entry = root.entrySettings()
    var core = root.coreOf(entry)
    var encoded = root.coreJson(core)
    if (!encoded || encoded === root.lastEntryCore) return

    var previous = root.parseCore(root.lastEntryCore)
    root.lastEntryCore = encoded
    root.applyEntryCore(core, previous)
    // The baseline may have changed even when no setting did (a key removed by
    // hand), and the state file should remember it.
    root.save()
  }

  function probeLock() {
    if (!root.lockProbe.running) root.lockProbe.running = true
  }

  // Called when the probe reports a transition. Locking freezes the countdown;
  // unlocking pushes the deadline forward by exactly the time spent locked, so
  // a break is paused rather than restarted or skipped.
  function cancelPendingLock() {
    root.lockTimer.stop()
    root.lockPending = false
  }

  function setScreenLocked(value) {
    var locked = value === true
    if (locked === root.screenLocked) return
    root.screenLocked = locked

    if (locked) {
      root.pausedAt = Date.now()
      root.lockedAt = root.pausedAt
      root.unlockVotes = 0
      // The screen is already going away; a pending lock would only run again.
      root.cancelPendingLock()
      return
    }

    if (root.pausedAt > 0) {
      var pausedFor = Date.now() - root.pausedAt
      if (pausedFor > 0 && root.nextAt > 0) {
        root.nextAt = root.nextAt + pausedFor
      } else if (root.enabled && root.nextAt <= 0) {
        // A reminder was frozen before its lock, so there is no deadline to
        // shift. Give the owner a full interval from the unlock instead.
        root.nextAt = Model.nextAtAfter(Date.now(), root.intervalMinutes)
      }
      root.remainingSeconds = Model.remainingSeconds(root.nextAt, Date.now())
      root.save()
      root.pausedAt = 0
    }
  }

  // A new deadline handed out while the screen is locked must also move the
  // freeze point, or unlocking would shift the fresh deadline by the whole
  // time spent locked.
  function anchorSchedule() {
    if (root.screenLocked) root.pausedAt = Date.now()
  }

  function check() {
    if (!root.loaded) return
    root.syncEntry()
    if (root.enabled) root.probeLock()
    // Nothing may chime or notify at a locked screen, or while a reminder is
    // waiting for its lock — the grace period is part of the pause.
    if (root.screenLocked || root.lockPending) return
    if (!root.enabled) return
    var now = Date.now()
    root.remainingSeconds = Model.remainingSeconds(root.nextAt, now)
    if (Model.isOverdue(root.nextAt, now)) root.fire(true)
  }

  function fire(withLock) {
    if (!root.loaded || root.screenLocked || root.lockPending) return
    var now = Date.now()
    root.cancelPendingLock()
    root.due = true
    root.remainingSeconds = 0
    root.lockPending = withLock === true && root.lockScreen && root.enabled
    if (root.lockPending) {
      // Freeze the countdown until the screen locks and is unlocked again.
      // Otherwise a one-minute reminder becomes due mid-grace, right as the
      // lock fires, and chimes into a locked session.
      root.nextAt = 0
    } else if (root.enabled) {
      // Schedule the next break before the notification goes out, so ignoring
      // this one does not turn into a notification storm.
      root.nextAt = Model.nextAtAfter(now, root.intervalMinutes)
    }
    root.save()

    var body = root.strings.t("notify.body",
      "Time to stand up, stretch, and take a short walk.")
    var args = [
      "omarchy-notification-send",
      "-g", "\uF0583",
      "-u", "normal",
      root.strings.t("notify.title", "Time to move"),
      body,
      "--action", root.strings.t("notify.show", "Show"),
      "omarchy-shell", "shell", "toggle", root.pluginId,
      "--action", root.strings.t("notify.done", "I walked"),
      "omarchy-shell", root.ipcTarget, "done",
      "--action", root.strings.t("notify.snooze", "Snooze 5 min"),
      "omarchy-shell", root.ipcTarget, "snooze", String(root.snoozeMinutes)
    ]
    Quickshell.execDetached(args)

    if (root.sound) root.chime()
    // A manual "Remind me now" is a preview: it never locks the screen. A
    // scheduled reminder does, after the grace period, and the check at the
    // end of that period also catches "I walked", "Snooze", a pause, or an
    // interval change made in the meantime.
    if (root.lockPending) root.lockTimer.restart()
  }

  function lockNow() {
    if (!root.loaded || !root.due || !root.lockScreen || !root.enabled) return
    root.cancelPendingLock()
    // Assume it took: the countdown stays frozen until the probe sees the
    // unlock. Set this before spawning the command so a beat landing in the
    // same instant cannot fire another reminder.
    root.setScreenLocked(true)
    // The desktop's own lock path, so the keyboard layout is reset, 1Password
    // is locked, and the screensaver is suppressed exactly as `omarchy system
    // lock` does it.
    Quickshell.execDetached(["omarchy-system-lock"])
  }

  // A fixed command, never built from user text: whichever of the usual
  // freedesktop players is installed rings once.
  function chime() {
    var file = "/usr/share/sounds/freedesktop/stereo/alarm-clock-elapsed.oga"
    Quickshell.execDetached(["sh", "-c",
      "pw-play " + file + " 2>/dev/null || paplay " + file
        + " 2>/dev/null || canberra-gtk-play -i alarm-clock-elapsed 2>/dev/null"])
  }

  function setEnabled(value) {
    var next = value === true || value === "true" || value === 1 || value === "1" || value === "on"
    if (next === root.enabled) {
      if (next && !root.nextAt) {
        root.nextAt = Model.nextAtAfter(Date.now(), root.intervalMinutes)
        root.anchorSchedule()
        root.save()
      }
      return "ok"
    }
    root.enabled = next
    root.due = false
    root.cancelPendingLock()
    if (next) {
      root.nextAt = Model.nextAtAfter(Date.now(), root.intervalMinutes)
      root.remainingSeconds = Model.remainingSeconds(root.nextAt, Date.now())
      root.anchorSchedule()
    } else {
      root.remainingSeconds = 0
    }
    root.save()
    return "ok"
  }

  function toggle() {
    return root.setEnabled(!root.enabled)
  }

  function setInterval(value) {
    var minutes = Model.clampMinutes(value, root.intervalMinutes)
    if (minutes === root.intervalMinutes) return "ok"
    root.intervalMinutes = minutes
    root.due = false
    root.cancelPendingLock()
    if (root.enabled) {
      root.nextAt = Model.nextAtAfter(Date.now(), minutes)
      root.remainingSeconds = Model.remainingSeconds(root.nextAt, Date.now())
      root.anchorSchedule()
    }
    root.save()
    return "ok"
  }

  function setSound(value) {
    root.sound = value === true || value === "true" || value === 1 || value === "1" || value === "on"
    root.save()
    return "ok"
  }

  function setLockScreen(value) {
    root.lockScreen = value === true || value === "true" || value === 1 || value === "1" || value === "on"
    if (!root.lockScreen) root.cancelPendingLock()
    root.save()
    return "ok"
  }

  // The break is over: count a full interval from now.
  function done() {
    root.due = false
    root.cancelPendingLock()
    root.nextAt = Model.nextAtAfter(Date.now(), root.intervalMinutes)
    root.remainingSeconds = Model.remainingSeconds(root.nextAt, Date.now())
    root.anchorSchedule()
    root.save()
    return "ok"
  }

  function snooze(minutes) {
    var length = Model.clampMinutes(minutes, root.snoozeMinutes)
    root.due = false
    root.cancelPendingLock()
    root.nextAt = Model.nextAtAfter(Date.now(), length)
    root.remainingSeconds = Model.remainingSeconds(root.nextAt, Date.now())
    root.anchorSchedule()
    root.save()
    return "ok"
  }

  function remindNow() {
    root.fire(false)
    return "ok"
  }

  function status() {
    return JSON.stringify({
      enabled: root.enabled,
      intervalMinutes: root.intervalMinutes,
      sound: root.sound,
      lockScreen: root.lockScreen,
      screenLocked: root.screenLocked,
      lockPending: root.lockPending,
      due: root.due,
      nextAt: Math.round(root.nextAt),
      remainingSeconds: root.remainingSeconds,
      nextAtTime: Model.clockTime(root.nextAt),
      statePath: root.statePath
    })
  }

  // omarchy-shell standup <method> reaches these over the shell's socket.
  property var ipc: ShellIpc {
    target: root.ipcTarget

    function status(): string { return root.status() }
    function done(): string { return root.done() }
    function snooze(minutes: string): string { return root.snooze(minutes) }
    function remindNow(): string { return root.remindNow() }
    function enable(): string { return root.setEnabled(true) }
    function disable(): string { return root.setEnabled(false) }
    function toggle(): string { return root.toggle() }
    function setInterval(minutes: string): string { return root.setInterval(minutes) }
    function setSound(on: string): string { return root.setSound(on) }
    function setLockScreen(on: string): string { return root.setLockScreen(on) }
  }
}
