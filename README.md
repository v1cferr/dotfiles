<!-- markdownlint-disable-next-line MD041 -->
![A commit goes through the hooks and the gate to a build and an atomic switch, while a weekly canary tests the world against the pinned lock](.github/assets/flow.svg)

<p>
  <a href="https://github.com/v1cferr/dotfiles/actions/workflows/nix.yml"><img alt="gate" src="https://github.com/v1cferr/dotfiles/actions/workflows/nix.yml/badge.svg?branch=main"></a>
  <a href="https://github.com/v1cferr/dotfiles/actions/workflows/canary.yml"><img alt="canary" src="https://github.com/v1cferr/dotfiles/actions/workflows/canary.yml/badge.svg?branch=main"></a>
  <a href="https://scorecard.dev/viewer/?uri=github.com/v1cferr/dotfiles"><img alt="OpenSSF Scorecard" src="https://api.scorecard.dev/projects/github.com/v1cferr/dotfiles/badge"></a>
  <a href="https://www.bestpractices.dev/projects/15115"><img alt="OpenSSF Best Practices" src="https://www.bestpractices.dev/projects/15115/badge"></a>
  <br>
  <img alt="nixos" src="https://dotfiles.v1cferr.dev/stats/nixos.svg">
  <a href="docs/notes/repo/release-lifecycle.md"><img alt="supported until" src="https://dotfiles.v1cferr.dev/stats/support.svg"></a>
  <img alt="lines of code" src="https://dotfiles.v1cferr.dev/stats/loc.svg">
  <a href="docs/rules.md"><img alt="rules" src="https://dotfiles.v1cferr.dev/stats/rules.svg"></a>
  <img alt="gate hooks" src="https://dotfiles.v1cferr.dev/stats/hooks.svg">
  <a href="https://dotfiles.v1cferr.dev/"><img alt="docs" src="https://dotfiles.v1cferr.dev/stats/docs.svg"></a>
  <img alt="updated" src="https://dotfiles.v1cferr.dev/stats/updated.svg">
  <a href="#license"><img alt="license" src="https://dotfiles.v1cferr.dev/stats/license.svg"></a>
</p>

```nix
{ ... }:

{
  dotfiles = {
    what    = "my whole machine, declared: NixOS + home-manager in one flake";
    host    = "ex-b560m-v5";
    base    = "nixos-26.11";       # plus `pkgs.unstable.*`, per package
    rebuild = "one command applies the system AND my user";
    until   = 2032;                # the design goal, not a guess
  };

  quality = {
    gate       = "nix flake check";  # one definition: at the commit, locally and in the CI
    warnings   = 0;                  # an evaluation warning fails like an error (rule 21)
    canary     = "every Monday";     # the world vs. this lock, before an `update` finds out
    exceptions = "a reason AND a review date";  # rule 22
  };

  hardware = {
    cpu  = "Intel i5-11400";
    gpu  = "Intel Arc B580";                    # open xe driver, Mesa, no CUDA
    disk = "Kingston KC3000, btrfs subvolumes";
    boot = "Limine, dualboot with Windows 11, Secure Boot with my own keys";
  };

  desktop = [ "Hyprland (Lua config)" "Quickshell bar" "PipeWire" "TokyoNight, one palette" ];

  meta.docs = "https://dotfiles.v1cferr.dev";  # the WHY of every module lives there
}
```

<a href="https://dotfiles.v1cferr.dev/stats/stats.json"><img alt="The repo measured at build: lines of code, languages, nix files, rules, gate hooks and doc pages, with the share of each language" src="https://dotfiles.v1cferr.dev/stats/card.svg"></a>

The numbers above are counted from the source of the commit that published them, at BUILD,
by [`tools/repo-stats`](tools/repo-stats/package.nix): the same commit always shows the same
stats, no bot commits to keep them fresh, and nothing drawn by a third party. How, and why:
[notes/repo/readme.md](docs/notes/repo/readme.md).

## Day-to-day use

Defined in [`modules/home/shell/zsh.nix`](modules/home/shell/zsh.nix):

