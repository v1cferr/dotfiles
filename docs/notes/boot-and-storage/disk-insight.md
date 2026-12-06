# Disk insight: what grew, and what nobody opens

`modules/home/services/disk-insight.nix`. The trend log, the `/proc` usage sampler and `disk-report`.

## Why the alarm was not enough

`disk-hygiene.nix` is a smoke detector: it speaks below 100 GiB free. MEASURED on 30/08 there were
282 GiB free, so it had never fired once, and a detector that never fires teaches nothing.

Two questions it structurally cannot answer:

- **"What grew?"** It prints the sizes of TODAY. `Downloads` went from 2.5 GiB on 30/07 to 34.9 GiB
  on 30/08 and nothing anywhere recorded that, because nobody was writing the number down.
- **"What do I not use?"** It ranks by size, and size is not the deletion criterion. Diablo IV at
  88.4 GiB and Overwatch at 75.9 GiB look the same in a ranking; one had not been touched in three
  weeks and the other was played that day.

## Why NOT atime, which is the obvious answer

The filesystem already has a "last access" field. It is the wrong source HERE, for two independent
reasons, and both were checked before writing a line of this module.

**`lazytime` does not exist on btrfs.** The original series covered it, but btrfs support was
dropped before the merge over "issues with how btrfs and xfs handle dirty inode tracking". The
mount accepts the option and it silently does nothing, so the cheap version of atime is not on the
table.

**And plain `relatime` is expensive precisely on this machine.** Its documented worst case is a
file whose atime is older than 24 h AND which is snapshotted: the atime update has to CoW the
metadata block shared with the snapshot. That is this setup exactly. btrbk keeps 36 snapshots of
`@home` (`docs/notes/boot-and-storage/btrbk.md`), and `@home` holds 370 GiB of games. Opening
Diablo IV once reads ~88 GiB whose metadata is shared with every one of those snapshots. The
upstream example is 4 GiB with 10 snapshots and one `grep -R` taking metadata from 300 MB to
2.59 GiB.

Turning atime on would have SPENT disk in order to measure disk. That is the whole reason this
module samples processes instead.

## The sampler, and the rule that keeps it honest

Every 10 min it reads `/proc` and asks which watched path has a live process. It writes nothing
into the tree it observes, so there is no CoW and no snapshot divergence.

It also answers a better question than atime would. atime says a file was READ, which an indexer,
a `du` or a backup pass does without the game ever opening. This says the game RAN.

**The evidence rule: `exe` and `cwd` always count, `argv` only for launchers.**

A process cannot be running from a path, or sitting in one, by accident, so those two are proof.
`argv` is only a MENTION. It is still needed for launchers, because Wine's loader lives in
`/nix/store` and the game's `.exe` is an argument, so `exe` alone would never see the game. Trusting it everywhere is what
breaks: any shell that so much as types the path would look like a game session, and this note's
own author tripped that while testing.

`usageIgnoreCommands` is the backstop for the sweepers that walk these paths BY DEFINITION. The one
that mattered was `cs2-saves-backup` (retired 04/12/2026): it rsynced out of the CS2 prefix every
hour, with the path in argv, which would have marked Cities Skylines II as played forever.

**GAME granularity, not bucket.** `usagePaths` points at Hearthstone and World of Warcraft
separately, never at a prefix folder as a whole. A bucket is "used" the moment ANY game inside it opens, which is exactly
the resolution that hides the one nobody has touched.

## What it cannot tell you

It only counts FROM THE DAY IT WAS INSTALLED. There is no history to recover, same as atime would
have had. A path reading "not once since sampling began" one week in means one week, not never.

A shell sitting inside a game folder counts as use. That is deliberate: a human is in there.

## Which tool answers which question

The sampler and the trend log are the slow, automatic half. When the disk is full NOW, these are
the interactive half, and each one answers a different question:

| Question                                            | Tool                           | Why that one                                                         |
| --------------------------------------------------- | ------------------------------ | -------------------------------------------------------------------- |
| Why does `df` show more than any `du` adds up to?   | `sudo btdu --auto-mount /`     | samples EXTENTS, so it sees what only the btrbk snapshots still hold |
| Which folder is it, and can I delete it right here? | `dua i ~`                      | parallel scan, mark-and-delete in the TUI                            |
| A quick tree of the biggest things                  | `dust`                         | one static screen, no interaction                                    |
| The same, as a sunburst                             | `filelight`                    | the GUI, from Dolphin                                                |
| Which PACKAGE weighs the most?                      | `nix-tree /run/current-system` | closures, not folders                                                |
| What does compression really save?                  | `sudo compsize -x /home`       | the only one that reads the compressed size                          |

`btdu` is the one the others cannot replace. On 24/10/2026 the live tree added up to about
670 GiB against 824 GiB used, and the likely home of the ~150 GiB gap is data rewritten inside
`@home` (a VM image rewritten daily, game patches) that only the hourly snapshots still reference.
That is an inference from `du` against `df`, which is exactly the question only `btdu` can settle:
every `du`-based tool reports the live tree and is blind to snapshot-held extents by construction.

## The trend log

Append-only, `Sun 05:30`, one line per path per run, after restic, `nix-optimise` and the docker
prune so they are not fighting over the same NVMe. `disk-report` diffs the last two entries.

Append-only for the same reason the history folder is (`docs/README.md`): a series that gets
rewritten stops being evidence of what happened.

### The `du` trap that cost this module a silent hole

It runs `du` TWICE, once per list, and that is not stylistic. MEASURED while testing: `du`
deduplicates by inode WITHIN a single invocation, so passing a parent and something nested under it
drops the nested path from the output **entirely**, not even as a zero.

Every `usagePath` lives under some `watchPath` (a game under its prefix folder, `PS3` under `Games`).
One combined run logged the 11 buckets and silently lost all 7 games, and nothing about the output
looked wrong: a shorter file is not an error. Two invocations, two inode sets.

### `du` lied twice more, so the buckets left it (04/12/2026)

The buckets (`watchPaths`) are measured by `disk-real-size` (`modules/home/services/scripts/disk-real-size.sh`), which
reads `btrfs filesystem du` and adds Exclusive plus Set shared. The alarm, the trend log,
`disk-report` and the dash's disk page all read that one measure. Two holes in `du -sx` forced it,
both MEASURED on 04/12/2026:

| Path                   | `du -sx` | btrfs, each extent once | Why `du` was wrong                                  |
| ---------------------- | -------- | ----------------------- | --------------------------------------------------- |
| `/srv/media`           | 146 GiB  | 86 GiB                  | `Episodios` is a reflink of `Series`, counted twice |
| `~/Projects`           | 35 GiB   | 109 GiB                 | `-x` stops at the VM's nested subvolume             |
| `~/.local/share/Steam` | 4.3 GiB  | 19 GiB                  | `-x` stops at the `steamapps` subvolume             |

The second hole grew out of `home-subvolumes.nix` itself: every path moved out of the snapshots
became invisible to the ranking that was supposed to watch it. `btrfs filesystem du` needs no root
(FIEMAP), crosses into nested subvolumes and costs about the same as `du` (40 s on the store).
The games (`usagePaths`) stay on `du`, since most of them sit on the NTFS disk. The first weekly
entry after the switch shows a jump in those three paths that is the measure changing, not growth.

## Why the state is not in `~/.cache`

`~/.cache` is disposable by definition, and restic excludes it. The "last used" table is the one
thing here that CANNOT be recomputed after the fact, so it lives in `$XDG_STATE_HOME`, which the
backup does cover.
