# FAXINA: cleans the system and shows what the Nix store holds, asking before it deletes anything.
# No note: the package is the official flake's, and flake.nix says why it is an input.
{ inputs, pkgs, ... }:

{
  home.packages = [ inputs.faxina.packages.${pkgs.stdenv.hostPlatform.system}.default ];
}
