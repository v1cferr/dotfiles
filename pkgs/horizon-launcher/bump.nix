# horizon-launcher-bump: the newest Linux launcher on Horizon's releases page into source.json.
# Why the page and not GitHub (the org answers 404): docs/notes/apps/horizon.md
{ mkVendoredBump, gnused }:

mkVendoredBump {
  pname = "horizon-launcher";
  runtimeInputs = [ gnused ];
  # Mirror builds carry a tag like `0.2.109-mirror.3`, so letters are plausible here.
  versionChars = "0-9a-z.-";

  # The page lists launchers newest first; the first Linux tarball link is the latest.
  latest = ''
    curl -fsSL https://playhorizon.dev/releases \
      | sed -n 's|.*https://dl\.playhorizon\.dev/launcher%40\([^/"]*\)/horizon-launcher-linux-x86_64\.tar\.gz.*|\1|p' \
      | head -1
  '';

  # A versioned url, so only a new version pays the download.
  resolve = ''
    url="https://dl.playhorizon.dev/launcher%40$version/horizon-launcher-linux-x86_64.tar.gz"
    jq -n --arg url "$url" --arg hash "$(prefetch "$url")" '{ $url, $hash }'
  '';
}
