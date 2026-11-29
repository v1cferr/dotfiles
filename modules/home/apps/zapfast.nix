# ZapFast: a native WhatsApp client linked as a companion device (~200 MB instead of a browser tab).
# Unofficial, so it carries a ban risk; the trade-off and the fallback: docs/notes/apps/zapfast.md
{ pkgs, ... }:

let
  # Rule 19: everything this module reaches for, named once.
  inherit (pkgs) coreutils ffmpeg writeShellApplication;

  # wa-video: a copy WhatsApp accepts, next to the original. ZapFast sends a file as it is, and an
  # OBS recording (AV1, 1440p, 180 fps, ~400 MB) fails with only "an operation failed".
  waVideo = writeShellApplication {
    name = "wa-video";
    runtimeInputs = [
      coreutils
      ffmpeg
    ];
    text = ''
      # The interactive shell exports alsa built on a newer glibc, which breaks the store's ffmpeg.
      unset LD_LIBRARY_PATH
      [ $# -gt 0 ] || { echo "usage: wa-video <video>..." >&2; exit 2; }
      for src in "$@"; do
        out="''${src%.*} whatsapp.mp4"
        # H.264 High + AAC, the longer side at most 1920 px, at most 30 fps, moov up front.
        ffmpeg -hide_banner -loglevel error -stats -y -i "$src" \
          -vf "scale='min(1920,iw)':'min(1920,ih)':force_original_aspect_ratio=decrease:force_divisible_by=2" \
          -fpsmax 30 -c:v libx264 -preset medium -crf 23 -maxrate 6M -bufsize 12M \
          -pix_fmt yuv420p -profile:v high -c:a aac -b:a 128k -movflags +faststart "$out"
        echo "$(du -h "$out" | cut -f1)  $out"
      done
    '';
  };
in
{
  home.packages = [
    pkgs.zapfast # the vendored release binary, pkgs/zapfast
    waVideo
  ];
}
