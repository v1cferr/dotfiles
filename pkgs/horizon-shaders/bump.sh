#!/usr/bin/env bash
# Moves every pack in sources.json to the version Horizon's registry index lists, using the
# sha256 the index publishes (no download). Runner contract: docs/notes/repo/version-bumps.md
set -euo pipefail
shopt -s inherit_errexit

# --check prints ONE JSON line (how many packs are behind) and writes nothing: the report's probe.
check=0
if [ "${1:-}" = --check ]; then check=1; shift; fi
repo="${1:?usage: horizon-shaders-bump [--check] <path-to-the-flake-repo>}"
file="$repo/pkgs/horizon-shaders/sources.json"
index_url=https://horizon-rust.github.io/horizon-mods/index.json
files_url=https://github.com/horizon-rust/horizon-mods/releases/download/ # the only place a pack may come from

# Under --check every failure still answers in its own line, so one broken bump never blanks the table.
on_exit() {
  rc=$?
  if [ "$rc" -ne 0 ] && [ "$check" = 1 ]; then
    jq -nc '{ name: "horizon-shaders", current: "", latest: null, error: "check failed" }'
    exit 0
  fi
}
trap on_exit EXIT

# An UNREACHABLE registry keeps the pins and exits 0: it must not take `upgrade` down with it.
rc=0
index=$(curl -fsS --connect-timeout 5 --max-time 60 "$index_url") || rc=$?
case "$rc" in
  0) ;;
  6 | 7 | 28)
    if [ "$check" = 1 ]; then
      jq -nc '{ name: "horizon-shaders", current: "", latest: null, error: "upstream unreachable" }'
      exit 0
    fi
    echo "horizon-shaders-bump: registry unreachable, kept the current pins." >&2
    exit 0
    ;;
  *) exit "$rc" ;;
esac

out=$(jq -c . "$file")
changed=0
behind=0
for id in $(jq -r 'keys[]' "$file"); do
  # An id missing from the index or revoked FAILS: silently keeping it would rot. `versions` is
  # newest first, and a revocation names one file, or the whole id when it has no sha256.
  m=$(jq -ec --arg id "$id" '
    .revoked as $revoked
    | .projects | map(select(.id == $id and .kind == "shader")) | first // empty
    | (.versions[0] | { version, url: .file.url, sha256: .file.sha256 }) as $v
    | select(any($revoked[]; .id == $id and (.sha256 // $v.sha256) == $v.sha256) | not)
    | $v' <<<"$index") || {
    echo "horizon-shaders-bump: $id is gone from the registry index, or revoked" >&2
    exit 1
  }
  version=$(jq -er .version <<<"$m")
  current=$(jq -er --arg id "$id" '.[$id].version' "$file")
  [ "$version" = "$current" ] && continue
  if [ "$check" = 1 ]; then
    behind=$((behind + 1))
    continue
  fi
  hash=$(nix hash convert --hash-algo sha256 --from base16 --to sri "$(jq -er .sha256 <<<"$m")")
  url=$(jq -er .url <<<"$m")
  if [[ $url != "$files_url"* ]]; then
    echo "horizon-shaders-bump: $id points outside the registry's releases: $url" >&2
    exit 1
  fi
  out=$(jq -c --arg id "$id" --arg v "$version" --arg u "$url" --arg h "$hash" \
    '.[$id] = { version: $v, url: $u, hash: $h }' <<<"$out")
  echo "horizon-shaders-bump: $id $current -> $version"
  changed=1
done

if [ "$check" = 1 ]; then
  total=$(jq length "$file")
  jq -nc --argjson total "$total" --argjson behind "$behind" '
    { name: "horizon-shaders", current: "\($total) packs",
      latest: (if $behind == 0 then "\($total) packs" else "\($total) packs, \($behind) newer" end),
      behind: $behind }'
  exit 0
fi

if [ "$changed" -eq 0 ]; then
  echo "horizon-shaders-bump: every pack is on the registry's version."
  exit 0
fi
# Through a temp file, so a failure mid-write never leaves a truncated sources.json behind.
jq . <<<"$out" >"$file.tmp"
mv "$file.tmp" "$file"
echo "horizon-shaders-bump: done. Suggested commit:"
echo "  git -C \"$repo\" commit -am 'chore(horizon-shaders): bump to the registry versions'"
