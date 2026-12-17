# SHUTDOWN: how long systemd waits for a unit to stop before the SIGKILL, and what may trigger it.
# Where the 90s came from and why the two sides differ: docs/notes/boot-and-storage/shutdown.md
{ lib, ... }:

{
  # 30 s and not less: `docker compose down` gives each container 10 s of grace.
  systemd.settings.Manager.DefaultTimeoutStopSec = "30s";

  # The user's session: 5 s. This is where the 90 s lived (VS Code's scope).
  systemd.user.settings.Manager.DefaultTimeoutStopSec = "5s";

  # The desk's case buttons do nothing while running: shutdown is ssh/CLI only. Holding power ~4 s
  # still forces off (firmware). Defaults only, so a laptop host can give its keys back.
  services.logind.settings.Login = lib.mapAttrs (_: lib.mkDefault) {
    HandlePowerKey = "ignore";
    HandlePowerKeyLongPress = "ignore";
    HandleRebootKey = "ignore";
    HandleSuspendKey = "ignore";
    HandleHibernateKey = "ignore";
  };
}
