# llm-bench: llama-bench on the SAME GGUF across llama.cpp Vulkan and SYCL (and InferZero when
# given), JSON per run; never installed, run with `nix run .#llm-bench`: docs/notes/services/llama-swap.md
{
  writeShellApplication,
  curl,
  jq,
  llama-cpp-vulkan,
}:

writeShellApplication {
  name = "llm-bench";
  # SYCL is NOT a runtime input: oneAPI is a long local build, so it is pulled only when asked
  # (`--sycl`), through `nix shell`, and never reaches the flake check or the system.
  runtimeInputs = [
    curl
    jq
    llama-cpp-vulkan
  ];
  text = builtins.readFile ./llm-bench.sh;
}
