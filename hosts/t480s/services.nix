# THE PANEL: which optional services THIS machine turns on. Edit and rebuild.
# The keys come from modules/nixos/services/toggles.nix; the desk's panel is hosts/ex-b560m-v5/services.nix.
{ ... }:

{
  my.services = {
    # Hourly local @home snapshots: the laptop's ONLY undo. Added on 29/11/2026, the day
    # ~/.claude/projects (every session transcript and memory) vanished with nothing to restore.
    # /.snapshots is @snapshots (disko.nix), and @home holds BOTH homes, so Cesar's is snapshotted too.
    btrbk = true;
  };
}
