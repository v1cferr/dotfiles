# ZED: the code editor, from unstable, plus the ACP agents it starts through the repo's own CLIs.
# Settings merged into Zed's mutable file at activation, and why: docs/notes/apps/zed.md
{
  config,
  lib,
  pkgs,
  ...
}:

let
  # Rule 19: everything this module reaches for, named once.
  inherit (pkgs)
    codex
    jq
    unstable # the CHANNEL and not a package, so `unstable.x` stays greppable at each use site
    ;

  # The ACP adapters, each pointed at THIS repo's binary instead of llm-agents' own copy.
  claudeAcp = unstable.llm-agents.claude-agent-acp.override { inherit (unstable) claude-code; };
  codexAcp = unstable.llm-agents.codex-acp.override { inherit codex; };

  # The Claude wrappers by their profile path: CLAUDE_CONFIG_DIR, and with it the account, comes from them.
  claudeAgent = profile: {
    type = "custom";
    command = lib.getExe claudeAcp;
    env.CLAUDE_CODE_EXECUTABLE = "${config.home.profileDirectory}/bin/claude-${profile}";
  };

  # The CLIs the terminal tasks start, and their keys (Hyprland binds no CTRL+ALT).
  agentTasks = [
    {
      label = "Claude Code (FAI)";
      command = "claude-fai";
      key = "ctrl-alt-c";
    }
    {
      label = "Claude Code (Cesar)";
      command = "claude-cesar";
      key = "ctrl-alt-shift-c";
    }
    {
      label = "Codex";
      command = "codex";
      key = "ctrl-alt-x";
    }
    {
      label = "OpenCode";
      command = "opencode";
      key = "ctrl-alt-o";
    }
  ];

  # liquid: Stylix's theme as ONE sheet of glass. Zed paints these surfaces on top of each other and
  # the alphas add up, so only the bottom layer and the two bars outside it carry the editor's alpha;
  # menus and popovers stay opaque, for reading. docs/notes/apps/zed.md
  pal = config.my.theme.palette;
  alphaHex = lib.toLower (
    lib.fixedWidthString 2 "0" (
      lib.toHexString (builtins.floor (config.my.theme.appAlpha.editor * 255 + 0.5))
    )
  );
  glassStyle = {
    "background.appearance" = "transparent";
    "panel.overlay_background" = "#${pal.surface}"; # the tree's sticky folders, over scrolling rows
    "tab.active_background" = "#${pal.track}80"; # a tint: the text alone barely tells it apart
  }
  // lib.genAttrs [
    "background"
    "title_bar.background"
    "title_bar.inactive_background"
    "status_bar.background"
  ] (_: "#${pal.bg}${alphaHex}")
  // lib.genAttrs [
    "editor.background"
    "editor.gutter.background"
    "toolbar.background"
    "terminal.background"
    "panel.background"
    "tab_bar.background"
    "tab.inactive_background"
  ] (_: "#${pal.bg}00");

  # folke's Tokyo Night syntax over base16's, which paints variables and properties red and leaves the
  # operators plain. What is not here (functions, strings, numbers, comments) already matches.
  color = name: { color = "#${pal.${name}}"; };
  syntax = {
    variable = color "text";
    "variable.special" = color "red";
    "variable.parameter" = color "yellow";
    property = color "teal";
    operator = color "sky";
    "punctuation.delimiter" = color "sky";
    "punctuation.special" = color "sky";
    "punctuation.list_marker" = color "sky";
    "punctuation.bracket" = color "subtext";
    keyword = color "purple" // {
      font_style = "italic";
    };
    type = color "cyan"; # folke's blue1 has no palette key
    enum = color "cyan";
    namespace = color "cyan";
    preproc = color "cyan";
    attribute = color "cyan";
    constructor = color "magenta";
    "string.escape" = color "magenta";
    link_text = color "teal";
    link_uri = color "teal";
  };

  # Every declared top-level key, as Nix has it (Stylix's theme and fonts included).
  declared = pkgs.writeText "zed-declared-settings.json" (
    builtins.toJSON config.programs.zed-editor.userSettings
  );
