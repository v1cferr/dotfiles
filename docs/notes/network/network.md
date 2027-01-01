# network and remote access

Modules: [`modules/nixos/network/network.nix`](../../../modules/nixos/network/network.nix),
[`modules/nixos/network/remote-access.nix`](../../../modules/nixos/network/remote-access.nix),
[`modules/nixos/network/fai-gateway.nix`](../../../modules/nixos/network/fai-gateway.nix),
[`modules/nixos/network/localsend.nix`](../../../modules/nixos/network/localsend.nix)

NetworkManager, the exposed SSH, fail2ban, dynamic DNS and "never suspend". The theme: this is a
machine for remote access. Since 10/11/2026 `network.nix` holds only what any host wants, and
everything about being reached from outside is `remote-access.nix`.

The whole house as the router's mirror declared it on 01/10/2026
([`firewall.conf`](../../../hosts/cudy-wr3000/uci/firewall.conf),
[`network.conf`](../../../hosts/cudy-wr3000/uci/network.conf)). Each box is a trust boundary, and
every section below is one of its arrows:

```mermaid
flowchart TB
    accTitle: The network, by trust boundary
    accDescr: The internet reaches the OpenWrt router, which opens only ports 80, 443, 2222, 2223 and WireGuard on 51820/udp. HTTP, HTTPS and 2222 are forwarded to this machine, 2223 to my brother's PC. WireGuard peers are trusted by their 10.10.10.x source, except the T480, which is rejected from the LAN. This machine is also the gateway to FAI through its own VPN.

    NET["a client anywhere"]
    CF["Cloudflare DNS<br>ssh.#lt;domain#gt; kept by the router's DDNS<br>*.#lt;domain#gt; a CNAME to it"]

    subgraph router["OpenWrt router · the only edge"]
        FW["fw4, the WAN opens<br>80 · 443 · 2222 · 2223 · 51820/udp"]
        WG["WireGuard server<br>10.10.10.1/24"]
        SD["dnsmasq split-DNS<br>*.#lt;domain#gt; answers 192.168.1.10"]
    end

    subgraph lan["LAN · 192.168.1.0/24"]
        PC["this machine · 192.168.1.10<br>Caddy :80 :443 · sshd :2222<br>Sunshine, closed but to the tunnel"]
        CESAR["my brother's PC · 192.168.1.40<br>sshd :2223"]
    end

    subgraph peers["WireGuard peers · trusted by SOURCE"]
        PHONE["celular"]
        TRAMPO["pc-trampo · 10.10.10.4"]
        T480["T480 · 10.10.10.6<br>reached, reaches nothing"]
        T480S["t480s · 10.10.10.7<br>full tunnel, desk via wg0 at home too"]
    end

    subgraph fai["FAI · another organization"]
        FAINET["FAI's network"]
    end

    NET -.->|resolves| CF
    NET -->|"80 · 443 · 2222 · 2223"| FW
    FW -->|"DNAT 80 · 443 · 2222"| PC
    FW -->|"DNAT 2223, 30/min"| CESAR
    PHONE -->|51820/udp| WG
    TRAMPO -->|51820/udp| WG
    T480 -->|51820/udp| WG
    T480S -->|51820/udp| WG
    WG -->|"source 10.10.10.x is trusted"| PC
    WG -.-x|"REJECT from .6"| lan
    lan -.->|"every LAN query"| SD
    PC -->|"ppp0, nxBender, MASQUERADE"| FAINET
```

## Trust is by SOURCE, not by interface

The WireGuard server is the ROUTER (OpenWrt), not this machine, so there is NO local `wg0` to put
in `trustedInterfaces`. The peers' traffic arrives over the LAN with source `10.10.10.x`, and that
is what the rule matches.

This REPLACED the `trustedInterfaces = [ "tailscale0" ]` that died with Tailscale (08/08/2026),
and it is what keeps Sunshine reachable THROUGH THE TUNNEL, since Sunshine runs with
`openFirewall = false` on purpose. Whoever deletes this has to open its ports.

It is the ONLY path again since 19/08/2026. The direct access from UFSCar was retired: its premise
was that a third VPN client on the FAI machine would be a routing conflict, and that machine now
runs the client without one, while the direct path never reached the subnet it actually uses. The
whole reasoning is in [`sunshine.md`](sunshine.md). So this rule is now load bearing on its own:
whoever deletes it takes remote Moonlight down with it.

**`-I nixos-fw 1` and not `-A`, with a correction attached** (08/08/2026): this used to claim that
"the chain ends in a refuse, so `-A` is never reached", which is FALSE for `extraCommands`. Read
in the GENERATED `firewall-start`, it is injected BEFORE the
`-A nixos-fw -j nixos-fw-log-refuse`, so `-A` would work. The sentence only holds for a rule typed
BY HAND into a firewall that is already up. `-I 1` is still right for another reason: it is what
reproduces the `trustedInterfaces` semantics, since the whole range passes before ANY other
decision in the chain. (The backend here is iptables; `networking.nftables.enable = false`.)

## BBR, and the measurement that corrected itself

The FAI tunnel runs over a path that loses ~0.3% and reorders heavily (`reordering:300`), and the
socket to the SonicWall sat at `cwnd:85` (122 KB) against an `rcv_wnd` of 1.5 MB, so the window was
never the limit: loss was. cubic reads every loss as congestion; BBR paces by measured bandwidth
and RTT instead, hence `net.core.default_qdisc = fq`, the qdisc that executes the pacing.

That was the hypothesis, and the first A/B seemed to confirm it. It did not survive the control.
Four batteries of 4 downloads of 60 MB each, over ssh to the workstation, on 19/09/2026:

| Battery      | RTT to the portal | Download       | Mean |
| ------------ | ----------------- | -------------- | ---- |
| cubic, 00h15 | 33.3ms            | 55, 55, 56, 56 | 55.5 |
| BBR, 22h     | 35.7ms            | 59, 61, 58, 60 | 59.5 |
| BBR, 06h09   | 35.8ms            | 54, 56, 56, 56 | 55.5 |
| BBR, 06h15   | 33.0ms            | 56, 56, 56, 54 | 55.5 |

The +7% of the second line was **the hour, not the algorithm**: BBR measured again in the morning
lands exactly on cubic's number, and the three later batteries agree with each other within 2%.
Comparing two batteries taken hours apart was the methodological error, and the confirmation run
is what caught it.

