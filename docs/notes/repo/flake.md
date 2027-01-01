# The flake: inputs, overlays and the quality gate

`flake.nix` and `flake/`. Everything here is a decision that cost something to reach, which is why it
is written down rather than left to be re-derived.

## Where each output lives (30/09/2026)

`flake.nix` holds the description, the inputs and the WIRING: one line per output, importing its
implementation from `flake/`. It used to hold all of it, 740 lines with seven responsibilities.

| File                  | What it builds                                                                            |
| --------------------- | ----------------------------------------------------------------------------------------- |
| `flake/overlays.nix`  | the overlays every host gets, in order: unstable, the patched builds, `./pkgs`, `./tools` |
| `flake/hosts.nix`     | `commonModules` and `mkHost`; the hosts themselves are listed in `flake.nix`              |
| `flake/packages.nix`  | `packages.<system>`, the facts, the stats, the Pages bundle, `disko-vm`                   |
| `flake/vm-boot.nix`   | the boot test, a package for the reason in [vm-boot](vm-boot.md)                          |
| `flake/vm-power.nix`  | the t480s's power rule in 6 VMs, in [power](../hardware/power.md)                         |
| `flake/vm-lock.nix`   | the lid, a suspend and idle against the lock, in [lockscreen](../desktop/lockscreen.md)   |
| `flake/vm-ssh.nix`    | the desk's SSH door, by source, in [network](../network/network.md)                       |
| `flake/checks.nix`    | the quality gate: the hooks, `repo-audit`, `checks.packages`                              |
| `flake/dev-shell.nix` | the devShell                                                                              |

Plain `import`s with explicit arguments, and no flake-parts: the split is for reading, and a
framework would add a second way to define an output without removing the first. Proven a pure
move: the host, every package that does not read `self`, the devShell, the formatter and the
configuration of every hook kept their drvPath.

The version strategy these inputs implement is three layers: the stable base, unstable picked per
package, and upstream directly when neither channel has it. The diagram below is where it is
written down, and every section after it is a case of it. How the vendored half of "upstream
directly" keeps itself current is [`version-bumps.md`](version-bumps.md).

```mermaid
flowchart LR
    accTitle: Where a package comes from
    accDescr: The stable nixpkgs release is the base for everything; one hoisted unstable instance is picked per package; upstream flakes, the vendored packages of ./pkgs and the patched builds cover what neither channel does. All of it lands in one system that includes home-manager.

    S["nixpkgs, the stable release<br>the base, for everything by default"]
    U["nixpkgs-unstable, ONE hoisted instance<br>pkgs.unstable.name, picked per package"]
    F["upstream flakes<br>zen-browser · quickshell · browser-previews · ..."]
    V["./pkgs, vendored<br>in neither nixpkgs nor a flake, bumped by vendored-bump"]
    P["patched builds<br>antigravity-ide · claude-code · btop · claude-desktop"]
    SYS["one system<br>NixOS and home-manager, from one drvPath"]

    S --> SYS
    U --> SYS
    F --> SYS
    V --> SYS
    P --> SYS
```

## The inputs

### zen-browser, and the `follows` hazard

Zen is NOT in nixpkgs, so this flake follows the upstream releases. "Always the latest version"
means bumping with `nix flake update zen-browser`.

**IT FOLLOWS THE UNSTABLE BASE**. It said
`follows = "nixpkgs"` (stable) until 15/08/2026, when a `nix flake update` broke the eval outright:

```text
lib.customisation.callPackageWith: Function called without required argument "ffmpeg_9",
did you mean "ffmpeg_4", "ffmpeg_6" or "ffmpeg_7"?
```

Upstream started asking for `ffmpeg_9` in its `package.nix`, and 26.05 stopped at `ffmpeg_7`. 26.11 has
`ffmpeg_9`, so that error is gone; the follows stays because unstable already exists and costs nothing.

**That is the `follows` hazard**: forcing somebody else's flake onto MY pin works right up to the
day they use an attribute that only exists in a newer nixpkgs, and then it fails at EVAL, with a
message that names a package I never wrote.

`nixpkgs-unstable` and not "drop the follows": zen's own lock pins nixpkgs at the exact commit our
unstable input is already at (0e251e24, checked, not assumed), so this keeps the dedup the line
existed for, adds ZERO inputs to the lock, and stops fighting what upstream already expects.
Dropping the follows would pull a THIRD nixpkgs into the closure.

home-manager keeps following ours, because only `packages.<system>.default` is consumed here, never
the hm-module, so that side never gets evaluated.

### The rest, in one line each

