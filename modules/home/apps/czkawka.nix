# CZKAWKA: finds what is DISPOSABLE (duplicates, empties), where filelight only shows size.
# What each disk tool answers, and why only the desk: docs/notes/boot-and-storage/disk-hygiene.md
{ pkgs, ... }:

let
  inherit (pkgs) czkawka;
in
{
  home.packages = [ czkawka ];
}
