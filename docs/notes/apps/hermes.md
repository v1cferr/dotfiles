# Hermes Agent

`modules/nixos/services/hermes/`, from upstream's NixOS module (flake input `hermes-agent`). It is
the everyday personal agent. The design and its threat model live in the context repo
(`docs/hermes-agent.md`, ADR 0013); this note covers how this machine runs it.

## Its own user, not mine

It runs as the `hermes` system user, with its state in `/var/lib/hermes`. The `hermes` command on
PATH is a wrapper that runs the real CLI through `sudo -u hermes`. A sudo rule allows exactly that
command without a password. So every tool the agent runs carries that uid's limits:

- **No home:** `ProtectHome = true`, and `/home/v1cferr` is not readable by `hermes` anyway.
- **Loopback, by who answers:** on `lo`, a TCP connection the `hermes` uid opens gets a connmark,
  and its SYN-ACK passes only from a listener owned by `hermes` or from the context server (8770),
  llama-swap (9292), SearXNG (8888) and the commerce gateway (8085). Anything else is dropped, so the connect times out: Basic Memory (8765
  and FAI's 8766), Caddy, the FAI gateway, Orca's and OpenCode's servers. Traffic to this
  machine's LAN address also leaves through `lo`, so that is covered too.
  A destination-port list was the first design, and it broke Hermes itself (12/12/2026): its
  gateway, watchdog and login callback listen on OS-assigned ports, and the CLI got
  ConnectionRefused from its own gateway. Opening the ephemeral range instead would have
  reached Orca and OpenCode, which listen there and run commands as me.
- **Internet:** open, because its providers live there.

Files cross to me through `/var/lib/hermes-exports` (mode 2770, group `hermes-exports`: Hermes
and me). I am NOT in the `hermes` group: the module makes the Hermes home group-writable (2770),
and Hermes refuses to reach its own gateway when that group has another member, who could swap
its control socket. Found on 13/12/2026, when `hermes webapp` stopped at "writable by another
user". The old `/var/lib/hermes/exports` was empty and stays behind, unused.

## The provider chain

| Order | Provider                               | Model               | When it is used                                  |
| ----- | -------------------------------------- | ------------------- | ------------------------------------------------ |
| 1     | `openai-codex` (ChatGPT subscription)  | `gpt-6.1-sol`       | always first                                     |
| 2     | `anthropic` (API key, prepaid credits) | `claude-sonnet-5-6` | the primary answered 429, 5xx or an auth failure |
| 3     | `openrouter`, zero data retention      | `kimi-k3.1-pro`     | Anthropic failed as well                         |
| 4     | `custom`, llama-swap on loopback       | `qwen3.5-9b`        | OpenRouter failed as well                        |

`fallback_providers` is native to Hermes. Each new message starts again from the primary.

**Why Claude comes before OpenRouter (31/12/2026).** The Anthropic account has credits to spend,
and OpenRouter's balance is small and not topped up on a schedule. It takes an API key
(`anthropic_api_key`, the one the context project uses), never the Claude subscription: Hermes
offers that OAuth, but Anthropic
[does not permit it](https://code.claude.com/docs/en/legal-and-compliance) in third-party apps.
Any other Claude model is a pick in the Webapp. Measured the same day on the pinned Hermes, in a
scratch home: `claude-sonnet-5-6` and `claude-opus-5-6` both answered. This route has no ZDR
switch like OpenRouter's: it follows the API account's own retention terms.

**Why Gemini is reserved (12/12/2026).** Google allows the subscription outside agy only for AI
Ultra, as a pilot that ends on 09/01/2027, under the unpaid-services terms with no ZDR. The plan
here is AI Pro. OpenRouter has no ZDR endpoint for Gemini's own models either, only for the open
Gemma ones. The entry is a comment in the module, ready for Ultra.

**ZDR on OpenRouter** comes from the account setting (`openrouter.ai/settings/privacy`, ZDR only,
every group) plus `provider_routing.data_collection = "deny"`. Hermes has no per-request `zdr`
flag for OpenRouter, so the account switch is what enforces it.

## Its own nixpkgs

The `hermes-agent` input follows a separate `hermes-nixpkgs`, pinned to the rev in Hermes' own
`flake.lock`. Without that input, Nix merges Hermes' `nixpkgs` into this repo's (same URL), and
the package fails to build: on 12/12/2026 a patchelf patch it carries did not apply to our
nixpkgs, which took ffmpeg, node, pnpm and Hermes with it. With its own rev it builds, measured
the same day. Both are pinned by rev in `flake.nix`, so `nix flake update` does not move them;
to update, take the new Hermes rev and the `.nodes.nixpkgs.locked.rev` from its `flake.lock`.

## Memory and context

- **MCP:** the context repo's server, over HTTP with the bearer token (`context-mcp-http`, see
  [basic-memory](basic-memory.md)). It runs with remote locality, so `restricted` facts stay out
  of every provider, even the local one. The others are `searxng`, below (`google` is off), and
  `opencommerce`, my [commerce gateway](../services/opencommerce.md), where every call asks me.
- **A dropped server goes away:** Hermes' module merges its settings into `config.yaml` and never
  removes a key, so `google`, off in the module since 13/12/2026, was still enabled on 31/12/2026.
  An activation script empties `mcp_servers` right before that merge, so the list is only ours.
- **No Basic Memory:** Hermes does not get it, because that server knows nothing about sensitivity.
- **Approval:** `memory.write_approval` and `skills.write_approval` are on, so its own memories and
  skills wait for me.
- **Off:** the messaging gateway and cron are not configured; the browser and computer-use
  toolsets are disabled.

## Web research

Nothing here is paid beyond the ChatGPT subscription (decided 12/12/2026). Searches come from
several origins, and the model is told to cross them:

| Origin                     | What it is                                                                   | Cost             |
| -------------------------- | ---------------------------------------------------------------------------- | ---------------- |
| `web_search`               | `openai-native`: the Responses API's server-side search, chatgpt.com's       | the subscription |
| keyless ring (rescue)      | Exa, Parallel, Firecrawl, Keenable, anonymous, skipping one that rate-limits | free             |
| `searxng_web_search` (MCP) | the local SearXNG (`modules/nixos/services/searxng.nix`), many engines       | free             |
| `web_extract`              | full page text, through Parallel without a key                               | free             |

- **`openai-native` exists only on the primary.** On the OpenRouter or local fallback the call
  fails, and `web.keyless_rescue` retries that one call on the keyless ring.
- **SearXNG is local, its engines are not.** It runs on `127.0.0.1:8888` with its default engines
  plus Bing, and each query goes from this machine straight to each engine, with no account.
  Measured 13/12/2026: Google (its keyless "google cse" engine, 20 results a query) and Bing
  answer; Brave answered with "http:///go/v1/..." links, useless as citations, so it is off;
  DuckDuckGo, Qwant, Yahoo and the plain "google" engine refused (CAPTCHA, access denied). An
  engine can start or stop answering on any day. Hermes reaches it through
  `mcp-searxng` (only `searxng_web_search`), and the loopback firewall lets the `hermes` uid
  reach its port. Its secret key is made once in `/var/lib/searx-secret`: it signs nothing that
  leaves the machine.
- **Google grounding is off.** `pkgs/google-search-mcp` gives Google results through Gemini's
  grounding, resolving the `vertexaisearch` redirects to real URLs, but on 13/12/2026 Google's
  free tier had it on no model a new key can use: the pricing page marks it "Not available" for
  every Gemini 3 and 4 model, and `gemini-2.5-flash-lite`, the last free one (about 500 a day),
  answers 404 "no longer available to new users". The MCP and the key (`google_search_api_key`,
  an AI Studio key on a project with no billing; not `GEMINI_API_KEY`, which would make Gemini a
  model provider) stay: `googleSearch = true` in `hermes/default.nix` turns it back on. It asks the
  key for its Flash models, passes a query on at 429 or 404, and its errors carry Google's text.
- **Behaviour:** `research-prompt.md` is appended to Hermes' system prompt (search before
  answering what changes, two origins, `grounded-citations`, context proposals only after a yes).
  `skills/research/deep-research` is a skill of ours, loaded through `skills.external_dirs`: plan
  subquestions, `delegate_task` per subquestion, cross-check, a verified cited report.
