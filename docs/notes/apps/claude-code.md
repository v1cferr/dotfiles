# claude-code

Modules: [`modules/home/shell/claude-code.nix`](../../../modules/home/shell/claude-code.nix),
[`modules/nixos/services/claude-code.nix`](../../../modules/nixos/services/claude-code.nix),
[`pkgs/claude-code/package.nix`](../../../pkgs/claude-code/package.nix)

Two subscriptions on one machine, one shared archive, and the rules every project inherits.

## The problem: two accounts, one config directory

There are TWO subscriptions here (FAI/nonprofit, and my brother Cesar's) and Claude Code keeps the
login, the MCP servers and the settings in a single config directory. Running both in the same
directory would mean logging in again on every switch. The way out is `CLAUDE_CONFIG_DIR`: one directory per
account, and switching accounts means switching the variable.

| Path              | What it is                                               |
| ----------------- | -------------------------------------------------------- |
| `~/.claude-fai`   | FAI / nonprofit, and the DEFAULT                         |
| `~/.claude-cesar` | Cesar's subscription (`claude-pessoal` until 06/12/2026) |
| `~/.claude`       | NOT an account: the shared ARCHIVE (`projects/`)         |

**There are two accounts and not three**, which is a correction from 11/08/2026. The first version
of this module created an EMPTY `~/.claude-fai` next to `~/.claude`, which already WAS the FAI
account (`oauthAccount.emailAddress` matched, a nonprofit premium seat). That would have been two
logins for the same subscription, with the third "account" existing purely by accident of naming.

Now plain `claude` LANDS ON FAI, because `CLAUDE_CONFIG_DIR` is exported into the session. That
holds for everything calling the binary without going through a wrapper: an editor plugin, a
script, cron. The other account is `claude-cesar`, which overrides the variable.

## Why the archive stays in `~/.claude`

`projects/` (transcripts plus memory, 200 MB across 13 projects) belongs to the MACHINE, not to a
subscription. Keeping it on the canonical path means third-party tooling that looks for the
standard (`ccusage` and friends) finds it by itself, and retiring an account one day does not
orphan the archive.

**And that is why `~/.claude` cannot be the config folder**, however tempting it looks now that it
already is FAI. The `.claude.json` (project and MCP config, distinct from `settings.json`) lives at
the ROOT of `CLAUDE_CONFIG_DIR`. Without the variable it is the home's `~/.claude.json`; with it
pointed at `~/.claude` it would become `~/.claude/.claude.json`, a SECOND file diverging from the
first. Verified on 2.1.222: along with the symlink test, `claude mcp add` wrote exactly inside
`CLAUDE_CONFIG_DIR`.

History and memory are SHARED on purpose: each account's `projects/` is a symlink to the canonical
archive, so any account resumes the same conversations and reads the same memories. On Arch this
was a `_claude_share_projects` function in `.zshrc`, imperative and running on every shell open;
here it is a declared symlink (rule 3). One price to know: `ccusage` cannot separate cost per
account, because it reads the shared archive. The per-subscription view, the server's own `/usage`
numbers for the FAI account, is on the glance band instead (glance-feed's `claude_usage`,
docs/notes/desktop/glance-feed.md).

A second price, seen on 13/12/2026: a session started in one account and resumed in the other
shows "Claude can't use thinking from another organization". Thinking blocks are bound to the
organization that produced them, so under the other one the API drops them without an error
(`organization_binding_mismatch` in the preserved-thinking docs), the prompt cache breaks from that
point, and the next turns spend more tokens. Nothing is lost: resumed in the original account, the
thinking is usable again, and messages, memory and files never depended on it. The rule that
follows: continue a session in the account it started in, and to switch accounts start a new one,
since memory and the context repo carry the durable context across. The archive stays shared
anyway, because resuming across accounts is its point, and splitting it would trade an occasional
token cost for losing that.

## A wrapper, not an alias

An alias only exists in an INTERACTIVE zsh, so `claude-fai` did not work over non-interactive SSH,
inside a script, in a VS Code task or in a Hyprland keybind. The wrapper is a binary on the PATH,
and rule 7 asks for the logic in the build.

For free, the wrapper PINS the claude version (the package's own store path) instead of depending
on which `claude` the PATH resolves first, which matters here because this machine has an orphan
native install in `~/.local/bin`, the one `claude doctor` complains about.

Plain `claude` became a wrapper too (it used to be the raw binary), because plain `claude` IS the
FAI account: without that, the Azure MCP would only appear for whoever remembered to type
`claude-fai`, and never in the VS Code extension. The `claude` package no longer enters
`home.packages`, since two `bin/claude` would collide at activation; it is referenced through
`lib.getExe` inside the wrappers.

Each wrapper also unsets `ANTHROPIC_API_KEY`, `ANTHROPIC_AUTH_TOKEN` and `CLAUDE_CODE_OAUTH_TOKEN`
(09/12/2026). Any of them outranks the folder's OAuth login, so one left in the environment would
silently run and bill an account other than the one picked. None is set here today; the multi-account
guides list this as the second half of the `CLAUDE_CONFIG_DIR` pattern.

`ctw` (one task per git worktree, in tmux) calls these same wrappers by name and adds nothing to
them: its `--fai` / `--cesar` flags come from the account list here. See [tmux](tmux.md).

## The binary is upstream's latest, because the MODEL list ships inside it

The package is unstable's recipe with the src from [`pkgs/claude-code/`](../../../pkgs/claude-code/package.nix),
bumped by the nightly and by `update` like every vendored package ([version-bumps](../repo/version-bumps.md)).

The reason is the model and not the features: aliases are resolved by the CLIENT, and `opus` can
only mean Opus 5.6 from 2.1.354 on ([model-config](https://code.claude.com/docs/en/model-config)).
Measured on 23/12/2026, two days after that launch: `nixos-unstable` was on 2.1.347, upstream's
`stable` file on 2.1.352 and its `latest` on 2.1.357, so only `latest` was new enough.

**A new client is necessary and was NOT sufficient on FAI.** Same day, 2.1.357, `claude -p` with
nothing pinned, reading `modelUsage` from the JSON output:

| Asked for                                                  | Ran on   |
| ---------------------------------------------------------- | -------- |
| nothing, `default`, `opus` or `best`                       | Opus 5.5 |
| `claude-opus-5-6`                                          | Opus 5.6 |
| `opus` with `ANTHROPIC_DEFAULT_OPUS_MODEL=claude-opus-5-6` | Opus 5.6 |

The docs give Opus 5.6 as the Team default, so the account has the model and the alias still holds
back. Fast mode is off, no organization default is cached and no settings file names a model. The
cause is unknown; the 2.1.354 changelog ties the new default to data retention, which is a lead and
not a finding.

**So FAI pins what `opus` means**, through `env.ANTHROPIC_DEFAULT_OPUS_MODEL` in `settings-fai.json`
(23/12/2026). The variable and not `model`, so the alias, `best` and the default all move at once and
`/model` keeps working. It is a pin and it goes stale: at the next Opus, or once the first row of the
table answers Opus 5.6 without it, DELETE the line instead of editing it, and only write a new
version if the alias lags again. Cesar's account was not measured and has no pin.

`best` means the same as `opus`. Fable is never an account's default, and its use can bill to usage
credits, so it stays an explicit `/model fable`. Effort stays at the default, `medium` on Opus 5.6,
where Anthropic's [effort guide](https://platform.claude.com/docs/en/build-with-claude/effort) says
to start. A top-level `effortLevel` in these files would do nothing: user settings ignore it from
Opus 5.5 on.

The swap sits on `unstable.claude-code` itself, so Zed's adapter moves with the CLI ([zed](zed.md)).

## settings.json is versioned, and the atomic-write guard is what makes it safe

Same contract as VS Code and `hyprland.lua`: `mkOutOfStoreSymlink` to the REAL file in the repo,
mutable, so the TUI's `/config` keeps working and every adjustment lands as a `git diff` instead
of invisible drift (rule 16). A `programs.*` generating into the store does NOT work, because the
store is read-only and CC writes to that file.

Measured on 11/08/2026 on 2.1.222: CC writes `settings.json` ATOMICALLY (tmp plus rename), and a
rename over a symlink would REPLACE the link with a regular file, disconnecting the repo silently.
But it resolves the realpath FIRST: the link survived intact and what changed inode was the TARGET
(593793 to 593844, through `claude auto-mode reset`). If CC ever loses that guard, the symptom is
`~/.claude-fai/settings.json` no longer being a symlink.

**No comments inside the JSON**, on purpose: CC rewrites the whole file on save (it is not JSONC
like VS Code's) and would erase them.

**The `permissions.allow` list is declared HERE, by hand**, because `/auto-mode-setup` refuses to
save it (18/08/2026). It reports `Could not write ~/.claude-fai/settings.json, check file
permissions and disk space` and neither is true: the file opens for writing as the user, the
target resolves to the repo, and the disk had 363G free. The link survived the attempt, so the
atomic-write guard measured above still holds; what the command dislikes about this path was not
determined. It does not matter much, since the answer is the repo's answer for everything else:
the rule goes in the versioned file and `git diff` shows it.

`/model` hit the same wall on 26/09/2026 (2.1.280), with a more useful message: `couldn't save
it as your default: ~/.claude-fai/settings.json can't be written (EROFS)`. The chain is
`~/.claude-fai/settings.json` to `/nix/store/…-home-manager-files/.claude-fai/settings.json` to
`/nix/store/…-hm_settingsfai.json` to the repo file. The repo file is writable and `/home` is
`rw`, but `/nix/store` is mounted `ro`, so the write lands on a hop inside the store. The likely
cause is that these commands follow ONE link instead of the full realpath before the atomic
write. That is a hypothesis: confirming it takes an `strace -f -e trace=file` of a `/model` save.
The answer is the same as for the permissions: a setting the TUI cannot save goes in the
versioned file by hand. `model` is deliberately NOT pinned, so the account follows the default
(on FAI, with `opus` itself redirected: the section above).
On both accounts `effortLevel` is left out too (12/12/2026): both stay on Claude Code's
recommended values, which move to each new model on their own, where a pin goes stale (it had
drifted to `claude-fable-5[1m]` and `xhigh` on Cesar, `xhigh` on FAI).

`settings.local.json`, in that same directory and NOT a symlink, is where the TUI writes an
"always allow" answered at a prompt. It carried three rules from 23/07/2026 (`lspci`, `lspci -nn`,
`sudo -n true`), which were merged into the versioned list on 18/08 and the file deleted. It comes
BACK the next time a permission is approved in the UI, and that is fine: it is app state, it wins
over this file by precedence, and what deserves to survive a reinstall gets moved HERE.

The list covers READ-ONLY commands only. `git add`/`commit`/`push`, `nix build`, `nixos-rebuild`
and `systemctl start`/`stop` are OUT on purpose, since a prompt on the command that CHANGES
something is the prompt worth keeping. That is also why the systemctl verbs are spelled out one by
one: the tempting `Bash(systemctl --user *)` is a PREFIX rule, so it would quietly cover `start`
and `stop` as well.

**The theme is `my.theme`, as a Claude Code custom theme** (29/12/2026, both accounts). The module writes
`themes/my-theme.json` into both config directories from
[`claude/theme.nix`](../../../modules/home/shell/claude/theme.nix), and the settings pick it with
`"theme": "custom:my-theme"`. The slug is fixed on purpose: the settings file is static, so a slug
carrying the preset's name would point at nothing after a switch of `my.theme.name`. `/theme` shows
the preset, as `Desktop (tokyo-night)`.

Both were on `dark-ansi` until then. It takes the terminal's 16 ANSI
colors, so in kitty it already followed the palette, but 16 slots have no room for the orange, the
faint diff backgrounds or the dim grays. The custom theme sets those tokens; what it does not list
comes from the built-in `dark`.

MEASURED on 2.1.358, with a throwaway `CLAUDE_CONFIG_DIR`: themes are read from that directory (the
docs only name `~/.claude/themes`), and a read-only symlink is listed and selected like a file.
The rendered colors match the file. The base also picks the code highlighter, which no token
overrides: `dark` brings Monokai, while `dark-ansi` uses the terminal's palette but turns the green
and red diff backgrounds into one gray. `dark` stays, for the diffs.

Inside tmux Claude Code rounds every color to the 256-color palette. The wrapper exports
`CLAUDE_CODE_TMUX_TRUECOLOR=1`, and the same capture then showed the exact hexes (29/12/2026); tmux
itself still rounds for a client that does not declare 24-bit color.

**How the FAI settings were built**: the personal one came from Arch whole; the FAI one is a MERGE
of the Arch file with what `~/.claude` had in use, namely the `github`, `atlassian` and
`frontend-design` plugins. Taking only the Arch version would have SILENTLY turned off three
plugins that were on, which is the kind of loss nobody connects to the migration two days later.

What died in the crossing (rule 16): the `permissions.allow` for `mcp__pencil`, and the two user
MCP servers present in both accounts' `.claude.json`, `pencil` (an AUR package that does not exist
here) and `atlassian` (through `npx mcp-remote`, today done by the official plugin). Migrating a
permission for an MCP server that never comes up would be declaring the nonexistent.

## The Azure MCP is FAI-only, and the delivery path was the hard part

The Azure MCP Server ([`pkgs/azure-mcp/package.nix`](azure-mcp.md)) enters FAI ONLY, because the cloud is
the work one. Cesar's account has nothing to do with it, and 68 extra tools cost context in
every session. That is why `mcp` became a field of `profiles`: an account that declares nothing
gets no flag.

Delivery is the wrapper's `--mcp-config`. Three alternatives were discarded, each for a concrete
reason:

- **the repo root's `.mcp.json`** (which served the two Cloudflare MCP servers until 28/11/2026)
  is PROJECT scope, so Azure would only exist when running `claude` inside the dotfiles, which is
  exactly where we will never touch Azure;
- **user scope in `.claude.json`** is app state, and CC rewrites the whole file, so declaring
  there is rule 14's recipe for drift;
- **`/etc/claude-code/managed-mcp.json`** looks like the right place, being the sibling of the
  `managed-settings.json` we already use, and it is a TRAP: whoever deploys that file gains
  EXCLUSIVE control, and CC stops loading EVERYTHING else, including the MCP servers of the
  `github` and `atlassian` plugins that are in use. It would gain Azure and lose two.

## The Vercel MCP is on BOTH accounts, and the login is per account

`https://mcp.vercel.com` is Vercel's official remote server, HTTP with OAuth, and its
[docs](https://vercel.com/docs/agent-resources/vercel-mcp) open the security section by asking that
the endpoint be VERIFIED before connecting. That is not boilerplate: a client that connects gets
the same access as my Vercel user, so a look-alike domain behind a one-click button from some
marketplace owns the account. Declared here, the URL is typed once and reviewed in a diff, which is
the one place a wrong character shows up.

It enters through `shared` and not twice inside `profiles`, because the same server written in two
places is rule 11's duplicate waiting to drift. Both accounts carry it: unlike Azure, which is the
work cloud, deploys happen on either side.

**The OAuth is not declared, and it CANNOT be**: the token is app state (rule 6) and it lives in
each account's `.credentials.json`, inside `CLAUDE_CONFIG_DIR`. So it is one `/mcp` in `claude-fai`
and another in `claude-cesar`, each authorizing in the browser, and what Nix writes is the URL
and nothing else (rule 12).

`claude mcp add --transport http vercel https://mcp.vercel.com`, the command in the docs, is the
imperative form of this same line. It writes into `.claude.json`, which CC rewrites at runtime, so
it would be a second owner on a file the app owns (rule 14) and invisible to git. The wrapper's
`--mcp-config` puts it in the build instead, which is also why it reaches BOTH accounts without
being done twice by hand.

## The Cloudflare MCPs are on BOTH accounts, since 28/11/2026

`cloudflare-api` (`https://mcp.cloudflare.com/mcp`) manages the DNS of `v1cferr.dev`, and
`cloudflare-docs` (`https://docs.mcp.cloudflare.com/mcp`) answers from Cloudflare's docs. They used
to live in two `.mcp.json` files, the dotfiles' and portfolio-weblog's, both PROJECT scope, so they
only existed inside those two repos and were declared twice. They now enter through `shared`, like
Vercel: HTTP, OAuth inside the session, one `/mcp` login per account, no credential here (rule 12).
Both repo files were deleted (rule 16).

## The Stitch MCP is on BOTH accounts, since 16/12/2026

`https://stitch.googleapis.com/mcp` is Google's UI generator. It started FAI-only, next to Azure,
as the design tool of the work account. On 16/12/2026 it moved into `shared`, because the Orca bots
and workers run under the cesar account and use it for the portfolio's home page design. That
covers every cesar launch path: `claude-cesar`, Orca's route for its account id (which runs the
same wrapper), and `claude-orca-managed`, which carries `shared` too.

The key is the sops `stitch_api_key`. The JSON in the store carries `${STITCH_API_KEY}`, a
REFERENCE, and every wrapper made by `mkLauncher` reads `/run/secrets/stitch_api_key` into that
variable for the claude process only (rule 12). Without the secret Stitch falls back to OAuth and
fails alone; the session starts anyway.

## The GitLab MCP registers ITSELF, so there is no application to create

`https://gitlab.com/api/v4/mcp` is GitLab's official endpoint, HTTP, and it is declared next to
Vercel's for the same reasons. What is different is the login: GitLab uses OAuth 2.0 **dynamic
client registration**, so the client announces itself on first connect and gets its own
credentials. There is no application to pre-create under Settings, no `clientId` to paste, and
therefore nothing here that could ever become a secret in the store (rule 12). The
[docs](https://docs.gitlab.com/user/model_context_protocol/mcp_server/) do offer a pre-registered
shared application with the `mcp` scope, which is the answer for an instance that wants to pin
which clients may connect; on gitlab.com, for one personal account, it would be ceremony with
nothing on the other side.

It enters through `shared` rather than only through `cesar`, even though the account is a
personal one. The reason is the work it exists for: upstream contribution does not belong to an
employer or to a side of the machine, and having it only on one side would mean switching accounts
to open a merge request. If that ever stops being true, moving it into `profiles.cesar.mcp` is a
one-line change.

The token, as with Vercel, is app state per account (rule 6): one `/mcp` login in `claude-fai` and
another in `claude-cesar`, each in its own `.credentials.json`.

**The prerequisite that is not in the URL, and that the client cannot tell you about.** On
GitLab.com the server answers only to a user who belongs to at least one TOP-LEVEL GROUP with
"Allow access to the MCP server" turned on, under Settings > General > Permissions and group
features. The setting exists for groups only: a personal namespace cannot carry it. Without a
group the OAuth flow still succeeds, the token is issued and stored, and the connection is then
refused with a 403, which the client reports as credentials being rejected. That reads as an
authentication problem and is not one, so it is written here: the fix is to belong to an enabled
group, not to authenticate again.

## The OpenRouter MCP takes the sops key, not its own OAuth

`https://mcp.openrouter.ai/mcp` is OpenRouter's official remote server, HTTP, and it enters through
`shared` like Vercel and GitLab. Its [docs](https://openrouter.ai/docs/guides/overview/mcp-server)
only show OAuth: `claude mcp add` plus `claude mcp login`, and the token that comes back is an
ordinary OpenRouter API key with a **7-day expiry** and a $10 spend cap. A login every week, on
each account, is the kind of chore that ends with the server quietly disconnected.

The server also accepts a plain API key as `Authorization: Bearer`, measured on 26/10/2026: without
a header `initialize` answers 401, with the `openrouter_api_key` that opencode already uses it
answers 200. So it follows the Stitch pattern instead: the JSON in the store carries
`Bearer ${OPENROUTER_API_KEY}`, a REFERENCE, and the wrapper reads `/run/secrets/openrouter_api_key`
into that variable for the claude process only (rule 12). Without the secret the server gets a 401
and is the only thing missing; the session starts anyway.

What this trades away is the OAuth key's $10 cap: the sops key has whatever limit was set on it in
the OpenRouter dashboard, and `send-message` and `generate-image` are billable tools. The cap
belongs on that key, not in this repo.

**Zero Data Retention is on for the whole account, at its strictest, and it lives in the
dashboard.** Since 26/10/2026 every model group at <https://openrouter.ai/settings/privacy>
(other, Anthropic, OpenAI, Google, SpaceXAI) is ZDR, with "Zero retention only" wherever the page
offers a softer "Safety retention allowed", and every Data Training toggle is off. The
[docs](https://openrouter.ai/docs/guides/features/zdr) expose no API for these toggles, and the
setting is server-side for every client of the key (opencode, this MCP's `send-message`), so there
is nothing to declare here; per-request `provider.zdr` would be a weaker copy that each client must
remember. The price is deliberate: first-party Anthropic, OpenAI and AI Studio endpoints are gone
(Claude still routes through Bedrock and Vertex), and since 18/10/2026 Google requires safety
retention, so **Gemini is unavailable through OpenRouter on purpose**. A model that "vanished" is
this setting, not a bug; Gemini comes from `agy` instead. The eligible set is at
`https://openrouter.ai/api/v1/endpoints/zdr`.

This is the MCP only. Pointing Claude Code itself at OpenRouter (`ANTHROPIC_BASE_URL` and
friends, the [integration guide](https://openrouter.ai/docs/cookbook/coding-agents/claude-code-integration))
is not done: both accounts are Anthropic subscriptions, and the env would replace them.

## The GitGuardian MCP runs locally on a sops PAT

The [ggmcp](https://github.com/GitGuardian/ggmcp) README recommends the hosted
`https://mcp.gitguardian.com/mcp` with OAuth, but the PATs that flow issues expire (30 days by
default), the same weekly-chore trap as OpenRouter. So it runs in the README's **PAT env** stdio
mode instead: `uvx` pinned to a release tag, `ENABLE_LOCAL_OAUTH=false`, and the token from
`/run/secrets/gitguardian_pat`. Unlike Stitch and OpenRouter, the read happens in a dedicated
`gitguardian-mcp` launcher and not in the claude wrapper, so the PAT lives in the MCP process only
and never in the environment the session's shell commands inherit. Without the secret the launcher
exits with a message, and only this server is missing.

Setting or rotating the PAT is the usual secrets flow ([secrets](../repo/secrets.md)), with no
dedicated command kept for a once-a-year step: store it as the password of the "GitGuardian PAT"
Bitwarden item, make sure `gitguardian_pat` maps to that item in `secrets/bitwarden-secrets.json`,
run `sync-secrets`, then switch. The PAT's scopes decide which tools the server exposes.

## The system side: what has to be IMPOSED

[`modules/nixos/services/claude-code.nix`](../../../modules/nixos/services/claude-code.nix) holds the three things
that cannot be merely suggested, all in `/etc`, which has the highest precedence and is read-only
by nature:

**The lifecycle hooks** feed the Discord Rich Presence: six events POST to the local daemon
([`modules/home/services/claude-discord-rpc.nix`](../../../modules/home/services/claude-discord-rpc.nix)), which
paints the card. Same format `claude-presence setup` would write, only declared. The path is FIXED
in `/etc`, outside `CLAUDE_CONFIG_DIR`, so they hold for both accounts at once. `SessionStart` is
sync and the rest are async, so they do not block CC. The hook is wrapped in a
`writeShellApplication` because CC runs it with the USER's PATH, which may not have `jq`; the
`exec` makes the wrapper disappear and leaves the real script.

The reason `/etc` and not the user's `settings.json`: CC WRITES to the user's settings at runtime
(`/config`, permission approvals), so it can never become a read-only symlink into the store. The
managed file is read-only by nature and does not fight those writes.

**No attribution** (29/12/2026): `attribution = false` removes the `Co-Authored-By:` trailer, the
pull request line and the session link at the source, for both accounts. The global rule below
already forbade them, but Claude Code's own default instructions kept asking for the trailer.

**Transcripts live 30 days** (`cleanupPeriodDays`, 29/12/2026) on both hosts, to bound the disk they
take: 2.2 GB on the desk that day. It is Claude Code's default, stated so it is a choice. The t480s
kept everything from 29/11/2026 until then. What must outlive a session goes to memory or the repo.

**The status line** (29/12/2026) keeps three things under the prompt: the model with its effort, how
full the context is (yellow at 60%, red at 80%) and the git branch. `showThinkingSummaries` came with
it, so Ctrl+O shows the reasoning's summary. Being managed, both win over an account's own `/config`.

**The global rules** (`/etc/claude-code/CLAUDE.md`, 15/08/2026) are rule 3 applied to the agent
contract. The three mandatory ones (incremental commits, everything in en-US, never a
`Co-Authored-By:`) were being RETYPED BY HAND at the top of every prompt, which is the definition
of manual: it works until the day you forget, and what comes out of that day is a repo in two
languages with one blob commit signed by a coauthor.

Why `/etc/claude-code/CLAUDE.md` and not `$CLAUDE_CONFIG_DIR/CLAUDE.md`, which is the path
everybody knows: the user one is PER ACCOUNT, so with two accounts it would be two copies drifting
apart, and CC WRITES to it, because the `#` shortcut appends a memory to exactly that file. Nix
owning it would break the shortcut and rule 14. The managed one CC only ever READS.

Measured on 2.1.222, in the bundle itself, because a memory file that is never read fails SILENTLY
and looks exactly like a rule being ignored: the memory loader resolves "Managed" to
`join(fU(), "CLAUDE.md")` and `fU()` returns `/etc/claude-code` on Linux. It is read
UNCONDITIONALLY, unlike the User and Project layers, which are gated by settings, and it does not
REPLACE the project's `CLAUDE.md`, it loads alongside it.

Discarded, and it is the near miss: `managed-settings.json` has a `claudeMd` STRING field that
does the same job with no second file. It loses on the diff, since the markdown would become a
JSON one-liner with escaped newlines, unreadable in a `git diff` and unreachable for markdownlint.

**Keep that file short.** It enters the context of EVERY conversation on this machine, so it is
the most expensive documentation in the repo per line. It holds the rules and nothing else; the
reasoning lives in [`../rules.md`](../../rules.md).

**One text for every agent** (06/12/2026). Until then the rules reached Claude alone, and Codex,
OpenCode and agy ran in Orca without them, free to sign a coauthor or write in Portuguese. The
text now lives in
[`agent-rules.md`](../../../modules/nixos/services/agent-rules.md), exposed read-only as
`my.agents.rules`, and lands four times, identical byte for byte:

| Agent       | Its global instructions                | Declared by                       |
| ----------- | -------------------------------------- | --------------------------------- |
| Claude Code | `/etc/claude-code/CLAUDE.md` (managed) | `nixos/services/claude-code.nix`  |
| Codex       | `~/.codex/AGENTS.md`                   | `programs.codex.context`          |
| OpenCode    | `~/.config/opencode/AGENTS.md`         | `programs.opencode.context`       |
| agy         | `~/.gemini/AGENTS.md`                  | `home.file`, in `antigravity.nix` |

agy's path is read from its binary (1.5.26 names `~/.gemini/GEMINI.md` and `~/.gemini/AGENTS.md`);
`AGENTS.md` was taken because `GEMINI.md` is where the Gemini family appends its own memories,
which a store link would break, the same reason Claude's user file stays undeclared.

**The shared skills** (`/etc/claude-code/.claude/skills/`, 27/08/2026) are the third: `grill-me`
and `grilling`, from the pinned `mattpocock-skills` input, plus six Orca skills since 13/12/2026,
built from the installed Orca ([orca](orca.md#skills-from-the-installed-orca-for-every-agent)).
The next section is the reasoning.

## The managed skills, and why not a plugin

`grill-me` interviews me about a plan until every branch of the decision tree is resolved, and it
is the second most installed skill in the ecosystem (985k, behind only the 3.1M of the
`find-skills` that every `npx skills` install carries along). It writes NOTHING: what comes out of
a session is a decision, in my head and in the conversation. That property is the whole reason it
can live at machine level.

**Two skills and not one, because `grill-me` is a SHIM.** Its `SKILL.md` is one line, `Call the
Skill tool with "grilling"`, and all the content is in `grilling`. Installed alone it is a command
that does nothing, and the failure is SILENT: the agent guesses what grilling means and dumps every
question at once, with no rounds and no recommended answers.

**Why the ENTERPRISE layer**, measured in the bundle on 2.1.234, because a skill that is never read
fails exactly like a skill being ignored: the loader resolves the managed one to
`join(managedDir, ".claude", "skills")`, with `managedDir` returning `/etc/claude-code` on Linux,
and the personal one to `userConfigDir("skills")`, which follows `CLAUDE_CONFIG_DIR`. So the
personal path here is `~/.claude-fai/skills` AND `~/.claude-cesar/skills`, two copies of one
artifact (rule 14), and a third the day an account is added. `/etc` is ONE declaration for both
accounts and every repo, and it is read-only by nature, the same argument that put `CLAUDE.md`
there.

**What makes the Nix delivery work is that the entry may be a SYMLINK.** CC follows a
`<skill-name>` symlink in the enterprise, personal and project locations, reads `SKILL.md` from the
target, and loads the skill once when two locations resolve to the same target. So the entry IS the
store path, with no copy: the built tree is
`/etc/claude-code/.claude/skills/grill-me -> /nix/store/...-source/skills/productivity/grill-me`.

**The precedence TRAP: enterprise beats personal, project AND the bundled skill of the same name**,
though not that bundled skill's aliases, so a `code-review` declared here would answer
`/code-review` while `/review` kept reaching the bundled one. Nothing in this module may be named
after a bundled skill, or I shadow it on the whole machine and only find out through the behavior.

**Three delivery paths were REJECTED**, and the tempting one is the first:

- **`enabledPlugins` in the versioned `settings.json`.** It is one line, and `mattpocock-skills` IS
  in `claude-plugins-official`, which is already registered here. But the plugin CONTENT is fetched
  at runtime into `plugins/cache/`, so the version would depend on the day of the fetch instead of
  the lock, which is rule 13 backwards, and git would see none of it (rule 16).
- **The per-account `skills/`**: two copies of one artifact, the same reason as above.
- **The whole repo as a `@skills-dir` plugin.** A folder carrying `.claude-plugin/plugin.json`
  inside a skills directory loads as a plugin with no marketplace and no install step, and this
  input has that manifest at its root, so ONE symlink would bring all 25 skills, pinned. It loses
  twice: the docs list that shape for the personal and project directories only, not for the
  enterprise one, and 25 skills is not what I want machine-wide.

**The criterion for entering this layer is STATELESSNESS, not popularity.** Among the neighbours in
the same input, `grill-with-docs` writes a `CONTEXT.md` glossary at the repo root plus ADRs under
`docs/adr/`, and `improve-codebase-architecture` writes into `CONTEXT.md` as well. Both would stand
up a second documentation system next to [`docs/`](../../README.md), which already splits by
function and keeps the tried-and-rejected in `notes/`: two owners of one subject (rule 14) becoming
drift (rule 16) within weeks. Whatever writes into a repo belongs to THAT repo's `.claude/skills/`,
where its conventions are the ones in force.

**The Orca skills pass that test**: none writes into a repo. What they change is Orca's own state
(worktrees, terminals, workers) and Jira, and only when the conversation asks for it.

**And context is NOT the constraint here**, which is worth writing down because it was my first
argument and it was wrong: the listing of names and descriptions gets a budget of 1% of the model's
window, so on a 1M model even the full set of 25 would fit with room to spare. What is expensive
about a machine-wide skill is its blast radius, not its line in the prompt.

## Claude in Chrome pairs per claude.ai account

Measured on 13/12/2026: from a `claude-cesar` session, `list_connected_browsers` answered `[]`,
while the FAI account drives Chrome. The machine side is the same for both: each account writes
`chrome/chrome-native-host` into its own `CLAUDE_CONFIG_DIR`, and the two scripts are identical
(`claude --chrome-native-host`). The one manifest per browser
(`~/.config/google-chrome/NativeMessagingHosts/com.anthropic.claude_code_browser_extension.json`)
is rewritten by whichever `claude` started last, which is harmless for the same reason.

What decides is the claude.ai account the EXTENSION is signed into, and one extension instance
holds one account. So the fix is a Chrome profile per account, each with the extension signed in
to its own account, both open; it also keeps cookies and logins apart between the two
subscriptions. That is app state, like the `/mcp` logins above, so nothing here declares it.

## What is NOT declared here

- `.credentials.json` (each account's OAuth token), a secret AND state: never versioned, never
  declared. A new account means one `/login` (rules 6 and 12).
- `.claude.json`, `history.jsonl`, `sessions/`, `plugins/`, `cache/`: app state written at
  runtime, so restic and not git (rule 6).
- `~/.claude/projects/`, which is the TARGET of the symlinks. Nix owns the links; the content
  belongs to the app (rule 14).
- The rest of `~/.claude` (history.jsonl, settings.json, sessions/, shell-snapshots/), leftover
  from when it was an account. What was worth keeping was copied to `~/.claude-fai` at the turn,
  and the rest gets pruned once the new account proves it walks. Noted in
  [`../open-items.md`](../../open-items.md).

## The `--` terminator rule is the opposite of the intuition

Measured on 2.1.222. `--mcp-config` is VARIADIC (it accepts N files), so it swallows everything
after it until it finds a token starting with `-`.

- With **no** terminator, `claude-fai mcp list` dies with `MCP config file not found: …/mcp`,
  because it read `mcp` and `list` as two more config files.
- With the terminator ALWAYS, `claude-fai --version` opens a SESSION with `--version` as the
  prompt instead of printing the version.

Hence the `case` in the wrapper: what starts with `-` (or nothing, the interactive TUI) goes
WITHOUT the terminator; a bare word (a subcommand or a prompt) goes WITH it.

**And the price of the terminator is that `mcp list` does not SEE those servers**, measured on
2.1.263 (12/09/2026): the listing shows the user and project scopes only, so vercel, azure, stitch
and basic-memory are all absent from it while working fine in a session. The flag belongs to the
default command and the `--` hands the subcommand a clean argument list. The check is `/mcp` inside
a session, or calling one of the server's tools; a missing line in `mcp list` proves nothing.

`exec` is there so the wrapper leaves the process tree and only the real claude remains, which is
what makes signals and the TUI's TTY arrive directly.

## The env var only takes effect after a RELOGIN

Measured on 11/08/2026, with the switch already applied and `CLAUDE_CONFIG_DIR` still empty in a
freshly opened zsh. A new terminal is NOT enough.

The mechanism: the variable is written into `hm-session-vars.sh`, which `~/.zshenv` loads, and the
file guards itself with `__HM_SESS_VARS_SOURCED=1` so it does not reload in a subshell. That mark
is EXPORTED, so every child of the graphical session is born with it and skips the whole load.
Proven with `env -u __HM_SESS_VARS_SOURCED zsh -i -c`: without the mark, the variable appears.

Same family as the `NH_FLAKE` trap in [`shell.md`](../repo/shell.md).

`programs.zsh.sessionVariables` was tried as a second layer and does NOT help: it lands in the
SAME `~/.zshenv` and brings its own guard (`__HM_ZSH_SESS_VARS_SOURCED`), which the session
already exports even when the repo does not use the option, because home-manager always emits the
block. Two layers with the same flaw; one honest layer remained.

**Until the relogin, what delivers the right account is the WRAPPER**, which exports the variable
itself. That is the strongest argument for the wrapper existing: it does not depend on the session
environment having been rebuilt.

## Two operational details

**The Azure MCP mode.** `--mode namespace` (azmcp's default) exposes ONE tool per service, 68 in
total. `all` would explode into hundreds and `single` would leave just one with an extra routing
hop. To trim it, `--namespace storage --namespace keyvault …` limits it to the named services.

**`azure-mcp` is also on the PATH as a command**, and that is not convenience: the Azure login is a
device code and it HAS to happen outside Claude Code, because inside a session the code comes out
on the MCP server's stderr, where nobody reads. The closure cost is zero, since the MCP config
already references that store path.

**Restoring an account backup**: the activation FAILS if `~/.claude-<account>/projects` already
exists as a real directory (`existing file would be clobbered`). Restore the CONTENT into
`~/.claude/projects`, never the account folder.

## The Discord Rich Presence daemon

`modules/home/services/claude-discord-rpc.nix`. The tool's trio: the HOOK (declared in
`modules/nixos/services/claude-code.nix`, which POSTs the events) feeds the DAEMON (here, which holds the
Discord RPC connection plus a local HTTP server), which paints the CARD on Discord. It needs the
Discord client running, since that is what exposes the IPC socket.

Everything is declarative: the package comes from the repo's overlay, the config is generated by
Nix, and the daemon runs as a `systemd --user` service, WITHOUT the imperative
`claude-presence setup`, which would mutate `settings.json` and bring the daemon up by hand.

The config file is generated but the DIRECTORY stays writable, because the daemon writes pid, log
and aggregate files there. That is state, not config (rule 6).

The daemon comes up with the graphical session, since Discord lives in it, and reconnects on its
own if Discord opens or closes later. It does not restart in a loop: with no Discord it just logs
and carries on. The `claude-presence` CLI is on the PATH for diagnosis (`status`, `doctor`,
`preview`).

## The long form of rule 18

Moved here VERBATIM from [rules.md](../../rules.md) on 30/09/2026, when rule 18 became a
card. Nothing was cut; the card links back here.

**THE AGENT CONTRACT IS DECLARED, NOT RETYPED**: what I expect from Claude Code in EVERY project lives in `/etc/claude-code/CLAUDE.md`, generated by `modules/nixos/services/claude-code.nix`, and NOT at the top of each prompt. This is rule 3 seen from the assistant's side, and manual has the failure mode manual always has: it works until the day I forget, and the day I forget produces a repo in two languages with one blob commit signed by a coauthor I did not want. THE THREE MANDATORY ONES ARE RULE 17's, promoted from this repo to the whole machine: incremental commits (one per feature/task), everything in en-US, and NEVER a `Co-Authored-By:` trailer. WHY THE MANAGED LAYER (`/etc`) AND NOT `$CLAUDE_CONFIG_DIR/CLAUDE.md`, which is the path everybody knows: the user file is PER ACCOUNT, so with the two accounts of `modules/home/shell/claude-code.nix` it would be two copies of the same text drifting apart, and Claude Code WRITES to it (the `#` shortcut appends a memory to exactly that file), so declaring it would put two owners on one artifact (rule 14). The managed file is read-only by nature and CC only ever reads it. IT COSTS CONTEXT IN EVERY SESSION on this machine, this repo's included, so it holds the rules and NOTHING else: the reasoning behind each one is here, where whoever wants it can come and read. A project's own `CLAUDE.md` REFINES it and does not contradict it, because what is specific to a repo (its commands, its layout, its traps) belongs to the repo.
