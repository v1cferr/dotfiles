# shell

Modules: [`modules/home/shell/zsh.nix`](../../../modules/home/shell/zsh.nix),
[`modules/home/shell/cli.nix`](../../../modules/home/shell/cli.nix),
[`modules/home/shell/ntfy.nix`](../../../modules/home/shell/ntfy.nix)

zsh, the maintenance functions and the modern CLI toolkit.

## The maintenance functions are COMPOSED, not written twice

`upgrade` IS `sync && rebuild` by definition, and `update` keeps its own path. Restating a piece in
full (as it was until 06/08/2026) is the same rule in two places, so the day only one copy changes,
a function stops being what its name says and nobody notices. That is rule 11 applied to a shell
string.

```text
rebuild [nh flags]   nh os switch <flags> <flake> && hyprctl -i 0 reload && stale-running
update               vendored-bump && nix flake update
upgrade [nh flags]   git pull --rebase --autostash && outdated --brief && rebuild <flags>
```

**A switch never touches what is already running.** On 10/12/2026 Orca 1.4.301, open since the
morning, asked to be updated to 1.4.304 while the system already carried 1.4.304. So after a
successful switch `rebuild` runs [`stale-running`](../../../modules/home/shell/scripts/stale-running.sh),
which reads `/proc/*/exe` and names each program the new generation carries only under ANOTHER
version (`orca 1.4.301 -> 1.4.304`), once per program. A store path the generation never had (a
`nix shell`, a dev shell) is not stale and stays out. It warns and never restarts: closing Orca or
the browser kills what runs inside it, and that is my call, the same default as Debian's
`needrestart`. System services are not its business, the switch already restarts them. The version
is read the way Nix's `parseDrvName` splits a name, at the first `-` before a digit; the check took
1.3 s on the desk (10/12/2026).

**`upgrade` applies what the nightly validated; `update` is the bleeding edge.** Until 13/11/2026
`upgrade` was `update && rebuild`: it moved every input to the tip of unstable on the spot, so each
upstream breakage landed in the middle of it (three in one evening: a Hyprland with no hyprglass
pin, opencode's stale hash, ccusage missing zstd), and the lock it made was never the one CI had
built, so nothing came from the cache. The nightly [`cache.yml`](../../../.github/workflows/cache.yml)
now owns the lock: it updates, gates, builds, pushes to R2 and only then commits. `upgrade` pulls
that and rebuilds, mostly downloading. When the last finished nightly failed, `upgrade` says so and
applies the last lock that passed. `update` is still there for something wanted before the night,
and it is the only one that moves `duo-streak-daemon`, the private input CI cannot fetch.

**The download happens before `upgrade`.** The user timer `upgrade-prefetch`
([`upgrade-prefetch.nix`](../../../modules/home/shell/upgrade-prefetch.nix)) runs at 06:00 and
13:00, after the nightly has committed: it fetches `origin/main` and builds that COMMIT's system
(`git+file://...?rev=`), which with the cache filled is only downloading. The working tree is never
touched, and an out-link in `~/.local/state/upgrade-prefetch` is the GC root that keeps it until the
next one. `upgrade` then finds the store warm and is left with the pull, the evaluation and the
switch. A commit already prefetched is skipped, so the second run of the day costs one `git fetch`.
Run `upgrade-prefetch` by hand to warm the store at any other time.

**Rebase, not fast-forward.** Commits not pushed yet are normal here, and the bot commits to `main`
every night, so a fast-forward-only pull would stop most upgrades. `--autostash` lets a dirty tree
through. `upgrade` replaced `pull-rebuild`, which was the same pull (fast-forward only) plus
`rebuild`.

**Quiet by default, verbose on request.** `rebuild -v`, `rebuild -vvv` or `upgrade -vv` hand the
flags to nh, which raises its log level one step per `v`. Until 26/09/2026 the `-vvv` was fixed
in the command, on the theory that a failed build is too late to ask for the trace; in practice
the trace buried every normal run, and a failed build is cheap to rerun with `-vvv`.

**They are functions (`programs.zsh.siteFunctions`), not aliases, because they take arguments.**
As aliases, `upgrade -vvv` died with `zsh: parse error near '-vvv'` (23/09/2026): an alias is
text substitution, so the argument landed after the closing `}` of the hyprctl group. A function
receives it as `$@`, and `upgrade` forwards it to `rebuild` only; `update` takes none.

**The bumps run BEFORE `nix flake update`**, so a failing one (the API down, an answer in another
format) stops the run before anything else moves, and the repo is never applied half-edited (see
[version-bumps](version-bumps.md)).

**`update` names no package.** `vendored-bump` is called by store path, and the list of what it
bumps is derived from the packages themselves, so adding one never edits this file.

Until 06/12/2026 both also ran `vscode-extensions-dump`, the mirror of VS Code's installed
extensions; it left with VS Code ([decision 0019](../../decisions/0019-orca-and-zed-replace-vs-code.md)).
Zed's extensions are DECLARED (`programs.zed-editor.extensions`), so there is nothing to mirror.

**`update` runs as the USER**: that is who holds the SSH key for the private inputs
(duo-streak-daemon). The pull of `upgrade` runs as the user too, and only on success goes on to
the rebuild as root.

## The path goes in EXPLICITLY, not through NH_FLAKE

Learned the hard way on 03/08/2026. `programs.nh.flake` publishes the variable through
`environment.variables`, which becomes an `export` in `/etc/set-environment` and is only read at
LOGIN. The graphical session in progress does not have it, and a new terminal inherits the
session's environment instead of rereading `/etc/profile`.

So `rebuild` broke exactly after the switch that introduced it, with the misleading message
`no flake found at /etc/nixos/flake.nix`, as if the config were in the wrong place. Passing the
path makes it work on the first `rebuild` with no relogin. `programs.nh.flake` still holds, since
it is the SSOT read here and it serves a bare `nh`; it just is not a dependency of the
function anymore.

## `hyprctl -i 0` is what makes rebuild work over SSH

Without `-i 0`, hyprctl demands `HYPRLAND_INSTANCE_SIGNATURE`, which only exists inside the
graphical session. Rebuilding from outside failed SILENTLY and the new Hyprland config was not
applied (29/07). The `|| true` keeps the rebuild's exit code as the one that matters, even with no
Hyprland running.

`nh os switch` carries no `sudo` on purpose: nh elevates on its own at activation time, so the
build runs as the user and only the activation asks for a password.

## `gc` deletes ALL old generations

`nix-collect-garbage -d` is not "clean the ancient ones", it is all of them. After running it
there is no rollback to yesterday's generation and no entry for it in the boot menu. That is what you want
when the intent is freeing the maximum; for plain hygiene, `--delete-older-than 7d` cleans nearly
as much and PRESERVES the emergency exit. The automatic weekly GC does use `--delete-older-than
30d`.

## `tor-on` / `tor-off`: Tor is on demand

Since 16/10/2026 boot never starts `tor.service`, so it is down unless something asks for it.
`mega-dl --tor` raises it and stops it on exit ([mega](../apps/mega.md)); `tor-on` / `tor-off`
are the manual switch, with no sudo (a polkit rule covers that one unit). Removing it entirely is
`tor = false` in the host's services panel plus a rebuild. Neither crypto app depends on it (each
brings its own Tor, see [crypto](../apps/crypto.md)). The bar's purple badge follows within the
5 s poll ([bar](../desktop/bar.md)).

