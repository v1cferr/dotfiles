# AGENT RULES: the machine-wide instructions every coding agent gets, from one file (rule 11).
# Who reads it and where each copy lands: docs/notes/apps/claude-code.md
{ lib, ... }:

{
  # Read by claude-code.nix (/etc/claude-code/CLAUDE.md) and by the home modules of Codex,
  # OpenCode and agy (their global AGENTS.md), so a rule changes in one place for all of them.
  options.my.agents.rules = lib.mkOption {
    type = lib.types.str;
    readOnly = true;
    default = builtins.readFile ./agent-rules.md;
    description = "The machine-wide rules every coding agent reads, from agent-rules.md.";
  };
}
