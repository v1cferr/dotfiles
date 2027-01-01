# HYDRA LAUNCHER, the user side (the package is pkgs/hydralauncher/package.nix, always upstream's latest):
# the download sources and folder DECLARED, synced into its LevelDB at each launch. Why: docs/notes/apps/hydralauncher.md
{
  config,
  lib,
  pkgs,
  ...
}:

let
  # Rule 19: everything this module reaches for, named once.
  inherit (pkgs)
    bubblewrap
    hydralauncher
    libnotify
    makeWrapper
    python3Packages
    symlinkJoin
    writeShellApplication
    writers
    ;
  # Layer 2, the same umu `game` uses (apps/umu-games.nix): the Proton stack follows unstable.
  inherit (pkgs.unstable) umu-launcher;

  # Proton-GE, where Hydra scans for runners (the link lives in apps/umu-games.nix): the global
  # default, and the runner hydra-offline installs with.
  geProton = config.my.games.proton;

  # Where the repacks land, relative to $HOME: a subvolume below, and the app's download folder.
  downloads = "Games/Hydra";

  # The sources: the library.hydra.wiki catalog query (NSFW always dropped), minus `exclude`, plus
  # loose URLs. A source the catalog stops listing as Trusted leaves on the next launch, like one
  # removed here. A few preferences are pinned too: a download folder changed in the app would land
  # outside the subvolume.
  declared = writers.writeJSON "hydralauncher-declared.json" {
    catalog = "https://api.hydralibrary.com/sources?limit=100&status=Trusted";
    # Still Trusted in the catalog but DEAD in the app since 01/11/2026, and named in a June 2026
    # stealer report: only re-added on every launch to list nothing.
    exclude = [ "https://hydralinks.cloud/sources/dodi.json" ];
    # Safe For Use in the catalog: native Linux builds only, so games that skip Proton entirely.
    extra = [ "https://wkeynhk.online/rutrackerlinux.json" ];
    # Pinned keys of its `userPreferences`, what the settings page writes; the rest stays the app's.
    preferences = {
      downloadsPath = "${config.home.homeDirectory}/${downloads}";
      # GameMode (the performance hold plus game-fence, nixos/gaming/steam.nix) and the MangoHud
      # overlay (apps/mangohud.nix) on every game; a game's own toggle can only add, not opt out.
      autoRunGamemode = true;
      autoRunMangohud = true;
      # The global runner: the unversioned GE link below.
      defaultProtonPath = geProton;
      # One root for every prefix, the 4.x one: the subvolume, the backup and the save links know it.
      defaultWinePrefixPath = prefixes;
      # On Wayland a window closed to the tray never comes back (hydralauncher/hydra#3429).
      preferQuitInsteadOfHiding = true;
    };
    # Each declared game's executable, pinned in its library entry (a host's own list).
    executables = config.my.games.hydra.executables;
  };

  syncPy = writers.writePython3Bin "hydralauncher-sync" {
    libraries = [ python3Packages.plyvel ];
    flakeIgnore = [ "E501" ]; # the repo's line length is 100, not flake8's 79
  } (builtins.readFile ./hydralauncher/sync.py);

  # The same sync with its two arguments baked in, so a hand run (app closed) shows what failed.
  sync = writeShellApplication {
    name = "hydralauncher-sync";
    text = ''
      exec ${lib.getExe syncPy} ${declared} "${state}/hydra-db" "${legacy}/hydra-db"
    '';
  };

  # Each library game's icon, cached where the bar looks it up (quickshell/data/GameIcons.qml).
  icons = writers.writePython3Bin "hydralauncher-icons" {
    libraries = [
      python3Packages.pillow
      python3Packages.plyvel
    ];
    flakeIgnore = [ "E501" ]; # as above
  } (builtins.readFile ./hydralauncher/icons.py);

  # Hydra 5's own folder, and the one 4.x left: 5 copies its data on the first start, never writes it.
  state = "${config.xdg.configHome}/hydralauncher-native";
  legacy = "${config.xdg.configHome}/hydralauncher";

  # Where Hydra keeps one Wine prefix per game, named after the game's Steam id.
  prefixes = "${legacy}/wine-prefixes";

  # A repack's installer with NO network: the June 2026 stealer campaign rode on repack installers,
  # and Hydra's own install step runs them online with no hook to wrap. The prefix is prepared
  # online first (umu's runtime download plus wineboot, Proton's code only); then the installer
  # runs in a netns of its own. Hydra launches the result from the same prefix afterwards.
  offline = writeShellApplication {
    name = "hydra-offline";
    runtimeInputs = [
      bubblewrap
      umu-launcher
    ];
    text = ''
      if [ $# -lt 2 ]; then
        echo "usage: hydra-offline <installer.exe> <steam-id> [installer args...]" >&2
        echo "  installs into ${prefixes}/<steam-id>, the prefix Hydra uses for that game" >&2
        exit 2
      fi
      installer=$(realpath "$1") id=$2
      shift 2

      export WINEPREFIX="${prefixes}/$id" GAMEID="umu-$id" PROTONPATH="${geProton}"
      export WINEDEBUG=-all DXVK_LOG_LEVEL=none VKD3D_DEBUG=none
      mkdir -p "$WINEPREFIX"

      echo "hydra-offline: preparing $WINEPREFIX (online, Proton only)"
      umu-run wineboot -u

      echo "hydra-offline: running $(basename "$installer") with no network"
      UMU_RUNTIME_UPDATE=0 exec bwrap --dev-bind / / --unshare-net --die-with-parent -- \
        umu-run "$installer" "$@"
    '';
  };

  # The desktop entry's `Exec=hydralauncher` is PATH-relative, so wrapping the binary covers the
  # launcher and the hydralauncher:// callback alike. A failed sync warns and never blocks the app.
  hydra = symlinkJoin {
    name = "hydralauncher-synced";
    paths = [ hydralauncher ];
    nativeBuildInputs = [ makeWrapper ];
    # The app hard-codes PROTON_LOG=1 on every game, which turns on Wine's +unwind trace: 26 MiB/s
    # into ~/steam-<id>.log under Cyberpunk. Proton only `setdefault`s the channels, so these win.
    # Mesa's shader cache caps at ~1 GiB and umu never gets Steam's raised cap: DX12 games evict
    # their pipelines and recompile them, the stutter and the black first launch.
    postBuild = ''
      wrapProgram $out/bin/hydralauncher \
        --set-default WINEDEBUG -all \
        --set-default DXVK_LOG_LEVEL none \
        --set-default VKD3D_DEBUG none \
        --set-default PROTON_LOG_DIR "${state}/logs" \
        --set-default MESA_SHADER_CACHE_MAX_SIZE 10G \
        --run '${lib.getExe sync} ||
        ${libnotify}/bin/notify-send -a Hydra Hydra "Settings not synced: run hydralauncher-sync"'
    '';
  };
in
{
  options.my.games.hydra.executables = lib.mkOption {
    type = lib.types.attrsOf lib.types.str;
    default = { };
    example = {
      "steam:892970" = "/mnt/windows/Games/Valheim/valheim.exe";
    };
    description = ''
      A library entry (`<shop>:<id>`, the id in the game's Hydra URL) mapped to the executable
      Hydra runs: a Windows .exe through Proton, or a native binary or wrapper directly.
      The game must already be in the library; the sync pins the path at each launch.
    '';
  };

  config = {
    home.packages = [
      hydra # ./pkgs: the official AppImage, pinned to the sha512 upstream publishes, plus the sync
      sync # `hydralauncher-sync`: the same sync by hand, with the app closed
      offline # `hydra-offline`: a repack's installer into the game's prefix, with no network
    ];

    # The games churn and weigh tens of GiB, so neither the hourly @home snapshots nor the backup keep
    # them: the per-game Wine prefixes (the installed games), the downloads folder set in the app, and
    # umu's Steam Runtime, which it updates in place on its own.
    my.disk.subvolumes = [
      ".config/hydralauncher/wine-prefixes"
      ".local/share/umu"
      downloads
    ];

    # Hydra rewrites this file whenever a game starts: a game added a minute ago gets its icon then.
    systemd.user.paths.hydralauncher-icons = {
      Unit.Description = "Watches for a game started by Hydra";
      Path.PathChanged = "${state}/overlay-sessions.json";
      Install.WantedBy = [ "default.target" ];
    };
    systemd.user.services.hydralauncher-icons = {
      Unit.Description = "Caches the icons of Hydra's library for the bar";
      Service = {
        Type = "oneshot";
        ExecStart = "${lib.getExe icons} ${state}/hydra-db ${config.xdg.cacheHome}/hydralauncher-icons";
      };
      Install.WantedBy = [ "default.target" ]; # and once at login, for the library as it stands
    };

    # Merges with the associations from xdg.nix and media.nix. The login comes back through it.
    xdg.mimeApps.defaultApplications."x-scheme-handler/hydralauncher" = "hydra-neo.desktop";
  };
}