## `backup-browse` has no sudo, and that is the point

A FUSE mount is private to whoever mounted it, so `sudo restic mount` produces a folder Dolphin
does NOT open, which was the first version's defect. Running as the user, the folder is theirs and
the file manager gets in. It requires the restic passwords to be readable without sudo (see
[secrets](secrets.md)) and the mountpoint created by tmpfiles.

It is an alias and not a script because it is a one-line command (rule 7).

Only the HOME one is left. The twin `arch-browse` died on 11/08/2026 for a permanent mount, and
that mount went on 04/12/2026 with the NVMe copy of the archive; the copy tagged `archive` inside
the HOME repo is reachable from this alias.
This one stays on demand on purpose, because the HOME repo is precisely the one the daily prune
needs to lock by itself.

`backup-verify` rereads ALL the repo's data to prove a restore is possible, downloading ~24 GiB in
~4 min. Deliberately manual: automated it would be a daily download.

## The CLI toolkit, chosen by real gaps

Every binary in `cli.nix` filled a gap in a concrete debugging session on this machine, not a slot
in an "awesome" list.

| Tool                    | The gap it filled                                                                                                                  |
| ----------------------- | ---------------------------------------------------------------------------------------------------------------------------------- |
| `delta`                 | reading a diff is the most repeated operation here, and git's raw diff is monochrome                                               |
| `dust`                  | "what is taking space HERE", over SSH, with no graphical session                                                                   |
| `doggo` plus `dnsutils` | on 03/08, debugging the DDNS, `dig` did not exist and the query went out through `curl` against a DoH API                          |
| `procs`                 | a whole day of `pgrep -a` / `ps -o` hunting Hyprland, hyprlock and sunshine                                                        |
| `hyperfine`             | nearly every comment in this repo starts with "MEASURED", and `time` measures one sample while hyperfine measures the distribution |

