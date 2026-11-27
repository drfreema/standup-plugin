# Stand Up

A small walking reminder for the Omarchy bar. A walking icon sits in the bar;
click it to set how often it should nudge you, or to turn it off. When the
interval is up you get an Omarchy notification with **Show**, **I walked**, and
**Snooze 5 min**, plus a short chime. If you turn on **Lock the screen**, the
session locks a minute after the reminder unless you mark the walk as done
first.

## Install

Install from the Omarchy plugin marketplace:

```sh
omarchy plugin add https://github.com/drfreema/standup-plugin.git --enable
```

This clones the repository's current HEAD, validates it locally, installs it,
and puts the widget in the center of the bar. Move it with
`omarchy bar move drfreema.standup --section <section>`. Remove it with
`omarchy plugin remove drfreema.standup`.

From a local checkout, the included installer copies the plugin into
`~/.config/omarchy/plugins`:

```sh
bin/install
```

It asks where on the bar the widget should sit:

- right of the clock (default)
- left of the clock
- far left, with the menu
- far right, with the system icons
- in the tray drawer

For an unattended install, name the section yourself:

```sh
bin/install --section right
```

While editing the QML, `bin/install --link` symlinks the checkout into the
plugin folder instead of copying it, so a save is enough to reload the plugin.

## Use

| Action | What it does |
| --- | --- |
| Left click the bar icon | Open the timer panel |
| Right click | Pause or resume without opening the panel |
| Middle click | Send a reminder now, to try the notification and chime |
| In the panel | On/off, chime on/off, screen lock on/off, presets 15/30/45/60 minutes, a custom 1–480 minute interval, reset, snooze |

The countdown survives a shell restart: the service keeps its state in
`~/.local/state/omarchy/standup.json`. Settings shown in `shell.json` are the
install-time defaults and a place to set values from the bar command; the
service only reads that file, never writes it.

## From a terminal

The service listens on the `standup` IPC target:

```sh
omarchy-shell standup status
omarchy-shell standup enable
omarchy-shell standup disable
omarchy-shell standup setInterval 45
omarchy-shell standup setSound false
omarchy-shell standup setLockScreen true
omarchy-shell standup snooze 10
omarchy-shell standup done
omarchy-shell standup remindNow
```

`omarchy-shell standup status` returns JSON with `enabled`, `intervalMinutes`,
`sound`, `lockScreen`, `screenLocked`, `due`, `nextAt`, `remainingSeconds`,
`nextAtTime`, and `statePath`.

Settings can also be written with the bar's own command. The widget notices
the change on its next five-second tick, even while the reminder is paused:

```sh
omarchy bar set drfreema.standup intervalMinutes 20
omarchy bar set drfreema.standup enabled false
omarchy bar set drfreema.standup lockScreen true
```

Only the key you name is changed: a command like `omarchy bar set
drfreema.standup intervalMinutes 20` leaves the chime and screen-lock switches
set in the panel alone.

## Screen lock

**Lock the screen** is off by default. When it is on, a scheduled reminder
notifies and chimes as usual, then locks the session after a 60-second grace
period. Press **I walked**, **Snooze 5 min**, pause the reminder, or change the
interval during that minute and the lock is called off. The countdown is frozen
for the whole grace period — otherwise a one-minute reminder would become due
again just as the screen locks and chime into a locked session. The grace period
is not persisted, so restarting the shell while it runs cancels the pending
lock.

The lock goes through `omarchy system lock`, so the keyboard layout is reset,
1Password is locked, and the screensaver is suppressed, just as when you lock
the desktop yourself. A manual **Remind me now** (middle-click) never locks: it
is there to try the notification, not to throw you out of your session.

While the screen is locked — by this plugin or by you — the countdown is frozen
and no reminder or chime goes off. Unlocking resumes it: the deadline moves
forward by the time spent locked, so a break is paused instead of lost. The
lock state is checked every five seconds using Omarchy's own
`omarchy-hyprland-session-locked` helper. Two consecutive unlocked readings are
required before resuming, so a probe landing during the lock transition cannot
restart the timer. A shell restart during a lock starts a fresh interval when
you unlock.

## Move or remove

```sh
omarchy bar move drfreema.standup --section left
omarchy plugin remove drfreema.standup
```

Removing the plugin leaves `~/.local/state/omarchy/standup.json` in place, so a
reinstall keeps your interval. Delete that file to start from the defaults.

## How it works

- `Service.qml` owns the single timer and the persisted state. The bar widget
  is instantiated once per monitor, so the timer lives in the service and every
  screen reads the same countdown.
- `BarWidget.qml` is the bar button and the panel host.
- `Panel.qml` supplies the keyboard-focused popup window; `PanelContent.qml` is
  the UI inside it.
- `Model.js` is the interval arithmetic, kept free of QML so `bin/test` can run
  it under Node.
- `i18n/en.json` holds every visible string and the notification text, read
  through Omarchy's own `Translations`, so a language switch applies live and
  other languages can be added as `i18n/<code>.json`.

## Dependencies

- Omarchy Quattro shell (Quickshell 0.3.x), `bash`, and `jq`
- Omarchy helpers: `omarchy-notification-send`, `omarchy-system-lock`, and
  `omarchy-hyprland-session-locked` (which uses `hyprctl`)
- A freedesktop audio player for the chime: `pw-play`, `paplay`, or
  `canberra-gtk-play`
- `rsync`, only for the optional local `bin/install`

The plugin uses no `sudo`, makes no network calls at runtime, and never writes
`shell.json`. Its only state file is `~/.local/state/omarchy/standup.json`.

## Test

```sh
bin/test
```

## License

MIT. See `LICENSE`.
