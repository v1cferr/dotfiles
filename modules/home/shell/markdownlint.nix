# The machine-wide markdownlint rules (aligned tables), linked under the 2 names the tools look for at
# home, for every editor and CLI: docs/notes/repo/flake.md
{ ... }:

{
  # .markdownlintrc for markdownlint-cli, .markdownlint.jsonc for markdownlint-cli2 and the editors.
  home.file.".markdownlintrc".source = ../../../.config/markdownlint-global.jsonc;
  home.file.".markdownlint.jsonc".source = ../../../.config/markdownlint-global.jsonc;
}
