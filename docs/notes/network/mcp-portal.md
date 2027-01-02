# mcp-portal

Modules: [`modules/nixos/network/mcp-portal.nix`](../../../modules/nixos/network/mcp-portal.nix),
[`pkgs/mcp-portal/package.nix`](../../../pkgs/mcp-portal/package.nix)

My remote MCP servers, declared once. `my.mcpPortal.servers.<id>` says which loopback port goes out,
under which name and with which tools; the [tunnel](tunnel.md) entry, the expected allowlist and an
hourly check come from it. Why not OpenTofu: [0028](../../decisions/0028-mcp-portal-declared-in-nix.md).

## What an entry holds

| Field       | What it is                                                                       |
| ----------- | -------------------------------------------------------------------------------- |
| the name    | the server's id on Cloudflare, which also prefixes its tools for the client      |
| `subdomain` | the upstream's name; it becomes a `my.ingress` entry with `expose = "tunnel"`    |
| `port`      | the loopback port, serving Streamable HTTP at `/mcp`                             |
| `allow`     | the tools the portal exposes; every other tool and every prompt stays hidden     |
| `contract`  | the catalog the clients were given, a JSON in `pkgs/mcp-portal/contracts/`       |
| `probe`     | one read-only call made for real every hour, and the words it must never return  |
| `tokenFile` | for a server with client tokens of its own: the hourly check's, not the portal's |

