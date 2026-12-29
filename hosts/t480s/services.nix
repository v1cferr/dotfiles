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

  # Orca Mobile reaches this laptop as a VPN peer, at home and away: docs/notes/apps/orca.md
  my.orca = {
    mobileAddress = "10.10.10.7"; # its wg0 address (vpn.nix)
    mobileInterfaces = [ "wg0" ];
    newProjectsOn = "91ab7d56-c0b7-44d3-b177-2d4d84db6c44"; # `desktop`, the desk's Orca as saved here
  };

  # Claude Code deletes transcripts older than 30 days by default; on this laptop they are kept.
  # Managed settings, so it holds for both accounts (modules/nixos/services/claude-code.nix).
  my.claude.managedSettings.cleanupPeriodDays = 100000;
}
