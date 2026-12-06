# ORCA: the agentic development environment (parallel agents in git worktrees), from llm-agents.nix.
# Why that source, and what of its config stays mutable: docs/notes/apps/orca.md
{ pkgs, ... }:

let
  inherit (pkgs.unstable.llm-agents) orca;
in
{
  # `orca-ide` is the desktop app, `orca` its CLI. Nothing starts at login: it is opened by hand.
  home.packages = [ orca ];
}
