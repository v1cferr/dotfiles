# THE CORE: Nix/flakes, the GC ceilings, the journal cap, nix-ld and the locale.
# Why each ceiling is the number it is: docs/notes/repo/core.md
{ config, ... }:

{
  # ── Nix / flakes ─────────────────────────────────────────────────────────
  nix.settings.experimental-features = [
    "nix-command"
    "flakes"
  ];
  # SCHEDULED dedup, not auto-optimise-store: on btrfs the per-build metadata churn is CoW.
  nix.optimise = {
    automatic = true;
    dates = [ "03:45" ]; # idle, and far from the weekly GC
  };
  # nh: a build progress tree plus a package diff, and THE scheduled GC. nh's and not nix.gc's:
  # it caps by COUNT, which nix-collect-garbage cannot (30d of rebuilds had piled up 77 generations).
  programs.nh = {
    enable = true;
    # SSOT of the repo path (rule 11): zsh.nix reads it through osConfig instead of repeating it.
    flake = "${config.users.users.v1cferr.home}/Projects/GitHub/v1cferr/dotfiles";
    clean = {
      enable = true; # weekly (Mon 00:00); nix.gc stays OFF, two collectors is rule 14
      extraArgs = "--keep 5 --keep-one"; # 5 = Limine's menu; --keep-one spares each direnv devShell
    };
  };
  # Space-reactive GC. 15/50 GiB and not 1/5: the partition is shared with 506 GiB of games and
  # media, so 1 GiB left is already after the accident.
  nix.settings.min-free = 15 * 1024 * 1024 * 1024; # 15 GiB, the floor that triggers the GC
  nix.settings.max-free = 50 * 1024 * 1024 * 1024; # 50 GiB, the target to free when it triggers
  # 1 MiB stalls big NARs ("download buffer is full"); 64 and not more, since 16 parallel
  # substitutions can each fill one on a 15 GiB machine.
  nix.settings.download-buffer-size = 64 * 1024 * 1024;
  # The FAI's cache for FAI Meet built from source: TRUSTED, not queried. Only reachable through the
  # VPN, so as a default substituter it timed out every build without it; fai-meet-latest opts in.
  nix.settings.extra-trusted-substituters = [ "https://meet.sup.fai.ufscar.br/nix-cache" ];
  nix.settings.extra-trusted-public-keys = [
    "fai-meet-cache-1:QvxpDR+nysieV4rwF/1BI+yVSYXgWT5L5YCtz7Xc+tY="
  ];

  # The journal's cap. The default is 10% of the FS, which here would be ~92 GiB, growing
  # legitimately with nothing raising a flag. Sync every minute, not 5: a power cut loses at most
  # the last minute of log (docs/notes/hardware/power-loss.md).
  services.journald.settings.Journal = {
    # NixOS set it until 26.05; systemd's own "auto" only persists if /var/log/journal already exists.
    Storage = "persistent";
    SystemMaxUse = "2G";
    SystemMaxFileSize = "128M";
    SyncIntervalSec = "1m";
  };
  # Idle priority: a build yields CPU and disk to the session, so it never freezes the stream.
  nix.daemonCPUSchedPolicy = "idle";
  nix.daemonIOSchedClass = "idle";
  nixpkgs.config.allowUnfree = true; # google-chrome, codex, and so on
  # bitwarden-desktop is stuck on Electron 39 (EOL). Review this when bumping Bitwarden.
  nixpkgs.config.permittedInsecurePackages = [ "electron-39.8.10" ];

  # nix-ld: the loader generic dynamic binaries look for (Zed's downloaded language servers, python wheels).
  programs.nix-ld.enable = true;
  # The setuid fusermount3 the rclone mounts (Drive, the FAI workstation) need. Opt-in since 26.11,
  # where only the portal still turned it on as a side effect.
  programs.fuse.enable = true;

  # en-US by preference; pt_BR is generated only for the lockscreen clock's LC_TIME (rule 17).
  time.timeZone = "America/Sao_Paulo";
  # chrony with NTS against NTP.br (Brazilian legal time, cesium + GPS stratum 1); replaces timesyncd.
  services.chrony = {
    enable = true;
    enableNTS = true;
    servers = [
      "a.st1.ntp.br"
      "b.st1.ntp.br"
      "c.st1.ntp.br"
      "d.st1.ntp.br"
      "gps.jd.ntp.br"
      "gps.ce.ntp.br"
    ];
  };
  i18n.defaultLocale = "en_US.UTF-8";
  i18n.supportedLocales = [
    "en_US.UTF-8/UTF-8"
    "pt_BR.UTF-8/UTF-8"
  ];
}
