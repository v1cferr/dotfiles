# The t480s's hardware: the model profile, its CPU, kernel modules and the built-in panel.
# modules/ offers device modules; the host picks them: docs/notes/repo/flake.md
{ inputs, modulesPath, ... }:

{
  imports = [
    (modulesPath + "/installer/scan/not-detected.nix")
    # Intel graphics, TRIM, the TrackPoint and `throttled`, which lifts this model's low power limit.
    inputs.nixos-hardware.nixosModules.lenovo-thinkpad-t480s
    ../../modules/nixos/hardware/fingerprint-validity.nix # the 06cb:009a reader, through python-validity
  ];

  hardware.cpu.intel.updateMicrocode = true; # an i7-8650U

  # MONITORS: the panel, and the HDMI port for whatever gets plugged in (it may stay empty).
  my.monitors = {
    primary = "eDP-1"; # the built-in 14" panel, 1920x1080
    secondary = "HDMI-A-1";
    primaryName = "Panel";
    secondaryName = "HDMI";
  };

  # The keyboard is US, as Lenovo shipped it: the TTY, the greeter and Hyprland all follow.
  my.keyboard = {
    layout = "us";
    variant = "";
    console = "us";
  };
  console.earlySetup = true; # the keymap is loaded in the initrd, for the LUKS passphrase prompt

  # The touchpad, on with an external mouse too: two people use this laptop (docs/notes/desktop/touchpad.md).
  my.touchpad.naturalScroll = true;
  my.touchpad.device = "elan-touchpad";
  my.touchpad.scrollFactor = 0.3; # 1.0 races in Zen; 0.3 chosen on 22/12/2026

  # From `nixos-generate-config` on the machine (10/11/2026).
  boot.initrd.availableKernelModules = [
    "xhci_pci"
    "nvme"
    "uas"
    "usb_storage"
    "sd_mod"
  ];
  boot.kernelModules = [ "kvm-intel" ];
}
