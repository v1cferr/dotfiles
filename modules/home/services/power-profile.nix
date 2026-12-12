# POWER PROFILE SYNC: on every ppd profile change, the user-side effects (SignalSift, idle local models).
# The profile map, the state file and the rollback: docs/notes/hardware/power.md
{
  config,
  lib,
  osConfig,
  pkgs,
  ...
}:

let
  inherit (pkgs)
    coreutils
    curl
    glib
    gnugrep
    jq
    power-profiles-daemon
    util-linux
    writeShellApplication
    ;

  signalsift = config.services.signalsift.enable;
  llama = osConfig.my.services.llama-swap;
  llamaPort = toString osConfig.services.llama-swap.port;

  # ONE apply for every trigger, serialized by flock; its outcome lands in a state file the shell reads.
  apply = writeShellApplication {
    name = "power-profile-apply";
    runtimeInputs = [
      coreutils
      curl
      gnugrep
      jq
      power-profiles-daemon
      util-linux
    ]
    ++ lib.optional signalsift config.services.signalsift.package;
    text = ''
      state="''${XDG_RUNTIME_DIR:?}/power-profile.json"
      exec 9>"$state.lock"
      flock 9

      profile="$(powerprofilesctl get)"
      case "$profile" in
        performance) ss=gaming ;;
        power-saver) ss=eco ;;
        *) ss=balanced ;;
      esac
      # The AUTOMATIC idle Eco leaves SignalSift working: the PC being free is its best hour.
      # No `grep -q`, the pipefail trap: an early exit SIGPIPEs powerprofilesctl.
      if [ "$ss" = eco ] && powerprofilesctl list-holds | grep -E 'Application ID:[[:space:]]+idle' >/dev/null; then
        ss=balanced
      fi

      ss_res=off
      ${lib.optionalString signalsift ''
        # Retried: right after its own start the daemon may not listen yet (the ExecStartPost case).
        ss_res="failed: the daemon did not answer"
        for _ in 1 2 3 4 5 6 7 8 9 10; do
          if out="$(signalsift profile set "$ss" 2>&1)"; then ss_res=ok; break; fi
          ss_res="failed: ''${out##*$'\n'}"
          sleep 1
        done
      ''}

      # A SignalSift-only run keeps the last llama-swap outcome instead of overwriting it.
      ll_res="$(jq -r '.llm // "kept"' "$state" 2>/dev/null || echo kept)"
      [ "''${1:-}" = --signalsift-only ] || ll_res=kept
      # Only an UNLOAD, never a block: the next request (Duo's 08:00 run) loads the model again.
      ${lib.optionalString llama ''
        if [ "$ss" != balanced ] && [ "''${1:-}" != --signalsift-only ]; then
          if curl -fsS --max-time 30 -X POST http://127.0.0.1:${llamaPort}/api/models/unload >/dev/null; then
            ll_res=unloaded
          else
            ll_res="failed: the API did not answer"
          fi
        fi
      ''}

      jq -nc --arg p "$profile" --arg ss "$ss" --arg ssr "$ss_res" --arg ll "$ll_res" \
        --arg at "$(date -Is)" '{profile: $p, signalsift: $ss, signalsiftResult: $ssr, llm: $ll, at: $at}' \
        >"$state.tmp"
      mv "$state.tmp" "$state"
      echo "power-profile: $profile -> signalsift $ss ($ss_res), llama-swap ($ll_res)"
    '';
  };

  # Event-driven: gdbus prints a line per PropertiesChanged and per owner change, so no polling.
  watch = writeShellApplication {
    name = "power-profile-watch";
    runtimeInputs = [ glib.bin ];
    text = ''
      gdbus monitor --system --dest org.freedesktop.UPower.PowerProfiles \
        --object-path /org/freedesktop/UPower/PowerProfiles | while IFS= read -r line; do
        case "$line" in
          # The profile itself, or ppd (re)appearing: the latter also covers this unit's own start.
          *"'ActiveProfile':"* | *" is owned by "* | *" is now owned by "*) ${lib.getExe apply} || true ;;
        esac
      done
    '';
  };
in
lib.mkIf osConfig.services.power-profiles-daemon.enable {
  home.packages = [ apply ];

  systemd.user.services.power-profile-sync = {
    # default.target and not the graphical session: none of its effects needs a screen.
    Unit.Description = "Applies the power profile's side effects (SignalSift, idle local models)";
    Service = {
      ExecStart = lib.getExe watch;
      Restart = "on-failure";
      RestartSec = 5;
    };
    Install.WantedBy = [ "default.target" ];
  };

  # SignalSift forgets its profile on restart ("until restart"), so its own start re-applies it.
  systemd.user.services.signalsift.Service.ExecStartPost = lib.mkIf signalsift [
    "-${lib.getExe apply} --signalsift-only"
  ];
}
