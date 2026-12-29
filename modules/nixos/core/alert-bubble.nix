# `my.alert`'s half that runs as the user, on their own bus: shows the bubble and, for `--single`,
# remembers it so it can be closed later: docs/notes/boot-and-storage/btrfs.md#one-at-a-time
{
  writeShellApplication,
  coreutils,
  libnotify,
  systemd,
}:

writeShellApplication {
  name = "alert-bubble";
  runtimeInputs = [
    coreutils
    libnotify
    systemd
  ];
  text = ''
    # show|single <app> <icon> <title> <body>, or close <app>
    mode="$1"
    app="$2"
    # "<bus name of the server> <id>", in the session's own dir: it goes away with the session.
    mark="$XDG_RUNTIME_DIR/alert-$app"

    show() { notify-send "$@" -a "$app" -u critical -i "$icon" "$title" "$body"; }

    # To the very server that showed it: a restarted shell counts its ids from 1 again, so the same
    # number there is somebody else's notification.
    close() {
      [ -f "$mark" ] || return 0
      read -r server id < "$mark" || true
      rm -f "$mark"
      busctl --user --timeout=5 call "$server" /org/freedesktop/Notifications \
        org.freedesktop.Notifications CloseNotification u "$id" >/dev/null 2>&1 || true
    }

    if [ "$mode" = close ]; then
      close
      exit 0
    fi
    icon="$3"
    title="$4"
    body="$5"
    if [ "$mode" = show ]; then
      show
      exit 0
    fi

    # Closed and sent again, not `notify-send -r`: the shell updates that one in silence.
    close
    id="$(show -p)"
    server="$(busctl --user --timeout=5 call org.freedesktop.DBus / org.freedesktop.DBus \
      GetNameOwner s org.freedesktop.Notifications)" # s ":1.42"
    server="''${server#*\"}"
    echo "''${server%\"*} $id" > "$mark"
  '';
}
