# Orca

Modules: [`modules/home/apps/orca`](../../../modules/home/apps/orca/default.nix),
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
- **Every setting below, held against the UI** by `orca-settings`
  ([its script](../../../modules/home/apps/orca/scripts/settings.py)). Orca keeps two
  kinds of settings, and each goes in by the route Orca itself uses:
  - RUNTIME settings go through the calls the `orca` CLI makes over the runtime's local socket
    (`settings.update`, `settings.mutateAgentLaunch`), so Orca validates and stores each value:
    an unknown key comes back as `invalid_argument`. Plugins go through `orca plugin install`.
  - APP settings belong to the Electron app, and the runtime refuses them (`Unrecognized key`).
    They are written into the `settings` document of the profile database, ONLY while Orca is
    closed and in the same transaction shape the app uses: the payload, its sha256 as
    `content_hash`, the next global `revision` in both the document and `profile_state_meta`.
    A database whose `schemaVersion` or `domain_version` is not the one read here (1, on
    1.4.291) is left alone with an error, never rewritten.
- **It opens at login** (`my.autostart.orca`, since 09/12/2026) on workspace 2 without focus, by a
  window rule in `hypr/lua/rules.lua`. Orca has no start-hidden flag, and its close-to-tray
  (`minimizeToTrayOnClose`) is Windows-only, so on Linux closing the window quits it (read in the
  1.4.294 bundle, 09/12/2026). `orca serve` is no background mode either: it refuses to start beside
  the desktop app. The cost is its memory, about 2.3 GiB RSS open with agents (09/12/2026).

