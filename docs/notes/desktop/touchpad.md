# touchpad-auto: the touchpad off while an external mouse is connected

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