An entry opens nothing by itself. Without the DNS record nobody reaches it, and the Access
application goes in before that record ([why the order is the gate](tunnel.md#creating-the-tunnel-once)).

Two mistakes fail the evaluation: an `allow` name that is not in the contract, and any ingress entry
that points at the FAI Basic Memory port.

## Why my notes are read-only from outside

Until 01/01/2027 the portal also gave ChatGPT `bm_write` and `bm_edit`. OpenCommerce joined it that day,
so one conversation could read text that any seller writes and change notes that Codex, OpenCode and agy
read later. A store page with instructions in it could have left some there. I took the two tools out:
the agents on this machine reach the server directly and still write.

Two things it does not solve. A note can still be read and end up inside a store search, and only keeping
the two servers in separate conversations avoids that. And if I miss saving from the phone, the way back
is `context_propose` ([basic-memory](../apps/basic-memory.md#context-mcp-the-repos-own-server-beside-these-two)),
which leaves a proposal for me to review, not the two tools.

## What each piece is called

The ChatGPT plugin was called "Basic Memory" because that was all the portal had. With a second server
behind it the name was wrong, and nothing else followed one pattern. Since 01/01/2027:

| Piece                         | Pattern                 | Today                                                |
| ----------------------------- | ----------------------- | ---------------------------------------------------- |
| the plugin and the portal     | whose it is, and what   | `v1cferr MCP`                                        |
| a server's id                 | product, then its scope | `basic-memory-general`, `opencommerce`               |
| the name a server shows       | Product (scope)         | `Basic Memory (general)`, `OpenCommerce (read-only)` |
| `subdomain`                   | what it does            | `memory`, `commerce`                                 |
| Access app on the public name | `<id> (origin)`         | `opencommerce (origin)`                              |
| service token                 | `mcp-portal-<id>`       | `mcp-portal-opencommerce`                            |

The portal never takes the name of one server, and its description says what is inside and what each
one may do. Keep the plugin's name and the ids short: ChatGPT puts both in front of every tool name.
An id cannot be edited, so a new one means registering the server again: choose it once.

One plugin per server was the other option. It names each thing better and keeps store pages away from
my notes, but costs a portal and a login for each.

Renaming a service token through the API also renews it: the `duration` sent counts from that day.

## The contract

`contracts/<id>.json` is each tool with its required and optional parameters, the ones inside lists and
objects too (`needs[].name`). The gate's `mcp-contract` starts the packaged Basic Memory with no
network and compares, and `mcp-contract-opencommerce` does it for OpenCommerce's remote profile. So a bump that renames
a tool, as 1.1.0 did, fails in the gate instead of in a conversation weeks later. Checked on
01/01/2027 both ways: it passes as it is, and fails with one old name put back.

When a bump changes the catalog on purpose, run the new build on a spare port, then:

```sh
mcp-portal snapshot <port> [token file] > pkgs/mcp-portal/contracts/<id>.json
```

Fix `allow` in the host, rebuild, run `mcp-portal apply`, and refresh ChatGPT (below).

## The hourly check

`mcp-portal-check` runs 10 minutes after a boot and then every hour. By hand: `mcp-portal check`.

| What it looks at                                                                  | Needs the token |
| --------------------------------------------------------------------------------- | --------------- |
| `initialize`, `tools/list` against the contract, and the probe's real call        | no              |
| a server with client tokens refuses a caller that has none                        | no              |
| `/mcp` on each public name with no credential: anything but a refusal is an alarm | no              |
| the portal's allowlist, `default_disabled`, prompts, and undeclared servers       | yes             |
| sync status, and the age of the last good sync (6 hours)                          | yes             |
| an Access application on each name, with no `bypass` and no `everyone`            | yes             |
| service tokens with under 30 days left                                            | yes             |
| a day on which every tool call failed: a client with an old tool list             | yes             |

A finding marked `soft` (a server down, a late sync) must show in 3 runs in a row, since a boot or a
resume heals by itself. The others ring at once. Each one repeats once a day until it is fixed. One
server being down does not stop the checks of the others.

The token is "Cloudflare MCP Read" in Bitwarden, `cloudflare_mcp_read_token` in sops, created on
01/01/2027 with no expiry and only on my account: `MCP Portals Read`, `Access: Apps and Policies Read`
and `Access: Service Tokens Read`. Without it only the first three rows run. A token this narrow gets
an empty list from `/accounts`, so the tool finds the account through `/zones`.

Run with it on 01/01/2027, `plan` said that the portal matches, and `check` reported the day's two
failed ChatGPT calls: the failure this was written for.

What it found also shows on [mcps.v1cferr.dev](mcp-page.md), as one sentence for each finding.

## Changing the portal

`mcp-portal plan` shows the difference and only reads. `mcp-portal apply` writes the allowlist after
a typed `yes`. Both take the token from `CLOUDFLARE_API_TOKEN`; `apply` needs `MCP Portals Write`,
which is why that token is not the one the hourly check holds.

The API's PUT REPLACES the whole list of servers, and a field left out goes back to its default. So
`apply` refuses to run while a server is declared and not registered, or the other way round. It
never touches Access, DNS or service tokens.

By hand, `mcp-portal check` cannot read a root-only client token, so it says that the server's tools
were not checked: `sudo systemctl start mcp-portal-check` covers them.

## Two locks on a server with its own token

Access and the server each want a credential, and both fit in one request: the portal sends the headers
it was given as they are. `cf-access-client-id` and `cf-access-client-secret` open Access, and the
server's token goes in its own header. OpenCommerce takes `X-Ocg-Client-Token` for this, and leaves
`Authorization` free. Without the second lock, any program on this machine could use the server, and a
mistake in Access would be the only thing between it and the internet.

## Adding a server

1. Write its contract and its entry, describe it in the [page](mcp-page.md)'s `catalog.nix`, build, and `rebuild`. The tunnel now knows the name, and nobody
   can reach it yet.
2. Create a service token for THIS upstream, `mcp-portal-<id>`. Each one has its own, so revoking one stops one.
3. Create the self-hosted Access application on the name, `<id> (origin)`: `only me`, plus `Service Auth` with that token.
4. Only then, the DNS route.
5. Register the MCP server (`auth_type: bearer`, the token's two `cf-access-client-*` headers, and
   the server's own `Authorization` header if it asks for one), with `only me (GitHub)` on the
   `mcp` application Cloudflare makes for it.
6. Add it to the portal with `default_disabled: true` and the allowlist IN THE SAME request.
7. `mcp-portal plan` must say that the portal matches.
8. Tell ChatGPT: Reconnect, Refresh, new conversation (below).

Steps 2 to 6 change who can reach what, so they are done by hand or by an agent after my yes, and
recorded in [tunnel](tunnel.md#what-lives-on-the-cloudflare-side-not-declarative).

## Telling ChatGPT about a change

Settings, Plugins, `v1cferr MCP`:

| What changed             | Reconnect  | Refresh tools | New conversation |
| ------------------------ | ---------- | ------------- | ---------------- |
| a tool or its parameters | no         | yes           | yes              |
| a new server             | yes, first | yes           | yes              |

**Reconnect** is in the `...` menu of the connected account. It opens the portal's page with every
server and a box for each: tick them and continue. Disconnecting first is not needed.

A new server needs it because the portal keeps the list of servers with each sign-in. On 01/01/2027
OpenCommerce was `ready` on the portal, ChatGPT had done its Refresh, and it still saw only Basic
Memory: `portal_list_servers` listed one server, and `portal_toggle_single_server` answered `not found
or no longer authorized`. After the Reconnect it saw the 9 and 7 tools, plus the portal's own 3.

Then prove it with the server's log, not with the answer's text. For OpenCommerce:
`journalctl -u opencommerce-gateway-remote | grep 'remote call'`, client `portal`. The `run` in that
line goes out in `_meta`, which ChatGPT does not show to the model, so match by tool, order and time.

## ChatGPT keeps its own copy of the tool list

**On 01/01/2027 ChatGPT could not read a note, and nothing on this side was wrong.** It called
`list_memory_projects` and `search_notes`, the names from before Basic Memory 1.1.0 (06/12/2026).
Measured that day, from the inside out:

| Layer                  | State                                                                       |
| ---------------------- | --------------------------------------------------------------------------- |
| Basic Memory on 8765   | 16 `bm_*` tools; the old names answer `Unknown tool`; real calls worked     |
| Cloudflare's last sync | `ready`, the same 16 tools, 17:11 UTC                                       |
| The portal's allowlist | the nine `bm_*` tools, `default_disabled: true`                             |
| The portal's calls     | 2 that day, both errors, none in the 7 days before; none reached the server |
| ChatGPT                | the old names, still there after a new OAuth login at 17:29 UTC             |

So signing in again does not refresh the list. In ChatGPT, open the connection under Plugins, choose
**Refresh**, and start a NEW conversation
([OpenAI's steps](https://developers.openai.com/plugins/deploy/connect-chatgpt)). Every change to
`allow` or to a contract needs the same.

It worked the same day: after the Refresh the portal counted three successful tool calls, the first in
the week, and the hourly check went back to zero findings.
