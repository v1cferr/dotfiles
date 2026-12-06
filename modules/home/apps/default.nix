# The user's GUI apps.
{ ... }:

{
  imports = [
    ./dropbox.nix # the user's sync service (~/Dropbox: Obsidian plus docs)
    ./media.nix # viewers (Oculante/PdfCraft) plus the player (mpv) plus the default apps
    ./office.nix # WordCraft/GridCraft/DeckCraft: the defaults for .docx/.xlsx/.pptx (the MS fonts are in modules/nixos/)
    ./dolphin.nix # Dolphin: the view mode always "Details" (through activation)
    ./recoll.nix # Recoll: search documents and code by content (an hourly index)
    ./vscode.nix # VS Code: the package plus versioned settings/keybindings (hot-reload through a symlink)
    ./zed.nix # Zed: the code editor, its settings merged at activation, the ACP agents through the repo's CLIs
    ./orca.nix # Orca: the agentic development environment, parallel agents in git worktrees
    ./antigravity-ide.nix # Antigravity IDE: Google's agent-first editor, the official tarball at its latest
    ./flameshot.nix # ~/.config/flameshot/flameshot.ini (screenshots; the keybind is in hypr.nix)
    ./screenrec.nix # screen recording: wl-screenrec plus the SUPER+SHIFT+R submap, GIF on demand
    ./obs.nix # OBS Studio: scenes for recording/streaming (per-app PipeWire audio, video follows the primary monitor)
    ./mangohud.nix # the FPS/temps/usage overlay in games (a declarative config plus a toggle)
    ./openal.nix # ~/.config/alsoft.conf: it forces the pulse backend (sound in OpenAL/HashLink games)
    ./curseforge.nix # Minecraft modpacks: the package (./pkgs) plus the login scheme handler
    ./horizon.nix # Horizon: Minecraft Java in Rust, the official launcher (./pkgs), opt-in per host
    ./hydralauncher.nix # Hydra: the game launcher (./pkgs) plus its hydralauncher:// scheme handler
    ./games-disk.nix # the games that live on the Windows disk, symlinked where each launcher looks
    ./wow-addons # WoW Forever add-ons: a versioned list, installed and updated daily by instawow
    ./android.nix # adb over wireless debugging, scrcpy and uad-ng, to inspect and clean the phone
    ./bottles.nix # Bottles: the package plus the library each bottle lists (through activation)
    ./librewolf.nix # LibreWolf: the browser plus the palette on its frame
    ./zen.nix # Zen: the browser plus the launch guard (a locked screen closes it)
    ./zapfast.nix # ZapFast: native WhatsApp client, the browser tab stays as the fallback
    ./spotifast.nix # Spotifast: native Spotify client, its colors from the palette
    ./youtube-music.nix # Pear Desktop: the YouTube Music client, in the shell through MPRIS
    ./web-apps.nix # the Zen side of my.webApps: a launcher plus a profile per app (ChatGPT tabs)
    ./virt-manager.nix # the libvirt GUI (the daemon is in modules/nixos/services/libvirt.nix)
    ./crypto.nix # Stack Wallet plus Bisq 2: self-custody and P2P buying, both opened by hand
    ./livecaptions.nix # Live Captions: English captions for any audio, local; SUPER+SHIFT+C toggles it
    ./fai-meet.nix # FAI Meet: `fai-meet-latest`, the app on demand from the FAI's cache (VPN only)
  ];
}
