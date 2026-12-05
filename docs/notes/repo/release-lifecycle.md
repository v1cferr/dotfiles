# release-lifecycle

Modules: [`.github/workflows/release-watch.yml`](../../../.github/workflows/release-watch.yml),
[`.github/workflows/canary.yml`](../../../.github/workflows/canary.yml),
[`.github/workflows/cache.yml`](../../../.github/workflows/cache.yml),
[`flake/packages.nix`](../../../flake/packages.nix) (`repo-stats`)

How this repo keeps its NixOS release supported: what moves by itself every night, what is
proposed twice a year, and what never moves without me. The decision is
[0020](../../decisions/0020-release-lifecycle.md).

## Three cadences, three owners

| Cadence             | What moves                                                      | Who moves it                                       | Lands on                   |
| ------------------- | --------------------------------------------------------------- | -------------------------------------------------- | -------------------------- |
| Every night         | each input inside its pinned branch, plus the vendored packages | [`cache.yml`](nix-cache.md), after the gate passes | `main`, directly           |
| Every week          | nothing; it asks whether the NEXT nightly would break           | `canary.yml` (`inputs`, `eol`, `advisories`)       | a red run and an ntfy push |
| Twice a year        | the release itself: nixpkgs, home-manager and stylix together   | `release-watch.yml` proposes, I merge              | a branch, an issue, my PR  |
| Never automatically | `system.stateVersion`, `home.stateVersion`, the machine         | me                                                 | n/a                        |

The nightly lane writes to `main` with no pull request, and that is deliberate. Inside a release
branch only backports land (security and bug fixes cherry-picked by a maintainer), the lock it
commits has already passed the same gate as [`nix.yml`](../../../.github/workflows/nix.yml), and
nothing deploys: a machine only changes when I run `upgrade`. A daily PR would add a click per day
and nothing a reviewer could check that the gate does not. Rule 13 names this lane as an owner
of the lock.

A RELEASE never moves that way. It changes defaults, removes options and bumps majors (26.11
brought systemd 262, Jellyfin 12 and Python 3.14), so it comes as a branch I read, build and boot
first.

## The end of life, derived

