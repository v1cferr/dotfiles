#!/usr/bin/env bash
# archive-inputs: push the sources of the locked inputs hosted OFF GitHub to the R2 cache, so a
# forge that is down (quickshell's, 09/12/2026) cannot stop CI: docs/notes/repo/nix-cache.md
#
# Usage: archive-inputs.sh <signing-key-file>
# A locked input is a fixed-output path ("source", recursive sha256 of its narHash), and Nix asks
# the substituters for it before the forge. GitHub-hosted inputs stay out: if GitHub is down, so is
# this runner, and nixpkgs alone would add ~150 MB a day. Only paths already in the local store and
# not yet in R2 go up; a source has no references, so no closure goes with it.
set -euo pipefail

key="${1:?usage: archive-inputs.sh <signing key file>}"

cfg=modules/nixos/core/nix-cache/cache.json
bucket=$(jq -er .bucket "$cfg")
endpoint="https://$(jq -er .account "$cfg").r2.cloudflarestorage.com"
export AWS_DEFAULT_REGION=auto AWS_REQUEST_CHECKSUM_CALCULATION=WHEN_REQUIRED AWS_RESPONSE_CHECKSUM_VALIDATION=WHEN_REQUIRED
r2() { aws "$1" --endpoint-url "$endpoint" --only-show-errors "${@:2}"; }

push=()
while read -r name hash; do
  p=$(nix-store --print-fixed-path --recursive sha256 "$hash" source)
  h=$(basename "$p" | cut -d- -f1)
  if [ ! -e "$p" ]; then
    echo "archive-inputs: $name not in the local store, skipped"
  elif r2 s3api head-object --bucket "$bucket" --key "$h.narinfo" >/dev/null 2>&1; then
    echo "archive-inputs: $name already in R2"
  else
    echo "archive-inputs: $name -> $p"
    push+=("$p")
  fi
done < <(jq -r '.nodes | to_entries[] | .value.locked as $l | select($l.narHash)
  | select($l.type != "github" and (($l.url // "") | test("github\\.com") | not))
  | "\(.key) \($l.narHash)"' flake.lock)

[ "${#push[@]}" -eq 0 ] && exit 0
staging=$(mktemp -d)
trap 'rm -rf "$staging"' EXIT
nix copy --no-recursive --to "file://$staging?compression=zstd&secret-key=$key" "${push[@]}"
r2 s3 cp --recursive "$staging" "s3://$bucket"
