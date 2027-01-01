# notes

One page per module, holding what used to live in its header block: **why the module is the
way it is**, the measurements behind each number, and what was tried and rejected.

## Why this folder exists

Rule 2 used to allow a header block "as long as it needs to be". Measured on 16/08/2026, that
had grown into **6062 comment lines out of 16634** across the tree, 36%, with one module
(`modules/home/shell/claude-code.nix`) carrying a **123-line header**. A header that long stops being
documentation and becomes a wall you scroll past to reach the code. Worse, none of that
reasoning was reachable from `docs/`: to find out why Caddy has a jail, you had to already know
to open `modules/nixos/services/caddy.nix`.

So the reasoning moved here instead of being deleted. The module keeps a 2-line header that says
what it is and points at its page. After the sweep the tree is at **1601 comment lines out of
13299**, 12%, and no comment anywhere runs longer than 2 lines.

**Nothing was deleted.** Every measurement, every rejected alternative and every correction that
was in a header is on one of these pages. If you find something here that the code no longer
does, that is rule 16 and the page is the bug.

## How it relates to the rest of docs/

| Folder                       | Question it answers                                                           |
| ---------------------------- | ----------------------------------------------------------------------------- |
| [`../history/`](../history/) | "What happened on that day, and what did I learn?" Chronological, append-only |
| `notes/` (here)              | "Why is THIS module like this, right now?" One page per module, kept current  |
| [`../guides/`](../guides/)   | "What do I type to redo this by hand?" Steps outside Nix's reach              |

The history is a diary and keeps its entries even when they go stale, because a diary that gets
edited stops being evidence. These notes are the opposite: they describe the CURRENT state, and
rule 16 applies in full, so a note that stops being true is a bug.

## Conventions

- **Grouped by SUBJECT, not by repo path.** A mirror of the tree was measured and rejected: 30 of
  the 93 pages name files on both sides of the `modules/nixos/` and `modules/home/` boundary
  (claude-code, monitors, theme, restic, vpn, fonts and others), and 58 name two or
  more modules. They cross because the ARTIFACT crosses, so a mirror would have to split a third
  of the pages or file them under a half-truth. The folder answers "where would I go looking",
  which is the question a reader actually has.

  The count is a module path written anywhere in the page (re-measured 13/10/2026; it was 16 of
  51 on 16/08, the same third). Counting only the modules whose 2-line header points AT the page
  gives 13 of 74 instead, but it misses theme, vpn and fonts, which plainly span both sides.
- **The file name mirrors the module**, so `modules/nixos/services/caddy.nix` becomes
  `network/caddy.md`. When a page covers several modules it takes the name of the SUBJECT
  (`desktop-plumbing.md`, `apps-and-mime.md`).
- **A page is created only when there is something to say.** A module whose header compresses to
  2 lines with nothing lost does not get a page.
- **The module points here, never the other way around.** The pointer lives in the 2-line header,
  and [`repo/link-checker.md`](repo/link-checker.md) is what keeps those pointers honest: a broken
  one fails `nix flake check`.

## The pages

### boot-and-storage

| Page                                                   | What you would come here asking                                             |
| ------------------------------------------------------ | --------------------------------------------------------------------------- |
| [boot](boot-and-storage/boot.md)                       | Limine, the Secure Boot trust chain, and what it does NOT protect           |
| [disko](boot-and-storage/disko.md)                     | the subvolume layout, and why the swapfile belongs to the host              |
| [btrfs](boot-and-storage/btrfs.md)                     | the scrub, the alarm, the reclaim, and why fstrim is off                    |
| [btrbk](boot-and-storage/btrbk.md)                     | the local snapshots, which are NOT a backup                                 |
| [restic](boot-and-storage/restic.md)                   | why the backup is gone, the frozen repos, and `~/Drive`                     |
| [disk-hygiene](boot-and-storage/disk-hygiene.md)       | the space alarm that names the biggest consumers                            |
| [downloads-tidy](boot-and-storage/downloads-tidy.md)   | `~/Downloads` as an inbox, sorted by type every 30 min                      |
| [disk-insight](boot-and-storage/disk-insight.md)       | the size trend, the usage sampler, and why not atime                        |
| [impermanence](boot-and-storage/impermanence.md)       | the home persistence list written before the switch, and `persist-diff`     |
| [games-disk](boot-and-storage/games-disk.md)           | one game install shared with Windows, and the `force` option that stays off |
| [shutdown](boot-and-storage/shutdown.md)               | why the machine takes that long to go down                                  |
| [disk-encryption](boot-and-storage/disk-encryption.md) | LUKS with TPM unlock: why, the design, how to convert (planned, not done)   |

