# BACKLIGHT over DDC/CI: both panels on one white point, and one LAMP curve through the day.
# The seat ACL, the retry and why the times are not declared here: docs/notes/desktop/backlight.md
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
    ddcutil
    gawk
    systemd
    util-linux
    writeShellApplication
    ;
  qsPkg = inputs.quickshell.packages.${pkgs.stdenv.hostPlatform.system}.default;

  # 6500 K, the only white point both advertise. The LG shipped reporting 0x09 (10000 K), which its
  # OWN capabilities string does not list, which is what made the blue light filter look broken.
  preset = "0x05";

  # The LAMP's level through the day, in the MAIN panel's numbers. The same number is not the same
  # light on both, so the side panel gets the one that looked equal by eye (30/12/2026), on the line
  # through these two matches: docs/notes/desktop/backlight.md
  matched = {
    low = {
      main = 15;
      side = 21;
    };
    high = {
      main = 60;
      side = 85;
    };
  };
  dayLevel = 45; # what a moment with nothing declared before it falls back to
  # While the screen is locked nobody reads it: both panels drop to this, and the curve takes them
  # back on unlock. The real energy on these LCDs is the backlight, not the image (lockscreen.md).
  lockedLevel = 10;
  lowest = 5; # what the Center's slider stops at: a black panel cannot show the way back
  levels = {
    "0:00" = 15; # the small hours: about a third of the day's light
    "6:00" = 25;
    "7:00" = 40;
    "8:00" = 45; # daytime
    "18:00" = 40; # arriving from work, where the curve's biggest step already is
    "19:00" = 35;
    "20:00" = 30;
    "21:00" = 25;
    "22:00" = 22;
    "23:00" = 18;
    "23:30" = 15;
  };

  # THE TIMES ARE NOT DECLARED HERE (rule 11). The day's rhythm is `my.nightLight.curve`, and
  # this reads it: moving "arriving from work" there moves the lamp with it, which is the point.
  minutesOf =
    t:
    let
      p = lib.splitString ":" t;
    in
    60 * lib.toIntBase10 (builtins.elemAt p 0) + lib.toIntBase10 (builtins.elemAt p 1);

  times = lib.sort (a: b: minutesOf a < minutesOf b) (map (p: p.time) config.my.nightLight.curve);

  # "minutes level" per moment, chronological, with the carry-forward already resolved: only the
  # moments where the LIGHT changes need a line above.
  walked =
    lib.foldl'
      (
        acc: t:
        let
          lvl = levels.${t} or acc.last;
        in
        {
          last = lvl;
          out = acc.out ++ [ "${toString (minutesOf t)} ${toString lvl}" ];
        }
      )
      {
        last = dayLevel;
        out = [ ];
      }
      times;

  table = lib.concatStringsSep "\n" walked.out;

  backlight = writeShellApplication {
    name = "backlight";
    runtimeInputs = [
      coreutils
      ddcutil
      gawk
      qsPkg # qs
      systemd # is-active: the lock holds the lamp low
      util-linux # flock
    ];
    text = ''
      # backlight [sync | set <level> | auto | start | locked]
      cmd="''${1:-sync}"
      run="$XDG_RUNTIME_DIR/backlight"
      mkdir -p "$run"
      # What the hand set belongs to ONE night, as the night light's color does.
      night="$(date -d '${toString config.my.nightLight.endsAt} hours ago' +%F)"

      # The wish is written BEFORE the lock: runs that waited for it all apply the newest one.
      case "$cmd" in
        set)
          n="$(printf '%s' "''${2:-}" | tr -dc '0-9')"
          n="''${n:-${toString dayLevel}}"
          if [ "$n" -lt ${toString lowest} ]; then n=${toString lowest}; fi
          if [ "$n" -gt 100 ]; then n=100; fi
          printf '%s %s\n' "$night" "$n" >"$run/hold"
          ;;
        auto) rm -f "$run/hold" ;;
        sync | start | locked) ;;
        *) echo "usage: backlight [sync | set <level> | auto | start | locked]" >&2; exit 2 ;;
      esac
      exec 9>"$run/lock"
      flock 9

      # The table is generated from the night light's own times; the last row of the day is the default,
      # which is what makes the curve WRAP past midnight instead of falling back to daylight.
      now=$(( 10#$(date +%H) * 60 + 10#$(date +%M) ))
      curve="$(printf '%s\n' ${lib.escapeShellArg table} | awk -v n="$now" '
        { mins[NR] = $1; lv[NR] = $2 }
        END { l = lv[NR]; for (i = 1; i <= NR; i++) if (mins[i] <= n) l = lv[i]; print l }')"
      hold="$(awk -v n="$night" '$1 == n { print $2 }' "$run/hold" 2>/dev/null || true)"
      want="''${hold:-$curve}"
      if [ "$cmd" = locked ] || systemctl --user is-active --quiet backlight-locked.service; then
        want=${toString lockedLevel}
      fi

      # Past the side panel's 100 the two part ways: it has no more light to give.
      side="$(awk -v w="$want" 'BEGIN {
        l = ${toString matched.low.side} + (w - ${toString matched.low.main}) * ${
          toString (matched.high.side - matched.low.side)
        } / ${toString (matched.high.main - matched.low.main)}
        printf "%.0f", l < 0 ? 0 : (l > 100 ? 100 : l) }')"

      # Both panels at once. The kernel links each connector to its own i2c bus, so nothing is
      # detected or guessed, and a disconnected panel has no say.
      apply() {
        local conn level dir bus pids=() pid hit=1
        for conn in ${osConfig.my.monitors.primary} ${osConfig.my.monitors.secondary}; do
          level="$want"
          if [ "$conn" = ${osConfig.my.monitors.secondary} ]; then level="$side"; fi
          for dir in /sys/class/drm/card*-"$conn"; do
            [ "$(cat "$dir/status" 2>/dev/null)" = connected ] || continue
            bus="$(basename "$(readlink -f "$dir/ddc")")"
            [ -w "/dev/$bus" ] || continue
            ddcutil --bus "''${bus#i2c-}" setvcp 10 "$level" "$@" >/dev/null 2>&1 9>&- &
            pids+=("$!")
          done
        done
        for pid in "''${pids[@]}"; do if wait "$pid"; then hit=0; fi; done
        return "$hit"
      }

      # A sync that changes nothing touches no panel. The record goes BEFORE the write, so one that
      # is killed halfway is never taken for done.
      if [ "$cmd" = start ] || [ "$(cat "$run/level" 2>/dev/null || true)" != "$want" ]; then
        rm -f "$run/level"
        tries=1
        extra=()
        # `start` is the session's and the timer's: it holds the white point too, and may win the race against logind's ACL on
        # the i2c nodes, the same shape of race the mouse's DPI had: it retries for 20 s.
        if [ "$cmd" = start ]; then tries=10; extra=(14 ${preset}); fi
        until apply "''${extra[@]}"; do
          tries=$((tries - 1))
          if [ "$tries" -le 0 ]; then exit 0; fi
          sleep 2
        done
        printf '%s' "$want" >"$run/level"
      fi

      # The Center's slider follows; a lamp held low by the lock is not a level anybody chose.
      if [ "$want" = "''${hold:-$curve}" ]; then
        qs ipc call osd lamp "$want" "$curve" "$([ -n "$hold" ] && echo true || echo false)" >/dev/null 2>&1 || true
      fi
    '';
  };
