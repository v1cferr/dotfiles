# The Synaptics 06cb:009a fingerprint reader (T480s): python-validity behind open-fprintd, which
# answers on fprintd's D-Bus name. Why not stock fprintd, and the first enroll: docs/notes/hardware/fingerprint.md
{ config, pkgs, ... }:

let
  # Rule 19: everything this module reaches for, named once.
  inherit (pkgs)
    fprintd
    open-fprintd
    python-validity
    runCommand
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
      python3-validity.wantedBy = [ "multi-user.target" ];
      open-fprintd-suspend.wantedBy = sleepTargets;
      open-fprintd-resume.wantedBy = sleepTargets;
    };
}
