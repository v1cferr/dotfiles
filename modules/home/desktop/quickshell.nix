# QUICKSHELL: the shell/bar in QML, from the official flake. The QML lives in the REPO and is
# linked mutable, so it hot-reloads on save: docs/notes/desktop/quickshell.md
{
  lib,
  pkgs,
  config,
  osConfig,
  inputs,
  ...
}:

let
  # Rule 19: everything this module reaches for, named once. deadnix fails the build on an
  # entry that stops being used, so the list cannot rot into a lie (rule 16).
  inherit (pkgs)
    cava
    coreutils
    gawk
    networkmanagerapplet
    runCommand
    systemd
    writeShellApplication
    ;
  inherit (pkgs.qt6) qtshadertools; # qsb, the shaders' compiler, of the Qt Quickshell runs on
  # hyprctl from the RUNNING compositor (unstable), never the stable 0.55 a bare pkgs.hyprland is.
  hyprland = osConfig.programs.hyprland.package;
  inherit (pkgs.kdePackages) plasma-workspace; # xembedsniproxy lives in this one

  # The Quickshell package (a flake input), bound once because the path repeats in every consumer.
  qsPkg = inputs.quickshell.packages.${pkgs.stdenv.hostPlatform.system}.default;
  # qs-restart (SUPER+ESCAPE): the hot-reload does NOT reapply a Repeater delegate, so the
  # process has to restart. Why a script and not the bind: rules 7 and 15, plus the notes.
  trayNativeMenu = writeShellApplication {
    name = "tray-native-menu";
    runtimeInputs = [
      hyprland
      systemd
      coreutils
    ];
    text = ''
      target_id="''${1:-}"
      [ -z "$target_id" ] && exit 2

      # the cursor's global position ("x, y") into two integers
      pos="$(hyprctl cursorpos 2>/dev/null || true)"
      gx="''${pos%%,*}"; gy="''${pos##*,}"
      gx="''${gx//[[:space:]]/}"; gy="''${gy//[[:space:]]/}"
      case "$gx" in ""|*[!0-9]*) gx=0 ;; esac
      case "$gy" in ""|*[!0-9]*) gy=0 ;; esac

      items="$(busctl --user get-property org.kde.StatusNotifierWatcher \
        /StatusNotifierWatcher org.kde.StatusNotifierWatcher \
        RegisteredStatusNotifierItems 2>/dev/null || true)"

      for tok in $items; do
        # the entries come quoted ("svc/path"); the "as" and the count do not
        entry="''${tok//\"/}"
        [ "$entry" = "$tok" ] && continue
        svc="''${entry%%/*}"; path="/''${entry#*/}"
        id="$(busctl --user get-property "$svc" "$path" \
          org.kde.StatusNotifierItem Id 2>/dev/null || true)"
        id="''${id#s \"}"; id="''${id%\"}"
        if [ "$id" = "$target_id" ]; then
          busctl --user call "$svc" "$path" \
            org.kde.StatusNotifierItem ContextMenu ii "$gx" "$gy" 2>/dev/null
          exit 0
        fi
      done
      exit 1
    '';
  };

  qsRestart = writeShellApplication {
    name = "qs-restart";
    runtimeInputs = [
      qsPkg
      hyprland
      coreutils
      gawk
    ];
    text = ''
      # The PIDs BEFORE the kill: an instance that ignores `qs kill` must not end up running beside
      # the new one (17/10/2026 it did, and every bar and band was doubled).
      old="$(qs list --all 2>/dev/null | awk '/Process ID/ {print $3}')"
      qs kill >/dev/null 2>&1 || true # with no instance running, the kill fails and that is fine
      gone() { for p in $old; do kill -0 "$p" 2>/dev/null && return 1; done; return 0; }
      for _ in $(seq 30); do gone && break; sleep 0.1; done
      if ! gone; then
        for p in $old; do kill -TERM "$p" 2>/dev/null || true; done
        for _ in $(seq 20); do gone && break; sleep 0.1; done
      fi
      gone || { echo "qs-restart: the old instance ($old) is still alive, not starting a second one" >&2; exit 1; }
      # `-i 0` finds the instance without the signature, so this also works over SSH.
      hyprctl -i 0 dispatch 'hl.dsp.exec_cmd("qs")'
    '';
  };
