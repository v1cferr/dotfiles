# Zed

Module: [`modules/home/apps/zed.nix`](../../../modules/home/apps/zed.nix)

Zed ([zed-industries/zed](https://github.com/zed-industries/zed), GPL-3.0) is the graphical code
editor since 06/12/2026, the editor half of what replaced VS Code; [Orca](orca.md) is the agent
half. It is native Rust on GPUI, with no Electron, and it speaks the Agent Client Protocol (ACP),
so the agents it shows in its panel are the same CLIs the terminal runs.

## The package

`unstable.zed-editor`, layer 2 of the version strategy: Zed releases every week or two and the
26.05 channel would sit months behind (1.30.2 on unstable against upstream's 1.31.0, 06/12/2026).
No custom package and no extra input: nixpkgs builds it from source and cache.nixos.org serves it.
`auto_update` is off, since the binary lives in the store.

## Who owns the settings

home-manager's `programs.zed-editor` keeps `mutableUserSettings` at its default, `true`: at
activation it MERGES the declared keys into `~/.config/zed/settings.json` (declared wins on a
conflict) and leaves the file a plain, writable file. That is rule 14's idempotent activation:
Nix owns the keys it declares, Zed owns the file and every key it writes from the UI. A UI change
to a declared key lasts until the next activation; to keep one, declare it.

That merge is DEEP (`$dynamic * $static`), so it only ever adds: an entry dropped from Nix stayed
in the file. On 06/12/2026 the renamed `claude-pessoal` left "Claude Code (Pessoal)" behind, and
Zed failed with "native binary not found". So a second step (`zedSettingsDeclared`) runs right
after it and lets every DECLARED top-level key replace the file's whole (`. + $declared`): inside
`agent_servers`, `languages` or any other declared key, the file is exactly what Nix says. Keys
Nix never names stay Zed's. The other side of it: `agent` is declared since 31/12/2026, so a model
picked in Zed's own agent panel lasts until the next activation.

Rejected: a mirror symlink into the repo, the old VS Code contract. Zed saves by rename
(zed-industries/zed#65270 is about a settings file that stops hot-reloading after one), so a
symlink would be replaced by a regular file on the first UI toggle, silently disconnecting the
repo.

The keymap follows the same merge. Stylix's `zed` target sets the fonts and the theme, a base16 one
generated from the palette ([below](#the-theme-and-the-glass)).

## The theme and the glass

The theme is Stylix's `Base16 <scheme>`, the repo's own palette
([decision 0012](../../decisions/0012-stylix-applies-the-palette.md)).

**It never loaded until 30/12/2026.** `base16Scheme` declared no `variant`, so the generated file
said `"appearance": "unspecified"`. Zed takes only `light` or `dark` and drops the whole file: the
log had `unknown variant` and then `theme not found: Base16 tokyo-night`, and the window ran One
Dark, Zed's fallback, opaque (`#282c33` in a capture). The overrides are keyed by the theme's name,
so the glass went with it. `stylix.nix` now declares the variant, from its own `polarity`. Upstream:
nix-community/stylix#2425, open on that date.

**One layer carries the alpha.** Under the `liquid` profile the window is one sheet at
`my.theme.appAlpha.editor` ([0026](../../decisions/0026-liquid-glass-on-the-apps.md)). Zed paints
its surfaces on top of each other and the alphas add up (zed-industries/zed#55972): at 0.75 each,
the editor would sit at 0.94 and a tab at 0.98. So `background` has the alpha and the editor, the
panels, the tab bar and the terminal are clear over it. The title bar and the status bar are painted
OUTSIDE `background` (read in Zed 1.33's `workspace.rs`), so each carries the alpha itself.

- **The active tab** keeps a light tint of `track`, since its text alone barely tells it apart.
- **The tree's sticky folders** (`panel.overlay_background`) are opaque: rows scroll under them.
- **Menus and popovers** are opaque, Stylix's own `surface` and `elevated_surface`.
- **A zoomed pane** shows a faint ghost of what it covers: Zed paints it with the same `background`.

MEASURED on 30/12/2026, Zed 1.33.0 in a headless sway with its own home, over white and then over
black: the whole window is one color in each (`#53545c`, `#13141c`), an alpha of 0.75.

**The syntax is folke's, from the palette** (30/12/2026, in every glass profile). base16 has one slot
for variables and properties, red, and leaves the operators plain, which is not Tokyo Night. The
overrides follow folke's treesitter groups: variables in the text color, properties teal, operators
sky, parameters yellow, keywords purple. Types take `cyan`, since folke's `#2ac3de` has no palette key.
Comments keep folke's `dim`, faint over a bright photo.

Rejected: the "Tokyo Night Themes" extension (ssaunderss). Its text, `#a9b1d6`, falls to 4.1:1 over
a bright background at 0.75, where the palette's holds 5.3:1 (both computed), and it would need a twin for
each other preset.

## What was carried over from VS Code, and what was not

Carried, with Zed's own key: the VS Code base keymap, autosave a second after an edit, format on
save, the session restored on start, pinned tabs on their own row, telemetry off, and Shift+Enter
in the terminal sending ESC plus CR (a new line inside Claude Code's prompt).

Left behind on purpose: the Copilot, GitLens and Tabnine settings (no such extensions here), the
Windows terminal profiles and UNC hosts (they belonged to the FAI Windows machine through
Settings Sync), the file nesting patterns (Zed has no nesting), the custom layout command (Orca
owns the agent layout now), and the MCP servers of VS Code's chat (see isolation below).

## Git history, the GitLens replacement

VS Code had Source Control with GitLens' commit list under it: click a commit, see its files,
click a file, see its diff. Zed 1.30 has all three natively, read from its binary on 06/12/2026:

- **The git panel** has two tabs, Changes (staged and unstaged, as a tree here) and History
  (`git_panel::ActivateHistoryTab`), the commit list of the branch.
- **The Git Graph** (`git graph: open` in the command palette) draws every branch; a commit opens
  in a commit view (`git_graph::OpenCommitView`) with its changed files
  (`git_graph::ToggleChangedFilesView`), each one opening its diff.
- **A file's own history** is `git: file history` on an open buffer.

A dock shows one panel at a time, so the tree and the git panel cannot stack top and bottom in one
side, the arrangement VS Code allowed. Orca's right sidebar has the same limit (one tab of
`rightSidebarTab`); its Source Control tab lists a branch's commits and their files too.

## VS Code's layout and look

Chosen on 31/12/2026 from real captures of three variants. Until then the window opened with two
columns before the code and neither was the file tree: Zed's new default docks the threads list on
the left and opens it by itself, and the git panel was declared open on top of the tree.

- **Left**: the file tree, open. The git panel is CTRL+SHIFT+G, the tree again CTRL+SHIFT+E.
- **Bottom**: the shell (CTRL+J).
- **Editor area**: the agents' CLIs, as tabs that split beside the code.
- **Right**: Zed's agent panel and the threads list (CTRL+ALT+J), both closed.

`starts_open` and `auto_open` only decide for a project Zed has not seen: a known one restores its
last panels. MEASURED on 31/12/2026, Zed 1.33.0 in a headless sway: a session saved with the threads
list and the git panel open came back with both. CTRL+ALT+J and CTRL+SHIFT+E, once per project.

The look is my old `settings.json`'s: `vscode-icons`, code at 14 (13 in the terminal, both over
Stylix's sizes), and VS Code's defaults it never turned off, the minimap and the sticky scroll. The
colors stay the palette's, since that VS Code was on Tokyo Night too.

The interface is at `ui_font_size` 18, with the `comfortable` density. Zed has no icon size of its
own: icons are drawn in proportion to that font (a status bar one is 14 px at Zed's default of 16),
so the 14 of the first version made them about 12 px, too small to click. Compared on 31/12/2026 at
2560x1440: 16 is Zed's default, 20 cuts more of the names in the tree. The code's size is separate.

Rejected:

- **An activity bar.** Zed has none: zed-industries/zed#58868 added one, off by default, and was
  closed on 09/06/2026 as not matching its design vision. The panel buttons stay in the status bar.
  Carrying the patch would mean building Zed from source at every release.
- **The menu bar always shown** (`title_bar.show_menus`): it takes a whole second row.
- **The "VSCode Dark Modern" theme**: no glass, and a palette of its own
  ([decision 0012](../../decisions/0012-stylix-applies-the-palette.md)).
- **`agent.enabled = false`**, which removes the threads list for good: it takes the ACP agents too.

## Languages

Built in: Rust, Python, TypeScript and JavaScript (TSX included), C and C++, Bash, Markdown, JSON
and JSONC, YAML, CSS. Added as Zed extensions, which Zed downloads on its first start (state, not
the store): `nix`, `html`, `toml`, `sql`, `dockerfile`, `haskell`, `markdownlint` and the
`vscode-icons` theme. Zsh files
are read as shell through `file_types`.

The language servers come from the project, not from a global install:
`load_direnv = "shell_hook"` gives Zed the same devShell the terminal gets, so a project's
toolchain is also its editor's ([the devShell](../repo/flake.md)). Nix is the exception that is
global on purpose: `nixd` and `nixfmt` are in `modules/home/packages.nix`, and `nil` is turned off
so the two servers do not fight. Where a project brings no server, Zed downloads its default one,
and nix-ld lets that binary run.

This repo's own `.zed/settings.json` gives nixd the flake's nixpkgs and the desk's NixOS and
home-manager options, the same expressions `.vscode/settings.json` gives the Antigravity IDE. Plain
JSON on purpose: `data-syntax` reads it strictly. Both depend on the workspace root being this
flake and on the host being named `ex-b560m-v5`.

Markdown does not format on save: Zed's formatter is Prettier, which would rewrite emphasis and
lists against markdownlint. The `markdownlint` extension reports instead, reading the global
`~/.markdownlint.jsonc` (`modules/home/shell/markdownlint.nix`) unless the repo has its own.

## The agents

Zed can download its own ACP adapters and agent binaries from its registry. None is used here:
each agent is a `custom` entry pointing at a store path.

| Agent                 | Adapter                         | What it runs                                       |
| --------------------- | ------------------------------- | -------------------------------------------------- |
| Claude Code (FAI)     | `claude-agent-acp` (llm-agents) | `claude-fai`, through `CLAUDE_CODE_EXECUTABLE`     |
| Claude Code (Cesar)   | `claude-agent-acp` (llm-agents) | `claude-cesar`, through `CLAUDE_CODE_EXECUTABLE`   |
| Codex                 | `codex-acp` (llm-agents)        | the repo's `pkgs.codex`, its `CODEX_PATH` default  |
| OpenCode              | none, `opencode acp` is native  | the repo's `opencode`                              |

Both adapters are overridden to default to THIS repo's binaries (`unstable.claude-code`,
`pkgs.codex`), so llm-agents' own copies never enter the closure, and the Claude entries go one
step further and run the WRAPPERS, which set `CLAUDE_CONFIG_DIR` and the per-account MCP servers
([claude-code](claude-code.md)). The login is each CLI's own: no key is given to Zed.

MEASURED on 06/12/2026: an ACP `initialize` sent to each adapter answered with protocol 1 and
its capabilities; `codex-acp` offers the ChatGPT sign-in, the one `forced_login_method` allows.
No prompt was sent, so nothing was billed.

**The CLIs in a terminal, the default way in (06/12/2026).** The ACP panel above works, but the
agents' own terminal UI is the one used: four Zed tasks start `claude-fai`, `claude-cesar`,
`codex` and `opencode` in a new terminal tab of the EDITOR area, in the project root, through the
same wrappers (the right dock until 31/12/2026; the terminal panel has one dock, now the shell's).
Keys: CTRL+ALT+C (FAI), CTRL+ALT+SHIFT+C (Cesar), CTRL+ALT+X (Codex), CTRL+ALT+O
(OpenCode); also `task: spawn` in the palette. Shift+Enter in that terminal is a new line in Claude's prompt (the keymap).

## Isolation

- **`context_servers` is empty on purpose.** Zed forwards its own MCP servers to external agents
  over ACP, so a server declared here would reach the FAI and the Cesar agent alike. Each
  agent keeps the MCP set its own config declares.
- **Edit predictions are off** (`edit_predictions.provider = "none"`): they send the buffer to a
  hosted model, which is exactly what FAI code must not do by accident.
- **The account is chosen per thread**, by picking the FAI or the Cesar entry. Nothing stops
  the Cesar agent from opening a FAI checkout: the boundary is the choice, not the editor.

## Measured

On the desk (Arc B580, Hyprland), 06/12/2026, opening this repo:

- Native Wayland (`xwayland=false`, class `dev.zed.Zed`), rendering through Vulkan on the B580:
  the log lists the Arc, llvmpipe and a GL path, and selects the Arc after its configuration
  test. Upstream's transparent window on Arc (#63565, a BMG G31 card) did not show on this G21.
- The window appeared 0.7 s after a cold launch and 0.29 s after a warm one.
- 295 to 305 MB resident, 5% of one core 20 s after opening, before any language server.

The cold number is the first launch with an empty data folder; it is not a cold disk cache.

## Remote development

`ssh://` projects work out of the box: Zed uploads its remote server to the host on first
connect. `installRemoteServer` (the reverse, this machine as the HOST) stays off.
