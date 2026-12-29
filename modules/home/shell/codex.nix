# CODEX (OpenAI's CLI): the package. Its declared config is Codex's SYSTEM layer, installed by
# modules/nixos/services/codex.nix; ~/.codex/config.toml is left to Codex: docs/notes/apps/codex.md
{
  config,
  lib,
  pkgs,
  osConfig,
  ...
}:

let
  inherit (pkgs) codex;
  inherit (pkgs.vimPlugins) tokyonight-nvim;

  # The preset's official .tmTheme, the one bat uses. A preset with no entry leaves Codex on its
  # own default highlighter (it warns at startup).
  tmThemes.tokyo-night = "${tokyonight-nvim}/extras/sublime/tokyonight_night.tmTheme";
  preset = config.my.theme.name;
in
{
  programs.codex = {
    enable = true;
    # ./pkgs/codex, the OFFICIAL release binary: even unstable lags upstream by a release.
    package = codex;
    # `settings` stays EMPTY on purpose: it would make ~/.codex/config.toml a read-only store
    # file, and Codex PERSISTS into it at runtime (/model, approvals, servers).
    # ~/.codex/AGENTS.md: the machine rules every agent gets (modules/nixos/services/agent-rules.md).
    context = osConfig.my.agents.rules;
  };

  # Picked by `tui.theme` in ./codex/config.toml, a literal file, hence the fixed name.
  home.file.".codex/themes/my-theme.tmTheme" = lib.mkIf (tmThemes ? ${preset}) {
    source = tmThemes.${preset};
  };
}
