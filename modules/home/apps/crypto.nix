# CRYPTO: Stack Wallet (self-custody), launched by hand, no service or port. Bisq 2 is ./bisq2.nix.
# Threat model, backups, why each Tor is the app's own, the first purchase: docs/notes/apps/crypto.md
{ pkgs, ... }:

{
  home.packages = [
    pkgs.stack-wallet # ./pkgs: the official AppImage, pinned to the sha256 upstream publishes
  ];
}
