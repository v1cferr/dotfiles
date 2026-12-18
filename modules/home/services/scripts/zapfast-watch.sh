# shellcheck shell=bash
# zapfast-watch: one push per problem, ZapFast down or its archive stale, until the problem clears.
# Run by its timer (zapfast-watch.nix); the state is one empty file per open problem.
state="${STATE_DIRECTORY:?run it from zapfast-watch.service}"
archive="$HOME/.local/state/zapfast/accounts/1/archive.db"
stale_after=$((3 * 3600))

# alert PROBLEM TITLE MESSAGE: push once, then stay quiet until `recovered PROBLEM`. A failed push
# exits before the touch (set -e), so the next run tries again.
alert() {
  [ -e "$state/$1" ] && return 0
  notify -p high -T warning "$2" "$3"
  touch "$state/$1"
}
recovered() { rm -f "$state/$1"; }

if ! pgrep -u "$(id -u)" -x .zapfast-wrappe >/dev/null; then
  alert down "ZapFast is not running" \
    "The Orca bot's WhatsApp archive stops updating until ZapFast is opened again."
  exit 0 # a stale archive follows from this, so one push covers both
fi
recovered down

# The WAL takes every write and a checkpoint moves it into archive.db, so the newer of the two counts.
newest=$(stat -c %Y "$archive" "$archive-wal" 2>/dev/null | sort -n | tail -n 1 || true)
age=$(($(date +%s) - ${newest:-0}))
if [ "$age" -ge "$stale_after" ]; then
  alert stale "ZapFast archive is stale" \
    "No write in $((age / 3600)) h although ZapFast is running: check its link (phone, Linked devices) and ~/.local/state/zapfast/zapfast.log."
else
  recovered stale
fi
