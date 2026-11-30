# wow-addons

Modules: [`pkgs/wow-addons/`](../../../pkgs/wow-addons/package.nix),
[`modules/home/apps/wow-addons/default.nix`](../../../modules/home/apps/wow-addons/default.nix)

Every published WoW Forever add-on is a pinned zip in
[`sources.json`](../../../pkgs/wow-addons/sources.json), and the few written here live in
[`local/`](../../../pkgs/wow-addons/local). The package unpacks both into one tree, and every switch copies that tree into
`_forever_/Interface/AddOns`. `update` (and so `upgrade`) moves each one to its latest STABLE
Forever release through the vendored-bump runner ([version-bumps](../repo/version-bumps.md)).

## Why Nix and not an add-on manager

Tried on 06/11/2026, in this order:

- **instawow** works for GitHub and CurseForge, but its state lives in its own database and it
  cannot fetch an add-on whose author disabled API distribution. Leatrix Plus, Baganator,
  Auctionator and DBM all did.
- **The CurseForge app** can fetch everything, but its list is GUI state, not the repo.
- **[nix-warcraft](https://github.com/raccube/nix-warcraft)** has the right idea (pinned zips, a
  Home Manager module) but targets Retail through its own Proton wrapper, and packages none of
  Questie, Layer-Swap, Leatrix Plus or Auctionator. This package borrows its CDN approach.

## What "latest stable Forever" means

