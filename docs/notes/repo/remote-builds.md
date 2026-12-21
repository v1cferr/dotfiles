# Remote builds: the desk compiles for the laptop

Module: [`modules/nixos/core/remote-builder.nix`](../../../modules/nixos/core/remote-builder.nix),
turned on by [`hosts/ex-b560m-v5/roles.nix`](../../../hosts/ex-b560m-v5/roles.nix) (`serve`) and
[`hosts/t480s/builds.nix`](../../../hosts/t480s/builds.nix) (`use`).

The t480s never compiles (decided 21/12/2026): a travel laptop's 15 W CPU and battery are the
wrong place for it. It gets a system from three places, in this order:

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
- **`max-jobs = 0`**: nothing is built locally, not even the trivial derivations. Three builds at
  once on the desk, its own ceiling.

## Why trusted

The client's own outputs reach the desk unsigned, and a non-trusted remote user cannot add those
([Discourse](https://discourse.nixos.org/t/ssh-works-but-remote-building-says-it-cant-connect/67023)).
What keeps it narrow is the pair: the laptop's WireGuard key to reach `10.10.10.7`, AND its root
to use the host key.

## When the desk is away

A build fails instead of falling back to the laptop: that was the choice. The way out, for an
emergency, is one flag:

```sh
nh os switch . -- --option max-jobs 4
```

## Checking it

```sh
sudo ssh desk-builder -i /etc/ssh/ssh_host_ed25519_key -l nix-ssh   # "nix-daemon --stdio" waits: Ctrl+C
sudo nix store ping --store 'ssh-ng://nix-ssh@desk-builder?ssh-key=/etc/ssh/ssh_host_ed25519_key'
nix build --rebuild nixpkgs#hello -L                                # the log shows "building on desk-builder"
```

## Rejected

- **Falling back to a local build** when the desk is off: offered and turned down.
- **deploy-rs, Colmena**: built for fleets; for one laptop, the daemon's own remote builds do it
  with no new tool.