| Declared in `orca/default.nix` | Route   | Value                                                          |
| ------------------------------ | ------- | -------------------------------------------------------------- |
| Permissions                    | runtime | **Approve for me** (`auto`), never a bypass flag               |
| Default agent                  | runtime | `claude`, FAI unless Orca's switcher picks another             |
| Default surface                | runtime | `terminal`, each agent's own CLI                               |
| Terminal themes                | runtime | Tokyo Night / Tokyo Night Light (Stylix's)                     |
| Plugins                        | runtime | Tokyo Night, Git Sync, Material Icons; Nix, systemd, QML, HTTP |
| Editors                        | runtime | SQLite, Excalidraw, Image Markup, Word, Spreadsheet            |
| Community panels               | runtime | Pitwall, Agent Progress, Ballast, Git Log, Claude Memory       |
| OpenCode spend                 | runtime | OpenRouter Credits, my own, in the status bar                  |
| Fresh base                     | runtime | a new worktree branches from a main fetched now                |
| Quick Commands                 | runtime | rebuild, update, flake check, orca drift (`nix-*`)             |
| App themes                     | app     | the plugin's Tokyo Night / Tokyo Night Light                   |
| Icon theme                     | app     | the plugin's Material Icons                                    |
| Terminal font                  | app     | `my.fonts.ui`, then Noto Sans Symbols 2 (no color emoji)       |
| Open in                        | app     | Zed (`zeditor`)                                                |
| Worktree folder                | app     | `~/Projects/.worktrees` (persisted, backed up)                 |
| Compare against upstream       | app     | ahead/behind against origin                                    |
| Agent sleep (experimental)     | app     | on, after 30 min idle (Orca's default window)                  |
| New projects open on           | app     | the desk, on the t480s only (`my.orca.newProjectsOn`)          |
| Spellcheck                     | prefs   | `en-US` + `pt-BR`, in Chromium's `Preferences`                 |

**When it applies, so the UI cannot drift:**

- **Before the window opens**: `orca-ide` is wrapped (the Hydra pattern), and the desktop entry
  calls it by name, so every launch first writes the app settings (and the spellcheck languages) back. A second launch while
  Orca runs writes nothing.
- **When Orca starts**: it rewrites `~/.config/orca/orca-runtime.json`, a user path unit watches
  it, and the runtime settings and plugins land as soon as the socket answers.
- **Every 30 s while it runs** (`orca-settings.timer`): a runtime setting changed in the UI is put
  back. The check is two local reads and writes nothing when there is no drift (measured: the
  revision did not move). An app setting changed in the UI is logged and comes back at the next
  start, because the running app owns its database.
- **At every activation**, for an Orca already open.

Every step runs even when another fails, the permission mode first, and any failure still leaves
the unit failed. Until 23/12/2026 the plugins ran first and one refusal stopped everything after
it: Excalidraw's 2.6.0 changed its fingerprint, and the permission mode was found on `full-access`
with the unit failing since at least 22/12/2026. A failed `orca-settings` usually means a plugin
to review again: `orca plugin install <id>` without `--approve` prints what it asks for now.

`orca-settings check` reports drift and changes nothing. The auth token is read from the 0600
runtime metadata inside the script, so it never reaches argv, the store or a log. Codex and
OpenCode need no Command override: Orca finds `codex` and `opencode` on the PATH by name.

MEASURED on 06/12/2026: with Orca open, a terminal theme changed through the API was restored
by `apply`; `prelaunch` with Orca open left the revision untouched; on a COPY of the profile
database with no runtime, `prelaunch` wrote "Open in", the hash and both revisions matched and
`PRAGMA integrity_check` returned ok, and a second run found no drift. Not yet seen: a real
Orca start reading a prelaunch write, since closing Orca ends the session that tested it.

**Agent sleep** (`experimentalAgentHibernation`, `agentHibernationIdleMs`) is the only automatic
unload Orca has (1.4.304, read 12/12/2026): it stops the terminal of a FINISHED background agent
idle for the window (1 min to 24 h, default 30 min) and resumes the session when it is opened.
Sleeping a whole workspace is manual only (right click, Sleep). Both keys are app settings: the
runtime's `settings.get` does not return them. 30 min, not less, so an agent whose diff is still
being read is not put to sleep under it.

**The permission default is the one setting that matters most.** Orca pre-fills each CLI's bypass
flag for new launches, and its own docs say a worktree "is an isolated checkout, not a security
sandbox". With Approve for me, Orca launches Claude with `--permission-mode auto`, Codex with
`--approve-for-me` and agy with `--mode auto`, so a classifier approves routine actions and risky
ones still stop. OpenCode has no such mode and keeps the ask-first rules of [its note](opencode.md).
A per-agent custom argument opts that agent out of the global switch, so a bypass flag typed
into one agent's arguments survives the declared default.

## The t480s is a window to the desk

Orca is centralized on the desk since 28/12/2026. On the t480s the desk is a saved environment,
`desktop`, and `my.orca.newProjectsOn` holds its id, so a new project opens there by default. Read
in the 1.4.324 source (28/12/2026): "New projects open on" in Settings, Remote hosts is the key
`activeRuntimeEnvironmentId`, the id of a saved environment, or `null` for this computer.

- It is an APP setting: `settings.update` does not know the key, and the app changes it only through
  a call of its own window. So it lands at the next start of Orca, never in one already open.
- It is a default, not a lock: the host can still be picked for each project. It also becomes the
  first host for tasks with no project (Jira) and for the provider account settings. Existing
  projects stay on the host that has them, and the `orca` CLI ignores it.
- The id belongs to the PAIRING. Removing `desktop` and pairing again makes a new one, and Orca
  resets an id it does not know to `null`: take the new one from `orca environment list`.

## A new worktree is set up before its agent

[`orca.yaml`](../../../orca.yaml), at the repo root, is Orca's per-repo file. Its setup runs in
every new worktree of the dotfiles, and `setupAgentStartupPolicy: wait-for-setup` holds the agent
until it finishes, so no agent commits before the hooks exist:

- `direnv allow`: direnv's consent is per PATH, and a worktree is a new path, so without it the
  devShell never loads there and the agent works with the user's tools instead of the pinned ones.
- `direnv exec . true`: enters the devShell once, which installs `.git/hooks/pre-commit` (the
  git-hooks shellHook) and fills the worktree's own `.direnv` cache, so the first `cd` is fast.
  MEASURED on 06/12/2026: the devShell warm-up takes about 4 s with the store already populated.

Orca asks to APPROVE the setup content the first time, and again whenever it changes: a script
that runs on its own is trusted per version, the same consent direnv asks for.

## Automations: they run only when something is broken

`automations` in the module declares them, and `orca-settings` creates each one that is missing,
by name, disabled first, then holds it on or off by its `enabled` (a switch in the UI is put back
within 30 s, like any declared setting). Run now bypasses the precheck, so a manual test does
spend quota. Other edits made in the UI stay the app's.

They belong to ONE host, the desk (`my.orca.runsAutomations`, since 28/12/2026): declared for both,
"dotfiles health" existed and was enabled on the desk and on the t480s, two runs of one check. An
automation that merely stops being declared is left as it was, still enabled, because the script
only looks at the names it is given. So a host that does not run them gets those names in
`automationsOff`: it never creates one, and switches off a copy it already has. Off and not
removed, because `orca automations remove` also deletes the run history.

"dotfiles health" (06/12/2026, enabled the same day) is the first. It is weekly, Monday 09:00 São Paulo, on plain
`claude` (the FAI wrapper) with Sonnet, in a new worktree per run with the `orca.yaml` setup. Its
PRECHECK is the point: Orca starts the agent only when the precheck exits 0, and it is the CI's
last finished run of `nix.yml` on `main` being a failure (a `cancelled` run, one superseded by a
newer push, is skipped). A healthy week ends at a one-second `gh` call. The first idea was a
local `nix flake check`, rejected: it takes minutes, and Orca caps a precheck at 600 s. The agent
commits its fix and never pushes; the checkpoint marks the worktree for review.

## Cleanup

A finished task leaves nothing behind, without a click (asked for on 09/12/2026): `orca-prune`,
on a user timer every 10 minutes, removes each worktree whose task is over, with its card and its
branch, and then deletes the merged branches no worktree holds. Upstream, `branch-prune.yml` does
the same for the remote branches ([github-settings](../repo/github-settings.md)).

A worktree goes only when ALL of these hold, and `orca-prune --dry-run` lists what would go:

| Condition                                                  | What it protects                                    |
| ---------------------------------------------------------- | --------------------------------------------------- |
| not pinned in Orca                                         | a workspace I keep on purpose                       |
| no agent `working` in it, and 30 minutes with no activity  | an agent still on the task after its merge          |
| `git status` clean, untracked files included               | anything not committed                              |
| main holds the branch AND its reflog has more than a birth | a worktree made a minute ago, which is also in main |
| or its upstream is `[gone]` with no commit off the remotes | the squash-merged PR, which main does not contain   |

The removal is Orca's own `orca worktree rm --force --delete-branch`, so the card goes with the
folder. `--force` only stops an idle agent's terminal: the tree was proven clean first.

Two bugs fixed on 29/12/2026. The unit failed at every tick because Orca lists `~/Videos/Torrent`,
a plain folder, as a repo; a folder that is not a git repo is skipped now. And the branch pass had
NEVER deleted a branch: its fields were split on a tab, which `read` folds as whitespace, so the
empty "held by" field of a free branch vanished and the branch read as held. The separator is
`0x1f` now.

A repo with no `origin` is measured against its LOCAL `main` (or `master`), with no fetch, since
30/12/2026. My Obsidian vault is one: every tick logged `fetch failed` and `Not a valid object name
origin/main`, and no worktree there could ever be found finished. With neither branch, the repo is
skipped.

Orca's built-in cleanup rules stay OFF, which is why this script exists. Its `merged` rule counts a
worktree with ZERO commits ahead of its base as merged (`rev-list --count base..HEAD == 0`, read in
`orcad-server.js` on 06/12/2026), so a worktree created a minute ago, before its agent commits
anything, matches it and could be removed within seconds. The reflog condition above is the
difference.

## Jira: my own site, connected from sops

My personal Jira (`v1cferr.atlassian.net`) is Orca's default task source. The credential follows
the repo's secret path ([secrets](../repo/secrets.md)): the Bitwarden item `Jira (Orca)` holds
the Atlassian e-mail in `username` and an API token in `password`; `sync-secrets` turns them into
the sops keys `jira_email` and `jira_api_token`, readable by my user only. `orca-settings` reads
both from `/run/secrets` at runtime and hands them to Orca's own `jira.connect` over the local
socket when the site is not connected yet; Orca keeps the credential in its keyring from there.
Neither the e-mail nor the token reaches the tree, the store, argv or a log. Until the keys
exist, the module declares nothing for Jira.

Rotating the token: replace it in Bitwarden, `sync-secrets`, then disconnect the site in Orca's
Settings; the next `orca-settings` run connects it again with the new one.

## Orca Mobile: LAN and VPN only, never the relay

The phone app (MIT, `mobile/` in `stablyai/orca`; installed from the store, which ships its
Firebase build) talks to the DESKTOP app itself: `orca serve` refuses to start beside a desktop
on the same profile, so there is no second server. A paired phone gets full file and terminal
access, so it reaches a machine only from home or through the VPN:

- `mobilePairingConnectionMode = "local-only"` (app key): LAN only, never Orca's cloud relay.
  The values are `automatic` and `local-only`, read in the app on 06/12/2026.
- `mobilePairingCustomAddress` is each host's `my.orca.mobileAddress`. The desk's is
  `192.168.1.10`, its LAN address, which also works over the WireGuard VPN, because the router
  forwards `wg` to `lan`. The t480s's is `10.10.10.7`, its own address in the tunnel, so the phone
  needs WireGuard up even on the same Wi-Fi.
- Firewall ([`nixos/services/orca.nix`](../../../modules/nixos/services/orca.nix)): TCP 6768
  from `my.net.lanSubnet` only, by SOURCE, since the LAN NIC also holds a global IPv6. The VPN
  subnet is already accepted whole by `remote-access.nix` on the desk; the t480s opens the port on `wg0`
  (`my.orca.mobileInterfaces`).
- Pairing is by hand: `orca pair --mobile --address <that address>` prints the QR, once per phone;
  `orca pair devices` lists them and `orca pair revoke <id>` removes one. Termix (SSH) stays.

## Git Sync: the status bar's pull and push

Orca shows ahead and behind only inside its Source Control tab; VS Code kept them in the status
bar. [Git Sync](https://github.com/v1cferr/orca-git-sync) is my own plugin for that, published
in its own repo (listed in Orca's plugin directory through its `orca-plugin` topic and `v1.0.0`
tag) and installed here from the flake input that pins it: `main  ↓2 ↑1  ●3`, the focused workspace's branch, the commits to pull
(behind its upstream), to push (ahead of it) and the uncommitted files. Yellow when there is
something to pull, accent when only something to push, green in sync. Pressing it opens Source
Control, where Orca's own pull, push and sync are. It runs `git fetch --quiet --no-tags --prune`
every 3 minutes, VS Code's autofetch, so "to pull" follows GitHub; a fetch that needs a password
fails quietly (`GIT_TERMINAL_PROMPT=0`). SSH and runtime workspaces are skipped: git cannot reach
them from the desktop.

The catalog's SQLite Browser (`sandboxed-ui`, a read-only editor for `.db` and `.sqlite`, no
capabilities) was approved the same way on 06/12/2026: a plugin entry can be `{ id, approve }`.

It is a `trusted-worker`: a Node process with my user's access, asking only `workspace:read`.
Approved on 06/12/2026, and the approval is PINNED: `localPlugins` in the module carries the
fingerprint Orca printed for exactly these files and that access, and `orca-settings` installs
the store copy of the pinned release with it. Changing the code changes the fingerprint, so the install is refused
until a commit approves the new one (`orca plugin install <dir>` without `--approve` prints it).

## OpenRouter Credits: what OpenCode spends

OpenCode runs on OpenRouter ([opencode](opencode.md)), and Orca's own OpenCode meter does not read
it: in the 1.4.324 bundle (29/12/2026) that meter knows the OpenCode Go subscription only, and the
word "openrouter" is not there. So `orca account add --agent opencode` would add a login and no
number. My own plugin does it, in [`plugins/openrouter-credits/`](../../../modules/home/apps/orca/plugins/openrouter-credits/main.ts):
`OpenCode $0.54 today · $6.52 left`, read every 2 minutes and on a press.

- **Left** is the smaller of the account's balance (`/credits`) and the key's own cap (`/key`),
  because whichever ends first stops the requests. Yellow at 5 dollars, red at 2.
- **Today** is the KEY's spend in the UTC day, so it turns over at 21:00 here. Whatever else uses
  the same key (Hermes, the OpenRouter MCP) is in it.
- **The name is text, not the logo**: a status bar item takes an icon from Orca's fixed list only
  (1.4.324, 29/12/2026), and no brand is in it. Custom SVG paths exist for sidebar panels alone.
- The tooltip has the week, the month, the total bought and the cap. A failed read keeps the last
  numbers, in yellow, with the reason there.

It reads the sops file of the STANDARD key at each poll (rule 12); MEASURED on 29/12/2026, that key
is enough for `/credits` on this account. Rejected: the catalog's OpenRouter Usage 1.7.0, whose bar
shows only today's spend and which needs the MANAGEMENT key, one that can create and delete keys.

It is a `trusted-worker` that asks for no Orca capability. Approved on 29/12/2026 and pinned in
`localPlugins`, like Git Sync: any change to its files, formatting included, needs the new
fingerprint there in the same commit, or Orca refuses the install.
`orca plugin test modules/home/apps/orca/plugins/openrouter-credits` runs its tests.

## Community plugins: audited, then pinned

Five community plugins were picked on 10/12/2026 from the catalog (about 950 plugins, no
popularity sort yet). A community plugin is a `trusted-worker`: a Node process with my user's
full access, and the Orca capabilities it declares only gate Orca's own API. So each one was
audited at the exact commit of Stably's `orca-community-mirror` the catalog installs (no network
code, no credentials, no obfuscation in any of them), and `flake.nix` pins that commit. A new
version is a new audit and a new fingerprint, never a silent update.

| Plugin         | Version | Verdict                  | What to know                                                         |
| -------------- | ------- | ------------------------ | -------------------------------------------------------------------- |
| Pitwall        | 0.3.0   | approve, with a caveat   | reads full transcripts; point `claudeConfigDir` at `~/.claude-fai`   |
| Agent Progress | 0.2.1   | approve                  | reads only `docs/superpowers/` and `.superpowers/sdd/` ledgers       |
| Ballast        | 0.7.0   | approve, with a caveat   | a toggle edits the project's `.claude/settings*.json` with no prompt |
| Git Log        | 0.3.1   | approve, with a caveat   | cherry-pick, revert and reset run without asking                     |
| Claude Memory  | 0.4.2   | approve, with a caveat   | Verify starts a `claude` session at once; set `projectsRoot`         |

Ballast refuses `~/.claude*`, managed settings and Orca's profile homes in code, so the
Nix-generated settings are never touched; prefer its `settings.local.json` target so a toggle
does not dirty a tracked file. Git Log's destructive actions (force-push, hard reset, branch
delete, rebase) confirm in its panel. Pitwall and Claude Memory default to `~/.claude`, which
does not exist here: their folder settings are set by hand in each plugin's settings.

