# Host t480s: a Lenovo ThinkPad T480s, the laptop two people share, each with their own home.
# One system here, two homes elsewhere: docs/decisions/0018-a-shared-laptop.md
{ ... }:

let
  # The desk's own key, which administers this machine (it is not among the keys users.nix lists).
  deskKey = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIK2NY1qOnqUqQhPs6sTK5MUCL+onwz1pOjzQo9p6rE+z v1cferr@nixos-seagate";
in
{
  imports = [
    ./disko.nix # disko generates the KIOXIA's fileSystems (LUKS, then btrfs plus subvolumes)
    ./hardware.nix # THIS machine's hardware: the model profile, kernel modules, the panel
    ./users.nix # the second account (cesar) and where both password hashes come from
    ./desktop.nix # GDM as the greeter and GNOME beside the shared Hyprland
    ./home.nix # the part of my home only this laptop has (what "lock" means with no lock)
    ./vpn.nix # WireGuard to the house router from boot, carrying all traffic
    ./sunshine.nix # my screen on the phone (Moonlight), through the tunnel only
    ./games.nix # WoW through umu (Proton), with the games folder in my home
    ./services.nix # the optional services this laptop turns on (btrbk)
    ./secrets.nix # its own sops file, holding only the R2 cache's read key
    ./builds.nix # never compiles: the R2 cache, then the desk as its builder
    ./power.nix # Balanced, Eco on battery when idle or low, the CPU limits, the charge thresholds, the keys that suspend, Bluetooth off
  ];

  networking.hostName = "t480s";

  # The house's router, so `ssh router` works from here too; this machine does not manage it.
  my.router = import ../cudy-wr3000;

  users.users.v1cferr.openssh.authorizedKeys.keys = [ deskKey ];
  # Into Cesar's account too, to help him with his home without his password. He knows: it sits in
  # /etc/ssh/authorized_keys.d/cesar, which he can read.
  users.users.cesar.openssh.authorizedKeys.keys = [ deskKey ];

  # SSH for administration, by key only: it is how the desk deploys and supports this machine.
  services.openssh = {
    enable = true;
    settings = {
      PasswordAuthentication = false;
      KbdInteractiveAuthentication = false;
      PermitRootLogin = "no";
      AllowUsers = [
        "v1cferr"
        "cesar"
      ];
    };
  };

  # Limine signs with keys it generates at the install, since a new machine has none. They are
  # NOT enrolled: Secure Boot stays off in the firmware until that is done by hand.
  boot.loader.limine.secureBoot.autoGenerateKeys = true;

  # Fixed at the 1st install: NEVER change it afterwards.
  system.stateVersion = "26.05";
}
