# Sonora: one native player for Spotify, YouTube Music, Jellyfin and ~/Music, its colors fed from the palette.
# Why nixpkgs, what Nix owns in settings.toml, the sign-ins and Soloist: docs/notes/apps/sonora.md
{
  config,
  lib,
  pkgs,
  ...
}:

let
  inherit (pkgs)
    formats
    jq
    writeShellApplication
    writeText
    yj
    ;

  p = lib.mapAttrs (_: v: "#${v}") config.my.theme.palette; # the single source (modules/home/desktop/palette.nix)

  # The app's format, over its own dark palette. A fixed name survives a my.theme.name switch.
  theme = writeText "sonora-theme.json" (
    builtins.toJSON {
      name = "Dotfiles";
      author = "v1cferr";
      version = 1;
      theme = {
        inherit (p) border;
        background = p.bg;
        foreground = p.text;
        muted = p.track;
        muted_foreground = p.subtext;
        secondary = p.surface;
        secondary_hover = p.track;
        secondary_active = p.border;
        primary = p.accent;
        primary_foreground = p.bg;
        primary_hover = p.sky;
        danger = p.red;
        danger_foreground = p.bg;
        popover = p.surface;
        popover_foreground = p.text;
        progress_bar = p.accent;
        selection = p.accent;
        sidebar = p.bg;
        sidebar_accent = p.track;
        sidebar_border = p.track;
        title_bar_border = p.track;
        table_head = p.bg;
        table_head_foreground = p.subtext;
        table_row_border = p.track;
        table_hover = p.surface;
        table_active = p.track;
        table_active_border = p.accent;
      };
    }
  );

  # The ONLY keys Nix owns in settings.toml. No default goes here: the app drops those on save.
  settings = (formats.toml { }).generate "sonora-settings.toml" {
    general.language = "en-US";
    appearance.theme = "dotfiles";
    library.folders = [ config.xdg.userDirs.music ];
  };

  apply = writeShellApplication {
    name = "sonora-apply-settings";
    runtimeInputs = [
      jq
      yj
    ];
    text = ''
      cfg="''${XDG_CONFIG_HOME:-$HOME/.config}/sonora/settings.toml"
      if [ ! -e "$cfg" ]; then
        install -Dm600 ${settings} "$cfg"
        exit 0
      fi
      if ! current=$(yj -tj <"$cfg"); then
        echo "Sonora: $cfg is not valid TOML, left as is" >&2
        exit 0
      fi
      merged=$(jq -S --argjson want "$(yj -tj <${settings})" '. * $want' <<<"$current")
      if [ "$merged" != "$(jq -S . <<<"$current")" ]; then
        tmp=$(mktemp "$cfg.XXXXXX") # mktemp makes it 0600
        yj -jt <<<"$merged" >"$tmp"
        mv "$tmp" "$cfg"
      fi
    '';
  };
in
{
  home.packages = [ pkgs.unstable.sonora ]; # only unstable has it, and it is a cache hit

  # A REAL file: the app only reads a symlinked theme since 0.55.2.
  home.activation.sonoraTheme = lib.hm.dag.entryAfter [ "writeBoundary" ] ''
    run install -Dm644 ${theme} "''${XDG_CONFIG_HOME:-$HOME/.config}/sonora/themes/dotfiles.json"
  '';

  # A merge, not a file: the app rewrites settings.toml at runtime (rule 14). Idempotent.
  home.activation.sonoraSettings = lib.hm.dag.entryAfter [ "writeBoundary" ] ''
    run ${lib.getExe apply}
  '';
}
