# ORCA: the agentic development environment (parallel agents in git worktrees), from llm-agents.nix.
# Every setting below is held against the UI (scripts/settings.py): docs/notes/apps/orca.md
{
  config,
  inputs,
  lib,
  osConfig,
  pkgs,
  ...
}:

let
  # Rule 19: everything this module reaches for, named once.
  inherit (pkgs)
    coreutils
    git
    jq
    libnotify
    openssh
    makeWrapper
    orca-skills
    symlinkJoin
    writers
    writeShellApplication
    ;
  inherit (pkgs.unstable.llm-agents) orca;

  tokyoNight = id: "plugin:stablyai.orca-tokyo-night-theme/${id}";

  # Created by name when missing (disabled first), then held on or off by `enabled`.
  automations = [
    {
      enabled = true; # turned on 06/12/2026, by request
      # Weekly, and the agent starts ONLY when the gate is red on main (the precheck must exit 0
      # to run), so a healthy week costs no quota. It fixes in a new worktree and never pushes.
      name = "dotfiles health";
      args = [
        "--trigger"
        "weekly"
        "--day"
        "1"
        "--time"
        "09:00"
        "--timezone"
        "America/Sao_Paulo"
        "--provider"
        "claude" # plain `claude`, the FAI wrapper
        "--extra-agent-args=--model sonnet"
        "--repo"
        "path:${config.home.homeDirectory}/Projects/GitHub/v1cferr/dotfiles"
        "--setup"
        "run" # orca.yaml: direnv and the hooks before the agent
        "--fresh-session"
        # The CI already runs the gate on every commit of main: its last finished run (a
        # superseded one is `cancelled`) says it in a second. A local `nix flake check` takes
        # minutes, past the 600 s Orca allows a precheck.
        "--precheck"
        "gh run list -R v1cferr/dotfiles --workflow nix.yml --branch main --status completed --limit 20 --json conclusion --jq 'map(select(.conclusion == \"success\" or .conclusion == \"failure\"))[0].conclusion' | grep -qx failure"
        "--precheck-timeout"
        "60"
        "--prompt"
        "The Nix gate (workflow nix.yml) is failing on main. Read the last failed run (gh run view --log-failed), find the cause and fix it in this worktree, following AGENTS.md. Commit, do NOT push, and leave a checkpoint with --workspace-status in-review."
      ];
    }
  ];

  declared = {
    # Content-only plugins from the official catalog: they install without an approval prompt, and
    # one that asks for code or access FAILS instead of being approved by a script.
    plugins = [
      "stablyai.orca-tokyo-night-theme"
      "stablyai.orca-nix" # Nix highlighting in the editor and diffs
      "stablyai.orca-systemd" # the units, timers and Quadlet files the modules generate
      "stablyai.orca-qml" # the quickshell bar and lock
      "stablyai.orca-http" # .http and .rest request files
      "stablyai.orca-material-icons" # file-type icons in the tree (picked below, pluginIconTheme)
      {
        # A read-only editor for .db/.sqlite in a sandboxed frame, no capabilities. Approved
        # 06/12/2026; the fingerprint is the one Orca printed for its 2.0.1 release.
        id = "stablyai.orca-sqlite-browser";
        approve = "ap1-a88ce74d91023e5b32d8382cd004d4ec";
      }
      # The editors below are sandboxed frames with no capabilities either (an editor reads only the
      # file it opens). Approved 10/12/2026 with the fingerprints Orca printed for these releases.
      {
        id = "stablyai.orca-excalidraw"; # 2.6.0, 23/12/2026: .excalidraw diagrams an agent writes, drawn
        approve = "ap1-cb5bd689c235f5b91588aea46983c555";
      }
      {
        id = "stablyai.orca-image-markup"; # 2.0.1: mark up and redact a screenshot for an agent
        approve = "ap1-8a5d7afd0a49754c80bc78f603096186";
      }
      {
        id = "stablyai.orca-docx"; # 2.0.1, 23/12/2026: read a .docx an agent produced, without leaving Orca
        approve = "ap1-d3fd2a675e6e4ff712792d4571f0204e";
      }
      {
        id = "stablyai.orca-spreadsheet"; # 2.0.2, 23/12/2026: .xlsx/.ods, edited in place with formatting kept
        approve = "ap1-f5f8112ad27ec1292f0d980c3a0fc382";
      }
    ];

    # The repo's own plugins, installed from the store with the approval Orca printed for exactly
    # this code and access (`orca plugin install <dir>` without --approve shows it).
    localPlugins = [
      {
        # The VS Code status bar sync: branch, commits to pull and to push, uncommitted files.
        # My own repo, v1cferr/orca-git-sync, pinned by the lock to its v1.0.0 tag (flake.nix).
        key = "local.git-sync";
        path = "${inputs.orca-git-sync}";
        approve = "ap1-4fcb6769618312aeeda4834dec73dc41";
      }
      {
        # What OpenCode spends on OpenRouter: today's spend and what is left, with the sops key.
        key = "local.openrouter-credits";
        path = "${./plugins/openrouter-credits}";
        approve = "ap1-c96b3ac4078f3cfccaddec285b204a81";
      }
      # Community plugins: trusted workers (a Node process with my user's access), so each is the
      # exact commit of Stably's mirror that was AUDITED on 10/12/2026 (flake.nix pins it, the
      # verdicts are in docs/notes/apps/orca.md). Approved with the fingerprint for these files.
      {
        # 0.3.0: live context, cost, subagents and tool calls per agent. Reads transcripts only.
        key = "local.pitwall";
        path = "${inputs.orca-pitwall}";
        approve = "ap1-f8c8a25b2863af9edd0c9940e17a89cb";
      }
      {
        # 0.2.1: where a Superpowers plan stands (its ledger and plan files), read-only.
        key = "local.agent-progress-sp";
        path = "${inputs.orca-agent-progress}";
        approve = "ap1-c053057918c53f9b2bfb3fe628de8f66";
      }
      {
        # 0.7.0: what weighs on each agent's context; toggles only a project's .claude/settings*.
        key = "local.ballast";
        path = "${inputs.orca-ballast}";
        approve = "ap1-620a952074fd9de999aaecabfdceaffc";
      }
      {
        # 0.3.1: commit graph and interactive rebase; it can rewrite history and push.
        key = "local.git-log";
        path = "${inputs.orca-git-log}";
        approve = "ap1-6574781f8f3227c123e2331777774b62";
      }
      {
        # 0.4.2: flags stale Claude memories; its Verify button starts a `claude` session.
        key = "local.claude-memory";
        path = "${inputs.orca-claude-memory}";
        approve = "ap1-974f573f9e225dd9dd7d1c6ff21167d0";
      }
    ];

    # Only the host that owns them creates and runs them; any other host switches off the ones it
    # still has, so nothing runs twice.
    automations = lib.optionals osConfig.my.orca.runsAutomations automations;
    automationsOff = lib.optionals (!osConfig.my.orca.runsAutomations) (map (a: a.name) automations);

    # My Jira, connected through Orca's own jira.connect once `sync-secrets` holds the token
    # (Bitwarden item "Jira (Orca)": e-mail in username, API token in password). Only the PATHS
    # reach the store; the script reads them at runtime (rule 12).
    jira = lib.optionalAttrs (osConfig.sops.secrets ? jira_api_token) {
      siteUrl = "https://v1cferr.atlassian.net";
      emailFile = osConfig.sops.secrets.jira_email.path;
      tokenFile = osConfig.sops.secrets.jira_api_token.path;
    };

    # Through the runtime's own settings calls, so Orca validates each one.
    runtime = {
      # Approve for me: each CLI's own auto mode (Claude `--permission-mode auto`, Codex
      # `--approve-for-me`), never its bypass flag.
      permissions = "auto";
      settings = {
        defaultTuiAgent = "claude"; # plain `claude` is the FAI wrapper
        agentDefaultSurface = "terminal"; # each agent's own CLI, not Orca's chat UI
        terminalThemeDark = tokyoNight "tokyo-night"; # Stylix's palette (nixos/desktop/stylix.nix)
        terminalThemeLight = tokyoNight "tokyo-night-light";
        # A new worktree branches from a main fetched just now, not from a stale local one.
        refreshLocalBaseRefOnWorktreeCreate = true;
        defaultTaskSource = "jira"; # where new work comes from: my Jira, used for a long time
      };
      # One click from any terminal (and the phone app). Ids `nix-*` are Nix's: one dropped here
      # is deleted there, and a command added in the UI keeps its own id and stays.
      quickCommands = [
        {
          id = "nix-rebuild";
          label = "rebuild";
          command = "rebuild";
        }
        {
          id = "nix-update";
          label = "update";
          command = "update";
        }
        {
          id = "nix-flake-check";
          label = "flake check";
          command = "nix flake check --option abort-on-warn true";
        }
        {
          id = "nix-orca-check";
          label = "orca drift";
          command = "orca-settings check";
        }
      ];
    };

    # The Electron app's own settings, out of the runtime's reach: written before it starts.
    app = {
      # Under the persisted ~/Projects (backed up: a worktree holds unpushed agent work), not the
      # ~/orca it picks by default. Only NEW worktrees land here; existing ones stay where they are.
      workspaceDir = "${config.home.homeDirectory}/Projects/.worktrees";
      # Ahead/behind against origin, as Git Sync shows (read by the runtime, written by the app).
      sourceControlCompareAgainstUpstream = true;
      # Orca Mobile dials the host's own address, one that works at home and away (over the VPN).
      # Pairing itself is by hand (QR).
      mobilePairingConnectionMode = "local-only"; # never through Orca's cloud relay
      mobilePairingCustomAddress = osConfig.my.orca.mobileAddress;
      pluginAppThemeDark = tokyoNight "tokyo-night";
      pluginAppThemeLight = tokyoNight "tokyo-night-light";
      pluginIconTheme = "plugin:stablyai.orca-material-icons/material"; # one for both appearances
      # A glyph the UI font lacks (nom's ⏸ ⏵ ✔) falls back to monochrome symbols, as in kitty,
      # not to Chromium's color emoji. Orca splits the list on commas and quotes each family.
      terminalFontFamily = "${osConfig.my.fonts.ui}, Noto Sans Symbols 2";
      # Agent sleep (experimental): a finished background agent idle 30 min (Orca's own default)
      # has its terminal stopped and resumes on open. A running or focused agent never sleeps.
      experimentalAgentHibernation = true;
      agentHibernationIdleMs = 30 * 60 * 1000;
      openInApplications = [
        {
          id = "zed"; # Orca recognizes `zeditor` as Zed, for remote checkouts too
          label = "Zed";
          command = "zeditor";
        }
      ];
    }
    # "New projects open on" (Settings > Remote hosts), on the host that is a window to another.
    // lib.optionalAttrs (osConfig.my.orca.newProjectsOn != null) {
      activeRuntimeEnvironmentId = osConfig.my.orca.newProjectsOn;
    };

    # Chromium's spellcheck languages (its Preferences file; Orca has no setting for them). The
    # dictionaries download on first use; the UI stays en-US.
    spellcheck = [
      "en-US"
      "pt-BR"
    ];
  };
  declaredJson = pkgs.writeText "orca-settings.json" (builtins.toJSON declared);

  settingsPy = writers.writePython3Bin "orca-settings-py" {
    flakeIgnore = [ "E501" ]; # the repo's line length is 100, not flake8's 79
  } (builtins.readFile ./scripts/settings.py);

  # `orca-settings [apply|check|prelaunch]`, with the declared set and the CLI baked in.
  sync = writeShellApplication {
    name = "orca-settings";
    text = ''
      exec ${lib.getExe settingsPy} ${declaredJson} ${lib.getExe' orca "orca"} "''${@:-check}"
    '';
  };

  # The desktop entry's `Exec=orca-ide` is PATH-relative, so wrapping the binary covers every way
  # in. The app settings land here, before the window exists; a failure warns, never blocks.
  orcaSynced = symlinkJoin {
    name = "orca-synced";
    paths = [ orca ];
    nativeBuildInputs = [ makeWrapper ];
    postBuild = ''
      wrapProgram $out/bin/orca-ide \
        --run '${lib.getExe sync} prelaunch ||
        ${libnotify}/bin/notify-send -a Orca Orca "Settings not synced: run orca-settings check"'
    '';
  };

  apply = "${lib.getExe sync} apply";

  # `orca-prune [--dry-run]`: a finished task's worktree and branch go, without a click. No errexit:
  # one repo that fails to answer must not stop the others from being cleaned.
  prune = writeShellApplication {
    name = "orca-prune";
    bashOptions = [
      "nounset"
      "pipefail"
    ];
    runtimeInputs = [
      coreutils
      git
      jq
      openssh # the fetch, over the repos' ssh remotes
      orca
    ];
    text = builtins.readFile ./scripts/prune.sh;
  };
in
{
  # `orca-ide` is the desktop app, `orca` its CLI. Login opens it through my.autostart.orca.
  home.packages = [
    orcaSynced
    sync
    prune
  ];

  # The Orca skills for Codex, OpenCode and agy, which read ~/.agents/skills; Claude reads the
  # same package from /etc/claude-code. Read-only links: the app's "Update skills" skips them.
  home.file = lib.genAttrs' orca-skills.names (
    name: lib.nameValuePair ".agents/skills/${name}" { source = "${orca-skills}/${name}"; }
  );

  # Every Orca start rewrites its runtime metadata: the runtime settings and plugins land then.
  systemd.user.paths.orca-settings = {
    Unit.Description = "Watches for an Orca start";
    Path.PathChanged = "%h/.config/orca/orca-runtime.json";
    Install.WantedBy = [ "default.target" ];
  };
  systemd.user.services.orca-settings = {
    Unit.Description = "Holds Orca's settings to what Nix declares";
    Service = {
      Type = "oneshot";
      ExecStart = "${apply} --wait";
      # The timer fires every 30 s: keep the manager's Starting/Finished lines out of the journal,
      # and the script's own lines (a restore, an error) in it.
      SyslogLevel = "notice";
      LogLevelMax = "notice";
    };
  };

  # And a UI change to a runtime setting is undone within 30 s. The check is two local socket
  # reads and writes nothing when there is no drift; with Orca closed it returns at once.
  systemd.user.timers.orca-settings = {
    Unit.Description = "Holds Orca's settings to what Nix declares";
    Timer = {
      OnActiveSec = "30s";
      OnUnitActiveSec = "30s";
      AccuracySec = "5s";
    };
    Install.WantedBy = [ "timers.target" ];
  };

  # And on a rebuild, for an Orca already open; a refusal warns but never fails the switch.
  home.activation.orcaSettings = lib.hm.dag.entryAfter [ "writeBoundary" ] ''
    run ${apply} || warnEcho "orca-settings: Orca refused a declared setting (orca-settings check)"
  '';

  # Every 10 minutes, so a task merged and left idle for 30 is gone within the next tick.
  systemd.user.services.orca-prune = {
    Unit.Description = "Removes the Orca worktrees and branches of finished tasks";
    Service = {
      Type = "oneshot";
      ExecStart = lib.getExe prune;
    };
  };
  systemd.user.timers.orca-prune = {
    Unit.Description = "Removes the Orca worktrees and branches of finished tasks";
    Timer = {
      OnActiveSec = "2min";
      OnUnitActiveSec = "10min";
    };
    Install.WantedBy = [ "timers.target" ];
  };
}
