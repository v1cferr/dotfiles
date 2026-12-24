# POWER PROFILES: power-profiles-daemon owns the profile (Balanced/Gaming/Eco); CPU and GPU follow it.
# Why ppd, the profile map, the automatic holds and the rollback: docs/notes/hardware/power.md
{
  config,
  lib,
  pkgs,
  ...
}:

let
  inherit (pkgs)
    coreutils
    glib
    gnugrep
    power-profiles-daemon
    writeShellApplication
    ;
  systemctl = "${config.systemd.package}/bin/systemctl";
  cfg = config.my.power;
  ppctl = "${power-profiles-daemon}/bin/powerprofilesctl";

  # The GPU half of a profile, as root: xe's own power profile and its frequency floor per GT.
  gpuApply = writeShellApplication {
    name = "power-profile-gpu";
    runtimeInputs = [
      coreutils
      gnugrep
      power-profiles-daemon
    ];
    text = ''
      shopt -s nullglob
      saved=/var/lib/power-profile-gpu
      install -d -m 0755 "$saved"
      profile="$(powerprofilesctl get)"
      for gt in /sys/class/drm/card*/device/tile*/gt*/freq0; do
        key="$(echo "$gt" | tr / _)"
        # The driver's own floor, recorded once while it is untouched, is what Balanced goes back to.
        if [ ! -f "$saved/$key" ] && grep -q '\[base\]' "$gt/power_profile"; then
          cat "$gt/min_freq" >"$saved/$key"
        fi
        if [ "$profile" = power-saver ]; then
          echo power_saving >"$gt/power_profile"
          cat "$gt/rpn_freq" >"$gt/min_freq"
        else
          echo base >"$gt/power_profile"
          [ -f "$saved/$key" ] && cat "$saved/$key" >"$gt/min_freq"
        fi
        echo "power-profile-gpu: $profile -> $gt: $(cat "$gt/power_profile" | tr -d '[]' | cut -d' ' -f1-2), min $(cat "$gt/min_freq") MHz"
      done
    '';
  };

  # Event-driven, like the user-side sync: one line per profile change or ppd (re)appearing.
  gpuWatch = writeShellApplication {
    name = "power-profile-gpu-watch";
    runtimeInputs = [ glib.bin ];
    text = ''
      gdbus monitor --system --dest org.freedesktop.UPower.PowerProfiles \
        --object-path /org/freedesktop/UPower/PowerProfiles | while IFS= read -r line; do
        case "$line" in
          *"'ActiveProfile':"* | *" is owned by "* | *" is now owned by "*) ${gpuApply}/bin/power-profile-gpu || true ;;
        esac
      done
    '';
  };

  # Never Eco over a game: any performance hold (GameMode, a game window) skips the idle hold.
  noPerformanceHold = writeShellApplication {
    name = "power-no-performance-hold";
    runtimeInputs = [
      gnugrep
      power-profiles-daemon
    ];
    # No `grep -q`: an early exit SIGPIPEs powerprofilesctl, and pipefail inverts the answer.
    text = "! powerprofilesctl list-holds | grep -E 'Profile:[[:space:]]+performance' >/dev/null";
  };

  # Plugged in, a laptop with an acProfile skips the idle hold: 0 only when UPower says battery.
  onBattery = writeShellApplication {
    name = "power-on-battery";
    runtimeInputs = [ glib.bin ];
    text = ''
      state="$(gdbus call --system --dest org.freedesktop.UPower --object-path /org/freedesktop/UPower \
        --method org.freedesktop.DBus.Properties.Get org.freedesktop.UPower OnBattery)"
      [[ "$state" == *true* ]]
    '';
  };

  # On a laptop: Eco while on battery, the base profile back on AC. UPower's OnBattery is the one source.
  batteryWatch = writeShellApplication {
    name = "power-battery-watch";
    runtimeInputs = [
      coreutils
      glib.bin
      gnugrep
      power-profiles-daemon
    ];
    text = ''
      holds() { powerprofilesctl list-holds | grep -E "$1" >/dev/null; }
      # 0 once the profile matches the power source, 1 to look again.
      settle() {
        # Read whole and matched in bash: no grep, no pipefail trap. `(<true>,)` on battery.
        state="$(gdbus call --system --dest org.freedesktop.UPower --object-path /org/freedesktop/UPower \
          --method org.freedesktop.DBus.Properties.Get org.freedesktop.UPower OnBattery || true)"
        if [[ "$state" == *true* ]]; then
          if holds 'Profile:[[:space:]]+performance'; then return 0; fi # a game
          if holds 'Application ID:[[:space:]]+battery'; then
            ${systemctl} --user start power-battery-eco.service
            return
          fi
          # Restart, not start: the unit outlives a hold ppd dropped (its own restart, a manual pick).
          ${systemctl} --user restart power-battery-eco.service || true
          # Confirmed as soon as it registers, so a pick made by hand right after is not overridden.
          for _ in 1 2 3; do
            sleep 1
            if holds 'Application ID:[[:space:]]+battery'; then return 0; fi
          done
          return 1
        fi
        ${systemctl} --user stop power-battery-eco.service || true
        ${lib.optionalString (cfg.acProfile != null) ''
          # `set` drops every hold, so only on a CERTAIN AC, and never when a game already holds it.
          [[ "$state" == *false* ]] || return 1
          ${systemctl} --user stop power-idle-eco.service || true
          [ "$(powerprofilesctl get)" = ${cfg.acProfile} ] || powerprofilesctl set ${cfg.acProfile}
        ''}
      }
      # Retried: at login ppd may still be down, or polkit may not see the session as active yet.
      apply() {
        for _ in 1 2 3 4 5; do
          if settle; then return; fi
          sleep 3
        done
        echo "power-battery-watch: could not settle the profile (OnBattery: $state)" >&2
      }
      apply
      # One pipe for both monitors, so every apply is serialized; ppd (re)appearing lost its holds.
      {
        gdbus monitor --system --dest org.freedesktop.UPower --object-path /org/freedesktop/UPower &
        gdbus monitor --system --dest org.freedesktop.UPower.PowerProfiles \
          --object-path /org/freedesktop/UPower/PowerProfiles &
        # Half a watcher is a wrong one: either monitor gone fails the unit, and systemd restarts it.
        wait -n || true
        kill %1 %2 2>/dev/null || true
        exit 1
      } | while IFS= read -r line; do
        case "$line" in
          *"'OnBattery':"* | *" is owned by "* | *" is now owned by "*) apply ;;
        esac
      done
    '';
  };

  # balancedOnBattery's watcher: the base follows the source, and Eco is held only when low or idle.
  # It acts when the SITUATION changes, so a pick made by hand stands until then.
  balancedWatch = writeShellApplication {
    name = "power-battery-watch";
    runtimeInputs = [
      coreutils
      glib.bin
      gnugrep
      power-profiles-daemon
    ];
    text = ''
      # On disk, so a reboot between the two thresholds is still low. The greeter has no home for it.
      state="''${XDG_STATE_HOME:-$HOME/.local/state}"
      if ! mkdir -p "$state" 2>/dev/null || [ ! -w "$state" ]; then state="$XDG_RUNTIME_DIR"; fi
      low="$state/power-battery-low"
      applied="" # the situation the profile was last settled for

      holds() { powerprofilesctl list-holds | grep -E "$1" >/dev/null; }
      upower() { # <object below UPower's> <interface suffix> <property>
        gdbus call --system --dest org.freedesktop.UPower --object-path "/org/freedesktop/UPower$1" \
          --method org.freedesktop.DBus.Properties.Get "org.freedesktop.UPower$2" "$3" || true
      }
      # Reads the situation into $now, or fails: nothing below ever acts on a guess.
      look() {
        local pct daemon
        level=normal
        case "$(upower "" "" OnBattery)" in
          *true*) source=battery ;;
          *false*) source=ac ;;
          *) return 1 ;;
        esac
        if [ "$source" = ac ]; then
          rm -f "$low"
        else
          pct="$(upower /devices/DisplayDevice .Device Percentage)" # (<25.0>,)
          pct="''${pct#*<}"
          pct="''${pct%%[!0-9]*}"
          # 0 is a UPower that has not read the battery yet; between the thresholds nothing moves.
          if [ "''${pct:-0}" -gt 0 ]; then
            if [ "$pct" -le ${toString cfg.lowBattery.enter} ]; then : >"$low"; fi
            if [ "$pct" -ge ${toString cfg.lowBattery.leave} ]; then rm -f "$low"; fi
          fi
          if [ -e "$low" ]; then level=low; fi
        fi
        # ppd's own bus address: a restarted ppd is a new situation, since it lost its holds.
        daemon="$(gdbus call --system --dest org.freedesktop.DBus --object-path /org/freedesktop/DBus \
          --method org.freedesktop.DBus.GetNameOwner org.freedesktop.UPower.PowerProfiles)" || return 1
        now="$source $level $daemon"
      }
      # Starts a hold and waits for ppd to list it, so a refused one is tried again.
      hold() { # <unit> <application id>
        ${systemctl} --user start "$1" || return 1
        for _ in {1..10}; do
          if holds "Application ID:[[:space:]]+$2"; then return 0; fi
          sleep 0.3
        done
        return 1
      }
      settle() {
        look || return 1
        [ "$now" != "$applied" ] || return 0
        # This unit's own holds go first, so `get` answers the base. Another user's may stay listed.
        ${systemctl} --user stop power-battery-eco.service power-idle-eco.service || true
        for _ in {1..10}; do
          if ! holds 'Application ID:[[:space:]]+(battery|idle)'; then break; fi
          sleep 0.2
        done
        # `set` drops every hold, so never over a game's; this user's game restarts this unit at its end.
        held="$(powerprofilesctl list-holds)" || return 1
        if [[ "$held" =~ Profile:[[:space:]]+performance ]]; then
          ${systemctl} --user --quiet is-active game-performance.service gamemode-performance.service || return 1
          applied="$now"
          return 0
        fi
        local base=${cfg.acProfile}
        if [ "$source" = battery ]; then base=balanced; fi
        if [ "$(powerprofilesctl get)" != "$base" ]; then powerprofilesctl set "$base" || return 1; fi
        if [ "$source $level" = "battery low" ]; then
          hold power-battery-eco.service battery || return 1
        elif [ "$source" = battery ] && ${systemctl} --user --quiet is-active power-idle.service; then
          hold power-idle-eco.service idle || return 1
        fi
        applied="$now"
      }
      # Retried: at login ppd may still be down, or polkit may not see the session as active yet.
      apply() { # <tries>
        local try
        for ((try = 1; try <= $1; try++)); do
          if settle; then return 0; fi
          if [ "$try" -lt "$1" ]; then sleep 3; fi
        done
        if [ "$1" -gt 1 ]; then echo "power-battery-watch: could not settle the profile (now: ''${now:-unknown})" >&2; fi
      }
      now=""
      apply 5
      # One pipe for the three monitors, so every apply is serialized.
      {
        gdbus monitor --system --dest org.freedesktop.UPower --object-path /org/freedesktop/UPower &
        gdbus monitor --system --dest org.freedesktop.UPower \
          --object-path /org/freedesktop/UPower/devices/DisplayDevice &
        gdbus monitor --system --dest org.freedesktop.UPower.PowerProfiles \
          --object-path /org/freedesktop/UPower/PowerProfiles &
        # Part of a watcher is a wrong one: any monitor gone fails the unit, and systemd restarts it.
        wait -n || true
        kill %1 %2 %3 2>/dev/null || true
        exit 1
      } | while IFS= read -r line; do
        case "$line" in
          # Once per percent, and a no-op unless it crossed a threshold or the last apply failed.
          *"'Percentage':"*) apply 1 ;;
          *"'OnBattery':"* | *" is owned by "* | *" is now owned by "*) apply 5 ;;
        esac
      done
    '';
  };
