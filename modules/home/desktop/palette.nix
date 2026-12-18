# THE PALETTE: the theme's SSOT. Switching = `my.theme.name` plus a rebuild. Nix consumers read
# the option; the hot-reload ones read the files below: docs/notes/desktop/theme.md
{
  config,
  lib,
  osConfig,
  pkgs,
  inputs,
  ...
}:

let
  inherit (pkgs) base16-schemes;

  cfg = config.my.theme;

  # The presets are DATA in their own file, so the docs site reads the same hexes (rule 11).
  presetFile = import ./palette-presets.nix;
  palettes = presetFile.presets;

  # ANY base16 scheme, as `base16:<file>` from base16-schemes (ls its share/themes). The 20 keys are
  # DERIVED from the 16 slots, so the extras repeat a neighbor: sky and teal are the cyan, purple is
  # the magenta. The curated presets keep their exact hexes; a stock scheme may not match the
  # official colors of the theme it is named after (decision 0012).
  base16Prefix = "base16:";
  curated = !(lib.hasPrefix base16Prefix cfg.name);
  fromBase16 =
    slug:
    let
      s =
        (inputs.stylix.inputs.base16.lib { inherit pkgs lib; }).mkSchemeAttrs
          "${base16-schemes}/share/themes/${slug}.yaml";
    in
    {
      bg = s.base00;
      surface = s.base01;
      track = s.base02;
      border = s.base03;
      text = s.base05;
      subtext = s.base04;
      dim = s.base03;
      accent = s.base0D;
      blue = s.base0D;
      cyan = s.base0C;
      sky = s.base0C;
      teal = s.base0C;
      green = s.base0B;
      yellow = s.base0A;
      orange = s.base09;
      red = s.base08;
      magenta = s.base0E;
      purple = s.base0E;
      pink = s.base0F;
      shadow = "000000";
    };

  p = if curated then palettes.${cfg.name} else fromBase16 (lib.removePrefix base16Prefix cfg.name);
