# BlueZ plus blueman (the tray applet, since Hyprland has no DE); BT audio goes through PipeWire.
# No note: nothing here needs more than this.
{ lib, ... }:

{
  hardware.enableRedistributableFirmware = true; # it includes the GPU's firmware (Intel Arc)
  # Compressed swap in RAM, priority 5 so it is used before the NVMe file. Defaults kept on purpose
  # (zstd, 50%), measured at 3.6x: docs/notes/hardware/power-and-memory-baseline.md
  zramSwap.enable = true;

  # THE ON-DISK SWAPFILE lives in the HOST, since it depends on the root's filesystem (btrfs needs
  # a NOCOW subvolume, made by disko). zram is disk-agnostic, which is why it stays here.

  # fwupd: firmware through LVFS. It does NOT cover this board's BIOS (use EZ Flash 3 in the UEFI).
  services.fwupd.enable = true;

  # BlueZ plus blueman (the tray applet, since Hyprland has no DE). BT audio goes through PipeWire.
  hardware.bluetooth.enable = true;
  # The adapter turns on at boot (always ready); a default, since a laptop on battery may say no.
  hardware.bluetooth.powerOnBoot = lib.mkDefault true;
  # Experimental: the headset's BATTERY reporting (%) plus extra BlueZ features.
  hardware.bluetooth.settings.General.Experimental = true;
  services.blueman.enable = true;

  # udisks2: the backend Dolphin/Solid uses to MOUNT removable media on a click.
  services.udisks2.enable = true;

  # KDE Partition Manager: the disk GUI. The module, not the bare package, registers kpmcore's
  # D-Bus helper and polkit actions (without them: "externalcommand.init is not registered").
  programs.partition-manager.enable = true;
}
