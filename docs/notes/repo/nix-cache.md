# nix-cache

Modules: [`modules/nixos/core/nix-cache/default.nix`](../../../modules/nixos/core/nix-cache/default.nix),
[`.github/workflows/cache.yml`](../../../.github/workflows/cache.yml),
[`tools/ci/cache-push.sh`](../../../tools/ci/cache-push.sh)

A private binary cache on Cloudflare R2, filled every night by CI, so an `upgrade` at home
downloads what this config compiles instead of compiling it.

## Why it exists

cache.nixos.org only holds packages exactly as nixpkgs defines them. Every override, patch,
vendored package or git input here is a derivation Hydra never built, so it compiled on this
machine, and again on every nixpkgs bump, since a new dependency is a new hash. On 05/11/2026 that
was papers (~28 min), vicinae (~20 min), win11-icon-theme (~5 min), openrgb, quickshell and
caddy: close to an hour per `upgrade`, on a 15 GiB machine that went 20 GiB into swap doing it.
Dropping the papers override and capping the build parallelism
([core](core.md#build-parallelism-is-capped-by-memory-not-cores)) cut that down; this removes it.

## What the nightly run does

[`cache.yml`](../../../.github/workflows/cache.yml), daily at 05:37 UTC:

1. The vendored bumps (one failing, like a release scrape that went empty on 10/12/2026, only warns:
   the others still apply), then `nix flake update` on every input EXCEPT `duo-streak-daemon`. That one
   is private, CI reads it through the empty stub like the gate does, and its lock entry is
   updated at home by `update`. The update runs ONE INPUT PER CALL, each with three tries (60 s,
   then 120 s apart). An input whose fetch still fails is held back on its locked rev and the rest
   moves on: the nightlies of 08/12/2026 and 09/12/2026 each died on one upstream error (a 502
   from quickshell's forge, down for hours, and a 422 from GitHub's API for disko), and with a
   single all-or-nothing call `upgrade` stayed on the lock of 07/12/2026. A held-back input
   leaves a `held back:` warning on the run and a line in the lock commit, and `upgrade` prints
   that warning at home. Every input failing means the runner's network, so that run fails.
2. `nix flake check`, the same gate as [`nix.yml`](../../../.github/workflows/nix.yml).
3. [`archive-inputs.sh`](../../../tools/ci/archive-inputs.sh) pushes the SOURCE of every locked
   input hosted off GitHub to R2, even when the gate failed. Holding an input back is not enough:
   the gate still has to evaluate it, and the runner starts empty, so on 09/12/2026 it went back to
   quickshell's dead forge for the old rev too. A locked input is a fixed-output path, and Nix asks
   the substituters before the forge: measured on 09/12/2026 with the forge answering 502, an empty
   store failed without the cache and got the source from it with. GitHub's inputs stay out: if
   GitHub is down, so is the runner, and nixpkgs alone would add ~150 MB a day to a 10 GB tier.
4. `nix run .#outdated -- report` (see [outdated](outdated.md)) writes the table of every declared
   package to the job summary and keeps `outdated.json` as a 30-day artifact, even when the gate
   failed. It runs on a copy of the checkout whose lock points the private input at the stub,
   because `builtins.getFlake` takes no `--override-input`; `--lock` makes the report hash the
   committed `flake.lock`, not the stubbed copy's. The step is `continue-on-error`: it is advisory
   and a crash in it never skips the push. The signing key is removed once the archive step ends,
   and the push step writes it again.
5. [`cache-push.sh`](../../../tools/ci/cache-push.sh) asks a dry run of each host's toplevel what
   no substituter has, keeps only the derivations a cache would ever serve, builds them and
   pushes the outputs, signed. The runner reads R2 itself as a substituter (the read-write key in
   the daemon's environment, like the read key at home), so a night only builds what changed
   since the last one. The hosts are `CACHE_HOSTS` in the workflow: the desk first, then the
   t480s (since 21/12/2026), which then only builds what the desk does not share with it. A host
   that fails does not stop the other one's push.
6. Only when all of that passed: one commit per bumped package plus one for the lock, straight
   to `main`.

**Only what a cache would serve.** The whole system is 41 GiB, past the runner's disk. Trivial
builders (units, `writeText`, `buildEnv`, wrappers) set `allowSubstitutes = false`, so no cache
is ever asked for them and they rebuild at home in seconds; the script drops them. jq's `//`
reads `false` as missing, which is why the filter asks `has("allowSubstitutes")` explicitly.

**Through a staging cache, not straight to R2.** Copying closures would re-upload nixpkgs into a
10 GB free tier, but a binary cache refuses a path whose references it does not hold (`cannot add
... because the reference ... is not valid`), so a plain `nix copy --no-recursive` to R2 pushed
almost nothing. The script copies into a local `file://` cache instead, where each outside
reference is only its real narinfo, fetched from cache.nixos.org or from R2, then uploads just
the pushed paths' files with the aws CLI. Clients take those references from cache.nixos.org as
usual. A reference neither cache has (a trivial builder's output) joins the push.

**The stub does not change the hashes that matter.** Only derivations that read the private
input differ between CI and home, and none of the compiled ones do.

## Private, with a read-only key at home

The bucket is private on purpose: many pushed packages are unfree (Claude Code, Codex,
CurseForge, Steam's FHS root), and a public cache would redistribute them. Two R2 tokens, scoped
to the bucket:

| Token               | Lives in                                                                  | Used by                          |
| ------------------- | ------------------------------------------------------------------------- | -------------------------------- |
| Object Read & Write | GitHub secrets `R2_ACCESS_KEY_ID`, `R2_SECRET_ACCESS_KEY`                 | the nightly push                 |
| Object Read         | Bitwarden "Nix Cache R2 Read", synced to sops, copied to `t480s.yaml`     | the nix-daemon on both machines  |

The signing key's private half is the GitHub secret `NIX_CACHE_SIGNING_KEY`, backed up in
Bitwarden as "Nix Cache Signing Key"; the public half is
[`nix-cache.pub`](../../../modules/nixos/core/nix-cache), in git. The daemon gets the read key
through an `EnvironmentFile` rendered by sops, so it never reaches the store.

The substituter sits at priority 45, after cache.nixos.org's 40: the official cache still
answers everything it has.

## Setting it up, once

```sh
export BW_SESSION=$(bw unlock --raw)
nix-cache-setup ~/Projects/GitHub/v1cferr/dotfiles
```

[`nix-cache-setup`](../../../modules/nixos/core/nix-cache/scripts/setup.sh) does everything:

1. Generates the signing key: `nix-cache.pub` into git, the private half into the GitHub secret and
   Bitwarden ("Nix Cache Signing Key").
2. MINTS the two R2 tokens through the API, each scoped to the one bucket. R2 needs no separate
   S3 key: a token's `id` is the Access Key ID and the SHA-256 of its value is the Secret. The
   read-write pair goes to GitHub, the read-only pair to Bitwarden ("Nix Cache R2 Read").
3. Runs `sync-secrets` and stages the `.pub`, the index and `secrets.yaml`.

Creating tokens needs a token allowed to create tokens, and that one has to come from the
dashboard: the first run asks for it once (My Profile, API Tokens, template "Create Additional
Tokens") and keeps it in Bitwarden as "Cloudflare API Token Creator", so a rotation reads it from
there. Every value travels through stdin, the environment or a `/dev/fd` header, never argv, where
`ps` would show it. Each step skips what already exists: replacing a key is a decision, not a
rerun. After it: commit, `rebuild`, then run the workflow once by hand from the Actions tab.

The module stays inert until both the `.pub` and the synced read key exist.

The t480s reads the same key from its own sops file, `secrets/t480s.yaml`, which holds nothing
else ([secrets.md](secrets.md)). `nix-cache-share` copies it there from the desk's file (one
sudo, the desk's age key is root-only); rerun it after a rotation, commit, and rebuild the laptop.

## No expiry, for now

R2 lifecycle rules only expire by upload AGE. That would delete `nix-cache-info` and narinfos still
in use, and with `fallback = false` a missing NAR is an error, not a local build. So nothing
expires yet: past the free 10 GB, R2 costs ~US$ 0.015 per GB per month. Pruning belongs to a
generation-aware script, not to the bucket.
