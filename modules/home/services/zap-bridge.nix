# ZAP-BRIDGE: the WhatsApp group bridge for my Orca bot, as a user service from the app's own module.
# The hand-made config, the secret env file and the re-link on exit 3: docs/notes/services/zap-bridge.md
{
  config,
  inputs,
  lib,
  pkgs,
  ...
}:

let
  # Rule 19: everything this module reaches for, named once.
  inherit (pkgs)
    coreutils
    curl
    findutils
    gnugrep
    notify
    systemd
    writeShellApplication
    ;

  zapRelink = writeShellApplication {
    name = "zap-relink";
    runtimeInputs = [
      config.services.zap-bridge.package
      coreutils
      curl
      gnugrep
      systemd
    ];
    text = builtins.readFile ./scripts/zap-relink.sh;
  };

  zapBridgeAlert = writeShellApplication {
    name = "zap-bridge-alert";
    runtimeInputs = [
      coreutils
      findutils
      notify
    ];
    text = builtins.readFile ./scripts/zap-bridge-alert.sh;
  };
in
{
  imports = [ inputs.zap-bridge.homeManagerModules.default ];

  services.zap-bridge = {
    enable = true;
    # The webhook secret (ZAP_BRIDGE_WEBHOOK_URL=...). A string, never a Nix path, so it stays out of
    # the store; the leading "-" lets the unit start without it. config.toml stays at the XDG default.
    environmentFile = "-/home/v1cferr/.config/zap-bridge/env";
    # whisper.cpp model for audio/video transcripts, downloaded by hand; a string, so not in the store.
    whisperModel = "/home/v1cferr/.local/state/zap-bridge/models/ggml-small.bin";
  };

  # A lost login stays down on purpose, so it has to be loud: a push that names `zap-relink`.
  systemd.user.services.zap-bridge.Unit.OnFailure = [ "zap-bridge-alert.service" ];
  systemd.user.services.zap-bridge-alert = {
    Unit.Description = "Pushes to the phone when zap-bridge gives up";
    Service = {
      Type = "oneshot";
      ExecStart = lib.getExe zapBridgeAlert;
      # A push that fails (no network yet at boot) is tried again.
      Restart = "on-failure";
      RestartSec = 60;
    };
  };

  home.packages = [
    zapRelink
    # career-intel: the job posting CLI the bot's skill calls, from the same input. Not a service; JobSpy stays off.
    inputs.zap-bridge.packages.${pkgs.stdenv.hostPlatform.system}.career-intel
  ];
}