### hardware

| Page                                                               | What you would come here asking                                                                    |
| ------------------------------------------------------------------ | -------------------------------------------------------------------------------------------------- |
| [gpu](hardware/gpu.md)                                             | the Arc B580 on `xe`, and why the driver stack must NOT go unstable                                |
| [gpu-rgb](hardware/gpu-rgb.md)                                     | the Steel Legend's LED, the bus everyone assumed wrong, and when to delete the patches             |
| [peripheral-rgb](hardware/peripheral-rgb.md)                       | the keyboard's and the mouse's LEDs: why their look is declared and never saved from the device    |
| [fans](hardware/fans.md)                                           | the Arc's fan that was supposed to be uncontrollable, the PCODE path, and the firmware red herring |
| [monitors](hardware/monitors.md)                                   | the connector SSOT, and why it lives on the system side                                            |
| [fonts](hardware/fonts.md)                                         | the UI font SSOT, and the fallback coverage                                                        |
| [mouse](hardware/mouse.md)                                         | the MX Master, the boot race, and the gestures                                                     |
| [razer](hardware/razer.md)                                         | the DeathAdder's DPI OSD, and why openrazer does not build on 7.x                                  |
| [android](hardware/android.md)                                     | pairing the phone over wireless ADB, and why SFTP could not clean it                               |
| [android-iac](hardware/android-iac.md)                             | Android devices' posture read over ADB: what it can see, the statuses, what never enters the repo  |
| [wear-os](hardware/wear-os.md)                                     | the watch: what ADB sees on Wear OS, ntfy on the wrist, Home Assistant's boundary                  |
| [oom](hardware/oom.md)                                             | earlyoom, and the three traps in its regex                                                         |
| [power-and-memory-baseline](hardware/power-and-memory-baseline.md) | the 18/10/2026 audit: where the RAM goes, what was kept and why, what is still unmeasured          |
| [power](hardware/power.md)                                         | Balanced, Gaming and Eco: power-profiles-daemon, its holds, and the laptop on AC and on battery    |
| [power-loss](hardware/power-loss.md)                               | what survives a power cut, the report after one, and the UPS shortlist                             |
| [webcam](hardware/webcam.md)                                       | the UVC `-71`, everything it is NOT, and the one test left                                         |
| [fingerprint](hardware/fingerprint.md)                             | the T480s reader through python-validity, and why stock fprintd sees nothing                       |

### network

| Page                                          | What you would come here asking                                                      |
| --------------------------------------------- | ------------------------------------------------------------------------------------ |
| [network](network/network.md)                 | the firewall by SOURCE, the DDNS that moved to the router, fail2ban, the FAI gateway |
| [exposure](network/exposure.md)               | the house seen from outside: open ports and the sshd, weekly                         |
| [router-log](network/router-log.md)           | the router's syslog kept here 30 days: who may send it, and why the order matters    |
| [vpn](network/vpn.md)                         | FAI (nxBender) and UFSCar (openconnect), always split-tunnel                         |
| [laptop-tunnel](network/laptop-tunnel.md)     | the t480s's WireGuard on the road: network changes, login pages                      |
| [ssh](network/ssh.md)                         | the exposed SSH, the hosts, and reaching the FAI workstation                         |
| [sunshine](network/sunshine.md)               | remote access, the black screen, and why dpms is forbidden                           |
| [caddy](network/caddy.md)                     | the reverse proxy, the auto-gate, `client_ip` vs `remote_ip`                         |
| [tunnel](network/tunnel.md)                   | the Cloudflare Tunnel behind Access, the MCP portal, what is NOT in git              |
| [mcp-portal](network/mcp-portal.md)           | the remote MCP servers: what is exposed, its hourly check, adding one                |
| [mcp-page](network/mcp-page.md)               | mcps.v1cferr.dev: every MCP server, who uses it and its state                        |
| [fai-workstation](network/fai-workstation.md) | the host SSOT, Wake-on-LAN, and the rclone mount                                     |

