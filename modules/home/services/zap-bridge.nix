# ZAP-BRIDGE: the WhatsApp group bridge for my Orca bot, as a user service from the app's own module.
# The hand-made config, the secret env file and the re-link on exit 3: docs/notes/services/zap-bridge.md
{ inputs, pkgs, ... }:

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

  # career-intel: the job posting CLI the bot's skill calls, from the same input. Not a service; JobSpy stays off.
  home.packages = [ inputs.zap-bridge.packages.${pkgs.stdenv.hostPlatform.system}.career-intel ];
}
