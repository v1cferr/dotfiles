# Jellyfin and the media library

`modules/nixos/services/jellyfin/`. A native media server on systemd, 24/7, up at boot. Migrated from
the Arch Docker stack: isolated in the `jellyfin` user, with no container overhead.

## Always the newest release

`services.jellyfin.package` is `pkgs.unstable.jellyfin`, on purpose since 29/12/2026: the server
faces the internet, so a fix should not wait for the stable channel. That day both channels and
upstream were on 12.4, so the switch changed the source and not the version. `update` moves it.

A newer server migrates its database at the first start and the older one may not read it back, so
undoing a bad major bump can mean restoring `/var/lib/jellyfin` and not only the generation. After
one, check the DLNA plugin too ([below](#a-major-server-bump-breaks-the-plugin)).

## Accounts: `jellyfin-user`

Accounts are state (rule 6), so they are created by a command and not declared. It asks for my
admin password and talks to the API on loopback:

| Command                       | What it does                                                               |
| ----------------------------- | -------------------------------------------------------------------------- |
| `jellyfin-user add <name>`    | a non-admin user with a generated password, then a test login              |
| `jellyfin-user passwd <name>` | sets another user's password without the old one, then a test login        |

`add` gives every library and remote access, no deletion, and a lockout after 10 wrong passwords:
the vhost is `public` and has no fail2ban jail, so that lockout is the only brake on guessing.

For MY account, when the admin password is the one that was lost: "Forgot Password" on
`http://localhost:8096` writes a PIN to `/var/lib/jellyfin/passwordreset*.json`, and the PIN becomes
the password.

## Watching from outside

MEASURED on 28/12/2026 from a phone in another house, through the `public` vhost: a 9 Mbps 1080p
episode direct played in the Android app at about 10 Mbps, 0.2% retransmitted, no `ffmpeg`.

## The shared group

The library lives in `/srv/media` (an SSD) and is shared through the `media` group: I manage the
files, jellyfin reads them. `/srv/media` is created with setgid (the `2` in `2775`), so everything
created inside inherits the group and jellyfin, qbittorrent and I see the same files without
fighting over permissions.

The LIBRARIES themselves (what is a Movie, what is a Series) are configured in the web UI
(`localhost:8096`) on the first visit. That is jellyfin's state, not config, so it does not live
in Nix (rule 6).

## The UMask override

Upstream uses `UMask 0077`: the cover art and `.nfo` files jellyfin downloads are born `0600` and
I cannot read or move them. `0002` makes them inherit the `media` group with read access.

## DLNA on the TV

What the living room TV accepts and how to test it from here is in [jellyfin-tv](jellyfin-tv.md).

It stopped being core in 10.10; it is the official "DLNA" plugin, installed through the web UI
(Dashboard > Plugins). It discovers the network interface on its own, but it only counts as
"virtual" what is listed in `VirtualInterfaceNames` (Dashboard > Network). With no `docker`/`br-`
there, it announces the Docker bridge's IP and the TV never finds the server.

`ppp` belongs in that list too (16/08/2026). Bringing the VPN up creates a `ppp0` interface, and
the plugin starts announcing on BOTH the LAN and the tunnel:

```text
Registering publisher ... on 192.168.1.10    <- the LAN, correct
Registering publisher ... on 192.168.50.1    <- the VPN tunnel, unreachable from the TV
```

The TV can then cache a `http://192.168.50.1:8096/...` URL it will never reach. The list today is
`veth`, `docker`, `br-`, `ppp`.

Like the libraries, this is jellyfin's state and not Nix (rule 6): it lives in
`/var/lib/jellyfin/config/network.xml`, which the server rewrites on its own. A rebuild does not
revert it, but a machine rebuilt from scratch starts without it, so the list is recorded here
instead of enforced.

## A major server bump breaks the plugin

The plugin is built against one server ABI and is not updated with the server. The jump from
10.11.11 to 12.4.0 with the 26.11 base (06/12/2026) left DLNA 11.0.0.0 (ABI 10.11.9) loaded but
dead: `Error registering endpoint` with a `MissingMethodException`, no `Registering publisher`
line, and the TV no longer listed the server. The daily "Update Plugins" task had not run yet.
DLNA 14.0.0.0 (ABI 12.1) fixed it. After any major Jellyfin bump, check the journal for
`Registering publisher` and update the plugin (Dashboard > Plugins) if it is missing.

## The boot race that publishes DLNA on 127.0.0.1

`network-online.target` is not enough, and the unit already orders after it. NetworkManager's
`wait-online` returns as soon as ONE address family is up, and on this machine IPv6 by SLAAC beats
DHCPv4. The boot of 29/08/2026:

```text
19:03:11  Reached target Network is Online
19:03:11  Started Jellyfin Media Server
19:03:13  avahi: Joining mDNS ... enp7s0.IPv4 with address 192.168.1.10
19:03:13  jellyfin: Registering publisher ... on 127.0.0.1
```

The DLNA plugin enumerated the interfaces in that two second window, found no usable IPv4 and
published the server on loopback.

WHAT MAKES IT NASTY IS THAT THE FAILURE HIDES ITSELF: the service is `active`, the web UI answers
`200` and the library lists everything, so any shallow check passes. Only the TV breaks, because
discovery (SSDP) and content are separate paths, and the server simply never shows up in its list.

The fix is an `ExecStartPre` that waits for the default ROUTE, which is the condition that actually
means "IPv4 is usable" and is never created by the `docker`/`br-` bridges. It exits 0 on timeout on
purpose: a machine with no network still has to bring its server up. With the network already up it
costs 6ms, so it does not slow the boot down.

If the TV ever fails to find the server again, `systemctl restart jellyfin` is the whole cure.

## The rest of the old stack

jellyseerr and the \*arr apps are NOT coming back (decided 13/10/2026, the reasons in
[arch-parity-audit.md](../../arch-parity-audit.md)). qbittorrent is migrated
(`modules/nixos/services/qbittorrent.nix`), in the same `media` group, writing to `/srv/media/torrents`,
with the Web UI on 8080. Its save paths and categories are set in that Web UI: state again.
The initial login is user `admin`, with a temporary password in `journalctl -u qbittorrent`.

### The Web UI port is closed, and the password was never set (30/09/2026)

`openFirewall = true` looked like "the peer port plus the Web UI on the LAN". MEASURED on the
evaluated firewall, it opened exactly one port, 8080, on EVERY interface: no `torrentingPort` is
set, so there was no peer port to open. The only consumer that needs 8080 is Caddy, which reaches
it on `127.0.0.1`, so the opening was a plain-HTTP door to the Web UI that skipped Caddy's TLS
from anywhere on the LAN. It is `false` now, and `torrent.<domain>` is the one way in.

The same look found that the Web UI's admin password was NEVER set: every start logs a new
temporary one, and the `torrent` vhost is `public`. Set it in the Web UI (it is state, rule 6),
and the temporary passwords stop.

Scoping Jellyfin's and Steam's ports to the LAN interface was measured and left out: the only
extra interfaces are Docker's bridges (`virbr0` is already refused, see [libvirt](libvirt.md)),
and doing it would need the interface name as a second literal, so an option of its own
(rule 11), for a gain that small.
