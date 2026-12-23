# What THIS laptop needs to play: the system's gaming stack, 32-bit graphics for Wine, a plain games
# folder in place of the desk's Windows disk, and Roblox. Only my home plays; Cesar's is untouched.
{ ... }:

{
  # GameMode with the performance profile, ntsync, Steam and Hydra. `my.gaming.buildCpus` stays
  # unset: on 4 cores the game fence would leave a build next to nothing.
  imports = [ ../../modules/nixos/gaming ];

  # Wine runs WoW's 32-bit pieces too; on the desk the Arc module sets this, here nothing did.
  hardware.graphics.enable32Bit = true;

  # Flatpak's system half (D-Bus, the launcher paths), for Sober alone: docs/decisions/0027-flatpak-for-sober.md
  services.flatpak.enable = true;
  # GNOME brings its store along with Flatpak, and a store would be a second owner of the apps.
  services.gnome.gnome-software.enable = false;
  # Flatpak turns the X11 font folder on, which rebuilds Xwayland with its path, out of every cache.
  programs.xwayland.defaultFontPath = "";

  home-manager.users.v1cferr = {
    imports = [ ../../modules/home/apps/sober.nix ]; # Roblox, in my home only

    # No Windows disk here: the WoW link and the add-on copy land in ~/Games/World of Warcraft, on
    # btrfs `@home`. Installed by copying the desk's folder: docs/guides/t480s-install.md
    my.games.root = "/home/v1cferr/Games";
  };
}
