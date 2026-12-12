# OpenCode

Module: [`modules/home/shell/opencode.nix`](../../../modules/home/shell/opencode.nix)

OpenCode ([anomalyco/opencode](https://github.com/anomalyco/opencode), MIT, formerly
`sst/opencode`) is the multi-provider agent: the one that reaches OpenRouter's pay-as-you-go
models and the local ones, where Claude Code and Codex are each tied to one subscription. It runs
in a terminal, inside [Orca](orca.md), and in [Zed](zed.md) through its native `opencode acp`.

## The package

`unstable.opencode`, layer 2: the 26.05 channel sat a major behind (1.15 against 2.0, 25/10/2026),
and on 06/12/2026 unstable has 2.4.1 against upstream's 2.4.5. llm-agents.nix also packages it, a
few days fresher; it was not switched, because unstable's build already tracks it closely and
the Orca input is there for Orca, not to move every agent off nixpkgs.

## Why a generated `opencode.json` is safe

home-manager writes `~/.config/opencode/opencode.json` as a store link. OpenCode does not write
to it: its runtime picks (the last model, the connected accounts) live in `~/.local/state` and
`~/.local/share/opencode`, which are state (rule 6). So this one, unlike Codex's `config.toml`,
can be Nix's alone.

The file uses the V2 schema (`providers`, `settings`, an ordered `permissions` array) since
06/12/2026. V2 still reads the V1 keys quietly, so the move was not forced; it was made so the
file matches the docs it will be checked against. MEASURED: `opencode debug config` on 2.4.1
loads it with no warning.

## OpenRouter: the key never reaches the store

The API key is the sops secret `openrouter_api_key`, readable by my user only (`0400`, see
[secrets](../repo/secrets.md)), and the config holds its PATH in a `{file:...}` reference that
OpenCode expands at startup. So the store, `ps` and the generated file carry the path, never the
key, and `debug config` prints it masked as `***`. The provider block only exists when the secret
is declared, so a host without it gets no dangling reference.

Every OpenRouter request is billed to the account. Nothing here sends one by itself: no agent
starts at login, and a model has to be picked first.

## One provider, zero data retention (12/12/2026)

OpenCode runs on OpenRouter only, and only on zero-data-retention (ZDR) endpoints:

- **Default model:** `model = "openrouter/moonshotai/kimi-k3.1-pro"`. The built-in `title` agent
  uses `deepseek/deepseek-v4.1-flash`. Both have ZDR endpoints.
- **Every request** carries `provider = { zdr = true; data_collection = "deny"; }` in the provider's
  `body`. The account-wide switch at `openrouter.ai/settings/privacy` is the floor; a request flag
  can tighten it, never loosen it.
- **`policies`** deny `provider.use` on everything but `openrouter`. `opencode models` then lists
  OpenRouter alone: no OpenCode Zen free models, no ChatGPT login, no local probe.

Why the default had to be pinned: with no `model`, OpenCode picks one by itself. MEASURED on
12/12/2026, it picked `meta/muse-ember-1.1:free`, a free model, and sent it what the context MCP
returned.

The ChatGPT and Gemini subscriptions and the local llama-swap are Hermes' business, not this
CLI's: [llama-swap](../services/llama-swap.md).

## Permissions

V2 allows every action by default, `.env` reads excepted. Here edits, shell commands and paths
outside the project ASK first: three rules appended to the base policy, where the last match wins.
A session can still grant more on the spot; the default is what changed.

## Isolation

OpenCode has no account split of its own: one config, one OpenRouter key, one memory server (the
`general` basic-memory, not FAI's). So it is the PERSONAL runtime. FAI code opened in it with an
OpenRouter model leaves for a third-party provider, which is the line not to cross. ZDR keeps it
from being stored, but not from leaving: FAI work stays out of OpenCode.
