# `vault-approve`: the vault card's second way out, a tap on the watch through ntfy. Vault.qml runs
# it beside the password field: docs/notes/desktop/vault.md
{ osConfig, pkgs, ... }:

let
  inherit (pkgs)
    coreutils
    curl
    jq
    util-linux
    writeShellApplication
    ;
in
{
  # The card's mode, from the system (my.vault.localUnlock); fingerprint when that PAM service exists.
  home.file.".config/theme/vault.json".text = builtins.toJSON {
    localUnlock = osConfig.my.vault.localUnlock;
    fingerprint = osConfig.security.pam.services ? quickshell-vault-fprint;
  };

  home.packages = [
    (writeShellApplication {
      name = "vault-approve";
      runtimeInputs = [
        coreutils
        curl
        jq
        util-linux # logger
      ];
      text = builtins.readFile ./scripts/vault-approve.sh;
    })
  ];
}
