# Sunshine on the laptop: my screen on the phone, through the tunnel only and in my session only.
# What differs from the desk: docs/notes/network/sunshine.md#the-t480s-as-a-host
{ config, lib, ... }:

let
  port = offset: config.services.sunshine.settings.port + offset;
  # Units are global to every account, and this laptop has two: in Cesar's GNOME session (or GDM's
  # greeter) the wlr capture cannot work and the healthcheck would restart it forever.
  mine.unitConfig.ConditionUser = "v1cferr";
in
{
  my.services.sunshine = true;

  # Only what a stream uses. The admin panel (port+1) stays shut: it answers on localhost.
  networking.firewall.interfaces.wg0 = {
    allowedTCPPorts = map port [
      (-5)
      0
      21
    ];
    allowedUDPPorts = map port [
      9
      10
      11
    ];
  };

  # The module's value is the desk's LAN address; here the panel is only opened on the laptop itself.
  # A literal: `settings` cannot read its own port without recursing.
  services.sunshine.settings.csrf_allowed_origins = lib.mkForce "https://localhost:47990";

  # H.264 only: streaming HEVC from the UHD 620 aborted Sunshine within seconds, 5 times out of 5
  # (25/12/2026), and H.264 held. 1 = do not offer HEVC, so the client takes H.264.
  services.sunshine.settings.hevc_mode = 1;

  systemd.user.services = {
    sunshine = mine;
    sunshine-healthcheck = mine;
    hypridle-guard = mine;
  };
}
