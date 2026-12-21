# How the laptop gets a system without compiling one: the R2 cache first, then the desk builds.
# Why the desk, and when the daily upgrade holds back: docs/notes/repo/remote-builds.md
{
  config,
  lib,
  pkgs,
  ...
}:

let
  inherit (pkgs) procps writeShellApplication;

  # Never in the middle of play: a stream of the desk, or a game run here.
  notPlaying = writeShellApplication {
    name = "upgrade-not-playing";
    runtimeInputs = [ procps ];
    text = ''
      if pgrep -f -i 'moonlight|wow\.exe|umu-run' >/dev/null; then
        echo "a stream or a game is running: upgrade skipped until the next run"
        exit 1
      fi
    '';
  };
in
{
  my.remoteBuilder.use = {
    enable = true;
    # Through wg0 even at home (hosts/t480s/vpn.nix routes the desk into the tunnel).
    address = "192.168.1.10";
    # The desk's /etc/ssh/ssh_host_ed25519_key.pub (21/12/2026).
    hostKey = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIA698WMcTv8aI8RGmrGJWBQerIfnF9v8q5wegp8juGbL";
  };

  # The desk's changes reach the laptop by themselves: main from GitHub, after the nightly
  # (cache.yml, 02:37 here) has gated it and pushed this closure to R2. `--refresh` is the
  # module's own, so it always reads the newest main; the private input is never touched.
  system.autoUpgrade = {
    enable = true;
    flake = "github:v1cferr/dotfiles#t480s";
    operation = "switch"; # the new Hyprland and Quickshell show up without a reboot
    dates = "04:30";
    persistent = true; # asleep at 04:30 means the run happens at wake
    randomizedDelaySec = "10min";
  };

  systemd.services.nixos-upgrade = {
    unitConfig.ConditionACPower = true; # on battery a switch is a cost, and it waits for the plug
    serviceConfig.ExecCondition = lib.getExe notPlaying;
    # The failure that matters (the desk away, a red eval) is a bubble, not a journal line.
    onFailure = [ "nixos-upgrade-alert.service" ];
  };
  systemd.services.nixos-upgrade-alert = {
    description = "Tells that the daily upgrade failed";
    serviceConfig.Type = "oneshot";
    script = ''
      ${lib.getExe config.my.alert} nixos-upgrade system-software-update "Daily upgrade failed" \
        "journalctl -u nixos-upgrade -b for why; the desk may be away (docs/notes/repo/remote-builds.md)."
    '';
  };
}
