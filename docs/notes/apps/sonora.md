# Sonora: every music source in one native player

Module [`modules/home/apps/sonora.nix`](../../../modules/home/apps/sonora.nix), package
`pkgs.unstable.sonora` from nixpkgs. Upstream: <https://github.com/sonorahq/sonora>.

## Why it is here

One app for what I listen to: Spotify, YouTube Music, my Jellyfin and the files in `~/Music`. It is
native (Rust on GPUI, the toolkit of Zed) and GPL-3.0, and it plays Spotify through Soloist, which
my account needs ([below](#spotify-plays-through-soloist)). Chosen on 30/12/2026 from the source, the
package and the issue tracker, before any daily use here.

MEASURED on 30/12/2026, in a headless sway with its own home and no audio: 107 MiB of PSS on the
sign-in screen, a file from `~/Music` played, and its title and cover reached MPRIS. In real use the
same day, with three services signed in and Spotify playing: 294 MiB, plus 57 MiB for Soloist.

| Point                  | Sonora 0.55                                      | Spotifast 0.19                 |
| ---------------------- | ------------------------------------------------ | ------------------------------ |
| Sources                | Spotify, YouTube Music, Jellyfin, files and more | Spotify and local files        |
| Package                | nixpkgs-unstable, a cache hit                    | vendored here, with a bump     |
| Sign-ins               | files with mode 0600                             | the Secret Service             |
| Podcasts               | not yet ([#2217][podcasts])                      | yes                            |
| Equalizer with Soloist | local files only                                 | yes, on PipeWire               |
| Open bugs (30/12/2026) | 10                                               | 79                             |

[podcasts]: https://github.com/sonorahq/sonora/issues/2217

## Where the package comes from

nixpkgs-unstable, step 2 of the [README's ladder](../../../README.md#where-does-it-come-from): stable
does not have it, and one of its nixpkgs maintainers is the upstream author. The upstream flake was
rejected: it adds an input, a toolchain overlay and a third-party binary cache to trust, to be a
few days newer. Its home-manager module lives only there, so the merge below is ours.

WebKitGTK comes in the closure for the sign-in pages, and YouTube playback may load a hidden page
in it. The interface itself is not a web page.

## What Nix owns

`~/.config/sonora/settings.toml` is rewritten by the app, so Nix does not own the file (rule 14).
An activation merges three keys into it and leaves the rest alone; a file it cannot parse is left as
is, with a warning.

- **`general.language = "en-US"`**: the interface is in English whatever the locale says.
- **`appearance.theme = "dotfiles"`**: the theme generated from `my.theme.palette`, so it follows a
  `my.theme.name` switch on the next rebuild. "Adaptive theme" must stay off, which is the default:
  it tints the palette with the cover.
- **`library.folders`**: the music folder of `xdg.userDirs`. The list is replaced, not joined, so a
  folder added in the app is gone at the next rebuild. Add it in the module.

A key equal to the app's default does not belong there: the app writes only what differs, so it
would be dropped on every save and added back on every rebuild. In-app update checks are already off
for a package manager's copy.

The theme is a real file because the app skipped symlinks until 0.55.2.

## The sign-ins, by hand once

State, so not declared (rule 6). Settings holds one account per service. The first screen has a
box, ticked by default, that sends one installation report (version and OS): untick it.

- **YouTube Music** signs in through Google's page, in a window of its own.
- **Jellyfin** takes the server's address and a user.
- **They are plain files.** `~/.local/share/sonora/accounts/<service>/credentials.json`, mode 0600
  and outside the keyring ([#2600](https://github.com/sonorahq/sonora/issues/2600)). The desk has no
  LUKS ([0006](../../decisions/0006-no-disk-encryption.md)), so whoever takes the disk takes the
  sessions: if that happens, sign out everywhere from each service's account page.

## A huge YouTube playlist gets the network blocked

On 30/12/2026, minutes after the YouTube Music sign-in, opening three playlists (2,891, 2,341 and
1,086 tracks) made Sonora 0.55.0 send about 3,600 searches in one minute. Google answered 403 with its
"sorry" page, which is a block on the public IP, and the app kept asking, some 190 to 320 times a
minute, for over 15 minutes and with Spotify as the source being played.

The cause is in its YouTube library (`swap_playable`): for every track that is a music VIDEO, it
searches for the matching song, six at a time, with nothing that stops the queue once Google refuses.
The development version read that day still does it, so a newer Sonora is not the fix.

- **When it happens**: quit it from the tray (closing the window keeps it running), and wait before
  opening YouTube Music again. `grep -c "sorry page" ~/.local/state/sonora/sonora.log` shows whether
  it is still being refused.
- **Until upstream fixes it**: open small playlists and albums, not the ones with thousands of tracks.

## Spotify plays through Soloist

Spotify refuses `librespot` the audio key for many accounts, new AND old (the log says
`error audio key 0 1`), tracked in
[librespot#1649](https://github.com/librespot-org/librespot/issues/1649). It hit this account on
24/10/2026. Sign-in, the library and search work; only the sound is refused.

[Soloist](https://github.com/spotify/soloist), Spotify's OFFICIAL headless Connect receiver, gets its
keys through Spotify's own engine, so it plays. Sonora downloads it, runs it as a child process and
fetches new builds itself, which matters because each one EXPIRES 90 days after it is made.

- **Confirmed on this account** on 30/12/2026: `librespot` was refused the key, and within a minute
  Sonora had installed Soloist 2.1.1.22, paired it by itself and was playing. Tracks start in about
  half a second to one second.
- **On NixOS** the package starts it through a launcher that supplies the loader, `libpipewire` and
  PipeWire's `client.conf`. Without those two, Soloist plays into a dummy driver and pauses some
  20 ms after every play (seen here on 22/11/2026, with spotifast).
- **The API key** comes from the Soloist page of Spotify's developer dashboard (Premium only). The
  Bitwarden item `Spotify Soloist API Key` keeps the copy to paste.
- **Pairing** happens by itself after the key, or from the phone's Spotify app when that fails. The
  phone route needs UDP 5353 and the TCP port the setup shows, which the firewall closes: open it
  only for that minute (`iptables -I nixos-fw -p tcp --dport <port> -j nixos-fw-accept`, then `-D`).
- **Known bugs**, open on 30/12/2026: play answered with a 403 while Soloist is idle
  ([#1956](https://github.com/sonorahq/sonora/issues/1956), starting the song on the phone works
  around it), Next taking 3 to 4 s ([#2322](https://github.com/sonorahq/sonora/issues/2322)) and
  about 20 s with no answer after launch ([#2323](https://github.com/sonorahq/sonora/issues/2323)).
- **The log** is `~/.local/state/sonora/sonora.log`; `SONORA_LOG=debug` adds what Soloist says.

## Around it

- **Media controls.** It registers MPRIS as `sonora` with a `DesktopEntry` equal to its `app_id`, so
  the shell drives it and finds its window with no rule of its own
  ([quickshell.md](../desktop/quickshell.md#audio-and-media)).
- **No autostart.** It has no tray-only flag. Closing the window keeps it playing in the tray.
- **The tray icon turns itself off.** Started with no tray on the bus, the app writes
  `tray_icon = false` and stays that way (seen on 30/12/2026). If the icon is gone after a start
  with the bar down, turn it back on in Settings.
- **Audio files** still open in mpv ([apps-and-mime.md](apps-and-mime.md)): a double click plays one
  file, and Sonora is for the library.

## What it replaced

- **Spotifast**, 24/10 to 30/12/2026: a native Spotify client, vendored in `pkgs/`, on its own
  Soloist since 22/11. It did one source, and did it well, so it is the way back if Soloist
  misbehaves in Sonora: revert the commit that brought this page.
- **Pear Desktop**, until 30/12/2026: YouTube Music in Electron, from nixpkgs. Its in-player ad
  blocker has no switch to declare here, and whether Sonora plays ads was not checked.
- **The CEF client themed by spicetify**, until 24/10/2026, plus three overlays that existed only
  to make CEF open. The 4145 restarts it caused are in [autostart.md](../desktop/autostart.md).
