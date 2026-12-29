# THE ALARM, shared by every root unit that must reach me: the journal plus a critical bubble in
# every live session. Why two channels and why runuser: docs/notes/boot-and-storage/btrfs.md#the-alarm
{
  config,
  lib,
  pkgs,
  ...
}:

let
  # Rule 19: everything this module reaches for, named once.
  inherit (pkgs)
    coreutils
    libnotify
    systemd
    util-linux
    writeShellApplication
    ;

  bubble = import ./alert-bubble.nix {
    inherit
      coreutils
      libnotify
      systemd
      writeShellApplication
      ;
  };

  # The machine's real users (an SSOT from users.users, rule 11): who can get the bubble.
  normalUsers = lib.attrNames (lib.filterAttrs (_: u: u.isNormalUser) config.users.users);
in
{
  options.my.alert = lib.mkOption {
    type = lib.types.package;
    readOnly = true;
    description = ''
      `alert <app> <icon> <title> <body>`: the journal, then a critical bubble per live session.
      With `--single` first, it takes the place of that app's last one, and `alert --close <app>`
      takes it off the screen.
    '';
    default = writeShellApplication {
      name = "alert";
      runtimeInputs = [
        coreutils
        util-linux
      ];
      text = ''
        mode=show
        case "$1" in --single | --close) mode="''${1#--}"; shift ;; esac

        if [ "$mode" != close ]; then
          printf '%s ALERT: %s\n%s\n' "''${1^^}" "$3" "$4" >&2
        fi

        # An array, not `for u in <list>`: Nix may generate ONE name and shellcheck flags the loop.
        users=( ${lib.escapeShellArgs normalUsers} )
        for u in "''${users[@]}"; do
          uid="$(id -u "$u" 2>/dev/null)" || continue
          bus="/run/user/$uid/bus"
          [ -S "$bus" ] || continue   # no live session, so only the journal, and that is fine
          # The ABSOLUTE path: runuser can rebuild the PATH and the script would fall out of reach.
          runuser -u "$u" -- env "DBUS_SESSION_BUS_ADDRESS=unix:path=$bus" "XDG_RUNTIME_DIR=/run/user/$uid" \
            ${lib.getExe bubble} "$mode" "$@" || true
        done
      '';
    };
  };
}
