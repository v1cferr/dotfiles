# mcp-page

Module: [`modules/nixos/network/mcp-page/`](../../../modules/nixos/network/mcp-page/default.nix), package
[`pkgs/mcp-page`](../../../pkgs/mcp-page/package.nix)

`https://mcps.v1cferr.dev` lists every MCP server of this machine: what each one is, who uses it, how a
request gets there, and what the last check of the [portal](mcp-portal.md) found. It opens from home and
from the WireGuard, with no login. Since 01/01/2027.

## Why its own name, and not mcp.v1cferr.dev/docs

`mcp.v1cferr.dev` is the portal's, and since 01/01/2027 it goes to Cloudflare from inside the house too
([network](network.md)). A path under it would be a page on the internet. `mcps` is an entry of the
[ingress](caddy.md) with `expose = "lan"`: Caddy answers 403 to any other address.

No login means that every device on the LAN or on the VPN can read it. That is why it only ever says
names, addresses and states: no token, no secret's name, and not the text of a finding.

## Where each thing comes from

| On the page                        | Comes from                                                                |
| ---------------------------------- | ------------------------------------------------------------------------- |
| who uses a server, and its file    | each client's own config, as the system evaluates it                      |
| what it is, how it signs in        | `catalog.nix`, by hand                                                    |
| the zone (internet, here, away)    | the portal's list and the address                                         |
| the tools open to ChatGPT          | `allow` and the contract; what each does and whether it writes, by hand   |
| "Worth a look"                     | the check's findings, then what the declarations say                      |
| the state of a server              | the hourly `mcp-portal-check`, only for the ones behind the portal        |
| colors and type                    | `my.theme` and the Geist package, served from here                        |

Nothing about who uses what is typed for the page, so it cannot go stale in silence. Two mistakes fail
the evaluation: a client with a server that `catalog.nix` does not describe, and a tool open on the
portal with no line saying what it does and whether it writes.

"Worth a look" is worked out too: a writing tool that shares the portal with another server, one name
that means two servers, a described server that nobody uses.

Not on the page, because this repository does not declare them: a project's own `.mcp.json`, the
connectors of a claude.ai account, and a server that a Claude plugin brings without a line in `catalog.nix`.

## How it is written

`mcp-page.service` writes plain HTML to `/run/mcp-page`, at boot, at a switch and after every check. The
check is a dynamic user whose folder is private, so its `status.json` comes in as a systemd credential;
before the first one (10 minutes after a boot) the page says that it is waiting. `status.json` holds only
the findings' keys (`opencommerce:down`), and the page turns each into a sentence. The full text stays
in `journalctl -u mcp-portal-check`.

Static files and not an app: there is no process to keep alive, no port and nothing to log in to. And no
script in the browser, so the page needs no sixth language (rule 24) and its policy can refuse all
scripts. The price is no search box: 17 rows and the browser's own find do it.

Three layouts were drawn before this one (a grid, a page for each server, a list by exposure), and on
01/01/2027 I chose to join them: the grid first, the list on top, a page behind each name.

## Two languages

English is at `/` and Portuguese at `/pt/`, each page with a link to itself in the other. The address is
what holds the choice: with no script and no cookie, a bookmark on `/pt/` is how it is remembered.

English is the source. `pkgs/mcp-page/pt-br.json` maps each English sentence to its Portuguese, the ones
in `catalog.nix` too, and the build fails on one that is missing, so neither language falls behind. It is
an exception to rule 17, on purpose: the Portuguese is what the page shows, like the lock screen's, and
the code around it stays in en-US.

## Adding a server

Give it to the client as usual, add its entry to `catalog.nix` and its Portuguese to `pt-br.json`; the build
says so if you forget either.
For one behind the portal, [the portal's steps](mcp-portal.md#adding-a-server) come first.