**difftastic was passed over.** It solves another problem (a structural diff, for "I renamed and
reindented and the diff exploded"), and the community uses both together with delta as the
day-to-day pager. It comes in if the need shows up; installing both now would be choosing without
having the problem.

**`side-by-side` is off in delta** because the `.nix` files here carry a comment block per config
and lines of ~90 columns, so at 1920x1080 two columns break everything and the diff comes out
WORSE than one column. Per invocation it still works: `git diff --side-by-side`.

**zoxide's init is reinjected at the END of `.zshrc`.** home-manager injects it early (mkOrder
851), which trips zoxide's doctor with "initialize at the end". The correct fix
(home-manager#9349) is turning the automatic integration off and reinjecting at mkOrder 2000,
after every mkAfter, so the doctor is genuinely satisfied with nothing silenced.

### atuin takes Ctrl+R from fzf, and it is LOAD ORDER that decides

Both bind `^R`, so whichever initializes LAST wins, and neither module says so out loud.
Measured in the pinned home-manager: fzf injects at `mkOrder 910` (its own comment explains it,
oh-my-zsh is 800 and would otherwise take precedence) and atuin injects with NO `mkOrder`, which
lands at the default 1000. So 910 then 1000 then zoxide's 2000, and atuin wins.

It works out with nothing declared, which is exactly why it is written down: if fzf's order ever
moves past 1000, Ctrl+R silently goes back to `fzf-history-widget` and nothing fails. fzf's other
bindings survive either way, because they are different keys: Ctrl+T (file) and Alt+C (cd).

### It grabs THREE keys, and two are given back

CORRECTED on 08/09/2026, because the first version of this page said atuin "only claims `^R`"
and that is false. Read from `atuin init zsh` itself, it binds:

- `^r` to `atuin-search`, which is the point of installing it
- **`^[[A` and `^[OA`, the UP ARROW**, to `atuin-up-search`
- **`?` to `self-atuin-ai-question-mark`**, which on an EMPTY buffer runs `atuin ai inline`
  instead of typing the character (with text already on the line it falls through to
  `self-insert`, so `?` mid-command still works)

`atuin init zsh --help` offers exactly one flag per binding, and two are passed in `cli.nix`:
`--disable-up-arrow`, because the up arrow is the most muscle-memory-bound key in a shell and
walking THIS session's history is what it should keep doing, and `--disable-ai`, because a key
that is already awkward to type over Moonlight should not also be a trigger
([`keybinds.md`](../desktop/keybinds.md)). `--disable-ctrl-r` exists too and is NOT passed, since
that binding is the reason atuin is here.

### It does NOT touch `~/.zsh_history`

Worth stating because it is the first thing to worry about, and the answer is measured:
`atuin init zsh` contains ZERO mentions of `HISTFILE`, `HISTSIZE`, `SAVEHIST` or any `setopt`. It
registers a `preexec` and a `precmd` hook and records into its own SQLite, in PARALLEL. zsh keeps
writing its flat file exactly as before, so the two coexist and nothing is converted.

`atuin import auto` READS that file into the database and does not write to it. Both it and
`atuin login` (the sync account) are STATE and not declarable (rule 6). Until the import runs the
search is empty, which reads as broken rather than new.

### And `_ZO_DOCTOR=0` on top of that, which is NOT undoing the fix above

MEASURED on 08/09/2026, because the warning kept showing up in Claude Code's output long after
mkOrder 2000 had fixed the real problem, and the two look identical on screen.

What the doctor actually tests is one line, and it is not about init order at all:

```zsh
[[ ${chpwd_functions[(Ie)__zoxide_hook]:-} -eq 0 ]] || return 0
```

`(Ie)` returns the INDEX of `__zoxide_hook` in `chpwd_functions`, or 0 when it is absent, so
`-eq 0` means "not registered", the `return` is skipped and it prints. It runs from INSIDE the
`cd` function (`--cmd cd`), never at init, so it can only ever fire on an actual `cd`.

In the interactive shell it is satisfied, and that is the measurement that matters:
`zsh -i -c 'print -r -- $chpwd_functions'` gives `_direnv_hook __zoxide_hook`, the hook present
and LAST. Sourcing `.zshrc` in a non-interactive shell gives the same array. Nothing warns.

What warns is an AGENT'S SHELL, and the reason is worth knowing before blaming this config:
Claude Code does not re-source `.zshrc` per command, it replays a snapshot of the shell's
functions from `~/.claude/shell-snapshots/`. That snapshot carries every zoxide function, the
`cd` wrapper and the doctor included, and its ONLY mention of `chpwd_functions` is the doctor's
own test quoted above. So the wrapper exists, the registration never re-runs, and `cd` reports a
hook that genuinely is missing THERE.

Which makes it a true statement about a shell I do not control and a false one about this repo.
It is also the behavior I would pick anyway: directories an agent visits should not enter my
frecency database. `home.sessionVariables` is inherited by every child process, so the variable
reaches that shell where a guard inside `.zshrc` never could. The mkOrder 2000 reinjection STAYS,
and removing it would bring the real problem back with the warning now muted.

## `notify` never takes the caller down

The ntfy topic is the password: on the public ntfy.sh, whoever knows the topic name can read and
publish, which is why it lives in sops and the script reads `/run/secrets/ntfy_topic` at runtime.
Use a random topic, not "v1cferr".

With the secret not provisioned it WARNS on stderr and exits 0. A backup should not fail because
the warning did not go out.

The message goes as JSON and not as a header, because an HTTP header is ASCII and a title with an
accent would break at the wrong moment.

Turning it on, in this order, or the switch breaks: create the Bitwarden item, add the line to
`bitwarden-secrets.json`, run `sync-secrets`, then rebuild. Entering the index makes sops DECLARE
the secret, and a declared secret with no value in `secrets.yaml` passes the build and breaks the
ACTIVATION.
