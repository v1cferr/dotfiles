# Decisions

A decision is a CHOICE made on a date, between options that were compared: which theme, which
generator, which file the agent reads. It is not a [rule](../rules.md): a rule is an invariant
that must stay true of every commit, and a decision is allowed to be replaced. When one is, its
record is not edited into the new answer, it gets the status `superseded` and a pointer to the
record that replaced it, so the reasoning of the day survives.

Each record follows the same short shape, after [Michael Nygard's ADR](https://adr.github.io/):
**Status** and **Date**, the **Context** that forced a choice, the **Decision**, and its
**Consequences**, the ones that cost something included.

| #                                                      | Decision                                                             | Status                                                                       |
| ------------------------------------------------------ | -------------------------------------------------------------------- | ---------------------------------------------------------------------------- |
| [0001](0001-own-nix-palette.md)                        | The theme is a Nix palette of my own                                 | accepted                                                                     |
| [0002](0002-ui-font-in-system.md)                      | The UI font is a system option, apart from the colors                | accepted                                                                     |
| [0003](0003-agent-contract-in-managed-layer.md)        | The agent contract lives in Claude Code's managed layer              | accepted                                                                     |
| [0004](0004-mkdocs-for-the-site.md)                    | The site is built with MkDocs                                        | superseded by 0005                                                           |
| [0005](0005-fumadocs-for-the-site.md)                  | The site is built with Fumadocs                                      | accepted                                                                     |
| [0006](0006-no-disk-encryption.md)                     | The disks are not encrypted                                          | accepted, review by 2027-09-30                                               |
| [0007](0007-grub-over-lanzaboote.md)                   | GRUB stays, over lanzaboote                                          | superseded by 0015                                                           |
| [0008](0008-no-offsite-backup-yet.md)                  | No offsite backup, for now                                           | offsite: accepted risk, review by 2026-12-31; destination superseded by 0011 |
| [0009](0009-modules-hosts-tools-layout.md)             | Modules offer, hosts compose, tools maintain                         | accepted                                                                     |
| [0010](0010-visual-layer-without-component-library.md) | The site's visual layer adds no component library                    | accepted                                                                     |
| [0011](0011-local-disk-backup.md)                      | The backup goes to a local disk first                                | accepted                                                                     |
| [0012](0012-stylix-applies-the-palette.md)             | Stylix applies the palette; the palette keeps the hexes              | accepted, refines 0001                                                       |
| [0013](0013-graph-view-with-one-dependency.md)         | The site's graph view takes one dependency                           | accepted, refines 0010                                                       |
| [0014](0014-source-previews-from-a-build-snapshot.md)  | The site previews source from a snapshot built beside it             | accepted, refines 0005 and 0010                                              |
| [0015](0015-limine-over-grub.md)                       | Limine replaces GRUB, so the initrd is verified too                  | accepted                                                                     |
| [0016](0016-bitwarden-is-the-secrets-source.md)        | Bitwarden is the single source of secrets, home included             | accepted                                                                     |
| [0017](0017-android-device-management.md)              | The phone is audited over ADB, read-only, against a declared posture | accepted                                                                     |
| [0018](0018-a-shared-laptop.md)                        | The laptop is one system with two homes, and a host picks its roles  | accepted; the secrets part answered on 21/12/2026                            |
| [0019](0019-orca-and-zed-replace-vs-code.md)           | Orca and Zed replace VS Code; the agent runtimes stay                | accepted                                                                     |
| [0020](0020-release-lifecycle.md)                      | Backports land nightly on main; a release jump is proposed           | accepted                                                                     |
| [0021](0021-wine-games-through-umu.md)                 | Wine games run through umu, declared, and Bottles leaves             | accepted                                                                     |
| [0022](0022-preservation-for-impermanence.md)          | Impermanence goes through preservation, not the impermanence module  | accepted                                                                     |
| [0023](0023-greetd-instead-of-lightdm.md)              | The desk logs in through greetd, not LightDM                         | accepted                                                                     |
| [0024](0024-skwd-wall-for-live-wallpapers.md)          | Live wallpapers come from Skwd-wall's prebuilt beta                  | accepted, to review by 2027-06-30                                            |
| [0025](0025-liquid-glass-shell-profile.md)             | The shell takes Apple's Liquid Glass as a glass profile of its own   | accepted                                                                     |
| [0026](0026-liquid-glass-on-the-apps.md)               | Under the liquid profile the apps are glass too, the whole window    | accepted                                                                     |
| [0027](0027-flatpak-for-sober.md)                      | Flatpak comes in for Sober alone, declared through nix-flatpak       | accepted, to review by 2027-06-30                                            |
| [0028](0028-mcp-portal-declared-in-nix.md)             | The MCP portal is declared in Nix, checked over the API, no OpenTofu | accepted                                                                     |
