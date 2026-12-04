# shellcheck shell=bash
# vault-approve [-p] NAME...: asks the phone/watch to release vault apps (-p: the vault password
# was already typed right, said in the title). It publishes one ntfy message with
# Approve/Deny `http` buttons; a tap makes the PHONE post "vault approve|deny <nonce>" back to the
# same topic, which this script is already streaming. Exit 0 approved, 2 denied, 1 expired or no
# topic (the card stays on the password). The nonce lives only in this process: one prompt, one
# use, $VAULT_APPROVE_TTL seconds. Threat model and limits: docs/notes/desktop/vault.md
set -uo pipefail

secret=/run/secrets/ntfy_topic
ttl="${VAULT_APPROVE_TTL:-60}"
log() { logger -t vault-approve -- "$*"; }

prefix="Unlock"
if [ "${1:-}" = "-p" ]; then
  prefix="Password OK. Unlock"
  shift
fi
[ "$#" -gt 0 ] || { echo "usage: vault-approve [-p] NAME..." >&2; exit 2; }
[ -r "$secret" ] || exit 1
topic="$(tr -d '[:space:]' <"$secret")"
[ -n "$topic" ] || exit 1

apps="$(printf '%s, ' "$@")"
apps="${apps%, }"
nonce="$(od -An -tx1 -N16 /dev/urandom | tr -d ' \n')"
since="$(date +%s)"

# Subscribe BEFORE publishing, so a fast tap can never land in the gap. `exec` makes $! the
# timeout itself, which forwards our TERM to curl when Quickshell stops this process.
exec 3< <(exec timeout "$ttl" curl --silent --no-buffer "https://ntfy.sh/$topic/json?since=$since")
stream=$!
trap 'kill "$stream" 2>/dev/null' EXIT

# The answers go back silent (priority 1) and the buttons clear the card on the watch.
body="$(jq -n --arg topic "$topic" --arg apps "$apps" --arg nonce "$nonce" --arg ttl "$ttl" --arg prefix "$prefix" '
  def answer($label; $verb): {action: "http", label: $label, url: ("https://ntfy.sh/" + $topic),
    method: "POST", headers: {"X-Priority": "1", "X-Tags": "lock"},
    body: ("vault " + $verb + " " + $nonce), clear: true};
  {topic: $topic, title: ($prefix + " " + $apps + "?"), priority: 4, tags: ["lock"],
   message: ("The desk vault is asking. Expires in " + $ttl + " s."),
   actions: [answer("Approve"; "approve"), answer("Deny"; "deny")]}')"

if ! curl --silent --show-error --fail --max-time 10 \
  --header "Content-Type: application/json" --data "$body" https://ntfy.sh >/dev/null; then
  log "publish failed for $apps"
  exit 1
fi
log "asked for $apps"

# Only the exact answer to THIS nonce counts; our own publish and anything else on the topic pass.
while IFS= read -r line <&3; do
  msg="$(jq -r 'select(.event == "message") | .message' <<<"$line" 2>/dev/null)"
  case "$msg" in
    "vault approve $nonce") log "approved $apps"; exit 0 ;;
    "vault deny $nonce") log "denied $apps"; exit 2 ;;
  esac
done
log "expired for $apps"
exit 1