### desktop

| Page                                            | What you would come here asking                                                         |
| ----------------------------------------------- | --------------------------------------------------------------------------------------- |
| [desktop](desktop/desktop.md)                   | Hyprland, the autologin trade, the portals, the keyring                                 |
| [hypr](desktop/hypr.md)                         | the Lua config, the helper scripts, the remote-access safety net                        |
| [keybinds](desktop/keybinds.md)                 | every bind, and why the cheatsheet is generated from them                               |
| [quickshell](desktop/quickshell.md)             | the shell in QML, and the 758 MiB XEmbed bridge                                         |
| [bar](desktop/bar.md)                           | the bar and its popovers, the VPN probe, the holiday table                              |
| [hyprglass](desktop/hyprglass.md)               | the Liquid Glass plugin: the pinned build, the presets, turning it on and off           |
| [performance](desktop/performance.md)           | what the desktop costs, and the A/B bench of blur and animations that measures it       |
| [nixos-center](desktop/nixos-center.md)         | the shell's one panel: tiles, levels, notifications, the session, the toasts            |
| [island](desktop/island.md)                     | the capsule around the logo: one event at a time, its priorities and what it replaced   |
| [dash](desktop/dash.md)                         | the glance band on the standing monitor: vitals, month, CI pages                        |
| [glance-feed](desktop/glance-feed.md)           | the SQLite network cache: fetch only what changed, paint from disk at boot              |
| [lockscreen](desktop/lockscreen.md)             | the QML lock (Quickshell), hyprlock as its fallback, hypridle, and the hardware lessons |
| [vault](desktop/vault.md)                       | sensitive apps hide on session lock and ask for the password again after unlock         |
| [weather](desktop/weather.md)                   | one source for the bar and the lock, and the icon-by-regex trap                         |
| [theme](desktop/theme.md)                       | dark mode, Kvantum, the Win11 icons, the palette SSOT                                   |
| [autostart](desktop/autostart.md)               | what opens at login, and Spotify's 4145 restarts                                        |
| [hyprsunset](desktop/hyprsunset.md)             | the blue light curve, and why 13 steps                                                  |
| [backlight](desktop/backlight.md)               | DDC/CI on both panels, the 10000 K that faked a broken filter                           |
| [touchpad](desktop/touchpad.md)                 | the laptop touchpad: always on, the scroll, the gestures                                |
| [desktop-plumbing](desktop/desktop-plumbing.md) | the polkit agent, XDG associations, the cheatsheet, clipboard-push                      |
| [wallpaper](desktop/wallpaper.md)               | hyprpaper and Skwd-wall: the pools, live wallpapers, the state and the fallback         |
| [vicinae](desktop/vicinae.md)                   | the launcher, the clipboard history, the command palette                                |
| [spellcheck](desktop/spellcheck.md)             | English and pt-BR in every app: one list, one layer per app family                      |

### apps

