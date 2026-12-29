# The t480s's WireGuard tunnel to the house router, up from boot and carrying ALL traffic, so a
# public Wi-Fi only ever sees encrypted UDP: docs/notes/network/laptop-tunnel.md
{
  config,
  lib,
  pkgs,
  ...
}:

let
  inherit (pkgs)
    coreutils
    gawk
    iproute2
    iputils
    systemd
    writeShellApplication
    wireguard-tools
    ;

  iface = "wg0";
  unit = "wg-quick-${iface}";
  # The router's wg0, public by definition (`sudo -n wg-status` on the router, 15/11/2026).
  routerKey = "umZC8s1j9Y7RcSF8UgeBFuQpSDrbc4zzPNqvAcqHKDA=";
  # The desk's static lease (hosts/cudy-wr3000/uci/dhcp.conf). Its firewall admits Sunshine only
  # from the tunnel, and at home the LAN's /24 would beat the tunnel's default route.
  desk = "192.168.1.10/32";
  port = 51820;
  # At home the laptop dials the router's PUBLIC address and the router answers from its LAN one,
  # which conntrack does not match (tcpdump, 21/12/2026). Once one reply gets in, WireGuard roams to
  # that address and the hairpin is over; the rule admits nothing but the router's WireGuard port.
  routerTunnel = "10.10.10.1"; # the router inside the tunnel, which answers ping
  hairpin = "-s ${config.my.router.address} -p udp --sport 51820 --dport ${toString port} -j nixos-fw-accept";

  # A tunnel with no handshake for 3 minutes is DEAD (a new DDNS address, a network that changed
  # under it), and only a restart resolves the endpoint again. A stopped tunnel is left alone.
  watchdog = writeShellApplication {
    name = "wg-watchdog";
    # Everything it calls: a unit's PATH has no awk, and its absence failed every run (21/12/2026).
    runtimeInputs = [
      coreutils
      gawk
      systemd
      wireguard-tools
    ];
    text = ''
      systemctl is-active --quiet ${unit} || exit 0
      last="$(wg show ${iface} latest-handshakes | awk '{print $2}')"
      if [ "$(( $(date +%s) - ''${last:-0} ))" -gt 180 ]; then
        echo "no handshake for over 3 min, restarting ${unit}"
        systemctl restart ${unit}
      fi
    '';
  };

  # A new network (the Wi-Fi changed, a hotspot came up): test the tunnel at once instead of waiting
  # out the watchdog's 3 min. A roam that already works is left alone; a tunnel that does not come
  # back even restarted is a login page or a UDP block, and only a person can fix either.
  reconnect = writeShellApplication {
    name = "wg-reconnect";
    runtimeInputs = [
      coreutils
      iputils
      systemd
    ];
    text = ''
      systemctl is-active --quiet ${unit} || exit 0 # `vpn off` stays off
      up() { ping -c 2 -W 3 -I ${iface} ${routerTunnel} >/dev/null 2>&1; }
      sleep 5 # DHCP and DNS settle first
      up && exit 0
      echo "no answer through the tunnel on the new network, restarting ${unit}"
      systemctl restart ${unit}
      sleep 8
      up && { echo "tunnel back after the restart"; exit 0; }
      echo "the tunnel does not come up on this network: a login page or blocked UDP"
      ${lib.getExe config.my.alert} wg-reconnect network-vpn-disconnected-symbolic "VPN cannot connect on this network" \
        "A login page (bus, hotel)? Run 'vpn off', open http://neverssl.com, log in, then 'vpn on'. If the network blocks UDP, use the phone's 5G."
    '';
  };

  # Says so while the tunnel is off by hand on an open network; it never turns it on.
  reminder = pkgs.callPackage ./vpn-reminder.nix {
    inherit unit;
    inherit (config.my) alert;
  };

  # `vpn off` before a captive portal (a hotel or airport login page), `vpn on` after it.
  vpnCli = writeShellApplication {
    name = "vpn";
    runtimeInputs = [ wireguard-tools ];
    text = ''
      case "''${1:-status}" in
        on) sudo systemctl start ${unit} ;;
        off) sudo systemctl stop ${unit}; echo "VPN OFF: traffic now goes out unprotected. 'vpn on' to restore." ;;
        status) systemctl is-active ${unit} && sudo wg show ${iface} | grep -E "endpoint|handshake|transfer" ;;
        *) echo "usage: vpn [on|off|status]" >&2; exit 2 ;;
      esac
    '';
  };
