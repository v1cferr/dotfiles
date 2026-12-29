# zap-bridge: the WhatsApp group bridge for my Orca bot

`modules/home/services/zap-bridge.nix`, imported only by the desk (`hosts/ex-b560m-v5/home.nix`).
[zap-bridge](https://github.com/v1cferr/zap-bridge) keeps a linked WhatsApp device, stores the
messages of the allowed groups, forwards a `/zap` call to my Orca bot's webhook and serves an HTTP
API on `127.0.0.1:8787`. The app lives in its own repo; this module is only the DEPLOY, pinned by
the `zap-bridge` flake input.

## Why a user service, from the app's own module

- It needs no privilege: it talks to WhatsApp, listens on loopback and writes under my XDG
  directories. So it is a systemd **user** unit, from the app's Home Manager module
  (`homeManagerModules.default`), not a unit written here.
- The restart policy is the app's and stays untouched: restart on failure after 60 s, at most 5
  starts in 30 minutes, and never on exit status 3, since fast reconnect loops raise WhatsApp's ban
  risk.
- Desk only: `users.users.v1cferr.linger = true` lives in `hosts/ex-b560m-v5/roles.nix`, so the
  unit comes up at boot with no login, and the linked session is on this machine. On the laptop it
  would only fail for lack of a config.
- The input follows this repo's `nixpkgs`: it is a static pure-Go binary (`CGO_ENABLED=0`), so
  nothing benchmarked depends on the upstream lock.

## What stays by hand

None of the three is declared, because each is a secret or a device link:

| Path                                 | What                                                    |
| ------------------------------------ | ------------------------------------------------------- |
| `~/.config/zap-bridge/config.toml`   | groups, senders, prefix; chmod 600, at the XDG default  |
| `~/.config/zap-bridge/env`           | `ZAP_BRIDGE_WEBHOOK_URL=...`, the secret; chmod 600     |
| `~/.local/state/zap-bridge/`         | the linked WhatsApp session and the message databases   |

The env file is passed as a string (`"-/home/v1cferr/.config/zap-bridge/env"`), never a Nix path,
so the secret is not copied into the store. Both `~/.config/zap-bridge` and
`~/.local/state/zap-bridge` are in the persistence list (`modules/home/persistence.nix`).

The whisper.cpp model for audio and video transcripts is downloaded by hand into
`~/.local/state/zap-bridge/models/ggml-small.bin` (466 MB, see the app's README). `whisperModel`
points at it as a string, so the file is never copied into the store and the build does not need it;
until it exists, media gets no transcript.

## career-intel: the job posting CLI

The same module puts `career-intel` on my PATH, from the same input
(`packages.<system>.career-intel`, added upstream in PR #10, pinned here on 12/12/2026). It is a
Python command-line tool the bot's `career-intel` skill calls to resolve public job postings,
verify extractions against their source text and score them against my career profile. It is not a
service: no unit, no listener. `withJobSpy` stays at its default (off), so the Indeed/Glassdoor
source is not even built in.

Nothing about it is declared beyond the package, because the rest is optional or belongs to the bot:

| Path                                                | What                                                 |
| --------------------------------------------------- | ---------------------------------------------------- |
| `~/.config/career-intel/config.toml`                | optional, every key has a default; copy the example  |
| `~/.local/state/career-intel/`                      | `career.db` and the request inbox, made by the tool  |
| `~/.orca/bots/zapfast/skills/career-intel/SKILL.md` | the skill, copied from the app's repo                |

Both directories are in the persistence list. The example config, the skill and the exact command
forms to allow in the bot's permissions are in the app's
[`tools/career-intel`](https://github.com/v1cferr/zap-bridge/tree/main/tools/career-intel).

```sh
career-intel status # database counts, fetch policy and recent events
```

## Exit status 3: re-link, do not restart

Status 3 means the session was logged out or replaced. The unit stays down on purpose, and one
command links it again:

```sh
zap-relink # stops the unit, shows the QR, starts it and waits for "connected"
```

It sets the old `session.db` aside in `old-session-<date>/` and puts it back if the login does not
finish. `messages.db` is not touched. `zap-bridge login` alone answers "Already linked" and shows no
QR whenever a session is stored: that is not an error, it means the unit only has to be started.

**A drop is announced on the phone.** WhatsApp removed the device on 24/12/2026 at 13:50 and nobody
noticed until 29/12/2026. Nothing written in between was in `messages.db` after the re-link, so the
bot does not know those messages. `OnFailure` now starts `zap-bridge-alert`, which pushes through
`notify`: at most once a day, because each rebuild starts the failed unit again (3 times on
29/12/2026), and with another text when the unit failed for any other reason.

## Checking it

```sh
systemctl --user status zap-bridge
curl -s 127.0.0.1:8787/healthz # {"connected":true,"ok":true}
journalctl --user -u zap-bridge -f
```

Until 08/12/2026 it ran as a transient `systemd-run --user --unit=zap-bridge` unit, which a reboot
dropped. The first switch to this module has to stop that unit first (same name).
