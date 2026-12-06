# THE USER'S PACKAGES: the central list for an app/CLI with no config of its own (rule 4).
# Why unstable, why azure-cli stays and wrangler did not: docs/notes/repo/packages.md
{ pkgs, inputs, ... }:

{
  home.packages = with pkgs; [
    # ── Browsers ──
    # Chrome's DEV channel; nixpkgs only packages stable. Native Wayland, forced: 158 ignores the
    # wrapper's --ozone-platform-hint=auto, and under XWayland a web app shares Chrome's class
    # (docs/notes/apps/gemini.md).
    (inputs.browser-previews.packages.${stdenv.hostPlatform.system}.google-chrome-dev.override {
      commandLineArgs = "--ozone-platform=wayland";
    })

    # ── Communication ──
    discord # it exposes the IPC socket Claude Code's Rich Presence needs
    telegram-desktop # settings and session live in tdata (binary state, rule 6); it claims tg:// on its own
    unstable.teamspeak6-client # TS6 is still in beta and moves fast; teamspeak3 left nixpkgs (qt5 webengine EOL)

    # ── AI ──
    # The FHS variant: the MCP servers need node/uv, and Cowork looks for QEMU at hardcoded paths.
    claude-desktop-fhs
    # `agy` owns its package in modules/home/shell/antigravity.nix (it declares its MCP servers now).

    # ── Notes / media ──
    obsidian # Markdown notes (a local vault)
    # The one that shows the image AND the UVC controls, which is what a flaky camera needs.
    guvcview # the webcam viewer; why mine does not stream yet: docs/notes/hardware/webcam.md

    # ── Editor / dev ──
    # Zed and Orca own their packages in modules/home/apps/ (they have settings of their own).
    nixd # the LSP that completes OPTIONS, because it evaluates the config instead of parsing text
    nixfmt # the official formatter since RFC 166; this attribute IS the rfc-style one
    statix # idiomatic anti-patterns; two lints are disabled in .config/statix.toml
    deadnix # dead declarations (unused args, let-bindings, patterns)

    # ── Torrent / passwords ──
    qbittorrent # the GUI, separate from the headless service (modules/nixos/services/qbittorrent.nix)
    bitwarden-desktop # Electron 39 is EOL and allowed explicitly in modules/nixos/core/core.nix
    bitwarden-cli # `bw`, used by sync-secrets

    # ── Games (prefixes are state, not config: rule 6) ──
    # Bottles owns its package in modules/home/apps/bottles.nix (it declares the library there now).
    # CurseForge owns its package in modules/home/apps/curseforge.nix (the login scheme handler).

    # ── Remote access ──
    # The Moonlight CLIENT, for my mother's T480: this machine is the client and that one is the
    # host, the reverse of modules/nixos/services/sunshine.nix. What to set: docs/notes/network/sunshine.md
    # RDP reaches the same machine and is NOT redundant (Moonlight dies with the laptop lid), but
    # it owns its package next to the `t480` wrapper, in modules/home/network/t480.nix.
    moonlight-qt

    # ── Disk / cleanup ──
    czkawka # finds what is DISPOSABLE (duplicates, empties), where filelight only shows size

    # ── CLIs ──
    # gh owns its package in modules/home/shell/git.nix (it IS git's credential helper there).
    azure-cli # the ONLY path to the Entra ID App Registration; the Azure MCP does not cover it
    unstable.yt-dlp # it breaks when the sites change
    ookla-speedtest # the official Ookla client: multi-connection, so it measures a fast line right
  ];
}
