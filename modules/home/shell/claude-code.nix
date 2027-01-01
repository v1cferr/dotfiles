# CLAUDE CODE (CLI): the package plus the two accounts (claude-fai, claude-cesar).
# Why ~/.claude is the shared archive and not a config dir: docs/notes/apps/claude-code.md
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
    azure-mcp
    coreutils
    fzf
    pkg-config
    unstable # the CHANNEL and not a package, so `unstable.x` stays greppable at each use site
    uv
    writeShellApplication
    writeText
    zstd
    ;

  claude = unstable.claude-code;

  # my.theme as a custom theme, picked in the settings as `custom:my-theme`: the slug never changes.
  theme = writeText "claude-theme.json" (
    builtins.toJSON (
      import ./claude/theme.nix {
        inherit lib;
        inherit (config.my) theme;
      }
    )
  );

  # Unstable's 20.0.47 links zstd-sys against the system libzstd but declares neither it nor
  # pkg-config, so it fails to build (13/11/2026). Drop the override once unstable's own builds.
  ccusage = unstable.ccusage.overrideAttrs (old: {
    nativeBuildInputs = old.nativeBuildInputs or [ ] ++ [ pkg-config ];
    buildInputs = old.buildInputs or [ ] ++ [ zstd ];
  });

  # The CLONED repo, from its SSOT programs.nh.flake (rule 11): the flake itself is in the store.
  repo = "${osConfig.programs.nh.flake}/modules/home/shell/claude";

  # A set of MCP servers and the `--mcp-config` file made from it, so the MCP page reads the set.
  mcpConfig = name: servers: {
    inherit servers;
    file = writeText "mcp-${name}.json" (builtins.toJSON { mcpServers = servers; });
  };

  # The Azure MCP. `--mode namespace` gives one tool per service (68); auth is azmcp's own
  # device code in the keyring, never here (rule 12).
  azureMcp = mcpConfig "azure" {
    azure = {
      type = "stdio";
      command = lib.getExe azure-mcp;
      args = [
        "server"
        "start"
        "--mode"
        "namespace"
      ];
      # Microsoft telemetry off: it is a personal machine, and the server runs locally.
      env.AZURE_MCP_COLLECT_TELEMETRY = "false";
    };
  };

  # The Stitch MCP (Google's UI generator). The key is sops and the launcher puts it in the
  # environment; what lands in the store is the REFERENCE, never the credential (rule 12).
  stitchMcp = mcpConfig "stitch" {
    stitch = {
      type = "http";
      url = "https://stitch.googleapis.com/mcp";
      headers."X-Goog-Api-Key" = "\${STITCH_API_KEY}";
    };
  };

  # The Vercel MCP, the official endpoint and the only supported one. Nothing to deliver here:
  # the OAuth runs inside the session, per account, and the token is app state (rule 6).
  vercelMcp = mcpConfig "vercel" {
    vercel = {
      type = "http";
      url = "https://mcp.vercel.com";
    };
  };

  # The GitLab MCP, the official endpoint. Same shape as Vercel's, HTTP with OAuth, with one
  # difference that matters: the client REGISTERS ITSELF on first connect (OAuth dynamic client
  # registration), so there is no application to pre-create and still no credential here (rule 12).
  gitlabMcp = mcpConfig "gitlab" {
    gitlab = {
      type = "http";
      url = "https://gitlab.com/api/v4/mcp";
    };
  };

  # The OpenRouter MCP, the official endpoint. It offers OAuth, but that key dies in 7 days; the
  # sops key as a Bearer is accepted too (measured 26/10/2026), so the Stitch pattern (rule 12).
  openrouterMcp = mcpConfig "openrouter" {
    openrouter = {
      type = "http";
      url = "https://mcp.openrouter.ai/mcp";
      headers.Authorization = "Bearer \${OPENROUTER_API_KEY}";
    };
  };

  # The GitGuardian MCP in its documented "PAT env" stdio mode: the launcher reads the sops PAT
  # itself, so the token reaches only this process, never the store or the claude wrapper's env.
  gitguardianLauncher = writeShellApplication {
    name = "gitguardian-mcp";
    runtimeInputs = [ coreutils ];
    text = ''
      secret=/run/secrets/gitguardian_pat
      if [ ! -r "$secret" ]; then
        echo "gitguardian-mcp: $secret is missing; see docs/notes/apps/claude-code.md" >&2
        exit 1
      fi
      GITGUARDIAN_PERSONAL_ACCESS_TOKEN="$(cat "$secret")"
      export GITGUARDIAN_PERSONAL_ACCESS_TOKEN
      export ENABLE_LOCAL_OAUTH=false GITGUARDIAN_URL=https://dashboard.gitguardian.com
      exec ${lib.getExe' uv "uvx"} --from git+https://github.com/GitGuardian/ggmcp.git@v0.6.1 gg-mcp-server
    '';
  };
  gitguardianMcp = mcpConfig "gitguardian" {
    gitguardian = {
      type = "stdio";
      command = lib.getExe gitguardianLauncher;
    };
  };

  # The two Cloudflare MCPs (DNS of v1cferr.dev and the docs), OAuth per account like Vercel's.
  # User scope, not a repo's .mcp.json: they serve whichever project touches the domain.
  cloudflareMcp = mcpConfig "cloudflare" {
    cloudflare-api = {
      type = "http";
      url = "https://mcp.cloudflare.com/mcp";
    };
    cloudflare-docs = {
      type = "http";
      url = "https://docs.mcp.cloudflare.com/mcp";
    };
  };

  # The FAI memory server (modules/home/services/basic-memory.nix). Keyed `basic-memory` so the permission
  # rules in settings-fai.json still match; it follows the service toggle, so no dead endpoint.
  faiMemory = lib.optional osConfig.my.services.basic-memory (
    mcpConfig "basic-memory-fai" {
      basic-memory = {
        type = "http";
        url = osConfig.my.memory.servers.fai.url;
      };
    }
  );

  # What BOTH accounts carry, so a server that serves the two is declared ONCE (rule 11).
  shared = [
    stitchMcp # both since 16/12/2026: Orca workers run as cesar and design with it
    vercelMcp
    gitlabMcp
    openrouterMcp
    gitguardianMcp
    cloudflareMcp
  ];

  # The accounts' SSOT (rule 11): wrappers, menu, symlinks and MCP all come from here.
  # A new account = one entry plus its settings-<name>.json.
  profiles = {
    fai = {
      dir = ".claude-fai";
      label = "FAI      (victor.ferreira@fai.ufscar.br)";
      mcp = [ azureMcp ] ++ shared ++ faiMemory; # the work cloud and the FAI memory are this account's only
    };
    cesar = {
      dir = ".claude-cesar";
      orcaAccount = "7eaa71f7-3e78-416f-8b82-c6d424bc2239"; # Orca's switcher entry (orca account list)
      label = "Cesar    (dragons10021@outlook.com)";
      mcp = shared; # no memory server on purpose: see docs/notes/apps/basic-memory.md
    };
  };

  # Which account plain `claude` is; both the env var and the wrapper read it from here.
  defaultProfile = "fai";
  defaultDir = "${config.home.homeDirectory}/${profiles.${defaultProfile}.dir}";

  # The same binary with CLAUDE_CONFIG_DIR swapped. The `case` around `--` is measured: without
  # it `mcp list` breaks, with it always `--version` opens a session. See the note.
  mkLauncher =
    binName: p:
    writeShellApplication {
      name = binName;
      runtimeInputs = [ coreutils ]; # `cat`, for the sops read below
      text = ''
        ${
          if p.dir == null then
            "# CLAUDE_CONFIG_DIR stays the folder Orca handed over"
          else
            ''export CLAUDE_CONFIG_DIR="$HOME/${p.dir}"''
        }
        # A stray token in the environment outranks the folder's login, so the account picked
        # here would not be the one that runs (and bills): only the folder's OAuth counts.
        unset ANTHROPIC_API_KEY ANTHROPIC_AUTH_TOKEN CLAUDE_CODE_OAUTH_TOKEN
        # Inside tmux it rounds the theme to 256 colors unless told the terminal does 24-bit.
        export CLAUDE_CODE_TMUX_TRUECOLOR=1

        # The Stitch MCP expands $STITCH_API_KEY when it connects, so the key has to be in
        # THIS process. Read here and not exported from the shell: only claude needs it
        # (the `notify` pattern). Absent, Stitch falls back to OAuth and fails on its own
        # without taking the session down. The assignment is split from the export because
        # `X="$(cmd)"` masks the exit code and shellcheck FAILS the build for it (SC2155).
        secret=/run/secrets/stitch_api_key
        if [ -r "$secret" ]; then
          STITCH_API_KEY="$(cat "$secret")"
          export STITCH_API_KEY
        fi

        # The same for the OpenRouter MCP's Bearer; absent, it answers 401 and only it is gone.
        secret=/run/secrets/openrouter_api_key
        if [ -r "$secret" ]; then
          OPENROUTER_API_KEY="$(cat "$secret")"
          export OPENROUTER_API_KEY
        fi
      ''
      + (
        if p.mcp == [ ] then
          ''
            exec ${lib.getExe claude} "$@"
          ''
        else
          let
            flags = lib.concatMapStringsSep " " (f: "--mcp-config ${f.file}") p.mcp;
          in
          ''
            case "''${1-}" in
              -* | "") exec ${lib.getExe claude} ${flags} "$@" ;;
              *)       exec ${lib.getExe claude} ${flags} -- "$@" ;;
            esac
          ''
      );
    };

  # `claude-fai` / `claude-cesar`, plus plain `claude` pointing at the default account.
  launchers = lib.mapAttrs (name: mkLauncher "claude-${name}") profiles;

  # Orca's account switcher (docs/notes/apps/orca.md): its `claude` shell function exports the
  # picked account's folder as both variables tested below. An account declared with its Orca id
  # runs its own wrapper, which Orca never hooked, so it gets Orca's status hooks as the plugin Orca
  # uses for such folders; any other Orca account keeps Orca's folder and the shared MCP set.
  orcaManaged = mkLauncher "claude-orca-managed" {
    dir = null;
    mcp = shared;
  };
  orcaRoutes = lib.concatStrings (
    lib.mapAttrsToList (
      name: p:
      lib.optionalString (p ? orcaAccount) ''
        */claude-profiles/${p.orcaAccount}/home)
          plugin="''${ORCA_CLAUDE_HOOK_PLUGIN_DIR-}"
          [ -z "$plugin" ] || export CLAUDE_CODE_PLUGIN_DIRS="''${CLAUDE_CODE_PLUGIN_DIRS:+$CLAUDE_CODE_PLUGIN_DIRS:}$plugin"
          exec ${lib.getExe launchers.${name}} "$@" ;;
      ''
    ) profiles
  );
  claudeDefault = writeShellApplication {
    name = "claude";
    text = ''
      orca_dir="''${CLAUDE_CONFIG_DIR-}"
      case "$orca_dir" in
        */claude-profiles/*/home) ;;
        *) exec ${lib.getExe launchers.${defaultProfile}} "$@" ;;
      esac
      # Orca's own calls on its folder (`orca account add` runs `claude login` there) carry no
      # launch mark: they get the bare binary in that folder, or the login lands in another account.
      if [ "''${ORCA_CLAUDE_INJECTED_CONFIG_DIR-}" != "$orca_dir" ]; then
        exec ${lib.getExe claude} "$@"
      fi
      case "$orca_dir" in
        ${orcaRoutes}
        *) exec ${lib.getExe orcaManaged} "$@" ;;
      esac
    '';
  };

  # "<wrapper>\tlabel" for fzf: it filters on everything and shows only the label.
  # Carrying the WRAPPER is what makes the pick inherit the account for free.
  menu = lib.concatMapStringsSep "\n" (
    name: "${lib.getExe launchers.${name}}\t${profiles.${name}.label}"
  ) (lib.attrNames profiles);

  # An interactive selector: pick the account on the spot. `claude-pick [args…]`.
  pick = writeShellApplication {
    name = "claude-pick";
    runtimeInputs = [
      fzf
      coreutils
    ];
    text = ''
      # `|| exit 0`: Esc or Ctrl-C in fzf exits with 130 and `set -e` would kill the script with
      # an error, but cancelling the menu is normal use, not a failure.
      sel=$(printf '%s\n' ${lib.escapeShellArg menu} \
        | fzf --prompt='Claude account > ' --height=25% --reverse \
              --delimiter='\t' --with-nth=2..) || exit 0
      # The assignment is separate from the exec: `X="$(cmd)"` on the same line masks the exit
      # code (SC2155), and the writeShellApplication shellcheck FAILS the build for it.
      bin=$(printf '%s' "$sel" | cut -f1)
      exec "$bin" "$@"
    '';
  };
in
{
  # Each account's CLAUDE_CONFIG_DIR, for whoever needs its files (glance-feed's /usage source).
  options.my.claude.configDirs = lib.mkOption {
    type = lib.types.attrsOf lib.types.str;
    readOnly = true;
    default = lib.mapAttrs (_: p: "${config.home.homeDirectory}/${p.dir}") profiles;
    description = "Absolute CLAUDE_CONFIG_DIR per Claude account, keyed by profile name.";
  };

  # What each account is given, for the MCP page (docs/notes/network/mcp-page.md).
  options.my.claude.mcpServers = lib.mkOption {
    type = lib.types.attrsOf (lib.types.attrsOf lib.types.anything);
    readOnly = true;
    default = lib.mapAttrs (_: p: lib.mergeAttrsList (map (c: c.servers) p.mcp)) profiles;
    description = "The MCP servers per Claude account, keyed by profile name.";
  };

  config.home.packages = [
    # The package lives here because the app owns its config. Wrapped, never raw: two
    # bin/claude would collide at activation.
    claudeDefault
    # ccusage reads the SHARED archive, so the report is per machine, not per subscription.
    ccusage
    pick
    # Also a command, because the device-code login has to happen OUTSIDE a session.
    # Closure cost zero: the MCP config already references this store path.
    azure-mcp
  ]
  ++ lib.attrValues launchers;

  # Per account: settings.json into the repo (config), projects/ into the shared archive
  # (state). Nix owns the links, the app owns what is inside them (rule 14).
  config.home.file = lib.mkMerge (
    lib.mapAttrsToList (name: p: {
      "${p.dir}/settings.json".source =
        config.lib.file.mkOutOfStoreSymlink "${repo}/settings-${name}.json";
      "${p.dir}/projects".source =
        config.lib.file.mkOutOfStoreSymlink "${config.home.homeDirectory}/.claude/projects";
      "${p.dir}/themes/my-theme.json".source = theme;
    }) profiles
  );

  # Plain `claude` becomes FAI. It only takes effect after a RELOGIN, never in a new terminal:
  # hm-session-vars.sh guards itself with an EXPORTED mark. Until then, the wrapper delivers.
  config.home.sessionVariables.CLAUDE_CONFIG_DIR = defaultDir;

  config.programs.zsh.shellAliases = {
    # A live monitor of the current block (tokens and cost), refreshing once a second.
    claude-usage = "watch -n 1 -c ccusage blocks --active --color";
    # A per-session table: how much each conversation consumed.
    claude-usage-sessions = "ccusage session --color";
  };
}