What DOES hold is the tail under load, which is the metric that matters here, since what hurts is
ssh freezing while rclone moves a file. Pinging the portal with a 60 MB upload running through the
tunnel, at an idle baseline of ~30.5ms:

|                     | avg                  | max                  | mdev               |
| ------------------- | -------------------- | -------------------- | ------------------ |
| cubic, loaded       | 30.3ms               | **36.5ms**           | 1.78               |
| BBR, loaded, 3 runs | 30.8 / 29.8 / 30.2ms | 32.0 / 31.1 / 32.4ms | 0.74 / 0.96 / 1.09 |

The average is flat in both, so neither bloats the queue in the usual sense. The difference is the
tail: cubic adds ~5ms to the worst packet and doubles the jitter, while BBR's three runs stay
within ~1.3ms of the idle maximum. Retransmission agrees, 0.38% under cubic against 0.10% and
0.26% in the two BBR intervals. That pair is the whole case for the setting, with no throughput
claim attached, and cubic's side of the latency table is a SINGLE battery, so it is evidence, not
proof. The upload collapses to ~20 Mbps in one run out of four happen under BOTH algorithms, so
they are the path or the appliance.

The ceiling is not here to be moved: the link does 535/447 Mbps while the tunnel does ~55, with
nxBender at 17% of one core (1.66s of CPU for 80 MB) and three parallel flows summing to the same
as one. The bottleneck is the appliance on the FAI side, and what keeps the other 470 Mbps away
from it is the split tunnel ([`vpn.md`](vpn.md)).

The module has to be loaded for the sysctl to take: `boot.kernelModules = [ "tcp_bbr" ]` is not
decoration, and the order is safe because `systemd-sysctl.service` runs After
`systemd-modules-load.service`.

## The kernel sysctls: only what the defaults left open (30/09/2026)

The NixOS wiki's Hardening page lists a dozen sysctls, and `profiles/hardened` sets more. Most were
ALREADY in place: MEASURED on the running kernel before any change, `dmesg_restrict` was 1,
`accept_source_route` 0, `unprivileged_bpf_disabled` 2, `yama.ptrace_scope` 1 and
`tcp_syncookies` 1. So `boot.kernel.sysctl` only closes what was open:

| sysctl                                         | Before | Now | Why                                                                             |
| ---------------------------------------------- | -----: | --: | ------------------------------------------------------------------------------- |
| `net.ipv4.conf.{all,default}.accept_redirects` | 0 / 1  | 0   | an ICMP redirect is a way to reroute this host                                  |
| `net.ipv4.conf.{all,default}.secure_redirects` | 1      | 0   | the same, from a "gateway"                                                      |
| `net.ipv6.conf.{all,default}.accept_redirects` | 1      | 0   | the IPv6 half of the same                                                       |
| `net.ipv4.conf.{all,default}.send_redirects`   | 1      | 0   | this host forwards (the FAI gateway), and has no reason to steer its neighbours |
| `kernel.kptr_restrict`                         | 1      | 2   | kernel addresses hidden from root as well                                       |

**`rp_filter` stays 0 on purpose**: `networking.firewall.checkReversePath` is `true` (evaluated),
so the firewall already drops spoofed sources, and a kernel strict mode on top would be a second
owner of the same check, with the VPN's split tunnel as the first thing to break.

**Not `profiles/hardened` wholesale**: it swaps the allocator and restricts things a desktop
uses, which is why only this subset is here.

## The link silently downshifts to 100 Mb/s, and it is the cable (24/09/2026)

MEASURED while pulling 23.67 GiB off Google Drive: rclone would not pass 10.4 MiB/s, and the HDD
receiving it sat at 3.4% utilization, so neither the disk nor the remote was the limit. `enp7s0`
read `speed=100` in sysfs, on an `r8169`, which is a gigabit Realtek.

The kernel had been naming the cause every single time:

```text
Link is Up - 1Gbps/Full - flow control rx/tx
Link is Down
Generic FE-GE Realtek PHY: Downshift occurred from negotiated speed 1Gbps
to actual speed 100Mbps, check cabling!
Link is Up - 100Mbps/Full (downshifted)
```

**There is no 100 Mb/s port in this story.** Autonegotiation SUCCEEDS at 1 Gbps, both ends agree,
and only then does the PHY fail to sustain it and fall back on its own. 1000BASE-T uses all four
pairs in both directions while 100BASE-TX uses two, so one bad pair trains at gigabit, fails, and
lands at 100 with no error surfaced above the driver.

It is recent, and it is getting worse. The journal reaches back to 01/08 and the FIRST downshift
is **15/09 19:50**:

| day   | downshifts |
| ----- | ---------: |
| 15/09 | 1          |
| 21/09 | 1          |
| 22/09 | 1          |
| 23/09 | 2          |
| 24/09 | 1          |

Six weeks with none, then six in nine days, and one or more on each of the last four. That shape
is a cable or a connector degrading, not a setting that changed.

**Two measurements already in this repo are only readable with this in hand.** The first restic
snapshot, on 05/08, moved 23.6 GiB in 15 min, which is 215 Mbps and impossible at 100 Mb/s. And
the 535/447 Mbps in the BBR section above was taken on 19/09, in between two downshifts. So a
throughput number from this link is only meaningful next to what `enp7s0`'s `speed` said at that
moment, and any figure measured between 15/09 and the fix is suspect by default.

### `ethtool` closed it, and it is an OPEN PAIR and not noise (24/09/2026)

Three lines settle the whole thing:

```text
Advertised link modes:                1000baseT/Full
Link partner advertised link modes:   1000baseT/Full
Speed: 100Mb/s
```

Both ends OFFER gigabit, autonegotiation is on, and the result is still 100. When the two ends
agree and the outcome disagrees with both, what is left is the medium.

The error counters narrow it further, by being EMPTY: `tx_errors`, `rx_errors`, `align_errors` and
`tx_underrun` are all 0. That rules out noise. The reason is geometric: 100BASE-TX uses only pairs
1-2 and 3-6, so the counters are clean because the two pairs currently carrying traffic are fine.
The fault is in the other two, the ones only 1000BASE-T ever touches, which means **pins 4, 5, 7 or
8**: an open pair or a bad contact, not a noisy cable. A broken RJ45 tab, a half-seated connector,
a bad crimp on one pair or a pinched run all produce exactly this.

