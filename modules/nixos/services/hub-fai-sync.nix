# HUB FAI SYNC: a weekly, read-only check of the FAI·UFSCar repos behind the hub's project cards.
# What it reads, why it is local and how to act on it: docs/notes/services/hub-fai-sync.md
{
  config,
  lib,
  pkgs,
  ...
}:

let
  # Rule 19: everything this module reaches for, named once.
  inherit (pkgs) openssh python3;

  home = config.users.users.v1cferr.home;
  # The script and its server map live in the hub's gitignored docs/tmp: they name server paths
  # that must never reach a public repo, this one included.
  script = "${home}/Projects/GitHub/v1cferr/portfolio-weblog/docs/tmp/fai-sync/check.py";
in
lib.mkIf config.my.services.hub-fai-sync {
  systemd.services.hub-fai-sync = {
    description = "Checks the FAI repos behind the hub's project cards for drift";
    unitConfig.ConditionPathExists = script;
    path = [ openssh ];
    serviceConfig = {
      Type = "oneshot";
      # As me: `ssh workstation` uses my ~/.ssh config and key, and /run/secrets/ntfy_topic is mine.
      User = "v1cferr";
      ExecStart = "${python3}/bin/python3 -I ${script}";
      # 1 = drift found (reported and notified), 2 = the FAI VPN is down: neither is a failure.
      SuccessExitStatus = [
        1
        2
      ];
    };
  };

  systemd.timers.hub-fai-sync = {
    description = "Weekly drift check of the hub's FAI project cards";
    wantedBy = [ "timers.target" ];
    timerConfig = {
      # Monday morning, when the VPN is usually up for work; a missed run goes on the next boot.
      OnCalendar = "Mon *-*-* 10:00:00";
      Persistent = true;
      RandomizedDelaySec = "30m";
    };
  };
}
