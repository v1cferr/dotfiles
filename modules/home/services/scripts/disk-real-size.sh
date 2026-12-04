# shellcheck shell=bash
# disk-real-size PATH...: the space each path really takes, as `MiB<TAB>path` lines (the shape of
# `du -s --block-size=1M`). btrfs's Exclusive plus Set shared counts every extent ONCE, so a
# reflinked copy is not paid twice, and it walks into nested subvolumes, which `du -x` silently
# stops at. A path that is not on btrfs falls back to du. Why: docs/notes/boot-and-storage/disk-insight.md
set -uo pipefail

for p in "$@"; do
  [ -e "$p" ] || continue
  # The last line is the total; columns 2 and 3 are numbers, so a path with spaces cannot shift them.
  if line="$(btrfs filesystem du -s --raw "$p" 2>/dev/null | tail -n 1)" && [ -n "$line" ]; then
    awk -v p="$p" '{ printf "%d\t%s\n", ($2 + $3) / 1048576, p }' <<<"$line"
  else
    du -sx --block-size=1M "$p" 2>/dev/null || true
  fi
done
