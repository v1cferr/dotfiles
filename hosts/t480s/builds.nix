# How the laptop gets a system without compiling one: the R2 cache first, then the desk builds.
# Why the desk, and why a missing desk fails the build: docs/notes/repo/remote-builds.md
{ ... }:

{
  my.remoteBuilder.use = {
    enable = true;
    # Through wg0 even at home (hosts/t480s/vpn.nix routes the desk into the tunnel).
    address = "192.168.1.10";
    # The desk's /etc/ssh/ssh_host_ed25519_key.pub (21/12/2026).
    hostKey = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIA698WMcTv8aI8RGmrGJWBQerIfnF9v8q5wegp8juGbL";
  };
}
