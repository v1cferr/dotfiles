# The part of my home that only THIS laptop has: the desk's lock without its lock at login, and
# GDM's greeter to hand the laptop over: docs/decisions/0018-a-shared-laptop.md
{ lib, pkgs, ... }:

let
  inherit (pkgs) nixos-artwork;
  # The same two NixOS artworks the desktop falls back to with no photos (wallpaper.nix).
  art = name: "${nixos-artwork.wallpapers.${name}}/share/backgrounds/nixos";
in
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
      pools = {
        primary = art "catppuccin-mocha";
        secondary = art "waterfall";
      };
    };

    # Hotspots and public Wi-Fi on the road: the tray icon lists and joins networks. The bar's tray
    # shows StatusNotifierItems only, and Home Manager passes nm-applet `--indicator` only with this.
    services.network-manager-applet.enable = true;
    xsession.preferStatusNotifierItems = true;

    # `desk` opens a shell on the desk and `desk btop` runs one program there. The password and the
    # code are asked once: later connections reuse the first for 10 min. docs/notes/network/ssh.md
    programs.zsh.shellAliases.desk = "ssh -t desk";
    programs.ssh.settings."desk ex-b560m-v5 192.168.1.10" = {
      ControlMaster = "auto";
      ControlPath = "~/.ssh/cm-%r@%h:%p";
      ControlPersist = "10m";
      # A suspend or a new network kills the master; 45 s of silence drops it instead of hanging.
      ServerAliveInterval = 15;
      ServerAliveCountMax = 3;
    };

    # On battery, nothing runs that the laptop does not need (docs/notes/hardware/power.md).
    my.hypr.plainOnBattery = true; # no blur, no shadow; the animations stay
    my.zen.av1 = false; # the UHD 620 has no AV1 decoder: sites send VP9 or H.264, which it has
    my.autostart.orca = lib.mkForce false; # opened by hand; it idled at ~40% CPU after login
    services.signalsift.enable = lib.mkForce false; # GPU-only feed daemon: the desk's job
  };
}
