# outdated

Status: built (10/12/2026). The nightly writes the report, `outdated` and `upgrade` read it.

Every package I declared on the desk, with the layer it comes from, the version installed, the
newest one that layer should have, and, when they differ, WHY; the rest of the closure summarized by
layer. Seen at home through `upgrade` (a summary) and `outdated` (the whole table).

## Why

On 09/12/2026 Orca was found 7 releases behind by asking, not by being told: two nightlies had died
on a dead forge and nothing said the lock was stuck. A package that is behind for any reason, in a
layer that is meant to be current, has to show up on its own, with the reason next to it.

## The rule: what "behind" means depends on the layer

The 3-layer version strategy (stable / unstable / upstream direct) already decides it:

| Layer    | Where it comes from                                                          | Must be the newest? | Shown as                            |
| -------- | ---------------------------------------------------------------------------- | ------------------- | ----------------------------------- |
| stable   | `pkgs` (`nixos-26.11`), the base                                             | No, on purpose      | `stable`, never an alarm            |
| unstable | `pkgs.unstable.*`, the `pkgs.unstable.llm-agents.*` namespace included       | Yes                 | `ok`, or behind with a reason       |
| upstream | `pkgs/<name>` (vendored), packages built from an input, rev-pinned overrides | Yes, unless pinned  | `ok`, `pinned`, or behind w/ reason |

Decided with the owner on 09/12/2026:

- **Declared packages get a row each; dependencies do not.** Declared = what reaches a profile:
  `environment.systemPackages`, home-manager's `home.packages`, and what modules put there (a
  module's `package` option ends up in one of the two). The rest of the closure (~3900 store paths
  on 09/12/2026: libraries, units, `etc`, configs) is one summary line per layer.
- **A dependency pulled from unstable only because an unstable package needs it** (wayland and mesa
  under Hyprland) is NEUTRAL: it is counted under its parent, never alarmed. Only the packages I
  chose to take from unstable (~23 on 09/12/2026) must be current.
- **Rev-pinned overrides** (`overlayBtopXe`, `overlayOpenrgbArc`, pinned to a PR or a master rev) are
  the upstream layer with the reason `pinned`, plus how many commits upstream moved since: no
  alarm, but it shows when the PR landed and the override can go.

## Goals, non-goals, anti-goals

- Goal: every DECLARED package is listed, none silently dropped. One the tool cannot place shows up
  as `unresolved`, not missing.
- Goal: a behind package in the unstable or upstream layer carries one of the reasons below.
- Non-goal: how far behind the stable layer is. Its age is the point of a release pin (the same
  argument that rejected flake-checker on 16/08/2026, `flake.md`).
- Non-goal: bumping anything. This reports; `update`, the nightly and the vendored bumps act.
- Non-goal, for now: t480s and the second home. CI builds the desk only.
- Anti-goal: an alarm that is not real. A report that cries wolf every night stops being read, so a
  version source that guesses (a fuzzy name match, Repology) is marked as weaker, or left out.
- Anti-goal: measuring AGE instead of VERSION. Rejected on 16/08/2026: `lastModified` is the
  upstream commit date, not ours.

## The reasons

Checked in this order; the first that matches is the reason.

