# vendored-bump and the vendored package layout

Modules: [`tools/vendored-bump/package.nix`](../../../tools/vendored-bump/package.nix),
[`tools/vendored-bump/mk-vendored-bump.nix`](../../../tools/vendored-bump/mk-vendored-bump.nix),
[`pkgs/curseforge/bump.nix`](../../../pkgs/curseforge/bump.nix),
[`pkgs/codex/bump.nix`](../../../pkgs/codex/bump.nix),
[`pkgs/antigravity-cli/bump.nix`](../../../pkgs/antigravity-cli/bump.nix),
[`pkgs/antigravity-ide/bump.nix`](../../../pkgs/antigravity-ide/bump.nix),
[`pkgs/claude-code/bump.nix`](../../../pkgs/claude-code/bump.nix),
[`pkgs/stack-wallet/bump.nix`](../../../pkgs/stack-wallet/bump.nix),
[`pkgs/zapfast/bump.nix`](../../../pkgs/zapfast/bump.nix),
[`pkgs/spotifast/bump.nix`](../../../pkgs/spotifast/bump.nix),
[`pkgs/craft/mk-craft-bump.nix`](../../../pkgs/craft/mk-craft-bump.nix),
[`pkgs/hydralauncher/bump.nix`](../../../pkgs/hydralauncher/bump.nix),
[`pkgs/wow-addons/bump.nix`](../../../pkgs/wow-addons/bump.nix)

Every package that is in neither nixpkgs nor a flake follows ONE layout, and one runner keeps all
of them on upstream's latest without anybody editing a hash by hand. They share a reason and differ
only in how they ask "did it change?", so they live on one page.

## The structural reason they exist

Rule 13 pins the dependency universe: no fetch without a hash, no implicit "latest". That rule has
a consequence people miss: **a src with a locked hash never updates itself.** What exists is not
an "input that follows upstream", it is an AUTOMATED BUMP.

Every one runs from the `update`/`upgrade` alias
([`modules/home/shell/zsh.nix`](../../../modules/home/shell/zsh.nix)), before `nix flake update`, so "always on
the latest" happens at rebuild time. Each is a NO-OP when already current, because they run
on every `upgrade`.

**`update` runs the runner with `nix run <repo>#vendored-bump`**, not a store path baked into the
zsh function. Until 24/10/2026 it was baked in, and a fixed bump took THREE steps to reach the
shell: `rebuild` to install it, then `exec zsh`, because zsh keeps an autoloaded function's body
for the life of the shell. From the checkout, the next `update` already runs the fix, for ~5 s of
eval.

## One runner, and the list is DERIVED

