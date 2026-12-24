# BATTERY EFFECTS: no blur and no shadow while on battery, and the shell opaque so it reads without them.
# How it goes live, survives a reload and comes back on AC: docs/notes/desktop/theme.md#no-blur-on-battery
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
    glib
    writeShellApplication
    writeText
    ;
  cfg = config.my.hypr.plainOnBattery;
  # hyprctl from the RUNNING compositor, never the stable one a bare pkgs.hyprland is.
  hyprland = osConfig.programs.hyprland.package;

  # The palette file the shell watches, in two versions: as declared, and with the `solid` profile.
  shellFile = ".config/theme/quickshell-colors.json";
  declared = config.home.file.${shellFile}.text;
  shellGlass = writeText "shell-glass.json" declared;
  shellSolid = writeText "shell-solid.json" (
    builtins.toJSON (builtins.fromJSON declared // { glass = "solid"; })
  );
  liveFile = "${config.xdg.stateHome}/battery-effects/quickshell-colors.json";

  watch = writeShellApplication {
    name = "battery-effects";
    runtimeInputs = [
      coreutils
      glib.bin
      hyprland
    ];
    text = ''
      mark="$XDG_RUNTIME_DIR/hypr-plain" # what effects.lua reads, on every load too
      live=${lib.escapeShellArg liveFile}
      mkdir -p "$(dirname "$live")"

      apply() {
        local shell
        case "$(gdbus call --system --dest org.freedesktop.UPower --object-path /org/freedesktop/UPower \
          --method org.freedesktop.DBus.Properties.Get org.freedesktop.UPower OnBattery || true)" in
          *true*) : >"$mark"; shell=${shellSolid} ;;
          *false*) rm -f "$mark"; shell=${shellGlass} ;;
          *) return 0 ;; # UPower is away: nothing changes, and its return is an event
        esac
        # Renamed into place: the shell reloads on the change and never reads half a file.
        if ! cmp -s "$shell" "$live"; then
          install -m 0644 "$shell" "$live.new"
          mv "$live.new" "$live"
        fi
        # Fails with no Hyprland around (a GNOME session): the mark is there for the next one.
        hyprctl eval "dofile('$HOME/.config/hypr/lua/effects.lua')" >/dev/null ||
          echo "battery-effects: Hyprland did not take it; its next load reads $mark" >&2
      }
      apply
      gdbus monitor --system --dest org.freedesktop.UPower --object-path /org/freedesktop/UPower |
        while IFS= read -r line; do
          case "$line" in
            *"'OnBattery':"* | *" is owned by "* | *" is now owned by "*) apply ;;
          esac
        done
    '';
  };
in
{
  options.my.hypr.plainOnBattery = lib.mkEnableOption "dropping Hyprland's blur and shadow while on battery, with the shell's surfaces opaque meanwhile";

  config = lib.mkIf cfg {
    assertions = [
      {
        assertion = !config.my.hypr.hyprglass.enable;
        message = "my.hypr.plainOnBattery turns off Hyprland's own blur, not HyprGlass: use one or the other.";
      }
    ];

    # The shell's palette goes through a file the unit owns; the activation gives it a first version.
    home.file.${shellFile}.source = lib.mkForce (config.lib.file.mkOutOfStoreSymlink liveFile);
    home.activation.batteryEffects = lib.hm.dag.entryBefore [ "linkGeneration" ] ''
      if [ ! -e ${lib.escapeShellArg liveFile} ]; then
        run ${coreutils}/bin/install -D -m 0644 ${shellGlass} ${lib.escapeShellArg liveFile}
      fi
    '';

    systemd.user.services.battery-effects = {
      Unit = {
        Description = "Drops blur and shadow while on battery";
        PartOf = [ "graphical-session.target" ];
        After = [ "graphical-session.target" ];
      };
      Service = {
        ExecStart = lib.getExe watch;
        Restart = "on-failure";
        RestartSec = 3;
      };
      Install.WantedBy = [ "graphical-session.target" ];
    };
  };
}
