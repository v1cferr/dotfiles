# Remote builds and the daily upgrade: the laptop follows the desk

Module: [`modules/nixos/core/remote-builder.nix`](../../../modules/nixos/core/remote-builder.nix),
turned on by [`hosts/ex-b560m-v5/roles.nix`](../../../hosts/ex-b560m-v5/roles.nix) (`serve`) and
[`hosts/t480s/builds.nix`](../../../hosts/t480s/builds.nix) (`use`).

The t480s never compiles (decided 21/12/2026): a travel laptop's 15 W CPU and battery are the
wrong place for it. What it does build is only the trivial derivations, see `max-jobs` below. It gets a system from three places, in this order:

1. cache.nixos.org, for nixpkgs as it is.
2. The R2 cache ([`nix-cache.md`](nix-cache.md)), where CI pushes the t480s's closure every night.
3. The desk, for whatever neither has: a change made during the day, or a derivation a cache never
   serves (configs, units, `allowSubstitutes = false`).

## How

- **The desk** runs `nix.sshServe` (`ssh-ng`, `write`, `trusted`): an account, `nix-ssh`, that can
  only run `nix-daemon --stdio`. It accepts one key, the t480s's SSH host key, and sshd's
  `AllowUsers` takes it only from `10.10.10.7` (the laptop's tunnel) and the house LAN. It is out
  of the SSH login alert ([`network.md`](../network/network.md)): a session per build would page
  every time, and the account has no shell.
- **The laptop** lists the desk in `nix.buildMachines` as `desk-builder`, reached at
  `192.168.1.10:2222`. That address rides wg0 even at home ([`vpn.nix`](../../../hosts/t480s/vpn.nix)),
  so the same path works from a hotel. The desk's host key is pinned in `programs.ssh.knownHosts`.
  `builders-use-substitutes` makes the desk download dependencies itself, over its own line,
  instead of the laptop pushing them up a phone's 5G.
- **`max-jobs = 1`**: the derivations marked `preferLocalBuild` (configs, units, `system-path`,
  the toplevel: text and symlinks, milliseconds each) build here; everything else goes to the
  desk first. Three builds at once on the desk, its own ceiling. It began as `max-jobs = 0`, and
  over 5G that sent each of those to the desk and back: a switch that changed one script took
  2m19s, 18 derivations at ~300 ms a round trip (21/12/2026).

## The daily upgrade: the laptop follows the desk

Hyprland, Quickshell and everything else in `modules/` are the same files on both machines, so
the laptop only needs to switch to the newest `main` (decided 21/12/2026). `system.autoUpgrade`
does it at 04:30, after the nightly (02:37) has gated `main` and pushed this closure to R2, from
`github:v1cferr/dotfiles#t480s` with `--refresh`. The private input is never fetched: the t480s
evaluates from GitHub with SSH blocked and an empty cache (tested 21/12/2026).

- **Only on AC** (`ConditionACPower`): on battery it waits for the plug, until the next day.
- **Never mid-play**: an `ExecCondition` skips it while Moonlight, WoW or umu runs.
- **Asleep at 04:30** (`persistent`): it runs at wake, if the two conditions above allow.
- **`switch`, not `boot`**: the new shell shows up without a reboot.
- **A failure is a bubble** (`my.alert`), with the journal for the reason; the usual one is the
  desk being away.

A change made today still reaches the laptop at once with `upgrade` there, which pulls and builds
on the desk the same way.

## Why trusted

The client's own outputs reach the desk unsigned, and a non-trusted remote user cannot add those
([Discourse](https://discourse.nixos.org/t/ssh-works-but-remote-building-says-it-cant-connect/67023)).
What keeps it narrow is the pair: the laptop's WireGuard key to reach `10.10.10.7`, AND its root
to use the host key.

## When the desk is away

With a local slot, Nix falls back to the laptop when it cannot reach the desk: the price of the
trivial derivations building here. What a cache does not serve is, in practice, only this repo's
own derivations changed since the nightly, so a fallback compiles little; to rule it out for
one run:

```sh
nh os switch . -- --option max-jobs 0   # fails instead of compiling here
```

## Checking it

```sh
sudo ssh desk-builder -i /etc/ssh/ssh_host_ed25519_key -l nix-ssh   # "nix-daemon --stdio" waits: Ctrl+C
sudo nix store info --store 'ssh-ng://nix-ssh@desk-builder?ssh-key=/etc/ssh/ssh_host_ed25519_key'
nix build --rebuild nixpkgs#hello -L                                # the log shows "building on desk-builder"
```

## Rejected

- **Falling back to a local build** when the desk is off: turned down at first, accepted on
  21/12/2026 as the cost of building the trivial derivations here.
- **deploy-rs, Colmena**: built for fleets; for one laptop, the daemon's own remote builds do it
  with no new tool.
