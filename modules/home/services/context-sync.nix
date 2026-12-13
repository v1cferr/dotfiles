# CONTEXT SYNC: exports that land are registered, imported and classified on their own, and I am
# told when a provider goes stale. What it does and never does: docs/notes/apps/context-sync.md
{
  config,
  lib,
  pkgs,
  osConfig,
  ...
}:

let
  # Rule 19: everything this module reaches for, named once.
  inherit (pkgs)
    coreutils
    gnugrep
    jq
    notify
    python314
    rclone
    uv
    writeShellApplication
    ;

  cfg = config.my.contextSync;
  repo = config.my.memory.dir;
  hermes = osConfig.my.services.hermes;
  incoming = [ cfg.incoming ] ++ lib.optional hermes cfg.hermesExports;

  # The repo's CLI from its working tree, like `context-mcp`: the repo never reaches the store.
  context = writeShellApplication {
    name = "context";
    runtimeInputs = [
      python314
      uv
    ];
    text = ''
      export UV_PYTHON=3.14 UV_PYTHON_DOWNLOADS=never
      exec uv --directory ${repo} run --frozen --quiet context "$@"
    '';
  };

  # Acquire, then let the LOCAL model propose a scope for what is new. The review stays mine.
  contextSync = writeShellApplication {
    name = "context-sync";
    runtimeInputs = [
      context
      coreutils
      gnugrep
      jq
    ];
    text = ''
      # A file younger than acquire's settle window is left for later: come back for it once.
      rc=0
      out="$(context acquire 2>&1)" || rc=$?
      printf '%s\n' "$out"
      if grep -q '"pending": [1-9]' <<<"$out"; then
        sleep 150
        rc=0
        context acquire || rc=$?
      fi
      context status --json |
        jq -r '.providers[] | select((.unclassified // 0) > 0) | "\(.product) \(.latest_export)"' |
        while read -r product exported; do
          context classify "$product" "$exported" || true
        done
      exit "$rc"
    '';
  };

  # Google's recurring Takeout lands in Drive. Copy each archive once; never delete over there.
  contextTakeout = writeShellApplication {
    name = "context-takeout";
    runtimeInputs = [
      coreutils
      rclone
    ];
    text = ''
      conf="$XDG_RUNTIME_DIR/rclone-context-takeout.conf"
      install -m600 /run/secrets/rclone_gdrive_conf "$conf"
      seen="''${XDG_STATE_HOME:-$HOME/.local/state}/context/sync/takeout-seen"
      mkdir -p "$(dirname "$seen")"
      touch "$seen"
      # Exit 3 is "directory not found": Takeout has not delivered anything yet, not a failure.
      list="$(rclone --config "$conf" lsf --files-only --include 'takeout-*' ${lib.escapeShellArg cfg.takeoutRemote})" || {
        rc=$?
        [ "$rc" = 3 ] && echo "no Takeout folder in Drive yet" && exit 0
        exit "$rc"
      }
      [ -z "$list" ] && exit 0
      printf '%s\n' "$list" |
        while IFS= read -r name; do
          grep -qxF -- "$name" "$seen" && continue
          rclone --config "$conf" copyto ${lib.escapeShellArg cfg.takeoutRemote}/"$name" ${lib.escapeShellArg cfg.incoming}/"$name"
          printf '%s\n' "$name" >>"$seen"
          echo "copied $name"
        done
    '';
  };

  contextStatusAlert = writeShellApplication {
    name = "context-status-alert";
    runtimeInputs = [
      context
      jq
      notify
    ];
    text = ''
      # Provider names and counts only: `status` prints no title and no text.
      status="$(context status --json)"
      stale="$(jq -r '.attention | join(", ")' <<<"$status")"
      review="$(jq -r '[.providers[] | (.pending_review // 0) + (.facts_pending_review // 0)] | add' <<<"$status")"
      [ -z "$stale" ] && [ "$review" = 0 ] && exit 0
      notify -T card_file_box "context" "needs an export: ''${stale:-none}; waiting for my review: $review"
    '';
  };

  oneshot = description: exe: {
    Unit.Description = description;
    Service = {
      Type = "oneshot";
      ExecStart = lib.getExe exe;
      TimeoutStartSec = "2h";
      Nice = 10;
      NoNewPrivileges = true;
    };
  };
  daily = description: {
    Unit.Description = description;
    Timer = {
      OnCalendar = "daily";
      Persistent = true;
      RandomizedDelaySec = "30m";
    };
    Install.WantedBy = [ "timers.target" ];
  };
in
{
  options.my.contextSync = {
    incoming = lib.mkOption {
      type = lib.types.str;
      default = "${config.home.homeDirectory}/context-incoming";
      description = "Where an export is dropped to be taken in. Also the export browser's download folder.";
    };
    hermesExports = lib.mkOption {
      type = lib.types.str;
      default = "/var/lib/hermes-exports";
      description = "Where Hermes dumps its sessions (modules/nixos/services/hermes).";
    };
    takeoutRemote = lib.mkOption {
      type = lib.types.str;
      default = "gdrive:Takeout";
      description = "The Drive folder Google Takeout writes its recurring export to.";
    };
  };

  config = lib.mkIf osConfig.my.services.context-sync {
    home.packages = [ context ];

    systemd.user.tmpfiles.rules = [ "d ${cfg.incoming} 0700 - - -" ];

    systemd.user.services = {
      context-sync =
        lib.recursiveUpdate (oneshot "context: take in the exports that arrived" contextSync)
          {
            Service.Environment = [ "CONTEXT_INCOMING=${lib.concatStringsSep ":" incoming}" ];
          };
      context-takeout = oneshot "context: copy new Takeout archives from Drive" contextTakeout;
      context-status = oneshot "context: tell me what is stale or waiting" contextStatusAlert;
    };

    # A file landing wakes it; the timer catches what a powered-off machine missed.
    systemd.user.paths.context-sync = {
      Unit.Description = "context: an export arrived";
      Path.PathChanged = incoming;
      Install.WantedBy = [ "default.target" ];
    };

    systemd.user.timers = {
      context-sync = daily "context: daily sweep of the incoming folders";
      context-takeout = daily "context: daily look at Drive's Takeout folder";
      context-status = daily "context: daily freshness report";
    };
  };
}
