# LLAMA-SWAP: the local model runtime, llama.cpp on the Arc B580 through Vulkan, loaded on demand.
# Why llama.cpp and not Ollama/vLLM, the B580 numbers, and the benchmark: docs/notes/services/llama-swap.md
{
  config,
  lib,
  pkgs,
  ...
}:

let
  # Rule 19: everything this module reaches for, named once.
  inherit (pkgs) fetchurl llama-cpp-vulkan;

  llamaServer = lib.getExe' llama-cpp-vulkan "llama-server";

  # The weights are fetched at BUILD time, pinned by commit and sha256, and llama-server gets a
  # store path. `-hf` fetched them at first use instead, and that died on 12/12/2026: it lists the
  # repo through Hugging Face's API, which rate-limits anonymous clients (429), while the plain
  # `resolve/` download kept working. A model in the store is also one that cannot drift.
  # To bump one: the HEAD of its `resolve/main/<file>` URL gives `x-repo-commit` and, as
  # `x-linked-etag`, the sha256.
  gguf =
    {
      repo,
      commit,
      file,
      sha256,
    }:
    fetchurl {
      url = "https://huggingface.co/${repo}/resolve/${commit}/${file}";
      inherit sha256;
    };
  qwen = gguf {
    repo = "unsloth/Qwen3.5-9B-GGUF";
    commit = "3885219b6810b007914f3a7950a8d1b469d598a5";
    file = "Qwen3.5-9B-Q4_K_M.gguf"; # 5.7 GB
    sha256 = "03b74727a860a56338e042c4420bb3f04b2fec5734175f4cb9fa853daf52b7e8";
  };
  bgeM3 = gguf {
    repo = "ggml-org/bge-m3-Q8_0-GGUF";
    commit = "9eba04c5d75ba5a1595e45de734d36bef4e5cb98";
    file = "bge-m3-q8_0.gguf"; # 635 MB
    sha256 = "aa473d51f451a22f0fcf39ba3330c14bed38a385712b1113440f69df4047a173";
  };

  # `--fit` (on by default) sizes the unset knobs, layers and context, to the VRAM free at load
  # time: the desktop holds ~6 of the 12 GB, so a fixed `-ngl 99 -c 32768` would spill to the CPU.
  serve = args: "${llamaServer} --port \${PORT} --host 127.0.0.1 --no-webui ${args}";
in
{
  services.llama-swap = {
    enable = config.my.services.llama-swap;
    listenAddress = "127.0.0.1"; # loopback only: no Caddy entry, nothing on the LAN
    port = 9292;
    settings = {
      healthCheckTimeout = 180; # loading 5.7 GB from the NVMe into VRAM, with margin
      models = {
        # Tool calling for agents (Hermes' last fallback) and duo's solver. The context is left to
        # `--fit` with a 16k floor (an agent's fixed prefix alone is ~8k), and the q8_0 KV cache
        # buys twice the tokens of f16 in the same VRAM.
        "qwen3.5-9b" = {
          cmd = serve (
            lib.concatStringsSep " " [
              "-m ${qwen}"
              "--fit-ctx 16384"
              "--cache-type-k q8_0 --cache-type-v q8_0"
            ]
          );
          ttl = 120; # unloaded after 2 idle minutes, the VRAM back to the desktop
        };
        # duo's few-shot memory embeds every answer with it.
        "bge-m3" = {
          cmd = serve "-m ${bgeM3} --embeddings -c 8192";
          ttl = 120;
        };
      };
      # Both fit at once (~7 GB), so duo's solve-then-embed loop never swaps weights.
      routing.router = {
        use = "group";
        settings.groups.local = {
          swap = false;
          exclusive = true;
          members = [
            "qwen3.5-9b"
            "bge-m3"
          ];
        };
      };
    };
  };

  # At boot: idle it is a small Go proxy, and the weights load only per request.
  systemd.services.llama-swap = lib.mkIf config.my.services.llama-swap {
    serviceConfig = {
      # The render node: DynamicUser has no groups, and PrivateUsers would hide the one it gets.
      SupplementaryGroups = [ "render" ];
      PrivateUsers = lib.mkForce false;
    };
  };
}
