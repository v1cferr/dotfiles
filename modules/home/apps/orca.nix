# ORCA: the agentic development environment (parallel agents in git worktrees), from llm-agents.nix.
# Its settings are pushed through its own runtime API at every start: docs/notes/apps/orca.md
{
  lib,
  pkgs,
  ...
}:

let
  # Rule 19: everything this module reaches for, named once.
  inherit (pkgs) jq socat writeShellApplication;
  inherit (pkgs.unstable.llm-agents) orca;

  # Content-only plugins from the official catalog: they install without an approval prompt, and
  # one that asks for code or access FAILS here instead of being approved by a script.
  plugins = [ "stablyai.orca-tokyo-night-theme" ];
  tokyoNight = id: "plugin:stablyai.orca-tokyo-night-theme/${id}";

  # The runtime's own settings calls, validated by Orca (an unknown key is refused, not stored).
  requests = [
    {
      method = "settings.update";
      params = {
        defaultTuiAgent = "claude"; # plain `claude` is the FAI wrapper
        agentDefaultSurface = "terminal"; # each agent's own CLI, not Orca's chat UI
        terminalThemeDark = tokyoNight "tokyo-night"; # Stylix's palette (modules/nixos/desktop/stylix.nix)
        terminalThemeLight = tokyoNight "tokyo-night-light";
      };
    }
    {
      # Approve for me: each CLI's own auto mode (Claude `--permission-mode auto`, Codex
      # `--approve-for-me`), never its bypass flag.
      method = "settings.mutateAgentLaunch";
      params = {
        type = "permissions";
        mode = "auto";
      };
    }
  ];
  requestsJson = pkgs.writeText "orca-settings.json" (builtins.toJSON requests);

  # Applies the above to the RUNNING Orca, and is a no-op when it is closed. The token is read
  # from Orca's 0600 metadata file inside jq, so it never reaches argv, the store or a log.
  apply = writeShellApplication {
    name = "orca-settings";
    runtimeInputs = [
      jq
      socat
      orca
    ];
    text = ''
      meta="''${XDG_CONFIG_HOME:-$HOME/.config}/orca/orca-runtime.json"
      ep=""
      # On a start (`--wait`), Orca rewrites the file before its socket listens: give it time.
      tries=1
      if [ "''${1-}" = --wait ]; then tries=15; fi
      for _ in $(seq "$tries"); do
        if [ -r "$meta" ]; then
          ep=$(jq -r '.transports[]? | select(.kind == "unix") | .endpoint' "$meta")
          if [ -S "$ep" ]; then break; fi
        fi
        ep=""
        if [ "$tries" -gt 1 ]; then sleep 1; fi
      done
      if [ -z "$ep" ]; then
        echo "orca-settings: Orca is not running, the next start applies them"
        exit 0
      fi

      plugins=(${lib.escapeShellArgs plugins})
      for id in "''${plugins[@]}"; do
        if ! orca plugin list --json | jq -e --arg id "$id" '.result.plugins | any(.pluginKey == $id)' >/dev/null; then
          orca plugin install "$id"
        fi
      done

      # `shut-none`: a half-close on stdin's EOF makes the runtime drop the calls still running.
      # The runtime keeps the socket open, so socat leaves after its 3 s timeout.
      n=$(jq length ${requestsJson})
      replies=$(
        jq -c --slurpfile reqs ${requestsJson} '
          .authToken as $t
          | $reqs[0] | to_entries[]
          | {id: "nix-\(.key)", authToken: $t, method: .value.method, params: .value.params}
        ' "$meta" | socat -t 3 - UNIX-CONNECT:"$ep",shut-none | head -n "$n"
      )
      if [ "$(jq -s 'map(select(.ok == true)) | length' <<<"$replies" 2>/dev/null)" != "$n" ]; then
        echo "orca-settings: Orca refused a setting, or did not answer:" >&2
        jq -c 'select(.ok != true) | {id, error}' <<<"$replies" >&2 || true
        exit 1
      fi
      echo "orca-settings: $n settings calls applied"
    '';
  };
in
{
  # `orca-ide` is the desktop app, `orca` its CLI. Nothing starts at login: it is opened by hand.
  home.packages = [
    orca
    apply
  ];

  # Every Orca start rewrites its runtime metadata, so the settings land on each launch.
  systemd.user.paths.orca-settings = {
    Unit.Description = "Watches for an Orca start";
    Path.PathChanged = "%h/.config/orca/orca-runtime.json";
    Install.WantedBy = [ "default.target" ];
  };
  systemd.user.services.orca-settings = {
    Unit.Description = "Pushes the declared Orca settings into the running app";
    Service = {
      Type = "oneshot";
      ExecStart = "${lib.getExe apply} --wait";
    };
  };

  # And on a rebuild, for an Orca already open; a refusal warns but never fails the switch.
  home.activation.orcaSettings = lib.hm.dag.entryAfter [ "writeBoundary" ] ''
    run ${lib.getExe apply} || warnEcho "orca-settings: Orca refused a declared setting (see above)"
  '';
}
