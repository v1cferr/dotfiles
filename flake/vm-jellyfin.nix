# THE JELLYFIN FENCE DRILL: the real module on a desk, and one VM playing the TV, another PC, the
# tunnel and the internet. What it proves: docs/notes/services/jellyfin.md#the-fence
{ pkgs }:

let
  inherit (pkgs) curl jellyfin python3;

  on = prefixLength: address: { inherit address prefixLength; };
  serve = port: bind: {
    wantedBy = [ "multi-user.target" ];
    serviceConfig.ExecStart = "${python3}/bin/python3 -m http.server ${toString port} --bind ${bind} --directory /etc/ssl";
  };
in
pkgs.testers.runNixOSTest {
  name = "vm-jellyfin";

  nodes.desk =
    { lib, ... }:
    {
      imports = [
        ../modules/nixos/network/domain.nix
        ../modules/nixos/network/subnets.nix
        ../modules/nixos/services/toggles.nix
        ../modules/nixos/services/jellyfin
      ];
      my.services.jellyfin = true;
      services.jellyfin.package = lib.mkForce jellyfin; # this nixpkgs has no `unstable`
      virtualisation.memorySize = 2048;
      virtualisation.diskSize = 4096;
      networking = {
        interfaces.eth1.ipv4.addresses = lib.mkForce [
          (on 24 "192.168.1.10")
          (on 24 "10.10.10.250")
          (on 24 "203.0.113.250")
        ];
        interfaces.eth1.ipv6.addresses = lib.mkForce [ (on 64 "2001:db8::10") ];
        defaultGateway.address = "192.168.1.1";
      };
      users.users.v1cferr.isNormalUser = true;
      systemd.services.neighbour = serve 8765 "127.0.0.1"; # like Basic Memory: loopback, no login
      systemd.tmpfiles.rules = [
        "d /mnt/disk 0777 root root -"
        "d /srv/photos 0755 root root -"
      ];
    };

  nodes.house =
    { lib, ... }:
    {
      networking = {
        firewall.enable = false;
        interfaces.eth1.ipv4.addresses = lib.mkForce [
          (on 24 "192.168.1.1")
          (on 24 "192.168.1.20")
          (on 24 "192.168.1.40")
          (on 24 "10.10.10.4")
          (on 24 "203.0.113.7")
        ];
        interfaces.eth1.ipv6.addresses = lib.mkForce [ (on 64 "2001:db8::40") ];
      };
      systemd.services.web = serve 80 "::"; # both families
      systemd.services.resolver = serve 53 "0.0.0.0";
    };

  testScript = ''
    CURL = "${curl}/bin/curl -s -o /dev/null -m 5"
    AS = "runuser -u jellyfin --"
    NEIGHBOUR = "http://127.0.0.1:8765"
    INSIDE = [
        NEIGHBOUR,
        "http://192.168.1.40",
        "http://192.168.1.1",
        "http://10.10.10.4",
        "http://[2001:db8::40]",
    ]
    OPEN = ["http://192.168.1.20", "http://203.0.113.7", "http://192.168.1.1:53", "http://192.168.1.10:8096/health"]

    start_all()
    desk.wait_for_unit("jellyfin.service")
    desk.wait_for_unit("neighbour.service")
    house.wait_for_unit("web.service")
    house.wait_for_unit("resolver.service")
    desk.wait_until_succeeds("curl -sf http://127.0.0.1:8096/health", timeout=120)


    ANSWER = "HTTP/1.1 200 OK"  # how a DLNA search is answered


    def udp(target, port, text="x"):
        code = f"import socket; socket.socket(socket.AF_INET, socket.SOCK_DGRAM).sendto(b'{text}', ('{target}', {port}))"
        return desk.execute(f'{AS} ${python3}/bin/python3 -c "{code}"')[0] == 0


    def check():
        for url in INSIDE:
            desk.wait_until_succeeds(f"{CURL} {url}", timeout=30)  # it is up, for anyone else
            desk.fail(f"{AS} {CURL} {url}")
        for url in OPEN:
            desk.succeed(f"{AS} {CURL} {url}")


    with subtest("it answers Caddy on loopback and the LAN"):
        house.succeed("curl -sf http://192.168.1.10:8096/health")

    with subtest("it reaches the TV, the resolver and the internet, and nothing else inside"):
        check()
        assert udp("192.168.1.20", 40000), "the TV's discovery answer was refused"
        assert udp("239.255.255.250", 1900), "the DLNA announcement was refused"
        for host in ("192.168.1.10", "192.168.1.40"):
            assert udp(host, 50000, ANSWER), f"the answer to a search from {host} was refused"
            assert not udp(host, 50000, "x" * 40 + ANSWER), f"an answer's text further in passed to {host}"
        assert not udp("192.168.1.10", 5353), "UDP to a service of this PC went out"
        assert not udp("127.0.0.1", 40000, ANSWER), "UDP to loopback went out"
        assert not udp("10.10.10.4", 50000, ANSWER), "UDP to the tunnel went out"
        assert not udp("192.168.1.40", 40000), "UDP to another PC went out"
        desk.succeed("journalctl -k --grep 'jellyfin-fence blocked'")

    with subtest("a firewall reload keeps one jump and the same answers"):
        desk.succeed("systemctl reload firewall", "systemctl reload firewall")
        assert desk.succeed("iptables -S OUTPUT | grep -c jellyfin-fence").strip() == "1"
        check()

    with subtest("its disk: the library and its own state, nothing of mine"):
        pid = desk.succeed("systemctl show -p MainPID --value jellyfin").strip()
        inside = f"nsenter -t {pid} -m setpriv --reuid jellyfin --regid jellyfin --init-groups"
        for path in ("/srv/media", "/var/lib/jellyfin", "/var/cache/jellyfin"):
            desk.succeed(f"{inside} touch {path}/drill")
        desk.fail(f"{inside} touch /mnt/disk/drill")
        desk.fail(f"{inside} ls /srv/photos")
        assert desk.succeed(f"{inside} ls /home 2>/dev/null || true").strip() == ""
  '';
}
