# <app>-bump: storytold's latest Craft release into pkgs/<app>/source.json, without downloading it.
# Same redirect trick as zapfast-bump: docs/notes/repo/version-bumps.md
{ mkVendoredBump, pname }:

mkVendoredBump {
  inherit pname;

  # /releases/latest REDIRECTS to the tag, so the question is one HEAD with no API token spent.
  latest = ''
    tag=$(curl -fsSLI -o /dev/null -w '%{url_effective}' https://github.com/storytold/${pname}/releases/latest)
    echo "''${tag##*/v}"
  '';

  # The sha256 from the release's (signed) SHA256SUMS.txt, so only a rebuild downloads the tarball.
  resolve = ''
    name="${pname}-$version-linux-x86_64.tar.gz"
    base="https://github.com/storytold/${pname}/releases/download/v$version"
    hex=$(curl -fsSL "$base/SHA256SUMS.txt" | awk -v n="$name" '$2 == n { print $1 }')
    [ -n "$hex" ] || { echo "${pname}-bump: SHA256SUMS.txt does not list $name" >&2; exit 1; }
    jq -n --arg url "$base/$name" --arg hash "$(sri sha256 "$hex")" '{ $url, $hash }'
  '';
}
