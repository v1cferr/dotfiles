# ZapFast: WhatsApp without a browser tab

`modules/home/apps/zapfast.nix`, package [`pkgs/zapfast/`](../../../pkgs/zapfast/package.nix). Upstream: <https://github.com/crmne/zapfast>.

## Why it is here

WhatsApp Web in the browser took ~1.1 GB and several seconds to open. ZapFast is native
(Rust + egui) and talks the WhatsApp protocol itself through `whatsapp-rust`, linked to the phone as
a companion device, the same slot WhatsApp Web uses. Upstream claims under a second to open and
~150 to 200 MB idle.

It has no voice or video calls. Calls stay on the phone or on WhatsApp Web in Zen.

## The ban risk, and why it was accepted

Any unofficial client breaks WhatsApp's terms, and the README says so itself: it "could get an
account suspended". What the evidence says (13/10/2026):

- Bans hit automation and suspicious signals: new accounts, VoIP numbers, emulators, messaging
  non-contacts, bulk sending. The whatsmeow bridge (mautrix-whatsapp, Beeper), the same kind of
  client, documents that plain use "shouldn't cause any bans".
- ZapFast's issue tracker had zero ban reports when this was added.
- Realistic worst case for an old personal number used by hand: the linked device is logged out,
  or a temporary suspension.

Low, not zero. Accepted for the RAM and the startup time.

## Rules that keep the risk low

- Never script or automate it. No bots, no bulk messages.
- Open WhatsApp on the phone at least once every 14 days, or linked devices get logged out.
- At the first warning from WhatsApp: unlink ZapFast (phone, Settings > Linked devices > ZapFast >
  Log out) and go back to WhatsApp Web in Zen. To uninstall, drop the import and the
  `pkgs/zapfast` package.

## Always up on the desk, for the Orca bot

The Orca bot reads ZapFast's encrypted archive (`~/.local/state/zapfast/accounts/1/archive.db`) as
context, so the archive is only as fresh as the app is open. On 16/12/2026 the session ended at
22:44 with ZapFast in it, nobody opened it on 17/12, and the archive went a day stale.

`modules/home/services/zapfast-watch.nix`, imported only by the desk, turns on the autostart panel's
unit (`autostart-zapfast`, see [`autostart.md`](../desktop/autostart.md)). It opens with
`--start-hidden`, so login shows only the tray icon, and `ExecCondition` skips the launch when a
copy started from the launcher is already up, so there is never a second instance.

`Restart=on-failure`, not `always`: a crash (a panic exits 101) or a kill comes back in 5 s, but a
deliberate Quit from the tray or `zapfast quit` stays quit until the next login. Closing the window
does not quit it, it only hides it in the tray. `RemainAfterExit` does not get in the way of the
restart (measured on 18/12/2026 with a transient unit). The panel's brake still holds: 3 starts in
5 min and the unit stays failed, visible in `systemctl --user --failed`.

### The watch: a push when the archive goes stale

The restart covers a crash, not a deliberate quit, nor a copy opened from the launcher after one
(that copy lives in its own scope, outside the unit). The `zapfast-watch` timer covers the rest:
every 30 min from 08:00 to 23:00 it pushes through `notify` (ntfy) when ZapFast is not running, or
when the newer of `archive.db` and `archive.db-wal` was not written in 3 h. One push per problem:
`~/.local/state/zapfast-watch/<down|stale>` marks a push already sent, and the file goes away when
the problem clears. A down app does not also report a stale archive. A failed push leaves no mark,
so the next run tries again.

A quiet night can trip the 3 h at 08:00 with nothing wrong; if that gets noisy, the first check
moves later instead of the threshold growing.

### What tells you the sync is healthy

ZapFast has no status command, so the signals are its files (read on 18/12/2026, 0.22.1):

