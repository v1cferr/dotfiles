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
  inherit (pkgs)
    coreutils
    iproute2
    openssh
    python3
    systemd
    writeShellApplication
    ;

  home = config.users.users.v1cferr.home;
  # The script and its server map live in the hub's gitignored docs/tmp: they name server paths
  # that must never reach a public repo, this one included.
  script = "${home}/Projects/GitHub/v1cferr/portfolio-weblog/docs/tmp/fai-sync/check.py";

  # Daily attempts, one real check a week: a Monday with the VPN down no longer waits 7 days.
  stamp = "${home}/.local/state/hub-fai-sync/last-ok";

  # Brings the FAI VPN up when it is down, runs the check, and drops the tunnel only if it raised
  # it. polkit already lets me start and stop vpn-fai.service (network/vpn.nix).
  run = writeShellApplication {
    name = "hub-fai-sync";
    runtimeInputs = [
      coreutils
      iproute2
      openssh
      python3
      systemd
    ];
    text = ''
      stamp=${stamp}
      if [ -f "$stamp" ] && [ $(( $(date +%s) - $(stat -c %Y "$stamp") )) -lt $((6 * 86400)) ]; then
        exit 0 # checked less than 6 days ago
      fi

      reach() { ssh -o BatchMode=yes -o ConnectTimeout=5 workstation true 2>/dev/null; }

      raised=false
      if ! reach; then
        if ! systemctl is-active --quiet vpn-fai.service; then
          echo "the FAI VPN is down; bringing it up for the check"
          systemctl reset-failed vpn-fai.service 2>/dev/null || true
          systemctl start vpn-fai.service
          raised=true
        fi
        # The tunnel takes ~10s and its routes ~10s more; past 3 min, today is a miss.
        for _ in $(seq 1 18); do
          reach && break
          sleep 10
        done
      fi

      rc=0
      python3 -I ${script} || rc=$?

      if [ "$raised" = true ]; then
        systemctl stop vpn-fai.service || true
        echo "the FAI VPN is down again"
      fi

      # 0 = no drift, 1 = drift reported: both count as this week's check.
      if [ "$rc" -le 1 ]; then
        mkdir -p "$(dirname "$stamp")"
        touch "$stamp"
      fi
      exit "$rc"
    '';
  };
in
lib.mkIf config.my.services.hub-fai-sync {
  systemd.services.hub-fai-sync = {
    description = "Checks the FAI repos behind the hub's project cards for drift";
    unitConfig.ConditionPathExists = script;
    wants = [ "network-online.target" ];
    after = [ "network-online.target" ];
    serviceConfig = {
      Type = "oneshot";
      # As me: `ssh workstation` uses my ~/.ssh config and key, and /run/secrets/ntfy_topic is mine.
      User = "v1cferr";
      ExecStart = "${run}/bin/hub-fai-sync";
      # 1 = drift found (reported and notified), 2 = the server stayed unreachable: neither is a failure.
      SuccessExitStatus = [
        1
        2
      ];
    };
  };

  systemd.timers.hub-fai-sync = {
    description = "Daily attempt at the weekly drift check of the hub's FAI project cards";
    wantedBy = [ "timers.target" ];
    timerConfig = {
      # Every morning; the wrapper skips when the last good check is under 6 days old.
      OnCalendar = "*-*-* 10:00:00";
      Persistent = true;
      RandomizedDelaySec = "30m";
    };
  };
}
