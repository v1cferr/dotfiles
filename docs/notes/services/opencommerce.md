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

## What works, and what waits

| Tool                                         | State on 31/12/2026                                                  |
| -------------------------------------------- | -------------------------------------------------------------------- |
| `verify_offer`                               | works on the allowed stores                                          |
| `watch_product`, `list_alerts`, `unwatch`    | on for a page of an allowed store                                    |
| `get_offer`, `price_history`, `list_watches` | on, from the database                                                |
| `search_products`, `recommend_products`      | answer EMPTY: no search provider is configured                       |
| `quote_shipping`                             | absent: it needs a Melhor Envio token                                |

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

## Backup

A `pg_dump` goes to `/var/backup/postgres/opencommerce.dump` before each restic snapshot. To restore:
`sudo -u postgres pg_restore --clean --if-exists -d opencommerce < opencommerce.dump`.

## Checking it

```sh
systemctl status opencommerce-gateway
curl -s 127.0.0.1:8085/readyz
hermes mcp list
```
