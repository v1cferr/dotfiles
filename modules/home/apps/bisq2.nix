# BISQ 2: P2P buying, launched by hand, no service or port. A host I trade from imports this.
# Threat model, backups, why its Tor is its own, the first purchase: docs/notes/apps/crypto.md
{ pkgs, ... }:

let
  inherit (pkgs.unstable) bisq2; # nixpkgs verifies upstream's GPG signature; stable lags 3 releases behind
in
{
  home.packages = [ bisq2 ];
}
