# `vault-approve`: the vault card's second way out, a tap on the watch through ntfy. Vault.qml runs
# it beside the password field: docs/notes/desktop/vault.md
{ pkgs, ... }:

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
