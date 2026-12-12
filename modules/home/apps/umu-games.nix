# WINE GAMES THROUGH UMU: a Proton prefix per launcher or game under ~/Games/prefixes, started by
# `game <slug>` with the same GE-Proton Hydra uses, plus a launcher entry each. Detail: docs/notes/apps/umu-games.md
{
  config,
  lib,
  pkgs,
  ...
}:

let
  # Rule 19: what this module reaches for, named once.
  inherit (pkgs)
    coreutils
    gamemode
    gnugrep
    icoextract
    writeShellApplication
    ;
  # Layer 2 on purpose: the Wine/Proton stack moves too fast for the release (user, 06/12/2026).
  inherit (pkgs.unstable) proton-ge-bin umu-launcher;

  cfg = config.my.games.wine;
  home = config.home.homeDirectory;

  # Relative to $HOME, for my.disk.subvolumes and the my.games.linked keys.
  prefixesRel = "Games/prefixes";
  prefixDir = name: "${home}/${prefixesRel}/${name}";
  iconDir = "${config.xdg.dataHome}/icons/games";

  # The unversioned GE link (set below) that Hydra and `game` both resolve at each launch.
  geProton = "${config.xdg.dataHome}/Steam/compatibilitytools.d/GE-Proton";

  # "World of Warcraft" -> "world-of-warcraft": the launcher's argument and the entry's file name.
  slug =
    name:
    lib.concatStringsSep "-" (
      lib.filter (s: lib.isString s && s != "") (
        builtins.split "[^a-z0-9]+" (lib.toLower (lib.replaceStrings [ "'" ] [ "" ] name))
      )
    );

  # A program inside a game that games-disk.nix ALREADY links: the link's key says which prefix
  # holds it, so neither is repeated (rule 11), and a typo fails at eval.
  inGame =
    target: exe:
    let
      keys = lib.attrNames (lib.filterAttrs (_: t: t == target) config.my.games.linked);
    in
    if keys == [ ] then
      throw "my.games.wine: '${target}' is not in my.games.linked"
    else
      {
        prefix = lib.elemAt (lib.splitString "/" (lib.head keys)) 2;
        path = "${home}/${lib.head keys}/${exe}";
      };

  # A program that is NOT the game's own exe, such as a launcher, at its path inside drive_c.
  inPrefix = prefix: exe: {
    inherit prefix;
    path = "${prefixDir prefix}/drive_c/${exe}";
  };

  # The environment every umu call here starts from: quiet logs (PROTON_LOG would flood the disk),
  # and the 10 GiB shader cache Hydra's wrapper gives, so DX12 pipelines are not evicted.
  baseEnv = ''
    export PROTONPATH=${lib.escapeShellArg geProton}
    export WINEDEBUG=-all DXVK_LOG_LEVEL=none VKD3D_DEBUG=none
    export MESA_SHADER_CACHE_MAX_SIZE=10G
  '';

  exportEnv =
    env: lib.concatStrings (lib.mapAttrsToList (k: v: "export ${k}=${lib.escapeShellArg v}\n") env);

  # What `game <slug>` runs. One script with a case per entry keeps quoting out of the .desktop lines.
  launch = writeShellApplication {
    name = "game";
    runtimeInputs = [
      coreutils
      gamemode
      gnugrep
      umu-launcher
    ];
    text = ''
      prefix="" exe="" gm=0 unknown=0
      args=()
      case "''${1:-}" in
      ${lib.concatStrings (
        lib.mapAttrsToList (name: a: ''
          ${slug name})
            prefix=${lib.escapeShellArg a.prefix}
            exe=${lib.escapeShellArg a.path}
            args=(${lib.escapeShellArgs a.arguments})
            gm=${if a.gamemode then "1" else "0"}
            ${lib.optionalString a.mangohud "export MANGOHUD=1"}
            ${exportEnv cfg.prefixes.${a.prefix}.env}
            ;;
        '') cfg.apps
      )}
        *) unknown=1 ;;
      esac
      if [ "$unknown" = 1 ]; then
        echo "usage: game <program> [args...]" >&2
        echo "programs: ${lib.concatStringsSep " " (map slug (lib.attrNames cfg.apps))}" >&2
        exit 64
      fi
      shift

      dir="${home}/${prefixesRel}/$prefix"
      [ -d "$dir/drive_c" ] || { echo "game: no prefix at $dir; create it with game-install $prefix <installer.exe>" >&2; exit 1; }
      [ -e "$exe" ] || { echo "game: $exe is missing (Windows disk unmounted?)" >&2; exit 1; }

      # Orphans: processes of this prefix whose wineserver died. They hold a ghost tray icon and never
      # recover, so they go before a new session starts. A LIVE wineserver means a healthy session.
      # Proton hands Wine the prefix as <dir>/pfx/, so all three spellings count.
      server=0
      orphans=()
      for env in /proc/[0-9]*/environ; do
        grep -qzxF -e "WINEPREFIX=$dir" -e "WINEPREFIX=$dir/pfx" -e "WINEPREFIX=$dir/pfx/" "$env" 2>/dev/null || continue
        pid=''${env#/proc/}
        pid=''${pid%/environ}
        if [ "$(cat "/proc/$pid/comm" 2>/dev/null)" = wineserver ]; then server=1; else orphans+=("$pid"); fi
      done
      if [ "$server" = 0 ] && [ "''${#orphans[@]}" -gt 0 ]; then
        echo "game: killing ''${#orphans[@]} orphaned process(es) of $prefix" >&2
        kill -9 "''${orphans[@]}" 2>/dev/null || true
      fi

      ${baseEnv}
      export WINEPREFIX="$dir" GAMEID="umu-$prefix"
      # One session per prefix: a launch into a running prefix joins its container, where the
      # program's own single-instance guard can see the first one. Costs 5 s on a cold start.
      export UMU_CONTAINER_NSENTER=1
      # Games read assets relative to their own folder, as Bottles (and Windows' shortcuts) start them.
      cd "$(dirname "$exe")"
      cmd=(umu-run "$exe" "''${args[@]}" "$@")
      if [ "$gm" = 1 ]; then cmd=(gamemoderun "''${cmd[@]}"); fi
      exec "''${cmd[@]}"
    '';
  };

  # A new prefix plus an installer run inside it, online (Battle.net's setup downloads the client).
  install = writeShellApplication {
    name = "game-install";
    runtimeInputs = [
      coreutils
      umu-launcher
    ];
    text = ''
      if [ $# -lt 2 ]; then
        echo "usage: game-install <prefix> <installer.exe> [installer args...]" >&2
        echo "prefixes: ${lib.concatStringsSep " " (lib.attrNames cfg.prefixes)}" >&2
        exit 2
      fi
      prefix=$1 installer=$(realpath "$2")
      shift 2
      case "$prefix" in
      ${lib.concatStrings (
        lib.mapAttrsToList (name: p: ''
          ${lib.escapeShellArg name}) ${exportEnv p.env} ;;
        '') cfg.prefixes
      )}
        *) unknown=1 ;;
      esac
      if [ "''${unknown:-0}" = 1 ]; then
        echo "game-install: '$prefix' is not declared in my.games.wine.prefixes" >&2
        exit 64
      fi

      ${baseEnv}
      export WINEPREFIX="${home}/${prefixesRel}/$prefix" GAMEID="umu-$prefix"
      mkdir -p "$WINEPREFIX"
      echo "game-install: preparing $WINEPREFIX"
      umu-run wineboot -u
      echo "game-install: running $(basename "$installer")"
      cd "$(dirname "$installer")"
      exec umu-run "$installer" "$@"
    '';
  };

  iconOf = name: "${iconDir}/${slug name}.png";
