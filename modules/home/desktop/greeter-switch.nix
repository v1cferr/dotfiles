# `switch-user` (SUPER+SHIFT+L): GDM's greeter on a new VT, so the other person logs in while this
# session keeps running behind it. It is NOT a lock: docs/decisions/0018-a-shared-laptop.md
{ pkgs, ... }:

let
  inherit (pkgs) glib systemd writeShellApplication;
in
{
  home.packages = [
    # Locked FIRST, since a VT switch back here asks no password; the lock is a unit that returns
    # at once (Type=simple), and a host without it still gets the greeter.
    (writeShellApplication {
      name = "switch-user";
      runtimeInputs = [
        glib
        systemd
      ];
      text = ''
        systemctl --user start lockscreen.service || true
        gdbus call --system --dest org.gnome.DisplayManager \
          --object-path /org/gnome/DisplayManager/LocalDisplayFactory \
          --method org.gnome.DisplayManager.LocalDisplayFactory.CreateTransientDisplay >/dev/null
      '';
    })
  ];
}
