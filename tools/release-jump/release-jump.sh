# shellcheck shell=bash
# release-jump: activate the NixOS release pinned in the lock on THIS machine, in two runs around a
# reboot (no process survives one). Which run it is comes from comparing the running release with
# the pinned one. The procedure it follows: docs/notes/repo/release-lifecycle.md

repo=${NH_FLAKE:-$PWD}
[ -f "$repo/flake.lock" ] || { echo "release-jump: no flake.lock in $repo (set NH_FLAKE)" >&2; exit 2; }
host=$(hostname)

bold=$'\e[1m' green=$'\e[32m' red=$'\e[31m' yellow=$'\e[33m' reset=$'\e[0m'
step() { printf '\n%s==> %s%s\n' "$bold" "$*" "$reset"; }
ok() { printf '  %s✓%s %s\n' "$green" "$reset" "$*"; }
bad() { printf '  %s✗%s %s\n' "$red" "$reset" "$*"; failures=$((failures + 1)); }
warn() { printf '  %s!%s %s\n' "$yellow" "$reset" "$*"; }
ask() { local a; read -r -p "$1 [y/N] " a; [[ "$a" == [yY]* ]]; }

pinned() { jq -r '.nodes.nixpkgs.original.ref' "$repo/flake.lock" | sed 's/^nixos-//'; }
running=$(nixos-version | cut -c1-5)
failures=0

