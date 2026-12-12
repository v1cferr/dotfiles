# THE SYSTEM: the config COMMON to every host, by CATEGORY. What is per-machine (hostname, disks,
# stateVersion, its ROLES) lives in hosts/<host>/. A new category = a folder plus 1 line here.
{ ... }:

{
  imports = [
    ./core # Nix/flakes, boot, users, secrets, locale
    ./hardware # CPU/microcode, the GPU (Arc B580), audio (PipeWire), fonts
    ./network # NetworkManager, the domain/subnet/ingress interfaces, the tunnel, Tor
    ./desktop # Hyprland, xkb, the portal (dark mode), the oo7 keyring
    ./services # snapshots (btrbk), hooks (Claude Code), media (Jellyfin/qBit), AI (llama-swap, Hermes, duo)
    ./packages.nix # environment.systemPackages (system apps/tools)
  ];
}
