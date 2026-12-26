# The touchpad: off while an external mouse is connected, and its gestures

`modules/home/desktop/touchpad-auto.nix`, on where `my.touchpad.disableOnExternalMouse` is set (the
t480s). Any mouse that is not built in turns `elan-touchpad` off, with a toast. The TrackPoint stays
on, as a fallback that is hard to touch by accident. `SUPER+CTRL+T` flips it by hand until the next
mouse change.

## Why a watcher outside Hyprland

- **Hyprland has no native option.** libinput has the mode (`disabled-on-external-mouse`, which
  GNOME and KDE expose), but Hyprland 0.57 only sets per-device `enabled`. KDE's bug reports show
  that libinput's idea of "external" misfires anyway, for example a touchpad that reports itself as
  a mouse ([KDE 415364](https://bugs.kde.org/show_bug.cgi?id=415364)).
- **The Lua has no hotplug event.** The 0.57.2 binary has only `monitor.*` and
  `input.keyboard.key` (checked 22/12/2026), so something outside has to notice the mouse.
- **Hyprland's own device list decides** (`hyprctl devices -j`, minus the touchpad and the
  TrackPoint), so it matches what moves the cursor.
- **The trigger is `udevadm monitor --udev --subsystem-match=input`.** It runs without root and
  catches BT, USB and the Bolt receiver alike, with no polling on battery. Rejected: BlueZ D-Bus
  `Connected`, which is Bluetooth only.

## The state file and the reload trap

`hyprctl eval 'hl.device({ name = "elan-touchpad", enabled = false })'` turns the touchpad off and
leaves the TrackPoint working (tested by hand, 22/12/2026). It lasts only until the next config
load, and `hypr-monitor-watch` reloads on every monitor hotplug. So the watcher also writes
`$XDG_RUNTIME_DIR/touchpad-auto.lua`, and `hypr/lua/input.lua` re-applies it on every load.

## Expected behavior

- When the MX Master 3S sleeps it drops off Bluetooth and leaves `hyprctl devices` (seen
  22/12/2026). The touchpad then comes back on its own until the mouse wakes up.
- One connect is a burst of udev events. The watcher waits for 0.5 s of quiet, then evaluates once,
  and acts only if the state changes.

## Scroll speed

`my.touchpad.scrollFactor` on `my.touchpad.device`; the t480s uses **0.3** (chosen 22/12/2026).

- **Per device, not `input.touchpad.scroll_factor`.** In Hyprland 0.57.2 the touchpad key was set
  (`hyprctl getoption` answered 0.35) and two-finger scrolling did not change; the same value
  through `hl.device({ name = "elan-touchpad", scroll_factor = ... })` did (22/12/2026). A later
  `hl.device` call with only `enabled`, as touchpad-auto makes, keeps the factor (tested the same day).
- **Why below 1.0.** At 1.0 Zen raced: Firefox on Wayland scrolls about twice as far as GTK apps
  ([Mozilla 1883286](https://bugzilla.mozilla.org/show_bug.cgi?id=1883286)), and people with the
  same complaint settle between 0.2 and 0.5. 0.1 was tested and was too slow.
- **If Zen alone still feels fast**, tune it there (`apz.gtk.kinetic_scroll.enabled`) instead of
  dropping the factor for every app.

## Gestures

`hypr/lua/gestures.lua`, native `hl.gesture`, loaded only where `my.touchpad.device` is set. The
ELAN pad reports up to 5 fingers (`/proc/bus/input/devices`, 25/12/2026).

| Gesture               | What it does                                                                 |
| --------------------- | ---------------------------------------------------------------------------- |
| 3 fingers left/right  | walks the tape, following the fingers, and snaps to a column (`scroll_move`) |
| 3 fingers up/down     | previous/next workspace                                                      |
| 4 fingers down        | the NixOS Center, open or closed (`qs ipc call notif toggle`)                |
| 4 fingers up          | the whole tape on screen; again, back to 1 window per screen                 |
| 3-finger pinch        | fullscreen, on or off                                                        |
| ALT, 2-finger pinch   | a live magnifier around the cursor                                           |

- **The map is [niri's](https://niri-wm.github.io/niri/Gestures.html)**, the other compositor with a
  horizontal tape. GNOME's (3 fingers sideways = workspaces) would leave the tape, used far more,
  on the awkward 4 fingers.
- **Workspaces slide vertically here**, `slidefadevert 8%`, because Hyprland's swipe animates by the
  animation's STYLE and never by the gesture's direction. The desk keeps the horizontal slide.
- **`tape.toggle_all` is stateless**: if every column is already on screen it goes back to 100%, else
  `fit all`. A stored flag would go stale on any manual resize.
- **A plain Lua function runs once, when the fingers lift**, so the Center does not follow them. A
  dispatcher inside it needs `hl.dispatch(...)`.
- **An axis wins over a side declared later**: `left` after `horizontal`, with the same fingers and
  mods, is refused. Two fingers without a mod stay the app's own scroll and zoom.
- **The magnifier is on ALT, not SUPER.** SUPER released alone is the Center's bind, and a pinch does
  not always cancel it: the Center sometimes opened after the zoom (seen 25/12/2026).
- **They stop with an external mouse**, since touchpad-auto turns the whole device off.

Rejected on 25/12/2026: 4 fingers sideways for the media track (a crooked up/down would skip a
song, and there are media keys), SUPER plus 3 fingers down to close (destructive, right beside the
workspace swipe; SUPER+C does it), and `libinput-gestures` or hyprgrass, which add a daemon or a
plugin for what the compositor does. A window overview would have to be built in Quickshell.