## One Claude agent, the account picked in Orca

Orca lists agents by CLI, not by account: there is ONE Claude row, and its Command runs plain
`claude`. Which account it runs is Orca's own switcher (status bar, Usage, "Add another
account…", or `orca account select`), honored by the wrapper since 09/12/2026.

How Orca routes it, read in the 1.4.301 source: "Add another account" runs `claude login` into
`~/.config/orca/claude-profiles/<id>/home`, a folder seeded from the System default (a copy of its
`settings.json`, links to its `projects/`, `plugins/`, `skills/`). Picking that account makes
Orca's `claude` shell function, in every Orca pane, export the folder as `CLAUDE_CONFIG_DIR` and
`ORCA_CLAUDE_INJECTED_CONFIG_DIR` on the next launch. "System default" is the session's own
`CLAUDE_CONFIG_DIR`, so it is FAI.

The wrappers used to export `CLAUDE_CONFIG_DIR` unconditionally, so the switch moved the usage
meter and nothing else: the agent still ran on FAI. Now plain `claude` reads the two variables:

| Orca's pick                                   | What runs                                                        |
| --------------------------------------------- | ---------------------------------------------------------------- |
| System default                                | `claude-fai`, as before                                          |
| An account whose id a profile declares        | that profile's wrapper (`orcaAccount` in `claude-code.nix`)      |
| Any other Orca account                        | Orca's folder as is, with the MCP set both accounts share        |
| Orca's own call (`claude login` on add)       | the bare binary in Orca's folder, untouched                      |

