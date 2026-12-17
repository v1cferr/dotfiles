# What THIS laptop does about its battery: the charge kept between 75% and 80%.
# The measurements behind it: docs/notes/hardware/power.md
{ ... }:

{
  # thinkpad_acpi's thresholds, set whenever BAT0 appears (boot, or the battery put back).
  # Start before end, so end > start holds at every step from the firmware's 0/100.
  services.udev.extraRules = ''
    ACTION=="add", SUBSYSTEM=="power_supply", KERNEL=="BAT0", ATTR{charge_control_start_threshold}="75", ATTR{charge_control_end_threshold}="80"
  '';
}
