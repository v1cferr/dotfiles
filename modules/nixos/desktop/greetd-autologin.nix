# GREETD WITH AUTOLOGIN: the login of a machine that must hold a live session with nobody at it.
# A ROLE, imported by the host. Why greetd and not LightDM: docs/decisions/0023-greetd-instead-of-lightdm.md
{
  config,
  lib,
  pkgs,
  ...
}:

let
  inherit (pkgs) tuigreet coreutils;
  sessions = config.services.displayManager.sessionData;
  # LightDM's exact launch (session wrapper around start-hyprland) plus the XDG names it exported:
  # without them the wrapper fakes graphical-session.target early, see decision 0023.
  hyprland = lib.concatStringsSep " " [
    (lib.getExe' coreutils "env")
    "XDG_SESSION_TYPE=wayland XDG_CURRENT_DESKTOP=Hyprland XDG_SESSION_DESKTOP=Hyprland"
    sessions.wrapper
    (lib.getExe' config.programs.hyprland.package "start-hyprland")
  ];
in
{
  services.greetd = {
    enable = true;
    useTextGreeter = true; # tuigreet owns tty1, so boot and unit messages stay off it
    settings = {
      # AUTOLOGIN, once per greetd start (the boot): Sunshine captures a LIVE session.
      initial_session = {
        user = "v1cferr";
        command = hyprland;
      };
      # After a logout or a crash: a text greeter on the TTY, with no X server and nothing on the GPU.
      default_session.command = lib.concatStringsSep " " [
        (lib.getExe tuigreet)
        "--time --remember --remember-user-session --asterisks"
        "--sessions ${sessions.desktops}/share/wayland-sessions"
        "--session-wrapper ${sessions.wrapper}"
      ];
    };
  };
}