NixOS supports a release for seven months: `YY.05` until `YY-12-31`, `YY.11` until
`(YY+1)-06-30` (the 26.11 announcement states both dates). The EOL is therefore computed from the
pinned branch name in [`flake/packages.nix`](../../../flake/packages.nix) and nowhere else: no
date typed by hand, and no call to an outside API. It lands in the site's
[`/stats/stats.json`](https://dotfiles.v1cferr.dev/stats/stats.json) as `eol`, next to `release`
and `lockDate` (the day the pinned channel last moved), and as the `supported until` badge in the
README.

The canary's `eol` job builds that same `repo-stats` and fails from 45 days before the EOL. It
reads the date instead of recomputing it, so there is one owner (rule 11).

## The release watch

[`release-watch.yml`](../../../.github/workflows/release-watch.yml) runs on the 3rd of every month
and by hand. It reads the pinned release from the lock, works out the next one (`26.11` after
`26.05`, `27.05` after `26.11`), and asks GitHub whether ALL THREE branches exist yet:
`nixos-<next>` in nixpkgs, `release-<next>` in home-manager and `release-<next>` in stylix. Stylix
cuts its branch a little after NixOS does (26.11's appeared the same evening), so "nixpkgs has it"
alone is not enough. If one is missing it stops and says which.

When all three exist, and no branch for that release was proposed yet, it:

1. moves the three URLs in `flake.nix` and runs `nix flake update` on those three inputs only;
2. evaluates every `nixosConfiguration` and records, per host, success or the first error lines;
3. pushes the branch `release/nixos-<next>`;
4. opens an issue with the evaluation, the release notes and a link that opens the PR.

It opens an issue and not a pull request on purpose. A PR opened by the workflow token does not
trigger `nix.yml`, and letting Actions open PRs at all (`can_approve_pull_request_reviews`) would
also let them APPROVE PRs, which this repo keeps off. A PR opened by me from that link runs the
full gate like any other.

The evaluation is the first error only, by design: a removed option fails the whole host at the
first assertion. Fixing those is the migration itself, below.

## Doing a release jump

What 26.05 to 26.11 took, as the procedure for the next one (the history of that jump is in
`git log 8bc41af4^..`):

1. **Read** the NixOS and Nixpkgs release notes, the "Backward Incompatibilities" first, and the
   home-manager `rl-<YYMM>.md` news. Grep the repo for each option they name.
2. **Before the jump**, land the replacements that ALREADY exist on the current release, each
   proven inert by an identical toplevel derivation (`nix eval ...toplevel.drvPath`).
3. **The jump** is one commit: the three URLs, the lock, and the fixes that only exist on the new
   release. `nix flake check --option abort-on-warn true` must pass (rule 21).
4. **Build both hosts.** Hash mismatches on fixed-output derivations are expected (26.11: caddy's
   plugin source).
5. **Diff against the running system**: `nvd diff /run/current-system <new>`, the kernel, the
   unit lists of `etc/systemd/{system,user}`, and the GENERATED files of anything that moved to
   `settings` (`/etc/systemd/user.conf`, `journald.conf`). 26.11 dropped NixOS's own
   `Storage=persistent` from journald without a warning; only reading the file caught it.
6. **Check what silently changed shape**: a module that became a template (26.11's
   `btrfs-scrub@`) leaves an `onFailure` pointing at nothing; a package split by ABI (`gcr` into
   `gcr_3`/`gcr_4`) can evaluate with the wrong half.
7. **Workarounds**: every `pkgs.unstable.*` and override whose comment names the old release gets
   re-checked, one commit each, with the proof.
8. **Activate with `boot`, never `test` or `switch`**: `sudo nixos-rebuild boot --flake .#<host>`,
   after a btrbk snapshot of `/var/lib` and `/home`, then reboot. `test` would swap systemd, D-Bus
   and PipeWire under a live session. Rollback is in
   [disaster recovery](../../guides/disaster-recovery.md#rolling-back-a-release).

Steps 8 onward are one command on the machine,
[`release-jump`](../../../tools/release-jump/package.nix), run twice because no process survives the
reboot. It compares the running release (`nixos-version`) with the pinned one (the lock) to know
which run it is:

| Run                                | What it does                                                                                   |
| ---------------------------------- | ---------------------------------------------------------------------------------------------- |
| `release-jump`, on the old release | `git pull`, the last nightly cache run, the two snapshots, `nixos-rebuild boot`, offers reboot |
| `release-jump`, on the new release | the checks: version, `sbctl verify`, iHD, failed units, Jellyfin health, scrub timers, journal |
| `release-jump rollback`            | `switch --rollback`, and Jellyfin's state from the snapshot if asked                           |
| `release-jump done`                | deletes the two snapshots, a week later                                                        |

It names nothing release-specific: the version comes from the lock, so the next jump uses it as is.
What it cannot check (the desktop, sound, VPNs, games, Moonlight) it lists for the eye.

`stateVersion` does NOT move in any of this: it records what the state ON DISK is compatible with,
not which NixOS runs. Bumping it lets modules pick new majors (PostgreSQL by `stateVersion`) that
cannot read the existing data, and no rollback restores `/var/lib`.

## What was compared

- **Renovate**: its nix manager bumps `nixos-YY.MM` refs, but home-manager and stylix are
  git-ref versioned there, digest updates only, so it would propose a nixpkgs jump without its two
  partners. It would also be a second writer of the lock next to `cache.yml` (rule 14).
- **`DeterminateSystems/update-flake-lock`**: the nightly lane already does this, gated and with
  the vendored bumps; it would be the same job twice.
- **Dependabot**: no flake support. It stays on the GitHub Actions pins, its only job here.
- **A NixOS timer on the desk**: it would mean a machine updating itself, the one thing this
  process exists to never do, and a second starter (rule 15).
