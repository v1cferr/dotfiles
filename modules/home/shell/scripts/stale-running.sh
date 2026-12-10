#!/usr/bin/env bash
# After a switch: which of my running programs still run a version the new generation replaced.
# Why a warning and not a restart, and how a version is read: docs/notes/repo/shell.md
gen=${1:-/run/current-system}
declare -A now=() seen=()

# A store dir "hash-pname-version" -> "pname<TAB>version", split where Nix's parseDrvName splits.
split() {
  local n=${1#*-}
  if [[ $n =~ ^(.+)-([0-9].*)$ ]]; then printf '%s\t%s\n' "${BASH_REMATCH[1]}" "${BASH_REMATCH[2]}"; fi
}

while IFS=$'\t' read -r p v; do now[$p]+=" $v "; done < <(
  nix-store -qR "$gen" | while read -r s; do split "${s#/nix/store/}"; done
)

# Only a program the generation still carries under ANOTHER version: a nix shell or a dev shell
# runs from paths the system never had, and is not stale.
out=()
for exe in /proc/[0-9]*/exe; do
  t=$(readlink "$exe" 2>/dev/null) || continue
  [[ $t == /nix/store/* ]] || continue
  dir=${t#/nix/store/}
  IFS=$'\t' read -r p v < <(split "${dir%%/*}") || continue
  [[ -n ${now[$p]:-} && ${now[$p]} != *" $v "* && -z ${seen[$p]:-} ]] || continue
  seen[$p]=1
  read -ra vs <<<"${now[$p]}"
  out+=("  $p $v -> $(printf '%s\n' "${vs[@]}" | sort -V | tail -1)")
done

if ((${#out[@]})); then
  echo "rebuild: still running the old version, restart to update:"
  printf '%s\n' "${out[@]}"
fi
