# horizon-launcher-bump: the newest Linux launcher on Horizon's releases page into source.json.
# Why the page and not the GitHub API, and the checksum: docs/notes/apps/horizon.md
{
  mkVendoredBump,
  gnugrep,
  gnused,
}:

mkVendoredBump {
  pname = "horizon-launcher";
  runtimeInputs = [
    gnugrep
    gnused
  ];
  # Mirror builds carried a tag like `0.2.109-mirror.3`, so letters are plausible here.
  versionChars = "0-9a-z.-";

  # The page lists launchers newest first; the first Linux tarball link is the latest. One HTML line
  # can hold many links, so grep splits them before sed takes the first.
  latest = ''
    curl -fsSL https://playhorizon.dev/releases \
      | grep -oE 'https://github\.com/horizon-rust/horizon/releases/download/launcher%40[^/"]+/horizon-launcher-linux-x86_64\.tar\.gz' \
      | sed -n '1s|.*/launcher%40\([^/]*\)/.*|\1|p'
  '';

  # A versioned url, so only a new version pays the download.
  resolve = ''
    url="https://github.com/horizon-rust/horizon/releases/download/launcher%40$version/horizon-launcher-linux-x86_64.tar.gz"
    jq -n --arg url "$url" --arg hash "$(prefetch "$url")" '{ $url, $hash }'
  '';
}
