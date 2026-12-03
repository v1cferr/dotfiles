# mkCraftApp: ONE builder for storytold's Craft apps, which all ship the same release tarball.
# Why the release binary and not a Rust build: docs/notes/apps/craft-apps.md
{
  lib,
  stdenv,
  fetchurl,
  autoPatchelfHook,
  makeBinaryWrapper,
  dbus,
  libGL,
  wayland,
  libxkbcommon,
  libx11,
  libxcursor,
  libxi,
  callPackage, # the overlay's own scope, where mkVendoredBump lives
}:

{
  pname, # the binary, the ai.storyteller.<pname> .desktop and pkgs/<pname>/source.json
  description,
  source, # version, url and hash: the ONLY file the bump writes
  runtimeLibs ? [ ], # dlopened beyond the set every Craft app names
  extraBuildInputs ? [ ], # NEEDED beyond glibc plus libgcc_s
}:

let
  # dlopened at run time, so autoPatchelf never sees them: the sonames every Craft binary names.
  libPath = lib.makeLibraryPath (
    [
      dbus
      libGL # libEGL plus libGL (glvnd)
      wayland # libwayland-client plus libwayland-egl
      libxkbcommon # plus libxkbcommon-x11
      libx11 # plus libX11-xcb
      libxcursor
      libxi
    ]
    ++ runtimeLibs
  );
in
stdenv.mkDerivation {
  inherit pname;
  inherit (source) version;

  src = fetchurl { inherit (source) url hash; };

  nativeBuildInputs = [
    autoPatchelfHook
    makeBinaryWrapper
  ];

  buildInputs = [ stdenv.cc.cc.lib ] ++ extraBuildInputs;

  # A released artifact: keep it byte-identical to what upstream published.
  dontStrip = true;

  # The tarball is already an FHS prefix (bin/, share/ with the .desktop, icons and mime).
  installPhase = ''
    runHook preInstall
    mkdir -p $out
    cp -r bin share $out/
    runHook postInstall
  '';

  postFixup = ''
    wrapProgram $out/bin/${pname} --prefix LD_LIBRARY_PATH : ${libPath}
  '';

  # What vendored-bump runs on `update`; the same release layout means the same bump.
  passthru.updateScript = callPackage ./mk-craft-bump.nix { inherit pname; };

  meta = {
    inherit description;
    homepage = "https://github.com/storytold/${pname}";
    license = with lib.licenses; [
      mit
      asl20
    ];
    sourceProvenance = [ lib.sourceTypes.binaryNativeCode ];
    platforms = [ "x86_64-linux" ];
    mainProgram = pname;
  };
}