```bash
rebuild   # nh os switch <flake> && hyprctl reload
update    # every vendored bump + nix flake update, ahead of the nightly
upgrade   # git pull of what the nightly CI validated + rebuild, mostly from the binary cache
gc        # sudo nix-collect-garbage -d, drops old generations (no rollback after it)
```

`update` does more than bump `flake.lock`: `vendored-bump` runs the bump of every vendored binary
(CurseForge, codex, the Antigravity CLI and IDE, and the rest of `pkgs/`), and the lock moves the
fast-moving agent tools (Orca, the ACP adapters) through the `llm-agents` input. It runs as my user and not root, because that is who holds the SSH key for the
private inputs.

With no `#host`, `nixos-rebuild` matches the current `hostname` against `nixosConfigurations`. For
a specific host: `sudo nixos-rebuild switch --flake .#<host>`.

## Architecture

One flake, two hosts: the desk (`ex-b560m-v5`) and a shared laptop (`t480s`). A host picks from
`modules/nixos/` (shared, machine-agnostic) and imports the roles only it plays, home-manager enters
as a NixOS module, so a single `rebuild` applies both halves, and `pkgs/` is overlaid on top.

<details>
<summary><b>How the pieces connect</b></summary>

```mermaid
flowchart LR
  lock[flake.lock<br/>the pinned universe] --> flake[flake.nix]
  flake --> host[hosts/ex-b560m-v5<br/>disks, monitors, my.services]
  host --> system[modules/nixos/<br/>core, hardware, network,<br/>desktop, gaming, services]
  system -->|home-manager module| home[modules/home/<br/>shell, desktop, apps,<br/>network, services]
  pkgs[pkgs/<br/>vendored + patched] -.->|overlay| system
  pkgs -.->|overlay| home
  secrets[secrets/<br/>sops + age] -.->|/run/secrets at runtime| system
  flake --> checks[checks<br/>hooks, repo-audit, packages]
  tools[tools/<br/>checkers, metrics, stats] -.-> checks
  docs[docs/] --> pages[pages<br/>site + stats]
  flake --> pages
```

</details>

<details>
<summary><b>What runs where</b></summary>

| When         | What                                                                                                                                                                            | Fails the run?    |
| ------------ | ------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- | ----------------- |
| every commit | the pre-commit hooks: formatters, linters, gitleaks, the repo checkers, the commit message                                                                                      | yes               |
| every push   | [`nix.yml`](.github/workflows/nix.yml): `nix flake check`, zero warnings, plus the packages build                                                                               | yes               |
| every push   | `eval-metrics`: the evaluation cost and the code size against [`tools/eval-metrics/budget.json`](tools/eval-metrics/budget.json)                                                | no, it warns      |
| every push   | [`docs.yml`](.github/workflows/docs.yml): the site and these stats, to GitHub Pages                                                                                             | yes               |
| every day    | [`pins.yml`](.github/workflows/pins.yml): every pinned URL still at its origin, no bump failing for three nights; a red run reaches my phone                                    | yes               |
| every Monday | [`canary.yml`](.github/workflows/canary.yml): inputs at their heads, links, the whole history for secrets, the rulesets, exceptions past their date; a red run reaches my phone | yes               |
| every Monday | [`scorecard.yml`](.github/workflows/scorecard.yml): the OpenSSF supply-chain grade                                                                                              | no, it grades     |
| by hand      | `nix run .#usage-audit`: which apps show any sign of being used                                                                                                                 | never, it reports |

The reasoning behind each line is in [notes/repo/flake.md](docs/notes/repo/flake.md).

</details>

## Layout

Every question about where a thing goes has one folder for an answer. `modules/` OFFERS
capabilities, `hosts/` decides which ones each machine gets, and every subject inside `modules/`
is a subfolder whose `default.nix` lists its files: adding a module is one line there. The why:
[decision 0009](docs/decisions/0009-modules-hosts-tools-layout.md).

