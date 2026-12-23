# claude-code-bump: Anthropic's latest Claude Code into source.json, without downloading it.
# Why `latest` and not the `stable` channel: docs/notes/apps/claude-code.md
{ mkVendoredBump }:

let
  base = "https://downloads.claude.ai/claude-code-releases";
in
mkVendoredBump {
  pname = "claude-code";

  # A plain text file holding the version, the same one nixpkgs' update.sh reads.
  latest = ''
    curl -fsSL ${base}/latest
  '';

  # The .zst manifest and not manifest.json: unstable's recipe unpacks the binary with unzstd.
  resolve = ''
    m=$(curl -fsSL "${base}/$version/manifest.zst.json" | jq -ec '.platforms."linux-x64"')
    jq -n --arg url "${base}/$version/linux-x64/$(jq -er .binary <<<"$m")" \
      --arg hash "$(sri sha256 "$(jq -er .checksum <<<"$m")")" '{ $url, $hash }'
  '';
}
