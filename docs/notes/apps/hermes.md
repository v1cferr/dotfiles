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
  and its SYN-ACK passes only from a listener owned by `hermes` or from the context server (8770)
  and llama-swap (9292). Anything else is dropped, so the connect times out: Basic Memory (8765
  and FAI's 8766), Caddy, the FAI gateway, Orca's and OpenCode's servers. Traffic to this
  machine's LAN address also leaves through `lo`, so that is covered too.
  A destination-port list was the first design, and it broke Hermes itself (12/12/2026): its
  gateway, watchdog and login callback listen on OS-assigned ports, and the CLI got
  ConnectionRefused from its own gateway. Opening the ephemeral range instead would have
  reached Orca and OpenCode, which listen there and run commands as me.
- **Internet:** open, because its providers live there.

Files cross to me through `/var/lib/hermes/exports` (mode 2770, group `hermes`, which I am in).

## The provider chain

| Order | Provider                              | Model           | When it is used                                  |
| ----- | ------------------------------------- | --------------- | ------------------------------------------------ |
| 1     | `openai-codex` (ChatGPT subscription) | `gpt-6.1-sol`   | always first                                     |
| 2     | Gemini (subscription)                 | reserved        | not wired: see below                             |
| 3     | `openrouter`, zero data retention     | `kimi-k3.1-pro` | the primary answered 429, 5xx or an auth failure |
| 4     | `custom`, llama-swap on loopback      | `qwen3.5-9b`    | OpenRouter failed as well                        |

`fallback_providers` is native to Hermes. Each new message starts again from the primary.

**Why Gemini is reserved (12/12/2026).** Google allows the subscription outside agy only for AI
Ultra, as a pilot that ends on 09/01/2027, under the unpaid-services terms with no ZDR. The plan
here is AI Pro. OpenRouter has no ZDR endpoint for Gemini's own models either, only for the open
Gemma ones. The entry is commented in the module, ready for Ultra.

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
  of every provider, even the local one. The only other server is `google`, below.
- **No Basic Memory:** Hermes does not get it, because that server knows nothing about sensitivity.
- **Approval:** `memory.write_approval` and `skills.write_approval` are on, so its own memories and
  skills wait for me.
- **Off:** the messaging gateway and cron are not configured; the browser and computer-use
  toolsets are disabled.

## Web research

Nothing here is paid beyond the ChatGPT subscription (decided 12/12/2026). Searches come from
several origins, and the model is told to cross them:

| Origin                | What it is                                                                   | Cost             |
| --------------------- | ---------------------------------------------------------------------------- | ---------------- |
| `web_search`          | `openai-native`: the Responses API's server-side search, chatgpt.com's       | the subscription |
| keyless ring (rescue) | Exa, Parallel, Firecrawl, Keenable, anonymous, skipping one that rate-limits | free             |
| `google_search` (MCP) | Google through Gemini Flash grounding, `pkgs/google-search-mcp`              | free API tier    |
| `web_extract`         | full page text, through the same keyless ring                                | free             |

- **`openai-native` exists only on the primary.** On the OpenRouter or local fallback the call
  fails, and `web.keyless_rescue` retries that one call on the keyless ring.
- **Google's links expire.** Grounding returns `vertexaisearch.cloud.google.com` redirects; the
  MCP resolves each to the real URL so a citation still works next week.
- **The free Gemini tier moves.** Google's pricing page (read 13/12/2026) marks Search grounding
  "Not available" on the free tier for every Gemini 3 and 4 model. Only the legacy
  `gemini-2.5-flash-lite` keeps it, about 500 requests a day. On 12/12/2026 every Gemini 3 Flash
  model the key lists answered 429, as the table says, and `gemini-2.5-flash-lite` answered 404,
  so the error now carries Google's text for each code. The MCP asks the key for
  its Flash models, Lite first, passes a query on at 429 or 404, keeps the one that answered at
  the front, and names it in each answer. `GOOGLE_SEARCH_MODELS` pins a list instead. Under the
  unpaid-services terms Google may use the queries, which are the search phrases Hermes writes,
  not the conversation. The key is `google_search_api_key`, an AI Studio key on a project with no
  billing; without it Hermes runs with one origin less. It is not named `GEMINI_API_KEY`, which
  would also make Gemini a model provider.
- **Behaviour:** `research-prompt.md` is appended to Hermes' system prompt (search before
  answering what changes, two origins, `grounded-citations`, context proposals only after a yes).
  `skills/research/deep-research` is a skill of ours, loaded through `skills.external_dirs`: plan
  subquestions, `delegate_task` per subquestion, cross-check, a verified cited report.
- **Left out:** paid search keys (Parallel, Exa, Tavily); SearXNG, since its Google engine draws
  CAPTCHAs and the other origins already cover it; a browser for the agent.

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
