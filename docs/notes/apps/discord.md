# Discord: the text look now, the native client later

Module [`modules/home/apps/discord.nix`](../../../modules/home/apps/discord.nix): nixpkgs' `discord`
with Vencord, and one theme, [system24](https://github.com/refact0r/system24), in the desktop's palette.

## Why a mod

The goal (30/12/2026) is a NATIVE client with the look of spicetify's
[text](https://github.com/spicetify/spicetify-themes/tree/master/text) theme. Both halves exist:
Discord Phoenix, the official client in Rust on GPUI, and system24, which names `text` as its main
inspiration and has a version for Phoenix. What is missing is the access: since 10/12/2026 Phoenix is
in early access for full Nitro subscribers only, and this account is not one. So the look comes first,
on the Electron client, and the client changes when Phoenix is free
([open items](../../open-items.md)).

**Vencord breaks Discord's terms of service**, as every client mod does. That risk was accepted for the
theme alone: no optional plugin is turned on here.

## The theme

One CSS file, built from three pinned inputs (`system24`, `midnight-discord`, the base it imports, and
`disblock-origin`, below) and a block of ours at the end.

- **Inlined.** Upstream's theme is a chain of `@import`s fetched at every start, so what runs would
  change without a commit (rule 13). The build drops those lines and fails if one is left. The ASCII
  title font goes in as a data URI.
- **Colors** come from `my.theme.palette`, so they follow `my.theme.name`. The tones the palette has no
  key for are mixed from it with `color-mix()`.
- **Muted text is lighter than upstream's.** Its Tokyo Night flavor paints timestamps and muted channels
  in `#414868`, 1.9:1 on the background. Here they take `dim`, 2.8:1 (computed on 30/12/2026).
- **The font** is `my.fonts.ui`. Upstream uses DM Mono, fetched from Google Fonts.
- **The options** (panel labels, square corners, ASCII titles) are upstream's defaults, so they are not
  repeated in the module.

## No Nitro ads

[Disblock Origin](https://codeberg.org/AllPurposeMat/Disblock-Origin) goes into the same file, asked for
on 30/12/2026: this account will not subscribe. It is CSS, so it hides the ads and unlocks nothing, and
it needs no plugin. Vencord has none for this: its one Nitro plugin, FakeNitro, imitates the paid
features.

- **Hidden**: the Nitro, Shop and Quests entries, the gift button, the boost bar, the banners in
  profiles, settings and the emoji picker, and the Nitro, Billing and Subscriptions settings pages.
- **Kept, although Disblock hides them by default**: GIF, sticker and app buttons, profile badges, other
  people's decorations, server discovery, Help and activities in calls. They are features, not ads.
- **Not vendored**: the repo has no license file. It is pinned as a tarball, since Codeberg's git
  endpoint timed out that day; with Codeberg down, `nix flake update` fails on this input.

**The cost of the pins**: Discord changes its page from the server, with no update here, and a theme can
break the same day. `nix flake update` brings upstream's fix.

## What Nix owns

Vencord rewrites `~/.config/Vencord/settings/settings.json`, so an activation merges three keys into it
and leaves the rest alone (rule 14). A file it cannot parse is left as is, with a warning.

- **`enabledThemes`**: the list is replaced, not joined. A theme turned on in the app is off again at
  the next rebuild.
- **`autoUpdate` and `autoUpdateNotification`**, both false: Vencord comes from nixpkgs.

Quit Discord from the tray before a rebuild that changes those keys: the running app writes its own copy
over them. Discord's own `~/.config/discord` is state and is not declared, the sign-in included.

## Rejected (30/12/2026)

| Option                            | Why not                                                                                                               |
| --------------------------------- | --------------------------------------------------------------------------------------------------------------------- |
| Phoenix now, with Sunbird         | Sunbird, its client mod, also opens the early access gate; that is going around a paid access                         |
| [larperCord][larper]              | native (Zig) and its whole interface is a theme file, but it is a third-party client whose author had accounts locked |
| [Donacord][dona]                  | a real TUI, but a third-party client too, and its license is not open source                                          |
| [nixcord][nixcord] for this step  | an input and its own Discord package, for what one nixpkgs override does; it is the candidate for Phoenix             |
| Home Manager's `programs.discord` | it links `settings.json` from the store, and Discord rewrites that file (rule 14)                                     |
| Stylix's `vencord` target         | it recolors Discord's own look, and the layout is what makes the text look                                            |

[larper]: https://github.com/RshaCuDeVidro/larperCord
[dona]: https://github.com/donacord/donacord
[nixcord]: https://github.com/4evy/nixcord

## Around it

- **Rich Presence.** The client exposes the IPC socket Claude Code's card needs
  ([claude-code](claude-code.md#the-discord-rich-presence-daemon)).
- **Autostart** runs the profile's `Discord`, so it is always this build
  ([autostart](../desktop/autostart.md)).
- **The vault** matches the class `discord` ([vault](../desktop/vault.md)).
