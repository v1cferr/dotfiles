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
  inherit (pkgs) llama-cpp-vulkan;

  llamaServer = lib.getExe' llama-cpp-vulkan "llama-server";

  # The weights come from Hugging Face at first use, into the service's cache directory
  # (LLAMA_CACHE, set by the nixpkgs module), never into the store.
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
      healthCheckTimeout = 900; # the first request downloads the weights (~6 GB)
      models = {
        # Tool calling for agents (Hermes' last fallback) and duo's solver. The context is left to
        # `--fit` with a 16k floor (an agent's fixed prefix alone is ~8k), and the q8_0 KV cache
        # buys twice the tokens of f16 in the same VRAM.
        "qwen3.5-9b" = {
          cmd = serve (
            lib.concatStringsSep " " [
              "-hf unsloth/Qwen3.5-9B-GGUF:Q4_K_M"
              "--fit-ctx 16384"
              "--cache-type-k q8_0 --cache-type-v q8_0"
            ]
          );
          ttl = 120; # unloaded after 2 idle minutes, the VRAM back to the desktop
        };
        # duo's few-shot memory embeds every answer with it.
        "bge-m3" = {
          cmd = serve "-hf ggml-org/bge-m3-Q8_0-GGUF --embeddings -c 8192";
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

  # At boot, unlike Ollama: idle it is a small Go proxy, and the weights load only per request.
  systemd.services.llama-swap = lib.mkIf config.my.services.llama-swap {
    serviceConfig = {
      # The render node: DynamicUser has no groups, and PrivateUsers would hide the one it gets.
      SupplementaryGroups = [ "render" ];
      PrivateUsers = lib.mkForce false;
    };
  };
}
