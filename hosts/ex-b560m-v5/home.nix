# The part of my home that only THIS desk has: its two DDC panels, its mouse, the autologin keyring
# and lock, its games, the apps only it uses, its VPN's mounts and its weekly drill: docs/decisions/0018-a-shared-laptop.md
{ ... }:

{
  home-manager.users.v1cferr = {
    imports = [
      ./games.nix # the games on its Windows disk, their saves, Hydra's executables and the Battle.net entries
      ../../modules/home/apps/antigravity-ide.nix # Antigravity IDE: Google's agent-first editor, the official tarball at its latest
      ../../modules/home/apps/bisq2.nix # Bisq 2: P2P buying, opened by hand
      ../../modules/home/apps/czkawka.nix # Czkawka: duplicates, empty folders and other disposable files
      ../../modules/home/desktop/backlight.nix # DDC/CI: both panels held at one declared brightness and white point
      ../../modules/home/desktop/keyring.nix # the TPM-sealed password oo7 unlocks the "Login" keyring with (autologin)
      ../../modules/home/desktop/pamixer.nix # the volume from a terminal; no bind calls it
      ../../modules/home/desktop/skwd-wall.nix # live wallpapers plus their gallery; hyprpaper stays as the fallback
      ../../modules/home/desktop/lockscreen # the session lock plus hypridle: this desk logs in by itself, so the lock IS its login
      ../../modules/home/services/fai-workstation-mount.nix # ~/FAI-workstation = SFTP to the FAI workstation (rclone plus cache), under the VPN
      ../../modules/home/services/razer-dpi.nix # the OSD for the Razer mouse's onboard DPI button (it polls hidraw)
      ../../modules/home/services/zap-bridge.nix # the WhatsApp group bridge for my Orca bot, 24/7 thanks to linger
      ../../modules/home/services/zapfast-watch.nix # ZapFast open at login, and a push when its archive goes stale
      ../../modules/home/services/vm-boot-drill.nix # the weekly drill: it rebuilds the VM boot test and only speaks on failure
    ];
  };
}
