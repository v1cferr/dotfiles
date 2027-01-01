# OpenCommerce Gateway

Module: [`modules/nixos/services/opencommerce.nix`](../../../modules/nixos/services/opencommerce.nix).
[opencommerce-gateway](https://github.com/v1cferr/opencommerce-gateway) is my Go service that reads
Brazilian offers and answers with evidence per field, over MCP and REST. It listens on
`127.0.0.1:8085`, with no Caddy entry, and [Hermes](../apps/hermes.md) is its client. It is
pre-alpha, and nothing in it can buy, reserve or pay.

## Native, not its compose

The project ships a compose for development. Here it is a static binary under systemd plus the
NixOS PostgreSQL: no image build at boot, and no database password, since the role logs in by peer
auth over the socket. PostgreSQL listens on no TCP port, because `duo-db` holds 5432. Measured on
31/12/2026: 27 MB of memory for the gateway after four page reads. The compose keeps working
next to it, with its own database, on 8080.

The input is pinned by rev, so `nix flake update` never moves it: `vendorHash` changes with the
project's `go.sum`. To bump, edit the rev in `flake.nix`, build, and take the hash and the
`version` date from the new rev.

## The inherited cluster

`/var/lib/postgresql/17` is older than this service: Immich created it, and it stayed when Immich
was turned off on 30/11/2026. Immich itself was removed on 31/12/2026.

A cluster records the glibc version its text order came from. That one was created on 2.42 and the
system had 2.44 on 31/12/2026, so PostgreSQL refused to create any database (`template database
"template1" has a collation version mismatch`) and the switch failed. `postgresql-collation` now runs
before the setup: it reindexes `postgres`, `template1` and `opencommerce` when their version is old,
then records the new one, so the next glibc bump passes by itself.

## What works, and what waits

| Tool                                         | State on 31/12/2026                            |
| -------------------------------------------- | ---------------------------------------------- |
| `verify_offer`                               | works on the allowed stores                    |
| `watch_product`, `list_alerts`, `unwatch`    | on for a page of an allowed store              |
| `get_offer`, `price_history`, `list_watches` | on, from the database                          |
| `search_products`, `recommend_products`      | answer EMPTY: no search provider is configured |
| `quote_shipping`                             | absent: it needs a Melhor Envio token          |

Search needs either a Lomadee affiliate key (`OCG_LOMADEE_API_KEY_FILE`) or the search through store
sitemaps, still in the project's pull request 25. Until then Hermes finds the pages with SearXNG
and the gateway confirms them.

## The stores

The gateway obeys robots.txt, opt-outs for AI agents included, so a store is only worth listing
after a read through it. On 31/12/2026: KaBuM answered with a verified price; Pichau refuses AI
agents; Terabyte answers 403 to robots.txt itself. Only KaBuM is in.

## Approval

The server is `trust: untrusted` in Hermes, so each call asks first: once, for the session, or always for
that one tool. `/yolo` and `approvals.mode: off` skip the question.

## The remote profile

Module: [`modules/nixos/services/opencommerce-remote.nix`](../../../modules/nixos/services/opencommerce-remote.nix).
`gateway remote` is another process of the same project, for agents that do not run here: seven tools
that only read, a token per client, and no watches, alerts, postal code or REST. It listens on
`127.0.0.1:8081`, runs as `opencommerce-remote`, and is the entry `opencommerce` in the
[MCP portal](../network/mcp-portal.md). The gateway on 8085 never goes out: it holds my watches, and
`watch_product` and `unwatch` write.

**It has a pin of its own**, `opencommerce-gateway-remote`, on the project's own NixOS module. Hermes'
gateway stays on 6af59c7 with its database on schema 3: the newer revision migrates to schema 7, and
there is no way back from that without the dump. One pin would have moved both.

| Piece     | What it is                                                                                                |
| --------- | --------------------------------------------------------------------------------------------------------- |
| stores    | KaBuM and Patoloco, in `stores` (searched through their sitemap) and in `allowedDomains` (pages read)     |
| database  | the local gateway's, as the role `ocg_remote`: it reads the offers table and nothing else, over peer auth |
| clients   | `/var/lib/opencommerce-remote/clients`, a name, a SHA-256 and the tools: `sudo opencommerce-remote list`  |
| `monitor` | the hourly check's client, made once on this machine and root-only                                        |
| `portal`  | Cloudflare's client; its token exists only inside Cloudflare, so losing the file means making a new one   |

`get_offer` and `price_history` only know what Hermes' gateway saw: an outside question is not stored.

**The stores' rules, read on 01/01/2027.** Both robots.txt files allow product pages, and KaBuM's also
says `ai-input=yes`. Patoloco's terms and KaBuM's site policies say nothing about automated access.
KaBuM's full terms could not be read (403 and 404), so that one is not settled. The gateway reads at
most 4 pages of a store for each search, and a store list once a day.

Measured on 01/01/2027 at 3951181, before any tunnel: KaBuM's list took 35 s (85,958 pages), and
"mouse razer deathadder v3" came back in 0.4 s with the wired model in both stores, price and stock
verified on the page. The project's own two-machine test passed, and so did a VM with both gateways,
the role and the check. In it the role was refused on `watches` and `alerts`, and nobody but that user
could log in as it.

**From ChatGPT, through the portal, on 01/01/2027.** Asked for the wired DeathAdder V3
(RZ01-04640100) with web search ruled out, it answered in 11 s with KaBuM at R$ 389.99 and Patoloco at
R$ 618.30, both on Pix and in stock, and said that shipping was unknown. The log has the three calls
behind it, client `portal`, all `ok`: `search_products` in 451 ms, then `verify_offer` twice in
317 ms and 651 ms. Basic Memory answered in the same conversation.

Lomadee stays out: it needs an affiliate key, and its prices are weeks old, so they are never
recommended.

To bump it: compare `api/mcp/remote.json` of both revisions with the project's `mcpcontract diff`, edit
the rev in `flake.nix`, and let the gate's `mcp-contract-opencommerce` say whether a client breaks.

To turn it off: `my.services.opencommerce-remote = false`, drop its `my.mcpPortal` entry, rebuild. Hermes does
not notice. `DROP OWNED BY ocg_remote; DROP ROLE ocg_remote;` takes the role away too.

## Backup

A `pg_dump` goes to `/var/backup/postgres/opencommerce.dump` before each restic snapshot. To restore:
`sudo -u postgres pg_restore --clean --if-exists -d opencommerce < opencommerce.dump`.

## Checking it

```sh
systemctl status opencommerce-gateway
curl -s 127.0.0.1:8085/readyz
curl -s 127.0.0.1:8081/healthz       # the remote profile
sudo opencommerce-remote list        # who may use it
hermes mcp list
```