The last row is a fix measured the hard way (10/12/2026): `orca account add` runs
`CLAUDE_CONFIG_DIR=<its folder> claude login` with no launch mark, the wrapper sent it to
`claude-fai`, and Cesar's login overwrote FAI's in `~/.claude-fai`. A call into an Orca folder
without `ORCA_CLAUDE_INJECTED_CONFIG_DIR` matching it now never leaves that folder.

The declared route keeps the repo's folder, `settings-<name>.json` and MCP set, so Orca's login
only selects and meters. That folder never received Orca's status hooks, so the wrapper adds Orca's
hook plugin (`ORCA_CLAUDE_HOOK_PLUGIN_DIR`) to `CLAUDE_CODE_PLUGIN_DIRS`, which is what Orca's own
function does for a folder it never hooked. A new account works the moment it is added in Orca;
declaring its id is the upgrade to the repo's settings. The id is not a secret: `orca account
list --json`. Rejected: a community account plugin (third-party code handling OAuth tokens, and it
would hit the same wrapper), and letting Orca's folder win for Cesar too (a copy of FAI's settings
drifting outside the repo, rule 11).

`claude-cesar` typed in a terminal tab still works and ignores the switcher. In [Zed](zed.md)
both accounts are agents of their own, because Zed's entries are declared per command.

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
  and turn the theme sync off in Orca if it keeps fighting the repo. The agent-status hooks it
  added to `settings-fai.json` (16 events, each calling `~/.orca/agent-hooks/claude-hook.sh`, a
  no-op outside an Orca pane) are committed (07/12/2026); it also leaves a `.bak` of the old file.
- **Orca has a managed Claude runtime** that downloads Claude Code from Anthropic's release
  bucket, but its chats PREFER the user's own install. With the wrappers on the PATH and set as
  the Command, the managed one has no reason to start; if `~/.config/orca` ever grows a Claude
  binary, that is the place to look.

## Computer use: the AT-SPI bus

`orca computer` (list apps, snapshot, click, type) works on Linux through the AT-SPI
accessibility bus. nixpkgs leaves that bus OFF unless `services.gnome.at-spi2-core.enable` is
set, and while it is off it exports `NO_AT_BRIDGE=1` and `GTK_A11Y=none` for the whole session.
Measured on 11/12/2026: every `orca computer` command answered `unsupported_capability: Linux
computer use can't reach the AT-SPI accessibility bus`, so `services/orca.nix` turns it on. The
two variables live in the session environment, so the change reaches apps only after a new login,
and an app started before it keeps answering as if the bus were missing.

