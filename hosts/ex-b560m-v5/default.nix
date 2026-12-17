# Host ex-b560m-v5: an ASUS EX-B560M-V5 board, the daily driver, running off the Kingston KC3000.
# Identity and composition; the shared config is ../../modules/nixos, the hardware ./hardware.nix.
{ ... }:

{
  imports = [
    ./disko.nix # disko generates the Kingston's fileSystems (btrfs plus subvolumes)
    ./services.nix # THE PANEL: which optional services this machine turns on (my.services.*)
    ./hardware.nix # THIS machine's hardware: kernel modules, microcode, extra disks, monitors, devices
    ./bios-aspm.nix # `bios-aspm`: the ASPM bytes this BIOS hides from its menus (an exception, see the guide)
    ./roles.nix # the ROLES this desk plays beyond a plain workstation (remote access, gateway, games)
    ./home.nix # the part of my home only this desk has (DDC panels, the Razer, the keyring, the mounts)
  ];

  networking.hostName = "ex-b560m-v5";

  # The router this machine manages (router-sync, `ssh router`): its facts live in its own folder.
  my.router = import ../cudy-wr3000;

  # Perceptible Glass on this desk: the plugin is built for this host's Hyprland. How to turn it
  # back off, including from a TTY: docs/notes/desktop/hyprglass.md
  home-manager.users.v1cferr.my.hypr.hyprglass.enable = true;
  # The glass profile on this desk: liquid (Liquid Glass on the shell) over the perceptible default.
  # "clear-gradient" was the one before; every value it changes: docs/notes/desktop/theme.md
  home-manager.users.v1cferr.my.theme.glass = "liquid";

  # The Windows ESP on the SanDisk, by GPT PARTUUID (stable across ports, unlike /dev/sdX). Read
  # with `lsblk -o NAME,PARTUUID`; Limine chainloads its bootmgfw.efi from there.
  my.boot.windows.efiPartUuid = "8f36a7a5-a54c-4c78-9d3d-1202514df9be";
  # The macOS USB stick's ESP (OpenCore), same idea; written from the macos-kvm-lab image.
  my.boot.macos.efiPartUuid = "31ced671-a398-457a-9995-716ef8fe2009";

  # The Plymouth splash (docs/notes/boot-and-storage/splash.md). The way back is the previous
  # generation in the boot menu, or deleting this line and `nh os boot`.
  my.boot.splash.enable = true;

  # Fixed at the 1st install: NEVER change it afterwards. The same value as the old host because
  # it is the same release; the stateVersion follows the installation, not the disk.
  system.stateVersion = "26.05";
}
