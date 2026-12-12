# OPENCODE: the agent CLI, on OpenRouter ONLY and only through zero-data-retention endpoints.
# Why a generated opencode.json is safe, and why one provider: docs/notes/apps/opencode.md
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
    # Layer 2: it ships weekly, and the release lags (26.11 has 2.3 against unstable's 2.4 on 04/12/2026).
    package = unstable.opencode;
    # ~/.config/opencode/AGENTS.md: the machine rules every agent gets (nixos/services/agent-rules.md).
    context = osConfig.my.agents.rules;
    # Stylix still writes OpenCode 1's tui.json, which 2.x never reads. The theme pick lives in the
    # app-owned cli.json (state, rule 6; 2.x rewrites it from the TUI), so the dead file goes.
    tui = lib.mkForce { };
    # 2.x reads servers under `mcp.servers`; at the top of `mcp` they parse as valid and are
    # silently ignored (`opencode mcp list`: none, 12/12/2026), Basic Memory included.
    settings.mcp.servers = lib.mkIf osConfig.my.services.basic-memory {
      basic-memory = {
        type = "remote";
        url = osConfig.my.memory.servers.general.url;
      };
      # context-mcp: modules/home/services/basic-memory.nix
      context = {
        type = "local";
        command = [
          "context-mcp"
          "--agent"
          "opencode"
        ];
      };
    };
    # opencode expands `{file:}` at startup, so only the PATH reaches the store (rule 12).
    # Inert until `sync-secrets` has put the key in the vault. V2 schema (`providers`, `settings`).
    settings.providers = lib.mkIf (osConfig.sops.secrets ? openrouter_api_key) {
      openrouter = {
        settings.apiKey = "{file:${osConfig.sops.secrets.openrouter_api_key.path}}";
        # Every request asks for ZDR endpoints only, on top of the account-wide switch
        # (openrouter.ai/settings/privacy): a request flag can tighten the account, never loosen it.
        body.provider = {
          zdr = true;
          data_collection = "deny";
        };
      };
    };
    settings.model = "openrouter/moonshotai/kimi-k3.1-pro";
    # Titles and summaries: OpenCode's built-in `title` agent, on a cheap ZDR model.
    settings.agents.title.model = "openrouter/deepseek/deepseek-v4.1-flash";
    # One provider: OpenRouter. The rest (OpenCode Zen's free models, the ChatGPT login, the local
    # probe) are denied by policy, so nothing can pick a non-ZDR route by accident. Last match wins.
    settings.policies = [
      {
        action = "provider.use";
        resource = "*";
        effect = "deny";
      }
      {
        action = "provider.use";
        resource = "openrouter";
        effect = "allow";
      }
    ];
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
