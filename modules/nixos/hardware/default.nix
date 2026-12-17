# Hardware ANY host can carry: firmware, btrfs, OOM, audio, Bluetooth. A device
# module (one GPU, one mouse) is not imported here: each host's hardware.nix picks its own.
{ ... }:

{
  imports = [
    ./hardware.nix # firmware, zram, fwupd, Bluetooth, udisks2 + the partition manager GUI (the microcode is the host's CPU)
    ./smartd.nix # disk health for every disk, alarming through my.alert (no mailer here)
    ./btrfs.nix # the FS' integrity: scrub plus alarm, error counters, reclaim, TRIM
    ./power-loss.nix # after an unclean shutdown, one alarm with what recovered (btrfs, ESP, ntfs3, Postgres)
    ./oom.nix # earlyoom: it kills the biggest process before the out-of-RAM freeze (zram's companion)
    ./audio.nix # PipeWire plus rtkit
    ./power.nix # power-profiles-daemon: the CPU profile behind Balanced/Gaming/Eco
    ./cpu-cap.nix # `my.cpuCap`: a fixed CPU ceiling for nix builds, Docker and the Orca terminals (off by default)
  ];
}
