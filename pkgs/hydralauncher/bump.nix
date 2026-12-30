# hydralauncher-bump: Hydra's latest AppImage into source.json, without downloading it.
# Why the redirect plus manifest.json cost two small requests: docs/notes/apps/hydralauncher.md
{ mkVendoredBump }:

mkVendoredBump {
  pname = "hydralauncher";

  # /releases/latest REDIRECTS to the tag, so the question is one HEAD with no API token spent. The
  # repo's decky-v* plugin releases never take that mark (release-decky-plugin.yml, --latest=false).
  latest = ''
    tag=$(curl -fsSLI -o /dev/null -w '%{url_effective}' https://github.com/hydralauncher/hydra/releases/latest)
    echo "''${tag##*/v}"
  '';

  # The release's own update manifest names the file (a commit hash is in it) and carries its sha512
  # in base64, which IS the SRI body, so only a rebuild downloads the 199 MiB.
  resolve = ''
    base="https://github.com/hydralauncher/hydra/releases/download/v$version"
    curl -fsSL "$base/manifest.json" | jq -e --arg base "$base" --arg version "$version" '
      select(.version == $version)
      | .artifacts[] | select(.platform == "linux" and .arch == "x64" and .kind == "appimage")
      | { url: "\($base)/\(.url | split("/") | last)", hash: "sha512-\(.sha512)" }'
  '';
}
