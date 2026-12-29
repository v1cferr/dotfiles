# shellcheck shell=bash
# zap-bridge-alert: the push when zap-bridge gives up, run by its OnFailure (zap-bridge.nix).
# At most one a day: every rebuild starts the failed unit again, several times.
stamp="${XDG_RUNTIME_DIR:?}/zap-bridge-alerted"
if [ -n "$(find "$stamp" -mmin -1440 2>/dev/null)" ]; then
  exit 0
fi

# systemd hands the failed unit's exit status to its OnFailure unit; 3 is "logged out or replaced".
if [ "${MONITOR_EXIT_STATUS:-}" = 3 ]; then
  notify -p high -T warning "zap-bridge lost its WhatsApp login" \
    "The bot answers nobody and messages are NOT being stored. On the desk, in a terminal: zap-relink"
else
  notify -p high -T warning "zap-bridge is down" \
    "It failed and systemd gave up restarting it. On the desk: journalctl --user -u zap-bridge"
fi
touch "$stamp" # only after the push went out; a failed one is retried