- `~/.local/state/zapfast/zapfast.log` (the previous run in `zapfast.previous.log`): `link:
  connecting` then `link: connected` on every (re)connection, `offline resume armed: N item(s)`
  when it catches up after a gap, and `history reload: archived added=N` as history lands in the
  archive. A `link: connecting` with no `connected` after it is a dead link.
- `~/.local/state/zapfast/panic.log`: one line per panic, with the version.
- The archive's own mtimes, which is what the watch reads. The many `WARN whatsapp_rust::download`
  and sticker `MediaFailure` lines are media fetches, not the link.

## Sending a video: `wa-video`

ZapFast sends a file exactly as it is, and WhatsApp only takes H.264 video within a size limit.
An OBS recording here is AV1, 2560x1440 at 180 fps, ~50 Mb/s (393 MB for one minute on
29/11/2026), so the send fails with nothing but "an operation failed; details are shown in the
window" in the journal. Picking it through the attach button or pasting it makes no difference.
Pasting a video with Ctrl+V does not even try: egui only reads text from the clipboard and logs
`Wayland paste error: the clipboard holds no text`.

`wa-video <file>...` writes `<name> whatsapp.mp4` next to each original: H.264 High + AAC, the
longer side at most 1920 px (so a portrait DP-2 recording stays portrait), at most 30 fps, moov
up front. That minute came out at 46 MB.

## The file dialog needs libdbus

"Send files" and every other picker go through `rfd` 0.17, whose portal backend dlopens
`libdbus-1.so`. Without it on the wrapper's `LD_LIBRARY_PATH`, rfd falls back to `zenity`, which is
not installed, and the click does nothing: no portal call, no error in the journal. Until
12/12/2026 the wrapper carried only upstream's list, so no file could be picked. `dbus` is on that
list now; it was measured with `dbus-monitor` (no `FileChooser` call before, one after).

## Updating

`update`/`upgrade` does it: `zapfast-bump` (the package's `passthru.updateScript`, see
[docs/notes/repo/version-bumps.md](../repo/version-bumps.md)) reads the tag from a HEAD on
`/releases/latest` and the sha256 from the release's `checksums.txt`, so a no-op costs no download.

The nightly update in CI (`.github/workflows/cache.yml`) runs the same bump on `main`, so a release
reaches the repo within a day with no hand on it (0.22.0 on 10/12/2026, 0.22.1 on 17/12/2026, both
`github-actions[bot]`). Reaching the running app still takes a `rebuild`, and then a new login or
a quit and reopen: the autostart unit is `keep-old`, so a switch never restarts a live ZapFast.

## Why the release binary and not the flake

It was the upstream flake (input `zapfast`, following `nixpkgs-unstable`) until 24/10/2026. That
flake has no binary cache, and the follows would have missed one anyway, so EVERY bump compiled
Rust: 8m44s of a 9m43s rebuild on 24/10. The `x86_64-unknown-linux-gnu` tarball needs nothing
built. It links only `libpipewire`, `libasound`, `libstdc++` and glibc 2.39, so `autoPatchelfHook`
covers it, and the Wayland, X11 and GL libraries it dlopens go on the wrapper's `LD_LIBRARY_PATH`,
the same list upstream's flake wraps. The cost is trusting upstream's CI build instead of
compiling the source.

Two things are left out of the tarball. `zapfast-portable.txt` turns on the in-app updater, which
would try to rewrite the store. The `contrib/omarchy` hook themes another distro.

**It is built WHOLE from unstable** (`final.unstable.callPackage` in `flake/overlays.nix`), for
the same reason the flake followed unstable. The session exports unstable's `alsa-lib` in
`LD_LIBRARY_PATH`, so a binary on 26.05's glibc 2.42 dies on `GLIBC_2.43 not found`. Moving only
glibc to unstable was worse: the wrapper's 26.05 Wayland/X11 libraries under glibc 2.44 aborted
with `stack smashing detected`, even on `--version`. One nixpkgs for the whole package fixes both.