**`ethtool --cable-test` is NOT available here**, which is worth writing down because the command
exists and looks like it should work: `netlink error: PHY driver does not support cable testing`.
The PHY binds to `Generic FE-GE Realtek PHY`, the fallback driver, and TDR lives only in the
model-specific Realtek PHY drivers. So there is no software way to name the guilty pair on this
machine, and the diagnosis above is as far as it goes without a cable in hand.

The order of elimination, cheapest first: the CABLE, then another port on the router, then the NIC
or the wall jack. Every link event brings it back up at 1 Gbps before it degrades again, so
`ip link set enp7s0 down && ip link set enp7s0 up` buys gigabit back for a while and proves
nothing about the cause.

`ethtool` was not installed here, which is the other half of why nine days went by with the
machine at a tenth of its link and no way to ask it why. It is in `modules/nixos/packages.nix` now.

## Wake-on-LAN was armed on the wrong end

Found on 10/08/2026, and the symptom was invisible. The router had ALL the pieces to wake this PC
(the `/usr/bin/wake-desktop` script, its NOPASSWD rule, and the target MAC `7c:10:c9:a1:f4:e5`,
which matches this `enp7s0`) and nothing happened, because the RECEIVER was disarmed. Measured:
`Wake-on: d`, with `Supports Wake-on: pumbg`, so the `g` for magic packet exists on the card.
Three correct pieces pointing at a fourth that does not listen. It raises no error anywhere, it
just does not wake.

**Declarative and not `ethtool -s enp7s0 wol g`**: the r8169 RESETS WoL on every boot, so the
imperative form is lost on the next reboot, which is exactly when it is needed. The option becomes
`linkConfig.WakeOnLan`, applied by udev on every link up.

**It does not cover a power outage**, and that is the misunderstanding to avoid: a real cut takes
away the +5VSB and the NIC loses the armed register. For "the power went out" the answer is the
BIOS (*Restore on AC Power Loss* = Power On), which this repo does not reach. WoL serves a NORMAL
shutdown, which is the common case.

NetworkManager has its own `connection.wol`; its default is not to touch it, but if it ever resets
on a link change the symptom is WoL working right after boot and stopping later, which only shows
up by actually powering off and sending the packet.

A contrast worth keeping: [`wake-workstation`](../../../modules/home/network/fai-workstation.nix) solves the SAME
problem and could NOT be declared, because there the receiver is somebody else's Ubuntu and the fix
is netplan by hand. Here the receiver is this machine.

## Dynamic DNS: one anchor, one wildcard, and it runs on the ROUTER

`ssh.<domain>` points at the current public IP, so `ssh …@ssh.<domain>` works from anywhere with
no VPN. `proxied=false` means a DNS-only record, because SSH does not go through Cloudflare's HTTP
proxy.

**That record is the whole zone's IP anchor, and the only one the DDNS touches.** The services do
NOT each get a record: the zone uses a `*.<domain>` WILDCARD CNAME pointing here, so a new
subdomain works with no DNS work at all. That is what made my brother's `cesar-ssh.<domain>`
resolve correctly before anybody had configured anything for it.

**Do NOT add `*.<domain>` to the DDNS.** Tested on 07/08/2026: a DDNS client only knows how to
create and update an A record, and the API refuses with code 81054 (`A CNAME record with that host
already exists`). The wildcard has to stay a CNAME, and the rule outlived the move below because it
belongs to the API, not to the client.

### Why it moved off this machine (18/08/2026)

It used to be `services.cloudflare-dyndns` here. It is now `ddns-scripts` on the OpenWrt
([`hosts/cudy-wr3000/uci/ddns.conf`](../../../hosts/cudy-wr3000/uci/ddns.conf)), and my brother is the reason: his PC is
now reachable from outside through THIS same anchor, so a DDNS that only refreshes while this
machine is awake made his access depend on mine being on. The router is up whenever the internet
is, which is the definition of when the record needs to be right.

It cost 104 KB of the router's `/overlay` (measured: 1392 KB free before, 1288 KB after), against
the 15-25 MB that made nxBender not fit. Same flash, opposite verdict, and the difference is one
order of magnitude in both directions.

Two failure modes died with the move, and neither of them was ever a configuration mistake:

- **The "what is my IP" APIs are gone.** The router carries the public address DIRECTLY on
  `pppoe-wan`, so `ip_source='network'` reads it locally, off `netifd`. Here the client had to ASK
  four external APIs, which is what made it fail on every single boot for a while: it started
  before connectivity existed and deleted its own cache on the way out.
- **The DNS lookup is gone too**, and that one was a trap waiting to spring. `ddns-scripts`
  normally resolves `lookup_host` to learn which IP is registered, and the router's own split-DNS
  answers `192.168.1.10` for anything in this zone, so it would have compared against the wrong
  value forever and pushed an update every cycle. `option use_api_check '1'` asks the Cloudflare
  API for the record instead of asking DNS, and the log says so out loud:
  `Using provider API for registered IP check`.

The token went with it, into `/etc/config/ddns`, where `router-sync` redacts it by name (`password`
is on the fail-safe list). It left sops in the same movement, because nothing here consumes it any
more and a secret with no consumer is legacy (rule 16).

**Do NOT trust `dig` from inside the house to audit this zone.** The router does split-DNS of
`*.<domain>` to 192.168.1.10 and answers BEFORE any external server, including when you point dig
straight at the authoritative one (`dig @bruce.ns.cloudflare.com`). The symptom is a TTL of 0 on
an answer that should come from Cloudflare. It cost an entire investigation on 07/08/2026: the
zone was RIGHT and looked broken. To see the real DNS, go out through DoH, which the router does
not intercept:

```sh
curl -s -H 'accept: application/dns-json' \
  'https://cloudflare-dns.com/dns-query?name=ssh.<domain>&type=A' | jq
```

The public IP does answer from outside: the router has it directly on `pppoe-wan` and forwards
80/443/2222/2223. Proven on 08/08/2026 through Cloudflare's edge. There was a CGNAT scare on 07/08
that proved FALSE; the diagnosis and the three ways that test can lie are in the august history.

### The wildcard POISONS the anchor when a name goes upstream (19/08/2026)

A third case of the same split-DNS mechanism, and the only one that bit back before it was
understood. The work PC became a WireGuard peer, and its client uses the ROUTER as its DNS, which is
what keeps `fai2008.ufscar.br` resolving through the forward already configured there. That makes
`ssh.<domain>` unusable as the tunnel's `Endpoint`: a re-resolution would answer 192.168.1.10 and
point WireGuard at an address INSIDE the tunnel it is trying to build.

