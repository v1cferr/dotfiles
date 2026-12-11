# 0023. The desk logs in through greetd, not LightDM

The desk's autologin moves from LightDM to greetd. `initial_session` logs the user in once at boot
with the exact command LightDM ran. A log out restarts greetd, so the autologin brings the session
back locked; a crash lands on tuigreet, a text greeter on tty1 that needs neither an X server nor
the GPU.

- **Status**: accepted
- **Date**: 11/12/2026

## Context

A log out on 11/12/2026 left the screen frozen until a reboot. The logs give the chain:

1. The power menu's log out is `loginctl terminate-user`, so systemd sends SIGTERM to the session.
   Hyprland 0.57.2 did not exit cleanly: its `start-hyprland` watchdog aborted inside its own
   signal handler (`Resource deadlock avoided`) and the compositor segfaulted.
2. LightDM's autologin runs only when LightDM starts. When the session ended it started its
   GREETER, `lightdm-gtk-greeter`, which is X11, so it launched a fresh Xorg on VT 2
   (`/var/log/lightdm/lightdm.log`: "Active display server stopped, starting greeter").
3. That Xorg opened the Arc B580, loaded `modesetting`, and hung in the probe: `x-1.log` ends at
   "Driver for Modesetting Kernel Drivers: kms" and LightDM waited 47 s for a ready signal that
   never came. At the reboot the server ignored SIGTERM and died to SIGKILL.

So the desk ran an X server only for a greeter nobody ever saw, and the one time it was needed it
did not come up. Whether Xorg hangs on this GPU every time or only after a compositor crash was not
proven: reproducing it means logging out of the live desk.

The note `desktop.md` also claimed that LightDM "logs back in on its own" after a crash, and
`shutdown.md` that a log out "races a new autologin". Both were wrong: the log shows the greeter.

## Options

- **greetd with `initial_session` plus tuigreet.** The autologin runs once per greetd start, which
  is the boot, and the fallback is a terminal UI: no X server, no GPU, nothing to hang. It was
  already the plan in `open-items.md` (03/11/2026), with UWSM.
- **Keep LightDM and only make the log out clean** (`hl.dsp.exit()` instead of `terminate-user`).
  It removes the crash, but the greeter stays an X server on the Arc, the part that hung.
- **A Wayland greeter under greetd** (regreet, a cage kiosk). A graphical fallback brings back a
  compositor on the GPU for a screen that is seen only after something went wrong.

## Decision

`modules/nixos/desktop/greetd-autologin.nix`, imported by the desk's `roles.nix`:

- `initial_session` runs `sessionData.wrapper` around `start-hyprland`, the same two store paths
  LightDM ran, with the three variables LightDM exported from the session entry:
  `XDG_SESSION_TYPE=wayland`, `XDG_CURRENT_DESKTOP=Hyprland` and `XDG_SESSION_DESKTOP=Hyprland`;
- `default_session` is tuigreet, offering the `wayland-sessions` entries through the same wrapper;
- `useTextGreeter`, so boot and unit messages stay off the greeter's tty.

greetd is `display-manager.service` and already orders itself after `plymouth-quit-wait`, so the
`After=plymouth-quit` that `boot-appearance.nix` added for LightDM's crash with plymouthd leaves.

## Consequences

- **The first boot without the XDG variables (11/12/2026) lost the session's services.** The wrapper
  reads `XDG_CURRENT_DESKTOP` to tell a systemd-aware session; with it unset it started
  `nixos-fake-graphical-session.target`, which pulled `graphical-session.target` up before Hyprland
  existed. Every unit gated on `ConditionEnvironment=WAYLAND_DISPLAY` was skipped and never retried:
  hyprpaper (no wallpaper), hypridle (no lock at 5 min), hyprsunset, the Hyprland and wlr portals,
  the polkit agent and Vicinae. And `XDG_SESSION_TYPE=tty` reached every app, which sends Electron's
  `--ozone-platform-hint=auto` to Xwayland. A login through tuigreet gets the three from the session
  entry it starts (measured at the first log out, 11/12/2026).
- **A log out restarts greetd (added the same day).** Landing on tuigreet meant two passwords in a
  row, tuigreet's and then the lock every session starts with. `session-logout` starts
  `greetd-relogin.service` (polkit: this user, this unit, `start` only), which ends the session,
  waits for it to close and restarts greetd, so the autologin returns to the lockscreen alone.
- A crash still lands on tuigreet, with no restart, so a session that cannot start never loops.
  Sunshine has no session to stream until someone logs in there.
- The log out still sends SIGTERM, so Hyprland still crashes on it (a core dump, nothing lost).
  UWSM, the other half of the open item, is what fixes the order of the stop.
- The t480s keeps GDM ([0018](0018-a-shared-laptop.md)); `desktop.nix` keeps `services.xserver`
  for it and for the shared xkb.
- What has to hold after the first boot: the keyring (greetd's PAM gets no password, the TPM seal
  unlocks it), the Plymouth handoff, Sunshine, the lock at boot and the log out back to the lock.
