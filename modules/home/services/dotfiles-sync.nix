# DOTFILES SYNC: every 15 min, fast-forward the clone to GitHub when it is only BEHIND; never a
# rebase, merge or stash, anything else is a bubble. No note: the script below is the whole story.
{
  pkgs,
  config,
  osConfig,
  ...
}:

let
  # Rule 19: everything this module reaches for, named once.
  inherit (pkgs)
    coreutils
    git
    libnotify
    writeShellApplication
    ;

  # The clone nh builds from, so this follows the repo wherever the host declares it.
  repo = osConfig.programs.nh.flake;
  state = "${config.xdg.stateHome}/dotfiles-sync";

  sync = writeShellApplication {
    name = "dotfiles-sync";
    runtimeInputs = [
      coreutils
      git
      libnotify
    ];
    text = ''
      repo=${repo}
      state=${state}
      notify() { notify-send -a dotfiles -i git "$@" || true; }

      # A machine without the clone, or offline: nothing to do, the next tick retries.
      [[ -d "$repo/.git" ]] || exit 0
      cd "$repo"
      git fetch --quiet origin main || exit 0

      # Only on main, and never in the middle of a rebase (HEAD is detached there).
      [[ "$(git symbolic-ref --short -q HEAD || true)" == main ]] || exit 0

      read -r ahead behind < <(git rev-list --left-right --count main...origin/main)
      ((behind > 0)) || exit 0

      # DIVERGED: a rebase can conflict, so that one is mine to run. Warned ONCE per remote head,
      # or every tick would repeat the same bubble.
      if ((ahead > 0)); then
        remote=$(git rev-parse origin/main)
        mkdir -p "$state"
        if [[ "$(cat "$state/warned" 2>/dev/null || true)" != "$remote" ]]; then
          notify -u critical "dotfiles diverged" \
            "$ahead local and $behind remote commit(s). Run 'git pull' in $repo by hand."
          echo "$remote" >"$state/warned"
        fi
        exit 0
      fi

      # BEHIND ONLY: a fast-forward. Git itself refuses it, touching nothing, when an uncommitted
      # file would be overwritten, so a dirty tree is safe.
      subjects=$(git log --format='- %s' main..origin/main | head -n 5)
      if git merge --ff-only --quiet origin/main; then
        notify "dotfiles: pulled $behind commit(s)" "$subjects"
      else
        notify -u critical "dotfiles: pull refused" \
          "Local changes in $repo collide with $behind incoming commit(s). Commit or stash, then 'git pull'."
      fi
    '';
  };
in
{
  home.packages = [ sync ]; # also a command, to sync now: `dotfiles-sync`

  systemd.user.services.dotfiles-sync = {
    Unit.Description = "Fast-forwards the dotfiles clone to github.com/v1cferr/dotfiles";
    Service = {
      Type = "oneshot";
      ExecStart = "${sync}/bin/dotfiles-sync";
    };
  };
  # 2 min after login catches what was pushed while this machine was off; then every 15 min.
  systemd.user.timers.dotfiles-sync = {
    Unit.Description = "Schedules the dotfiles fast-forward";
    Timer = {
      OnStartupSec = "2min";
      OnUnitActiveSec = "15min";
    };
    Install.WantedBy = [ "timers.target" ];
  };
}
