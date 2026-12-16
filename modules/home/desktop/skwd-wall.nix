# SKWD-WALL: live wallpapers (video, Wallpaper Engine scenes) plus its gallery GUI, on this desk only.
# Why not upstream's NixOS module, the fallback to hyprpaper and the state: docs/notes/desktop/wallpaper.md
{ inputs, pkgs, ... }:

let
  skwd = inputs.skwd-wall.packages.${pkgs.stdenv.hostPlatform.system}.default;
in
{
  home.packages = [ skwd ]; # the GUI, skwd-helm, the daemon and its .desktop entry
}
