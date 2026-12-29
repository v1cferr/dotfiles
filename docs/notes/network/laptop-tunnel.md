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

## The four pieces

- **`wg-reconnect`**: NetworkManager's dispatcher starts it whenever a connection comes up. It
  waits 5 s, pings the router inside the tunnel (`10.10.10.1`, the router's `WG-Allow-Ping` rule),
  and leaves a working roam alone. If nothing answers it restarts `wg-quick-wg0`; if the tunnel
  still does not come up, it raises an alert with the steps below.
- **`wg-watchdog`**: every minute, a tunnel with no handshake for 3 minutes is restarted, which
  resolves the endpoint's DDNS name again. It covers what no network event announces.
- **`vpn on|off|status`**: by hand. A tunnel stopped with `vpn off` stays stopped; neither of the
  two above touches it.
- **`wg-off-reminder`**: says on screen that the VPN is still off, below.

## The reminder

On 27/12/2026 I ran `vpn off` for a mall's login page and forgot `vpn on`: the tunnel stayed off
from 12:39 to 19:53 on an open Wi-Fi, since the watchdog and the reconnect both leave a stopped
tunnel alone. [`vpn-reminder.nix`](../../../hosts/t480s/vpn-reminder.nix) now raises an alert that
says to run `vpn on`. It never turns the VPN on: `vpn off` stays off by design.

| Moment                                        | What it does                                                               |
| --------------------------------------------- | -------------------------------------------------------------------------- |
| `vpn off`                                     | waits 5 min, the time to log in                                            |
| A new network while it is off                 | waits 5 min again; an alert on screen stays until the next one replaces it |
| The internet is not open (a portal, no link)  | says nothing, checks again in 5 min                                        |
| The internet is open                          | the alert, then again every 30 min, each in the place of the last          |
| The tunnel comes up, by `vpn on` or by itself | stops, and the alert leaves the screen and the Center                      |
| The tunnel fails to come up                   | the alert stays: the VPN is still off                                      |

"Open" is `http://connectivitycheck.gstatic.com/generate_204` answering exactly 204, redirects not
followed. With the VPN off that request goes out through the Wi-Fi itself, so here, unlike under
the tunnel, a login page can be told apart.

It is a service that sleeps, started and stopped by `wg-quick-wg0` itself, so nothing runs while
the VPN is on. Rejected: a timer like the watchdog's, which would wake with the VPN on too and
would need a state file to tell the grace period from the interval.

**The alert closes with the tunnel** since 29/12/2026: it is critical, so nothing expires it, and
after `vpn on` it stayed in the Center saying the VPN was off. `wg-quick-wg0` starts
`wg-off-reminder-close` once it is up (`ExecStartPost`, not `ExecStartPre`: a start that fails must
not hide the warning). `--no-block` and the `-` keep the tunnel from waiting for it or failing with
it. How the right notification is found: [the alarm](../boot-and-storage/btrfs.md#one-at-a-time).

The logic, the closing included, runs on stubs in
`nix build .#checks.x86_64-linux.vpn-reminder`. The real units ran once in a throwaway VM
(29/12/2026): `vpn on`, a failed start and then its own retry, a new network, a restarted, a hung
and an absent notification server. The tunnel came up in 0.4 s at most in every case.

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
