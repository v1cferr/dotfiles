# The zsh config (~/.zshrc). The LOGIN shell is set in modules/nixos/core/users.nix.
# Why the aliases are composed and why the flake path is explicit: docs/notes/repo/shell.md
{
  osConfig,
  lib,
  pkgs,
  ...
}:

let
  # Rule 19: everything this module reaches for, named once.
  inherit (pkgs) gh outdated writeShellApplication;
  ghExe = lib.getExe gh;
  outdatedExe = lib.getExe outdated;

  # A switch replaces the files, never what is already running (Orca 1.4.301 asked for 1.4.304 while
  # 1.4.304 was installed, 10/12/2026): this names what still runs a replaced version.
  staleRunning = lib.getExe (writeShellApplication {
    name = "stale-running";
    text = builtins.readFile ./scripts/stale-running.sh;
  });

  # SSOT of the repo path (rule 11): programs.nh.flake, read here through osConfig.
  flake = osConfig.programs.nh.flake;

  # The bumps go BEFORE the lock (a bump can raise a versioned input), and `&&` stops a half-edited
  # repo. The bumps run from the CHECKOUT, not a path baked in at build time: a fixed bump works on
  # the very next run, with no rebuild and no `exec zsh` first (~5 s of eval, measured 24/10/2026).
  update = "nix run ${flake}#vendored-bump -- ${flake} && ${lockUpdate}";

  # What the nightly CI already updated, gated, built and cached (docs/notes/repo/nix-cache.md).
  # Rebase, not fast-forward: local commits not pushed yet ride on top of the bot's instead of
  # stopping the pull. A nightly that failed leaves the last lock that passed, and says so; one that
  # passed with an input held back (its forge was down) names it, from the run's annotation.
  sync = ''
    git -C ${flake} pull --rebase --autostash && {
      ( cd ${flake} || exit
        read -r id ok day url < <(${ghExe} run list --workflow cache.yml --status completed -L 1 \
          --json databaseId,conclusion,createdAt,url --jq '.[0] | "\(.databaseId) \(.conclusion) \(.createdAt[:10]) \(.url)"')
        [[ -n $id ]] || exit # offline or logged out: say nothing rather than something wrong
        if [[ $ok != success ]]; then
          echo "upgrade: the last nightly did not pass ($day, $url); applying the last lock that did."
        else
          for job in $(${ghExe} run view "$id" --json jobs --jq '.jobs[].databaseId'); do
            ${ghExe} api "repos/{owner}/{repo}/check-runs/$job/annotations" \
              --jq '.[] | select(.message | startswith("held back:")) | "upgrade: \(.message)"'
          done
        fi
      ) 2>/dev/null || true
    }'';

  # ~20 GitHub inputs cost ~20 anonymous API calls per run, and that limit is 60/h per public IP:
  # three upgrades ran it dry on 24/10/2026. gh's token goes in through NIX_CONFIG, in a subshell, so
  # it reaches neither the store, nor `ps`, nor the shell; logged out, the update stays anonymous.
  lockUpdate = ''( t=$(${ghExe} auth token 2>/dev/null) && export NIX_CONFIG="access-tokens = github.com=$t"; nix flake update --flake ${flake} )'';