prepare() {
  local ver=$1
  step "Pulling $repo"
  git -C "$repo" pull --rebase --autostash
  ver=$(pinned)
  [ "$running" != "$ver" ] || { echo "Already on $ver after the pull; run it again to verify."; exit 0; }
  echo "Running $running, the lock pins $ver: preparing the jump on $host."

  # The nightly run is what fills the R2 cache, so a green one means the boot below downloads.
  step "Last nightly cache run"
  if command -v gh >/dev/null && conclusion=$(gh run list -R v1cferr/dotfiles --workflow cache.yml --limit 1 --json conclusion --jq '.[0].conclusion' 2>/dev/null); then
    if [ "$conclusion" = success ]; then ok "cache.yml: success"; else
      warn "cache.yml: ${conclusion:-still running}, so more may compile here"
      ask "Continue anyway?" || exit 1
    fi
  else
    warn "could not ask GitHub (gh missing or logged out); skipping"
  fi

  # A rollback brings back /nix/store, never /var/lib or /home: these are the only way back for a
  # service that migrated its data on first start (26.11: Jellyfin 12).
  step "Read-only snapshots of the state"
  for pair in "/:@-pre-$ver" "/home:@home-pre-$ver"; do
    src=${pair%%:*} dst=/.snapshots/${pair#*:}
    if sudo test -e "$dst"; then ok "$dst already exists"; else
      sudo btrfs subvolume snapshot -r "$src" "$dst" >/dev/null && ok "$src -> $dst"
    fi
  done

  # boot, never switch or test: those would swap systemd, D-Bus and PipeWire under this session.
  step "nixos-rebuild boot (the old generation stays in Limine's menu)"
  sudo nixos-rebuild boot --flake "$repo#$host"

  step "Ready"
  echo "Reboot, then run 'release-jump' again to verify. If the new one does not reach a desktop,"
  echo "pick the previous generation in Limine's menu."
  if ask "Reboot now?"; then systemctl reboot; fi
}

verify() {
  local ver=$1
  step "Automatic checks on $ver"
  if [[ "$(nixos-version)" == "$ver".* ]]; then ok "nixos-version: $(nixos-version)"; else bad "nixos-version: $(nixos-version)"; fi

  if out=$(sudo sbctl verify 2>&1) && ! grep -q "not signed" <<<"$out"; then ok "Secure Boot: every boot file signed"
  else bad "Secure Boot: sbctl verify reports an unsigned file"; fi

  if vainfo 2>&1 | grep -q "iHD"; then ok "VA-API on the iHD driver"; else bad "VA-API: vainfo does not show iHD (video decode fell back to the CPU)"; fi

  failed=$(systemctl --failed --no-legend --plain | awk '{print $1}' | tr '\n' ' ')
  if [ -z "$failed" ]; then ok "no failed system unit"; else bad "failed system units: $failed"; fi
  failed=$(systemctl --user --failed --no-legend --plain | awk '{print $1}' | tr '\n' ' ')
  if [ -z "$failed" ]; then ok "no failed user unit"; else bad "failed user units: $failed"; fi

  for unit in fail2ban jellyfin docker; do
    systemctl cat "$unit.service" >/dev/null 2>&1 || continue
    if systemctl is-active --quiet "$unit"; then ok "$unit is active"; else bad "$unit is not active"; fi
  done
  if systemctl cat jellyfin.service >/dev/null 2>&1; then
    if curl -fsS --max-time 20 http://127.0.0.1:8096/health 2>/dev/null | grep -q Healthy; then ok "Jellyfin answers Healthy (its migration is done)"
    else warn "Jellyfin does not answer Healthy yet; its first start migrates the database, give it a minute and run again"; fi
  fi

  timers=$(systemctl list-timers --all --no-legend 'btrfs-scrub@*' | wc -l)
  if [ "$timers" -gt 0 ]; then ok "btrfs scrub: $timers timer(s) on the template"; else bad "btrfs scrub: no btrfs-scrub@ timer"; fi

  errors=$(journalctl -b -p err -q --no-pager | wc -l)
  if [ "$errors" -eq 0 ]; then ok "no error in this boot's journal"; else warn "$errors error line(s) in this boot's journal: journalctl -b -p err"; fi

  step "Check by eye"
  cat <<'EOF'
  - Hyprland, the Quickshell bar, and one lock/unlock of the screen
  - VS Code or Bitwarden opens without an extra keyring password
  - sound on the speakers, a Bluetooth headset connects
  - the FAI and UFSCar VPNs come up; ssh workstation; ls ~/FAI-workstation ~/Drive
  - Jellyfin shows the library; Steam, a Hydra game and Battle.net (`game battle-net`) start; Moonlight connects
EOF

  step "Result"
  if [ "$failures" -eq 0 ]; then
    echo "All automatic checks passed. After a week of normal use: release-jump done"
  else
    echo "$failures check(s) failed. To go back: release-jump rollback"
  fi
  [ "$failures" -eq 0 ]
}

rollback() {
  step "Back to the previous generation"
  sudo nixos-rebuild switch --rollback
  ver=$(pinned)
  snap=/.snapshots/@-pre-$ver/var/lib/jellyfin
  if sudo test -d "$snap" && ask "Restore Jellyfin's state from before $ver?"; then
    sudo systemctl stop jellyfin
    sudo rsync -aHAX --delete "$snap/" /var/lib/jellyfin/
    sudo systemctl start jellyfin && ok "Jellyfin restored from $snap"
  fi
  echo "Revert the jump in the repo too (git revert), or the next upgrade brings $ver back."
}

done_() {
  ver=$(pinned)
  step "Deleting the pre-$ver snapshots (they grow as the system rewrites blocks)"
  for s in "/.snapshots/@-pre-$ver" "/.snapshots/@home-pre-$ver"; do
    if sudo test -e "$s"; then sudo btrfs subvolume delete "$s"; else ok "$s is already gone"; fi
  done
}

case "${1:-}" in
  rollback) rollback ;;
  done) done_ ;;
  "")
    ver=$(pinned)
    if [ "$running" != "$ver" ]; then prepare "$ver"
    elif sudo test -e "/.snapshots/@-pre-$ver"; then verify "$ver"
    else echo "Running $running, which is the pinned release, and no jump is in progress."; fi
    ;;
  *) echo "usage: release-jump [rollback|done]" >&2; exit 2 ;;
esac
