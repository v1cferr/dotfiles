#!/usr/bin/env bash
# Moves every pack in sources.json to the version Horizon's registry index lists, using the
# sha256 the index publishes (no download). Runner contract: docs/notes/repo/version-bumps.md
set -euo pipefail
shopt -s inherit_errexit

repo="${1:?usage: horizon-shaders-bump <path-to-the-flake-repo>}"
file="$repo/pkgs/horizon-shaders/sources.json"
index_url=https://dl.playhorizon.dev/mods/index.json
files_url=https://dl.playhorizon.dev/mods/files

# An UNREACHABLE registry keeps the pins and exits 0: it must not take `upgrade` down with it.
rc=0
index=$(curl -fsS --connect-timeout 5 --max-time 60 "$index_url") || rc=$?
case "$rc" in
  0) ;;
  6 | 7 | 28)
    echo "horizon-shaders-bump: registry unreachable, kept the current pins." >&2
    exit 0
    ;;
  *) exit "$rc" ;;
esac

out=$(jq -c . "$file")
changed=0
for id in $(jq -r 'keys[]' "$file"); do
  # An id missing from the index (revoked, renamed) FAILS: silently keeping it would rot.
  m=$(jq -ec --arg id "$id" '.mods | map(select(.id == $id and .kind == "shader")) | first // empty' \
    <<<"$index") || {
    echo "horizon-shaders-bump: $id is gone from the registry index" >&2
    exit 1
  }
  version=$(jq -er .version <<<"$m")
  current=$(jq -er --arg id "$id" '.[$id].version' "$file")
  [ "$version" = "$current" ] && continue
  hash=$(nix hash convert --hash-algo sha256 --from base16 --to sri "$(jq -er .sha256 <<<"$m")")
  url="$files_url/$(jq -er .file <<<"$m")"
  out=$(jq -c --arg id "$id" --arg v "$version" --arg u "$url" --arg h "$hash" \
    '.[$id] = { version: $v, url: $u, hash: $h }' <<<"$out")
  echo "horizon-shaders-bump: $id $current -> $version"
  changed=1
done

if [ "$changed" -eq 0 ]; then
  echo "horizon-shaders-bump: every pack is on the registry's version."
  exit 0
fi
# Through a temp file, so a failure mid-write never leaves a truncated sources.json behind.
jq . <<<"$out" >"$file.tmp"
mv "$file.tmp" "$file"
echo "horizon-shaders-bump: done. Suggested commit:"
echo "  git -C \"$repo\" commit -am 'chore(horizon-shaders): bump to the registry versions'"