- **Left out:** paid search keys (Parallel, Exa, Tavily); paid Gemini grounding; a browser for
  the agent.

## Interfaces

- **Webapp** (the main one): the Desktop workspace in a browser, with the CLI's sessions, named
  agents, Routines, the Memory Graph and the MCP servers. The gateway serves it as the `hermes`
  uid on `127.0.0.1:9120`, from the bundle in the store. Open `https://hermes.v1cferr.dev` and
  sign in as `v1cferr` with the password in the Bitwarden item "Hermes Webapp". With the router's
  DNS down, `http://127.0.0.1:9120` still works on this machine.
- **Why a password and not the one-use link:** Hermes spends a launch link only over a
  connection owned by its own uid, and my browser runs as me, so every link answered "already
  used or has expired" (13/12/2026). Its password gate engages only when `webapp.public_url`
  names a non-loopback host, which is the Caddy name below. A host with no `hermes` entry in
  `my.ingress` falls back to `hermes.localhost`, which the browser resolves to 127.0.0.1 itself, so
  the page stays on that machine. Hermes answers only to the one name in `public_url` and to
  loopback, and any other Host header gets a 400. The password reaches
  Hermes through the sops env template (`hermes_webapp_password`); the session-signing key is
  made once in `/var/lib/hermes-webapp-secret`, so a gateway restart keeps the session. Until the
  password is in the vault the Webapp has no working way in. Tested on a scratch gateway with the
  built config: 401 without sign-in and with a wrong password, 200 with the right one, and the
  session survived a restart.
