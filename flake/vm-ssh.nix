# THE SSH DOOR DRILL: modules/nixos/network/remote-access.nix as the desk runs it, and one client
# that logs in from the LAN, the tunnel and outside. What it proves: docs/notes/network/network.md
{ pkgs }:

let
  inherit (pkgs)
    google-authenticator
    oath-toolkit
    writeShellApplication
    ;

  password = "a-test-password"; # exists only inside this VM

  # ssh calls it once per question: it logs the question and answers it.
  askpass = writeShellApplication {
    name = "drill-askpass";
    text = ''
      printf '%s\n' "$1" >> /tmp/asked
      case "$1" in
        *"Verification code"*) cat /tmp/code ;;
        *) cat /tmp/password ;;
      esac
    '';
  };
in
pkgs.testers.runNixOSTest {
  name = "vm-ssh";
  # The test network IS 192.168.1.0/24, the house's own range; the other two are added by hand.
  nodes.desk =
    { lib, ... }:
    {
      imports = [
        ../modules/nixos/network/subnets.nix
        ../modules/nixos/network/remote-access.nix
      ];
      networking.interfaces.enp7s0.wakeOnLan.enable = lib.mkForce false; # the desk's own NIC
      networking.interfaces.eth1.ipv4.addresses = [
        {
          address = "10.10.10.250";
          prefixLength = 24;
        }
        {
          address = "203.0.113.250";
          prefixLength = 24;
        }
      ];
      environment.systemPackages = [ google-authenticator ];
      users.users = {
        v1cferr = {
          isNormalUser = true;
          inherit password;
        };
        # Let past AllowUsers here only, to prove the exemption is by name and not just by address.
        other = {
          isNormalUser = true;
          inherit password;
        };
      };
      services.openssh.settings.AllowUsers = [ "other" ];
    };
  nodes.client = {
    networking.interfaces.eth1.ipv4.addresses = [
      {
        address = "10.10.10.7";
        prefixLength = 24;
      }
      {
        address = "203.0.113.7";
        prefixLength = 24;
      }
    ];
    environment.systemPackages = [ oath-toolkit ];
  };

  testScript = ''
    LAN = ("192.168.1.1", "192.168.1.2")
    TUNNEL = ("10.10.10.7", "10.10.10.250")
    OUTSIDE = ("203.0.113.7", "203.0.113.250")


    def login(path, user="v1cferr", password="${password}", code="000000"):
        """Whether the login worked, and which questions it was asked."""
        source, target = path
        client.succeed(
            "rm -f /tmp/asked; touch /tmp/asked",
            f"echo '{password}' > /tmp/password",
            f"echo '{code}' > /tmp/code",
        )
        status, _ = client.execute(
            "SSH_ASKPASS=${askpass}/bin/drill-askpass SSH_ASKPASS_REQUIRE=force "
            "ssh -p 2222 -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null "
            "-o NumberOfPasswordPrompts=1 -o ConnectTimeout=10 "
            f"-b {source} {user}@{target} true </dev/null >/tmp/said 2>&1"
        )
        asked = client.succeed("cat /tmp/asked")
        return status == 0, "Password" in asked, "Verification code" in asked


    start_all()
    desk.wait_for_unit("sshd.service")
    desk.wait_for_open_port(2222)
    client.wait_for_unit("multi-user.target")
    for user in ("v1cferr", "other"):
        desk.succeed(f"su - {user} -c 'google-authenticator -t -d -f -w 3 -u -e 5 -q'")
    secret = desk.succeed("head -1 /home/v1cferr/.google_authenticator").strip()

    with subtest("from the LAN and the tunnel: the password alone, and the code is never asked"):
        assert login(LAN) == (True, True, False)
        assert login(TUNNEL) == (True, True, False)

    with subtest("from the LAN and the tunnel: a wrong password is still refused"):
        assert login(LAN, password="wrong") == (False, True, False)
        assert login(TUNNEL, password="wrong") == (False, True, False)

    with subtest("from the LAN, any other user is still asked for the code"):
        assert login(LAN, user="other") == (False, True, True)

    # The right code first: one failure from outside and sshd penalises the address.
    with subtest("from outside: password plus the right code"):
        code = client.succeed(f"oathtool --totp -b {secret}").strip()
        assert login(OUTSIDE, code=code) == (True, True, True)

    with subtest("from outside: the right password with a wrong code is refused"):
        assert login(OUTSIDE) == (False, True, True)
        assert "ssh-at-home" not in client.succeed("cat /tmp/said"), "the check leaked to the client"
  '';
}
