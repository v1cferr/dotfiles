# The t480s's tunnel on the road

The laptop sends everything through WireGuard to the house router, from boot
([`vpn.nix`](../../../hosts/t480s/vpn.nix)), so a public Wi-Fi only ever sees encrypted UDP. It is
`10.10.10.7` inside the tunnel, which is how the desk reaches it (`ssh t480s`) and how it reaches
the desk, even at home.

## When the network changes

| From → to                                  | What happens                                                                | Action                      |
| ------------------------------------------ | --------------------------------------------------------------------------- | --------------------------- |
| One outside network to another (5G, Wi-Fi) | WireGuard keeps dialing the public address; the router takes the new source | none                        |
| Home to anywhere                           | the peer had roamed to the router's LAN address; `wg-reconnect` restarts it | none, seconds               |
| A network with a login page                | nothing gets out until the login, and the page cannot load through a tunnel | `vpn off`, log in, `vpn on` |
| A network that blocks UDP                  | WireGuard cannot connect at all                                             | the phone's 5G              |

Home to anywhere was the case measured on 21/12/2026: moving from the house Wi-Fi to a 5G hotspot
left the tunnel handshaking with `192.168.1.1` for over 3 minutes, and the watchdog that should
have restarted it was failing on every run (no `awk` in its PATH).

With `wg-reconnect` in place, the same kind of move measured on 21/12/2026: the tunnel did not
answer 9 s after the new network came up, the restart ran, and it was back 20 s after the change,
with no hand on it.

## The three pieces

- **`wg-reconnect`**: NetworkManager's dispatcher starts it whenever a connection comes up. It
  waits 5 s, pings the router inside the tunnel (`10.10.10.1`, the router's `WG-Allow-Ping` rule),
  and leaves a working roam alone. If nothing answers it restarts `wg-quick-wg0`; if the tunnel
  still does not come up, it raises an alert with the steps below.
- **`wg-watchdog`**: every minute, a tunnel with no handshake for 3 minutes is restarted, which
  resolves the endpoint's DDNS name again. It covers what no network event announces.
- **`vpn on|off|status`**: by hand. A tunnel stopped with `vpn off` stays stopped; neither of the
  two above touches it.

## A login page (bus, hotel, airport)

```sh
vpn off                  # traffic is unprotected from here on
# open http://neverssl.com in the browser: plain HTTP, so the network can redirect it to its page
vpn on
vpn status               # a handshake a few seconds old means it is back
```

A login page cannot be detected directly: with every route inside the tunnel, even
NetworkManager's connectivity check goes through it. "The tunnel does not come up here" is the
signal, and it also covers a network that blocks UDP.