The first attempt was one more entry in the pattern above, `server=/vpn.<domain>/127.0.0.1#5053`,
forwarding just that name upstream. It looked right, and it **poisoned `ssh.<domain>` for the whole
house**. The upstream answer for a wildcard name is a CNAME CHAIN, `vpn` to `ssh` to the public A,
and dnsmasq caches every record in it. The cached exact-name `ssh` then beats the suffix rule
`address=/<domain>/192.168.1.10` for the full TTL, 300 s. Measured live: a control name in the same
zone still answered 192.168.1.10 while `ssh` answered the public address.

So the rule is narrower than "longest match wins": **an `address=` never leaves the house, a
`server=` does, and what comes back can overwrite the very override you are relying on.** The fix
was `address=/vpn.<domain>/<public IP>`, answered locally, so no chain returns and nothing is
cached.

The cost is a PINNED address, stale the day the WAN IP changes, which is exactly what the DDNS
exists to prevent. It is acceptable only because the failure is narrow and recoverable: from outside
the name still resolves through Cloudflare, so the tunnel comes back, and the stale answer only
bites a re-resolution that happens while the tunnel is already up. The structural fix is an open
item.

### The apex leaves the override, and IPv4-only clients stop breaking (09/10/2026)

`v1cferr.dev` itself did not open from `pc-trampo` over the tunnel. The suffix rule
`address=/<domain>/192.168.1.10` matches the APEX too, and Caddy only holds `*.<domain>`, so the
TLS handshake failed against this machine. At home it LOOKED fine by accident: the override only
answers A, the router passed the public AAAA through, and the browser went to Cloudflare over IPv6.
The tunnel is IPv4 only (`AllowedIPs` has no v6), so the work PC fell back to the A record. Measured
from here: `curl https://<domain>` gave 307 over IPv6 while `curl -4` died with exit 35.

The fix is dnsmasq's subdomain-only form (2.86+, the router runs 2.93):
`address=/*.<domain>/192.168.1.10`. The apex now goes upstream like any other name, and its public
answer is plain A records from Cloudflare with no CNAME chain, so the cache poisoning above cannot
repeat through it. Verified with `dig @192.168.1.1`: the apex answers the public addresses, a
control name and `ssh` still answer 192.168.1.10, and `cesar-ssh`, `vpn` and `dotfiles` are
unchanged.

### The MCP portal leaves the override too (01/01/2027)

Signing ChatGPT in to `mcp.<domain>` ended twice on "Subdomain not configured", which is this
machine's Caddy. Cloudflare serves that name, but the override answered A with 192.168.1.10 and let
the public AAAA through, so whether the login worked depended on the browser picking IPv6. Measured:
`curl -6` gave 401 from Cloudflare and `curl -4` gave 404 from here.

The fix is the pattern `www` and `dotfiles` use, `server=/mcp.<domain>/127.0.0.1#5053` and `#5054`,
in `server` and in `doh_backup_server`. The public answer is plain A records with no CNAME chain, so
it cannot poison the cache. Afterwards `curl -4` gives 401, and `memory`, `commerce`, `ssh`,
`jellyfin` and `cesar-ssh` answer as before.

Testing a rule like this on a local dnsmasq needs a mock upstream: the router redirects all DNS in the
house to itself, so a query to 1.1.1.1 from here comes back with the override already in it.

## The third machine on the tunnel, and the first one that leaves

22/08/2026. My mother's ThinkPad T480 is peer `10.10.10.6`, and unlike `celular` or
`pc-trampo` it is going to live in another house. What belongs here is the network's half; the
Windows side has a repo of its own, on the machine.

**The reach is cut at the ROUTER, not at her end.** `firewall.wg_t480` REJECTs wg to lan for source
`10.10.10.6` and leaves lan to wg untouched: I reach her, she reaches nothing of mine. It cannot
live on her side, and that is not a preference. WireGuard's crypto-routing is bidirectional, so the
`AllowedIPs` range that lets MY packets IN is the same one that would let her OUT. Narrowing it
there would cost exactly the access the rule exists to protect.

**Since 01/01/2027 that is true with no exception.** Until then `WG-t480-allow-desktop` sat above it and
let her into this desk, and nothing stopped her from the other VPN devices: from her laptop, in another
house, `mcps.v1cferr.dev` answered 200. That rule is gone, and `firewall.wg_t480_wg` REJECTs wg to wg for
the same source. Measured from her side right after: this desk refuses, and her internet, which leaves
through this house, still answers. From here, SSH, RDP and Sunshine on `10.10.10.6` still open. So the
peer stays: deleting it would take her internet down with it while her tunnel is on.

**`proto` is not optional in that rule**, and the first version of it was wrong. With no `proto`,
fw4 renders TWO rules, `meta l4proto tcp` and `meta l4proto udp`, and everything else, ICMP
included, walks past them into the `accept_to_lan` right below. `proto='all'` renders a single
`ip saddr 10.10.10.6 ... jump reject_to_lan`. It is trap 1 of the section above in a new costume:
the config looked complete and the ruleset said otherwise.

**REJECT and not DROP**, the same choice as the FAI anti-loop rule: an ICMP unreachable makes
whatever she is running fail right away instead of hanging.

**The rule cannot be tested from inside the house, and it answered YES while working.** Measured the
same day: with the machine on the home Wi-Fi, `192.168.1.0/24` is an ON-LINK route on her adapter
and beats the tunnel's two `/1` halves, so a packet to `192.168.1.10` never reaches the router. Ping
and TCP both answered normally with the rule already in place. That is not the rule failing, it is
the test being invalid, and it is the same class of invalid test as pinging the router from home to
measure the tunnel's MTU.

**Her home subnet is a coin flip that can kill the access in silence.** `192.168.1.0/24` is the most
common default there is, and if her router uses it, the on-link route above wins over there too: her
REPLY to my `192.168.1.10` leaves through her own LAN instead of the tunnel. The handshake stays
perfect, `wg show` looks healthy, and SSH and Moonlight simply never answer.