in
{
  home.packages = [ outdated ]; # `outdated`: the table behind the line `upgrade` prints

  programs.zsh = {
    enable = true;
    enableCompletion = true; # completes commands and paths with Tab (compinit)
    autosuggestion.enable = true; # suggests from history in gray
    syntaxHighlighting.enable = true; # green = it exists, red = it does not
    autocd = true; # typing just the path does the cd

    history = {
      size = 50000; # lines kept in memory during the session
      save = 50000; # lines written to the history file
      ignoreDups = true; # no consecutive duplicate
      ignoreAllDups = true; # on a repeat, the older occurrence goes
      ignoreSpace = true; # a command starting with a space stays out
      expireDuplicatesFirst = true; # pruning kills a duplicate before a unique command
      share = true; # shared between tabs in real time
    };

    # Functions, not aliases: they take arguments, so `rebuild -vv` or `upgrade -vvv` reach nh.
    siteFunctions = {
      # The `-i 0` is what makes this work over SSH: hyprctl otherwise demands
      # HYPRLAND_INSTANCE_SIGNATURE, which only exists inside the graphical session.
      # The island follows it (docs/notes/desktop/island.md#a-task-in-a-terminal): with no shell to
      # tell, over SSH, the call fails quietly and nothing else changes.
      rebuild = ''
        local t0=$SECONDS rc=0
        qs ipc call island task rebuild Rebuild start 0 >/dev/null 2>&1
        nh os switch "$@" ${flake} || rc=$?
        if (( rc == 0 )); then
          qs ipc call island task rebuild Rebuild ok $(( SECONDS - t0 )) >/dev/null 2>&1
          hyprctl -i 0 reload || true
          ${staleRunning} || true
        else
          qs ipc call island task rebuild Rebuild fail $(( SECONDS - t0 )) >/dev/null 2>&1
        fi
        return $rc
      '';
      # The bleeding edge, ahead of the nightly: bumps the lock plus the vendored versions here.
      inherit update;
      # The day-to-day one: what the nightly validated, mostly downloaded from the R2 cache.
      # What the nightly says is behind, from its artifact (docs/notes/repo/outdated.md), then the switch.
      upgrade = ''${sync} && { ${outdatedExe} --brief || true; } && rebuild "$@"'';
      # The macOS Tahoe VM, from its own lab repo (not here); `RAM=4096 THREADS=4 macos` overrides.
      macos = ''
        local lab=$HOME/Projects/Local/macos-kvm-lab
        nix develop "$lab" -c "$lab/bin/macos-kvm" "$@"
      '';
    };

    shellAliases = {
      grep = "grep --color=auto"; # GNU grep colors nothing without it, and NixOS sets no alias

      # CAREFUL: `-d` deletes ALL old generations, so there is no rollback afterwards.
      gc = "sudo nix-collect-garbage -d";

      # Wallpaper: 1 is the main panel and 2 the standing one; wppin keeps what is on screen at boot.
      wp = "wallpaper-shuffle both";
      wppin = "wallpaper-shuffle pin";
      wp1 = "wallpaper-shuffle 1";
      wp2 = "wallpaper-shuffle 2";

      # The on-demand system Tor (polkit, no sudo); boot never raises it. The bar's purple badge follows within 5s.
      tor-on = "systemctl start tor";
      tor-off = "systemctl stop tor";

      # Same as SUPER+L: lock the session, which also hides the vault apps (vault.md).
      lock = "session-lock";

      # ls/ll/la/lt (eza) and cat (bat) live in cli.nix, next to the toolkit.
      ".." = "cd ..";
      "..." = "cd ../..";
    };
  };

  # The terminal editor for git, `systemctl edit` and visudo. Set ONCE here and NOT also as
  # git's core.editor, which would be a second owner of the same decision (rule 14).
  home.sessionVariables.EDITOR = "nano";

  # 1500 and not the tail: mkOrder 2000 belongs to zoxide's init (see cli.nix).
  # Only the TWO bindings that were measured missing came back from the Arch shell; Home, End,
  # Delete and the arrows are already bound, so porting those would be dead config (rule 16).
  programs.zsh.initContent = lib.mkOrder 1500 ''
    bindkey "^[[1;5C" forward-word   # Ctrl+Right: jump a word forward
    bindkey "^[[1;5D" backward-word  # Ctrl+Left: jump a word back

    # Esc Esc prefixes (or strips) sudo on the line being typed. With an EMPTY line it pulls the
    # previous command first, which is the case it actually gets used for.
    sudo-command-line() {
      [[ -z $BUFFER ]] && zle up-history
      if [[ $BUFFER == sudo\ * ]]; then
        LBUFFER="''${LBUFFER#sudo }"
      else
        LBUFFER="sudo $LBUFFER"
      fi
    }
    zle -N sudo-command-line
    bindkey "\e\e" sudo-command-line
  '';
}
