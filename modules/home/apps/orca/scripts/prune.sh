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
# The field separator. Never a tab: `read` folds IFS whitespace, so an EMPTY field shifts the rest.
sep=$'\x1f'

# Orca also lists plain folders as repos, and a git that fails must never read as a clean tree.
is_repo() { [[ -d "$1" ]] && git -C "$1" rev-parse --git-dir >/dev/null 2>&1; }

# Sets `base`, what a branch must be inside: origin's default branch, freshly fetched once per repo,
# or the LOCAL main (master) of a repo with no origin. Fails when there is neither: nothing to prove.
# Not a `$(...)`: a subshell would lose the `fetched` cache and mix the warning into the value.
set_base() {
  local dir="$1" common
  if ! git -C "$dir" remote get-url origin >/dev/null 2>&1; then
    for base in main master; do
      git -C "$dir" show-ref -q --verify "refs/heads/$base" && return 0
    done
    return 1
  fi
  common="$(git -C "$dir" rev-parse --path-format=absolute --git-common-dir)"
  if [[ -z "${fetched[$common]:-}" ]]; then
    git -C "$dir" fetch -q --prune origin 2>/dev/null || say "fetch failed in $dir, using the last one"
    fetched[$common]=1
  fi
  base="$(git -C "$dir" symbolic-ref -q --short refs/remotes/origin/HEAD 2>/dev/null)" ||
    base=origin/main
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

while IFS="$sep" read -r id dir ref status last; do
  b="${ref#refs/heads/}"
  [[ -n "$b" && "$b" != "$ref" ]] || continue
  is_repo "$dir" || continue
  [[ "$status" != working ]] || continue
  ((now - last >= idle_ms)) || continue
  changes="$(git -C "$dir" status --porcelain 2>/dev/null)" || continue
  [[ -z "$changes" ]] || continue
  set_base "$dir" || continue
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
     ([.lastActivityAt // 0, .lastOutputAt // 0] | max | tostring)] | join("\u001f")' <<<"$ps")

# The branches no worktree holds any more (a `+` or `*` in the list means one does).
jq -r '.result.worktrees[] | select(.workspaceKind == "git" and .isMainWorktree) | .path' <<<"$ps" |
  sort -u | while read -r repo; do
  is_repo "$repo" || continue
  git -C "$repo" worktree prune
  set_base "$repo" || continue
  default="${base#origin/}"
  git -C "$repo" for-each-ref --format='%(worktreepath)%1f%(refname:short)' refs/heads |
    while IFS="$sep" read -r held b; do
      [[ -z "$held" && "$b" != "$default" ]] || continue
      finished "$repo" "$b" "$base" || continue
      if ((dry)); then
        say "would delete branch $b in $repo"
      else
        git -C "$repo" branch -q -D "$b" && say "deleted branch $b in $repo"
      fi
    done
done
