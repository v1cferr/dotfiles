# The touchpad: always on, its scroll and its gestures

The t480s's touchpad stays on with an external mouse connected too, in every session and for every
account.

## Always on

Decided on 29/12/2026: Cesar uses this laptop too, and would not know why the touchpad does
nothing while a mouse is connected.

It is what every session does by default: GNOME's `send-events` is `enabled` and Hyprland turns no
device off, so nothing here has to declare it. What used to turn it off, from 22/12 to 29/12/2026,
was `touchpad-auto` in my Hyprland session: a udev watcher, its state file and `SUPER+CTRL+T`. They
left whole, since no other host used them.

If the idea ever comes back: Hyprland 0.57 has no option for it and no hotplug event in its Lua, and
`hyprctl eval 'hl.device({ name = "elan-touchpad", enabled = false })'` lasts until the next config
load.

That last part is why `hosts/t480s/home.nix` has a one-off step: a switch stops the watcher, but a
touchpad it had turned off would stay off until the next `hyprctl reload`. `rebuild` reloads; the
daily upgrade does not.

## Scroll speed

`my.touchpad.scrollFactor` on `my.touchpad.device`; the t480s uses **0.3** (chosen 22/12/2026).

- **Per device, not `input.touchpad.scroll_factor`.** In Hyprland 0.57.2 the touchpad key was set
  (`hyprctl getoption` answered 0.35) and two-finger scrolling did not change; the same value
  through `hl.device({ name = "elan-touchpad", scroll_factor = ... })` did (22/12/2026). A later
  `hl.device` call with only `enabled`, as touchpad-auto made, keeps the factor (tested the same day).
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

Rejected on 25/12/2026: 4 fingers sideways for the media track (a crooked up/down would skip a
song, and there are media keys), SUPER plus 3 fingers down to close (destructive, right beside the
workspace swipe; SUPER+C does it), and `libinput-gestures` or hyprgrass, which add a daemon or a
plugin for what the compositor does. A window overview would have to be built in Quickshell.
