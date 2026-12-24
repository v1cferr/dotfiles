# What THIS laptop does about power: Balanced on battery (Eco when idle or low) and on AC, the charge, the keys, Bluetooth off.
# The measurements behind it: docs/notes/hardware/power.md
{ lib, pkgs, ... }:

let
  inherit (pkgs) writeShellApplication;

  bat = "/sys/class/power_supply/BAT0";
  # `battery-trip on` charges to 100% for a long day away; `off`, or the next boot, is 75-80% again.
  # Start 95, not the firmware's 0: after start=0 the T480s put end back to 80 (power.md).
  batteryTrip = writeShellApplication {
    name = "battery-trip";
    text = ''
      set_pair() { echo "$2" | sudo tee "${bat}/charge_control_$1_threshold" >/dev/null; }
      case "''${1:-status}" in
        on) set_pair end 100; set_pair start 95; echo "charging to 100% until 'battery-trip off' or the next boot" ;;
        off) set_pair start 75; set_pair end 80; echo "back to 75-80%" ;;
        status) ;;
        *) echo "usage: battery-trip [on|off|status]" >&2; exit 2 ;;
      esac
      echo "now $(cat ${bat}/capacity)% ($(cat ${bat}/status)), thresholds $(cat ${bat}/charge_control_start_threshold)-$(cat ${bat}/charge_control_end_threshold)"
    '';
  };
  # The same on both sources: what the cooler can hold does not depend on the plug.
  cpuLimits = {
    PL1_Tdp_W = 25; # sustained, Intel's TDP-up for the i7-8650U
    PL1_Duration_s = 28;
    PL2_Tdp_W = 44; # bursts, as stock
    PL2_Duration_S = "0.002";
    Trip_Temp_C = 85; # stock on battery; 95 on AC
    cTDP = 0;
    Disable_BDPROCHOT = "False";
  };
in
{
  environment.systemPackages = [ batteryTrip ];

  # Balanced in use on battery, Eco once idle or at 25% (until 30%). Balanced on AC even when idle:
  # `performance` there ran hot at light load, and a game still raises it (modules/nixos/hardware/power.nix).
  my.power = {
    ecoOnBattery = true;
    acProfile = "balanced";
    balancedOnBattery = true;
  };

  # throttled comes with nixos-hardware; its stock file allows 44 W sustained and 95 °C on AC, on a chip
  # whose highest rated TDP is 25 W. Bursts keep 44 W: docs/notes/hardware/power.md#the-t480s-heat
  services.throttled.extraConfig = lib.generators.toINI { } {
    GENERAL = {
      Enabled = "True";
      Sysfs_Power_Path = "/sys/class/power_supply/AC*/online";
      Autoreload = "True";
    };
    AC = cpuLimits // {
      Update_Rate_s = 5;
    };
    BATTERY = cpuLimits // {
      Update_Rate_s = 30;
    };
  };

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