| Reason               | Detected by                                                                                                           | Example                              |
| -------------------- | --------------------------------------------------------------------------------------------------------------------- | ------------------------------------ |
| `held back`          | the input is in the run's `held back:` annotation (fetch failed)                                                      | quickshell, 09/12/2026               |
| `pinned`             | the input's `original` pins a tag or a rev (a branch ref is NOT a pin), or a rev-pinned override                      | orca-git-sync at `v1.0.0`, btop      |
| `lock behind`        | the attribute at the CURRENT head of its source (nixos-unstable, llm-agents main, the input's ref) is newer than ours | Orca before the local bump           |
| `waiting on channel` | newer on nixpkgs `master` than on `nixos-unstable` head (Hydra has not moved); not for llm-agents                     | a merged bump not yet in the channel |
| `bump failed`        | a vendored `source.json` is older than its bump's `latest`, checked by the report itself                              | a bump that errored or kept a pin    |
| `not packaged yet`   | upstream released a version that no Nix source has yet                                                                | Orca 1.4.302, 09/12/2026             |

A tag versus a branch in `original.ref` (`v1.0.0` versus `release-26.11`) is told apart by asking the
remote, not by the name's shape. A package pinned by rev compares revs, so it shows "N commits
behind" instead of a version.

## Approaches considered (09/12/2026)

- **nix-olde alone** (packaged in nixpkgs, 0.3.0, reads Repology): zero code, but it knows neither
  layers nor reasons, flags hundreds of stable packages, and nixpkgs' Repology export changed in
  2026 and produces false positives. Rejected.
- **A layered report of our own** (CHOSEN, 09/12/2026): exactly the rule above, and only it can
  name the reason.
- **The above plus a GitHub "dependency dashboard" issue** (Renovate-style): readable from the
  phone, but one more moving part. Deferred, it can sit on top of the report later.

## How it works

**Declared packages and their layer: one Nix eval, no build.** The declared lists are evaluated, not
built, so CI gets them without the 41 GiB system. For each one the layer is proven by path equality,
checked in this order because `pkgs` is the overlaid fixpoint and would otherwise claim the vendored
and overridden ones as stable:

1. vendored (`pkgs/<name>`), then built from an input, then a rev-pinned override (upstream layer);
2. `pkgs.unstable.llm-agents.<name>`, then `pkgs.unstable.<name>` (unstable layer); the llm-agents
   namespace goes first because a bare name collides (`orca` in nixpkgs is GNOME's screen reader);
3. `pkgs.<name>` (stable layer);
4. a wrapper or `.override` whose derivation has the unstable or the stable stdenv as a direct
   input is placed in that layer, marked `via wrapper`, WITHOUT an attribute, so it has no newest
   version to compare (zen-beta-guarded, google-chrome-dev and claude-desktop read `stable`; measured
   10/12/2026), unless step 5 finds a name match inside that layer;
5. a match by NAME alone (the attribute's last component equals the package's name, the path does
   not) is weaker evidence: it only picks the attribute inside the layer the stdenv decided, or
   anything when there is no stdenv evidence (the stable slot first), and is labeled `via: name`.
   A version-less item never matches by its own name: that is my own script named after a package
   (the `fastfetch` launcher beside `unstable.fastfetch`), and only what it wraps can match;
6. anything else is `unresolved`, shown, never guessed.

**One row per package.** The declared lists hold one entry per OUTPUT (polkit's `bin` and `out`,
bind's `host` and `dnsutils`) and helpers carrying their parent's name (glibc's `getent` and
`getconf`), so the inventory keeps one entry per derivation, then one per name and version, the
one that IS a candidate first. home-manager's plumbing (`dummy-fc-dir*`, `dummy-xdg-mime-dirs*`,
`hm-session-vars.sh`, `home-configuration-reference-manpage`) is no declared package and is left
out. Measured 11/12/2026: 377 rows became 365, the only name left twice being `fastfetch`, which is
two things.

Measured 09/12/2026: `pkgs.unstable.glibc` and the stable glibc are both 2.44 at different paths, so
a version or glibc heuristic cannot tell the layers apart, and path equality can.

**The dependency summary is computed at home**, where the system is realised: `nix path-info -r` of
`/run/current-system`, then of the store paths in it that are declared packages of each layer (found
by `name-version`), and a set difference gives "only under unstable packages", "only under upstream
packages" and the rest, one count each. The stable roots are the declared stable and unresolved
packages, so the base system (kernel, systemd) counts as "the rest". It is skipped silently when
`nix` fails.

**Where "newest" comes from, per layer:**

- unstable: the same attribute evaluated at the current head of `nixos-unstable` and of `master`
  (llm-agents: its `main`); then the upstream release.
- upstream release: from the package's `src` when it is a GitHub or GitLab repo (latest release,
  else latest tag); else Repology, marked as the weaker source; else `unknown`, shown.
- vendored: a check-only mode added to `mkVendoredBump` (prints current and latest, writes
  nothing), so the report asks the same `latest` the bump uses. wow-addons is one row with the
  count of add-ons behind; the Craft apps follow their shared bump. A check result that no declared
  package consumed (wow-addons and horizon-shaders, which home modules copy and never put in
  `home.packages`; antigravity-ide, placed as `pkgs.unstable.antigravity-ide`; claude-code, which
  only wrappers reach) gets its own
  `pkgs/<name>` row in the upstream layer, so a broken check or a pack behind still shows.
- inputs: the head of the input's `original` ref, and the newest tag when it is pinned to a tag.
  `flake = false` inputs (orca-git-sync, vicinae-extensions, mattpocock-skills) get an input row.
  `duo-streak-daemon` is `unknown (private, CI stub)`.

**Where it runs.** In the nightly, after the gate, with `if: !cancelled()`, against the CANDIDATE
lock (the one the run updated). When the gate failed, the first line says `not pushed: gate failed`,
since `main` keeps the old lock. It writes `outdated.json` (with the sha256 of the `flake.lock` it
describes and the commit) as a run artifact, and a table to the job summary. API calls go through
GraphQL batches on the run's token and are cached for the run; Repology gets at most one request per
second and a User-Agent naming the repo, not a person.

**At home.** Both read the newest completed `cache.yml` run that kept the `outdated` artifact
(`gh run list` and `gh run download`, 30 days of retention), against `$NH_FLAKE` (`--repo PATH`
overrides it).

- `upgrade`: after the pull, `outdated --brief`, then `rebuild`. It prints one line per behind
  package in the unstable and upstream layers (and a held-back input), nothing when all are
  current, and nothing when `gh` is offline, logged out or has no artifact, like `sync`. It can
  never fail the upgrade.
- `outdated` (or `outdated show`): the table, behind first, then the dependency line. The
  `stable (26.11) by design` rows, ~340 that never ask for anything, are left out and counted on
  the last line; `outdated --all` shows them too. With no report to read it says so on stderr and
  exits 1.
- If the checkout's `flake.lock` is not the one the report describes (a local `update`, as on
  09/12/2026), the first line says `report is for lock <a>, this checkout has <b>`, in both forms,
  before anything else.

