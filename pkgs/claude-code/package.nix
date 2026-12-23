# CLAUDE CODE: unstable's RECIPE with the SRC swapped for Anthropic's binary, always the latest.
# Why the channel's version is not enough: docs/notes/apps/claude-code.md
{
  lib,
  fetchurl,
  callPackage,
  claude-code,
}:

let
  # version, url and hash: the ONLY file the bump writes. The hash is the one upstream PUBLISHES.
  source = lib.importJSON ./source.json;
in
claude-code.overrideAttrs (old: {
  inherit (source) version;

  src = fetchurl { inherit (source) url hash; };

  # OURS replaces nixpkgs' update.sh, which edits nixpkgs and not this file.
  passthru = old.passthru // {
    updateScript = callPackage ./bump.nix { };
  };
})
