# Working in this repository

My whole machine, declared: NixOS and home-manager in one flake for `ex-b560m-v5` (the desk) and
`t480s`, plus the router and the Android devices under `hosts/`. The machine-wide rules every agent already has (en-US, one commit per task, no
coauthor trailer) are not repeated here; this file adds what is particular to this repo.

## Read first

- [`docs/rules.md`](docs/rules.md): the repo's invariants. A rule is cited by its number and the
  numbering never changes.
- [`docs/notes/README.md`](docs/notes/README.md): one note per app, service or repo topic. Read
  the note of whatever you are changing before you change it; it holds the measurements and what
  was rejected.
- [`docs/decisions/README.md`](docs/decisions/README.md): the decisions, with their date and
  status.

## Commands

| Task                        | Command                                                               |
| --------------------------- | --------------------------------------------------------------------- |
| Format                      | `nix fmt`                                                             |
| The gate (CI runs the same) | `nix flake check --option abort-on-warn true`                         |
| Build a host, no switch     | `nix build .#nixosConfigurations.<host>.config.system.build.toplevel` |
| Apply on this machine       | `rebuild` (I run it; never switch the system yourself)                |

The pre-commit hooks run the same checks per commit; a failure there is a real failure, not
something to skip with `--no-verify`.

## Conventions that trip agents

- Modules offer, hosts compose: `modules/nixos/`, `modules/home/`, wired from `hosts/<host>/`.
- A module's header is at most two comment lines and points at its note in `docs/`.
- `inherit (pkgs)` at the top of a module names every package it uses (rule 19).
- Secrets are sops files read at runtime from `/run/secrets`, never a value in the tree or the
  store (rule 12).
- Dead config leaves in the same commit that kills it (rule 16), docs included.
- A claim about the system carries the date it was measured (rule 23), as DD/MM/YYYY.
- A new docs page also goes into `tools/docs-site/lib/navigation.ts` (rule 20).
- Commits are pushed to `main` after they pass; there are no feature branches for small work.
