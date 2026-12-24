# The ex-b560m-v5's hardware: its CPU, kernel modules, the disks beyond the root, monitors and
# devices. modules/ offers device modules; the host picks them: docs/notes/repo/flake.md
{ modulesPath, pkgs, ... }:

let
  # The Seagate Momentus 7200.4 (2009): its serial, the one fact both rules below key on.
  seagateSerial = "5VH4YZV8";
in
{
  imports = [
    (modulesPath + "/installer/scan/not-detected.nix")
    ../../modules/nixos/hardware/intel-arc-b580.nix # the video driver: an Intel Arc B580 (xe plus Mesa, no CUDA)
    ../../modules/nixos/hardware/arc-b580-rgb.nix # the GPU's LEDs through a patched OpenRGB (my.rgb.color)
    ../../modules/nixos/hardware/fan-control.nix # the fans: a patched `xe`, the board's NCT6798D, CoolerControl over both
    ../../modules/nixos/hardware/mx-master-3s.nix # a Logitech MX Master 3S through logiops (gestures, DPI)
    ../../modules/nixos/hardware/deathadder-v2.nix # a Razer DeathAdder V2: hidraw for the user, no driver
    ../../modules/nixos/hardware/edifier-g1500-max.nix # an Edifier G1500 MAX: the USB speaker's EQ in PipeWire
    ../../modules/nixos/hardware/peripheral-rgb.nix # the keyboard's and the mouse's LEDs (my.rgb.peripherals)
    ../../modules/nixos/hardware/power-log.nix # a CSV a minute of the measurable draw (CPU plus the Arc), read by `power-report`
  ];

  # The keyboard (a Redragon Magic Wand Pro, which OpenRGB sees as EVision) and the mouse, as they ship.
  my.rgb.peripherals = {
    "EVision Keyboard 0C45:5004".mode = "Spectrum Cycle";
    "Razer Deathadder V2".mode = "Spectrum Cycle";
  };

  hardware.cpu.intel.updateMicrocode = true; # an Intel CPU on this board

  # 3 builds x 4 cores = the 12 threads, never more. The default (12 x all cores) ran ~5 GiB of
  # cc1plus beside a Rust build and pushed 20 GiB into swap on 05/11/2026.
  nix.settings.max-jobs = 3;
  nix.settings.cores = 4;
  # While a game runs, builds keep cores 4 and 5 with their SMT siblings (N and N+6 on this i5-11400).
  my.gaming.buildCpus = "4,5,10,11";
  # Background work (builds, Docker, the agents' terminals) never past 70% of the 12 threads, asked 16/12/2026.
  my.cpuCap = {
    percent = 70;
    threads = 12;
  };

  # The GPU fan's kernel patch: true = manual control, but every kernel bump is an hour's local
  # build; false = the cached kernel, and the card runs its stock curve. The board's fans stay either way.
  my.fans.gpuControl = false;

  # MONITORS: the SSOT of the connector names, read by Nix, Lua and QML. Declared (with no
  # default, on purpose) in modules/nixos/desktop/monitors.nix.
  my.monitors = {
    primary = "DP-1"; # an ASUS ROG Strix XG27ACS, QHD (DisplayPort)
    secondary = "DP-2"; # an LG ULTRAGEAR, standing on its pivot (DisplayPort)
    primaryName = "ASUS"; # the shell's labels (the NixOS Center's screenshot targets)
    secondaryName = "LG";
    primaryMode = "2560x1440@180";
    # NATIVE scale; rotated it is 1080x1920 LOGICAL, so x = -1080 sets it on the left and y = -240
    # lines its middle up with the shorter primary: docs/notes/hardware/monitors.md
    secondaryMode = "1920x1080@143.98";
    secondaryPosition = "-1080x-240";
    secondaryTransform = 1;
  };

  # EXTRA MOUNTS (the root and /boot come from disko). By UUID, since sdX/nvmeX shuffle.
  # nofail + device-timeout=5s: without it systemd waits 90s and freezes the switch.

  # The Seagate, reformatted on 04/10/2026 to hold the backup (decision 0011). The module mounts
  # it on demand; the old /mnt/seagate-old mount went with the format.
  my.backup.device = "/dev/disk/by-uuid/c4350190-4e14-4995-8052-a47da0bc19c0";

  # The Seagate's WEAR, not its media (SMART on 03/10/2026: 0 reallocated, 850k load cycles). APM
  # 254 stops the head parking every few seconds; -S 241 spins it down after 30 idle minutes.
  services.udev.extraRules = ''
    ACTION=="add|change", KERNEL=="sd[a-z]", ENV{ID_SERIAL_SHORT}=="${seagateSerial}", RUN+="${pkgs.hdparm}/bin/hdparm -B 254 -S 241 /dev/%k"
  '';

  # smartd's defaults (modules/nixos/hardware/smartd.nix) plus what only this old disk needs: a
  # temperature alarm (spec max 43 C) and self-tests, short weekly and long monthly.
  services.smartd.devices = [
    {
      device = "/dev/disk/by-id/ata-ST9320423AS_${seagateSerial}";
      options = "-W 4,45,50 -s (S/../../7/04|L/../01/./05)";
    }
  ];

  # The SanDisk (Windows 11's C:). The full reasoning, the verification that preceded deleting the
  # local copies and the `force` option that must stay off: docs/notes/boot-and-storage/games-disk.md
  #
  # It used to be deliberately unmounted, and BOTH of the reasons
  # written here then have since been answered rather than ignored. It is mounted now because the
  # games live in `C:\\Games` and are meant to be ONE install played from either system, instead of
  # a copy on each disk (MEASURED on 31/08: 135 GiB of the Kingston was a duplicate of what was
  # already sitting here).
  #
  # "restic sweeping 900 GB" does not apply: the daily backup's `paths` are the home and the dump
  # dir, so a mount under /mnt is outside its scope (docs/notes/boot-and-storage/restic.md).
  #
  # "NTFS writes with fast-startup pending" is real and is handled by what is ABSENT here: the
  # ntfs3 `force` option. Without it the driver REFUSES a read-write mount of a dirty volume, so a
  # Windows hybrid shutdown makes this mount FAIL, which `nofail` turns into a boot that carries on
  # and a game that will not start. That is the correct failure: loud, and never a half-written
  # NTFS. Never add `force` to make an error go away; run `powercfg /h off` on the Windows side.
  #
  # `windows_names` for the same reason the disk is shared at all: it refuses to create a name
  # Windows could not open, so Linux cannot leave a file there that only Linux can see.
  fileSystems."/mnt/windows" = {
    device = "/dev/disk/by-uuid/26486763486730AB";
    fsType = "ntfs3";
    options = [
      "uid=1000" # v1cferr: NTFS has no unix owner, so the mount assigns one
      "gid=100" # users
      "iocharset=utf8"
      "windows_names"
      "noatime" # an atime write per file read, on a disk holding nothing but games
      "nofail"
      "x-systemd.device-timeout=5s"
    ];
  };

  # Before the mount: a Linux crash or a busy unmount at shutdown leaves the dirty flag set, and
  # ntfs3 then refuses the volume (20/11 and 21/11/2026). ntfs-3g.probe tells that case apart from
  # the dangerous ones: a hibernated Windows (14) or an inconsistent NTFS (12, 13) are left alone, so
  # the mount still fails loudly and the fix stays on the Windows side. Only a dirty volume that is
  # otherwise mountable gets `ntfsfix -d`. Still no `force`: docs/notes/boot-and-storage/games-disk.md
  systemd.services.windows-disk-clear-dirty =
    let
      dev = "/dev/disk/by-uuid/26486763486730AB";
      unit = "dev-disk-by\\x2duuid-26486763486730AB.device";
    in
    {
      description = "Clear the Windows disk's dirty flag unless Windows is hibernated";
      wantedBy = [ "mnt-windows.mount" ];
      before = [ "mnt-windows.mount" ];
      after = [ unit ];
      bindsTo = [ unit ];
      unitConfig.DefaultDependencies = false;
      serviceConfig = {
        Type = "oneshot";
        RemainAfterExit = true;
      };
      path = [ pkgs.ntfs3g ];
      script = ''
        # (a clean volume is not written at all)
        ntfsinfo -m ${dev} | grep -q 'Volume Flags:.*DIRTY' || exit 0
        rc=0
        ntfs-3g.probe --readwrite ${dev} || rc=$?
        case "$rc" in
          0 | 15) ntfsfix -d ${dev} ;;
          14) echo "Windows is hibernated: leaving the volume dirty; boot Windows and shut it down fully" ;;
          *) echo "ntfs-3g.probe answered $rc: leaving the volume for chkdsk" ;;
        esac
      '';
    };

  # The btrfs POLICY (scrub, alarms, reclaim, TRIM) lives in modules/nixos/hardware/btrfs.nix: it is
  # guarded by "is the root btrfs?", not by the host. Only the LAYOUT is host-specific.

  # The kernel: the SAME hardware as the SanDisk's (the same board/CPU); only the root became an
  # NVMe.
  boot.initrd.availableKernelModules = [
    "xhci_pci"
    "ahci"
    "nvme"
    "usbhid"
    "usb_storage"
    "sd_mod"
  ];
  boot.kernelModules = [ "kvm-intel" ];
}
