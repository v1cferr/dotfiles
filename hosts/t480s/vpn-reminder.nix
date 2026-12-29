# The loop that says "the VPN is still off" once the internet is open. A function of its tools, so
# checks.vpn-reminder runs it on stubs: docs/notes/network/laptop-tunnel.md#the-reminder
{
  lib,
  writeShellApplication,
  coreutils,
  curl,
  systemd,
  alert, # `my.alert`
  unit, # the tunnel's service
}:

let
  # Seconds. Not arguments: callPackage would fill `retry` with the nixpkgs package of that name.
  grace = 300; # after `vpn off` or a network change: time to log in
  retry = 300; # while the internet is not open yet
  every = 1800; # between reminders
in
writeShellApplication {
  name = "wg-off-reminder";
  runtimeInputs = [
    coreutils
    curl
    systemd
  ];
  text = ''
    # Off by hand only: `activating` is the tunnel already retrying by itself.
    off() { case "$(systemctl is-active ${unit})" in inactive | failed) ;; *) return 1 ;; esac }
    # Exactly 204 and no -L: a login page answers with a redirect or a 200 of its own.
    open() {
      [ "$(curl -s -o /dev/null -m 10 -w '%{http_code}' http://connectivitycheck.gstatic.com/generate_204)" = 204 ]
    }

    sleep ${toString grace}
    while off; do
      if open && off; then # again: `vpn on` may have run while curl waited
        ${lib.getExe alert} --single wg-off-reminder network-vpn-disconnected-symbolic "The VPN is off" \
          "The internet works here and your traffic goes out unprotected. Run 'vpn on' to protect it."
        sleep ${toString every}
      else
        sleep ${toString retry}
      fi
    done
  '';
}
