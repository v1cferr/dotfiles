# HORIZON, the user side (the package is pkgs/horizon-launcher/package.nix), opt-in per host.
# Why only the desk, and what the launcher owns in ~/.local/share: docs/notes/apps/horizon.md
{
  config,
  lib,
  pkgs,
  ...
}:

{
  options.my.games.horizon.enable =
    lib.mkEnableOption "Horizon, the Rust rewrite of Minecraft: Java Edition";

  config = lib.mkIf config.my.games.horizon.enable {
    home.packages = [ pkgs.horizon-launcher ]; # the official launcher in an FHS env (./pkgs)
  };
}
