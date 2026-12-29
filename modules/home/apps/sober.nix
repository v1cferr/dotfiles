# SOBER: Roblox on Linux, a Flatpak declared through nix-flatpak. A host that plays it imports this.
# Why Flatpak only here, signing in and what breaks: docs/notes/apps/sober.md
{
  config,
  inputs,
  lib,
  pkgs,
  ...
}:

let
  inherit (pkgs)
    coreutils
    gnused
    jq
    writeText
    ;

  appId = "org.vinegarhq.Sober";
  # Textures and LOD give way to frames: the laptop has only an Intel iGPU.
  declared = writeText "sober-declared-config.json" (
    builtins.toJSON { graphics_optimization_mode = "performance"; }
  );
in
{
  imports = [ inputs.nix-flatpak.homeManagerModules.nix-flatpak ];

  # In MY home, not the system: the other account of the laptop does not get it.
  services.flatpak = {
    enable = true;
    packages = [ appId ];
    # Not pinned: the Roblox server moves, and an old client can stop connecting (decision 0027).
    update.auto = {
      enable = true;
      onCalendar = "weekly";
    };
  };

  # nix-flatpak turns this on, and Home Manager then moves the zsh files to ~/.config/zsh.
  xdg.enable = lib.mkForce false;

  # Sober rewrites this file, so the declared key is merged in and the rest stays its own (rule 14).
  # It opens with `//` lines, which jq refuses: they go first, and Sober writes them back.
  home.activation.soberConfig = lib.hm.dag.entryAfter [ "writeBoundary" ] ''
    f=${config.home.homeDirectory}/.var/app/${appId}/config/sober/config.json
    if [ ! -s "$f" ]; then
      run ${coreutils}/bin/install -Dm600 ${declared} "$f"
    elif merged=$(${lib.getExe gnused} 's|^[[:space:]]*//.*||' "$f" | ${lib.getExe jq} -e --slurpfile want ${declared} '. + $want[0]'); then
      run ${coreutils}/bin/install -m600 /dev/stdin "$f" <<<"$merged"
    else
      warnEcho "sober: $f is not plain JSON, left as it is"
    fi
  '';
}
