# The Synaptics 06cb:009a fingerprint reader (T480s): python-validity behind open-fprintd, which
# answers on fprintd's D-Bus name. Why not stock fprintd, and the first enroll: docs/notes/hardware/fingerprint.md
{ config, pkgs, ... }:

let
  # Rule 19: everything this module reaches for, named once.
  inherit (pkgs)
    fprintd
    open-fprintd
    pam
    python-validity
    runCommand
    systemd
    ;

  # fprintd's CLIENTS only (enroll, verify, list, delete): its daemon would claim the same D-Bus
  # name open-fprintd serves, so the package itself never reaches systemd or D-Bus.
  fprintdClients = runCommand "fprintd-clients-${fprintd.version}" { } ''
    mkdir -p $out/bin
    ln -s ${fprintd}/bin/fprintd-* $out/bin/
  '';
in
{
  assertions = [
    {
      assertion = !config.services.fprintd.enable;
      message = "fingerprint-validity: open-fprintd replaces fprintd; leave services.fprintd off.";
    }
  ];

  environment.systemPackages = [ fprintdClients ];

  # A finger ALONE, for the Quickshell cards that run it BESIDE their password service (the vault
  # card): never `fprintAuth` on a password stack, which makes the password wait for the finger.
  security.pam.services.quickshell-vault-fprint.text = ''
    auth    required ${fprintd}/lib/security/pam_fprintd.so max-tries=3 timeout=30
    account required ${pam}/lib/security/pam_permit.so
  '';

  # The units and D-Bus policies come from the packages; [Install] is not read, so the
  # wanted-by links are declared here.
  systemd.packages = [
    open-fprintd
    python-validity
  ];
  services.dbus.packages = [
    open-fprintd
    python-validity
  ];
  # RESUME: a warm USB reset leaves the sensor's firmware half-reset, and the first match after a
  # suspend crashed the driver (22/12/2026). So no USB persist, which makes the kernel enumerate it
  # afresh, and the driver follows the DEVICE: stopped when it leaves, started when it comes back.
  services.udev.extraRules = ''
    ACTION!="remove", SUBSYSTEM=="usb", ENV{DEVTYPE}=="usb_device", ATTR{idVendor}=="06cb", ATTR{idProduct}=="009a", TEST=="power/persist", ATTR{power/persist}="0", ATTR{power/control}="auto", TAG+="systemd", ENV{SYSTEMD_WANTS}+="python3-validity.service"
    ACTION=="remove", SUBSYSTEM=="usb", ENV{DEVTYPE}=="usb_device", ENV{PRODUCT}=="6cb/9a/*", RUN+="${systemd}/bin/systemctl --no-block stop python3-validity.service"
  '';

  # Re-open the sensor around a suspend, it comes back wedged otherwise: the same targets as upstream's
  # [Install], since the suspend half orders itself Before= them and the resume half After=.
  systemd.services =
    let
      sleepTargets = [
        "suspend.target"
        "hibernate.target"
        "hybrid-sleep.target"
        "suspend-then-hibernate.target"
      ];
    in
    {
      python3-validity = {
        wantedBy = [ "multi-user.target" ];
        # A sensor that drops mid-match takes the driver down with it; the next one comes back.
        serviceConfig = {
          Restart = "on-failure";
          RestartSec = 3;
        };
      };
      open-fprintd-suspend.wantedBy = sleepTargets;
      open-fprintd-resume.wantedBy = sleepTargets;
    };
}
