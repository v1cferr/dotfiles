# WALLPAPER: one random DARK image per monitor, one pool per ORIENTATION, drawn by hyprpaper or, when
# my.wallpaper.skwd is set, by Skwd-wall with hyprpaper as the fallback: docs/notes/desktop/wallpaper.md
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
    findutils
    jq
    nixos-artwork
    writeShellApplication
    ;
  # hyprctl from the RUNNING compositor (unstable), never the stable 0.55 a bare pkgs.hyprland is.
  hyprland = osConfig.programs.hyprland.package;

  # Skwd-wall's suite when it is the live backend; null keeps hyprpaper alone (the laptop).
  skwd = config.my.wallpaper.skwd;
  skwdOn = skwd != null;

  art = nixos-artwork.wallpapers;

  # The FILE name follows no pattern across packages, so building the path by string breaks on a
  # swap. It reads the directory and takes whatever is in there.
  pathOf =
    wp:
    let
      dir = "${wp}/share/backgrounds/nixos";
    in
    "${dir}/${builtins.head (builtins.attrNames (builtins.readDir dir))}";

  # The packaged FALLBACK, for an empty pool: a desktop with NO wallpaper is the outcome to avoid.
  fallbackWide = pathOf art.catppuccin-mocha;
  fallbackTall = pathOf art.waterfall;

  # MY OWN photos, as STATE and not config (rule 6). One pool per
  # orientation: a 16:9 frame on the standing panel would keep 56% of its width.
  poolWide = config.my.wallpaper.pools.wide;
  poolTall = config.my.wallpaper.pools.tall;

  # The VIDEOS Skwd-wall draws from: any `landscape/` or `portrait/` folder under it, at any depth.
  animated = config.my.wallpaper.animated;

  linkDir = "${config.xdg.cacheHome}/wallpaper";
  linkWide = "${linkDir}/wide";
  linkTall = "${linkDir}/tall";

  # One draw per pool, or just the one asked for. The symlink is what the config reads at START;
  # the IPC is what applies it NOW, with the REAL path, since hyprpaper caches by path.
  shuffle = writeShellApplication {
    name = "wallpaper-shuffle";
    runtimeInputs = [
      coreutils
      findutils
      hyprland
      jq
    ]
    ++ lib.optional skwdOn skwd;
    text = ''
      pick() { # $1 = pool, $2 = link, $3 = fallback, $4 = "boot" to honour the pin; prints the choice
        local files=() f chosen
        # The PIN is `.pinned` inside the pool: a dotfile, so the `*` below never draws it.
        if [ "''${4:-}" = boot ] && [ -f "$1/.pinned" ]; then
          chosen="$(readlink -f "$1/.pinned")"
          ln -sfn "$chosen" "$2"
          printf '%s' "$chosen"
          return 0
        fi
        for f in "$1"/*; do
          # Images only: a pool can hold other files, and a non-image is a black screen.
          case "''${f,,}" in
            *.jpg | *.jpeg | *.png | *.webp) if [ -f "$f" ]; then files+=("$f"); fi ;;
          esac
        done
        chosen="$3"
        if [ ''${#files[@]} -gt 0 ]; then chosen="''${files[RANDOM % ''${#files[@]}]}"; fi
        ln -sfn "$chosen" "$2"
        printf '%s' "$chosen"
      }

      clip() { # $1 = landscape | portrait; prints a random video of that orientation, or nothing
        local clips=()
        mapfile -d "" clips < <(find ${animated} -path "*/$1/*" -type f \
          \( -iname '*.mp4' -o -iname '*.webm' -o -iname '*.mkv' \) -print0 2>/dev/null)
        if [ ''${#clips[@]} -gt 0 ]; then printf '%s' "''${clips[RANDOM % ''${#clips[@]}]}"; fi
      }

      shownOn() { # $1 = connector; what Skwd-wall reports on it, out of $now
        jq -r --arg m "$1" 'first(.outputs[]? | select(.name == $m or .target == $m) | .path) // empty' <<<"$now"
      }

      apply() { # $1 = monitor, $2 = image
        if [ "$backend" = skwd ]; then
          skwd-helm apply "$2" --output "$1" >/dev/null 2>&1 || true
        else
          hyprctl hyprpaper preload "$2" >/dev/null 2>&1 || true
          hyprctl hyprpaper wallpaper "$1,$2" >/dev/null 2>&1 || true
        fi
      }

      # 1 is the MAIN panel and 2 the standing one, the same numbering my.monitors uses.
      # No argument is the BOOT path: the pinned image if there is one, a draw otherwise. 1, 2 and
      # both always draw; `pin` freezes whatever is on screen now as the boot choice.
      target="''${1:-boot}"
      case "$target" in
        boot | 1 | 2 | both) ;;
        adopt)
          # A screen Skwd-wall left EMPTY (its first start) gets the boot pick, pin or draw; one it
          # restored is left alone. The pause lets its own restore, run as the socket opens, land.
          if ! command -v skwd-helm >/dev/null; then exit 0; fi
          for _ in $(seq 30); do
            if skwd-helm current >/dev/null 2>&1; then break; fi
            sleep 0.5
          done
          sleep 2
          now=$(skwd-helm current --json 2>/dev/null) || exit 0
          mkdir -p ${linkDir} ${poolWide} ${poolTall}
          if [ -z "$(shownOn "${osConfig.my.monitors.primary}")" ]; then
            wide=$(clip landscape)
            if [ -z "$wide" ]; then wide=$(pick ${poolWide} ${linkWide} ${fallbackWide} boot); fi
            skwd-helm apply "$wide" --output "${osConfig.my.monitors.primary}" >/dev/null 2>&1 || true
          fi
          if [ -z "$(shownOn "${osConfig.my.monitors.secondary}")" ]; then
            tall=$(clip portrait)
            if [ -z "$tall" ]; then tall=$(pick ${poolTall} ${linkTall} ${fallbackTall} boot); fi
            skwd-helm apply "$tall" --output "${osConfig.my.monitors.secondary}" >/dev/null 2>&1 || true
          fi
          exit 0
          ;;
        pin)
          ln -sfn "$(readlink -f ${linkWide})" ${poolWide}/.pinned
          ln -sfn "$(readlink -f ${linkTall})" ${poolTall}/.pinned
          printf 'pinned: %s\n        %s\n' "$(readlink ${poolWide}/.pinned)" "$(readlink ${poolTall}/.pinned)"
          exit 0
          ;;
        *)
          echo "usage: wallpaper-shuffle [1|2|both|pin|adopt]  (1 = main, 2 = standing, none = boot)" >&2
          exit 2
          ;;
      esac
      mode=draw
      if [ "$target" = boot ]; then mode=boot; fi

      mkdir -p ${linkDir} ${poolWide} ${poolTall}

      # Every branch below is an `if` and never `[ x ] && y` (set -e). The BOOT path never draws
      # on Skwd-wall: its choice, the GUI's, is state a switch must not overwrite.
      live=no
      backend=hyprpaper
      if hyprctl hyprpaper listactive >/dev/null 2>&1; then
        live=yes
      elif [ "$mode" = draw ] && command -v skwd-helm >/dev/null && skwd-helm current >/dev/null 2>&1; then
        live=yes
        backend=skwd
      fi

      # Skwd-wall draws VIDEOS only; the photos are hyprpaper's, the fallback that cannot play one.
      wide=""
      tall=""
      if [ "$backend" = skwd ]; then
        wide=$(clip landscape)
        tall=$(clip portrait)
      fi

      if [ "$target" != 2 ]; then
        if [ -z "$wide" ]; then wide=$(pick ${poolWide} ${linkWide} ${fallbackWide} "$mode"); fi
        if [ "$live" = yes ]; then apply "${osConfig.my.monitors.primary}" "$wide"; fi
      fi
      if [ "$target" != 1 ]; then
        if [ -z "$tall" ]; then tall=$(pick ${poolTall} ${linkTall} ${fallbackTall} "$mode"); fi
        if [ "$live" = yes ]; then apply "${osConfig.my.monitors.secondary}" "$tall"; fi
      fi
      if [ "$backend" = hyprpaper ] && [ "$live" = yes ]; then hyprctl hyprpaper unload unused >/dev/null 2>&1 || true; fi
    '';
  };

  # One `wallpaper { }` category per monitor, which is the format 0.8.x understands.
  wallpaperFor = monitor: path: ''
    wallpaper {
      monitor = ${monitor}
      path = ${path}
    }
  '';
in
{
  options.my.wallpaper.skwd = lib.mkOption {
    type = lib.types.nullOr lib.types.package;
    default = null;
    description = "Skwd-wall's suite when it draws the wallpaper; null leaves hyprpaper as the only backend.";
  };

  options.my.wallpaper.animated = lib.mkOption {
    type = lib.types.str;
    default = "${config.home.homeDirectory}/Pictures/wallpapers/animated";
    description = "The video collections Skwd-wall draws from, sorted into landscape/ and portrait/ folders.";
  };

  # The pools as options: the lock screen draws its main monitor's photo from the wide one too.
  options.my.wallpaper.pools = {
    wide = lib.mkOption {
      type = lib.types.str;
      default = "${config.home.homeDirectory}/Pictures/wallpapers/wide";
      description = "The landscape photos for the main monitor.";
    };
    tall = lib.mkOption {
      type = lib.types.str;
      default = "${config.home.homeDirectory}/Pictures/wallpapers/tall";
      description = "The portrait photos for the standing monitor.";
    };
  };

  config = {
    services.hyprpaper.enable = true; # only the service/package; the config's content comes below

    home.packages = [ shuffle ]; # `wallpaper-shuffle` by hand, for a new photo without a rebuild

    xdg.configFile."hypr/hyprpaper.conf".text = ''
      splash = false
      ${wallpaperFor osConfig.my.monitors.primary linkWide}
      ${wallpaperFor osConfig.my.monitors.secondary linkTall}
    '';

    # The links have to exist BEFORE hyprpaper reads the config, both on a switch and on every start.
    home.activation.wallpaperShuffle = lib.mkIf (!skwdOn) (
      lib.hm.dag.entryAfter [ "writeBoundary" ] ''
        run ${shuffle}/bin/wallpaper-shuffle
      ''
    );
    systemd.user.services.hyprpaper = {
      Service.ExecStartPre = "-${shuffle}/bin/wallpaper-shuffle";
      # Under Skwd-wall hyprpaper is the FALLBACK: installed and configured, started only by hand.
      Install.WantedBy = lib.mkIf skwdOn (lib.mkForce [ ]);
    };

    # Skwd-wall's first start has nothing to restore: a screen it leaves empty gets the boot pick.
    systemd.user.services.skwd-walld = lib.mkIf skwdOn {
      Service.ExecStartPost = "-${shuffle}/bin/wallpaper-shuffle adopt";
    };
  };
}
