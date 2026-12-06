# Orca

Modules: [`modules/home/apps/orca.nix`](../../../modules/home/apps/orca.nix),
[`modules/nixos/services/orca.nix`](../../../modules/nixos/services/orca.nix)

Orca ([stablyai/orca](https://github.com/stablyai/orca), MIT) is the primary agentic development
environment since 06/12/2026: one window that runs several CLI agents side by side, each in its
own git worktree, with a diff review, a terminal and an "Open in" menu for the editor. It replaced
VS Code as the place where agent work happens; [Zed](zed.md) replaced it as the editor.

## Where the package comes from

nixpkgs does not have it: its `orca` is the GNOME screen reader, a name clash and not an old
version (checked on nixpkgs-unstable, 06/12/2026). The package is
[numtide/llm-agents.nix](https://github.com/numtide/llm-agents.nix)'s `orca`, a repack of the
official `.deb` with the libraries Electron dlopens on the RUNPATH and the runtime tools the deb
declares (git, openssh, wl-clipboard).

How it enters the flake, and what was compared:

- **The input follows `nixpkgs-unstable`**, so the lock gains no third nixpkgs. Upstream's README
  supports following an unstable nixpkgs and warns that a stable one breaks.
- **Its overlay (`shared-nixpkgs`) is applied to the unstable instance only**
  (`flake/overlays.nix`), which gives `pkgs.unstable.llm-agents.<name>`: layer 2 of
  the version strategy, read the same way as every other `unstable.x`, and no extra nixpkgs
  instance in the evaluation.
- **Its binary cache (`cache.numtide.com`) is NOT trusted here.** Following our nixpkgs already
  changes the store paths, so the cache would rarely hit, and adding a third party's signing key
  to `nix.settings` is a trust decision of its own. Orca is a deb repack and the ACP adapters are
  small npm builds, so building them locally or in the nightly CI is cheap.
- **Rejected: a `pkgs/orca` of my own** with a `mkVendoredBump`. It would be the codex pattern,
  but llm-agents.nix already maintains the exact repack, updated daily, with the dlopen fixes
  already found; a copy would be a fork to keep in sync by hand.

Updates arrive with the lock: `update` bumps the input, and the nightly CI builds it. Upstream
releases about once a day and llm-agents.nix trails by about a day (1.4.291 against 1.4.292,
06/12/2026).

## What is declared, and what is not

Orca keeps its settings as a JSON document (domain `settings`) inside
`~/.config/orca/profiles/<profile>/profile-state.db`, a SQLite file it rewrites at runtime with a
revision and a content hash. Nix never writes that file. It declares three things instead:

- **`/etc/orca/managed-policy.json` with `disableTelemetry: true`**, Orca's documented MDM file.
  Orca fails CLOSED on a policy that is malformed, unreadable or a SYMLINK, so `environment.etc`
  writes it as a copy (`mode = "0644"`, root-owned) and never as the default store link. A
  policy that sets nothing else keeps Orca local-first: no sign-in is required. The policy
  cannot carry app settings: on 1.4.291 its parser accepts only `requireSignIn`,
  `allowedOrgIds`, `ssoDomainHint`, `offlineGraceHours` and `disableTelemetry` (read in
  `orcad-server.js`, 06/12/2026).
- **The settings, pushed through Orca's own runtime API** by `orca-settings`, the script the
  module builds. It calls the same methods the `orca` CLI uses (`settings.update` and
  `settings.mutateAgentLaunch`) over the runtime's local socket, so Orca validates and stores
  every value itself: an unknown key comes back as `invalid_argument`, never as a half-written
  database. It also installs the declared plugins with `orca plugin install`.
- **No autostart.** Orca is opened by hand; nothing launches agents at login.

| Declared in `orca.nix` | Value                             | Why                                                                      |
| ---------------------- | --------------------------------- | ------------------------------------------------------------------------ |
| Permissions            | **Approve for me** (`auto`)       | each CLI's own auto mode instead of its bypass flag                      |
| Default agent          | `claude`                          | plain `claude` is the FAI wrapper; Cesar's account is not a second agent |
| Default surface        | `terminal`                        | each agent's own CLI, not Orca's chat UI                                 |
| Terminal themes        | Tokyo Night / Tokyo Night Light   | Stylix's palette                                                         |
| Plugins                | `stablyai.orca-tokyo-night-theme` | content only, from the official catalog                                  |

**When it applies.** At every Orca start: Orca rewrites `~/.config/orca/orca-runtime.json` when it
launches, a user path unit (`orca-settings.path`) watches it, and the service waits for the
socket. And at every home-manager activation, for an Orca already open. With Orca closed the
script does nothing. It is a MERGE, like Zed's: a key changed in the UI holds until the next
start or rebuild puts the declared value back, and keys the module does not name stay the
app's. The auth token comes from that 0600 metadata file inside `jq`, so it never reaches argv,
the store or a log.

**What the API cannot reach**, and so stays a one-time click: the APP theme (the plugin's Tokyo
Night, `pluginAppThemeDark` / `pluginAppThemeLight`) and "Open in" (`openInApplications`, Zed).
Both are settings of the Electron app, not of the runtime, and the runtime refuses them
(`Unrecognized key`). Codex and OpenCode need no Command override: Orca finds `codex` and
`opencode` on the PATH by those names.

**The permission default is the one setting that matters most.** Orca pre-fills each CLI's bypass
flag for new launches, and its own docs say a worktree "is an isolated checkout, not a security
sandbox". With Approve for me, Orca launches Claude with `--permission-mode auto`, Codex with
`--approve-for-me` and agy with `--mode auto`, so a classifier approves routine actions and risky
ones still stop. OpenCode has no such mode and keeps the ask-first rules of [its note](opencode.md).
A per-agent custom argument opts that agent out of the global switch, so a bypass flag typed
into one agent's arguments survives the declared default.

## One Claude agent, not one per account

Orca lists agents by CLI, not by account: there is ONE Claude row, and its Command runs plain
`claude`, which here is the FAI wrapper. `claude-cesar` does not show up as a second agent, and
pointing the one row at it would make every chat Cesar's.

Orca's own account switcher (Settings, AI Provider Accounts, or `orca account add`) is not the way
in either: it runs a fresh `claude login` into a folder of Orca's, and the wrappers export
`CLAUDE_CONFIG_DIR` unconditionally, so the switch would not reach a wrapped launch, and an
unwrapped one would carry no per-account MCP set. So Cesar's account runs in Orca as a TERMINAL:
open a terminal tab in the worktree and type `claude-cesar`. In [Zed](zed.md) both accounts are
agents of their own, because Zed's entries are declared per command.

## The agents are the ones already installed

Orca bundles no agent: it runs the CLIs it finds on the PATH, or the executable typed in an
agent's Command field. So the subscriptions are reused through the existing logins and nothing
new is bought: Claude Code through its OAuth in `~/.claude-fai` and `~/.claude-cesar`
([claude-code](claude-code.md)), Codex through the ChatGPT sign-in in `~/.codex/auth.json`
([codex](codex.md)), OpenCode through the sops key. Orca never sees a
token: it starts the CLI, which reads its own credentials.

Two upstream behaviors to know, read in the source on 06/12/2026:

- **Orca writes into Claude's `settings.json`.** It installs a status-line hook and can sync the
  theme into the `settings.json` of the config dir the agent runs under. Here that file is a
  symlink into the repo (`modules/home/shell/claude/settings-*.json`), so whatever Orca adds shows
  up as a `git diff`. That is the mirror doing its job: review the diff, commit what is wanted,
  and turn the theme sync off in Orca if it keeps fighting the repo.
- **Orca has a managed Claude runtime** that downloads Claude Code from Anthropic's release
  bucket, but its chats PREFER the user's own install. With the wrappers on the PATH and set as
  the Command, the managed one has no reason to start; if `~/.config/orca` ever grows a Claude
  binary, that is the place to look.

## Isolation

Worktrees separate checkouts, not trust: an agent in one still reads anything its user can. What
actually keeps the FAI and the Cesar accounts apart is the WRAPPER chosen per agent, which
sets `CLAUDE_CONFIG_DIR` and with it the credentials, the memory and the MCP servers. Orca's
"account hot-swap" works on the same folders and is NOT a boundary: one Orca window can run both
accounts, so the account is chosen per agent, per project. Orca's own MCP list (Settings, MCP
servers) is global to the host, which is why none is configured there: each agent keeps the MCP
set its own config declares.

## Known issues

From upstream's tracker on 06/12/2026, none reproduced here yet: a blank window on Wayland with
NVIDIA (#53293, not this machine's Arc), a Wayland app id that does not match the desktop file
(#29171), and notification focus on Wayland (#33137). The window class is `orca`, which the
package's desktop file already declares as `StartupWMClass`.
