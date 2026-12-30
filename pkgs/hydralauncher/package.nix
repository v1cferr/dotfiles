# Hydra Launcher: the game launcher with its own torrent client, the official AppImage.
# Why not nixpkgs' hydralauncher, and the scheme the login comes back on: docs/notes/apps/hydralauncher.md
{
  lib,
  appimageTools,
  fetchurl,
  callPackage,
}:

let
  # version, url and hash: the ONLY file the bump writes. The hash is the sha512 upstream publishes.
  source = lib.importJSON ./source.json;
  pname = "hydralauncher";
  inherit (source) version;

  src = fetchurl { inherit (source) url hash; };

  # extract + wrapAppImage, not wrapType2: extraInstallCommands has to READ the extracted tree.
  appimageContents = appimageTools.extract { inherit pname version src; };
in
appimageTools.wrapAppImage {
  inherit pname version;
  src = appimageContents;

  # What the AppImage FHS lacks: Python for the bundled umu-run (a zipapp; without it no .exe starts),
  # and two libraries the bundle links but expects from the distro (`ldd`, 30/12/2026).
  extraPkgs = pkgs: [
    pkgs.python3
    pkgs.libva
    pkgs.libepoxy
  ];

  # Upstream's .desktop, named after the window's app id; its MimeType claims hydralauncher://.
  extraInstallCommands = ''
    install -Dm444 ${appimageContents}/usr/share/applications/hydra-neo.desktop -t $out/share/applications
    substituteInPlace $out/share/applications/hydra-neo.desktop \
      --replace-fail 'Exec=hydra ' 'Exec=${pname} '
    cp -r ${appimageContents}/usr/share/icons $out/share/
  '';

  # What vendored-bump runs on `update`.
  passthru.updateScript = callPackage ./bump.nix { };

  meta = {
    description = "Game launcher with its own embedded BitTorrent client (official AppImage)";
    homepage = "https://github.com/hydralauncher/hydra";
    changelog = "https://github.com/hydralauncher/hydra/releases/tag/v${version}";
    # Source-available since 5.0: Apache 2.0 with the Commons Clause (4.x was MIT).
    license = with lib.licenses; [
      asl20
      commons-clause
    ];
    sourceProvenance = [ lib.sourceTypes.binaryNativeCode ];
    platforms = [ "x86_64-linux" ];
    mainProgram = pname;
  };
}