```text
flake.nix          description, inputs, and one line of wiring per output
flake/             how each output is built: overlays, hosts, packages, vm-boot, checks, devShell
flake.lock         pinned input versions (rule 13: no implicit "latest", anywhere)

hosts/             the INVENTORY: one folder per machine, whatever it runs
  ex-b560m-v5/     the desktop (NixOS): identity, hardware.nix, disko, the my.services panel
  cudy-wr3000/     the router (OpenWrt): a read-only UCI mirror, plus owfetch.sh

modules/nixos/     NixOS capabilities, offered to every host
  core/            Nix/flakes, boot, Secure Boot, users, secrets, locale, shutdown
  hardware/        firmware, audio, fonts, btrfs, OOM; plus device modules a host picks
  network/         NetworkManager, SSH, VPNs, ingress, router-sync, Tor, the FAI gateway
  desktop/         LightDM, Hyprland, monitors
  gaming/          Steam + Proton-GE + gamemode
  services/        btrbk, Caddy, Jellyfin, qBittorrent, Immich, Ollama, Docker, libvirt, ...
  packages.nix     the CENTRAL LIST of system packages (rescue/base + diagnostics)

modules/home/      Home Manager capabilities: dotfiles + user apps
  packages.nix     the CENTRAL LIST of user apps/CLIs (the ones with no config of their own)
  shell/           zsh, starship, kitty, git, ssh, the AI CLIs (claude, codex, antigravity), ntfy
  desktop/         hypr (Lua), quickshell (the bar), lockscreen, launcher, palette, wallpaper, xdg
  apps/            apps WITH a config of their own: zed, orca, dolphin, flameshot, media, zen, ...
  network/         remote hosts: the FAI workstation, the T480, MEGA
  services/        the user's units and timers: mounts, disk hygiene, backups of saves, RPC

pkgs/              software this repo packages, one folder each with its package.nix
tools/             what maintains the repo itself, same shape: checkers, metrics, bumps, the site
  docs-site/       docs/ built into https://dotfiles.v1cferr.dev (Fumadocs, hermetic in Nix)
  ci/              the stub that stands in for the private input
secrets/           secrets.yaml (sops) + the Bitwarden index
.config/           how the tools behave: statix, gitleaks, markdownlint, the Lua LSP
docs/              what is NOT declarable, plus the diary: rules, notes, history, guides, ideas
```

GitHub reads this README from the root, and
[`CONTRIBUTING.md`](.github/CONTRIBUTING.md) and [`SECURITY.md`](.github/SECURITY.md) from
`.github/`, the first place it looks. Everything else lives in [`docs/`](docs/).

## Where does a package go?

Two mirrored central lists: [`modules/nixos/packages.nix`](modules/nixos/packages.nix) and
[`modules/home/packages.nix`](modules/home/packages.nix). The per-package decision:

1. **The default is `modules/home/`.** A day-to-day app/CLI with no config of its own is 1 line in
   [`modules/home/packages.nix`](modules/home/packages.nix), then `rebuild`.
2. An app **with** declarative config (dotfiles / `programs.*`) gets its own module under `modules/home/`,
   so package and config travel together. For example `kitty`, `dolphin`, `flameshot`.
3. It only goes to **`modules/nixos/`** if it needs **root/rescue** (say `git`/`vim` in a root shell), is
   a **driver/service**, or a **system service uses** it.

Rule of thumb: *when in doubt, `modules/home/`; it only moves up to `modules/nixos/` if root or a service needs
it.*

### Where does it come FROM?

Stop at the first one that fits:

1. **The stable channel**, `pkgs.foo`. Search the release channel (26.11) first.
2. **The unstable channel**, `pkgs.unstable.foo`, when stable lacks it or lags in a way that
   matters.
3. **Upstream's own flake**, as an input in [`flake.nix`](flake.nix), when it publishes one.
   `nix flake update` then brings new versions with no script.