`firewall.t480_snat` is the answer: a MASQUERADE on traffic toward `10.10.10.6`, so she sees the
client as `10.10.10.1` and answers into the tunnel, whatever her house numbers its LAN. Applied the
same day and confirmed in the ruleset, `ip daddr 10.10.10.6 counter masquerade` inside `srcnat_wg`,
with the counter already moving. It also SIMPLIFIES her side: her `AllowedIPs` never needs to carry
my LAN, which is one less range to conflict with whatever her router hands out.

**A MASQUERADE hides the origin, and here that costs nothing**, which is worth stating because it
usually does. Everything that reaches her comes from this house through one tunnel, and Sunshine
classifies `10.10.10.1` as LAN exactly as it classified `192.168.1.10`. If a second machine here ever
needs to reach her and be told apart, this is the line that has to change.

## The exposed port: what the numbers say, and what actually defends it

Port 2222 is open to the world (a port forward on the OpenWrt) WITH passwords enabled, and the
password STAYS: one command from any borrowed machine is the whole point of exposing it, and a
key-only door would cost exactly the access it exists to give.

Measured on 06/09/2026 over the previous 7 days of `journalctl -u sshd`: 3599 failed attempts from
1121 DISTINCT addresses, spread over 991 distinct /24s, and 76 bans by fail2ban. The names tried
are the usual dictionary, `admin` 206 times, `user` 141, `support` 131, `test` 122, `ubnt` 108,
and none of them exists on this machine.

That spread is the finding, and it changes what is worth building. **fail2ban is not the wall
here**: an attack from 1121 addresses that each try three names does not care about a per address
ban. It is a broom for the loud ones, and they are real (two neighbours, `176.53.159.197` and
`.198`, ate 25 and 26 bans in 30 days by themselves). The wall is the ENTROPY of one password,
multiplied by how few guesses each source gets before the door shuts. Every layer below is one of
those two things.

1. **`AllowUsers v1cferr`**, and nothing else is even a candidate: the other name is refused before
   PAM is consulted. It costs nothing today and it is what keeps a future service account with a
   password from silently becoming a second door.
2. **`MaxAuthTries 4`**, down from 6. NOT 3, and the reason is a footgun worth writing down: the
   client spends one try per key the agent offers BEFORE it ever prompts, so a laptop with two keys
   loaded runs out and fails with "Too many authentication failures" on the machine you trust most.
3. **`LoginGraceTime 45`**, down from 120s. Enough to type a passphrase on a phone keyboard, short
   for a bot that opens the connection and sits on it holding a pre-auth slot.
4. **`PerSourcePenalties`**, which is sshd refusing a source BY ITSELF, with no fail2ban in the
   loop. It exists since OpenSSH 9.8 and is ON by default in the 10.5 that ships here, so it was
   already working before any of this (2226 `srclimit_penalise` lines in the same 7 days) with
   defaults that are symbolic: 5s for a failed authentication, 5s for an invalid user. The tuned
   values make an invalid user cost 10min, which is the safe one to stretch, since a legitimate
   login never types a name that does not exist.
5. **An ESCALATING ban**, `bantime.increment`, so the address that comes back after its hour gets
   2h, then 4h, up to a week.
6. **A SLOW jail, `sshd-slow`** (08/10/2026): the same `sshd` filter over a DAY, 8 failures for a
   1-day ban (escalating like the rest). Layers 4 and the 10-minute `sshd` jail interlock badly:
   the invalid-user penalty paces a patient bot to one try every ~10 minutes, which can never put
   4 failures inside a 10-minute window. The glance band's network page showed it on its first
   day: one address tried `suporte` 25 times in 24 hours with 0 bans. Tested before applying,
   `fail2ban-regex` against that day's journal: two addresses over the line (23 and 13 matches),
   nobody from the LAN or the tunnel (both in `ignoreip`).

**The ban count lives in a database that forgets in a day.** `dbpurgeage` defaults to `1d` in
`fail2ban.conf`, and fail2ban's own `jail.conf` says so in a comment right next to the increment
option. With the default, the address that returns tomorrow is a first offender again and the
escalation never leaves its second step, silently. `daemonSettings.Definition.dbpurgeage = "30d"`
is what makes it real, and it has to outlive `bantime.maxtime`.

**All of this can be overdone safely because the tunnel is the way back in.** A ban and a penalty
are both applied to the SOURCE address, and WireGuard arrives as `10.10.10.x`, which is in
`ignoreip` and in `PerSourcePenaltyExemptList`. Locking yourself out of the front door from mobile
data costs a tunnel toggle, not a walk to the machine.

### Three hardenings deliberately NOT applied

- **A lower `MaxStartups`** would hand the flood the win: shrinking the number of concurrent
  pre-auth slots is precisely what a bot needs to fill them and keep the legitimate connection out.
  At ~21 attempts an hour there is no resource here to protect.
- **fail2ban's `aggressive` mode** bans on a pre-auth disconnect, which is what YOUR client does
  when you hit Ctrl-C at the password prompt. Four of those, under the escalation above, is a
  week's ban on the address you are sitting at.
- **`PerSourceNetBlockSize 24`**, grouping penalties per /24, only pays against the clustered pairs
  above. With 1121 addresses in 991 /24s the grouping would almost never meet a second offender,
  and the cost is banning a stranger who shares a CGNAT block with one.

### What is left open, and it is not brute force

500 guesses a day against a passphrase is not a race anybody wins, so the path this does not cover
is a password that LEAKS: typed on the borrowed machine that is the reason password auth is on at
all. The answer to that one is a TOTP on top of it (`security.pam.services.sshd.googleAuthenticator`),
which costs a six digit code per login and flips `KbdInteractiveAuthentication` back on.

**INSTALLED on 06/09/2026**, and the precondition was never the config: it waited on a working
Moonlight, because every safety net for this change has to be a path that does NOT depend on sshd.
Applying it while the only way in is the very thing being changed is the version of this that can
cost the machine.

The order that makes it safe from far away, cheapest step first:

1. **A key from the device in your hand, applied and TESTED first.** Publickey does not run the PAM
   auth stack (only `account` and `session`), so a broken TOTP is incapable of closing that door.
2. **`google-authenticator -t -d -f -w 3 -r 3 -R 30 -e 5`**, which only writes
   `~/.google_authenticator` and changes no service. `-w 3` and NOT `-W`: the minimal window accepts
   only the current 30s step, and a second of delay typing on a phone is enough to lose it.
3. **The config, with the session left open.** `sshd.service` carries `KillMode=process`, so the
   restart a `switch` performs does not kill the session applying it.

Two traps found reading the module, both silent:

- **`PasswordAuthentication = false` also removes `pam_unix`.** The sshd module derives
  `security.pam.services.sshd.unixAuth` from it (`sshd.nix:879`), so the obvious "the password now
  comes through PAM" ends with `keyboard-interactive` asking ONLY for the six digits. The password
  stays `true` and the gate is `AuthenticationMethods = "publickey keyboard-interactive:pam"`.
- **There is no per source exemption for free.** With `UsePAM yes` the `password` method runs the
  whole PAM auth stack, so a `Match Address` giving the tunnel `password` still meets a `required`
  google_authenticator and fails. The exemption has to live inside the PAM stack, as below.

And two that only showed up in the first real login from the phone, the same day:

- **`LoginGraceTime 45` does not survive a second prompt.** It was sized for typing one password;
  the TOTP asks for two things and four connections died in `Timeout before authentication` while
  the phone was still being typed on. Back to the 120s default, which is the number this trades
  against bots holding pre-auth slots, and the trade is worth it now.
- **A client that stores the password answers the FIRST prompt by itself.** The signature in the
  journal is unmistakable: `pam_unix ... authentication failure` in the SAME second as the
  connection, with `Accepted google_authenticator` arriving 37 seconds later. The password is not
  wrong at the keyboard, it is wrong in the client's vault, and the fix is on that side. It costs
  an authentication that reads as "the code is right and it still refuses me".

fail2ban keeps working through all of this: its filter matches `Failed <cmnfailed>`, and `cmnfailed`
resolves to `\S+`, so `keyboard-interactive/pam` counts exactly like `password` did.

### From home and the tunnel the code is not asked

Since 23/12/2026 my user logs in with the password alone from the LAN and the WireGuard range; from
anywhere else the code stays. A `pam_exec` rule sits right before google_authenticator, runs
`ssh-at-home` and, for `v1cferr` coming from those two ranges, jumps over that one rule. It is by source because 2222 is
open to the world and `v1cferr` is its only password user: dropping the code for the user alone
would drop it for the internet too. The router's DNAT keeps the real source address (the failed
attempts above come from 1121 of them), so nobody outside looks like the LAN.

The cost: from the LAN or the tunnel one password is the whole door, and neither fail2ban nor
`PerSourcePenalties` counts failures there, since both exempt those ranges. A compromised device in
the house can guess, or replay a leaked password. IPv6 is not in the list, so it still asks.

**Not `pam_access`, because it fails OPEN**: a rules file it cannot parse matches nothing, and no
match is a yes. The first version had a malformed file and let everybody skip the code; the drill
caught it on 23/12/2026, before it was applied. The script says yes only to an exact match, so a
failure in it asks for the code.

`nix build .#vm-ssh` is the proof, with real logins: no code from the LAN and the tunnel, a wrong
password refused there, another user still asked, and from outside a refusal with a wrong code and a
login with the right one. Run it before touching sshd's PAM stack.

## The alert is the only DETECTION here, and everything above it is prevention

Added 13/09/2026, out of the router audit
([`../../guides/router-hardening.md`](../../guides/router-hardening.md)), which found the same gap
on both machines: a great deal of prevention and no way to know whether any of it failed. A
successful login left no trace anybody reads.

`pam_exec` fires `/etc/pam-exec/ssh-login-alert` on `open_session`, and the script pushes through
`notify` for everything that is not the house. The ranges come from `my.net.lanSubnet` and
`my.net.vpnSubnet`, the SAME pair sshd exempts from penalties and fail2ban from bans, so widening
either cannot leave this behind.

**The tunnel is reported and LABELLED, and the first version skipped it, which was wrong.** It
looked symmetric with the sshd and fail2ban exemptions, and the exemptions are about not PUNISHING
a trusted source, which is a different question from not TELLING me about it. The first real login
after shipping it arrived from `10.10.10.4` on 14/09/2026, `pc-trampo`'s tunnel address, because a
machine outside the house had hopped through that peer: the detector stayed silent on the path
actually used. It now sends `through the tunnel` at `default` priority and `from outside` at
`high`, and only the home LAN is silent. An attacker holding a WireGuard key had been invisible to
it too, which is the half that mattered more.

**Why PAM and not a journal tail.** A watcher on `Accepted ...` in the journal needs a daemon that
can die quietly, and a dead watcher is worse than none, because it reads as "nothing happened".
PAM cannot be silently absent: it is in the login path.

**Why `systemd-run --no-block` and not calling `notify` directly.** A PAM session hook is
SYNCHRONOUS, and `notify` carries `--max-time 10`, so a bad day at ntfy.sh would add up to ten
seconds to every login from outside. The transient unit also puts the push outside the session's
cgroup, where a fast logout cannot kill it half sent, and it gives the automation one explicit
owner, which is rule 15.

**Three traps found building it, all at eval or build time:**

- **A `settings` key cannot hold a store path.** The rule DERIVES `args` from `settings`, so
  defining `args` clashes, and the program has to arrive as a bare `settings` key. But a key is an
  attribute NAME, and Nix refuses one that refers to the store:
  `error: the string '/nix/store/...-ssh-login-alert/bin/ssh-login-alert' is not allowed to refer
  to a store path`. Hence `environment.etc."pam-exec/ssh-login-alert"`, a stable path with no
  context, which pam_exec follows as a symlink without complaint.
- **`notify` had to stop being a home-manager package.** A system module cannot reach one (rule 4),
  so the script moved to [`../../../pkgs/notify/package.nix`](../../../pkgs/notify/package.nix) and is exposed
  through the local overlay. `modules/home/shell/ntfy.nix` is now the consumer that puts it on the PATH,
  which is rule 11: one owner, two readers.
- **`exit 0` at the end is not decoration.** `optional` already keeps a failure from blocking the
  login, and the explicit exit is the second lock, because a hook that can cost the exposed SSH is
  not worth having at any price.
- **The first version swallowed its own failure, and that was a real defect.** `--quiet` silenced
  systemd-run, `|| true` silenced its exit code, and the script returned 0 regardless, so a broken
  queue would have produced exactly the silence this hook reads as "nothing happened". That is the
  argument used two paragraphs up to choose PAM over a journal tail, reproduced by accident. The
  `|| true` is now a `logger -t ssh-login-alert -p auth.warning`, so the failure lands in the
  journal where `journalctl -t ssh-login-alert` finds it.

