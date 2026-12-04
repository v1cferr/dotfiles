# THE USER (home-manager): the user's PACKAGES AND CONFIG, by CATEGORY. Breaking home does NOT
# take the boot down, which is the separation that makes these dotfiles reproducible.
{ ... }:

{
  imports = [
    ./persistence.nix # what in ~ survives a boot under impermanence (not on yet) plus `persist-diff`
    ./packages.nix # the CENTRAL LIST of the user's apps/CLIs (it mirrors modules/nixos/packages.nix)
    ./shell # terminal, shell and dev CLI (zsh/starship/cli/kitty/git)
    ./desktop # Hyprland plus Wayland plus appearance (hypr/quickshell/lockscreen/theme/xdg…)
    ./apps # user apps WITH a config of their own (dropbox/media/dolphin/flameshot/mangohud)
    ./services # the user's services/timers (claude-discord-rpc, disk-hygiene, ...)
    ./network # remote hosts and network CLIs (the FAI workstation's SSOT plus wake-workstation)
  ];

  programs.home-manager.enable = true;

  # Fixed at the 1st switch: NEVER change it afterwards.
  home.stateVersion = "26.05";
}
