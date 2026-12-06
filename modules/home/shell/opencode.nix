# OPENCODE: the multi-provider agent CLI (OpenRouter, the local Ollama), through home-manager's module.
# Why a generated opencode.json is safe, and the local models: docs/notes/apps/opencode.md
{
  lib,
  pkgs,
  osConfig,
  ...
}:

let
  # Rule 19: everything this module reaches for, named once.
  inherit (pkgs)
    unstable # the CHANNEL and not a package, so `unstable.x` stays greppable at each use site
    ;
in
{
  programs.opencode = {
    enable = true;
    # Layer 2: the 26.05 channel sits a major behind (1.15 against 2.0 on 25/10/2026).
    package = unstable.opencode;
    settings.mcp = lib.mkIf osConfig.my.services.basic-memory {
      basic-memory = {
        type = "remote";
        url = osConfig.my.memory.servers.general.url;
      };
    };
    # opencode expands `{file:}` at startup, so only the PATH reaches the store (rule 12).
    # Inert until `sync-secrets` has put the key in the vault. V2 schema (`providers`, `settings`).
    settings.providers = lib.mkIf (osConfig.sops.secrets ? openrouter_api_key) {
      openrouter.settings.apiKey = "{file:${osConfig.sops.secrets.openrouter_api_key.path}}";
    };
    # V2 allows everything by default; these ask first. Appended to the base policy, last match wins.
    settings.permissions =
      map
        (action: {
          inherit action;
          resource = "*";
          effect = "ask";
        })
        [
          "edit"
          "shell"
          "external_directory"
        ];
  };
}
