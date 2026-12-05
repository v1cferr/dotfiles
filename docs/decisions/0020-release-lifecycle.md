# 0020. Backports land nightly on main; a release jump is proposed, never pushed

The flake lock moves in two lanes. Inside the pinned release branch, the nightly CI run updates it
and commits straight to `main` after the gate. A new NixOS release is detected by a monthly
workflow that prepares the jump on a branch and opens an issue; the jump only reaches `main`
through a pull request I open.

- **Status**: accepted
- **Date**: 04/12/2026

## Context

NixOS 26.11 came out on 03/12/2026, and 26.05 stops getting security fixes after 2026-12-31.
Nothing in the repo had noticed: the canary checks the heads of the branches ALREADY pinned, and
the release jump was a line in `open-items.md` dated for May 2027, which skipped 26.11 entirely.

At the same time rule 13 said bumps happen only through `update`, run by me, while
[`cache.yml`](../../.github/workflows/cache.yml) had been committing lock updates to `main` every
night since November. The rule and the practice disagreed.

The request on the table was a pull request for every automated change. Four tools were compared
for it: Renovate, `update-flake-lock`, Dependabot and a NixOS timer
([the comparison](../notes/repo/release-lifecycle.md#what-was-compared)).

## Decision

**Two lanes, split by what can break.**

- **Inside the branch, nightly, direct to `main`.** Only backports reach a release branch, the
  commit happens after the full gate, and no machine deploys by itself (`upgrade` is manual). A
  pull request here would be a daily click that checks nothing the gate does not.
- **Across releases, proposed.** [`release-watch.yml`](../../.github/workflows/release-watch.yml)
  waits until nixpkgs, home-manager AND stylix all have the next release branch, then moves the
  three pins, evaluates every host, pushes `release/nixos-<next>` and opens an issue with the
  result. I open the pull request, so the gate runs on it, and I activate with `nixos-rebuild boot`.
- **The EOL is derived**, from the pinned branch name and NixOS's fixed schedule, in one place
  (`repo-stats`), and the canary turns red 45 days before it.
- **An issue, not a pull request, from the workflow.** Letting Actions open PRs needs the repo
  setting that also lets them approve PRs; it stays off.

`stateVersion` is outside both lanes, permanently.

## Consequences

- Rule 13 gains the nightly lane as a named owner of the lock, so the rule says what happens.
- The release jump costs a pull request and a reboot twice a year, which is the point: 26.11
  removed or renamed seven options and attributes this repo used, and changed four behaviors
  without any error (journald's storage, the scrub's unit names, reverse-path filtering, FUSE).
- The watch only EVALUATES; it does not build. A build of both hosts on a hosted runner takes
  longer than the job limit, so building stays on the desk.
- Stylix gates the proposal. If it ever lags a release by weeks, the issue waits with it, and the
  options are to wait or to pin stylix to its last branch for a while.
- Renovate, `update-flake-lock` and a local timer stay out. Dependabot keeps its one job, the
  Actions pins.
