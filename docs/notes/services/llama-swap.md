# llama-swap and llama.cpp on the Arc B580

`modules/nixos/services/llama-swap.nix` serves the local models on `127.0.0.1:9292`. It is
loopback only, with no Caddy entry. llama-swap is a small Go proxy that starts `llama-server`
(llama.cpp, Vulkan) on the first request for a model and stops it after `ttl` idle seconds. It
exposes an OpenAI-compatible API (`/v1/chat/completions`, `/v1/embeddings`, `/v1/models`).

| Model        | GGUF                                         | Used by                                |
| ------------ | -------------------------------------------- | -------------------------------------- |
| `qwen3.5-9b` | `unsloth/Qwen3.5-9B-GGUF:Q4_K_M` (~5.7 GB)   | Hermes' last fallback, duo's solver    |
| `bge-m3`     | `ggml-org/bge-m3-Q8_0-GGUF` (~0.6 GB)        | duo's few-shot memory (embeddings)     |

The two share one group with `swap: false`, so duo's solve-then-embed loop never reloads weights.
They are `fetchurl`s pinned by Hugging Face commit and sha256, so they land in the store at
build time and `llama-server` gets a `-m` path. The first design let `-hf` download them at first
use, and it died on its first request (12/12/2026): `-hf` lists the repo through Hugging Face's
API, which answered 429 to an anonymous client, while the plain `resolve/` URL kept serving the
file. From the store, measured the same day: loaded in about 8 s, the tool call right
(`get_weather {"city":"Recife"}`), 207 tok/s prompt and 41 tok/s generation. To bump a model,
the HEAD of its `resolve/main/<file>` URL gives `x-repo-commit` and, as `x-linked-etag`, the
sha256.

## Why it replaced Ollama (12/12/2026)

Ollama kept a 9B loaded for 5 minutes after each request, and its 32k variant ended up 36% on
the CPU: the desktop holds about 6 of the 12 GB of VRAM, and a fixed context does not shrink to
fit. Here:

- `ttl = 120` gives the VRAM back after 2 idle minutes.
- `--fit` (llama.cpp's default) sizes the layers and the context to the memory free at load time,
  with a 16k floor (`--fit-ctx`).
- The KV cache is `q8_0`, half of f16.

Ollama's own extras were not used here: its model registry, its native API and the LAN route,
which had no authentication.

Discarded:

- **vLLM:** built for throughput across many users. It reserves about 92% of the VRAM at startup,
  idle or not. On Intel it ships only as Docker builds aimed at Arc Pro.
- **IPEX-LLM:** archived on 28/01/2026.
- **LiteLLM as a gateway:** Hermes already falls back between providers, and llama-swap already
  picks the local runtime per model. A third layer would only add a process.

## Vulkan, SYCL, InferZero: decided by measurement

The service runs Vulkan: it is the same Mesa ANV driver as the desktop, a binary package, and
needs nothing new. The only public B580 comparison
([inferzero#37](https://github.com/rizagp/inferzero/issues/37), 18/11/2026, Qwen3.5 9B Q4_K_M,
same GGUF) says:

| Engine             | Prefill pp4096 (tok/s) | Decode (tok/s) |
| ------------------ | ---------------------- | -------------- |
| llama.cpp Vulkan   | 1703                   | 53.0           |
| llama.cpp SYCL     | 864                    | 61.1           |
| InferZero (L0)     | 5455                   | 56.2           |

For agents, prefill dominates: tool schemas, history and MCP results are re-read every turn.
That favours Vulkan over SYCL, and makes InferZero interesting. InferZero, however, is one
person's project with several releases a day, no nixpkgs package and an Ubuntu target. It stays
an experiment until `llm-bench` reproduces those numbers here.

`nix run .#llm-bench` downloads the same GGUF once into `~/.cache/llm-bench` and unloads llama-swap.
It runs `llama-bench` (pp4096, tg128, 5 repetitions) on Vulkan and writes JSON to
`~/.local/state/llm-bench/`.

- `--sycl` adds llama.cpp SYCL through `nix shell nixpkgs#llama-cpp-sycl`. oneAPI is a long local
  build, which is why it never enters the system.
- `--inferzero '<cmd>'` runs InferZero's own bench on the same file.

Swapping the runtime is one `cmd` line per model. The clients only see llama-swap's model
names, so nothing else changes.

## Checking it

```sh
curl -s 127.0.0.1:9292/v1/models | jq '.data[].id'
curl -s 127.0.0.1:9292/running              # what is loaded right now
curl -s -X POST 127.0.0.1:9292/api/models/unload   # free the VRAM now
journalctl -u llama-swap -f
```
