# BASIC MEMORY: two MCP servers over the context repo, split at the FAI boundary.
# Why two, why HTTP and who owns the settings: docs/notes/apps/basic-memory.md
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
    basic-memory
    coreutils
    python314
    uv
    writeShellApplication
    ;

  cfg = config.my.memory;
  knowledge = "${cfg.dir}/knowledge";

  mkServer = name: server: {
    name = "basic-memory-${name}";
    value = {
      Unit = {
        Description = "Basic Memory (${name}): MCP server over ${lib.concatStringsSep ", " server.projects}";
        # No graphical session: an agent over SSH needs this as much as one in the terminal here.
        After = [ "default.target" ];
      };

      Service = {
        ExecStartPre = "${coreutils}/bin/mkdir -p ${
          lib.concatMapStringsSep " " (p: "${knowledge}/${p}") server.projects
        }";
        ExecStart = "${lib.getExe basic-memory} mcp --transport streamable-http --host 127.0.0.1 --port ${toString server.port}";

        # THE ENVIRONMENT IS THE CONFIG (rule 14), and each server's CONFIG_DIR is its own SQLite.
        # The JSON is single-quoted: unquoted, systemd strips its double quotes (measured).
        Environment = [
          "BASIC_MEMORY_CONFIG_DIR=${config.home.homeDirectory}/.basic-memory/${name}"
          "'BASIC_MEMORY_PROJECTS=${
            builtins.toJSON (
              lib.genAttrs server.projects (p: {
                path = "${knowledge}/${p}";
              })
            )
          }'"
          "BASIC_MEMORY_DEFAULT_PROJECT=${builtins.head server.projects}"
          # Projects stay under knowledge/, so an agent cannot index some other corner of my home.
          "BASIC_MEMORY_PROJECT_ROOT=${knowledge}"
          # The store is read-only, so its updater can only nag. `update` is what bumps this.
          "BASIC_MEMORY_AUTO_UPDATE=false"
          # Pinned: it is what makes an edit in Obsidian reach the index, and a default can move.
          "BASIC_MEMORY_INDEX_CHANGES=true"
        ];

        Restart = "on-failure";
        RestartSec = 5;
      };

      Install.WantedBy = [ "default.target" ];
    };
  };

  # The context repo's own MCP server, beside Basic Memory: ids instead of paths, `restricted`
  # facts hidden, and writes only as proposals I apply with `just inbox review` (its ADR 0012).
  # Stdio from the working tree, so the repo never reaches the store. The clients are cloud models,
  # hence `--locality remote`; each passes `--agent <name>`, recorded in its proposals.
  contextMcp = writeShellApplication {
    name = "context-mcp";
    runtimeInputs = [
      python314
      uv
    ];
    text = ''
      # 3.14 and not a store path: the repo's dev shell made .venv, and a different interpreter
      # path would make uv rebuild it on every switch between the two.
      export UV_PYTHON=3.14 UV_PYTHON_DOWNLOADS=never
      exec uv --directory ${cfg.dir} run --frozen --quiet --extra mcp \
        context mcp --root ${cfg.dir} --locality remote "$@"
    '';
  };
in
{
  # The path's SSOT (rule 11); the ports and projects are the system's: modules/nixos/services/basic-memory.nix
  options.my.memory = {
    dir = lib.mkOption {
      type = lib.types.str;
      default = "${config.home.homeDirectory}/Projects/GitHub/v1cferr/context";
      description = "The context repository. Its Markdown is the source of truth; every index is derived.";
    };
  };

  config = lib.mkIf osConfig.my.services.basic-memory {
    # The CLI travels with the servers: `bm status`, `bm reindex` and `bm doctor` are the human side.
    home.packages = [
      basic-memory
      contextMcp
    ];

    systemd.user.services =
      lib.mapAttrs' mkServer osConfig.my.memory.servers
      # The same server over HTTP for Hermes, who runs as another user and cannot spawn it. Inert
      # until `sync-secrets` has put the token in the vault.
      // lib.optionalAttrs (osConfig.sops.secrets ? context_mcp_token) {
        context-mcp-http = {
          Unit = {
            Description = "context MCP over HTTP for Hermes (remote locality, bearer token)";
            After = [ "default.target" ];
          };
          Service = {
            ExecStart = lib.concatStringsSep " " [
              (lib.getExe contextMcp)
              "--agent hermes"
              "--http 127.0.0.1:${toString osConfig.my.memory.contextHttp.port}"
              "--token-file ${osConfig.sops.secrets.context_mcp_token.path}"
            ];
            Restart = "on-failure";
            RestartSec = 5;
          };
          Install.WantedBy = [ "default.target" ];
        };
      };
  };
}
