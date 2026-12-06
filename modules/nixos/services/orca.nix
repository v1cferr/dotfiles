# ORCA (system): the managed policy in /etc, the one Orca setting a file can own: telemetry off.
# A COPY and not a store link, because Orca refuses a symlinked policy: docs/notes/apps/orca.md
{ ... }:

{
  environment.etc."orca/managed-policy.json" = {
    text = builtins.toJSON { disableTelemetry = true; };
    mode = "0644";
  };
}
