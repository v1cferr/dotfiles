# ZapFast kept up for the Orca bot that reads its archive: open at login, back after a crash.
# Why on-failure and not always, and what counts as healthy: docs/notes/apps/zapfast.md
{ ... }:

{
  # The autostart panel's unit: tray-only, Restart=on-failure, one instance (modules/home/desktop/autostart.nix).
  my.autostart.zapfast = true;
}