- **Why not Hermes Desktop:** the same workspace, plus a terminal pane and windows, but it runs as
  my own uid, and when it cannot reach the gateway it starts its own backend outside the sandbox.
  On Linux it is a Home Manager Electron build that the flake supports only best-effort.
- **TUI:** `hermes --tui`, for the terminal.
- **Phone:** [Conduit](https://github.com/cogwheel0/conduit), through the same
  `https://hermes.v1cferr.dev`. Next section.

## The phone, through Conduit

Conduit has a Hermes mode of its own, and the Webapp's listener already speaks it. The ingress
entry `hermes` (`hosts/ex-b560m-v5/services.nix`) is `lan`, so Caddy answers 403 to anyone outside
the home network and WireGuard. Away from home the phone needs its tunnel up. It stays `lan`
because whoever signs in runs commands as `hermes`.

In the app: **Hermes Agent**, connection mode **Desktop Gateway**, address
`https://hermes.v1cferr.dev`, authentication **Native** ("Sign In with Hermes"), then the
Webapp's user and password, and the `default` profile.

- **Port 9120, never 9119.** 9119 is the backend for Hermes Desktop: it reports
  `auth_required: false`, with a session token and the loopback bind as its guards and no sign-in.
- **Why not the Responses API mode.** It needs Hermes' API server, one more listener with one more
  key, and it cannot pick a profile or attach files other than images.
- **Measured on 31/12/2026**, on a scratch gateway with the pinned Hermes behind a scratch Caddy
  with this name and gate, making the calls Conduit's source makes: 401 without sign-in and with a
  wrong password, a token from the native (PKCE) flow, 200 on `/api/profiles` with it, and the
  WebSocket open through Caddy with a ticket that works once. Nothing extra in the Caddyfile.
- **Push notifications are off.** They need a third-party plugin inside Hermes
  (`cogwheel0/conduit-hermes-push`), which would run with everything Hermes can reach.

## Turning it on

The module stays inert, with a warning, until the sops secrets `context_mcp_token` and
`openrouter_api_key` are in the vault. Then:

1. `sync-secrets`, then `rebuild`.
2. `hermes auth add openai-codex`. It is a device code, and the token lands in
   `/var/lib/hermes/.hermes/auth.json`. The login reuses the Codex CLI's OAuth client, a risk the
   context repo's ADR 0013 accepts.
3. Check with `hermes mcp list` (the context server, seven `context_*` tools) and the probes in
   the context repo's `docs/nixos-integration.md`.

Rollback: `my.services.hermes = false`. `/var/lib/hermes` stays, so turning it back on resumes.
