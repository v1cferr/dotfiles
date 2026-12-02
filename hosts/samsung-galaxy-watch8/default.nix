# The watch's facts and desired POSTURE: stock Wear OS, so this is data and not a NixOS module.
# android-iac reads it as JSON (`--device samsung-galaxy-watch8`): docs/notes/hardware/android-iac.md
{
  name = "samsung-galaxy-watch8";
  manufacturer = "samsung"; # ro.product.manufacturer, read by the first audit on 01/12/2026
  model = "SM-L330"; # ro.product.model, the 44 mm Bluetooth variant (no LTE)
  # No `address`: no DHCP reservation, so `audit` takes --endpoint or a pick among mDNS results.

  # Read-only properties of a stock, locked, unrooted build; all seven read so on 01/12/2026.
  security = {
    props = {
      "ro.boot.verifiedbootstate" = "green";
      "ro.boot.flash.locked" = "1";
      "ro.boot.vbmeta.device_state" = "locked";
      "ro.build.type" = "user";
      "ro.build.tags" = "release-keys";
      "ro.debuggable" = "0";
      "ro.secure" = "1";
    };
    selinux = "Enforcing";
    nfc = "on"; # Samsung Wallet by tap, read from `dumpsys nfc`
    lockScreenRequired = true; # payments on the wrist need a lock
    maxPatchAgeDays = 120; # the phone's bar; the first audit read a 57 day old patch
  };

  # Audited only. ADB debugging (`adb_enabled`) is NOT held off: on Wear OS it gates wireless debugging.
  settings = {
    global = {
      auto_time = "1";
      auto_time_zone = "1";
    };
    secure.enabled_accessibility_services = null;
  };

  # Expected hardware. Manufacturer figures unless the comment says read; storage and battery are
  # state, reported by `android-iac hardware` and never declared.
  hardware = {
    abi = "armeabi-v7a"; # READ 01/12/2026: a 32-bit userspace on the 64-bit Exynos W1000
    cpuCores = 5; # 1 big + 4 little
    ramMiB = {
      min = 1536; # 2 GB nominal; MemTotal read 1848 MiB on 01/12/2026
      max = 2048;
    };
    display = {
      width = 480;
      height = 480;
    };
    features = {
      present = [
        "android.hardware.type.watch"
        "android.hardware.bluetooth"
        "android.hardware.bluetooth_le"
        "android.hardware.wifi"
        "android.hardware.location.gps"
        "android.hardware.nfc.any" # READ: the watch declares nfc.any/hce/ese, not plain nfc
        "android.hardware.nfc.hce"
      ];
      absent = [ "android.hardware.telephony" ]; # the Bluetooth variant: no LTE, no eSIM
    };
    # AOSP sensor types only; Samsung's own (ECG, BIA, skin temperature) are renamed by OTAs.
    sensors = [
      "android.sensor.accelerometer"
      "android.sensor.gyroscope"
      "android.sensor.heart_rate"
      "android.sensor.magnetic_field"
      "android.sensor.light"
      "android.sensor.pressure"
    ];
  };

  # Wear OS names its system apps apart from the phone's; this list was READ on 01/12/2026.
  packages.mustBeEnabled = [
    "com.android.nfc"
    "com.google.android.gms"
    "com.google.android.gsf"
    "com.android.vending"
    "com.google.android.permissioncontroller"
    "com.google.android.apps.wearable.settings"
    "com.samsung.android.wearable.sysui"
    "com.samsung.android.samsungpay.gear" # Samsung Wallet, the NFC payments
  ];
}
