# JELLYFIN'S FENCE: it faces the internet, so an intruder in it finds no other service, no home
# and no disk of mine. What it still reaches, and why: docs/notes/services/jellyfin.md#the-fence
{ config, lib, ... }:

let
  cfg = config.services.jellyfin;
  tv = "192.168.1.20"; # the living room TV, its fixed lease in hosts/cudy-wr3000/uci/dhcp.conf
  webPort = "8096";

  # Every private range, not just the LAN: the tunnel, the Docker bridges and FAI's networks too.
  innerRanges = [
    "10.0.0.0/8"
    "100.64.0.0/10"
    "127.0.0.0/8"
    "169.254.0.0/16"
    "172.16.0.0/12"
    "192.168.0.0/16"
  ];

  # Matched on the uid, so ffmpeg is inside as well. `-D` first: a reload must not pile up jumps.
  hook = cmd: ''
    ${cmd} -D OUTPUT -m owner --uid-owner ${cfg.user} -j jellyfin-fence 2>/dev/null || true
    for chain in jellyfin-refuse jellyfin-fence; do
      ${cmd} -N $chain 2>/dev/null || true
      ${cmd} -F $chain
    done
    ${cmd} -A jellyfin-refuse -m limit --limit 10/min -j LOG --log-prefix "jellyfin-fence blocked: "
    ${cmd} -A jellyfin-refuse -p tcp -j REJECT --reject-with tcp-reset
    ${cmd} -A jellyfin-refuse -j REJECT
    # Answers to whoever called it: Caddy, the TV, the apps.
    ${cmd} -A jellyfin-fence -m conntrack --ctstate ESTABLISHED,RELATED -j RETURN
  '';
in
lib.mkIf config.my.services.jellyfin {
  networking.firewall.extraCommands = ''
    ${hook "iptables"}
    # DLNA: the server also CALLS the TV, and answers its discovery from a random UDP port.
    iptables -A jellyfin-fence -d ${tv} -j RETURN
    iptables -A jellyfin-fence -d 224.0.0.0/4 -p udp -j RETURN
    # Anyone in the house may search for it, itself included: only what reads as an answer passes.
    iptables -A jellyfin-fence -d ${config.my.net.lanSubnet} -p udp -m string --algo bm --from 28 --to 48 --string "HTTP/1.1 200 OK" -j RETURN
    iptables -A jellyfin-fence -d ${config.my.net.lanSubnet} -p udp --sport 7359 -j RETURN # the apps' discovery
    iptables -A jellyfin-fence -d ${config.my.net.lanSubnet} -p udp --dport 53 -j RETURN
    iptables -A jellyfin-fence -d ${config.my.net.lanSubnet} -p tcp --dport 53 -j RETURN
    iptables -A jellyfin-fence -o lo -p tcp --dport ${webPort} -j RETURN # itself
    iptables -A jellyfin-fence -o lo -j jellyfin-refuse
    ${lib.concatMapStringsSep "\n" (
      net: "iptables -A jellyfin-fence -d ${net} -j jellyfin-refuse"
    ) innerRanges}
    # The VPNs also route public addresses.
    iptables -A jellyfin-fence -o ppp+ -j jellyfin-refuse
    iptables -A jellyfin-fence -o tun+ -j jellyfin-refuse
    iptables -A OUTPUT -m owner --uid-owner ${cfg.user} -j jellyfin-fence

    # IPv6: the house's machines have public addresses under a prefix the ISP changes, so nothing
    # tells them from the internet. It starts nothing here, and falls back to IPv4 at once.
    ${hook "ip6tables"}
    ip6tables -A jellyfin-fence -d ff00::/8 -p udp -j RETURN
    ip6tables -A jellyfin-fence -j jellyfin-refuse
    ip6tables -A OUTPUT -m owner --uid-owner ${cfg.user} -j jellyfin-fence
  '';
  networking.firewall.extraStopCommands = ''
    for cmd in iptables ip6tables; do
      $cmd -D OUTPUT -m owner --uid-owner ${cfg.user} -j jellyfin-fence 2>/dev/null || true
    done
  '';

  # The disk: the whole system read-only, and of /srv only the library exists for it.
  systemd.services.jellyfin.serviceConfig = {
    ProtectSystem = lib.mkForce "strict";
    ProtectHome = true;
    InaccessiblePaths = [ "-/mnt" ];
    TemporaryFileSystem = [ "/srv:ro" ];
    BindPaths = [ "/srv/media" ];
    ReadWritePaths = [
      cfg.dataDir
      cfg.configDir
      cfg.cacheDir
      cfg.logDir
    ];
  };
}
