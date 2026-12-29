# shellcheck shell=bash
# zap-relink: links the bridge's WhatsApp device from scratch, with the QR in this terminal.
# The old session is set aside, never deleted, and comes back if the login does not finish.
state="$HOME/.local/state/zap-bridge"
old="$state/old-session-$(date +%Y%m%d-%H%M%S)"
linked=0

connected() { curl -s -m 2 127.0.0.1:8787/healthz | grep -q '"connected":true'; }

# shellcheck disable=SC2329 # the EXIT trap calls it
finish() {
  trap - EXIT INT
  if [ "$linked" = 0 ] && [ -e "$old/session.db" ]; then
    rm -f "$state"/session.db*
    mv "$old"/session.db* "$state"/
    rmdir "$old"
    systemctl --user start zap-bridge || true
    echo "Login not finished: the previous session is back in place."
  fi
}
trap finish EXIT
trap 'exit 130' INT

if connected; then
  echo "The bridge is CONNECTED right now; a new link is probably not what it needs."
fi
echo "On the bot's phone: WhatsApp > Linked devices > remove zap-bridge's device, if it is listed."
echo "Leave ZapFast alone, it is another device."
read -rp "Enter to continue (Ctrl+C cancels)... "

systemctl --user stop zap-bridge
if [ -e "$state/session.db" ]; then
  mkdir -m 700 "$old"
  mv "$state"/session.db* "$old"/
fi

zap-bridge login
linked=1
rm -f "${XDG_RUNTIME_DIR:?}/zap-bridge-alerted" # the next drop is a new problem
systemctl --user start zap-bridge

for _ in {1..30}; do
  if connected; then
    echo "OK: linked and connected. Send the bot a message to check."
    [ ! -d "$old" ] || echo "Once it answers, delete the old session: rm -r '$old'"
    exit 0
  fi
  sleep 1
done
echo "Linked, but not connected after 30 s. The end of its log:"
journalctl --user -u zap-bridge -n 15 --no-pager -o cat
exit 1