in
{
  options.my.games = {
    proton = lib.mkOption {
      type = lib.types.str;
      readOnly = true;
      default = geProton;
      description = "The unversioned GE-Proton link every umu launcher here resolves (Hydra too).";
    };

    wine = {
      prefixes = lib.mkOption {
        default = { };
        description = "Each Proton prefix under ~/Games/prefixes, with the environment its programs need.";
        type = lib.types.attrsOf (
          lib.types.submodule {
            options.env = lib.mkOption {
              type = lib.types.attrsOf lib.types.str;
              default = { };
              description = "Variables exported for every program of this prefix (and its installer).";
            };
          }
        );
      };

      apps = lib.mkOption {
        default = { };
        description = "The name the launcher SHOWS mapped to the program `game` starts.";
        type = lib.types.attrsOf (
          lib.types.submodule {
            options = {
              prefix = lib.mkOption {
                type = lib.types.str;
                description = "The prefix (a key of my.games.wine.prefixes) that runs it.";
              };
              path = lib.mkOption {
                type = lib.types.str;
                description = "The absolute Linux path of the .exe.";
              };
              arguments = lib.mkOption {
                type = lib.types.listOf lib.types.str;
                default = [ ];
                description = "The command line, one list element per argument (no shell splitting).";
              };
              icon = lib.mkOption {
                type = lib.types.nullOr lib.types.str;
                default = null;
                description = "The .exe whose icon the entry shows, when `path` is not the game's.";
              };
              gamemode = lib.mkOption {
                type = lib.types.bool;
                default = true;
                description = "Start it under gamemoderun (the performance hold and game-fence).";
              };
              mangohud = lib.mkOption {
                type = lib.types.bool;
                default = true;
                description = "Turn the MangoHud overlay on (apps/mangohud.nix holds its config).";
              };
              windowClass = lib.mkOption {
                type = lib.types.nullOr lib.types.str;
                default = null;
                description = ''
                  The X11 class its windows carry, so the bar and the launcher match them to this
                  entry. Proton names every window of a prefix `steam_app_<prefix>`, so only ONE
                  program per prefix can claim it.
                '';
              };
            };
          }
        );
      };
    };
  };

  config = {
    assertions = lib.mapAttrsToList (name: a: {
      assertion = cfg.prefixes ? ${a.prefix};
      message = "my.games.wine.apps.\"${name}\": prefix '${a.prefix}' is not in my.games.wine.prefixes";
    }) cfg.apps;

    home.packages = [
      launch # `game <program>`: a declared program through umu-run, in its prefix
      install # `game-install <prefix> <installer.exe>`: a new prefix plus an installer in it
    ];

    # The helpers a host's own list builds its entries with (hosts/<host>/games.nix).
    lib.games = { inherit inGame inPrefix; };

    # The prefixes are installed games and churn: out of the @home snapshots, like Hydra's. The
    # backup already leaves ~/Games out (modules/nixos/services/restic.nix).
    my.disk.subvolumes = [ prefixesRel ];

    # WHAT EVERY HOST THAT PLAYS HAS: the Battle.net prefix, with the variables its bottle carried.
    my.games.wine.prefixes.battlenet.env = {
      WINE_SIMULATE_WRITECOPY = "1"; # the login page hangs without it (the community's known fix)
      WINEDLLOVERRIDES = "locationapi=d"; # the client stalls asking Windows for a location
      # The Qt parts of the client scale twice on a scaled Wayland output.
      QT_AUTO_SCREEN_SCALE_FACTOR = "0";
      QT_ENABLE_HIGHDPI_SCALING = "0";
      QT_SCALE_FACTOR = "1";
    };

    # Where each argument comes from: docs/notes/apps/umu-games.md
    my.games.wine.apps = {
      "Battle.net" = inPrefix "battlenet" "Program Files (x86)/Battle.net/Battle.net.exe" // {
        arguments = [
          "--no-proxy-server"
          "--disable-features=CriticalClientHint"
          "--enable-features=UserAgentClientHint"
          "--in-process-gpu"
        ];
        windowClass = "steam_app_battlenet";
      };

      # Battle.net's own launcher shim. WoW wrote no .lnk, so its code is the key Battle.net.config
      # gives the only installed flavour (`_forever_`).
      "World of Warcraft" = inGame "World of Warcraft" "World of Warcraft Launcher.exe" // {
        arguments = [ "--productcode=wowf" ];
        icon = (inGame "World of Warcraft" "_forever_/Wow.exe").path;
      };
    };

    # Proton-GE where Steam-style launchers scan for runners: unversioned, so a bump never strands a
    # game's choice on a dead folder name. Steam gets the same build through extraCompatPackages.
    xdg.dataFile."Steam/compatibilitytools.d/GE-Proton".source = proton-ge-bin.steamcompattool;

    # Each program in the app launcher (Vicinae).
    xdg.desktopEntries = lib.mapAttrs' (
      name: a:
      lib.nameValuePair "game-${slug name}" {
        inherit name;
        exec = "${lib.getExe launch} ${slug name}";
        icon = iconOf name;
        comment = "Launch ${name} through umu (Proton)";
        categories = [ "Game" ];
        settings = lib.optionalAttrs (a.windowClass != null) { StartupWMClass = a.windowClass; };
      }
    ) cfg.apps;

    # The entry's icon, pulled out of the exe once. BEST EFFORT: with the Windows disk unmounted the
    # entry shows a generic icon until the next rebuild.
    home.activation.wineGameIcons = lib.hm.dag.entryAfter [ "writeBoundary" ] (
      lib.concatStrings (
        lib.mapAttrsToList (name: a: ''
          exe=${lib.escapeShellArg (if a.icon != null then a.icon else a.path)}
          png=${lib.escapeShellArg (iconOf name)}
          if [ -f "$exe" ] && [ ! -s "$png" ]; then
            run ${coreutils}/bin/mkdir -p ${lib.escapeShellArg iconDir}
            run ${icoextract}/bin/exe-thumbnailer -s 256 "$exe" "$png" || run rm -f "$png"
          fi
        '') cfg.apps
      )
    );
  };
}
