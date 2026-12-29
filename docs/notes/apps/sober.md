# sober

Modules: [`modules/home/apps/sober.nix`](../../../modules/home/apps/sober.nix),
[`hosts/t480s/games.nix`](../../../hosts/t480s/games.nix)

Roblox on the t480s. [Sober](https://vinegarhq.org/Sober/FAQ/index.html) runs Roblox's Android build
on Linux with the desktop interface. It is unofficial and closed source, and Roblox can block it at
any time. Why it is a Flatpak, and what else was compared:
[decision 0027](../../decisions/0027-flatpak-for-sober.md).

## What is declared and what is not

| Path                                                     | Owner                                                      |
| -------------------------------------------------------- | ---------------------------------------------------------- |
| the app and its weekly update                            | nix-flatpak's user units, `flatpak-managed-install*`       |
| `graphics_optimization_mode` in Sober's `config.json`    | Nix, merged in on every activation                         |
| the rest of `~/.var/app/org.vinegarhq.Sober`             | Sober: the session, its settings, the client it downloads  |

The install runs in the background after the `rebuild`. To follow it:
`journalctl --user -fu flatpak-managed-install`. To update right away: `flatpak update --user`.

No FastFlags are declared, and none should be set by hand: an account suspension reported to Sober
([#2566](https://github.com/vinegarhq/sober/issues/2566)) came with them, although the cause was
never settled. Sober's FAQ says ordinary use is very rarely moderated.

## Signing in

The password form can hang on "Verifying you're not a robot"
([#2282](https://github.com/vinegarhq/sober/issues/2282), reported on Hyprland and on NixOS). The
workaround several users confirm: sign in to Roblox in the browser, choose **Quick Login** in Sober,
and type its code in the browser.

The one-time code by e-mail leads to a "Press and hold" challenge, which answered "Please try again"
here (27/12/2026); Quick Login should avoid it, still to be confirmed. A suspect, not proven:
the router's ad block answers nothing for `client.perimeterx.net`, a host of that kind of challenge.

Chat needs an age check on every account, and only links similar age groups. Two people far apart in
age have to become **Trusted Connections** first
([Roblox, November 2025](https://about.roblox.com/newsroom/2025/11/roblox-requires-age-checks-limits-minor-and-adult-chat)).

## When it breaks

Known upstream on 22/12/2026; none of it reproduced here yet:

- **A crash or `OutOfMemory`**: set `use_opengl` to `true` in Sober's settings (right click on its
  launcher entry), which leaves Vulkan.
- **A crash when joining, with `TlsVerificationFail`**:
  [#2606](https://github.com/vinegarhq/sober/issues/2606), open, on the GNOME 51 runtime.
- **A GPU hang on Intel UHD 620**: [#1849](https://github.com/vinegarhq/sober/issues/1849), solved by
  its author with `i915.enable_psr2_sel_fetch=0 i915.reset=1`. Not set here without the symptom.
- **Settings gone wrong**: delete `config.json`; Sober writes the defaults and the next `rebuild`
  merges the declared key again.
