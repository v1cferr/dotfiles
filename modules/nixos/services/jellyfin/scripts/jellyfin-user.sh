#!/usr/bin/env bash
# Create a Jellyfin user, or set one's password, over the local API: docs/notes/services/jellyfin.md
# Passwords and the token go through the environment and stdin, never through argv.
set -euo pipefail

usage() {
  echo "usage: jellyfin-user add <name>      create a non-admin user with a generated password"
  echo "       jellyfin-user passwd <name>   set another user's password"
  echo "JELLYFIN_ADMIN picks the admin account (default: $USER)"
}

api=http://localhost:8096
public_url=${JELLYFIN_PUBLIC_URL:-$api}
admin=${JELLYFIN_ADMIN:-$USER}
client='MediaBrowser Client="jellyfin-user", Device="cli", DeviceId="jellyfin-user", Version="1.0"'

die() {
  echo "jellyfin-user: $*" >&2
  exit 1
}

call() { # method, path, auth header, extra curl arguments
  local method=$1 path=$2 auth=$3
  shift 3
  curl -sS --fail-with-body -X "$method" "$api$path" -H 'Content-Type: application/json' \
    -H @<(printf 'Authorization: %s\n' "$auth") "$@"
}

login() { # user, password
  U=$1 P=$2 jq -n '{Username: env.U, Pw: env.P}' |
    call POST /Users/AuthenticateByName "$client" -d @-
}

admin_login() {
  local password token
  read -rsp "Jellyfin password of $admin: " password
  echo
  token=$(login "$admin" "$password" | jq -er .AccessToken) || die "login as $admin failed, nothing changed"
  auth="$client, Token=\"$token\""
}

add() {
  local name=$1 hex password user id
  hex=$(od -An -N8 -tx1 /dev/urandom | tr -d ' \n')
  password="${hex:0:4}-${hex:4:4}-${hex:8:4}-${hex:12:4}"

  user=$(N=$name P=$password jq -n '{Name: env.N, Password: env.P}' | call POST /Users/New "$auth" -d @-) ||
    die "$name was not created, does it exist already? $user"
  id=$(jq -er .Id <<<"$user")

  # The lockout is the only brake on guessing: the server is on the internet with no fail2ban jail.
  jq '.Policy | .IsAdministrator = false | .IsDisabled = false | .EnableAllFolders = true
    | .EnableRemoteAccess = true | .EnableMediaPlayback = true
    | .EnableContentDeletion = false | .EnableContentDeletionFromFolders = []
    | .LoginAttemptsBeforeLockout = 10' <<<"$user" |
    call POST "/Users/$id/Policy" "$auth" -d @- >/dev/null ||
    die "$name exists but its policy was refused, fix it in Dashboard > Users"

  login "$name" "$password" | jq -e '.User.Policy | (.IsAdministrator | not)
    and (.EnableContentDeletion | not) and .EnableAllFolders and .EnableRemoteAccess
    and .LoginAttemptsBeforeLockout == 10' >/dev/null ||
    die "$name exists but its login or policy does not match, check Dashboard > Users"

  printf 'Created, login and policy verified.\n\nServer: %s\nUser: %s\nPassword: %s\n' \
    "$public_url" "$name" "$password"
}

passwd() {
  local name=$1 id new again
  id=$(call GET /Users "$auth" |
    U=$name jq -er '.[] | select((.Name | ascii_downcase) == (env.U | ascii_downcase)) | .Id') ||
    die "no user called $name, nothing changed"

  read -rsp "New password of $name: " new
  echo
  read -rsp "Again: " again
  echo
  [[ -n $new && $new == "$again" ]] || die "empty or different passwords, nothing changed"

  N=$new jq -n '{NewPw: env.N}' | call POST "/Users/Password?userId=$id" "$auth" -d @- >/dev/null ||
    die "Jellyfin refused the new password"
  login "$name" "$new" | jq -e .AccessToken >/dev/null ||
    die "password sent, but the test login failed, check Dashboard > Users"
  echo "Password of $name changed, login verified."
}

[[ $# -eq 2 && ($1 == add || $1 == passwd) ]] || {
  usage >&2
  exit 2
}
admin_login
"$1" "$2"
