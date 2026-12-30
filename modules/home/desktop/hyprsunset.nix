# BLUE LIGHT FILTER (hyprsunset), through the compositor's CTM, so it never enters a screenshot.
# `night-light` owns the color, hyprsunset only applies it: docs/notes/desktop/hyprsunset.md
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
    gawk
    util-linux
    writeShellApplication
    ;
  hyprland = osConfig.programs.hyprland.package; # hyprctl from the RUNNING compositor
  qsPkg = inputs.quickshell.packages.${pkgs.stdenv.hostPlatform.system}.default;

  neutral = 6500; # from here up there is no filter at all (hyprsunset's identity)
  warmest = 2000; # the floor of the curve and of the Center's slider (data/WarmthMath.qml)
  evening = 3800; # what turning it on by hand means while the curve is neutral

  # "HHMM kelvin" per moment, for awk to compare with the clock.
  table = lib.concatMapStringsSep "\n" (
    p: "${lib.replaceStrings [ ":" ] [ "" ] p.time} ${toString p.kelvin}"
  ) config.my.nightLight.curve;

  nightLight = writeShellApplication {
    name = "night-light";
    runtimeInputs = [
      coreutils
      gawk
      hyprland # hyprctl
      qsPkg # qs
      util-linux # flock
    ];
    text = ''
      # night-light [sync | set <kelvin> | toggle | auto]
      run="$XDG_RUNTIME_DIR/night-light"
      mkdir -p "$run"
      exec 9>"$run/lock"
      flock 9 # a dragged slider asks faster than hyprctl answers

      # What the hand set belongs to ONE night: past its end the color and the gamma are let go.
      night="$(date -d '${toString config.my.nightLight.endsAt} hours ago' +%F)"
      last="$(cat "$run/night" 2>/dev/null || true)"
      if [ -n "$last" ] && [ "$last" != "$night" ]; then
        rm -f "$run/hold"
        hyprctl hyprsunset gamma 100 >/dev/null 2>&1 || true
      fi
      printf '%s' "$night" >"$run/night"

      # The last row is the default, so the curve wraps past midnight.
      curve="$(printf '%s\n' ${lib.escapeShellArg table} | awk -v n="$(date +%H%M)" '
        { at[NR] = $1 + 0; k[NR] = $2 }
        END { r = k[NR]; for (i = 1; i <= NR; i++) if (at[i] <= n + 0) r = k[i]; print r }')"
      hold="$(cat "$run/hold" 2>/dev/null || true)"

      case "''${1:-sync}" in
        set)
          hold="$(printf '%s' "''${2:-}" | tr -dc '0-9')"
          hold="''${hold:-$curve}"
          if [ "$hold" -lt ${toString warmest} ]; then hold=${toString warmest}; fi
          if [ "$hold" -gt ${toString neutral} ]; then hold=${toString neutral}; fi
          ;;
        toggle)
          if [ "''${hold:-$curve}" -lt ${toString neutral} ]; then hold=${toString neutral}
          elif [ "$curve" -lt ${toString neutral} ]; then hold=""
          else hold=${toString evening}; fi
          ;;
        auto) hold="" ;;
        sync) ;;
        *) echo "usage: night-light [sync | set <kelvin> | toggle | auto]" >&2; exit 2 ;;
      esac
      # "No filter" by day is what the curve says already: holding it would cancel the evening.
      if [ "''${hold:-0}" -ge ${toString neutral} ] && [ "$curve" -ge ${toString neutral} ]; then hold=""; fi
      if [ -n "$hold" ]; then printf '%s' "$hold" >"$run/hold"; else rm -f "$run/hold"; fi

      want="''${hold:-$curve}"
      ask=(temperature "$want")
      if [ "$want" -ge ${toString neutral} ]; then ask=(identity); fi
      # A sync may be hyprsunset's own start, a moment before its socket: it waits up to 3 s.
      tries=1
      if [ "''${1:-sync}" = sync ]; then tries=30; fi
      while [ "$tries" -gt 0 ] && [ "$(hyprctl hyprsunset "''${ask[@]}" 2>/dev/null || true)" != ok ]; do
        tries=$((tries - 1))
        sleep 0.1
      done

      # The Center's sliders follow, and the gamma's too where it IS the brightness (no backlight).
      qs ipc call osd warmth "$want" "$curve" "$([ -n "$hold" ] && echo true || echo false)" >/dev/null 2>&1 || true
      shopt -s nullglob
      panels=(/sys/class/backlight/*)
      gamma="$(hyprctl hyprsunset gamma 2>/dev/null | cut -d. -f1 | tr -dc '0-9' || true)"
      if [ "''${#panels[@]}" -eq 0 ] && [ -n "$gamma" ]; then
        qs ipc call osd level "$gamma" ${toString config.services.hyprsunset.settings.max-gamma} >/dev/null 2>&1 || true
      fi
    '';
  };
in
{
  options.my.nightLight.endsAt = lib.mkOption {
    type = lib.types.ints.between 0 12;
    default = 6;
    description = "The hour a color or a brightness set by hand is let go, and the curves take over again.";
  };
  options.my.nightLight.curve = lib.mkOption {
    type = lib.types.listOf (
      lib.types.submodule {
        options = {
          time = lib.mkOption {
            type = lib.types.strMatching "[0-9]{1,2}:[0-9]{2}";
            description = "When this step starts, H:MM.";
          };
          kelvin = lib.mkOption {
            type = lib.types.ints.between warmest neutral;
            description = "The color temperature from then on; ${toString neutral} is no filter.";
          };
        };
      }
    );
    description = "The day's rhythm, chronological: the filter's color, and the times the backlight's own curve walks on.";
  };

  config = {
    # COLOR ONLY: the dimming is the real backlight over DDC (backlight.nix), on these same times.
    my.nightLight.curve = [
      {
        time = "0:00";
        kelvin = 2000;
      } # the small hours: the warmest point
      {
        time = "6:00";
        kelvin = 3000;
      } # dawn: it starts cooling down
      {
        time = "7:00";
        kelvin = 4000;
      } # morning
      {
        time = "8:00";
        kelvin = neutral;
      } # daytime (8h to 17h30): neutral, no filter, full brightness
      {
        time = "17:30";
        kelvin = 5000;
      } # late afternoon: the 1st warming (no dim yet)
      {
        time = "18:00";
        kelvin = 3800;
      } # ARRIVING FROM WORK: the curve's biggest step, this is where the relief starts
      {
        time = "18:30";
        kelvin = 3500;
      }
      {
        time = "19:00";
        kelvin = 3200;
      } # from here down the color ruins media; see the header
      {
        time = "20:00";
        kelvin = 3000;
      }
      {
        time = "21:00";
        kelvin = 2800;
      }
      {
        time = "22:00";
        kelvin = 2600;
      } # pre-sleep: less blue
      {
        time = "23:00";
        kelvin = 2400;
      }
      {
        time = "23:30";
        kelvin = 2200;
      } # the final transition into the small hours
    ];

    home.packages = [ nightLight ]; # called by name: the F9 keys, the Center's slider, Vicinae

    # NO profiles: hyprsunset's own schedule would throw away what the hand set at every step.
    services.hyprsunset = {
      enable = true;
      settings.max-gamma = 150; # the ceiling for the brightness by hand (SUPER+Vol)
    };
    # A start (login, a crash, a rebuild) knows no color until it is told.
    systemd.user.services.hyprsunset.Service.ExecStartPost = "-${lib.getExe nightLight} sync";

    systemd.user.services.night-light = {
      Unit.Description = "The night light's color for this moment of the day";
      Service = {
        Type = "oneshot";
        ExecStart = "${lib.getExe nightLight} sync";
      };
    };
    systemd.user.timers.night-light = {
      Unit.Description = "Walks the night light's curve";
      Timer = {
        OnCalendar = map (p: "*-*-* ${lib.fixedWidthString 5 "0" p.time}:00") config.my.nightLight.curve;
        AccuracySec = "1s";
      };
      Install.WantedBy = [ "timers.target" ];
    };
  };
}
