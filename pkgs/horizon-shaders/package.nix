# horizon-shaders: Horizon's NATIVE shader packs (WGSL .hshader) from its registry, one folder of files.
# The picks, the registry and why the names drop the version: docs/notes/apps/horizon.md
{
  lib,
  stdenvNoCC,
  fetchurl,
  callPackage,
}:

let
  # id -> { version, url, hash }: the ONLY file the bump writes.
  sources = lib.importJSON ./sources.json;
in
stdenvNoCC.mkDerivation {
  pname = "horizon-shaders";
  version = "26.3"; # the Minecraft version the packs target; each pack's own version is in sources.json
  dontUnpack = true;

  # `<id>.hshader`, never the versioned upstream name: the game remembers the active pack by file
  # name, so a bump must not switch it off.
  installPhase = ''
    mkdir -p $out
  ''
  + lib.concatStrings (
    lib.mapAttrsToList (id: s: ''
      cp ${fetchurl { inherit (s) url hash; }} $out/${id}.hshader
    '') sources
  );

  # What vendored-bump runs on `update`.
  passthru.updateScript = callPackage ./bump.nix { };

  meta = {
    description = "Native Horizon shader packs (Lumina, Daybreak, Montarc, Vivid Horizon)";
    homepage = "https://playhorizon.dev/mods";
    license = with lib.licenses; [
      mit
      gpl3Only
    ];
    platforms = lib.platforms.all;
  };
}