**Verified before switching, and the first attempt at verifying it was WORTHLESS.** Running the
script with a LAN address and seeing exit 0 proves nothing, since BOTH branches end in exit 0. What
separates them is `bash -x` and looking for `systemd-run` in the trace: `192.168.1.40` and
`10.10.10.3` never reach it, `45.7.16.59` does. Same lesson as the router that day, for the third
time: measure the effect, never the intention.

## The second exposed port is not this machine

`2223` lands on my brother's Windows 11 (`192.168.1.40`), not here, through
`firewall.ssh_cesar` on the OpenWrt. He asked to drive Claude Code from his phone
from anywhere, the same way I do. The Windows side and the security trade live in
[`cesar-windows-manual-steps.md`](../../guides/cesar-windows-manual-steps.md);
what belongs HERE is the part that is the network's:

**The DDNS did not have to learn a new name.** `cesar-ssh.<domain>` resolved
correctly before anything was configured, because the zone's `*.<domain>` CNAME
already points at the anchor. That is the wildcard from the section above paying
for itself: a SECOND host on the same public IP costs one port, not one DNS
record, and nothing new can go stale.

**The split-DNS did have to learn it.** `address=/<domain>/192.168.1.10` was
answering for that name too, so from inside the house the command would have hit
THIS machine, quietly and with a confusing error. The fix is one more entry,
`address=/cesar-ssh.<domain>/192.168.1.40`, which wins by dnsmasq's longest match
without touching any other subdomain. That is also why the forward keeps the same
port on both ends (`2223` to `2223`, not `2223` to `22`): with the name resolving
straight to the LAN address at home and to the public IP outside, only a matching
port number gives him ONE command instead of two.

**fail2ban does not cover it**, and cannot: it reads THIS host's journal, and that
sshd is another machine's. What replaces it is Windows' own account lockout plus
`limit='30/minute'` on the redirect, which fw4 supports directly on a `redirect`
section (`redir.limit` in `/usr/share/ucode/fw4.uc`) and renders inside the DNAT
rule, so there is no companion rule to keep in sync. It brakes, it does not ban,
and it is global rather than per source.

**For five days it was also the only machine with a DNS of its own.** He asked for
Reddit blocked on his PC (29/08/2026) and asked to be unblocked again
(03/09/2026). On this router that meant a second dnsmasq instance plus an nft
chain running BEFORE the force-DNS redirect, because a rule written in UCI lands
after it and never matches. None of it is installed today. The shape, the
measurements and the teardown order, which is the part that can cost that machine
its DNS entirely, are in
[`per-client-dns-block.md`](../../guides/per-client-dns-block.md).

## The FAI gateway: the counterpart is not declarable

`fai-gateway.nix` lets the home LAN reach FAI through `ppp0`. The request was "put the VPN on the
router", and that DOES NOT FIT: measured on 12/08/2026, the Cudy WR3000 has 1.3 MB free in
`/overlay` (of 6.1 MB, 78% used) and no python3, while nxBender is Python plus requests plus
pyroute2 plus configargparse plus colorlog, 15-25 MB on OpenWrt. Short by an order of magnitude.

So the tunnel stays here and this machine becomes the gateway. **MASQUERADE is mandatory, not an
optimization**: FAI has no route back to `192.168.1.0/24`, so with the NAT everything leaves as
ppp0's address, which is the only one FAI knows how to answer.

**FORWARD needs an explicit ACCEPT** because Docker sets the policy to DROP whenever it manages
iptables, and this host has docker0 plus two bridges. The `nat` module does not cover that: it only
hangs the `nixos-filter-forward` chain, which exists for port forwards.

**The anti-loop rule**, diagnosed on 13/08/2026, and the symptom did not look like this at all.
With the VPN OFF the router still sends FAI's ranges to 192.168.1.10 (its static route is fixed and
knows nothing about the tunnel); with no ppp0 this machine has no specific route, so it sends the
packet back out the default, back to the router, which sends it back here. A LOOP until the TTL
dies, and the user sees "The connection has timed out" after 15s with no hint that the cause is the
VPN being down.

`! -o ppp0` and not `-i enp7s0 -o enp7s0`: the condition that matters is "traffic for FAI that is
NOT entering the tunnel", regardless of where it was going to leave, and it names no NIC, so it
survives a card swap. REJECT and not DROP, on purpose: the ICMP net-unreachable makes the client
fail RIGHT AWAY with "no route to host" instead of hanging, which is the best possible for the
hosts that only answer through the tunnel.

### The public face stays on the default route (29/09/2026, redone 13/10/2026)

The note above used to say the site cannot work without the VPN, "measured: neither .236 nor
.229 accepts a connection from outside". **Half of that was wrong, and the wrong half is the
public site.** FAI filters by COUNTRY, so a probe from abroad times out on everything; from a
Brazilian vantage (check-host.net `br1`, 29/09/2026) the split is clean:

| host                                                    | from a Brazilian IP, no VPN             |
| ------------------------------------------------------- | --------------------------------------- |
| `.236`, every `*.fai.ufscar.br` name (it is a wildcard) | 80 and 443 OPEN, `sistemas` answers 200 |
| `.229` workstation, `.248` fai-vm                       | refused                                 |
| `.247`, `.252` AD DNS                                   | timed out                               |

So the router's old `fai_r6` (the whole /25 to this host) was taking `sistemas.fai.ufscar.br`
down with the VPN for EVERY device in the house, this one included: this host's own packet goes
out the default, the router hands it back, and the anti-loop REJECT kills it.

**The first fix lasted eight days.** It was a longest-prefix exception, `fai_pub1`:
`200.136.209.236/32` on interface `wan`, no gateway. A route bound to `wan` lives and dies with
the PPPoE session, and when the session was rebuilt on 07/10/2026 (the router reboot plus the
`ifup wan` of the Battle.net checkpoint) netifd did not put it back, while every route bound to
`lan` survived. The /25 won again and the site timed out with no change anywhere in config.

**So the logic is inverted.** The router no longer sends the public /25 here at all: `fai_r6`
through `fai_r9` are /32s on `lan` for the four hosts that only answer through the tunnel, the
ones in the table above. Everything else in the /25 rides the default route, so the public face,
and any public address FAI adds later, needs no entry and survives any reconnect. The private
/24s keep their `fai_r1`..`fai_r5`. With the VPN up nothing changes for this host: the IPCP
installs the whole /25 on `ppp0` for its own traffic.

