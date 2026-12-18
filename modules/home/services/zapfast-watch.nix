# ZapFast kept up for the Orca bot that reads its archive: open at login, a push when it goes stale.
# Why on-failure and not always, and what counts as healthy: docs/notes/apps/zapfast.md
{ lib, pkgs, ... }:

let
  # Rule 19: everything this module reaches for, named once.
  inherit (pkgs)
    coreutils
    notify
    procps
    writeShellApplication
    ;

  zapfastWatch = writeShellApplication {
    name = "zapfast-watch";
    runtimeInputs = [
      coreutils
      notify
      procps
    ];
    text = builtins.readFile ./scripts/zapfast-watch.sh;
  };
in
{
  # The autostart panel's unit: tray-only, Restart=on-failure, one instance (modules/home/desktop/autostart.nix).
  my.autostart.zapfast = true;

  # The net under the restart: a deliberate quit, a launcher copy that died, or a dead link.
  systemd.user.services.zapfast-watch = {
    Unit.Description = "ZapFast watch: running, and its archive written in the last 3 h";
    Service = {
      Type = "oneshot";
      ExecStart = lib.getExe zapfastWatch;
      StateDirectory = "zapfast-watch"; # ~/.local/state/zapfast-watch: one file per alert already sent
    };
  };
  systemd.user.timers.zapfast-watch = {
    Unit.Description = "ZapFast watch, every 30 min while awake";
    Timer.OnCalendar = [
      "*-*-* 08..22:00/30" # 08:00 to 22:30
      "*-*-* 23:00" # and the last one at 23:00
    ];
    Install.WantedBy = [ "timers.target" ];
  };
}
