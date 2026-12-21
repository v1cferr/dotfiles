# The ROLES the ex-b560m-v5 plays that another host would not: reached from outside, the house's
# gateway into the FAI VPN, always on, the vault's holder: docs/decisions/0018-a-shared-laptop.md
{ config, ... }:

{
  imports = [
    ../../modules/nixos/core/secrets.nix # the sops base plus the sops.secrets from Bitwarden plus the sync-secrets command
    ../../modules/nixos/network/remote-access.nix # the exposed SSH plus TOTP, fail2ban, the login alert, WoL, no suspend
    ../../modules/nixos/network/fai-gateway.nix # NAT plus forward: the home LAN goes out through the FAI VPN
    ../../modules/nixos/network/router-log.nix # the router's syslog received here (router only, UDP 5514), kept 30 days
    ../../modules/nixos/network/vpn.nix # the FAI (nxBender/SonicWall) plus UFSCar (openconnect/GlobalProtect) VPNs, on demand
    ../../modules/nixos/desktop/greetd-autologin.nix # greetd logging in by itself, so Sunshine has a session to stream
    ../../modules/nixos/gaming # Steam plus Proton-GE plus gamemode (a system-level FHS-wrap/firewall)
  ];

  # linger: the user's systemd --user comes up at BOOT with no login, so the user services run
  # 24/7 on this always-on machine even with no graphical or SSH session open.
  users.users.v1cferr.linger = true;

  # The laptop's builder: it never compiles itself (docs/notes/repo/remote-builds.md). Its root
  # dials in with its SSH host key, from its tunnel address or from the house LAN.
  my.remoteBuilder.serve = {
    enable = true;
    clients.t480s = {
      key = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIEpAwP6Qe2AIbJd9qPjRbXkF/VjfEpuigZPDqAZavKaQ";
      addresses = [
        "10.10.10.7" # hosts/t480s/vpn.nix
        config.my.net.lanSubnet
      ];
    };
  };
}
