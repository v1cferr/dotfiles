# The graphical environment (system level).
{ ... }:

{
  imports = [
    ./monitors.nix # the SINGLE SOURCE of the connectors (my.monitors), read by modules/nixos/ and by modules/home/ (osConfig)
    ./input.nix # the SSOT of the keyboard layout (my.keyboard) and of the touchpad (my.touchpad)
    ./fonts.nix # the SSOT of the UI font (my.fonts.ui) plus fontconfig plus the MS metrics
    ./spellcheck.nix # the SSOT of the spellcheck languages (my.spellcheck.languages) plus the hunspell dictionaries
    ./web-apps.nix # my.webApps (SSOT): sites lighter than their vendor app; Chrome installs its share
    ./chrome-policy.nix # Chrome policy keys no other module owns (no on-device AI model download)
    ./desktop.nix # Hyprland, xkb, the portal (dark mode); the greeter is the host's
    ./keyring.nix # the Secret Service: oo7 plus gcr's SSH agent and prompter
  ];
}