**Languages and layout (rules 7, 24).** Nix lists the declared packages and places each in its layer
(JSON out); a Python program in `tools/outdated/` (with its `package.nix`) fetches the newest
versions, compares with Nix's `compareVersions` semantics (ported, with a test against
`builtins.compareVersions`) and picks the reason; shell is only the glue in the workflow and in
`zsh.nix`. This page goes into `tools/docs-site/lib/navigation.ts` (rule 20).

## Known limitations

Measured 09/12/2026.

- The match of an input's package by store path covers each input's `default` only. Indexing every
  attribute of every input forces import-from-derivation and breaks the offline eval.
- An overridden or wrapped package whose own store path matches no candidate is placed by its
  stdenv, and one built on the stable stdenv reads `stable`, so it cannot alarm. Measured
  10/12/2026, that covers zen-beta-guarded, google-chrome-dev and claude-desktop (no attribute);
  `claude`, `claude-fai`, `claude-cesar` and `claude-pick`, which are `writeShellApplication`
  wrappers around `unstable.claude-code` (`modules/home/shell/claude-code.nix`) and read
  "stable (26.11) by design", so only the vendored check above reports claude-code; and the same
  for the three input packages. The planned fix, a decision for the owner and not built: match a
  weak item's `inputDrvs` (its string context) against the `drvPath` of the unstable, llm-agents
  and input candidates, so the wrapper takes the layer of what it wraps.

## What it cannot place

Measured 10/12/2026 (5 unresolved of 377 declared packages). Own packages with no upstream
(`curseforge-fix-perms`, `notify`, `razer-dpi`), a url source it does not read (`azure-mcp`) and an
input that is not a GitHub one (`quickshell-wrapped`) show `unknown (reason)`; nothing is guessed.
There is no `pname` to attribute table: a package the store paths cannot place stays unresolved
(or `via: name`, the weaker evidence, which shows as `(by name)` in its reason) instead of getting
a hand-written attribute, which would rot.

## Output

```text
$ outdated
lock 33cb3423 · report 2026-12-10T21:30:35+00:00 · commit d9901ea2 · 8 behind, 2 pinned, 5 unresolved
LAYER     PACKAGE           INSTALLED                  NEWEST      REASON
unstable  bisq2             2.1.14                     2.1.16      not packaged yet
unstable  fastfetch         2.71.0                     2.72.0      waiting on channel
unstable  yt-dlp            2026.11.23                 2026.12.06  not packaged yet
upstream  horizon-launcher  0.2.109-mirror.4           -           bump failed (implausible version: )
upstream  btop              1.4.7-unstable-2026-07-20  76530c8     pinned (override)
input     orca-git-sync     009c598                    1.0.0       pinned (tag)
upstream  azure-mcp         3.0.0-beta.35              -           unknown (url source, not read)
input     quickshell        9b0f339                    -           unknown (not a GitHub input)
unstable  hyprland          0.57.2                     0.57.2      ok
upstream  codex             0.176.0                    0.176.0     ok
upstream  pdfcraft          0.23.2                     0.23.2      ok
377 declared packages (339 stable by design hidden: outdated --all), 22 flake inputs
deps: 4635 paths · 110 only under unstable packages · 70 only under upstream · rest stable
```
