-- Autostart. hyprland.start fires ONCE at session boot, not on a reload; hypridle is a
-- systemd --user service instead. What each line does: docs/notes/desktop/hypr.md
hl.on("hyprland.start", function()
  -- Without this the --user services do NOT come up, since greetd launches a BARE Hyprland.
  -- DISPLAY too: X11-only tray clients (Dropbox) register no icon without Xwayland's display.
  -- The cursor too: an app the launcher starts is a scope of systemd --user, and Electron (Orca)
  -- drew its own default cursor without XCURSOR_THEME (08/12/2026). XDG_SESSION_TYPE: without it
  -- Electron's ozone "auto" picks X11, and Orca's repack gets no NIXOS_OZONE_WL flag (11/12/2026).
  hl.exec_cmd("systemctl --user import-environment DISPLAY WAYLAND_DISPLAY HYPRLAND_INSTANCE_SIGNATURE XDG_CURRENT_DESKTOP XDG_SESSION_TYPE XCURSOR_THEME XCURSOR_SIZE HYPRCURSOR_THEME HYPRCURSOR_SIZE && systemctl --user start hyprland-session.target")
  -- LOCKING at boot, through the UNIT and not a loose hyprlock: one owner, and two session-lock
  -- surfaces break the keyboard grab. The desk autologins so Sunshine can come up; a host whose
  -- greeter asked for the password opts out with a mark (my.lockscreen.atLogin), so a missing
  -- mark still locks. `test`, never a leading `[`: Hyprland eats that as window rules (02/01/2027).
  hl.exec_cmd('test -e "$HOME/.config/lockscreen/no-lock-at-login" || systemctl --user start lockscreen.service')
  hl.exec_cmd("qs") -- Quickshell (bar/OSD/media). The QML config is in modules/home/desktop/quickshell/ (hot-reload).
  -- A persistent clipboard: on Wayland the app OWNS the copy, so without this a Flameshot image
  -- dies with flameshot. The HISTORY is Vicinae's (a --user service), not launched here.
  hl.exec_cmd("wl-clip-persist --clipboard regular")
end)
