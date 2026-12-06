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

## Local models: the Ollama already running

The local endpoint is the existing [Ollama](../services/ollama.md), on the Arc B580 through Vulkan
(ggml, the llama.cpp core), at `127.0.0.1:11434`. OpenCode V2 PROBES that address on its own and
lists the completion models it finds, so no provider block is declared. MEASURED on 06/12/2026:
`opencode models` listed `ollama/qwen3:4b`, `ollama/qwen3.5:latest` and `ollama/qwen3.5-32k:latest`
(the embedding model `bge-m3` is correctly left out), with no inference run.

Rejected: a second runtime (`llama-server`) next to Ollama. It would compete for the same 12 GB of
VRAM, and Ollama already serves an OpenAI-compatible `/v1` on the same backend. If a raw
llama.cpp server is ever wanted, it goes in as a provider with
`"package": "@opencode/ai/providers/openai-compatible"` and `settings.baseURL`, not by replacing
Ollama's users (duo, Vicinae).

Ollama is not started at boot (its note says why). When it is down, the local models simply do
not appear; `sudo systemctl start ollama` brings them back. The weights live in VRAM, but Orca and
Zed share the 16 GB of RAM with Ollama's own process: one model at a time.

## Permissions

V2 allows every action by default, `.env` reads excepted. Here edits, shell commands and paths
outside the project ASK first: three rules appended to the base policy, where the last match wins.
A session can still grant more on the spot; the default is what changed.

## Isolation

OpenCode has no account split of its own: one config, one OpenRouter key, one memory server (the
`general` basic-memory, not FAI's). So it is the PERSONAL runtime. FAI code opened in it with an
OpenRouter model leaves for a third-party provider, which is the line not to cross; with an Ollama
model nothing leaves the machine.
