# THIS DESK's games beyond WoW: the ones on its Windows disk, their saves, Hydra's executables and
# the Battle.net entries. Mechanism: modules/home/apps/{games-disk,umu-games,hydralauncher}.nix
{
  config,
  lib,
  osConfig,
  pkgs,
  ...
}:

let
  inherit (pkgs) writeShellApplication;
  inherit (config.lib) games;
  inherit (config.my.games) root;

  home = config.home.homeDirectory;
  # Saves pulled OUT of the Wine prefixes, which the backup skips, into a folder it keeps; each game
  # links its save folder back where it writes. docs/notes/boot-and-storage/games-disk.md
  saves = "${home}/.local/share/game-saves";
  hydraPrefix = id: ".config/hydralauncher/wine-prefixes/${id}/drive_c/users";

  # Reuse Steam's system FHS: native Godot needs its X11 libraries and fonts. Tested 28/12/2026.
  slayTheSpire2 = writeShellApplication {
    name = "slay-the-spire-2";
    runtimeInputs = [ osConfig.programs.steam.package.run ];
    text = ''
      cd "${home}/Games/Hydra/Slay the Spire 2/game" || exit 1
      exec steam-run ./SlayTheSpire2 --rendering-driver opengl3 "$@"
    '';
  };
in
{
  # Horizon (Minecraft Java in Rust): Vulkan on the Arc B580. Why only here: docs/notes/apps/horizon.md
  my.games.horizon.enable = true;

  # SSOT (rule 11): with games-disk.nix's WoW link, this list is the ONLY place that says which
  # game already moved. The key is where the LAUNCHER looks and must not change, because the two
  # systems do not share a Battle.net config, only the files. Relocating the game inside
  # Battle.net would buy nothing and cost a "locate the install" round through the UI.
  my.games.linked = {
    # COPIED on 03/09, not deduplicated, and checked file by file (path and size) after the rsync.
    #
    # COMPETITIVE GAMES ARE NOT LISTED HERE: they belong on the NVMe, because this DRAM-less SATA
    # disk stuttered Overwatch mid-match. Why: docs/notes/boot-and-storage/games-disk.md
    "Games/prefixes/battlenet/drive_c/Program Files (x86)/Hearthstone" = "Hearthstone";

    # COPIED on 08/10, same rsync and same path-and-size check: it and WoW (whose link is in
    # games-disk.nix) had stayed in the prefix, 86 GiB of `@home`, with no copy on the Windows
    # disk. VERIFIED: 2214 and 500 files, zero mismatches.
    "Games/prefixes/battlenet/drive_c/Program Files (x86)/Warcraft III" = "Warcraft III";

    # The first STEAM game here, COPIED on 08/10: Steam installed it into the only library it
    # knows, `@home`, on 06/10. The game folder alone; `compatdata` (the Proton prefix) stays on
    # btrfs, since a Wine prefix does not survive on NTFS.
    ".local/share/Steam/steamapps/common/Baldurs Gate 3" = "Baldurs Gate 3";

    # COPIED on 24/10, the same trap as BG3: Steam put it into `@home` on 14/10. VERIFIED by path
    # and size: 1278 files, 83.4 GiB, zero mismatches.
    ".local/share/Steam/steamapps/common/AION2" = "AION2";
  };

  # Hydra runs Windows games through Proton and native ones directly; these paths stay pinned by
  # the launch sync. The ids are the ones in each game's Hydra URL.
  my.games.hydra.executables = {
    "steam:2868840" = lib.getExe slayTheSpire2;
    # The ZeiRexa repack Hydra downloaded (06/12/2026), not the older copy on the Windows disk.
    "steam:949230" = "${home}/Games/Hydra/Cities.Skylines.II.v1.7.0.f1.ZeiRexaGames.com/Cities2.exe";
    # `binaries/` and NOT `launcher/dowser.exe`: the Paradox launcher is what the repack replaced
    # a Steam login with, and going straight to the exe skips a login that cannot succeed.
    "steam:529340" = "${root}/Victoria 3/binaries/victoria3.exe";
    # Moved out of its old prefix onto the Windows disk on 06/12/2026 (4.3 GiB, BepInEx included).
    "steam:892970" = "${root}/Valheim/valheim.exe";
  };

  # SAVES ARE NOT UNDER `root`, which is why they need their own attrset. Each maps the folder a
  # game writes inside its prefix to the copy that lives outside it.
  my.games.saves = {
    # Cities: Skylines II, IRREPLACEABLE (a repack, so no Steam cloud): the 20 saves from its old
    # prefix plus the first ones made under Hydra, 44 files, merged on 06/12/2026.
    "${hydraPrefix "949230"}/steamuser/AppData/LocalLow/Colossal Order/Cities Skylines II/Saves" =
      "${saves}/cities-skylines-ii";

    # Valheim keeps its characters and worlds where the repack's OnlineFix emulator and its Steam
    # emulator write, plus Unity's own folder (settings, local worlds).
    "${hydraPrefix "892970"}/steamuser/AppData/LocalLow/IronGate/Valheim" = "${saves}/valheim/irongate";
    "${hydraPrefix "892970"}/Public/Documents/OnlineFix/892970" = "${saves}/valheim/onlinefix";
    "${hydraPrefix "892970"}/Public/Documents/Steam/RUNE/892970" = "${saves}/valheim/rune";

    # Victoria 3: `save games` ALONE, onto the Windows install's OneDrive, so both systems share
    # it. Left out on purpose: `shadercache` (built against DX11 there, DXVK here),
    # `pdx_settings.json` (the other system's resolution and adapter), and the logs. The cost is
    # the Continue button, which reads `continue_game.json`: the save loads from the menu.
    "${hydraPrefix "529340"}/steamuser/Documents/Paradox Interactive/Victoria 3/save games" =
      "/mnt/windows/Users/vfla1/OneDrive/Documentos/Paradox Interactive/Victoria 3/save games";
  };

  # Through Battle.net, in its umu prefix. Where each argument comes from: docs/notes/apps/umu-games.md
  my.games.wine.apps = {
    # Through Battle.net and NOT its own launcher, which is the route already proven here.
    "Hearthstone" = games.inPrefix "battlenet" "Program Files (x86)/Battle.net/Battle.net.exe" // {
      arguments = [
        "--exec=launch WTCG"
        "--no-proxy-server"
        "--disable-features=CriticalClientHint"
        "--enable-features=UserAgentClientHint"
      ];
      icon = (games.inGame "Hearthstone" "Hearthstone.exe").path; # not Battle.net's
    };

    # Battle.net's own shim, with the product code from its .lnk. If it fails under Wine, the
    # fallback is Hearthstone's route with the product code, written down in the notes.
    "Warcraft III" = games.inGame "Warcraft III" "Warcraft III Launcher.exe" // {
      arguments = [ "--productcode=w3" ];
    };
  };
}
