# my.theme.palette as a Claude Code custom theme (`custom:my-theme`), for claude-code.nix.
# Which token takes which color, and why not dark-ansi: docs/notes/apps/claude-code.md
{ lib, theme }:

let
  p = theme.palette;

  # `mix 0.2 a b` is 20% of a over b: the diff backgrounds and the shimmers have no palette key.
  channel = hex: i: lib.fromHexString (lib.substring i 2 hex);
  mix =
    ratio: a: b:
    lib.concatMapStrings
      (
        i:
        lib.fixedWidthString 2 "0" (
          lib.toHexString (builtins.floor (ratio * channel a i + (1 - ratio) * channel b i + 0.5))
        )
      )
      [
        0
        2
        4
      ];
  shimmer = c: mix 0.6 c p.text;

  subagents = lib.mapAttrs' (n: lib.nameValuePair "${n}_FOR_SUBAGENTS_ONLY") {
    inherit (p)
      red
      blue
      green
      yellow
      purple
      orange
      pink
      cyan
      ;
  };

  rainbow =
    lib.concatMapAttrs
      (n: c: {
        "rainbow_${n}" = c;
        "rainbow_${n}_shimmer" = shimmer c;
      })
      {
        inherit (p)
          red
          orange
          yellow
          green
          blue
          ;
        indigo = p.purple;
        violet = p.magenta;
      };
in
{
  name = "Desktop (${theme.name})";
  base = "dark"; # every curated preset is dark; a token not listed here falls through to it
  overrides = lib.mapAttrs (_: c: "#${c}") (
    {
      claude = p.orange;
      claudeShimmer = shimmer p.orange;
      inherit (p) text;
      inverseText = p.bg;
      inactive = mix 0.5 p.subtext p.dim; # `dim` alone is too faint for hints and timestamps
      inactiveShimmer = p.subtext;
      subtle = p.dim;
      suggestion = p.accent;
      permission = p.accent;
      permissionShimmer = shimmer p.accent;
      remember = p.accent;

      success = p.green;
      error = p.red;
      warning = p.yellow;
      warningShimmer = shimmer p.yellow;
      merged = p.purple;

      promptBorder = p.dim;
      promptBorderShimmer = p.subtext;
      planMode = p.teal;
      autoAccept = p.magenta;
      bashBorder = p.pink;
      ide = p.blue;
      fastMode = p.orange;
      fastModeShimmer = shimmer p.orange;
      effortUltra = p.magenta;

      diffAdded = mix 0.2 p.green p.bg;
      diffRemoved = mix 0.2 p.red p.bg;
      diffAddedDimmed = mix 0.1 p.green p.bg;
      diffRemovedDimmed = mix 0.1 p.red p.bg;
      diffAddedWord = mix 0.4 p.green p.bg;
      diffRemovedWord = mix 0.4 p.red p.bg;

      userMessageBackground = p.track;
      userMessageBackgroundHover = p.border;
      bashMessageBackgroundColor = p.surface;
      memoryBackgroundColor = p.surface;
      selectionBg = p.border;
      composerSidebarBackground = p.surface;

      rate_limit_fill = p.accent;
      rate_limit_empty = p.track;
      briefLabelYou = p.accent;
      briefLabelClaude = p.orange;
    }
    // subagents
    // rainbow
  );
}