| Input                          | Why it exists                                                                                                                                                                                                                                                                                                                                                                                                   |
| ------------------------------ | --------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| `duo-streak-daemon`            | the app lives in ITS OWN repo; here it is only DEPLOY, the commit pinned in the lock and compose building from the store path. `flake = false`, since it is a plain code repo with no Nix outputs. It is PRIVATE, so `git+ssh`: it reuses the SSH key with no token in sops, `nix flake update` runs as the USER who has the key, and the rebuild as root reuses the already-pinned store path with no re-fetch |
| `quickshell`                   | a shell/bar in QML (outfoxxed), NOT in nixpkgs. See [`quickshell.md`](../desktop/quickshell.md)                                                                                                                                                                                                                                                                                                                 |
| `browser-previews`             | nixpkgs only packages Chrome stable; this maintained nix-community flake keeps `google-chrome-dev` fresh                                                                                                                                                                                                                                                                                                        |
| `stylix`                       | APPLIES `my.theme.palette` to every app it has a target for (GTK, kitty, bat, mpv...). The palette stays the owner of the hexes, because the stock base16 Tokyo Night is not folke's. Pinned to `release-26.11`, the same release as the base, since Stylix warns on a mismatch. See [decision 0012](../../decisions/0012-stylix-applies-the-palette.md)                                                        |
| `git-hooks.nix`                | pre-commit managed by Nix, so the lint catches things BEFORE the commit instead of after the push. `cachix/git-hooks.nix` is the current name; the old `pre-commit-hooks.nix` repo redirects                                                                                                                                                                                                                    |
| `llm-agents`                   | numtide's daily-updated AI tooling: Orca and the ACP adapters for Zed. Follows `nixpkgs-unstable`, overlaid on the unstable instance only, its binary cache not trusted. See [orca](../apps/orca.md)                                                                                                                                                                                                            |
| `system24`, `midnight-discord` | Discord's text theme and the CSS base it imports, joined into one file at build time. `flake = false`, plain CSS. See [discord](../apps/discord.md)                                                                                                                                                                                                                                                             |
| `disblock-origin`              | Hides the Nitro ads in Discord, in the same file. A tarball from Codeberg, whose git endpoint times out. See [discord](../apps/discord.md#no-nitro-ads)                                                                                                                                                                                                                                                         |

### claude-desktop

NOT in nixpkgs (issue #366213 was closed; the channel only has claude-code and claude-monitor).
This flake REPACKAGES the OFFICIAL `.deb` Anthropic started publishing on 30/06/2026 (the Linux
beta, its own APT), which is the nixpkgs pattern for a vendored binary (`dpkg-deb` plus
`autoPatchelfHook`), like discord.

Passed over: `k3d3/claude-desktop-linux-flake`, the pioneer, but it reverse engineered the WINDOWS
binary and has been idle since nov/2025; and `heytcass/claude-for-linux`, which extracts from the
macOS DMG and has 6 stars against 77 issues. Upstream CI bumps version and hash on its own, so "the
latest version" is `nix flake update claude-desktop`.

### VS Code, and why a URL must be versioned (retired 06/12/2026)

VS Code came from the OFFICIAL stable tarball, swapped into unstable's recipe, until it left for
[Orca and Zed](../../decisions/0019-orca-and-zed-replace-vs-code.md). The lesson it left stays:
until 05/08/2026 its src was the `/latest/` URL, a POINTER, and the day 1.132.0 shipped the pinned
narHash (1.131.0's) stopped matching, so on a clean machine (CI, a fresh clone, a reinstall) the
flake no longer evaluated. A versioned artifact is immutable; a pointer is not. Every vendored
package since uses a versioned URL ([version-bumps](version-bumps.md)), and the Antigravity IDE
keeps the same src swap over unstable's recipe.

## The unstable instance, and why it is hoisted

ONE instance of the unstable channel, created OUTSIDE the overlay on purpose.

Inside it, the `import` runs once per `pkgs` instance, and an overlay also applies to the SPLICES
(`pkgsi686Linux`, which Steam instantiates because of 32-bit): the day someone touches
`pkgs.pkgsi686Linux.unstable`, the unstable tree would be imported ANOTHER time. Today it is lazy
and costs nothing, and hoisting the import is what keeps it that way. It is also what the community
associates with evaluation OOM (discourse 1517): the cost shows up once the instances add up.

`overlayUnstable` then exposes `pkgs.unstable.<package>` while the whole rest of the system stays on
the stable base. That is what gives the choice per package.

## The package overlays

### antigravity-ide: the tarball SRC over the unstable RECIPE

It swaps only the `src`, keeping the RECIPE from unstable (`buildVscode`, whose logic is gated on
the version), which is the minimal delta; VS Code had the same overlay until 06/12/2026.
`overlayAntigravityIde` calls the package with `import` and NOT `callPackage`, so the result keeps
nixpkgs' own `.override` instead of a fresh one that only knows `pkgs/antigravity-ide/package.nix`'s
arguments ([antigravity-ide](../apps/antigravity-ide.md)).

### claude-code: the same swap, over Anthropic's binary

`overlayClaudeCode` does to `unstable.claude-code` what the one above does to the IDE, because the
channel lags and the client's version decides which models the aliases know
([claude-code](../apps/claude-code.md)).

### llm-agents: an overlay on the UNSTABLE instance

`inputs.llm-agents.overlays.shared-nixpkgs` is passed to the hoisted unstable `import`, not to the
host's overlay list, so its packages build against unstable (the only nixpkgs upstream supports
following) and appear as `pkgs.unstable.llm-agents.<name>`. The input follows `nixpkgs-unstable`, so
the lock gains no nixpkgs of its own ([orca](../apps/orca.md)).

### btop with Intel Xe support: TEMPORARY, with an expiry date

btop 1.4.7 (the one in nixpkgs) ALREADY ships `-DBTOP_GPU=ON`. The gap is neither a build flag nor a
root permission: its Intel backend is i915 and ONLY i915. The Arc B580 is Battlemage, runs on `xe`,
and i915 does not even support that chip. Measured on the 1.4.7 binary: only `i915` and
`intel_i915_info` exist, no reference to `xe`. So `sudo btop` would show nothing either, because
there is no code to read the counter. Upstream issues #1407 (the Xe feature request) and #1073
(this card) are both OPEN.

PR #1457 implements Xe (util through fdinfo with a gtidle/PMU fallback, clock through sysfs,
dedicated VRAM, power through hwmon) and was tested on a B580. Here it runs WITHOUT root.

**Why the whole fork and not `patches = [ (fetchpatch ...) ]`**, which would be the smaller delta:
the PR is against `main`, and the diff does NOT apply on top of tag v1.4.7 (`git apply --check`
fails at `src/linux/btop_collect.cpp:317`). Swapping the `src` is the same pattern as the antigravity-ide
overlay: the nixpkgs recipe, code from somewhere else.

**REMOVE once #1457 merges and the release carrying it reaches the channel**: delete this overlay,
its line in the overlay list and the `btop` in `packages.${system}`. Then `pkgs.btop` goes back to
being the nixpkgs one, Xe included. Rule 16: zero legacy, this must not become furniture.

The `version` follows the nixpkgs convention for an unreleased snapshot
(`-unstable-<commit date>`), because the fork's CMakeLists still says 1.4.7 and calling it plain
"1.4.7" would hide that it is not the release. Since the binary reports 1.4.7 and not that string,
`versionCheckHook` would fail it, hence `doInstallCheck = false`. `changelog` is overridden because
the nixpkgs one is interpolated with the version and would point at a tag that does not exist.

### python 3.14.11's docs: TEMPORARY, review by 15/01/2027

The nightly of 01/01/2027 ([run 53147960647](https://github.com/v1cferr/dotfiles/actions/runs/53147960647))
failed on `python3.14-3.14.11-doc`, and `system-path`, `etc` and `activate` only as its dependents.
CPython 3.14.11 sets `html_search_scorer = "tools/static/search_scorer.js"`, a path relative to
`Doc/`, and nixpkgs runs Sphinx one level up, so the file is not found
([#607229](https://github.com/NixOS/nixpkgs/issues/607229)).

**Why it is built here**: Hydra has no job for it
([#607579](https://github.com/NixOS/nixpkgs/issues/607579)). Measured on 01/01/2027, cache.nixos.org
has the 3.14.10 docs and answers 404 for both 3.14.11 ones, broken and fixed. So the docs seem to
get there only when another job needs them (reasoned, not measured), and the runner builds the rest.

**Who asks for it**: `python3` in `modules/nixos/packages.nix`. NixOS turns `documentation.doc` on by
default, which makes `system-path` link the `doc` output of every system package that has one.

Upstream's fix is one line, a `tools` symlink at the source root, backported to release-26.11 in
[#609762](https://github.com/NixOS/nixpkgs/pull/609762) two commits after the revision the
`nixos-26.11` channel was on (`32495c76`). The overlay sets that same line on `python3.doc` and
nothing else: the interpreter, its packages and every environment built from it keep their hashes.
It only acts on 3.14.11, so the 3.14.10 docs still come from the cache. MEASURED on 01/01/2027: on
`32495c76` it gives the very derivation upstream's fix gives on `247c8cfa` (nixos-26.11-small), so
it turns into a no-op by itself once the channel carries the fix.

**REMOVE once the locked `nixpkgs` has #609762**: delete the overlay, its line in the list and this
section. Rejected: turning `documentation.doc` off, which drops every package's docs to fix one, and
holding `nixpkgs` back, which holds back its security fixes too.

### claude-desktop's keyring

Electron autodetects the secret backend from `XDG_CURRENT_DESKTOP`, "Hyprland" matches no case in
Chromium's os_crypt, it falls back to "basic text", and `safeStorage` then declares itself
unavailable, so the app warns "your sign-in won't be saved" and asks for a login EVERY time.

The SAME bug and the SAME remedy VS Code had, but without `commandLineArgs`, since this is not the
nixpkgs electron, hence a wrapper. Only `claude-desktop` is wrapped: the upstream overlay builds the
`-fhs` variant on top of `final.claude-desktop`, which is the FIXPOINT one, so the FHS variant
inherits this wrap by itself. That is also why `overlayClaudeKeyring` comes AFTER the upstream
overlay in the list: it re-wraps their package.

## Hosts

A host is the COMMON modules (overlay, sops, disko, `./modules/nixos`, home-manager) plus the host's own
FOLDER. A new host means creating `hosts/<host>/` (`default.nix`, `hardware.nix`, `disko.nix`,
`services.nix`) and adding one line to `nixosConfigurations`. home-manager comes in as a module, so one rebuild applies
system and user together.

What belongs to the HOST and not to `./modules/nixos`: hostname, disks, kernel, monitors, stateVersion and
the `my.services` panel. `modules/nixos/` declares the options; the host answers them.

**Devices are picked, not imported for everyone (30/09/2026).** A module that describes ONE device
(`intel-arc-b580.nix`, `arc-b580-rgb.nix`, `mx-master-3s.nix`, `deathadder-v2.nix`) lives in
`modules/nixos/hardware/` but is NOT in its `default.nix`: the host's `hardware.nix` imports it by
path, next to its kernel modules, CPU microcode, extra disks and monitors. modules are what is
available, a host is what is plugged in. A plain import and not a `my.hardware.*.enable` option:
with one host, an option would be an abstraction with no second consumer. Moving the imports
changed only the ORDER of `environment.systemPackages` (the same 249 packages), and the built
`sw/` tree came out identical, path by path.

**THE MODULE LIST IS HOISTED, and that is the part the text above does not show**: the same
`commonModules` feeds the machine and both VM outputs, so the drill and the boot test cannot
evaluate a different system from the one that gets installed.

```mermaid
flowchart TD
    I["inputs<br>nixpkgs · home-manager · sops-nix · disko · zen · quickshell · ..."]
    O["overlays<br>unstable.* · ./pkgs · ./tools · the vendored binaries"]

    I --> C
    O --> C

    C["commonModules<br>hostPlatform · overlays · sops · disko · ./modules/nixos<br>home-manager AS a NixOS module, users.v1cferr = ./modules/home"]

    C -->|"++ hosts/ex-b560m-v5"| H["nixosConfigurations.ex-b560m-v5<br>the machine this runs on"]
    C -->|"++ vm-disko.nix"| D["packages.disko-vm<br>the layout, formatted from scratch and booted"]
    C -->|"++ vm-boot.nix"| V["packages.vm-boot<br>does this config still boot elsewhere"]

    H --> P["packages.x86_64-linux<br>pkgs taken FROM the host, never a fresh import"]
    P --> K["checks.packages<br>the gate builds what the repo ships"]
```

home-manager entering as a MODULE and not as a separate output is what makes one `drvPath` cover
both trees, which is the measurement rule 19 leans on: 35 modules swept and the hash did not move.

`ex-b560m-v5` is the desk: an NVMe Kingston KC3000 on an ASUS EX-B560M-V5, btrfs with
subvolumes ready for impermanence, declarative disk through disko. Since 10/11/2026 there is a
second host, `t480s`, a shared ThinkPad with the same layout inside LUKS
([decision 0018](../../decisions/0018-a-shared-laptop.md)).

**`hostPlatform` instead of nixosSystem's `system` argument.** nixpkgs itself calls that one a
"legacy" output and zeroes it in the flake wrapper: «Allow system to be set modularly in
nixpkgs.system. We set it to null, to remove the "legacy" entrypoint's non-hermetic default.» Its
default is `builtins.currentSystem`, which is IMPURE; declaring it as a module option is the
hermetic way, and a cross-compiled host would only override it there.

## `packages.<system>`

What THIS repo packages or re-wraps, exposed piece by piece, so `nix build .#nxbender` works. They
used to exist only inside the overlay, which made them unbuildable in isolation: there was no way to
test a patch without going through a whole rebuild.

`pkgs` comes from the HOST ITSELF and not from a fresh `import nixpkgs`, for two reasons: it is the
SAME object the system installs, so the check below cannot diverge from what the machine receives
(rule 14), and it does not add a second nixpkgs instantiation to the evaluation.

### `system-facts`: the evaluated state, for a reader who cannot evaluate

`nix build .#system-facts` writes a 2.6 KB JSON of what the configuration RESOLVED to:
hostname, both stateVersions, kernel, the `my.services` panel, the ingress map, filesystems by
type, the open ports, the declared secret NAMES, the monitors and every input's pinned revision.

**Why it exists**: Nix is a language, so the final state is not always greppable. Rule 16 records
the day that bit, when a `grep` over the `.nix` tree returned zero for secrets that had been
declared the whole time through a JSON the module walked with `mapAttrs`. A reader who only reads
source, human or agent, reaches a wrong conclusion exactly the same way, and the answer is not to
read harder, it is to hand over the evaluated result as well.

**It is a package and not a committed file**, deliberately. `checks.packages` builds it, so an
attribute path that stops existing fails the gate instead of leaving a stale artifact behind, and
nothing in the repo can drift from it because nothing holds a copy. A committed mirror would only
pay off for the one case the command cannot serve, a machine that no longer evaluates, which is
disaster recovery, and that is a separate decision with the public-repo question attached to it.

**NAMES and never a VALUE** for the secrets (rule 12), and `auth` is dropped from the ingress map
on the same reasoning: it names the variables that hold the password hashes, and a facts file
that lists them tells an attacker where to look for nothing.

## `nix fmt`

Without this output, nixfmt would exist ONLY inside an editor (through nixd), and "the repo
style" would depend on which editor someone opened. Declaring it makes the standard verifiable from
outside the editor, which is what a CI uses. nixfmt is the OFFICIAL formatter since RFC 166, the
same one nixpkgs adopted, so this is aligning with upstream, not picking a taste.

**`nixfmt-tree` and NOT bare `nixfmt`**, and both reasons came from a real mistake (03/08):

1. `nix fmt` with no path passes no argument, and bare nixfmt falls back to the STDIN invocation
   (the deprecated one) with an empty stdin, so "unexpected end of input".
2. `nix fmt .` makes bare nixfmt walk the WHOLE tree, including the `./result` symlink of a
   `nixos-rebuild build`. It walked into `/nix/store` and died with
   `openTempFileWithDefaultPermissions: permission denied (Read-only file system)` trying to format
   a `.nix` inside bitwarden's `node_modules`.

The wrapper (treefmt) fixes both: it works with no argument and respects the `.gitignore`, so it
never leaves what is versioned. nixfmt's own warning recommends exactly it.

## The quality gate: ONE definition, THREE consumers

Both `nix flake check` and the pre-commit hook are born from `checks`. They used to be three
hand-made derivations linting exactly what the hooks were going to lint: two definitions of the same
rule, which is the recipe for rule 14's silent drift, where the gate passes, the hook fails, and
nobody understands why. git-hooks.nix collapses the two.

The CI (`.github/workflows/nix.yml`) became the THIRD consumer on 04/08/2026: it runs
`nix flake check` with `--override-input duo-streak-daemon path:./tools/ci/stub-duo`, the stub avoiding
the need for a deploy key for the private input. So touching the hooks changes the CI by itself;
there is no second list of linters in the workflow.

```mermaid
flowchart TD
    accTitle: The quality gate, from an edit to the weekly canary
    accDescr: One definition in flake/checks.nix feeds the pre-commit hook on this machine and nix flake check in the CI on every push; the commit message is checked only locally; the docs workflow builds and publishes the site; the canary runs every Monday against every input at its head and pushes to ntfy on failure.

    DEF["checks, in flake/checks.nix<br>ONE definition"]

    subgraph local["On this machine"]
        E["edit"] --> PC["pre-commit<br>every hook, the nav gate included"]
        PC --> CM["commit-msg<br>convco · prose-style"]
    end

    subgraph push["On every push to nixos"]
        CI["nix.yml<br>nix flake check, private input stubbed<br>+ checks.packages"]
        DOCS["docs.yml<br>nix build .#pages, then GitHub Pages"]
    end

    subgraph weekly["Every Monday"]
        CAN["canary.yml<br>every input at its head<br>links · secrets · advisories · exposure · exceptions · rulesets"]
        CAN -->|on failure| NTFY["ntfy push"]
    end

    DEF --> PC
    DEF --> CI
    CM --> CI
    CM --> DOCS
    CI ~~~ CAN
```

**`nixfmt`, and it was `nixfmt-rfc-style` until 18/08/2026.** The hook set used to point the name
`nixfmt` at the CLASSIC formatter, so asking for it would have reformatted the whole repo in the old
style, and the alias was the only safe name. The condition this note set for going back was "once
the git-hooks.nix hook set follows", and the lock bump of 18/08 is where it did: both hook names now
resolve to the SAME derivation AND the same entry (nixfmt-1.4.0, compared by evaluating
`checks.<system>.pre-commit.config.hooks.<name>.entry` for each), and `nixfmt --check` over every
tracked `.nix` passes, so the switch reformats nothing. What outlived the distinction is the
`evaluation warning` the old alias prints on EVERY eval, including the rebuild; that is what the
rename removes.

**The shellcheck hook covers every shell file, wherever it lives.** Rule 7 says the logic lives in the build, and
`sync-secrets.sh` already gets shellcheck for free by coming from a `writeShellApplication`.
`owfetch.sh` does NOT, because it runs in ash on OpenWrt, not here, so no derivation wraps it.
Without this hook, the only `.sh` in the repo that runs on SOMEONE ELSE'S machine would be the only
one with no verification.

**The markdownlint hook has its ENTRY overridden, so the ruleset keeps ONE owner (23/08/2026).**
The built-in hook builds a config out of its own `settings.configuration` and passes
`-c <that generated json>`, which would give the rules two owners (rule 14): the
`.config/markdownlint.jsonc` the editor reads and a Nix attrset nobody ever opens. Reading the file back
with `fromJSON (readFile ./.markdownlint.jsonc)` is not a way out either, because the file is JSONC
and a `//` comment breaks `fromJSON`. Overriding the entry to `--config .config/markdownlint.jsonc` keeps
the single file, and the hook runs with cwd at the root, the same reason statix finds
`./statix.toml`.

MEASURED before enabling it: `markdownlint` over the 73 tracked `.md` returned 0 findings, so this
comes in as a REGRESSION GUARD and not as a cleanup. Until then the `.config/markdownlint.jsonc` was
config with no executable owner: the editor obeyed it, and nothing checked the CI or a commit made
from another machine. 73 `.md` are the most valuable thing in this repo and they were the least
verified part of it.

**Tables are ALIGNED, on every repo of the machine (08/11/2026).** MD060 `table-column-style:
aligned` and MD055 `leading_and_trailing` live in `.config/markdownlint-global.jsonc`, the one owner
of the rules every repo shares. This repo's `.config/markdownlint.jsonc` reaches them through
`extends` (resolved next to the file, so the hook entry did not change), and home-manager
(`modules/home/shell/markdownlint.nix`, an editor-agnostic module since 06/12/2026) links the
same file to `~/.markdownlintrc` (markdownlint-cli reads it as a base in any directory) and
`~/.markdownlint.jsonc` (markdownlint-cli2 and the editor integrations walking up
from anything under home). A repo's own config file still wins over the home one, so each existing
repo got the 2 rules committed in its own config: that is what holds in its CI and on a clone.
MEASURED before enabling: 3891 MD060 findings in 105 `.md`, MD055 already clean. Neither
markdownlint-cli nor markdownlint-cli2 can fix MD060 (the rule has no `fixInfo`), so the backlog was
aligned by a throwaway script and only the diff was committed. From now on the hook only FAILS; in
Zed the `markdownlint` extension reports it, and the table is aligned by hand.

**`pre-commit-hook-ensure-sops`, and its `files` had to be narrowed (23/08/2026).** Rule 12 says
the repo never holds a credential, and `sops.validateSopsFiles` already fails at eval on "declared
and absent". What neither of them catches is the opposite accident, the loud one: a `secrets.yaml`
staged in PLAINTEXT after a `sops -d` left the decrypted file behind. This hook opens the file and
fails when the values are not encrypted, which is the only check here that would run BEFORE the
leak instead of after it.

The hook's default is `files = "^secrets"`, and MEASURED against this repo it fails: it flags
`secrets/bitwarden-secrets.json`, which is the INDEX of names and carries no value, so it is
plaintext BY DESIGN (see [`secrets.md`](secrets.md)). Narrowing to `^secrets/.*\.yaml$` is what
keeps the check honest, and `secrets/.sops.yaml` is EXCLUDED from it for the same reason: it
holds the recipients, not a secret.

**The Lua and the loose Python stopped being the uncovered corner (23/08/2026).** Before this the
gate covered `.nix`, `.sh`, `.md` and the workflow, and 36 files had no checker of their own.

`lua-ls` is the LSP itself in `--check` mode over the 8 Hyprland `.lua`, and it reads
`settings.configuration = fromJSON (readFile ./.luarc.json)`, so the editor and the hook share ONE
file. That is the ending markdownlint could not have: `.config/luarc.json` is plain JSON, while
`.config/markdownlint.jsonc` has `//` comments that break `fromJSON`. MEASURED before enabling it:
"Diagnosis completed, no problems found" on all 8. The hook has `files = "\\.lua$"`, so a commit
that touches no Lua does not pay for it.

`ruff` covers the loose `.py` files that remain (rule 24 lists them in
[languages](languages.md)); the Python inside `pkgs/*.nix` already gets flake8 at build time
through `writers`. `router-sync.py`, the one that wrote to the repo from the router, became shell on
22/10/2026. The
entry is overridden to plain `check`, dropping the hook's default `--fix`: nixfmt rewriting layout
is one thing, a linter rewriting Python at commit time is another. MEASURED: "All checks passed!".

**`convco` checks the commit GRAMMAR, and it is the first hook that the gate cannot run
(23/08/2026).** Rule 17 requires conventional commits (`feat|fix|docs|chore(scope): subject`), and
until now that was memory: the message is written after the last hook has already passed. `convco`
runs at the `commit-msg` stage, and git-hooks' installer arms `.git/hooks/commit-msg` on its own,
because it installs one hook file per stage the config actually uses.

MEASURED before enabling it: `convco check HEAD~40..HEAD` returns "no errors in 40 commits", so it
comes in as a regression guard here too.

THE LIMIT, and it is honest to write it down: `nix flake check` runs `pre-commit run --all-files`,
which only runs `pre-commit`-stage hooks. There is no message inside that sandbox, so this one is
enforced on THIS machine, at commit time, and not by the CI. Checking the grammar of what was
already pushed would take a separate job running `convco check` over the pushed range.

**`data-syntax`: the 14 `.json`/`.jsonc`/`.toml` nobody was checking (29/08/2026).** Found by
auditing the gate's coverage BY EXTENSION instead of trusting that it was complete: `.nix`, `.md`,
`.qml`, `.lua`, `.sh`, `.py` and the workflow YAML each had a hook, and the data files had none.
That is the worst class of gap here, because of WHO reads those files. Nix parses two of them
(`.config/luarc.json` through `fromJSON`, and the secrets index that `modules/nixos/core/secrets.nix` walks), so
those fail loudly at eval. The other twelve are read by a TOOL at runtime, and a tool answers a
broken config by falling back to its defaults and saying nothing: an MCP server that does not
appear, a keybinding that does not exist, a linter running its own ruleset instead of mine.

THE DIALECT IS THE WHOLE DESIGN, and getting it wrong in either direction makes the check useless.
The VS Code family DOCUMENTS comments in `.vscode/settings.json` (read by the Antigravity IDE),
so parsing it strictly would fail on a correct file and the hook would be turned off within a day. Parsing
everything laxly would accept a comment in `.mcp.json`, which its reader rejects. So the checker
parses each file in the dialect its CONSUMER accepts: JSONC for the `.vscode` path, oxlint's config
and any `.jsonc`, strict JSON for the rest, TOML for TOML. Since 22/10/2026 it is shell (rule 24):
`jq` for strict JSON (exactly ONE value per file, since `jq empty` alone accepts `{}{}`), `biome`
as a JSONC parser only (one rule enabled, so a parse error is the only other way to fail, and a
duplicate key now fails too, which json5 let through), and `taplo lint --no-schema` for TOML. The
same 36 files parse under both versions, measured before the swap.

MEASURED both ways before committing, because a check that cannot fail is not a check: the 14 files
in the tree parse; a truncated `.json` and an unterminated `.toml` both exit 1 with the parser's own
message; a `//` comment fails in a strict file and passes in `.vscode/settings.json`.

### `checks.packages`: building what the gate did not cover (04/08/2026)

`nix flake check` builds what is in `checks` («the derivations specified by the flake's checks output
can be built successfully»), but of `nixosConfigurations` it only requires that the toplevel «must be
derivations»: it EVALUATES the host and stops there. Measured before this line, the check printed
"running 1 flake checks..." and the only thing built was pre-commit.

The difference matters because what is fragile here is not evaluation, it is PACKAGING: nxbender's
4 patches, antigravity-ide's recipe over a newer tarball and the `wrapProgram` over claude-desktop's `.deb` are assumptions
about someone else's tree. None of them breaks at eval, they break at BUILD, AFTER a
`nix flake update`. And `upgrade` is `update && nh os switch`, so the breakage landed in the middle
of the switch.

`linkFarm` and not `symlinkJoin`: a farm does not merge directories, so two packages with the same
`bin/` do not collide. The derivation is disposable; the value is the build.

**DELIBERATELY not `system.build.toplevel`**: building the whole system on the GitHub runner would
drag in quickshell (Qt/C++). Only the packages this repo controls come in, which is where the
patches can rot.

**`curseforge` stays OUT, the only exception**: its src is a POINTER URL
(`curseforge-latest-linux.AppImage`, since upstream publishes no versioned URL), so on every
release of theirs the pinned hash stops matching and the check would go RED for something that is
not in this repo. Same pain as VS Code's `/latest/`, except there is no fixed URL to pick: the
remedy is `curseforge-bump`, which runs on `update` and DOES enter the check (inside
`vendored-bump`), because its shellcheck is stable. Testing the packaging is
`nix build .#curseforge`, by hand.

### Zero evaluation warnings: `abort-on-warn` (29/09/2026)

Rule 21, enforced. Both the gate and the canary run `nix flake check --option abort-on-warn true`,
which turns every `evaluation warning:` into an error. That covers `lib.warn`, the NixOS
`warnings` list and every `mkRenamedOptionModule`, which is the path nixpkgs and home-manager use
to deprecate an option: it WARNS for a release and only then becomes an error.

The two placements answer different questions:

- **The gate** (pinned lock) keeps a warning from entering through a commit of mine.
- **The canary** (every input at its head) turns an upstream deprecation into a red Monday, a
  release before it would break a `rebuild`. That is the early notice the plain canary could not
  give, since a warning is green.

MEASURED before the switch: the host evaluated with ZERO warnings, so the gate went in with nothing
to clean up, and `all checks passed` with the flag in 1m38s locally. The proof in the other
direction used a sentinel `warnings = [ "SENTINEL" ];` in the host: the toplevel `drvPath` exited 0
without the flag and 1 with it, and the sentinel was reverted.

**Why the flag lives in the workflow and not in `nix.settings`**: on the machine it would make any
warning block `rebuild`, including the day a rebuild IS the fix. The local form of the gate is the
same command: `nix flake check --option abort-on-warn true`.

## The devShell

It exists for a CONCRETE reason, not for completeness: entering it is what INSTALLS the hook into
`.git/hooks/pre-commit`, through git-hooks' `shellHook`. Without it, "we have pre-commit" would be a
lie, because the hook file would never appear. With direnv, a `cd` into the repo already enters
here, so the hook installs itself in any fresh clone.

`enabledPackages` brings statix, deadnix and nixfmt at the version the hooks use, so running them by
hand inside the shell is identical to what the hook will run.

**A NEW hook does not exist locally until the shellHook runs AGAIN**, measured on 23/08/2026 while
adding these ones. The installer compares before writing (see [`.envrc`'s
comment](../../../.envrc)), so a `git commit` from a shell whose direnv had not reloaded yet ran the
OLD `.pre-commit-config.yaml`, and a message the new commit-msg hook refuses went in on the first
try. `nix develop --command true` forces the reinstall, and `git reset --soft HEAD~1` is the way
back. Worth knowing because it looks like the hook does not work, when the hook is simply not
installed yet.

**`mkShellNoCC` and NOT `mkShell`**: nothing here compiles C, they are Nix linters and the LSP.
`mkShell` drags in the stdenv with the cc/binutils wrapper, and the VISIBLE effect is direnv dumping
a paragraph of `export +AR +AS +CC +CXX +LD +NM +OBJCOPY +RANLIB +NIX_CFLAGS_COMPILE
+NIX_HARDENING_ENABLE ...` on every `cd` into the repo. Without the CC that shortens to what
matters, and the shell is lighter to build.

## The CI, and the private input

`.github/workflows/nix.yml` runs EXACTLY the local gate on every push.

**Why it exists**: the flake's gate only runs when somebody TYPES `nix flake check`. A standard that
depends on remembering is an intention, not a standard, and the intention is the first thing to
evaporate in a rushed rebuild in 2027.

**Why it is a real `nix flake check` today (04/08/2026)**: this flake has a PRIVATE input,
`ssh://git@github.com/v1cferr/duo-streak-daemon.git`, and Nix fetches ALL the inputs in the lock
when evaluating, not only the ones the requested output uses. That is why the CI used to run
statix/deadnix/nixfmt straight from nixpkgs: the LOCAL flake was never evaluated and no credential
entered the game.

The way out is `--override-input`, which swaps the input BEFORE the fetch for an EMPTY directory
versioned in `tools/ci/stub-duo`. No deploy key, no secret in Actions, and the flake evaluates in full.
Verified on 04/08/2026: "checking NixOS configuration 'nixosConfigurations.nixos-kingston'" plus
"all checks passed!". Why empty is enough is in `tools/ci/stub-duo/.gitkeep`.

**What that bought**, and they were two real holes:

1. The CI did not verify that `nixosConfigurations.nixos-kingston` EVALUATES, so a module error
   passed green and only showed up on the `rebuild`. Now it fails there. (EVALUATING IS NOT
   BUILDING, which is why `checks.packages` exists.)
2. The three `nix run` invocations were a THIRD definition of the same rule `flake.nix` and the
   pre-commit hook already defined: rule 14's silent drift waiting to happen. Now touching the
   hooks changes the CI automatically, and the `env NIXPKGS` that existed only to pin the linters'
   version goes away too, since they come from `flake.lock`, identical to the local ones by
   construction.

**The cost, accepted**: `flake check` fetches ALL the inputs (~1.43 GiB across 19) and evaluates the
whole config, so the CI went from seconds to minutes. The trade is machine time for coverage and a
single definition. If it ever gets annoying, the way back is this file in the history, not undoing
`tools/ci/stub-duo`, which is useful anyway for running `flake check` in any clone without the private
key.

### The store cache, and why the canary does NOT get one (23/08/2026)

`nix-community/cache-nix-action@v7` in the gate workflow, keyed on `flake.lock`. Before it every
push refetched the ~1.43 GiB of inputs and recompiled the btop fork; with an unchanged lock the run
restores `/nix` instead.

**`nix-community` and NOT `magic-nix-cache`**, which is the obvious alternative: that one is
Determinate's and pulls toward FlakeHub Cache, the same vendor objection recorded below for the
installer. This one uses GitHub's own cache, so there is no account and no third party.

THE CAVEATS, and they are the entire configuration:

- **10 GB per REPOSITORY**, evicted LRU and shared with every other cache the repo has. So
  `gc-max-store-size-linux: 5G` collects the store down before saving, leaving room for one older
  entry.
- **`purge-created: 604800` with `purge-primary-key: never`** drops entries older than a week, and
  never the one this run just wrote.
- **The key is `hashFiles('flake.lock')`**, so a lock bump is a deliberate MISS, and
  `restore-prefixes-first-match` then falls back to the newest older entry instead of to nothing.

**The canary deliberately has NO cache.** Its whole job is to resolve every input at HEAD, so its
store paths differ every week: the hit rate would be near zero and its saves would evict the gate's
cache, which is the one that pays. A cold canary is also the honest one.

Next to it, `.github/dependabot.yml` closes the cost the hash pinning accepted: weekly, actions
only, grouped into ONE pull request, with `commit-message.prefix: chore(ci)` so the bump satisfies
rule 17's conventional commit.

### The canary: the question the gate cannot ask (23/08/2026)

`.github/workflows/canary.yml`, weekly, and it exists because **its answer changes with no commit of
mine**. The gate asks "is this tree correct". The canary asks "is the WORLD still compatible with
this tree", which is the question that decides whether a config written in 2026 still rebuilds in
2028.

```text
nix flake check -L --keep-going \
  --recreate-lock-file --no-write-lock-file \
  --override-input duo-streak-daemon path:./tools/ci/stub-duo
```

`--recreate-lock-file` resolves EVERY input at its branch head, `--no-write-lock-file` leaves the
committed pin untouched, and the stub keeps the private input out of it. A failure means "the next
`update` would break you", and nothing here measures the AGE of a pin, which is exactly the
objection recorded below against `flake-checker`: that one fights a release pin on purpose, and this
one does not care how old the pin is.

MEASURED the day it was written, locally with a warm store: 1m41s, and `all checks passed` against
the heads of `nixos-26.05`, `nixos-unstable` and `release-26.05` (the branches pinned at the time;
it always follows whatever `flake.nix` pins). In the CI the store is cold, so it
fetches the ~1.43 GiB of inputs first and takes minutes. That cost is why it is weekly and why it is
a SEPARATE workflow from the gate: nothing gates on it, so a red canary is information and not a
blocked push. What raises the alarm is the third job, below.

The second job runs the `manual`-stage lychee hook, the external half of the link checking:
[`link-checker.md`](link-checker.md) has the measurement that keeps it out of the gate. The two jobs
are independent on purpose, so a rotten link cannot hide a broken input.

The `exceptions` job (29/09/2026) is rule 22's clock: `dead-config --expired` fails when an entry
of its `ALLOWED` list is past its review date. It is here for the same reason as the rest of the
file, a date is an answer that changes with no commit: [`dead-config.md`](dead-config.md).

#### The ntfy job: an alarm that is not an email (30/08/2026)

The original alarm was GitHub emailing the owner when a scheduled run fails, and that is the weakest
part of the whole arrangement: this workflow runs on a Monday morning and asks a question nobody is
sitting there waiting for, so an email is read whenever the inbox is read. A warning about the
FUTURE that arrives a week late has become a surprise in the present, which is the one thing the
canary exists to prevent.

So a third job pushes to ntfy, the same path the machine already uses
([`ntfy.nix`](../../../modules/home/shell/ntfy.nix)). It runs `if: failure()` and depends on both jobs, and
the message is WHICH one died, because the two mean opposite things: `inputs` is "the next `update`
would break the config" and `links` is "a pointer in `docs/` rotted". Priority 4 on purpose, since
at 3 the phone stays quiet and a quiet alert is the email problem again with more steps. The run URL
goes in `click`, so the notification opens the log.

**Why it does NOT reuse the repo's own `notify` command**, which would be the rule 14 answer: that
script reads the topic from `/run/secrets/ntfy_topic`, which does not exist on a runner, and
installing Nix in a job that otherwise sends one `curl` costs a minute of runner time for nothing.
What is duplicated is three lines of JSON, not a ruleset.

**The topic is the password**, and on the machine it comes from sops. A runner cannot read that, so
it is a REPO SECRET (`NTFY_TOPIC`), and the job is inert without it: no topic sends nothing, says so
in the log and exits 0. Failing the job because a notification did not go out would put a second red
mark on a run that is already red, and the second one would mean something else entirely.

The job carries `permissions: {}` because it reads and writes nothing, and every value reaches the
script through `env` instead of a `${{ }}` inside `run`, which is the template injection zizmor
reports. MEASURED before the commit: the block scalar yields the two-line message unindented, the
no-topic path exits 0, and the payload is the expected JSON.

### Two community tools looked at and REJECTED (16/08/2026)

**`DeterminateSystems/flake-checker-action`** is what the community reaches for to catch input
drift, and it loses here on two counts. It defaults to `send-statistics: true`, which contradicts
the no-vendor decision recorded just below for the installer; and its headline check is "the root
Nixpkgs input has been updated within the last 30 days", which fights a RELEASE PIN on purpose,
since only backports land in a release branch (`nixos-26.11` today) and the age of the pin is not a defect. `check-outdated`
can be turned off, but a checker running with its main check disabled is not worth an action.

**An input-age check of our own** was prototyped and dropped for a subtler reason, worth writing
down because it looks correct: `lastModified` in `flake.lock` is the UPSTREAM commit date, not the
date we last fetched. `disko` measured 66 days old with `nix flake update` freshly run, purely
because disko has not had a commit in 66 days. Measuring OUR staleness would mean measuring the
lock file's git mtime, which is a much weaker signal than it looks. See
[`dead-config.md`](dead-config.md) for the other checks that were prototyped and refused.

**`cachix/install-nix-action` and NOT `DeterminateSystems/nix-installer-action`**: the second is
faster and brings a cache for free, but it installs the Determinate Nix distribution (its support
for upstream Nix ended on 01/01/2026) and pulls toward FlakeHub Cache. For a personal repo that has
to last until 2032+, upstream Nix with no vendor is the safer bet, and switching later is 1 line.

The `concurrency` block cancels the previous run of the same ref, because three commits in a row
would otherwise queue three CIs when only the last one matters.

### The workflow is linted too, and the token is read-only (23/08/2026)

`actionlint` and `zizmor` came into the hooks, so the workflow gets what the `.nix` tree already
had: the first checks the YAML and the `${{ }}` expressions, the second audits it for the known
GitHub Actions traps. The workflow was the only executable file in the repo with no checker, which
is the same hole `owfetch.sh` had before the shellcheck hook.

What zizmor found on the first run, all three fixed in the same commit:

- **`unpinned-uses` (high, twice)**: `actions/checkout@v7` and `install-nix-action@v31` are TAGS,
  and a tag is a pointer the author can move under me. This is rule 13's "no fetch without a hash"
  applied to the CI, and the same class of trap as VS Code's `/latest/` above. Both are pinned by
  commit hash now, with the tag kept in a trailing comment so the file still reads. THE COST,
  accepted: a hash does not follow a security release of the action, so the bump is manual until a
  dependabot config lands (it is in [`../../ideas.md`](../../ideas.md)).
- **`excessive-permissions` (medium)**: with no `permissions:` block the job inherits the default
  write scope for the token. It clones and checks, so `contents: read` is the whole need.
- **`artipacked` (low)**: `checkout` leaves the token in `.git/config` for every later step to
  read. Nothing after it talks to GitHub, so `persist-credentials: false`.

Verified after the change: actionlint clean, and zizmor "No findings to report".

### Plan B: a deploy key, if the empty stub ever does NOT do

Only necessary if a module starts READING content from the private repo at EVALUATION time; today
`modules/nixos/services/duo.nix` only uses the input as a Docker build context. On that day the stub would
need the file being read, and if that becomes impractical:

1. Generate a key pair just for this: `ssh-keygen -t ed25519 -f ci_key -N ""`
2. The public one goes to the duo-streak-daemon repo, Settings > Deploy keys, read only.
3. The private one goes to the dotfiles repo, Settings > Secrets > Actions > `SSH_PRIVATE_KEY`.
4. Add `webfactory/ssh-agent@v0.9.0` before the check and drop the `--override-input`.

A DEDICATED key, never your personal one: a deploy key leaves the repo with one click, while a
compromised personal key is your whole GitHub.

## statix: the two lints turned off, and why

`.config/statix.toml`. THE MEASUREMENT that motivated the file (03/08/2026, 79 files): 77 findings, of which
63 were `W20 repeated_keys` (82% of everything), 10 were `W10 empty_pattern` and 4 were
`W4 manual_inherit_from`.

The 4 W4s were FIXED, becoming `inherit (x) a b;`. The other two are turned off, not for being
annoying but for being WRONG for a repo of NixOS modules. **A lint we ignore in practice is worse
than a lint turned off**: it trains the eye to skip over the whole output, the real finding
included.

**`repeated_keys`** wants `services.openssh = {…}` and `services.fail2ban = {…}` to become a single
`services = { … }`. Refused for three reasons:

1. THE DOTTED PATH IS NIXOS' IDIOM. All of nixpkgs and every doc write `services.foo.enable = true`.
   Following it would leave this repo diverging from the ecosystem, the opposite of what "best
   practices" means.
2. IT MAKES THE DIFF WORSE. With top-level attributes, adding or removing a service is an isolated
   hunk. Nested, every change touches the structure around it and the diff grows with nothing else
   having changed.
3. IT MAKES READING THIS REPO WORSE. Nesting everything under one key would push comment and value
   to 3-4 levels of indentation, and `modules/nixos/network/network.nix` would become a giant ~100-line
   attrset.

It is a TASTE lint with a defensible side (grouping what belongs to the same domain), but the repo's
taste is nixpkgs' taste, and it is declared here instead of being ignored in silence on every run.

**`empty_pattern`** wants `_:` instead of `{ ... }:` when a module uses no argument. Refused because
`{ ... }:` is the NixOS MODULE SIGNATURE: whoever opens the file sees right away that it receives
the module args and happens to use none. `_:` only says "it receives something and ignores it". And
when `pkgs` is needed, the edit is `{ ... }:` to `{ pkgs, ... }:`, smaller than rebuilding from
`_:`. This is the weaker of the two arguments; if I ever prefer `_:`, it is just removing it here
and running `statix fix`.
