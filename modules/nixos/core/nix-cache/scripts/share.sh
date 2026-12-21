# shellcheck shell=bash
# nix-cache-share: copy the R2 READ key from the desk's sops file into the t480s's own, so the
# laptop reads the cache without any other secret of the desk's: docs/notes/repo/nix-cache.md
#
# Usage: nix-cache-share [repo]   (asks for sudo once: the desk's age key is root-only)
# Rerun it after the read key rotates in Bitwarden and `sync-secrets` brings it into secrets.yaml.
set -euo pipefail

cd "${1:-$PWD}"
src=secrets/secrets.yaml
dst=secrets/t480s.yaml
keys=(nix_cache_r2_read_key_id nix_cache_r2_read_secret)

# sudo resets PATH, so it gets the same sops this script runs with.
sops_bin="$(command -v sops)"

# The values live only in this shell's memory: printf is a builtin, so no argv carries them,
# and the plain YAML goes into sops through a pipe, never through a file.
plain=""
for k in "${keys[@]}"; do
  v="$(sudo env SOPS_AGE_KEY_FILE=/var/lib/sops-nix/key.txt "$sops_bin" -d --extract "[\"$k\"]" "$src")"
  plain+="$k: $(printf '%s' "$v" | jq -Rs .)"$'\n'
done

# The recipients come from the first rule in secrets/.sops.yaml that matches t480s.yaml.
printf '%s' "$plain" |
  sops --config secrets/.sops.yaml encrypt --filename-override "$dst" \
    --input-type yaml --output-type yaml >"$dst.tmp"
mv "$dst.tmp" "$dst"
git add "$dst"
echo "wrote $dst (${keys[*]}): commit it, then rebuild the t480s"
