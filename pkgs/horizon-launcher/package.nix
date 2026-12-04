# HORIZON: the official launcher of the Rust rewrite of Minecraft: Java Edition 26.3, inside an FHS env.
# Why FHS, why self-update is off, and the GitHub 404: docs/notes/apps/horizon.md
{
  lib,
  stdenvNoCC,
  fetchurl,
  buildFHSEnv,
  makeDesktopItem,
  callPackage,
}:

let
  # version, url and hash: the ONLY file the bump writes.
  source = lib.importJSON ./source.json;
  pname = "horizon-launcher";
  inherit (source) version;

  # The tarball is ONE unpatched binary. No autoPatchelf: the game and Mojang's Java it downloads are
  # generic binaries too, so the FHS env below is what makes all three run, not a patch on one.
  unwrapped = stdenvNoCC.mkDerivation {
    pname = "${pname}-unwrapped";
    inherit version;
    src = fetchurl { inherit (source) url hash; };
    sourceRoot = ".";
    dontConfigure = true;
    dontBuild = true;
    dontFixup = true; # stripping or patching an upstream binary only breaks it
    installPhase = ''
      runHook preInstall
      install -Dm755 horizon-launcher $out/bin/horizon-launcher
      runHook postInstall
    '';
  };

  desktopItem = makeDesktopItem {
    name = pname;
    desktopName = "Horizon";
    genericName = "Minecraft: Java Edition in Rust";
    exec = pname;
    icon = pname;
    categories = [ "Game" ];
    startupWMClass = pname; # the launcher's own app id, so the bar groups it under this icon
  };
in
buildFHSEnv {
  inherit pname version;
  runScript = "${unwrapped}/bin/horizon-launcher";

  # Nix owns the launcher version (`update` bumps it); the game Nightly stays the launcher's job.
  # The launcher rewrites its own menu entry on start: aim its Exec at THIS wrapper, not the store.
  profile = ''
    export HORIZON_LAUNCHER_NO_SELF_UPDATE=1
    export HORIZON_LAUNCHER_DESKTOP_EXEC=${pname}
  '';

  # What the launcher (gpui), the game (wgpu/Vulkan) and Prepare (Mojang's Java 25) load at runtime.
  targetPkgs =
    pkgs: with pkgs; [
      vulkan-loader
      libGL
      wayland
      libxkbcommon
      libxcb
      libx11
      libxcursor
      libxrandr
      libxi
      libxext
      libxrender
      libxtst
      fontconfig
      freetype
      alsa-lib
      libpulseaudio
      pipewire
      dbus
      libsecret
      udev
      zlib
      openssl
    ];

  extraInstallCommands = ''
    install -Dm444 ${desktopItem}/share/applications/*.desktop -t $out/share/applications
    install -Dm444 ${./icon.svg} $out/share/icons/hicolor/scalable/apps/${pname}.svg
  '';

  # What vendored-bump runs on `update`.
  passthru = {
    inherit unwrapped;
    updateScript = callPackage ./bump.nix { };
  };

  meta = {
    description = "Horizon, Minecraft: Java Edition 26.3 rewritten in Rust (official launcher)";
    homepage = "https://playhorizon.dev";
    changelog = "https://playhorizon.dev/releases";
    license = lib.licenses.lgpl3Plus;
    sourceProvenance = with lib.sourceTypes; [ binaryNativeCode ];
    platforms = [ "x86_64-linux" ];
    mainProgram = pname;
  };
}
