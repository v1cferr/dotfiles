# ANTIGRAVITY CLI (`agy`): the package plus what is worth declaring, its MCP servers and color scheme.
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
  settingsFile = "${config.home.homeDirectory}/.gemini/antigravity-cli/settings.json";

  # agy's built-in scheme per preset. "terminal" draws with the terminal's own colors, so a preset
  # with no entry still follows kitty.
  colorScheme = { tokyo-night = "tokyo night"; }.${config.my.theme.name} or "terminal";

  merge =
    file: json:
    lib.hm.dag.entryAfter [ "writeBoundary" ] ''
      file="${file}"
      run mkdir -p "$(dirname "$file")"
      # First run leaves the file EMPTY (0 bytes), and jq cannot parse that, so it starts from {}.
      if [ ! -s "$file" ]; then
        run cp ${writeText "agy-config.json" json} "$file"
        run chmod 600 "$file"
      else
        tmp=$(mktemp)
        # `*` is jq's RECURSIVE merge, so whatever else is already in there survives.
        run ${lib.getExe jq} --argjson add ${lib.escapeShellArg json} '. * $add' "$file" \
          > "$tmp"
        run mv "$tmp" "$file"
      fi
    '';

  # `serverUrl` and NOT `url`: the legacy key is refused by 1.1.x, and the CLI says nothing when a
  # server fails to parse, it just is not there.
  servers = lib.optionalAttrs osConfig.my.services.basic-memory {
    basic-memory.serverUrl = osConfig.my.memory.servers.general.url;
    # context-mcp: modules/home/services/basic-memory.nix
    context = {
      command = "context-mcp";
      args = [
        "--agent"
        "agy"
      ];
    };
  };
in
{
  options.my.agy.mcpServers = lib.mkOption {
    type = lib.types.attrsOf (lib.types.attrsOf lib.types.anything);
    readOnly = true;
    default = servers;
    description = "The MCP servers agy is given, for the MCP page (docs/notes/network/mcp-page.md).";
  };

  config = {
    home.packages = [ antigravity-cli ];

    # The machine rules every agent gets (nixos/services/agent-rules.md). agy reads
    # ~/.gemini/AGENTS.md as global rules (in its binary); GEMINI.md is left free for its own memory.
    home.file.".gemini/AGENTS.md".text = osConfig.my.agents.rules;

    # A MERGE and never a generated file: `agy` rewrites these paths itself, so Nix owns the keys it
    # declares and leaves the rest alone (rule 14). Idempotent, so every rebuild reasserts them.
    home.activation = {
      antigravityTheme = merge settingsFile (builtins.toJSON { inherit colorScheme; });
      antigravityMcp = lib.mkIf (servers != { }) (
        merge mcpFile (builtins.toJSON { mcpServers = servers; })
      );
    };
  };
}
