# FAXINA: cleans the system and shows what the Nix store holds, asking before it deletes anything.
# No note: flake.nix says why it comes from my fork.
{ inputs, pkgs, ... }:

{
  home.packages = [ inputs.faxina.packages.${pkgs.stdenv.hostPlatform.system}.default ];
}
