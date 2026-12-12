# ANTIGRAVITY CLI (`agy`): the package plus the one thing worth declaring, its MCP servers.
# Why a merge at activation and never a symlink: docs/notes/apps/antigravity-cli.md
{
  config,
  lib,
  pkgs,
  osConfig,
  ...
}:

let
  # Rule 19: everything this module reaches for, named once. deadnix fails the build on an
  # entry that stops being used, so the list cannot rot into a lie (rule 16).
  inherit (pkgs)
    antigravity-cli
    jq
    writeText
    ;

  mcpFile = "${config.home.homeDirectory}/.gemini/config/mcp_config.json";

  # `serverUrl` and NOT `url`: the legacy key is refused by 1.1.x, and the CLI says nothing when a
  # server fails to parse, it just is not there.
  declared = builtins.toJSON {
    mcpServers.basic-memory.serverUrl = osConfig.my.memory.servers.general.url;
    # context-mcp: modules/home/services/basic-memory.nix
    mcpServers.context = {
      command = "context-mcp";
      args = [
        "--agent"
        "agy"
      ];
    };
  };
in
{
  home.packages = [ antigravity-cli ];

  # The machine rules every agent gets (nixos/services/agent-rules.md). agy reads
  # ~/.gemini/AGENTS.md as global rules (in its binary); GEMINI.md is left free for its own memory.
  home.file.".gemini/AGENTS.md".text = osConfig.my.agents.rules;

  # A MERGE and never a generated file: `agy` rewrites this path itself, so Nix owns the keys it
  # declares and leaves the rest alone (rule 14). Idempotent, so every rebuild reasserts it.
  home.activation = lib.mkIf osConfig.my.services.basic-memory {
    antigravityMcp = lib.hm.dag.entryAfter [ "writeBoundary" ] ''
      file="${mcpFile}"
      run mkdir -p "$(dirname "$file")"
      # First run leaves the file EMPTY (0 bytes), and jq cannot parse that, so it starts from {}.
      if [ ! -s "$file" ]; then
        run cp ${writeText "agy-mcp-config.json" declared} "$file"
        run chmod 600 "$file"
      else
        tmp=$(mktemp)
        # `*` is jq's RECURSIVE merge, so another server already in there survives.
        run ${lib.getExe jq} --argjson add ${lib.escapeShellArg declared} '. * $add' "$file" \
          > "$tmp"
        run mv "$tmp" "$file"
      fi
    '';
  };
}
