# The laptop's own sops file: only the R2 read key, decrypted with its SSH host key.
# Why a second file and not the desk's: docs/decisions/0018-a-shared-laptop.md
{ lib, ... }:

let
  file = ../../secrets/t480s.yaml;
in
{
  # Inert until `nix-cache-share` has written the file, so the build never breaks on its absence.
  config = lib.mkIf (builtins.pathExists file) {
    sops.defaultSopsFile = file;
    # The host key the install already made: nothing new to carry or to back up.
    sops.age.sshKeyPaths = [ "/etc/ssh/ssh_host_ed25519_key" ];
    # Declaring them is what turns modules/nixos/core/nix-cache on here.
    sops.secrets.nix_cache_r2_read_key_id = { };
    sops.secrets.nix_cache_r2_read_secret = { };
  };
}
