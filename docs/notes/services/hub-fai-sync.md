# Hub FAI sync

`modules/nixos/services/hub-fai-sync.nix`, toggle `my.services.hub-fai-sync`.

The hub ([portfolio-weblog](https://github.com/v1cferr/portfolio-weblog)) has project cards for
work done at FAI·UFSCar whose code lives only on FAI's server, reachable over the FAI VPN. The
personal projects are easy to keep current from GitHub; these are not. This timer keeps an eye
on them.

## What runs

Every Monday at 10:00 (`Persistent`, plus up to 30 minutes of jitter), as me, a oneshot runs
`docs/tmp/fai-sync/check.py` from the hub's working tree. The script and its server map are in
the hub's gitignored `docs/tmp`, so no server path reaches a public repo, this one included.

Over one read-only `ssh workstation` it reads, per repo:

- the commit count on `main` and my share of it;
- the last commit date and the latest tag;
- the test-file count;
- the dependency names in the root manifests;
- the last commit subjects.

It never fetches, so the refs are as fresh as the server's last fetch. It never opens data
directories, `.env` files or secrets.

It compares that with `facts.json` (the baseline accepted at the last card review) and writes
`report.md`. It flags a card when the numbers move, the tag or the dependencies change, or the
card's state no longer matches the activity. An "active" card with no commit in 60 days is one
example.

## Exit codes

| Code | Meaning                                                                                    |
| ---- | ------------------------------------------------------------------------------------------ |
| 0    | Nothing drifted.                                                                           |
| 1    | Drift, with an ntfy notification ("N FAI card(s) drifted"), through the same topic as Duo. |
| 2    | The workstation was unreachable (VPN down): it skips quietly and tries next week.          |

The unit treats 1 and 2 as success, so neither shows as a failed unit.

## Acting on a report

Ask Claude in the hub: "atualiza os cards da FAI". It rechecks the flagged cards against the
code (read-only), opens one PR and merges it on green CI. Card text is never written or merged
automatically. After the review, `python3 -I docs/tmp/fai-sync/check.py --accept` makes the
current facts the new baseline.

Measured on 12/12/2026: one run over 8 repos takes under a minute, and the key works without an
agent.
