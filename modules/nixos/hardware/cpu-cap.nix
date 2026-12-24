# CPU CAP: background work (nix builds, Docker, the agents' Orca terminals) never takes past a fixed share.
# Why these three and not the session, and how to check it: docs/notes/hardware/power.md
{
  config,
  lib,
  pkgs,
  ...
}:

let
  inherit (pkgs) writeShellApplication;
  cfg = config.my.cpuCap;
  enabled = cfg.percent != null;
  # CPUQuota counts in percent of ONE CPU, so the share of the machine is percent x threads.
  quota = "${toString (cfg.percent * cfg.threads)}%";
  slice = "system-capped.slice";

  # Orca names its terminal slice after the daemon's id, which changes on every daemon start, and
  # with underscores, so no prefix drop-in (`foo-.slice.d`) can match it. Capped where it appears.
  capOrca = writeShellApplication {
    name = "cpu-cap-orca";
    runtimeInputs = [ config.systemd.package ];
    text = ''
      shopt -s nullglob
      for f in "$XDG_RUNTIME_DIR"/systemd/transient/orca_ptys_*.slice; do
        unit="$(basename "$f")"
        # Only once per slice: the drop-in it writes lands in this same directory.
        [ "$(systemctl --user show "$unit" -P CPUQuotaPerSecUSec)" = infinity ] || continue
        systemctl --user set-property --runtime "$unit" CPUQuota=${quota} || true
      done
    '';
  };
in
{
  options.my.cpuCap = {
    percent = lib.mkOption {
      type = lib.types.nullOr (lib.types.ints.between 1 100);
      default = null;
      example = 70;
      description = "Share of the whole CPU that background work may take; null disables the cap.";
    };
    threads = lib.mkOption {
      type = lib.types.ints.positive;
      description = "The host's hardware threads, since CPUQuota counts in percent of one CPU.";
    };
  };

  config = lib.mkIf enabled {
    # One shared ceiling for builds and containers. Under system.slice, so game-fence still idles it.
    systemd.slices.system-capped = {
      description = "Background work under a fixed CPU ceiling";
      sliceConfig.CPUQuota = quota;
    };
    systemd.services.nix-daemon.serviceConfig.Slice = slice;
    virtualisation.docker.daemon.settings.cgroup-parent =
      lib.mkIf config.virtualisation.docker.enable slice;

    # Each Orca terminal slice gets the same ceiling on its own: a new one appears in the
    # transient directory, the path unit fires, the oneshot caps every slice found there.
    systemd.user.services.cpu-cap-orca = {
      description = "Caps the CPU of Orca's terminal slices";
      # A burst of terminals passes systemd's default of 5 starts in 10 s, and that failure takes the
      # path unit down with it. What paces it is the path's TriggerLimit below.
      startLimitIntervalSec = 0;
      serviceConfig = {
        Type = "oneshot";
        ExecStart = lib.getExe capOrca;
      };
    };
    systemd.user.paths.cpu-cap-orca = {
      description = "Watches for new Orca terminal slices";
      wantedBy = [ "default.target" ];
      pathConfig = {
        PathChanged = "%t/systemd/transient";
        TriggerLimitIntervalSec = "10s";
        TriggerLimitBurst = 50;
      };
    };
  };
}
