# SKWD-WALL: live wallpapers (video, Wallpaper Engine scenes) plus its gallery GUI, on this desk only.
# Why not upstream's NixOS module, the fallback to hyprpaper and the state: docs/notes/desktop/wallpaper.md
{
  config,
  inputs,
  lib,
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
  home.packages = [ skwd ]; # the GUI, skwd-helm, the daemon and its .desktop entry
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
