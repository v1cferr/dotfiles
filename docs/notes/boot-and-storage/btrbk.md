# btrbk: local snapshots of @home

`modules/nixos/services/btrbk.nix`. The minutes-scale "undo".

## It is NOT a backup

A snapshot lives on the SAME disk as the data. The Kingston dies, the snapshots die with it.
What covers that is [restic](restic.md), daily, onto the Seagate backup disk since 04/10/2026
([decision 0011](../../decisions/0011-local-disk-backup.md)). An offsite copy is still open
([decision 0008](../../decisions/0008-no-offsite-backup-yet.md)), so theft, fire or a surge that
takes both disks is the remaining accepted risk. The two tools answer different questions:

|        | answers                               | cadence                      |
| ------ | ------------------------------------- | ---------------------------- |
| restic | "the NVMe died"                       | daily, other disk, encrypted |
| btrbk  | "I overwrote the file 20 minutes ago" | hourly, instant, local       |

restic alone leaves a hole of up to 24 h and a restore that takes minutes. btrbk closes that hole
for ~zero cost, because a CoW snapshot copies nothing: it only starts taking space to the EXTENT
that the original data diverges.

Where a copy of `@home` exists today, and where none does:

```mermaid
flowchart LR
    accTitle: What protects @home, as of 13/10/2026
    accDescr: btrbk snapshots @home hourly into @snapshots on the same NVMe, keeping 24 hours, 7 days and 2 weeks. restic copies it daily, encrypted, to the Seagate backup disk inside this machine. There is no offsite copy yet, by decision 0008.

    subgraph nvme["the Kingston NVMe"]
        HOME["@home"] -->|"hourly, onchange<br>24h 7d 2w"| SNAP["@snapshots<br>/.snapshots"]
    end

    HOME -->|"restic, daily"| SEA["the Seagate, /mnt/backup<br>btrfs, scrubbed monthly"]
    SEA -.-x|"restic copy, not yet"| OFF["offsite<br>NONE, decision 0008"]
```

## @home only

The root is left out on purpose. On NixOS the system's rollback already IS the boot menu's generation
list, and a snapshot of `/` would not even take `/nix` (a separate subvolume, since a snapshot
does not descend into a nested one). Noise with no gain.

## The prerequisite

The `@snapshots` subvolume mounted at `/.snapshots` (see [disko](disko.md)). On an already
installed system it is created by hand ONCE; the command is over there.

`RequiresMountsFor = "/.snapshots"` is the same lock restic used: without it mounted, btrbk would
write inside `@`, the one place where impermanence erases everything, and without the owner
noticing.

## The settings that are not obvious

- `snapshot_create = "onchange"`: nothing written since the last snapshot means no new one.
  Without it the machine on and idle would generate 24 identical snapshots a day and push the
  useful ones out of the retention window.
- `snapshot_preserve = "24h 7d 2w"`: a day of hourly granularity, a week of dailies and two
  weeklies, at most ~33 snapshots (24 + 7 + 2; `onchange` makes it fewer). Until 08/12/2026 it was
  `48h 7d 4w`, sized to match restic's `--keep-daily 7 --keep-weekly 4`. That held 37 snapshots on
  08/12/2026 and pinned a month of `@home` churn: `/` sat at 54% with ~300 GiB that no `du` of the
  live tree explained. The hourly undo this note exists for is about the last day, and restic
  carries the longer history, so halving the hourly and weekly tiers costs no real recovery and
  frees whatever only weeks 3 and 4 still referenced.
  `snapshot_preserve_min = "latest"` guarantees it never ends up with NO snapshot at all.
- `timestamp_format = "long"` because an hourly snapshot needs hour:minute in the name.
- The ABSOLUTE PATH form, with no `volume` section. btrbk's other form (`volume <pool>` plus a
  relative subvolume) presumes `subvolid=5` mounted in a directory, and mounting the top
  permanently would make every subvolume appear TWICE in the tree, which confuses `du`, `find` and
  any sweep. With an absolute path btrbk resolves `/home` directly.
- `Persistent = true` on the timer already comes from the btrbk module. It matters on this machine
  because it reboots a lot, but there is no need to repeat it.

## Restoring

A file is a `cp` from `/.snapshots/home.<timestamp>/...`, since a snapshot is just a browsable
directory. Reverting the WHOLE @home is a manual, conscious operation (swapping the subvolume),
never automatic.
