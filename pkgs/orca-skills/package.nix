# The Orca skills, written by the installed Orca's own installer, so each stub matches its binary.
# Which ones and why the rest stay out: docs/notes/apps/orca.md
{
  lib,
  orca,
  runCommand,
}:

let
  # The ONE list: the managed Claude layer and ~/.agents/skills both read `passthru.names`.
  names = [
    "orca-cli" # worktrees, terminals and Orca's embedded browser, the same in every account
    "orchestration" # Orca worker agents (Codex or Claude) that report back
    "orca-computer-use" # GUI apps over AT-SPI; on Linux no screenshot, hotkey or drag
    "orca-plugin-authoring" # Orca plugins, like orca-git-sync
    "orca-emulator-android" # adb devices and emulators, in Orca's emulator pane
    "orca-jira" # Jira issues through Orca's saved Jira connection
  ];
in
runCommand "orca-skills-${orca.version}"
  {
    passthru = { inherit names; };
    meta.description = "Orca's bundled agent skills, as shipped by Orca ${orca.version}";
  }
  ''
    # The installer reads its bundled registry offline and writes under $HOME/.agents/skills.
    export HOME=$TMPDIR/home
    ${orca}/lib/Orca/resources/bin/orca-ide skills install --agent universal \
      ${lib.concatMapStringsSep " " (n: "--skill ${n}") names}
    mkdir -p $out
    cp -r $HOME/.agents/skills/. $out/
  ''
