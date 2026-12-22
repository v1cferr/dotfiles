# TOUCHPAD-AUTO: the touchpad goes off while an external mouse is connected, and back when it leaves.
# Why a udev watcher and the state file: docs/notes/desktop/touchpad.md
{
  pkgs,
  lib,
  osConfig,
  ...
}:

let
  inherit (pkgs)
    coreutils
    gnugrep
    jq
    libnotify
    systemd
    writeShellApplication
    ;
  # hyprctl from the RUNNING compositor, never the stable one a bare pkgs.hyprland is.
  hyprland = osConfig.programs.hyprland.package;

  touchpadAuto = writeShellApplication {
    name = "touchpad-auto";
    runtimeInputs = [
      hyprland
      coreutils
      gnugrep
      jq
      libnotify
      systemd
    ];
    text = ''
      state="$XDG_RUNTIME_DIR/touchpad-auto.lua"

      devices() { hyprctl devices -j | jq -r '.mice[].name'; }
      touchpad() { devices | grep -m1 touchpad || true; }
      # Anything that points and is not built in; the TrackPoint stays on by design.
      externals() { devices | grep -Ev 'touchpad|trackpoint' || true; }
      current() { grep -q 'enabled = false' "$state" 2>/dev/null && echo false || echo true; }

      apply() { # <true|false> [notification body]
        local tp
        tp=$(touchpad)
        [ -n "$tp" ] || return 0
        hyprctl eval "hl.device({ name = \"$tp\", enabled = $1 })" >/dev/null
        printf 'return { device = "%s", enabled = %s }\n' "$tp" "$1" >"$state"
        [ -z "''${2:-}" ] && return 0
        if [ "$1" = true ]; then title="Touchpad on"; else title="Touchpad off"; fi
        notify-send -a Touchpad -i input-touchpad "$title" "$2"
      }

      evaluate() { # [quiet]
        local ext want
        ext=$(externals | head -1)
        if [ -n "$ext" ]; then want=false; else want=true; fi
        [ "$want" = "$(current)" ] && [ -f "$state" ] && return 0
        if [ -n "''${1:-}" ]; then
          apply "$want"
        elif [ "$want" = false ]; then
          apply false "$ext connected"
        else
          apply true "No external mouse"
        fi
      }

      case "''${1:-watch}" in
        watch)
          evaluate quiet
          udevadm monitor --udev --subsystem-match=input | while IFS= read -r line; do
            case "$line" in UDEV*) ;; *) continue ;; esac
            # One connect is a burst of events, and libinput needs a moment to hand it to Hyprland.
            while IFS= read -r -t 0.5 _; do :; done
            evaluate
          done
          ;;
        toggle)
          if [ "$(current)" = true ]; then apply false "Manual; back to automatic on the next mouse change"
          else apply true "Manual; back to automatic on the next mouse change"; fi
          ;;
        *)
          echo "usage: touchpad-auto [watch|toggle]" >&2
          exit 2
          ;;
      esac
    '';
  };
in
lib.mkIf osConfig.my.touchpad.disableOnExternalMouse {
  home.packages = [ touchpadAuto ]; # SUPER+CTRL+T calls `touchpad-auto toggle` by name

  systemd.user.services.touchpad-auto = {
    Unit = {
      Description = "Turns the touchpad off while an external mouse is connected";
      PartOf = [ "graphical-session.target" ];
      After = [ "graphical-session.target" ];
    };
    Service = {
      ExecStart = "${touchpadAuto}/bin/touchpad-auto watch";
      Restart = "on-failure";
      RestartSec = 3;
    };
    Install.WantedBy = [ "graphical-session.target" ];
  };
}
