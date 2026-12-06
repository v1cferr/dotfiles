# 0019. Orca and Zed replace VS Code; the agent runtimes stay as they are

VS Code leaves the declared environment. Orca becomes the agentic development environment, Zed the
code editor, and Claude Code, Codex and OpenCode keep running as the independent CLIs they already
were, now reached from both.

- **Status**: accepted
- **Date**: 06/12/2026

## Context

Most of my development is no longer typed by me: it is an agent working in a terminal, often more
than one at a time, and I read diffs. VS Code was carrying that work through its integrated
terminals and a hand-made layout command (`claude` on the left, the usage watch on the right), and
it carried a lot of machinery for an editor I typed less and less in: a vendored package bumped on
every release, a symlinked settings mirror kept honest by Settings Sync, an extension mirror
committed by `update`, a local TextMate grammar, a Remote-SSH paste bridge in the compositor.

Three subscriptions already pay for the agents: Claude for Nonprofits through FAI (two Claude
Code accounts, `claude-fai` and `claude-cesar`, the second one my brother's), a personal ChatGPT
Plus (Codex), and a pay-as-you-go OpenRouter key (OpenCode). Nothing new was to be bought, and the
FAI and personal contexts had to stay apart.

What was compared and REJECTED:

- **Keeping VS Code with its agent extensions**: the agents become extensions tied to one editor's
  release cycle and API, and the parallel work still has no shape beyond terminals in a grid.
- **Cursor or Windsurf**: VS Code forks with their own paid agent and account, the opposite of
  reusing the subscriptions already paid for.
- **Zed alone**: its agent panel runs ACP agents well, but it has no worktree-per-agent model and
  no review queue across agents.
- **Orca alone**: it is built around agents and diffs, and opens files, but it is not an editor I
  would write a module in.
- **A bundled agent in either app**: both can download their own Claude Code or adapters. That
  would bypass the wrappers that pick the account, the MCP servers and the config dir.

## Decision

**Orca is where agent work happens.** It runs the CLIs already installed, each in its own git
worktree: plain `claude` (the FAI wrapper), `codex` and `opencode`. Its permission default is
Approve for me (06/12/2026): each CLI starts in its own classifier-approved mode (Claude
`--permission-mode auto`, Codex `--approve-for-me`, agy `--mode auto`), not with a bypass flag. It comes from numtide's `llm-agents.nix`,
an input that follows `nixpkgs-unstable` and is overlaid on the unstable instance only
([orca](../notes/apps/orca.md)).

**Zed is the editor.** From `unstable.zed-editor`, its settings merged into its mutable file at
activation, with the agents in its panel started over ACP through store paths that point at the
same wrappers and binaries ([zed](../notes/apps/zed.md)).

**The runtimes are not replaced.** Claude Code keeps its two-account wrapper, Codex its official
binary and system config layer, OpenCode its sops-backed OpenRouter key and gains the local Ollama
models it discovers by itself ([opencode](../notes/apps/opencode.md)). Neither app holds a token.

```mermaid
flowchart TB
    accTitle: The agentic development environment
    accDescr: NixOS and home-manager install Orca, Zed and the three agent CLIs. Orca and Zed start the CLIs, Zed through ACP adapters; each CLI holds its own login and reaches its own provider, with OpenCode also reaching the local Ollama.

    subgraph NIX["NixOS + home-manager (this flake)"]
        HM["home-manager<br>packages and merged config"]
        SOPS["sops-nix<br>/run/secrets/openrouter_api_key"]
        STY["Stylix<br>the palette on Zed"]
    end

    subgraph APPS["The two apps"]
        ORCA["Orca<br>worktrees, parallel agents, review"]
        ZED["Zed<br>the editor, agent panel over ACP"]
    end

    subgraph CLI["Agent runtimes (unchanged)"]
        CF["claude-fai<br>CLAUDE_CONFIG_DIR=~/.claude-fai"]
        CP["claude-cesar<br>CLAUDE_CONFIG_DIR=~/.claude-cesar"]
        CX["codex<br>~/.codex/auth.json"]
        OC["opencode"]
    end

    subgraph EXT["Providers"]
        ANT["Anthropic<br>FAI nonprofit plan / Cesar's"]
        OAI["OpenAI<br>ChatGPT Plus"]
        OR["OpenRouter<br>pay as you go"]
        OL["Ollama on the Arc B580<br>127.0.0.1:11434, local"]
    end

    HM --> ORCA
    HM --> ZED
    HM --> CLI
    STY --> ZED
    SOPS -. "file reference" .-> OC

    ORCA --> CF
    ORCA --> CP
    ORCA --> CX
    ORCA --> OC
    ZED -- "claude-agent-acp" --> CF
    ZED -- "claude-agent-acp" --> CP
    ZED -- "codex-acp" --> CX
    ZED -- "opencode acp" --> OC

    CF -- "OAuth" --> ANT
    CP -- "OAuth" --> ANT
    CX -- "ChatGPT sign-in" --> OAI
    OC -- "API key" --> OR
    OC --> OL
```

## Consequences

- **Gone with VS Code**: `pkgs/vscode` and its bump, the overlay, the settings, keybindings and
  MCP mirror, `vscode-extensions-dump` from `update` and `upgrade`, the embedded-shell grammar
  (Zed's Nix extension has no equivalent injection; shell inside Nix strings reads as one string
  again), the Remote-SSH paste bridge, and the Vicinae recents and MIME defaults, now Zed's. The
  machine-wide markdownlint rules moved to their own module first.
- **Not touched**: VS Code's data on disk (`~/.config/Code`, `~/.vscode`, `~/.vscode-server`)
  stays, and restic still excludes its re-downloadable parts until it is deleted by hand. The
  Antigravity IDE, a VS Code fork, stays, and so does this repo's `.vscode/settings.json` it reads.
- **Declared as merges, not mirrors**: Orca's settings (the permission mode, the default agent,
  the terminal themes, the plugins) are pushed through its own runtime API at every start and
  rebuild, and Zed's are merged into its file at activation, so a UI change to a declared key
  lasts until the next one. Orca's app theme and "Open in" are out of that API's reach and stay
  one-time clicks, listed in its note.
- **Orca writes into Claude's `settings.json`** (a status-line hook, optionally the theme), which
  here is a symlink into the repo: it surfaces as a `git diff` to review, not silently.
- **Isolation is a choice per agent, not a sandbox.** The account is picked by the wrapper; a
  worktree separates checkouts, not trust; Zed's own MCP servers stay empty because it would hand
  them to every agent; edit predictions are off so no buffer leaves for a hosted model unasked.
- **One Electron app swapped for another**: VS Code leaves, Orca arrives, and Zed is native
  (GPUI on Vulkan), so the editor itself got lighter (about 300 MB resident, measured in its note).

## Rolling back

Every step is its own commit, so the revert is `git revert` of the removal commit
(`chore(vscode): decommission VS Code`), then `rebuild`: the module, the package and its bump come
back as they were, and the settings files return to the repo with their history. The data VS Code
kept on disk was never deleted. Orca, Zed and the OpenCode changes are independent commits and can
stay or go on their own.
