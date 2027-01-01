# 0028. The MCP portal is declared in Nix and checked over the API, without OpenTofu

My remote MCP servers are entries of a NixOS option. A small program compares them with Cloudflare
and writes only the tool allowlist. Access, DNS and tokens stay out of its reach.

- **Status**: accepted, to review when a third server goes behind the portal
- **Date**: 01/01/2027

## Context

The tunnel's ingress was declared, and the rest of the chain lived on Cloudflare with a table in a
note as its record. Twice that went wrong in silence: from 28/10/2026 to 07/12/2026 every sync
failed with a 421, and on 01/01/2027 ChatGPT was still calling tools renamed on 06/12/2026
([mcp-portal](../notes/network/mcp-portal.md)). A second server, OpenCommerce, is on its way.

## Options

Read on 01/01/2027:

- **OpenTofu with Cloudflare's provider** (5.30.0). It covers the portal, the servers, the Access
  applications, the policies, the service tokens and DNS, and it imports what exists. Rejected for now:
  the service tokens' secrets and the servers' `auth_credentials` are stored in its state, which
  would need its own encryption and backup next to sops. It would also be a second tool able to
  change who gets in, and a check of the real servers would still have to be written.
- **The dashboard and the note's table**, as it was. Rejected: nothing compares the two.
- **A program that creates everything**, Access included. Rejected: a bug in it could open a server
  to the internet, and a new server is a rare event.
- **Nix for the declaration, the API for the comparison.** Chosen.

## Decision

`my.mcpPortal.servers` owns the names, the ports and the allowlists. The gate compares the packaged
server with the catalog its clients were given. An hourly unit checks the servers, the edge and, with
a read-only token, Cloudflare's side. `mcp-portal apply` writes the allowlist and nothing else.

## Consequences

- Adding a server keeps five manual steps on Cloudflare, each behind my approval.
- There is no state file: Cloudflare is the state, read at each run.
- Two tokens instead of one: the unit can only read, and the one that writes is never on disk.
- The gate covers the servers this repo can start without a database. OpenCommerce needs
  PostgreSQL, so its contract is checked at run time only.