in
{
  networking.wg-quick.interfaces.${iface} = {
    address = [ "10.10.10.7/32" ]; # its own slot in my.net.vpnSubnet; the router lists it as `t480s`
    # The key is made HERE on first start and never leaves the machine (rule 12): only its public
    # half goes to the router. A reinstall makes a new one, and the router's peer must follow.
    privateKeyFile = "/var/lib/wireguard/${iface}.key";
    generatePrivateKeyFile = true;
    listenPort = port; # fixed, so the firewall below can name it
    dns = [ "10.10.10.1" ]; # the router: split DNS and the ad block, through the tunnel
    # The desk through the tunnel even on the home Wi-Fi, so Moonlight reaches it as 10.10.10.7.
    postUp = "${iproute2}/bin/ip route replace ${desk} dev ${iface}";
    preDown = "${iproute2}/bin/ip route del ${desk} dev ${iface} || true";
    peers = [
      {
        publicKey = routerKey;
        endpoint = "vpn.${config.my.net.domain}:51820";
        # EVERYTHING through the tunnel. ::/0 too, so IPv6 cannot leak around it; the router has no
        # IPv6 inside the tunnel, so it dies there and apps fall back to IPv4.
        allowedIPs = [
          "0.0.0.0/0"
          "::/0"
        ];
        persistentKeepalive = 25; # keeps the NAT of a public network from forgetting the tunnel
      }
    ];
  };

  # At boot the Wi-Fi may come up after network-online, and the endpoint then fails to resolve:
  # retry instead of giving up, for as long as it takes.
  systemd.services.${unit} = {
    serviceConfig = {
      Restart = "on-failure";
      RestartSec = 15;
      # The reminder lives only while the tunnel is down. `-`: it can never fail the tunnel itself.
      ExecStartPre = "-${systemd}/bin/systemctl stop --no-block wg-off-reminder.service";
      ExecStopPost = "-${systemd}/bin/systemctl start --no-block wg-off-reminder.service";
      # Only once the tunnel is really up, so a start that fails leaves the warning on screen.
      ExecStartPost = "-${systemd}/bin/systemctl start --no-block wg-off-reminder-close.service";
    };
    unitConfig.StartLimitIntervalSec = 0;
  };

  # Over the base's "strict", as wg-quick's full tunnel needs: the endpoint's replies arrive on the
  # Wi-Fi while the tunnel's table routes everything else back through wg0.
  networking.firewall.checkReversePath = lib.mkForce "loose";
  networking.firewall.extraCommands = "iptables -I nixos-fw 1 ${hairpin}";
  # Without this, a firewall `reload` stacks duplicates of the rule above.
  networking.firewall.extraStopCommands = "iptables -D nixos-fw ${hairpin} 2>/dev/null || true";

  systemd.services.wg-watchdog = {
    description = "Restarts the WireGuard tunnel when it has stopped handshaking";
    serviceConfig = {
      Type = "oneshot";
      ExecStart = lib.getExe watchdog;
    };
  };
  systemd.timers.wg-watchdog = {
    wantedBy = [ "timers.target" ];
    timerConfig.OnUnitActiveSec = "1min";
    timerConfig.OnBootSec = "2min";
  };

  # NetworkManager calls this on every connection that comes up; the work runs in a unit, since a
  # dispatcher script that takes long blocks the next event.
  networking.networkmanager.dispatcherScripts = [
    {
      type = "basic";
      source = pkgs.writeText "wg-reconnect-dispatch" ''
        case "$2" in up) ;; *) exit 0 ;; esac
        case "$1" in ${iface} | lo | "") exit 0 ;; esac
        # Running only while the VPN is off: a new network gets its own grace period.
        ${systemd}/bin/systemctl try-restart --no-block wg-off-reminder.service
        exec ${systemd}/bin/systemctl start --no-block wg-reconnect.service
      '';
    }
  ];
  systemd.services.wg-reconnect = {
    description = "Tests the WireGuard tunnel on a new network and restarts it if it is stuck";
    serviceConfig = {
      Type = "oneshot";
      ExecStart = lib.getExe reconnect;
    };
  };

  # Started and stopped by the tunnel's own unit above, so it costs nothing while the VPN is on.
  systemd.services.wg-off-reminder = {
    description = "Reminds that the WireGuard tunnel is off although the internet works";
    serviceConfig.ExecStart = lib.getExe reminder;
  };
  # Takes the reminder's last alert off the screen. Its own unit, so the tunnel never waits for it.
  systemd.services.wg-off-reminder-close = {
    description = "Closes the alert that said the WireGuard tunnel is off";
    after = [ "wg-off-reminder.service" ]; # ordered after its stop too: no alert in flight
    serviceConfig = {
      Type = "oneshot";
      ExecStart = "${lib.getExe config.my.alert} --close wg-off-reminder";
      TimeoutStartSec = 30;
    };
  };

  environment.systemPackages = [
    vpnCli
    wireguard-tools
  ];
}
