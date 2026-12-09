# shellcheck shell=bash
# orca-prune [--dry-run]: removes every Orca worktree whose task is over, with its branch, and the
# merged branches no worktree holds. Each condition and why: docs/notes/apps/orca.md#cleanup
dry=0
[[ "${1:-}" == --dry-run ]] && dry=1
idle_ms=$((${ORCA_PRUNE_IDLE_MIN:-30} * 60 * 1000))
now=$(($(date +%s) * 1000))

# Orca closed: there is nothing to ask, and nothing it shows that could go stale.
ps="$(orca worktree ps --json 2>/dev/null)" || exit 0

say() { echo "orca-prune: $*"; }
declare -A fetched=()

# The base a branch must be inside: origin's default branch, freshly fetched once per repo.
base_of() {
  local dir="$1" common
  common="$(git -C "$dir" rev-parse --path-format=absolute --git-common-dir)"
  if [[ -z "${fetched[$common]:-}" ]]; then
    git -C "$dir" fetch -q --prune origin 2>/dev/null || say "fetch failed in $dir, using the last one"
    fetched[$common]=1
  fi
  git -C "$dir" symbolic-ref -q --short refs/remotes/origin/HEAD 2>/dev/null || echo origin/main
}

# Merged, and not merely NEW: a worktree made a minute ago also sits inside main, which is the trap
# that keeps Orca's own `merged` rule off. A branch with work has more than its creation in the reflog.
# Or its upstream is gone (a PR merged, then the remote branch deleted) with no commit off the remotes.
finished() {
  local dir="$1" b="$2" base="$3"
  if git -C "$dir" merge-base --is-ancestor "refs/heads/$b" "$base" &&
    (($(git -C "$dir" reflog show --format=%H "refs/heads/$b" 2>/dev/null | wc -l) > 1)); then
    return 0
  fi
  [[ "$(git -C "$dir" for-each-ref --format='%(upstream:track)' "refs/heads/$b")" == "[gone]" ]] &&
    [[ -z "$(git -C "$dir" log --oneline "refs/heads/$b" --not --remotes)" ]]
}

while IFS=$'\t' read -r id dir ref status last; do
  b="${ref#refs/heads/}"
  [[ -d "$dir" && -n "$b" && "$b" != "$ref" ]] || continue
  [[ "$status" != working ]] || continue
  ((now - last >= idle_ms)) || continue
  [[ -z "$(git -C "$dir" status --porcelain 2>/dev/null)" ]] || continue
  base="$(base_of "$dir")"
  finished "$dir" "$b" "$base" || continue
  if ((dry)); then
    say "would remove $dir ($b)"
    continue
  fi
  # --force only stops an IDLE agent's terminal: the tree was proven clean just above. Orca deletes
  # the branch only when it can prove it merged, so the pass below catches the squash-merged rest.
  if orca worktree rm --worktree "id:$id" --force --delete-branch --json >/dev/null; then
    say "removed $dir ($b)"
  else
    say "Orca refused to remove $dir"
  fi
done < <(jq -r '.result.worktrees[]
  | select(.workspaceKind == "git" and (.isMainWorktree | not) and (.isPinned | not))
  | [.worktreeId, .path, (.branch // ""), (.status // ""),
     ([.lastActivityAt // 0, .lastOutputAt // 0] | max)] | @tsv' <<<"$ps")

# The branches no worktree holds any more (a `+` or `*` in the list means one does).
jq -r '.result.worktrees[] | select(.workspaceKind == "git" and .isMainWorktree) | .path' <<<"$ps" |
  sort -u | while read -r repo; do
  [[ -d "$repo" ]] || continue
  git -C "$repo" worktree prune
  base="$(base_of "$repo")"
  default="${base#origin/}"
  git -C "$repo" for-each-ref --format='%(worktreepath)%09%(refname:short)' refs/heads |
    while IFS=$'\t' read -r held b; do
      [[ -z "$held" && "$b" != "$default" ]] || continue
      finished "$repo" "$b" "$base" || continue
      if ((dry)); then
        say "would delete branch $b in $repo"
      else
        git -C "$repo" branch -q -D "$b" && say "deleted branch $b in $repo"
      fi
    done
done
