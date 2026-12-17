# What THIS laptop does about power: Eco on battery, the charge at 75-80%, the keys, Bluetooth off.
# The measurements behind it: docs/notes/hardware/power.md
{ ... }:

{
  # Eco while on battery, Balanced back on AC (modules/nixos/hardware/power.nix).
  my.power.ecoOnBattery = true;

  # thinkpad_acpi's thresholds, set whenever BAT0 appears (boot, or the battery put back).
  # Start before end, so end > start holds at every step from the firmware's 0/100.
  services.udev.extraRules = ''
    ACTION=="add", SUBSYSTEM=="power_supply", KERNEL=="BAT0", ATTR{charge_control_start_threshold}="75", ATTR{charge_control_end_threshold}="80"
  '';

  # The desk ignores its case buttons (modules/nixos/core/shutdown.nix); a laptop suspends on a
  # short press, as the lid already does. A long press stays ignored: the firmware's 4 s forces off.
  services.logind.settings.Login = {
    HandlePowerKey = "suspend";
    HandleSuspendKey = "suspend";
  };

  # Bluetooth stays off until asked for (the bar's toggle or blueman): on battery, an adapter
  # searching for nothing all day is a cost with no use.
  hardware.bluetooth.powerOnBoot = false;
}
