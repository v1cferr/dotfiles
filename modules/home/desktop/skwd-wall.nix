# SKWD-WALL: live wallpapers (video, Wallpaper Engine scenes) plus its gallery GUI, on this desk only.
# Why not upstream's NixOS module, the fallback to hyprpaper and the state: docs/notes/desktop/wallpaper.md
{
  config,
  inputs,
  lib,
  osConfig,
  pkgs,
  ...
}:

let
  inherit (pkgs)
    coreutils
    jq
    writeShellApplication
    ;
  skwd = inputs.skwd-wall.packages.${pkgs.stdenv.hostPlatform.system}.default;

  # The folder above the pools; the GALLERY only sees the videos under animated/ (held below).
  library = dirOf config.my.wallpaper.pools.wide;

  # SEEDED once, then the GUI's (rule 6): it rewrites config.json on every change.
  seed = {
    paths = {
      wallpaper = "${library}/downloads"; # Wallhaven's stills land here, outside the gallery
      videoWallpaper = config.my.wallpaper.animated; # the videos I drop in by hand
    };
    playback = {
      fullscreen = true; # a fullscreen window freezes the wallpaper under it
      processEnabled = false; # it plays under a game too: measured cheap (docs/notes/desktop/wallpaper.md)
    };
  };
  # HELD on every start: animated wallpapers only (the photos are hyprpaper's), the palette is
  # Stylix's (decision 0012), and drawing wants a model I skip.
  held = {
    library.folders = [ config.my.wallpaper.animated ];
    theme.policy = "off";
    features.matugen = false;
    drawing.enabled = false;
    # The BACKGROUND layer, under the shell's bottom one: the glance band sits there now, between the
    # photo and the windows, and two surfaces on one layer stack by map order (docs/notes/desktop/dash.md).
    paper.wallpaperLayer = "background";
    # A pick goes to the picker's monitor only: one panel is wide, the other tall.
    general.applyOnPickerMonitor = true;
  };

  # SUPER+SHIFT+I: the gallery on the focused monitor, filtered to its shape; a second press closes it.
  picker = writeShellApplication {
    name = "wallpaper-picker";
    runtimeInputs = [
      coreutils
      jq
      osConfig.programs.hyprland.package # hyprctl of the running compositor
      skwd
    ];
    text = ''
      # an open picker takes the close; with none open the call fails, so open one
      if skwd-helm ui close >/dev/null 2>&1; then exit 0; fi
      # transform 1, 3, 5 and 7 turn the panel a quarter: the standing LG
      shape=$(hyprctl monitors -j | jq -r '.[] | select(.focused) | if .transform % 2 == 1 then "tall" else "wide" end')
      setsid skwd-wall-v2 >/dev/null 2>&1 &
      # the first call can land before its list loads, so it goes again once that is up
      for _ in $(seq 30); do
        if skwd-helm ui orient "''${shape:-any}" >/dev/null 2>&1; then break; fi
        sleep 0.1
      done
      sleep 0.4
      skwd-helm ui orient "''${shape:-any}" >/dev/null 2>&1 || true
    '';
  };

  prefs = writeShellApplication {
    name = "skwd-wall-prefs";
    runtimeInputs = [
      coreutils
      jq
    ];
    text = ''
      cfg="''${XDG_CONFIG_HOME:-$HOME/.config}/skwd-wall-v2/config.json"
      mkdir -p "$(dirname "$cfg")" ${library}/downloads ${config.my.wallpaper.animated}
      if [ ! -s "$cfg" ]; then printf '{}' >"$cfg"; fi
      # Seed under, mine over, held on top: a key I changed in the GUI survives, theming never does.
      if merged=$(jq --argjson seed ${lib.escapeShellArg (builtins.toJSON seed)} \
        --argjson held ${lib.escapeShellArg (builtins.toJSON held)} '$seed * . * $held' "$cfg"); then
        if [ "$merged" != "$(jq . "$cfg")" ]; then
          printf '%s\n' "$merged" >"$cfg.next"
          mv "$cfg.next" "$cfg"
        fi
      else
        echo "skwd-wall-prefs: $cfg is not valid JSON, left as is" >&2
      fi
    '';
  };
in
{
  home.packages = [
    skwd # the GUI, skwd-helm, the daemon and its .desktop entry
    picker
  ];
  my.wallpaper.skwd = skwd; # wallpaper.nix hands the screens over and keeps hyprpaper as the fallback

  # The daemon is the only resident piece: it starts the renderer on demand, in its own cgroup, so a
  # stop or a logout takes it along. `systemctl --user start hyprpaper` is the fallback (Conflicts).
  systemd.user.services.skwd-walld = {
    Unit = {
      Description = "Skwd-wall control daemon";
      PartOf = [ "graphical-session.target" ];
      After = [ "graphical-session.target" ];
      Conflicts = [ "hyprpaper.service" ];
    };
    Service = {
      ExecStartPre = "${prefs}/bin/skwd-wall-prefs";
      ExecStart = "${skwd}/bin/skwd-walld --wait-for-session";
      Restart = "on-failure";
      RestartSec = 2;
    };
    Install.WantedBy = [ "graphical-session.target" ];
  };
}
