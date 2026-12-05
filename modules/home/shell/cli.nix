# The modern CLI toolkit. Each tool filled a REAL gap in a debugging session, not a list slot.
# Which gap, and why difftastic was passed over: docs/notes/repo/shell.md
{
  config,
  pkgs,
  lib,
  ...
}:

let
  inherit (pkgs) fd;
  inherit (pkgs.vimPlugins) tokyonight-nvim;

  # bat's theme per preset, like kitty's table. Tokyo Night is not built into bat, so it comes from
  # folke's own extras; the other two are. A preset with no entry BREAKS the eval on purpose.
  batThemes = {
    tokyo-night = "tokyonight_night";
    catppuccin-mocha = "Catppuccin Mocha";
    gruvbox-dark = "gruvbox-dark";
  };

  # btop's built-in theme per preset. It ships no Catppuccin, so that one takes "TTY", which draws
  # with the terminal's 16 colors and therefore still follows kitty.
  btopThemes = {
    tokyo-night = "tokyo-night";
    catppuccin-mocha = "TTY";
    gruvbox-dark = "gruvbox_dark";
  };
in
{
  programs.eza.enable = true; # a modern ls (icons plus git); the aliases are right below
  programs.eza.git = true; # a git status column in the listing
  # cat with syntax highlighting plus paging, in the desktop's palette instead of Monokai.
  programs.bat = {
    enable = true;
    themes.tokyonight_night = {
      src = tokyonight-nvim;
      file = "extras/sublime/tokyonight_night.tmTheme";
    };
    # A base16 scheme has no entry here: then Stylix's bat target paints it (stylix.nix).
    config.theme = lib.mkIf config.my.theme.curated batThemes.${config.my.theme.name};
  };
  # btop REWRITES btop.conf on exit, so it is not a managed file (rule 14): only the theme key is
  # set, in place, and every other setting stays btop's. No file yet, a one-line seed it completes.
  home.activation.btopTheme = lib.hm.dag.entryAfter [ "writeBoundary" ] ''
    conf="${config.xdg.configHome}/btop/btop.conf"
    line='color_theme = "${btopThemes.${config.my.theme.name} or "TTY"}"'
    run mkdir -p "$(dirname "$conf")"
    if [ -f "$conf" ] && grep -q '^color_theme' "$conf"; then
      run sed -i "s|^color_theme = .*|$line|" "$conf"
    else
      run sh -c 'printf "%s\n" "$1" >> "$2"' _ "$line" "$conf"
    fi
  '';

  # delta: the "bat of git diff". Reading a diff is the most repeated operation here.
  programs.delta = {
    enable = true;
    enableGitIntegration = true; # NOT the default: without this delta sits installed and idle
    options = {
      navigate = true; # `n`/`N` jumps between files inside the pager (a big diff becomes navigable)
      syntax-theme = config.programs.bat.config.theme; # delta reads bat's themes: the same one
      line-numbers = true; # a line column on both sides, so counting by hand inside the hunk goes away
      # side-by-side is OFF: at 1920x1080 two columns read worse than one here.
      # Per invocation it still works: `git diff --side-by-side`.
    };
  };
  # zoxide: `cd partial-name` jumps to the most used folder; `cdi` is an fzf picker.
  programs.zoxide.enable = true; # it installs the binary (the zsh init goes at the end, below)
  # Reinjected at the END (mkOrder 2000): HM's early init trips zoxide's doctor.
  programs.zoxide.enableZshIntegration = false;
  # The doctor can now ONLY fire in a shell that replays functions without the chpwd hook, which
  # is an agent's snapshot shell and not this config: docs/notes/repo/shell.md
  home.sessionVariables._ZO_DOCTOR = "0";
  programs.zsh.initContent = lib.mkOrder 2000 ''
    eval "$(${pkgs.zoxide}/bin/zoxide init zsh --cmd cd)"
  '';
  programs.fzf = {
    enable = true; # a fuzzy finder: Ctrl+T (file), Alt+C (cd); atuin takes Ctrl+R below
    # fd instead of find: fast, and it skips hidden and .gitignored paths. These two widgets
    # replace Arch's fhome/froot aliases, which ran `cd .` on Esc and walked all of `/`.
    fileWidget.command = "${lib.getExe fd} --type f";
    changeDirWidget.command = "${lib.getExe fd} --type d";
    historyWidget.command = ""; # Ctrl+R belongs to atuin; HM 26.11 makes the owner explicit
  };
  # atuin: the history in SQLite, so Ctrl+R searches with exit code, duration and cwd per entry.
  # It owns Ctrl+R (fzf's binding is off above). The archived config: docs/notes/repo/shell.md
  programs.atuin = {
    enable = true;
    # It grabs THREE keys by default, not just Ctrl+R. Two are given back: the up arrow keeps
    # walking this shell's history, and `?` stays a character (measured: docs/notes/repo/shell.md).
    flags = [
      "--disable-up-arrow"
      "--disable-ai"
    ];
    # ONLY what differs from `atuin default-config` (18.15.2). filter_mode, enter_accept,
    # keymap_mode and sync.records were in the Arch file and are already the defaults.
    settings = {
      style = "compact"; # inline instead of taking the whole screen (default is "auto")
      inline_height = 20; # the compact height; the default 0 means "full screen"
      show_help = false; # no key legend, after the first hundred searches it is just noise
    };
  };
  programs.yazi.enable = true; # a TUI file manager with previews (it uses bat; `y` cds on exit)
  programs.tealdeer = {
    enable = true; # `tldr <cmd>` gives practical examples (tldr in Rust)
    settings.updates.auto_update = true; # it downloads/updates the tldr cache on its own
  };
  # direnv plus nix-direnv: entering the repo enters its devShell, cached.
  programs.direnv = {
    enable = true;
    nix-direnv.enable = true;
  };

  # Binaries with no programs.* module of their own.
  home.packages = with pkgs; [
    fd # a modern find (fast, it respects .gitignore), `fd nix`
    ripgrep # a modern grep (rg): ultra-fast recursive text search
    # dust: "what is taking space HERE", over SSH, with no graphical session.
    dust
    # doggo plus dnsutils: on 03/08 `dig` did not exist here and the DDNS debug went out
    # through curl against a DoH API.
    doggo
    dnsutils
    # procs: a modern `ps`, after a whole day of pgrep hunting Hyprland and sunshine.
    procs
    # hyperfine: `time` measures one sample, this measures the distribution.
    hyperfine
    # lm_sensors: `sensors` by hand. The bar does NOT use it anymore (it reads hwmon straight),
    # and it stays because checking a temperature over SSH is worth one command.
    lm_sensors
  ];

  # The toolkit's aliases; the shell and system ones stay in zsh.nix.
  programs.zsh.shellAliases = {
    ls = "eza --icons --group-directories-first"; # ls with icons, folders first
    ll = "eza -lah --icons --git --group-directories-first"; # detailed plus hidden plus git
    la = "eza -a --icons --group-directories-first"; # everything (except . and ..)
    lt = "eza --tree --icons --level=2"; # a tree (2 levels)
    cat = "bat --paging=never"; # cat with highlighting (it acts like cat when redirected)
  };
}