in
{
  options.my.theme = {
    name = lib.mkOption {
      type = lib.types.either (lib.types.enum (lib.attrNames palettes)) (
        lib.types.strMatching "base16:[A-Za-z0-9_-]+"
      );
      inherit (presetFile) default;
      description = "The active theme: a curated preset, or `base16:<scheme>` from base16-schemes. Changing it recolors the whole desktop.";
    };
    curated = lib.mkOption {
      type = lib.types.bool;
      readOnly = true;
      default = curated;
      description = "Whether the theme is a curated preset, so apps with an official per-preset theme (kitty, bat, btop) use it; a base16 scheme falls back to Stylix.";
    };
    slug = lib.mkOption {
      type = lib.types.str;
      readOnly = true;
      default = lib.replaceStrings [ ":" ] [ "-" ] cfg.name; # a base16 name has a colon
      description = "The theme name, safe in a file name. Names the Kvantum theme and the KDE color scheme.";
    };
    palette = lib.mkOption {
      type = lib.types.attrsOf lib.types.str;
      internal = true;
      description = "The active theme's resolved palette (hexes without '#'). Read by the modules.";
    };
    # The icon theme and the cursor: theming, but they do NOT derive from the color preset. Their
    # PACKAGES live in theme.nix, and the NAME must match what install.sh generates.
    iconTheme = lib.mkOption {
      type = lib.types.str;
      default = "Win11-dark";
      description = "The icon theme (SSOT). Read by theme.nix (dconf/GTK/kdeglobals) and by Vicinae.";
    };
    # The cursor: the same reasoning. The package (bibata-cursors) lives in theme.nix.
    cursor = {
      name = lib.mkOption {
        type = lib.types.str;
        default = "Bibata-Modern-Ice";
        description = "The cursor theme (SSOT). Read by theme.nix (dconf) and by Hyprland through hypr-colors.lua.";
      };
      size = lib.mkOption {
        type = lib.types.int;
        default = 24;
        description = "The cursor size in px (SSOT); it is global here, not per context.";
      };
    };
    # Motion: theming that is not color, read by Hyprland and Quickshell through the files below.
    motion = lib.mkOption {
      type = lib.types.enum [
        "subtle"
        "off"
      ];
      default = "subtle";
      description = "The desktop's motion profile: `subtle` is the tuned one, `off` drops every non-essential animation (status pulses stay). docs/notes/desktop/motion.md";
    };
    # The window geometry, read by Hyprland AND by the shell's insets (a band card lines up with a window).
    gaps = {
      inner = lib.mkOption {
        type = lib.types.ints.between 0 32;
        default = 8;
        description = "Hyprland's gaps_in: half the space between two windows. docs/notes/desktop/hypr.md";
      };
      outer = lib.mkOption {
        type = lib.types.ints.between 0 48;
        default = 12;
        description = "Hyprland's gaps_out, which is also where the shell's floating surfaces stop short of the screen's edge. docs/notes/desktop/hypr.md";
      };
    };
    rounding = lib.mkOption {
      type = lib.types.ints.between 0 32;
      default = 12;
      description = "The windows' corner radius, the same 12 px as the shell's surfaces. docs/notes/desktop/hypr.md";
    };
    # Glass: how see-through the shell's surfaces are, read by Quickshell and Hyprland like motion.
    glass = lib.mkOption {
      type = lib.types.enum [
        "perceptible"
        "clear-gradient"
        "solid"
        "liquid"
      ];
      default = "perceptible";
      description = "The glass profile, for the shell, HyprGlass and kitty at once: `perceptible` (the baseline, near-opaque), `clear-gradient` (more see-through, a faint Tokyo Night gradient), `solid` (opaque, no blur: the fallback), `liquid` (Liquid Glass on the shell, tinted by `liquidTint`, and on the apps at `appAlpha`). docs/notes/desktop/theme.md";
    };
    # The iOS 27 slider, Ultra Clear (0) to Fully Tinted (1): one number for every shell surface under `liquid`.
    liquidTint = lib.mkOption {
      type = lib.types.numbers.between 0 1;
      default = 0.3;
      description = "Under `glass = \"liquid\"`, how tinted the shell's clear glass is; surfaces with fine print never go below 0.6. docs/notes/desktop/theme.md";
    };
    # Under `liquid`, the alpha each family of apps paints its own background at (bake-off 18/12/2026).
    appAlpha = lib.mkOption {
      type = lib.types.attrsOf (lib.types.numbers.between 0 1);
      default = {
        terminal = 0.70;
        browser = 0.75;
        editor = 0.75;
        gtk = 0.75;
        qt = 0.80;
        other = 0.88; # through Hyprland's window opacity: apps that cannot paint their own (Electron)
      };
      description = "Under `glass = \"liquid\"`, the window background's alpha per family of apps (terminal, browser, editor, gtk, qt), drawn by the app itself so its text stays at 100%, and `other` for every remaining app, through Hyprland's window opacity (its text fades with it); HyprGlass blurs what shows through. docs/notes/desktop/theme.md";
    };
  };
  # The fonts are `my.fonts.*`, in modules/nixos/desktop/fonts.nix, next to their packages (rule 4).

  config = {
    my.theme.palette = p;

    # Data for Quickshell (Theme.qml reads it through FileView plus JsonAdapter). uiFont and motion
    # ride along because this JSON is the ONLY path into a hot-reload tree; the name is historical.
    home.file.".config/theme/quickshell-colors.json".text = builtins.toJSON (
      lib.mapAttrs (_: v: "#${v}") p
      // {
        uiFont = osConfig.my.fonts.shell;
        iconFont = osConfig.my.fonts.icons;
        inherit (cfg) motion glass;
        gapsOut = cfg.gaps.outer;
        inherit (cfg) liquidTint;
      }
    );

    # Data for Hyprland (appearance.lua and environment.lua dofile it). The cursor, the Qt pair and
    # motion ride along for the same reason as the JSON above; the file name is historical.
    home.file.".config/theme/hypr-colors.lua".text =
      "-- Generated by Nix (my.theme). Do NOT edit by hand; the source is modules/home/desktop/palette.nix.\n"
      + "return {\n"
      + lib.concatStrings (lib.mapAttrsToList (k: v: "  ${k} = \"${v}\",\n") p)
      + "  cursorTheme = \"${cfg.cursor.name}\",\n"
      + "  cursorSize = \"${toString cfg.cursor.size}\",\n"
      # The Qt pair, owned by qt.* in theme.nix: Hyprland's children must get the same values.
      + "  qtPlatformTheme = \"${config.home.sessionVariables.QT_QPA_PLATFORMTHEME}\",\n"
      + "  qtStyle = \"${config.home.sessionVariables.QT_STYLE_OVERRIDE}\",\n"
      + "  motion = \"${cfg.motion}\",\n"
      + "  glass = \"${cfg.glass}\",\n"
      + "  liquidTint = ${toString cfg.liquidTint},\n"
      + "  appOther = ${toString cfg.appAlpha.other},\n"
      + "  gapsIn = ${toString cfg.gaps.inner},\n"
      + "  gapsOut = ${toString cfg.gaps.outer},\n"
      + "  rounding = ${toString cfg.rounding},\n"
      + "}\n";
  };
}
