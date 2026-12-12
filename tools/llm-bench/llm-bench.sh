# shellcheck shell=bash
# llm-bench [--sycl] [--inferzero CMD]: prefill (pp4096) and decode (tg128) of one GGUF per backend.
# Results land in ~/.local/state/llm-bench/<date>-<backend>.json; compare them with jq.

repo="${LLM_BENCH_REPO:-unsloth/Qwen3.5-9B-GGUF}"
file="${LLM_BENCH_FILE:-Qwen3.5-9B-Q4_K_M.gguf}"
cache="${XDG_CACHE_HOME:-$HOME/.cache}/llm-bench"
out="${XDG_STATE_HOME:-$HOME/.local/state}/llm-bench"
stamp="$(date +%Y-%m-%d)"
sycl=false
inferzero=""

while [ $# -gt 0 ]; do
  case "$1" in
    --sycl) sycl=true ;;
    --inferzero) shift; inferzero="${1:?--inferzero needs the command that serves the GGUF}" ;;
    -h | --help)
      echo "usage: llm-bench [--sycl] [--inferzero CMD]"
      echo "  model: \$LLM_BENCH_REPO/\$LLM_BENCH_FILE (default $repo/$file)"
      exit 0
      ;;
    *) echo "unknown argument: $1" >&2; exit 2 ;;
  esac
  shift
done

mkdir -p "$cache" "$out"
model="$cache/$file"
if [ ! -s "$model" ]; then
  echo "downloading $repo/$file (once) ..."
  curl -fL --progress-bar -o "$model.part" "https://huggingface.co/$repo/resolve/main/$file"
  mv "$model.part" "$model"
fi

# A fair run needs the VRAM llama-swap may be holding.
curl -fsS -X POST --max-time 10 http://127.0.0.1:9292/api/models/unload >/dev/null 2>&1 || true

bench() { # backend, llama-bench command...
  local backend="$1"
  shift
  local dest="$out/$stamp-$backend.json"
  echo "== $backend"
  "$@" -m "$model" -p 4096 -n 128 -r 5 -o json >"$dest"
  jq -r '.[] | "\(.n_prompt)p/\(.n_gen)g: \(.avg_ts | floor) tok/s"' "$dest"
  echo "   -> $dest"
}

bench vulkan llama-bench

if $sycl; then
  bench sycl nix shell nixpkgs#llama-cpp-sycl --command llama-bench
fi

if [ -n "$inferzero" ]; then
  # InferZero has no llama-bench; its own bench reports in its own format, kept raw.
  echo "== inferzero"
  $inferzero "$model" | tee "$out/$stamp-inferzero.txt"
else
  echo "== inferzero: skipped (no Nix package yet; pass --inferzero '<its bench command>')"
fi
