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

  # Plugged in, a laptop with performanceOnAc skips the idle hold: 0 only when UPower says battery.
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
        ${lib.optionalString cfg.performanceOnAc ''
          # `set` drops every hold, so only on a CERTAIN AC, and never when a game already holds it.
          [[ "$state" == *false* ]] || return 1
          ${systemctl} --user stop power-idle-eco.service || true
          [ "$(powerprofilesctl get)" = performance ] || powerprofilesctl set performance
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
in
{
  options.my.power = {
    ecoOnBattery = lib.mkEnableOption "the power-saver profile held while on battery";
    performanceOnAc = lib.mkEnableOption "performance as the base profile on AC, idle or not (needs ecoOnBattery)";
  };

  config = {
    assertions = [
      {
        assertion = cfg.performanceOnAc -> cfg.ecoOnBattery;
        message = "my.power.performanceOnAc is applied by the battery watcher: turn on my.power.ecoOnBattery too.";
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
      partOf = [ "hypridle.service" ]; # a stopped hypridle (the Sunshine guard) ends it too
      serviceConfig = {
        ExecCondition = [
          "${noPerformanceHold}/bin/power-no-performance-hold"
        ]
        ++ lib.optional cfg.performanceOnAc "${onBattery}/bin/power-on-battery";
        ExecStart = "${ppctl} launch --profile power-saver --reason Idle --appid idle ${coreutils}/bin/sleep infinity";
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
        ExecStart = "${batteryWatch}/bin/power-battery-watch";
        Restart = "on-failure";
        RestartSec = 5;
      };
    };
  };
}