For CurseForge, the bump asks `/v1/mods/{id}/files?gameVersionTypeId=88568` (88568 is "WoW
Forever") and takes the newest file with `releaseType == 1`, so alphas and betas never land. The
pinned version is the FILE id. For GitHub it takes `/releases/latest` and its zip asset. Questie,
DBM and DBM-Vanilla come from GitHub because their official releases are there.

## The CurseForge CDN decision

Authors can set `allowModDistribution: false`, and then the API answers `downloadUrl: null`. The
file is still public on the CDN at `edge.forgecdn.net/files/<id/1000>/<id%1000>/<fileName>`, and the
bump builds that URL. It goes against those authors' opt-out (they lose the download credit), and
the user chose it knowingly on 06/11/2026 to keep one source for every add-on.

## Folders with no Forever TOC are dropped

Upstream ships ONE zip for every flavour, so DBM brings its Midnight raid modules, which the game lists as incompatible. The build keeps a folder only if its TOC
declares Forever: interface `160xx`, a `_Forever`/`_Camelot` TOC, or `AllowLoadGameType`. Pawn's TOC
starts with a UTF-8 BOM, which is why the match allows `EF BB BF` before `##`. Two zips that ship
the same folder fail the build instead of overwriting each other.

## How it reaches the game

`home.activation.wowAddons` rsyncs each folder into the AddOns directory. Copies, not store
symlinks: the folder is on NTFS (`my.games.linked`, [games-disk](../boot-and-storage/games-disk.md))
and Windows plays from it too. `~/.local/state/wow-addons/managed` remembers what the last switch
put there, so an add-on that leaves the list is deleted, and folders Nix never managed stay.

`~/.local/state/wow-addons/bundle` holds the store path last copied. When the bundle changes, rsync
runs with `--checksum`: every store file has mtime 1, so the default size and mtime check skipped
any edit that kept a file's size. Questie 12.9.0 kept its old `HBDHooks.lua` that way on
14/11/2026 and failed to load, with 38 more stale files across 27 add-ons. The checksum pass costs
about 25 s over NTFS.

A switch (or boot) with the same bundle skips the copy entirely. Even the quick check walked 2 GiB
of NTFS for 10.7 s, and it ran on every boot inside `home-manager-v1cferr.service`, which the login
screen waits on (30/11/2026). The cost: a file edited or deleted by hand inside a managed add-on is
only repaired on the next bump. To force it now, `rm ~/.local/state/wow-addons/bundle` and switch.

## The CurseForge key

The bump needs a personal key from <https://console.curseforge.com>, read from
`/run/secrets/curseforge_api_key` ([secrets](../repo/secrets.md)). `wow-addons-key` sets it in one
go: Bitwarden item, GitHub secret, index line, `sync-secrets`, switch, bump, switch. Without the key
the bump keeps the CurseForge pins and warns; the GitHub ones still move.

The nightly CI (`cache.yml`) runs the same bump, and `upgrade` only pulls what it committed. It has
no `/run/secrets`, so it gets the key as the repo secret `CURSEFORGE_API_KEY`, which the bump reads
before the file. Until 16/11/2026 the CI had no key: it moved only the GitHub add-ons, and the 35
CurseForge ones (Polestar 0.4.0.1 among them) waited for a local `update`.

## Adding an add-on

Add `"<name>": { "source": "curseforge", "projectId": N, "version": "0", "url": "", "hash": "" }`
(or `"source": "github", "repo": "owner/repo"`) to `sources.json`, run `update`, then `rebuild`.
The project id is on the add-on's CurseForge page, under Details.

## Add-ons written here

`local/` holds add-ons for what no published one does, copied as they are, with the same
duplicate-folder guard as the zips. Each is one small file on top of an installed add-on's API.

- **Prat Player Icons** puts the class icon and then the race icon before each `[level:Name]` in
  Prat chat. Prat's own LinkInfoIcons module writes the race only as text and has no race icon,
  so it stays off. Race and sex come from `GetPlayerInfoByGUID` with the message's GUID, so the
  icons show for anyone who speaks. The level does not: the client never sends it with a message,
  so Prat shows it only for players it has seen (target, mouseover, group, guild, friends, `/who`).
  Its `keep` and `keeplots` options save those levels between sessions.

## Spoken in pt-BR

The client runs in pt-BR, so every Spoken voice pack is the "Spoken Portuguese Audio" one: quests
(shared, Alliance and Horde, since there are characters on both), gossip, readables, places and
bosses, about 2.7 GB. Until 18/11/2026 they came from GitHub releases of `rusty-key/spoken-wow`,
the only pt-BR source when this started, but those stopped in October (quests at v0.0.3) while the
CurseForge packs kept moving and added gossip and bosses. No English pack is installed on purpose:
a line with no pt-BR voice stays a subtitle instead of switching language.
DialogueUI is the NPC dialogue of choice because Spoken has a narrator style made for it.

## Pitfalls

- **The first key was wrong** and every call answered 403. A valid personal key answers `/mods/search`
  too, so a 403 there means the key, not a missing permission.
- **`nix store prefetch-file` rejects `!`** in the name it derives from the URL
  (`!BugGrabber-v12.1.1.zip`), so the bump passes `--name`.
- **GitHub allows 60 anonymous API calls an hour**: the Spoken pt-BR packs, then read tag by tag
  from GitHub, ran it dry (403) on 06/11/2026. The bump now sends the `gh` login's
  token when there is one (`GITHUB_TOKEN` wins), which lifts the limit to 5000.
- **Mastercraft overlaps three add-ons.** It sells grey junk, fishes and records gathering nodes.
  Angleur and GatherMate2 were dropped for it on 08/11/2026. Dejunk stays, because Mastercraft
  never destroys an item and has no price threshold or lists, so its own `autoJunk` is off.
- **OneForAll is kept for its dungeon and gear data**: boss loot with drop chances, dungeon maps
  on M, quest chains and the Gear Planner. Its Quality of Life helpers ship ON, most of them in
  its code defaults rather than its SavedVariables, so reading the SV alone misses them. On
  20/11/2026 the ones another add-on already does were turned off, each job keeping one owner:
  window moving (BlizzMove), spell ranks (Auto Spell Ranks), minimap buttons
  (MinimapButtonButton), quest sparkles (Forever Loot Sparkles), camera zoom (Leatrix), loot feed
  (BattleText), quick loot, flight map, zone level and reward coin (Polestar), quest XP (Easy
  Experience Bar), bags full (Dejunk), chat history (Prat), and the flight, dungeon and fog
  map layers (OpenMap). Its ship, zeppelin and tram icons (`lmTransport`) came back the same day
  on request, next to OpenMap's docks and dotted routes: the user reads where a boat goes from
  them. Its moving windows made the world map throw "Frame is not
  movable", since OpenMap locks it. Its library books and zone transitions stay, as no other
  add-on draws them. Polestar's quest XP overlay, bag-space banner and item marks, and OpenMap's
  coordinate bar (Questie has one), went off for the same reason. Its Gear Value tooltip
  (`gearValue`) is off because Pawn already scores gear. Its dungeon map cannot show the player:
  the client returns no map position inside an instance, for any add-on.
- **TacoTip restyles the whole player tooltip** by default (class border, 3D portrait, health
  bars, mouse anchoring), which fights PrettyTooltip. Only its gear lines stay on: GearScore,
  average item level and talents. The look, titles and guild are PrettyTooltip's, and item scores
  are Pawn's. Simple Item Levels covers item levels on slots and bags.
- **`/reload` is enough.** Tested on 06/11/2026 with the game open: a switch, then `/reload`,
  picked up NEW add-on folders too, not just changed files. No client restart needed.
- **Required dependencies are checked at build**, from the TOC the Forever client loads. Run-time
  ones are not: Baganator declared Syndicator OPTIONAL and still raised a Lua error without it.
  After adding an add-on, `/reload` and read `WTF/Account/<id>/SavedVariables/!BugGrabber.lua`.
- **Bagnon tainted Blizzard's own code** on 06/11/2026: with it loaded, opening Options threw
  dozens of `attempt to compare a secret number value (execution tainted by 'Bagnon')` in
  Blizzard_NamePlates, Blizzard_CombatText and Blizzard_TextStatusBar (Midnight's secret values,
  which Forever inherits). Back to Baganator, this time WITH Syndicator, its run-time dependency.
- **The "Fatality" shout is BugSack's error sound**, not a game event.
- **Social Diary 2.3.0** errors in `UI/Style/Widgets.lua:152` when a tooltip line list comes back
  EMPTY (`unpack(list[1])` on nil): its own guard only covers nil. Upstream bug, harmless (one
  tooltip does not show).