The price is an internal host in the /25 that is NOT listed: this host still reaches it through
`ppp0`, the rest of the house does not. The list is `faiTunnelHosts` in `fai-gateway.nix`;
`router-ssot` checks the `fai_r*` set against the private `faiSubnets` plus those /32s, and
`fai-routes-check` flags an entry the tunnel no longer carries. Before adding one, probe it from
Brazil, never from abroad.

The static routes and the split DNS live in the router's UCI, and
[`router.nix`](../../../modules/nixos/network/router.nix) refuses to push on purpose. The commands are in
[`../guides/fai-gateway-router.md`](../../guides/fai-gateway-router.md).

### `faiSubnets` mirrors THEIR routing, so the divergence is checked (19/09/2026)

The anti-loop REJECT rules need the FAI ranges written down, and that list is not mine: it
arrives in the IPCP and FAI can change it without anything here moving. A list that mirrors
somebody else's data with nothing reconciling it is rule 16's drift, the same shape the router
mirror has, and the same answer applies: make the divergence detectable.

`fai-routes-check`, with the tunnel UP, compares the declared list against what `ip route show
dev ppp0` actually holds and reports BOTH directions. A range they added that the list does not
have means traffic that should reach FAI gets REJECTed; a range they dropped that the list still
declares means a REJECT rule standing over traffic that should now go out normally. The second
one is the half nobody notices, which is why it is reported and not just counted.

**DERIVING the list instead of declaring it was tried on paper and rejected.** The REJECT rules
exist for when the tunnel is DOWN, and `ip route show dev ppp0` only answers when it is UP, so
deriving means caching the last connection's routes, and a cold boot before the first connect
would have no anti-loop rules at all. That trades a drift risk for a hole in a safety rule. The
interface-shaped alternative (`-i lan ! -o ppp0 -j REJECT`) was rejected for a harder reason: it
would also reject LAN traffic to `virbr0` and `docker0`, which is the KVM guest and the
containers.

It CANNOT be a gate: a build sandbox has no VPN. It is a command, like `router-sync diff`, and
the moment to run it is after connecting.

## LocalSend is opened to the LAN only

`openFirewall = false` against the module's default, and the reason is NOT the internet: the router
forwards 80/443/2222 and the Moonlight ports, and 53317 is on none of those lists.

What would reach it is the VPN. `openFirewall` opens the port on EVERY interface, and with the FAI
tunnel up the whole corporate network would start seeing the service and reading `/info` (device
name, model, fingerprint) with no authentication at all.

The port is repeated in the rule because the module does not expose it as an option (it is an
internal `firewallPort = 53317`). If you change the port INSIDE the app, this rule stops matching
and RECEIVING DIES IN SILENCE: no build error, no log, just "the phone cannot find me".

## Changing the router BY HAND, and the four traps it has already sprung

The mirror is read-only and there is no push tool, so every router change is typed over SSH. Four
things this repo has already paid for, and none of them are about the change itself:

1. **`uci` ACCEPTS what fw4 DISCARDS.** In fw4 a `redirect`'s `src_ip` cannot be a list (in a `rule`
   it can, which is where the wrong version came from). `uci commit` accepts it, `uci show` displays
   it nicely, and fw4 drops the whole section when it generates the ruleset:

   ```text
   Section @redirect[3] (Moonlight-HTTPS) option 'src_ip' must not be a list
   Section @redirect[3] (Moonlight-HTTPS) skipped due to invalid options
   ```

   So a verification that reads `uci show` proves NOTHING: the config was there and the effect was
   zero. Read the EFFECTIVE ruleset with `nft list ruleset`, and know the expected count before
   looking. Measured 10/08/2026.

2. **`sudo` cannot ask for a password when the script arrives on stdin.** `ssh … 'sudo sh -s' <
   script` fails without even prompting, because stdin is the script and not the terminal. Copy
   first, run afterwards, and carry `-t` to force a pty. The same trap in miniature: a one line
   `ssh router 'sudo …'` without `-t` cannot prompt either, which cost a retry on 19/08/2026.

3. **`sudo uci commit` leaves /etc/config as 0600**, which breaks `router-sync`, since it reads UCI
   as the normal user and not as root. Repair with `chmod 644`. Measured 19/08/2026, and written
   down where the tool lives: [`../../../hosts/cudy-wr3000/README.md`](../../../hosts/cudy-wr3000/README.md).

4. **A watchdog for a risky change needs `nohup … &`, never `( … ) &`.** The watchdog exists for the
   case where the change drops your SSH, and that is exactly when a subshell takes the SIGHUP with
   it, so the safety net dies in the accident it was written for.

**What is NOPASSWD here**, measured 19/08/2026 with `sudo -l` and grown since the 10/08 note:
`/sbin/reboot`, `/usr/sbin/nft`, `/sbin/uci`, `/etc/init.d/dnsmasq`, `/etc/init.d/firewall` and
`/usr/bin/wg-status`, plus a blanket `(ALL) ALL` that DOES ask. So a `uci` edit and a firewall reload
need no password while `wg` does, which is worth knowing before writing a one liner that mixes them.
`root@` does not work at all: dropbear has `RootLogin='off'` and `RootPasswordAuth='off'`.

`/tmp` on OpenWrt is tmpfs, so staging a file there does not spend the ~1.3 MB of free flash.

## owfetch: why a script and not fastfetch

`hosts/cudy-wr3000/owfetch.sh`. This router's `/overlay` has ~1.4 MB free out of 6.1 MB. fastfetch weighs
1-2 MB and neofetch would drag bash along on top of that, so either one fills the flash, and a
router with full flash cannot even write its config. This uses only BusyBox: zero installation cost.

Pure ash, no bashisms: no arrays, no `[[ ]]`, no `${var^^}`. The field ORDER mirrors
`modules/home/shell/fastfetch/default.nix` so the two read alike.

**A REAL ESC, and not the literal `\033` sequence**: the colors are passed as an ARGUMENT (`%s`) and
not inside printf's format string. A format with a variable inside is shellcheck's SC2059, and its
reason for existing is real, since a value containing `%` would become a formatting directive. Since
`%s` does not interpret escapes, the `\033` has to arrive already expanded.

It is also the only `.sh` in this repo that runs on SOMEONE ELSE'S machine, which is why the
shellcheck hook covers it, by file type and not by folder; see [`flake.md`](../repo/flake.md).