in
{
  options.my.power = {
    ecoOnBattery = lib.mkEnableOption "the power-saver profile held while on battery";
    acProfile = lib.mkOption {
      type = lib.types.nullOr (
        lib.types.enum [
          "balanced"
          "performance"
        ]
      );
      default = null;
      description = "The base profile on AC, idle or not (needs ecoOnBattery); null leaves AC alone.";
    };
    balancedOnBattery = lib.mkEnableOption "balanced as the base profile on battery, with ecoOnBattery's hold only when the battery is low or the session idle (needs acProfile)";
    lowBattery = {
      enter = lib.mkOption {
        type = lib.types.ints.between 1 99;
        default = 25;
        description = "Under balancedOnBattery, the charge (%) at which power-saver is held.";
      };
      leave = lib.mkOption {
        type = lib.types.ints.between 2 100;
        default = 30;
        description = "Under balancedOnBattery, the charge (%) at which that hold ends without a plug.";
      };
    };
  };

  config = {
    assertions = [
      {
        assertion = cfg.acProfile != null -> cfg.ecoOnBattery;
        message = "my.power.acProfile is applied by the battery watcher: turn on my.power.ecoOnBattery too.";
      }
      {
        assertion = cfg.balancedOnBattery -> cfg.acProfile != null;
        message = "my.power.balancedOnBattery moves the base profile with the power source: set my.power.acProfile too.";
      }
      {
        assertion = cfg.lowBattery.enter < cfg.lowBattery.leave;
        message = "my.power.lowBattery.enter must be under lowBattery.leave, or the profile flips at one charge.";
      }
    ];

    # The one owner of intel_pstate's EPP, over D-Bus behind polkit (the active session may switch).
    services.power-profiles-daemon.enable = true;

    systemd.services.power-profile-gpu = {
      description = "Applies the power profile to the GPU (xe power_profile, frequency floor)";
      # No `after = ppd`: ppd's own unit sits After=multi-user.target, so that order is a cycle and
      # systemd drops THIS job at boot. The watcher catches ppd appearing on the bus anyway.
      wants = [ "power-profiles-daemon.service" ];
      wantedBy = [ "multi-user.target" ];
      serviceConfig = {
        ExecStart = "${gpuWatch}/bin/power-profile-gpu-watch";
        Restart = "on-failure";
        RestartSec = 5;
      };
    };

    # The AUTOMATIC holds, both released by ppd on exit or on a manual switch: Eco while I am away
    # (started by hypridle), Gaming while a game window is open (started by Hyprland, rules.lua).
    systemd.user.services.power-idle-eco = {
      description = "Holds the power-saver profile while the session is idle";
      partOf = [
        "hypridle.service" # a stopped hypridle (the Sunshine guard) ends it too
      ]
      ++ lib.optional cfg.balancedOnBattery "power-idle.service";
      # Never held for a session that is no longer idle, whoever starts it.
      requisite = lib.mkIf cfg.balancedOnBattery [ "power-idle.service" ];
      after = lib.mkIf cfg.balancedOnBattery [ "power-idle.service" ];
      serviceConfig = {
        ExecCondition = [
          "${noPerformanceHold}/bin/power-no-performance-hold"
        ]
        ++ lib.optional (cfg.acProfile != null) "${onBattery}/bin/power-on-battery";
        ExecStart = "${ppctl} launch --profile power-saver --reason Idle --appid idle ${coreutils}/bin/sleep infinity";
      };
    };
    # "The session is idle", on any source: hypridle starts and stops THIS, and the hold above follows.
    # It outlives a hold skipped on AC or ended by a game, so the watcher can put that hold back.
    systemd.user.services.power-idle = lib.mkIf cfg.balancedOnBattery {
      description = "Marks the session as idle";
      partOf = [ "hypridle.service" ];
      wants = [ "power-idle-eco.service" ];
      serviceConfig = {
        Type = "oneshot";
        RemainAfterExit = true;
        ExecStart = "${coreutils}/bin/true";
      };
    };
    systemd.user.services.game-performance = {
      description = "Holds the performance power profile while a game window is open";
      serviceConfig = {
        ExecStartPre = [
          "-${systemctl} --user stop power-idle-eco.service"
        ]
        ++ lib.optional cfg.ecoOnBattery "-${systemctl} --user stop power-battery-eco.service";
        ExecStart = "${ppctl} launch --profile performance --reason Game --appid game-window ${coreutils}/bin/sleep infinity";
        # The game over, the watcher's own start re-applies battery or AC.
        ExecStopPost = lib.mkIf cfg.ecoOnBattery "-${systemctl} --user --no-block try-restart power-battery-watch.service";
      };
    };

    # The battery hold, on the laptop only: the same shape as the idle one, and the same skip under
    # a game. A game started on battery stops it, and the watcher re-applies when that game ends.
    systemd.user.services.power-battery-eco = lib.mkIf cfg.ecoOnBattery {
      description = "Holds the power-saver profile while on battery";
      serviceConfig = {
        ExecCondition = "${noPerformanceHold}/bin/power-no-performance-hold";
        ExecStart = "${ppctl} launch --profile power-saver --reason Battery --appid battery ${coreutils}/bin/sleep infinity";
      };
    };
    systemd.user.services.power-battery-watch = lib.mkIf cfg.ecoOnBattery {
      description = "Starts or stops the battery Eco hold as the laptop leaves or meets AC";
      wantedBy = [ "default.target" ];
      serviceConfig = {
        ExecStart = "${
          if cfg.balancedOnBattery then balancedWatch else batteryWatch
        }/bin/power-battery-watch";
        Restart = "on-failure";
        RestartSec = 5;
      };
    };
  };
}