| Page                                                 | What you would come here asking                                                             |
| ---------------------------------------------------- | ------------------------------------------------------------------------------------------- |
| [dolphin](apps/dolphin.md)                           | the ViewMode enum trap, and the Windows Explorer parity                                     |
| [recoll](apps/recoll.md)                             | searching by content, and why the index must never see a secret                             |
| [dropbox](apps/dropbox.md)                           | the tray icon's cost, and 10 days of syncing nothing                                        |
| [orca](apps/orca.md)                                 | the agentic development environment, and the one setting that matters                       |
| [zed](apps/zed.md)                                   | the editor, its merged settings and the agents over ACP                                     |
| [opencode](apps/opencode.md)                         | OpenRouter only, zero data retention, with ask-first permissions                            |
| [hermes](apps/hermes.md)                             | the everyday agent as its own user, the provider chain, and the firewall                    |
| [claude-code](apps/claude-code.md)                   | two accounts, one archive, and the rules every project inherits                             |
| [codex](apps/codex.md)                               | the declared config as the system layer, and why the settings option is left empty          |
| [antigravity-cli](apps/antigravity-cli.md)           | why `agy` and not gemini-cli, and the symlink this one clobbers                             |
| [antigravity-ide](apps/antigravity-ide.md)           | unstable's recipe on Google's tarball, and the version hidden in the url                    |
| [basic-memory](apps/basic-memory.md)                 | two memory servers split at the FAI boundary, uv2nix, and why HTTP and not stdio            |
| [context-sync](apps/context-sync.md)                 | exports that land are imported and classified on their own; a daily freshness push          |
| [azure-mcp](apps/azure-mcp.md)                       | the Azure MCP server, FAI only                                                              |
| [flameshot](apps/flameshot.md)                       | the v14 keyboard flow, and the duplicated bar                                               |
| [livecaptions](apps/livecaptions.md)                 | live English captions for any audio, and why not a browser add-on                           |
| [screenrec](apps/screenrec.md)                       | recording a monitor or a region by keyboard, MP4 with GIF on demand, and why not the portal |
| [curseforge](apps/curseforge.md)                     | the repackaged AppImage, and why the schemes are declared                                   |
| [curseforge-fix-perms](apps/curseforge-fix-perms.md) | the `+x` the app loses, and why ELF magic and not names                                     |
| [wow-addons](apps/wow-addons.md)                     | WoW Forever add-ons as a versioned list, instawow, and the CurseForge key                   |
| [fai-meet](apps/fai-meet.md)                         | the FAI's meeting recorder, on demand only (`fai-meet-latest`), never installed             |
| [hydralauncher](apps/hydralauncher.md)               | the game launcher on upstream's latest, its download sources declared, and its login scheme |
| [umu-games](apps/umu-games.md)                       | Wine games through umu: a prefix each, `game <program>` and its launcher entries            |
| [sober](apps/sober.md)                               | Roblox on the laptop: the Flatpak exception, signing in, and what to try when it breaks     |
| [mega](apps/mega.md)                                 | megatools, the quota, and why the loop waits                                                |
| [sonora](apps/sonora.md)                             | one native player for every music source, Soloist, and the keys Nix owns in its settings    |
| [discord](apps/discord.md)                           | the text look through Vencord, and waiting for the native client                            |
| [craft-apps](apps/craft-apps.md)                     | PdfCraft and the office three on one builder, the alpha caveat, the formats left behind     |
| [apps-and-mime](apps/apps-and-mime.md)               | media, office, MangoHud, OpenAL, and the CANONICAL mimetype                                 |
| [zen](apps/zen.md)                                   | the launch guard, and the NSS check that had to be written backwards                        |
| [web-apps](apps/web-apps.md)                         | sites lighter than their vendor app, one list, Chrome PWA or a Zen profile with tabs        |
| [crypto](apps/crypto.md)                             | Stack Wallet and Bisq 2, the threat model with no LUKS, and the first purchase              |
| [fastfetch](apps/fastfetch.md)                       | boxes drawn from the key, and a donut.c-style logo rendered at build time                   |

### services