Measured right after the switch, same day: the bus and the registry come up with no new login and
`orca computer capabilities` answers, but `list-apps` stays empty, because every running app was
started with `NO_AT_BRIDGE=1`. A throwaway zenity started without the two variables showed up,
its tree was read and a `click` on its OK button closed it. The `orca-computer-use-linux` provider
reads trees and element frames and does click, type, key, scroll and set-value. It has no
screenshot, OCR, hotkey or drag, and it does not see menus or dialogs as surfaces.

## Skills: from the installed Orca, for every agent

Orca ships its agent skills inside the app (11 in 1.4.304) and installs them with
`orca skills install`, which the app's "Update skills" also runs. Done that way they were per
account: on 13/12/2026 the FAI account had `orca-cli` and `orchestration`, left on 07/12/2026 in
`~/.agents/skills` and linked into `~/.claude-fai/skills`, and the Cesar account had none.

[`pkgs/orca-skills`](../../../pkgs/orca-skills/package.nix) runs that same installer in the build,
from the same `llm-agents` Orca the desktop runs. It reads its bundled registry offline, so it
works in the sandbox, and the output was identical to the app's copy. Each `SKILL.md` is a stub
that loads its guide from the binary (`orca skills get <name>`), so building the stubs from the
installed Orca is what keeps the two in step; a pinned `stablyai/orca` input was the fallback,
and it would have needed a tag bumped by hand with every Orca bump. The package's `names` list is
the one source, read twice:

| Reader                 | Where                                         | Declared in                              |
| ---------------------- | --------------------------------------------- | ---------------------------------------- |
| Claude, both accounts  | `/etc/claude-code/.claude/skills/` (managed)  | `modules/nixos/services/claude-code.nix` |
| Codex, OpenCode, agy   | `~/.agents/skills/`                           | `modules/home/apps/orca/default.nix`     |

Read-only store links are why the app's "Update skills" now SKIPS them instead of overwriting
them; after an Orca bump, the rebuild is the update.

| Skill                   | Why it is here                                                      |
| ----------------------- | ------------------------------------------------------------------- |
| `orca-cli`              | worktrees, terminals, and the embedded browser, the same everywhere |
| `orchestration`         | Orca worker agents, Codex or Claude, that report back               |
| `orca-computer-use`     | GUI apps over AT-SPI, with the limits in the section above          |
| `orca-plugin-authoring` | my own Orca plugins, like Git Sync                                  |
| `orca-emulator-android` | adb devices and emulators, next to android-iac                      |
| `orca-jira`             | the Jira site above, which is where my history lives                |

Left out on purpose: `orca-linear` and its legacy alias `linear-tickets` (I do not use Linear),
`jira-tickets` (a compatibility stub that only says to load `orca-jira`), `orca-emulator` (the iOS
Simulator, macOS only) and `orca-per-workspace-env` (no VM recipes here).

