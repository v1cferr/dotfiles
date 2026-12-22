# DESKTOP: Hyprland on Wayland; the greeter is the host's choice. In a Wayland session the keyboard
# and the monitors are HYPRLAND config, not the system's xkb: docs/notes/desktop/desktop.md
{
  config,
  pkgs,
  lib,
  ...
}:

let
  inherit (pkgs)
    xterm
    pam
    writeShellApplication
    bitwarden-cli
    jq
    sops
    ;
  inherit (pkgs.kdePackages) xdg-desktop-portal-kde;
  # The app vault's own password (NOT the login one): pam_exec hands the typed password on stdin,
  # NUL-terminated, and this compares it with the sops secret. No secret yet means no unlock.
  vaultCheck = writeShellApplication {
    name = "vault-check";
    text = ''
      secret=/run/secrets/vault_password
      [ -r "$secret" ] || exit 1
      IFS= read -r -d "" typed || true
      expected="$(< "$secret")"
      [ -n "$expected" ] && [ "$typed" = "$expected" ]
    '';
  };
  # `vault-passwd`: sets or changes that password (Bitwarden, sync-secrets, switch) in one go.
  vaultPasswd = writeShellApplication {
    name = "vault-passwd";
    runtimeInputs = [
      bitwarden-cli
      jq
      sops # sync-secrets wants it on PATH, outside the devShell too
    ];
    text = builtins.readFile ./scripts/vault-passwd.sh; # bash in its own file = shellcheck at build time
  };
in
{
  # Read by the vault card (modules/home/desktop/quickshell/vault/approve.nix writes it for Quickshell).
  options.my.vault.localUnlock = lib.mkEnableOption "releasing the app vault with the LOGIN password (or a finger) on this machine, with no phone/watch approval: for a host that has neither the vault password nor ntfy (docs/notes/desktop/vault.md)";

  config = {
    services.xserver.enable = true; # the X server an X11 greeter needs, plus Xwayland
    # xserver installs xterm by default. kitty is the terminal, and Dolphin's KIO fallback that used
    # to land on xterm is pinned to kitty (docs/notes/apps/dolphin.md).
    services.xserver.excludePackages = [ xterm ];
    # Unstable ON PURPOSE: the compositor tracks the latest RELEASE (not upstream main); a release
    # freezes it (26.05 sat on 0.55.4, which broke misc.vrr = 2). The portal follows it.
    programs.hyprland = {
      enable = true;
      package = pkgs.unstable.hyprland;
      portalPackage = pkgs.unstable.xdg-desktop-portal-hyprland;
    };

    services.displayManager.defaultSession = "hyprland";
    # Electron/Chromium apps run natively on Wayland instead of Xwayland.
    environment.sessionVariables.NIXOS_OZONE_WL = "1";

    # THE PORTALS. gtk serves org.freedesktop.appearance (dark mode in Electron); wlr implements
    # Screenshot, which portal-hyprland declares and then refuses; kde draws the open/save dialog
    # (gtk's hung on 12/12/2026). See docs/notes/desktop/desktop.md
    xdg.portal.extraPortals = [
      pkgs.xdg-desktop-portal-gtk
      pkgs.xdg-desktop-portal-wlr
      xdg-desktop-portal-kde
    ];
    # Explicit routing: Screenshot to wlr, FileChooser to kde, and the rest follows the default.
    xdg.portal.config.common = {
      default = [
        "hyprland"
        "gtk"
      ];
      "org.freedesktop.impl.portal.Screenshot" = [ "wlr" ];
      "org.freedesktop.impl.portal.FileChooser" = [ "kde" ];
    };

    # hyprlock's PAM. WITHOUT this it does not unlock and it LOCKS YOU OUT. The package and config
    # are the user's (modules/home/desktop/lockscreen/default.nix); {} inherits the default login stack.
    security.pam.services.hyprlock = { };
    # The QML lock's PAM (quickshell/lock/Auth.qml); hyprlock above stays as its fallback.
    security.pam.services.quickshell-lock = { };
    # The app vault's card (quickshell/vault/VaultPrompt.qml): its own password, from Bitwarden through
    # sops (vault_password). docs/notes/desktop/vault.md
    environment.systemPackages = [ vaultPasswd ];
    # localUnlock: the login stack instead (pam_unix, the account's own password).
    security.pam.services.quickshell-vault =
      if config.my.vault.localUnlock then
        { }
      else
        {
          text = ''
            auth    required ${pam}/lib/security/pam_exec.so expose_authtok quiet ${lib.getExe vaultCheck}
            account required ${pam}/lib/security/pam_permit.so
          '';
        };
  };
}
