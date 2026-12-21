# The part of my home that only THIS laptop has: the desk's lock without its lock at login, and
# GDM's greeter to hand the laptop over: docs/decisions/0018-a-shared-laptop.md
{ lib, ... }:

{
  home-manager.users.v1cferr = {
    imports = [
      ../../modules/home/desktop/lockscreen # SUPER+L: the desk's lock, plus hypridle
      ../../modules/home/desktop/greeter-switch.nix # SUPER+SHIFT+L: locks, then GDM's greeter for Cesar
    ];

    # GDM already asked for the password, so no second one at login. Locked and idle for 30 s more,
    # the panel goes dark: on battery it is one of the biggest draws.
    my.lockscreen = {
      atLogin = false;
      screenOffAfter = 330;
    };

    # Hotspots and public Wi-Fi on the road: the tray icon lists and joins networks. The bar's tray
    # shows StatusNotifierItems only, and Home Manager passes nm-applet `--indicator` only with this.
    services.network-manager-applet.enable = true;
    xsession.preferStatusNotifierItems = true;

    # On battery, nothing runs that the laptop does not need (docs/notes/hardware/power.md).
    my.autostart.orca = lib.mkForce false; # opened by hand; it idled at ~40% CPU after login
    services.signalsift.enable = lib.mkForce false; # GPU-only feed daemon: the desk's job
  };
}
