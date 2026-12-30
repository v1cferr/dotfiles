# Discord: the Electron client with Vencord, only to carry the text look (system24) in the palette's colors.
# Why a mod, what Nix owns, and the move to the native client: docs/notes/apps/discord.md
{
  config,
  inputs,
  lib,
  osConfig,
  pkgs,
  ...
}:

let
  inherit (pkgs)
    discord
    formats
    jq
    runCommand
    writeShellApplication
    writeText
    ;

  p = lib.mapAttrs (_: v: "#${v}") config.my.theme.palette; # the single source (modules/home/desktop/palette.nix)

  # `percent` of `other` over `color`, for the tones the palette has no key for.
  mix =
    color: other: percent:
    "color-mix(in oklab, ${color}, ${other} ${toString percent}%)";

  # system24 wants five steps per hue, light to dark, and paints with the second: that one is the palette's.
  steps = name: color: ''
    --${name}-1: ${mix color "white" 15};
    --${name}-2: ${color};
    --${name}-3: ${mix color "black" 8};
    --${name}-4: ${mix color "black" 16};
    --${name}-5: ${mix color "black" 24};
  '';

  # Disblock's blocks that hide features instead of ads, by the comment that opens each one.
  keptFeatures = [
    "Hide explore servers button"
    "Hide Help button"
    "Animated \"Activities\" hover effect in calls"
  ];

  # Only what differs from the defaults of system24, which already are the text look, and of Disblock.
  overrides = writeText "discord-overrides.css" ''
    body {
      --font: '${osConfig.my.fonts.ui}';
      --code-font: '${osConfig.my.fonts.ui}';
      font-weight: 400;
    }
    :root {
      --text-0: ${p.bg};
      --text-1: ${mix p.text "white" 40};
      --text-2: ${p.text};
      --text-3: ${p.subtext};
      --text-4: ${mix p.dim p.subtext 40};
      --text-5: ${p.dim};
      --bg-1: ${mix p.track p.border 50};
      --bg-2: ${p.track};
      --bg-3: ${mix p.bg "black" 15};
      --bg-4: ${p.bg};
      --hover: ${mix p.border "transparent" 75};
      --active: ${mix p.border "transparent" 50};
      --active-2: ${mix p.border "transparent" 40};
      --button-border: transparent;
      ${steps "accent" p.accent}
      ${steps "red" p.red}
      ${steps "green" p.green}
      ${steps "blue" p.blue}
      ${steps "yellow" p.yellow}
      ${steps "purple" p.magenta}

      /* Disblock also hides these, and they are not ads. */
      --display-badges: unset;
      --display-gif-button: flex;
      --display-sticker-button: flex;
      --display-app-launcher: unset;
      --display-profile-effects: unset;
      --display-avatar-decorations: unset;
      --display-nameplates: unset;
      --display-frame-border: unset;
      --bool-super-reaction-hide-anim: false;
    }
    /* The note Disblock leaves where the server profile's Nitro panel was. */
    #user-profile-editing-panel div[class^="guildProfileUpsell_"]::after {
      content: none;
    }
  '';

  # One pinned file. Upstream's is a chain of @imports fetched at every start, so they are inlined here.
  theme = runCommand "discord-dotfiles.theme.css" { } ''
    {
      printf '/**\n * @name Dotfiles\n * @description system24 in the desktop palette, without the Nitro ads\n * @author refact0r, TheSunCat, v1cferr\n */\n'
      sed '/^@import/d' ${inputs.midnight-discord}/build/midnight.css ${inputs.system24}/build/system24.css
      sed ${
        lib.escapeShellArgs (map (c: "-e/^\\/\\* ${c}/,/^$/d") keptFeatures)
      } ${inputs.disblock-origin}/DisblockOrigin.theme.css
      cat ${overrides}
    } >"$out"
    substituteInPlace "$out" --replace-fail \
      https://refact0r.github.io/system24/assets/asciid.woff \
      "data:font/woff;base64,$(base64 -w0 ${inputs.system24}/assets/asciid.woff)"
    if grep -n '@import' "$out"; then
      echo "the theme still imports CSS from the network" >&2
      exit 1
    fi
  '';

  # The ONLY keys Nix owns in Vencord's settings.json. Updates come from nixpkgs.
  settings = (formats.json { }).generate "vencord-settings.json" {
    autoUpdate = false;
    autoUpdateNotification = false;
    enabledThemes = [ "dotfiles.theme.css" ];
  };

  apply = writeShellApplication {
    name = "vencord-apply-settings";
    runtimeInputs = [ jq ];
    text = ''
      cfg="''${XDG_CONFIG_HOME:-$HOME/.config}/Vencord/settings/settings.json"
      if [ ! -e "$cfg" ]; then
        install -Dm600 ${settings} "$cfg"
        exit 0
      fi
      if ! current=$(jq -eS 'objects' "$cfg"); then
        echo "Vencord: $cfg is not a JSON object, left as is" >&2
        exit 0
      fi
      merged=$(jq -S --slurpfile want ${settings} '. * $want[0]' <<<"$current")
      if [ "$merged" != "$current" ]; then
        tmp=$(mktemp "$cfg.XXXXXX") # mktemp makes it 0600
        printf '%s\n' "$merged" >"$tmp"
        mv "$tmp" "$cfg"
      fi
    '';
  };
in
{
  # The client also exposes the IPC socket Claude Code's Rich Presence needs.
  home.packages = [ (discord.override { withVencord = true; }) ];

  xdg.configFile."Vencord/themes/dotfiles.theme.css".source = theme;

  # A merge, not a file: Vencord rewrites settings.json at runtime (rule 14). Idempotent.
  home.activation.vencordSettings = lib.hm.dag.entryAfter [ "writeBoundary" ] ''
    run ${lib.getExe apply}
  '';
}
