# usage-audit: which apps show any sign of being used

`tools/usage-audit/package.nix`, run by hand with `nix run .#usage-audit`. It lists every app in
`home.packages` next to the traces of its use, with the apps that show NO trace at the top.

## Why it is a report and never a gate

`dead-config` answers "is this declared and never READ by the config", which the tree alone can
settle. "Do I still use this app" cannot be settled by the tree at all: it is a question about
runtime, and in the end a decision of mine. So nothing here fails and nothing is removed: the
output is a list to argue with, and the decision to delete is a commit, like any other.

## The signals

| Column            | Source                                                                                       | What it catches                                    |
| ----------------- | -------------------------------------------------------------------------------------------- | -------------------------------------------------- |
| Last typed        | atuin's `history.db` (dated, since 09/09/2026) plus `~/.zsh_history`                         | a CLI I type                                       |
| Launched          | Vicinae's `~/.local/share/vicinae/metadata.json`, `visit_count` per `applications:<id>`      | a GUI I open from the launcher                     |
| Wired by `config` | the binary named in a `.lua`/`.qml`/`.json`, or `/bin/<name>` or `getExe <name>` in a `.nix` | a keybind, a bar widget, a unit, an editor setting |
| Wired by `module` | an enabled `programs.<name>` in home-manager                                                 | shell integrations, used without typing the name   |
| Wired by `mime`   | `xdg.mimeApps.defaultApplications`                                                           | what a double click in Dolphin opens               |

**The launch counts restarted on 13/10/2026**, when Vicinae replaced rofi: rofi's drun cache is
left on disk but never read, since stale counts from a launcher that is gone would read as current
use. With no `metadata.json` (Vicinae not run yet, or the file unreadable) the column says `n/a`
and stderr says why, instead of an empty cell that looks like "never opened". The format was read
from 0.29.0's `visit-tracker.cpp`, so a Vicinae bump that changes it shows up as `n/a`, not as zeros.

**A zsh alias counts for its target**: `ls` in the history is a use of `eza`, since the alias table
is read from the evaluated config and not from the text.

**A bare name in a `.nix` is NOT a use.** The module that installs a package names it too, so that
test marked all 113 apps as wired on the first try. Only a CALL counts.

**atime was considered and rejected**: the store and btrfs mount with `noatime`/`relatime`, so a
binary's access time says nothing about the last launch.

## The first run (29/09/2026)

113 apps with something to launch (themes and data dirs are skipped). With every signal in, 22
showed no trace at all. The run went 41, 28, 22 as the alias, module, MIME and `getExe` signals
went in, and the 22 left are the list for the first review, in
[open-items](../../open-items.md). Two classes stay blind on purpose, since telling them apart
would cost more than reading the list: a tool used THROUGH another tool (`fd` by yazi, `wl-clipboard`
by a script's `runtimeInputs`) and a rescue tool that is right to sit unused.

## The t480s review (25/12/2026)

47 of 162 apps showed no trace. Four left the laptop, where nothing called them and none had left
data behind; the desk keeps all four, each as a module only its `home.nix` imports:

| App             | Module                                                                                         |
| --------------- | ---------------------------------------------------------------------------------------------- |
| Bisq 2          | [`modules/home/apps/bisq2.nix`](../../../modules/home/apps/bisq2.nix)                          |
| Antigravity IDE | [`modules/home/apps/antigravity-ide.nix`](../../../modules/home/apps/antigravity-ide.nix)      |
| Czkawka         | [`modules/home/apps/czkawka.nix`](../../../modules/home/apps/czkawka.nix)                      |
| pamixer         | [`modules/home/desktop/pamixer.nix`](../../../modules/home/desktop/pamixer.nix)                |

The rest stay on purpose. The desk has not been audited yet, and a trace is per machine: its
answer can differ, for these four too.

## What it does not do yet

**It skips what is not in the local store, in silence.** The list comes from the evaluated tree and
the binaries from disk, so after a lock update and before the `rebuild` the changed packages drop
out. On 25/12/2026 the same laptop read 112 apps instead of 162 that way, with Bisq 2 and the
Antigravity IDE among the missing. Run it right after a `rebuild`.

It reads my `~`, so it runs on the machine and never in the CI. Keeping a HISTORY of these runs, so
the pipeline can read the trend without reaching the machine, is an open question in
[ideas](../../ideas.md#app-usage-as-observability).
