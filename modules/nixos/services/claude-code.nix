# CLAUDE CODE (system): the 3 things that have to be IMPOSED, the lifecycle HOOKS, the managed
# CLAUDE.md and the shared SKILLS. Why /etc and not the user's dir: docs/notes/apps/claude-code.md
{
  config,
  inputs,
  lib,
  pkgs,
  ...
}:

let
  # Rule 19: everything this module reaches for, named once. deadnix fails the build on an
  # entry that stops being used, so the list cannot rot into a lie (rule 16).
  inherit (pkgs)
    bash
    claude-code-discord-status
    coreutils
    curl
    gitMinimal
    jq
    nodejs
    orca-skills
    writeShellApplication
    ;

  ccds = claude-code-discord-status;
  hookScript = "${ccds}/lib/node_modules/claude-code-discord-status/src/hooks/claude-hook.sh";

  # CC runs the hook with the USER's PATH (which may not have jq), so it is wrapped with the tools
  # guaranteed on the PATH. `exec` makes the wrapper disappear and leaves the real script.
  hook = writeShellApplication {
    name = "claude-presence-hook";
    runtimeInputs = [
      bash
      coreutils
      curl
      jq
      nodejs
    ];
    text = ''exec ${hookScript} "$@"'';
  };
  cmd = lib.getExe hook;

  # The line under the prompt: model and effort, context used (yellow at 60%, red at 80%), git branch.
  # Only the terminal's ANSI colors, so it follows my.theme, as the TUI's own theme does (rule 11).
  statusLine = writeShellApplication {
    name = "claude-statusline";
    runtimeInputs = [
      gitMinimal
      jq
    ];
    text = ''
      mapfile -t f < <(jq -r '.model.display_name // "?", .effort.level // "",
        (.context_window.used_percentage // 0 | floor), .workspace.current_dir // "."')
      used="''${f[2]-0}" dir="''${f[3]-.}"
      color=2
      if [ "$used" -ge 80 ]; then color=31; elif [ "$used" -ge 60 ]; then color=33; fi
      # A detached HEAD shows its short hash; outside a repo the segment is left out.
      branch="$(git -C "$dir" symbolic-ref --short -q HEAD 2>/dev/null \
        || git -C "$dir" rev-parse --short HEAD 2>/dev/null || true)"
      printf '\033[36m%s\033[0m\033[2m%s · \033[0m\033[%sm%s%% context\033[0m' \
        "''${f[0]-?}" "''${f[1]:+ ''${f[1]}}" "$color" "$used"
      [ -z "$branch" ] || printf '\033[2m · \033[0m\033[35m%s\033[0m' "$branch"
      echo
    '';
  };

  # Upstream's shape: sync on SessionStart, async on the rest so they do not block CC.
  syncHook = {
    matcher = "";
    hooks = [
      {
        type = "command";
        command = cmd;
        timeout = 5;
      }
    ];
  };
  asyncHook =
    matcher:
    (lib.optionalAttrs (matcher != null) { inherit matcher; })
    // {
      hooks = [
        {
          type = "command";
          command = cmd;
          timeout = 5;
          async = true;
        }
      ];
    };

  # The skills come from the PINNED input (rule 13), never from a marketplace fetched at runtime.
  # Which ones, and the 3 delivery paths that were rejected: docs/notes/apps/claude-code.md
  skills = "${inputs.mattpocock-skills}/skills/productivity";

  # MANAGED skills, the one layer that reaches BOTH accounts and every repo at once. CC follows a
  # symlink here, so an entry is the store path itself. STATELESS ones only: see the note.
  # The Orca ones come from the installed Orca (pkgs/orca-skills): docs/notes/apps/orca.md
  managedSkills =
    lib.mapAttrs'
      (name: source: lib.nameValuePair "claude-code/.claude/skills/${name}" { inherit source; })
      (
        {
          grill-me = "${skills}/grill-me";
          grilling = "${skills}/grilling";
        }
        // lib.genAttrs orca-skills.names (name: "${orca-skills}/${name}")
      );
in
{
  # The managed settings as an OPTION, so a host can add keys without forking
  # the file: attrsOf anything merges recursively, the hooks below stay shared.
  options.my.claude.managedSettings = lib.mkOption {
    type = lib.types.attrsOf lib.types.anything;
    default = { };
    description = "/etc/claude-code/managed-settings.json, merged across modules: every account, every repo.";
  };

  config = {
    my.claude.managedSettings = {
      cleanupPeriodDays = 30; # transcripts older than this are deleted: the default, stated for every host
      attribution = false; # no coauthor trailer, PR line or session link: the global rule, enforced
      showThinkingSummaries = true; # Ctrl+O shows the reasoning's summary instead of a stub
      statusLine = {
        type = "command";
        command = lib.getExe statusLine;
      };
      hooks = {
        SessionStart = [ syncHook ];
        UserPromptSubmit = [ (asyncHook null) ];
        PreToolUse = [ (asyncHook "Write|Edit|Bash|Read|Grep|Glob|WebSearch|WebFetch|Task") ];
        Stop = [ (asyncHook null) ];
        Notification = [ (asyncHook null) ];
        SessionEnd = [ (asyncHook null) ];
      };
    };

    environment.etc = {
      # The MANAGED memory, read unconditionally by CC and never written to. KEEP IT SHORT: this
      # text enters EVERY conversation on this machine. One source for every agent: agent-rules.nix.
      "claude-code/CLAUDE.md".text = config.my.agents.rules;
      "claude-code/managed-settings.json".text = builtins.toJSON config.my.claude.managedSettings;
    }
    // managedSkills;
  };
}
