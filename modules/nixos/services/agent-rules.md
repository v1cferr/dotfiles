# Rules for every project on this machine

Managed instructions, declared in `modules/nixos/services/agent-rules.md`. Every agent gets the
same text: Claude Code as its managed `CLAUDE.md`, Codex, OpenCode and agy as their global
`AGENTS.md`. It holds for every account and every repository, and a project's own `CLAUDE.md` or
`AGENTS.md` refines it instead of contradicting it. Changing a rule here means editing that file
and rebuilding, never editing the generated copies.

## Mandatory

1. **Incremental commits.** One commit per feature or task, along the way, never a
   single blob at the end of the day. The history is the record that explains WHY a
   decision was made, and a blob erases it.
2. **Everything in en-US**: code, comments, documentation, READMEs, commit messages and
   technical names. The reason is reach, not style: these repositories are public and
   meant to be read by people who do not speak Portuguese.
3. **No coauthor attribution.** Never a `Co-Authored-By:` trailer, for Claude or for any
   other tool, in a commit or in a pull request. Who typed is not who decided.

## How to work

Move PROGRESSIVELY: leave the repository building, running and committed as you advance,
instead of changing everything at once and validating only at the end.

Markdown tables are ALIGNED (markdownlint MD060 `aligned`, MD055 `leading_and_trailing`):
every row opens and closes with a pipe, and the pipes line up with the header's, padded with
spaces. A repo with no markdownlint config gets one with these 2 rules.

Leave NOTHING outside the repository: build/test logs, PR bodies and throwaway files go to
the session scratchpad (or `mktemp`), never to `..`, because the parent is my projects
folder and it is not a git repo, so stray files there are never noticed. Git worktrees
are created through `claude -w`, `EnterWorktree` or `ctw`, which put them in
`<repo>/.claude/worktrees/`, or by Orca, in `~/Projects/.worktrees/<repo>/`; never
`git worktree add ../<name>` as a sibling folder.

Inside Orca (`ORCA_WORKTREE_ID` is set), leave a checkpoint on the workspace card after each
meaningful step: `orca worktree set --comment "<where this stands, one line>"`, and add
`--workspace-status in-review` when the work is ready for me to review. It is how I follow
several agents at once without reading every terminal.

In STUDY projects, help me organize, explain and plan, but do not replace the practical
part. Implementing it and getting it wrong myself is the point of those repositories.
