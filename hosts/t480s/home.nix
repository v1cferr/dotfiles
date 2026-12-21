# The part of my home that only THIS laptop has: with no lock of its own, "lock" means the greeter.
# Why the session lock stayed on the desk: docs/decisions/0018-a-shared-laptop.md
{ lib, ... }:

{
  home-manager.users.v1cferr = {
    imports = [
      ../../modules/home/desktop/greeter-switch.nix # `session-lock` hands the screen to GDM's greeter
    ];

    # Hotspots and public Wi-Fi on the road: the tray icon lists and joins networks, and brings
    # nm-connection-editor, which the bar's network pill opens on a right click.
    services.network-manager-applet.enable = true;

    # On battery, nothing runs that the laptop does not need (docs/notes/hardware/power.md).
    my.autostart.orca = lib.mkForce false; # opened by hand; it idled at ~40% CPU after login
    services.signalsift.enable = lib.mkForce false; # GPU-only feed daemon: the desk's job
  };
}
