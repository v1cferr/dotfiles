# release-jump: the desk-side half of a NixOS release jump, one command run before and after the
# reboot (snapshots, `boot`, then the checks). The procedure: docs/notes/repo/release-lifecycle.md
{
  writeShellApplication,
  jq,
  gitMinimal,
  btrfs-progs,
  libva-utils,
  curl,
  rsync,
}:

writeShellApplication {
  name = "release-jump";
  # sudo, systemctl, nixos-rebuild, sbctl and gh come from the system: they act on THIS machine.
  runtimeInputs = [
    jq
    gitMinimal
    btrfs-progs
    libva-utils
    curl
    rsync
  ];
  text = builtins.readFile ./release-jump.sh;
}
