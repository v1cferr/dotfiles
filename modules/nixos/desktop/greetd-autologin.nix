# GREETD WITH AUTOLOGIN: the login of a machine that must hold a live session with nobody at it.
# A ROLE, imported by the host. Why greetd and not LightDM: docs/decisions/0023-greetd-instead-of-lightdm.md
{
  config,
  lib,
  pkgs,
  ...
}:

let
  inherit (pkgs)
    tuigreet
    coreutils
    jq
    writeShellApplication
    ;
  user = "v1cferr";
  sessions = config.services.displayManager.sessionData;
  # LightDM's exact launch (session wrapper around start-hyprland) plus the XDG names it exported:
  # without them the wrapper fakes graphical-session.target early, see decision 0023.
  hyprland = lib.concatStringsSep " " [
    (lib.getExe' coreutils "env")
    "XDG_SESSION_TYPE=wayland XDG_CURRENT_DESKTOP=Hyprland XDG_SESSION_DESKTOP=Hyprland"
    sessions.wrapper
    (lib.getExe' config.programs.hyprland.package "start-hyprland")
  ];
  # `session-logout`: the power menu's log out on this host. --no-block, because the unit ends the
  # very session that asks for it.
  sessionLogout = writeShellApplication {
    name = "session-logout";
    text = "exec systemctl start --no-block greetd-relogin.service";
  };
in
{
  services.greetd = {
    enable = true;
    useTextGreeter = true; # tuigreet owns tty1, so boot and unit messages stay off it
    settings = {
      # AUTOLOGIN, once per greetd start (the boot, or a log out below): Sunshine needs a LIVE session.
      initial_session = {
        inherit user;
        command = hyprland;
      };
      # After a crash: a text greeter on the TTY, with no X server and nothing on the GPU.
      default_session.command = lib.concatStringsSep " " [
        (lib.getExe tuigreet)
        "--time --remember --remember-user-session --asterisks"
        "--sessions ${sessions.desktops}/share/wayland-sessions"
        "--session-wrapper ${sessions.wrapper}"
      ];
    };
  };

  # LOG OUT = a fresh autologin, so the session comes back LOCKED on the lockscreen and nothing else
  # asks for the password. Only a log out restarts greetd, so a session that fails lands on tuigreet.
  systemd.services.greetd-relogin = {
    description = "Ends the desktop session and restarts greetd, so the autologin runs again";
    path = [
      config.systemd.package
      jq
    ];
    serviceConfig.Type = "oneshot";
    script = ''
      loginctl terminate-user ${user} || true
      # Wait (up to 20 s) until the graphical session is gone, or the restart would race its close.
      for _ in $(seq 40); do
        loginctl list-sessions --json=short \
          | jq -e 'any(.[]; .user == "${user}" and .class == "user")' >/dev/null || break
        sleep 0.5
      done
      systemctl restart greetd.service
    '';
  };

  # Only this user, only this unit, only `start`: the log out runs with no password prompt.
  security.polkit.extraConfig = ''
    polkit.addRule(function (action, subject) {
      if (action.id == "org.freedesktop.systemd1.manage-units" &&
          action.lookup("unit") == "greetd-relogin.service" &&
          action.lookup("verb") == "start" &&
          subject.user == "${user}") {
        return polkit.Result.YES;
      }
    });
  '';

  environment.systemPackages = [ sessionLogout ];
}