in
{
  home.packages = [ backlight ]; # by hand, and what the Center's slider calls

  systemd.user.services.backlight = {
    Unit = {
      Description = "Both panels at the curve's level and the declared white point (DDC/CI)";
      PartOf = [ "graphical-session.target" ];
      After = [ "graphical-session.target" ];
    };
    Service = {
      Type = "oneshot";
      ExecStart = "${lib.getExe backlight} start";
    };
    Install.WantedBy = [ "graphical-session.target" ];
  };

  # The lamp follows the lock: low while it holds, the curve again the moment it ends. The coupling
  # lives HERE, as Zen's does in zen.nix: the lock does not need to know about the panels.
  systemd.user.services.backlight-locked = {
    Unit = {
      Description = "Both panels low while the screen is locked (DDC/CI)";
      # BindsTo and NOT PartOf: the lock EXITS on unlock, and only BindsTo follows that (zen.md).
      BindsTo = [ "lockscreen.service" ];
      After = [ "lockscreen.service" ];
    };
    Service = {
      Type = "oneshot";
      RemainAfterExit = true;
      # An unlock inside the DDC write kills it: `-` keeps that from failing the unit, and
      # ExecStopPost (unlike ExecStop) still runs after a start cut short, so the curve comes back.
      ExecStart = "-${lib.getExe backlight} locked";
      ExecStopPost = "${lib.getExe backlight} sync";
    };
    Install.WantedBy = [ "lockscreen.service" ];
  };

  # One timer, one OnCalendar per moment of the day, the night light's own list.
  systemd.user.timers.backlight = {
    Unit.Description = "Walks the lamp through the day, on the night light's own times";
    Timer = {
      inherit (config.systemd.user.timers.night-light.Timer) OnCalendar;
      Persistent = true; # a machine that was asleep at 23:00 catches up on resume
    };
    Install.WantedBy = [ "timers.target" ];
  };
}