Each bump is the `passthru.updateScript` of the package it bumps, the nixpkgs convention for "this
package knows how to update itself". `vendored-bump` is built from `overlayLocalPkgs` in
[`flake.nix`](../../../flake.nix): every local package whose `updateScript` is not null, plus the
Antigravity IDE and Claude Code (overrides of unstable's, so not in `localPkgs`), each called by
STORE PATH.
VS Code was the first of these and left on 06/12/2026; Orca, which replaced it, is not vendored
and moves with the `llm-agents` input instead ([orca](../apps/orca.md)).

Until 26/09/2026 the alias listed the four by NAME, which cost two things. Adding a package meant
editing a 250-character string in `zsh.nix`, and each script had to be on the PATH, so one that was
only a flake package broke the chain at its `&&` (`codex-bump: command not found`, 24/08/2026).
Now a new vendored package bumps by declaring `passthru.updateScript`, and nothing else changes.

The contract differs from nixpkgs' on one point: the runner passes the repo path as `$1`
(rule 11), where nixpkgs runs the script from its own root. And it only takes the DERIVATION form.
A list or attrset `updateScript` is a `throw` at eval time, never a silent skip.

**`nxbender` opts out with `updateScript = null`.** `buildPythonApplication` brings a default
`nix-update` on its own, and its src is a pinned commit carrying 4 patches: a bump there is a human
reading the diff, not a script. `python-validity` opts out the same way: its recipe rewrites upstream's
source, and only the t480s's sensor can tell whether a new version still works.

## The layout every vendored package follows

A package that is in neither nixpkgs nor a flake lives in a folder of its own, always the same
three files:

```text
pkgs/<name>/
  package.nix   reads version, url and hash from source.json; passthru.updateScript = ./bump.nix
  source.json   { "version", "url", "hash" }, the ONLY file a bump writes
  bump.nix      mkVendoredBump { pname; latest; resolve; }
```

**The one exception is the storytold Craft apps** (PdfCraft and its siblings): they share one
release layout, so [`pkgs/craft/`](../../../pkgs/craft/mk-craft-app.nix) builds them and owns their
bump, and each app's folder holds only `package.nix` plus `source.json`
([craft-apps](../apps/craft-apps.md)).

[`mkVendoredBump`](../../../tools/vendored-bump/mk-vendored-bump.nix) owns everything the four scripts used to
repeat: reading the current version, rejecting an implausible answer, the no-op when current, the
write through a temp file and the suggested commit. A package answers only the two questions that
are really its own. `latest` prints upstream's newest version, as cheaply as upstream allows.
`resolve` prints the `url` and `hash` of that version, through one of two helpers: `prefetch URL`
downloads and hashes, and `sri ALGO HEX` converts a hash upstream already publishes.
A plausible version holds only digits, dots and dashes; a package whose tags carry letters
(Horizon's `0.2.109-mirror.3`) widens that set with `versionChars`.

**JSON and not `sed` on a `.nix`.** The old scripts found the version with a regex on the source
and rewrote it the same way, so a reformat by nixfmt or a renamed attribute broke the bump
silently. `jq` reads and writes a structure, and `lib.importJSON` is the only reader on the Nix
side. The `url` is stored WHOLE even when it is derivable from the version, so no package carries
a second format of the same URL (rule 11), and antigravity's opaque build id stops being a field.

### Adding one

Start from the package closest in SHAPE, since `latest` and `resolve` are what differ:

| Upstream publishes                         | Copy from                                                                                                                                                                                                                             |
| ------------------------------------------ | ------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| a GitHub release asset                     | [`pkgs/codex/`](../../../pkgs/codex/bump.nix): a HEAD on `/releases/latest`, `prefetch`                                                                                                                                               |
| a version API with the hash in it          | [`pkgs/antigravity-cli/`](../../../pkgs/antigravity-cli/bump.nix): the manifest's sha512, `sri`                                                                                                                                       |
| a manifest per release                     | [`pkgs/antigravity-cli/`](../../../pkgs/antigravity-cli/bump.nix): `sri` on the published sha512                                                                                                                                      |
| only a pointer url                         | [`pkgs/curseforge/`](../../../pkgs/curseforge/bump.nix): the version from somewhere cheap, `prefetch`                                                                                                                                 |
| a GitHub release among other release lines | [`pkgs/stack-wallet/`](../../../pkgs/stack-wallet/bump.nix): the API filtered by tag, `sri` on the asset digest                                                                                                                       |
| many artifacts in one package              | [`pkgs/wow-addons/`](../../../pkgs/wow-addons/bump.nix): NOT `mkVendoredBump`, which pins one version; its own `bump.sh` keeps the contract (`$1`, no-op, unreachable is 0) over `sources.json` ([wow-addons](../apps/wow-addons.md)) |

1. Create `pkgs/<name>/` with the three files. `pname` in `bump.nix` MUST be the folder name,
   because that is how the skeleton finds `source.json`. Start `source.json` as the placeholder
   `{"version": "0", "url": "", "hash": ""}`, since `0` is never the latest.
2. Add `<name> = final.callPackage ./pkgs/<name>/package.nix { };` to `localPkgs` in
   [`flake.nix`](../../../flake.nix), and the `home.packages` entry in the app's module.
3. `git add` the folder (a flake only sees tracked files) and run `update`: the runner picks the
   new bump up and fills `source.json` for real. Measured on 26/09/2026 against codex, the
   placeholder came back byte-identical to the committed file.
4. `rebuild`, and commit the package with its filled `source.json`.

Nothing else changes: not `zsh.nix`, not the flake's `packages`, not any list.

## Why not a community flake or nvfetcher

Researched on 26/09/2026 (rule 1), and both lost on measurement, not taste:

- **[numtide/llm-agents.nix](https://github.com/numtide/llm-agents.nix)** packages codex and
  antigravity-cli with a daily CI and a binary cache. At its HEAD that day its `antigravity-cli`
  was on 1.2.11 while this repo was already on 1.2.12, and its codex is compiled from source with
  LTO turned off, so it is not the artifact OpenAI ships. Going upstream directly is FASTER here,
  and it is the third layer of the version strategy anyway.
- **[nvfetcher](https://github.com/berberman/nvfetcher)** centralizes sources in a TOML, but it
  hashes by downloading, which throws away the two cheap answers below (the `.deb` range request
  and the published sha512). It would also add a generated file and a tool to do what 60 lines of
  shell already do.

## Where they differ

Only in the two answers, which is the point of the layout:

|                     | curseforge                                     | codex                                     | antigravity-cli                          | stack-wallet                                            |
| ------------------- | ---------------------------------------------- | ----------------------------------------- | ---------------------------------------- | ------------------------------------------------------- |
| Upstream URL        | a POINTER (`curseforge-latest-linux.AppImage`) | versioned (`/rust-v0.157.1/…musl.tar.gz`) | versioned, plus an opaque build id       | versioned (`/build_316/sw-v2.7.1-linux.AppImage`)       |
| `latest` asks       | the `control` file of the `.deb`               | the redirect of `/releases/latest`        | a `latest` file holding the bare version | the releases API, the newest `build_*` tag              |
| `resolve` hashes by | `prefetch`: 139 MiB, only on a new version     | `prefetch`: 93 MiB, only on a new tag     | `sri`: the manifest publishes the sha512 | `sri`: GitHub's asset digest, matched against the notes |

**VS Code** was the sixth column until 06/12/2026: its update API published the sha256, so it
bumped with `sri`, and `latest` read `productVersion` because `version` is a commit hash. The
Antigravity IDE's bump inherits that trap ([antigravity-ide](../apps/antigravity-ide.md)).

**CurseForge.** Overwolf publishes no versioned URL, so the hash is the only anchor and it has to
be RECOMPUTED. Downloading 139 MiB on every `update` to find out nothing changed would be absurd,
and there is no version API, so what answers "did it change?" is a **256 KiB range request on the
`.deb`**: the `control` file sits in the first few KiB and carries the version. The AppImage is
only downloaded when the answer is yes.

Measured on 14/08/2026: both artifacts are published at the same instant and carry the same
release (`1.316.0~37372-37372` in the `.deb`, `1.316.0-37372.37372` in `X-AppImage-Version`); the
strings differ only in formatting, hence the normalization. If they ever get out of sync, the worst
case is downloading the AppImage for nothing: the skeleton compares and rewrites, it does not break.

One shell trap in there: the control member goes through a FILE and not a pipe, because GNU tar
only autodetects the compression when it can seek, so `ar p … | tar -xO` dies with
`Archive is compressed. Use -J option`. From a file it works it out on its own, which also survives
the day Overwolf swaps `.xz` for `.zst`.

**Codex.** A GitHub release is the easy case of both halves: the asset URL is versioned, so it is
immutable, and "did it change?" costs ONE HEAD request, because `/releases/latest` REDIRECTS to the
tag (`…/releases/tag/rust-v0.157.1`). The REST API would answer the same and spend one of the 60
anonymous calls per hour. The tag carries a `rust-v` prefix because that repo releases more than
one artifact line; a tag of another shape leaves the whole URL behind, which the skeleton's
plausibility check rejects. Prereleases never reach it, since `/releases/latest` skips them.

**Antigravity.** Google publishes a `manifest.json` per release with the URL and the **sha512 of
every platform**, which is why its `source.json` pins a `sha512-` hash where the others pin
`sha256-`: taking the algorithm they publish is what makes the 56 MiB download unnecessary. The
fetch still verifies it, so a manifest that lied would fail the build instead of installing
something else. The URL carries an opaque build id (`/<version>-<build id>/linux-x64/…`) that only
the manifest knows, and storing the url whole is what keeps it from being a field of its own.

**Claude Code.** The same shape as Antigravity: a `latest` file with the bare version, and a
manifest per release with every platform's sha256. It reads `manifest.zst.json` and not
`manifest.json`, because unstable's recipe unpacks the compressed binary
([claude-code](../apps/claude-code.md)).

**Stack Wallet.** The same repo also releases `mwebd-*` binaries, and on 10/10/2026
`/releases/latest` pointed at one of them, so the codex trick would answer the wrong product. One
API call lists the releases, keeps the newest non-prerelease `build_*` tag and is saved in `$tmp`,
so `resolve` reads the same answer. Upstream publishes the AppImage's sha256 TWICE, as GitHub's
asset digest and as a line in the release notes, and the bump requires both to agree before it
pins either: a release edited after the fact stops the bump instead of moving the hash.

## `--check`: the same question, asked without writing

`vendored-bump --check <repo>` (and each `<name>-bump --check <repo>`) prints one JSON line per
package, `{"name", "current", "latest"}`, and writes nothing; a bump that cannot answer prints
`"latest": null` and an `"error"` in its own line instead of stopping the others. It runs the very
`latest` the bump uses, so the `outdated` report ([outdated](outdated.md)) never keeps a second idea
of "the newest". `wow-addons` and `horizon-shaders` are one line each for all their entries, with a `behind` count.

A bump that keeps failing, or a pinned URL that dies, raises an alarm of its own:
[pins-check](pins-check.md).

## Parallel, and an unreachable upstream is not a failure

On 05/11/2026 an `upgrade` sat ~4 minutes in `fai-meet-bump` and then died before the lock update:
FAI Meet's host only answers through the FAI VPN, and with the VPN down curl waited out the
kernel's SYN retries, failed, and the `&&` chain cut everything after it. Three fixes came from it:

- **The skeleton wraps `curl`** with `--connect-timeout 5` (and `--max-time 300` for the large
  range and API reads). A connection failure (curl exit 6, 7 or 28) marks the upstream
  UNREACHABLE, and the bump exits 0 keeping the current version with a warning. An HTTP error or
  an implausible answer still fails, since those mean the bump itself broke.
- **The runner starts every bump at once** and prints each buffered output in name order after
  all of them finish; any failure still fails the run. Each bump writes only its own
  `source.json`, so they cannot step on each other. The phase went from the SUM of all upstreams
  to the slowest one: ~1.4 s.
- **FAI Meet left the system** the same day, since its AppImage only downloads through that VPN:
  see [fai-meet](../apps/fai-meet.md).

## Shared conventions

- The repo path comes as an ARGUMENT, never a literal in the script (rule 11).
- `nix` does NOT go into `runtimeInputs`: they use the system's, so as not to drag a second Nix
  into the store with a version possibly diverging from the daemon's.
- They leave the repo DIRTY on purpose. The commit is the user's and atomic, one per package
  (`chore(<name>): <old> -> <new>`), which is what each bump prints.
- A round trip is the test: set `source.json` to an older version and a fake hash, run the bump, and
  the file must come back byte-identical to the committed one. All four passed it on 26/09/2026,
  and stack-wallet on 10/10/2026, starting from the `0` placeholder.

## nxBender's four patches

Not a bump script, but the same "vendored upstream that needs fixing" family, and
[`pkgs/nxbender/package.nix`](../../../pkgs/nxbender/package.nix) points here.

1. **`ssl.wrap_socket` was REMOVED in Python 3.12+**, so the tunnel broke with an
   `AttributeError`. Swapped for the modern API with an unverified context (CERT_NONE), which is
   `wrap_socket`'s original no-args behavior. nxBender validates the server through its own
   fingerprint, not through the certificate chain, so nothing is lost.
2. **pppd 2.5+ has no `nomp` option** (which turned multilink off), so it answers
   `unrecognized option`. Multilink already comes OFF by default on a single link, so the option
   was redundant.
3. **Split tunnel.** FAI pushes a default route (`0.0.0.0/0`) that would throw ALL of the internet
   through the tunnel. The patch filters the `/0` out of `setup_routes`, so only FAI's internal
   subnets go through the VPN and the rest keeps going over the LAN. On teardown `ppp0` goes down
   and the kernel cleans up.
4. **`lcp-echo-failure` from 2 to 6.** Upstream hardcodes an echo every 10 s and gives up after
   2 misses, so about 20 s of packet loss made pppd declare a healthy tunnel dead
   (`No response to 2 echo-requests`, seen on 15/10/2026 after a 226 min session). Six misses
   tolerate about a minute, which is still well inside ssh's own `ServerAlive` window.
