# ORCA (system): the managed policy in /etc (telemetry off), the phone's way in (LAN only), and AT-SPI.
# A COPY and not a store link, because Orca refuses a symlinked policy: docs/notes/apps/orca.md
{ config, lib, ... }:

let
  # The desktop app's runtime port (Orca Mobile dials it). Orca moves to the next one if taken.
  port = 6768;
  cfg = config.my.orca;
in
{
  options.my.orca = {
    mobileAddress = lib.mkOption {
      type = lib.types.str;
      description = "The address Orca Mobile dials to reach THIS machine. Set by the host.";
    };
    mobileInterfaces = lib.mkOption {
      type = lib.types.listOf lib.types.str;
      default = [ ];
      example = [ "wg0" ];
      description = "Interfaces that admit Orca Mobile whole, for a host that is itself a VPN peer.";
    };
    runsAutomations = lib.mkOption {
      type = lib.types.bool;
      default = false;
      description = "Whether this host runs the declared Orca automations. One host only, or each runs twice.";
    };
    newProjectsOn = lib.mkOption {
      type = lib.types.nullOr lib.types.str;
      default = null;
      description = "Id of the saved Orca environment where new projects open (`orca environment list`). Null leaves it to the UI.";
    };
  };

  config = {
    environment.etc."orca/managed-policy.json" = {
      text = builtins.toJSON { disableTelemetry = true; };
      mode = "0644";
    };

    # Orca's Linux computer use reads and drives apps through the AT-SPI bus. Off, nixpkgs exports
    # NO_AT_BRIDGE=1 and GTK_A11Y=none and Orca refuses every `orca computer` command.
    services.gnome.at-spi2-core.enable = true;

    # Orca Mobile from the home LAN only. The VPN is already accepted whole by remote-access.nix,
    # and the global IPv6 on the LAN NIC is why this filters by SOURCE, not by interface: a phone
    # has full terminal access, so the port never reaches the internet. Same shape as localsend.nix.
    networking.firewall = {
      interfaces = lib.genAttrs cfg.mobileInterfaces (_: {
        allowedTCPPorts = [ port ];
      });
      extraCommands = ''
        iptables -I nixos-fw 1 -s ${config.my.net.lanSubnet} -p tcp --dport ${toString port} -j nixos-fw-accept
      '';
      # Without this, a firewall `reload` piles up duplicates of the rule above.
      extraStopCommands = ''
        iptables -D nixos-fw -s ${config.my.net.lanSubnet} -p tcp --dport ${toString port} -j nixos-fw-accept 2>/dev/null || true
      '';
    };
  };
}
