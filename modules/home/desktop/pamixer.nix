# PAMIXER: the volume from a terminal, by hand; no bind and no script calls it.
# The session tools and why this one is only on the desk: docs/notes/desktop/hypr.md
{ pkgs, ... }:

let
  inherit (pkgs) pamixer;
in
{
  home.packages = [ pamixer ];
}