in
{
  imports = [
    ./quickshell/dash/services.nix # the band's services carousel: catalog plus its meta script
    ./quickshell/dash/band.nix # the band's height, my.dash.share
    ./quickshell/flags.nix # which surfaces are on and what the host offers, my.shell.*
    ./quickshell/vault/approve.nix # `vault-approve`, the vault card's tap on the watch
  ];

  home.packages = [
    qsPkg # `qs` / `quickshell`
    qsRestart # `qs-restart`, used by the SUPER+ESCAPE bind (keybinds.lua)
    trayNativeMenu # `tray-native-menu`, right click on an SNI with no DBusMenu (Bar.qml)
    cava # the island's wave: the spectrum of what is heard, run by Audio.qml while it shows
    networkmanagerapplet # nm-connection-editor: the network pill's right click (BarRight.qml)
  ];

  # The bar reads the .desktop entries once, at start, and a rebuild swaps the profile under it,
  # so an app installed by the switch shows the neutral glyph until a restart (Orca, 06/12/2026).
  # Only when the set of entries changed, and only when a bar is running.
  home.activation.quickshellNewApps = lib.hm.dag.entryAfter [ "linkGeneration" ] ''
    apps=home-path/share/applications
    if [ -n "''${oldGenPath:-}" ] \
      && ! diff -q <(ls "$oldGenPath/$apps" 2>/dev/null) <(ls "$newGenPath/$apps" 2>/dev/null) >/dev/null \
      && XDG_RUNTIME_DIR="''${XDG_RUNTIME_DIR:-/run/user/$UID}" ${lib.getExe' qsPkg "qs"} list --all 2>/dev/null | grep -q 'Process ID'; then
      run env XDG_RUNTIME_DIR="''${XDG_RUNTIME_DIR:-/run/user/$UID}" ${lib.getExe qsRestart} \
        || warnEcho "qs-restart failed: new apps show their icon after SUPER+ESCAPE"
    fi
  '';

  # The shaders are compiled here (a .qsb is a build product, never in the repo) and read by the QML
  # from ~/.config/theme, like the palette. Editing one takes a rebuild, not a hot-reload.
  home.file.".config/theme/shaders/glass-lens.frag.qsb".source =
    runCommand "glass-lens.frag.qsb" { nativeBuildInputs = [ qtshadertools ]; }
      ''
        qsb --qt6 -o $out ${./quickshell/widgets/shaders/glass-lens.frag}
      '';

  # ~/.config/quickshell points at the real file in the repo (mutable), which is the hot-reload.
  xdg.configFile."quickshell".source =
    config.lib.file.mkOutOfStoreSymlink "${osConfig.programs.nh.flake}/modules/home/desktop/quickshell";

  # THE XEmbed to SNI BRIDGE: Wine/Battle.net publishes the old X11 protocol, and with no host it
  # draws its own floating window. It costs 758 MiB of closure, measured and accepted (notes).
  systemd.user.services.xembedsniproxy = {
    Unit = {
      Description = "xembedsniproxy: the XEmbed (X11/Wine) tray bridge to StatusNotifierItem";
      PartOf = [ "graphical-session.target" ];
      After = [ "graphical-session.target" ];
      # The same brake as autostart.nix: a loop dies VISIBLY instead of running silently.
      StartLimitIntervalSec = 300;
      StartLimitBurst = 3;
    };
    Service = {
      ExecStart = "${plasma-workspace}/bin/xembedsniproxy";
      # It needs XWayland. DISPLAY comes from the systemd --user env and is NOT hardcoded, otherwise
      # it breaks when XWayland changes number; the 3 attempts cover it not being up yet.
      Restart = "on-failure";
      RestartSec = 5;
    };
    Install.WantedBy = [ "graphical-session.target" ];
  };
}