in
{
  programs.zed-editor = {
    enable = true;
    # Layer 2: Zed ships every week or two, and the 26.05 channel would sit months behind.
    package = unstable.zed-editor;

    # Grammars and language servers Zed does not bundle. Zed downloads them on first start (state).
    extensions = [
      "nix"
      "html"
      "toml"
      "sql"
      "dockerfile"
      "haskell"
      "markdownlint" # the global ~/.markdownlint.jsonc applies, a repo's own config still wins
      "vscode-icons" # the icon theme below
    ];

    userSettings = {
      base_keymap = "VSCode";
      # Nix owns the binary; the in-app updater would fight the store.
      auto_update = false;
      telemetry = {
        diagnostics = false;
        metrics = false;
      };
      # Edit predictions send the buffer to a hosted model; FAI code must not leave that way.
      edit_predictions.provider = "none";

      autosave.after_delay.milliseconds = 1000; # a power cut costs a second, not the session
      format_on_save = "on";
      # A project's devShell reaches the language servers, the same toolchain as the terminal's.
      load_direnv = "shell_hook";
      tab_bar.show_pinned_tabs_in_separate_row = true;

      # VS Code's layout and look, as my own settings.json had them. docs/notes/apps/zed.md
      # LEFT: the file tree, open, and the git panel one click away (a dock shows one at a time).
      project_panel = {
        dock = "left";
        starts_open = true;
        default_width = 320; # 240 cuts the file names at this font size
        folder_indicator = "both"; # chevron and folder icon
        entry_spacing = "standard";
        indent_size = 12;
        git_status_indicator = true; # the M beside the name
        diagnostic_badges = true;
      };
      git_panel = {
        dock = "left";
        starts_open = false; # one dock, one panel: open, it would hide the tree
        tree_view = true; # the staged and unstaged files as folders
        show_count_badge = true;
        file_icons = true;
        folder_indicator = "both";
        entry_primary_click_action = "file_diff"; # the clicked file's diff, not every file's
      };
      outline_panel.dock = "left";
      collaboration_panel = {
        dock = "left";
        button = false;
      };
      # RIGHT: Zed's agent panel and its threads list, closed until asked for (CTRL+ALT+J).
      agent = {
        dock = "right";
        threads_sidebar = {
          position = "right";
          auto_open = false;
        };
      };
      # BOTTOM: the shell. The agents' CLIs open as editor tabs instead (the tasks below).
      terminal = {
        dock = "bottom";
        font_size = 13;
      };

      icon_theme = "VSCode Icons for Zed (Dark)";
      buffer_font_size = lib.mkForce 14; # over Stylix's sizes
      ui_font_size = lib.mkForce 18; # the icons scale with it
      "unstable.ui_density" = "comfortable"; # more room around each button
      tabs = {
        file_icons = true;
        git_status = true;
        show_diagnostics = "errors";
      };
      minimap.show = "always";
      sticky_scroll.enabled = true;
      status_bar = {
        line_endings_button = true;
        active_encoding_button = "enabled";
      };
      # No show_menus: it takes a second row, and the button at the left opens the same menus.
      title_bar = {
        show_sign_in = false;
        show_user_picture = false;
        show_onboarding_banner = false;
      };

      file_types."Shell Script" = [
        "zsh"
        "**/.zshrc"
        "**/.zshenv"
        "**/.zprofile"
      ];
      languages = {
        Nix = {
          language_servers = [
            "nixd"
            "!nil"
          ];
          formatter.external.command = "nixfmt";
        };
        # Prettier would rewrite emphasis and lists; markdownlint owns Markdown style here.
        Markdown.format_on_save = "off";
      };

      # Zed forwards its own MCP servers to every agent, which would mix the two accounts' tools.
      context_servers = { };
      theme_overrides."Base16 ${config.lib.stylix.colors.scheme}" = {
        inherit syntax;
      }
      // lib.optionalAttrs (config.my.theme.glass == "liquid") glassStyle;
      agent_servers = {
        "Claude Code (FAI)" = claudeAgent "fai";
        "Claude Code (Cesar)" = claudeAgent "cesar";
        Codex = {
          type = "custom";
          command = lib.getExe codexAcp;
        };
        OpenCode = {
          type = "custom";
          command = lib.getExe config.programs.opencode.package;
          args = [ "acp" ];
        };
      };
    };

    # Each agent's CLI in a terminal TAB of the editor area, in the project root, through the same
    # wrappers as everywhere else: the terminal UI instead of the ACP agent panel.
    userTasks = map (
      { label, command, ... }:
      {
        inherit label command;
        cwd = "$ZED_WORKTREE_ROOT";
        use_new_terminal = true;
        allow_concurrent_runs = true;
        reveal = "always";
        reveal_target = "center";
        hide = "never";
        show_summary = false;
        show_command = false;
      }
    ) agentTasks;

    userKeymaps = [
      {
        context = "Workspace";
        bindings = lib.listToAttrs (
          map (
            t:
            lib.nameValuePair t.key [
              "task::Spawn"
              { task_name = t.label; }
            ]
          ) agentTasks
        );
      }
      {
        # ESC plus CR: a new line inside Claude Code's prompt instead of sending it.
        context = "Terminal";
        bindings."shift-enter" = [
          "terminal::SendText"
          (builtins.fromJSON ''"\u001b\r"'') # Nix strings have no \u escape, JSON does
        ];
      }
    ];
  };

  # home-manager merges DEEP (`$dynamic * $static`), so a key dropped from Nix stays in the file
  # for good: "Claude Code (Pessoal)" outlived its wrapper and broke the agent (06/12/2026). Each
  # declared top-level key now replaces the file's whole; keys Nix does not name stay Zed's.
  home.activation.zedSettingsDeclared = lib.hm.dag.entryAfter [ "zedSettingsActivation" ] ''
    f=${config.xdg.configHome}/zed/settings.json
    if merged=$(${lib.getExe jq} --slurpfile want ${declared} '. + $want[0]' "$f"); then
      run install -m600 /dev/stdin "$f" <<<"$merged"
    else
      warnEcho "zed: $f is not plain JSON, the declared keys were only deep-merged"
    fi
  '';
}
