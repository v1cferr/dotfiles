# GRADRADAR: the app stack up ON DEMAND around the tracking chain on a timer (collect, verify, notify).
# Why systemd, why the working-tree path and why that order: docs/notes/services/grad-radar.md
{
  config,
  pkgs,
  lib,
  ...
}:

let
  # Rule 19: everything this module reaches for, named once. deadnix fails the build on an
  # entry that stops being used, so the list cannot rot into a lie (rule 16).
  inherit (pkgs)
    docker
    docker-buildx
    docker-compose
    systemd
    writeShellScript
    ;

  # The working tree, not a store path (see the notes). Nix never reads it at eval time.
  repo = "${config.users.users.v1cferr.home}/Projects/GitHub/v1cferr/grad-radar";
  composeFile = "${repo}/docker-compose.dev.yml";

  # The same race as ./duo.nix: `after = docker.service` loses to socket activation.
  dockerReady = writeShellScript "grad-radar-wait-docker" ''
    for _ in $(seq 1 60); do ${docker}/bin/docker info >/dev/null 2>&1 && exit 0; sleep 1; done
    echo "grad-radar: docker was not ready in time" >&2; exit 1
  '';

  # A writable DOCKER_CONFIG with the plugins linked in: without it root does not find buildx.
  dockerCfgSetup = writeShellScript "grad-radar-docker-cfg" ''
    mkdir -p /run/grad-radar/cli-plugins
    ln -sf ${docker-buildx}/libexec/docker/cli-plugins/docker-buildx /run/grad-radar/cli-plugins/docker-buildx
    ln -sf ${docker-compose}/libexec/docker/cli-plugins/docker-compose /run/grad-radar/cli-plugins/docker-compose
  '';

  # `-p grad-radar` matches the compose's `name:`, so `just dev` and the service share volumes.
  dc = "${docker}/bin/docker compose -p grad-radar -f ${composeFile}";

  # ON DEMAND since 30/11/2026: the stack comes up for the run, its database dump is refreshed (the
  # 03:00 backup finds no container), and it goes back down, unless it was already up by hand.
  onDemand = writeShellScript "grad-radar-on-demand" ''
    set -u
    # A Persistent catch-up fires right at boot: the build still waits 2 min for the desktop.
    up=$(cut -d. -f1 /proc/uptime)
    [ "$up" -ge 120 ] || sleep $((120 - up))
    was=$(${systemd}/bin/systemctl is-active grad-radar.service || true)
    ${systemd}/bin/systemctl start grad-radar.service
    finish() {
      ${config.my.backup.postgresDump.grad-radar}/bin/backup-dump-grad-radar || true
      [ "$was" = active ] || ${systemd}/bin/systemctl stop grad-radar.service
    }
    trap finish EXIT
    set -e
    ${dc} exec -T backend python -m app.monitor --quiet
    ${dc} exec -T backend python -m app.verify
    ${dc} exec -T backend python -m app.notify
  '';
in
lib.mkIf config.my.services.grad-radar {
  my.backup.postgres.grad-radar = "grad-radar-db-1"; # a logical dump before each snapshot, never the hot volume

  virtualisation.docker.enable = true;
  users.users.v1cferr.extraGroups = [ "docker" ];
  environment.systemPackages = [ docker-compose ];

  systemd.services.grad-radar = {
    description = "GradRadar stack (compose: frontend + backend + db)";
    after = [
      "docker.service"
      "network-online.target"
    ];
    requires = [ "docker.service" ];
    wants = [ "network-online.target" ];
    path = [ docker ];

    environment = {
      DOCKER_CONFIG = "/run/grad-radar";
      DOCKER_BUILDKIT = "1";
    };

    unitConfig = {
      # The clone may not exist (a new host): SKIP the unit instead of leaving a red service.
      ConditionPathExists = composeFile;
    };

    serviceConfig = {
      Type = "oneshot";
      RemainAfterExit = true;
      RuntimeDirectory = "grad-radar";
      # The first start builds two images and runs `pnpm install` inside the container.
      TimeoutStartSec = "1800";
      ExecStartPre = [
        dockerReady
        dockerCfgSetup
        "${dc} build"
      ];
      ExecStart = "${dc} up -d --remove-orphans --wait";
      ExecStop = "${dc} down";
    };
  };

  # The monitor. Up to here the collector only ran when somebody typed `just monitor`.
  systemd.services.grad-radar-monitor = {
    description = "GradRadar: checks the official sources once";
    path = [ docker ];
    unitConfig.ConditionPathExists = composeFile;
    serviceConfig = {
      Type = "oneshot";
      # The order matters: `notify` reads what the two before it wrote. `verify` reports and does
      # NOT write, since a divergence can be a new schedule or a broken extractor. See the notes.
      ExecStart = onDemand;
    };
  };

  systemd.timers.grad-radar-monitor = {
    description = "GradRadar: periodic check of the sources";
    wantedBy = [ "timers.target" ];
    timerConfig = {
      # Twice a day; the window that matters lasts weeks, and more would be load on UFSCar.
      OnCalendar = "08:00,20:00";
      # The desktop spends nights off, so a missed check has to run late, not vanish.
      Persistent = true;
      RandomizedDelaySec = "15m";
    };
  };
}