| Page                                           | What you would come here asking                                          |
| ---------------------------------------------- | ------------------------------------------------------------------------ |
| [service-toggles](services/service-toggles.md) | the optional-service list, and why it is centralized                     |
| [jellyfin](services/jellyfin.md)               | the media library, its fence, the UMask override, DLNA on the TV         |
| [jellyfin-tv](services/jellyfin-tv.md)         | what the living room TV plays, and testing it from here                  |
| [llama-swap](services/llama-swap.md)           | local models on demand, and why llama.cpp replaced Ollama                |
| [opencommerce](services/opencommerce.md)       | my commerce gateway for Hermes, and its remote read-only profile         |
| [duo](services/duo.md)                         | the compose stack declared in Nix, and the three Docker traps            |
| [grad-radar](services/grad-radar.md)           | the stack at boot, and the monitor chain's order                         |
| [credit-radar](services/credit-radar.md)       | why the most sensitive service never leaves the house                    |
| [docker-prune](services/docker-prune.md)       | the 11 GB with no ceiling, and the two options that destroy data         |
| [phone-sync](services/phone-sync.md)           | why Syncthing for the phone's photos, and the Revert button that deletes |
| [libvirt](services/libvirt.md)                 | the KVM sandbox, and the three wiki steps that are wrong on 26.05        |
| [cockpit](services/cockpit.md)                 | start/stop from the browser, and stop versus toggle                      |
| [beszel](services/beszel.md)                   | the resource history Cockpit cannot keep, and the pairing step           |
| [zap-bridge](services/zap-bridge.md)           | the WhatsApp bridge for the Orca bot, its hand-made secrets, exit 3      |
| [home-assistant](services/home-assistant.md)   | the daily update to the newest stable release, and why not Watchtower    |
| [hub-fai-sync](services/hub-fai-sync.md)       | the weekly read-only drift check of the hub's FAI project cards          |

### repo

| Page                                           | What you would come here asking                                                    |
| ---------------------------------------------- | ---------------------------------------------------------------------------------- |
| [flake](repo/flake.md)                         | the inputs, the overlays, and the quality gate                                     |
| [core](repo/core.md)                           | Nix settings, the GC, locale, and why each ceiling is that number                  |
| [packages](repo/packages.md)                   | what is installed and why, per package                                             |
| [shell](repo/shell.md)                         | zsh, the aliases, and the `NH_FLAKE` trap                                          |
| [secrets](repo/secrets.md)                     | sops-nix, Bitwarden, and the two recipients                                        |
| [version-bumps](repo/version-bumps.md)         | the three-layer version strategy, and the four bump scripts                        |
| [nix-cache](repo/nix-cache.md)                 | the private R2 cache CI fills nightly, so `upgrade` downloads instead of compiling |
| [remote-builds](repo/remote-builds.md)         | the desk compiles for the t480s, which never does; the cache comes first           |
| [outdated](repo/outdated.md)                   | every declared package, its layer, and why it is behind (the nightly report)       |
| [pins-check](repo/pins-check.md)               | every pinned URL still at its origin, and the bumps that keep failing              |
| [release-lifecycle](repo/release-lifecycle.md) | the nightly lane, the release watch, the EOL, and how a release jump is done       |
| [link-checker](repo/link-checker.md)           | what keeps these pointers from rotting                                             |
| [dead-config](repo/dead-config.md)             | what is declared and never used, and the seven checks                              |
| [rules-index](repo/rules-index.md)             | every `rule N` points at a live rule, and which rules a check enforces             |
| [ownership](repo/ownership.md)                 | the long form of rules 11, 14 and 15: one source, one writer, one starter          |
| [hardening](repo/hardening.md)                 | the systemd sandbox baseline for this repo's own root services, with scores        |
| [router-ssot](repo/router-ssot.md)             | the values the router repeats, and who guards them                                 |
| [prose-style](repo/prose-style.md)             | rule 17's bans, and what counts as a literal instead of prose                      |
| [vm-boot](repo/vm-boot.md)                     | whether this config still boots on a machine that is not this one                  |
| [site](repo/site.md)                           | how docs/ becomes a site, and why the tree did not move to match it                |
| [site-sources](repo/site-sources.md)           | which repo files each page is about, and what the site may publish of them         |
| [github-settings](repo/github-settings.md)     | what protects the repo on GitHub, outside git                                      |
| [eval-metrics](repo/eval-metrics.md)           | what evaluating the config costs, how big the code is, and the budgets             |
| [usage-audit](repo/usage-audit.md)             | which apps show any sign of being used, and why it is not a gate                   |
| [readme](repo/readme.md)                       | the README's header, the stats counted at build, and the two diagrams              |
| [license](repo/license.md)                     | MIT for the code, CC BY 4.0 for the docs, and what neither covers                  |