**The cross-account browser is the EMBEDDED one, not computer use.** Claude in Chrome pairs per
claude.ai account ([claude-code](claude-code.md)), so it is the one browser tool that differs
between accounts. `orca-computer-use` does not fill that gap on Linux: it has no screenshot, and
Chrome exposes page content to AT-SPI only with `--force-renderer-accessibility`. What both
accounts share is Orca's own browser, driven through `orca-cli` (`orca tab ...`).

## Isolation

Worktrees separate checkouts, not trust: an agent in one still reads anything its user can. What
actually keeps the FAI and the Cesar accounts apart is the WRAPPER chosen per agent, which
sets `CLAUDE_CONFIG_DIR` and with it the credentials, the memory and the MCP servers. Orca's
account switcher picks among those wrappers and is NOT a boundary: one Orca window can run both
accounts, and the pick applies to the agents launched after it. Orca's own MCP list (Settings, MCP
servers) is global to the host, which is why none is configured there: each agent keeps the MCP
set its own config declares.

## Known issues

From upstream's tracker on 06/12/2026, none reproduced here yet: a blank window on Wayland with
NVIDIA (#53293, not this machine's Arc), a Wayland app id that does not match the desktop file
(#29171), and notification focus on Wayland (#33137). The window class is `orca`, which the
package's desktop file already declares as `StartupWMClass`.