4. **A vendored package** in `pkgs/<name>/`, for an official artifact with no flake:
   `package.nix`, `source.json` and `bump.nix`, and `update` keeps it on the latest release on its
   own. The layout and the recipe are in
   [version-bumps](docs/notes/repo/version-bumps.md#the-layout-every-vendored-package-follows).
5. **Built from source** in `pkgs/`, only when there is no artifact at all. It sets
   `passthru.updateScript = null` unless a bump is cheap, since a new version can mean a new
   vendor hash and a full rebuild.

## Repo conventions

The full set lives in [`docs/rules.md`](docs/rules.md), and its numbering is API: the code cites
"rule N". The ones you need to read this tree, deliberately unnumbered here so they are not read
as rule numbers:

- **`modules/nixos/` vs `modules/home/`.** System level under `modules/nixos/`; the app **and** its user config under
  `modules/home/`, never the same package in both.
- **Nix = app + config; state is not declared.** Saves, Wine prefixes, app tokens and sessions
  stay out of the repo.
- **Comments are short, at most 2 lines, anywhere.** The header says what a module is and points
  at its note in `docs/notes/`, which is where the why, the measurements and what was rejected
  live.
- **A module names its packages once, at the top**, in an `inherit (pkgs) ...;` opening the `let`.
  Flat install lists keep their `with pkgs;`.
- **One owner per value and per file.** A value used twice becomes a `my.*` option, DECLARED in
  `modules/nixos/` and DEFINED in `hosts/`; a file Nix generates is never also written by the app.
- **Dead config leaves in the same commit that removed its use**, and `dead-config` enforces it.
- **Validate before applying**: `nixos-rebuild build` clean and atomic commits per task, before the
  switch.
- **Everything is written in en-US**, file names included, with no em dashes, no emoji and never a
  `Co-Authored-By:` trailer.

## Secrets (sops-nix)

Secrets stay encrypted in [`secrets/secrets.yaml`](secrets/secrets.yaml), versioned in git and
unreadable without the key. They are decrypted at runtime into `/run/secrets*`, never into the
store. The private **age** key lives at `/var/lib/sops-nix/key.txt`, **outside git**, and is the
one thing to carry into a reinstall (it comes out of the Bitwarden vault). The groundwork is in
[`modules/nixos/core/secrets.nix`](modules/nixos/core/secrets.nix).

The source of truth is **Bitwarden**: a value is changed there, and `modules/nixos/core/sync-secrets.sh`
brings it into sops. Editing a secret requires a `rebuild`, otherwise `/run/secrets` is not
refreshed.

## Backup and remote access

- **Backup: daily restic to a local disk**, on since 04/10/2026
  ([decision 0011](docs/decisions/0011-local-disk-backup.md)). It takes `~`, the photos, the
  database dumps and the identity keys, alarms when a run fails or stops happening, and
  `restore-state` brings it all back from the installer. The disk sits in the same case, so an
  offsite copy is still open: [restic](docs/notes/boot-and-storage/restic.md).
- **SSH** on port `2222` (root off, `fail2ban` on), reachable from anywhere with no VPN. The
  **DDNS** that keeps `ssh.v1cferr.dev` pointed at the current public IP lives on the ROUTER, so
  external access does not depend on this machine being awake:
  [`hosts/cudy-wr3000/uci/ddns.conf`](hosts/cudy-wr3000/uci/ddns.conf).

## Reinstalling from scratch

The protocol, including the drills that prove it still works, is
[guides/disaster-recovery.md](docs/guides/disaster-recovery.md). The summary that does **not** age:

- `disko` does the formatting, declaratively and always by `/dev/disk/by-id/`, never by `sdX`.
  Those letters shuffle between boots, and they already changed twice on this machine.
- The **age key** goes in **before** `nixos-install`. Without it sops cannot decrypt
  `hashedPasswordFile` and my account is created with no password.
- With the old disk alive, `~` comes over **disk to disk**. With it dead, `restore-state` puts
  back `~`, the photos, the dumps and the identity keys (SSH host keys, NM profiles, Secure Boot
  keys) BEFORE `nixos-install`, so the new install does not mint new ones.

## License

Use it as a reference freely; copying it means giving credit.

- **The code** (everything outside `docs/`) is [MIT](LICENSE): keep the copyright notice in
  whatever you copy.
- **The documentation** in `docs/` is [CC BY 4.0](docs/LICENSE): credit "Victor Ferreira,
  <https://github.com/v1cferr/dotfiles>", link the license, and say what you changed.
- **Not mine to relicense**, so these keep their own terms: the patches in `pkgs/openrgb/` are
  GPL-2.0-or-later like OpenRGB itself (one of them is by another author), and
  `modules/home/desktop/quickshell/assets/razer.svg` is simple-icons' CC0 data for a mark that is Razer's
  trademark.

Why this split, and what was passed over: [docs/notes/repo/license.md](docs/notes/repo/license.md).
