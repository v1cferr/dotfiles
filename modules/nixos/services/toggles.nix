# THE INTERFACE of the optional services: the list of keys that EXIST. The value is each host's
# decision, in hosts/<host>/services.nix. Why centralized: docs/notes/services/service-toggles.md
{ lib, ... }:

{
  options.my.services = lib.genAttrs [
    "caddy"
    "tunnel"
    "ci-webhook"
    "jellyfin"
    "llama-swap"
    "hermes"
    "searxng"
    "opencommerce"
    "opencommerce-remote"
    "mcp-page"
    "duo"
    "grad-radar"
    "credit-radar"
    "sunshine"
    "qbittorrent"
    "tor"
    "restic"
    "btrbk"
    "dropbox"
    "drive-mount"
    "phone-sync"
    "discord-rpc"
    "basic-memory"
    "context-sync"
    "libvirt"
    "cockpit"
    "beszel"
    "home-assistant"
    "hub-fai-sync"
  ] (n: lib.mkEnableOption n);
}
