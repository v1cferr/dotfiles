# horizon-shaders-bump: every pack in sources.json to the version Horizon's registry lists now.
# Why the index's sha256 is enough (no download): docs/notes/apps/horizon.md
{
  writeShellApplication,
  curl,
  jq,
}:

writeShellApplication {
  name = "horizon-shaders-bump";
  runtimeInputs = [
    curl
    jq
  ];
  text = builtins.readFile ./bump.sh; # bash in its own file = shellcheck at build time
  meta.mainProgram = "horizon-shaders-bump";
}
