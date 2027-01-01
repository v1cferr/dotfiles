# The packages output: what THIS repo builds, plus the evaluated facts, the stats, the canary's
# probe, the site with its stats and the two VM drills. The why per entry: docs/notes/repo/flake.md
{
  self,
  inputs,
  system,
  commonModules,
}:

let
  inherit (inputs) nixpkgs;
  # THE REFERENCE HOST, named once (rule 11): the packages, the facts, the probe and both VM drills
  # are built from it. A second host changes this name and nothing else here.
  hostName = "ex-b560m-v5";
  host = self.nixosConfigurations.${hostName};
  hostDir = ../hosts + "/${hostName}";
  # `nix build .#nxbender` works in isolation, and `pkgs` comes from the HOST, so the check cannot
  # diverge from what the machine gets (rule 14).
  inherit (host) pkgs;
in
{
  inherit (pkgs)
    claude-code-discord-status # ./pkgs: the Rich Presence daemon
    nxbender # ./pkgs: the SonicWall VPN client (3 patches on top of upstream)
    claude-desktop # someone else's flake + the keyring wrapper from here
    codex # ./pkgs: the official binary, so the check proves the fetch and the wrapper
    antigravity-cli # ./pkgs: the official binary, so the check proves the fetch and the patchelf
    mcp-page # ./pkgs: flake8, mypy and the tests at build
    mcp-portal # ./pkgs: flake8, mypy and the tests at build; the module wraps it with the manifest
    basic-memory # ./pkgs: building it IS the proof that our uv.lock still resolves
    vendored-bump # ./tools: same, and building it proves every updateScript still resolves
    curseforge-fix-perms # ./pkgs: same
    stack-wallet # ./pkgs: the official AppImage at a VERSIONED url, so unlike curseforge it stays in the check
    hydralauncher # ./pkgs: the official AppImage at a VERSIONED url, like stack-wallet
    horizon-launcher # ./pkgs: the official tarball at a VERSIONED url, wrapped in an FHS env
    horizon-shaders # ./pkgs: native shader packs at VERSIONED urls
    hyprglass # ./pkgs: built against the host's Hyprland, so the check proves the plugin still compiles for it
    docs-links # ./tools: the build IS the wrapper's shellcheck; the CHECK below runs it
    docs-site # ./tools: the static export, so the CHECK below proves the site builds
    docs-site-check # ./tools: the build IS the wrapper's shellcheck; the HOOK below runs it
    docs-sources # ./tools: the previews' snapshot, and building it runs the indexer's tests
    prose-style # ./tools: the build IS the wrapper's shellcheck; the HOOKS below run it, in two modes
    qml-syntax # ./tools: the build IS the wrapper's shellcheck; the HOOK below runs it
    data-syntax # ./tools: the build IS the wrapper's shellcheck; the HOOK below runs it
    dead-config # ./tools: the build IS the wrapper's shellcheck, and the CHECK below runs it too
    router-ssot # ./tools: the build IS the wrapper's shellcheck, and the CHECK below runs it too
    eval-metrics # ./tools: same flake8 at build time; the gate WORKFLOW runs it after the check
    usage-audit # ./tools: same flake8 at build time; I run it by hand, it reads my ~
    release-jump # ./tools: the build IS the wrapper's shellcheck; I run it on the desk around a release reboot
    hypr-bench # ./tools: flake8 and its unit tests at build time; I run it by hand, on the desk
    llm-bench # ./tools: the build IS the wrapper's shellcheck; I run it by hand, before picking a backend
    android-iac # ./tools: flake8, mypy and the fixture tests at build; it reads the phone and the watch over ADB
    outdated # ./tools: flake8, mypy and the fixture tests at build; the nightly report of every declared package
    pins-check # ./tools: flake8, mypy and the tests at build; its WORKFLOW runs the script on its own
    rules-index # ./tools: the build IS the wrapper's shellcheck, and the CHECK below runs it too
    curseforge # ./pkgs: the official AppImage (outside the CHECK below, the why is there)
    btop # nixpkgs + the src from PR #1457 (Intel Xe GPU): here so the check COMPILES the fork
    ;
  inherit (pkgs.unstable) antigravity-ide claude-code; # unstable recipes with the SRC from the official release

  # THE EVALUATED STATE, for a reader who would otherwise have to INFER it from Nix, which
  # the rule 16 secrets episode proved is not always possible: docs/notes/repo/flake.md
  system-facts =
    let
      cfg = host.config;
      inherit (nixpkgs) lib;
    in
    pkgs.writeText "system-facts.json" (
      builtins.toJSON {
        host = {
          hostname = cfg.networking.hostName;
          inherit system;
          stateVersion = cfg.system.stateVersion;
          homeStateVersion = cfg.home-manager.users.v1cferr.home.stateVersion;
          kernel = cfg.boot.kernelPackages.kernel.version;
          uiFont = cfg.my.fonts.ui;
        };
        # The host's own panel: which optional services THIS machine turns on.
        services = cfg.my.services;
        # `auth` is dropped: it names the variables holding password hashes, and a facts
        # file that lists them teaches an attacker where to look for nothing.
        ingress = lib.mapAttrs (_: s: {
          inherit (s) expose upstream root;
          routes = lib.attrNames s.routes;
        }) cfg.my.ingress;
        monitors = cfg.my.monitors;
        filesystems = lib.mapAttrs (_: f: f.fsType) cfg.fileSystems;
        firewall = {
          inherit (cfg.networking.firewall) allowedTCPPorts allowedUDPPorts;
        };
        # NAMES only. A value here would be rule 12 broken in one line.
        secrets = lib.attrNames cfg.sops.secrets;
        # What the lock actually pinned, so "which revision am I on" needs no lock reading.
        inputs = lib.mapAttrs (_: i: i.rev or i.narHash or "unknown") (removeAttrs inputs [ "self" ]);
      }
    );

  # THE README'S NUMBERS, counted from this very source at build, so a commit and its stats
  # cannot disagree. The facts only Nix knows come in here: docs/notes/repo/readme.md
  repo-stats = pkgs.callPackage ../tools/repo-stats/package.nix {
    src = self;
    facts =
      let
        lock = builtins.fromJSON (builtins.readFile ../flake.lock);
        inherit (self.checks.${system}.pre-commit.config) hooks;
        # NixOS's schedule, the ONE owner of the EOL (the canary reads it from stats.json): YY.05 is
        # supported until YY-12-31, YY.11 until (YY+1)-06-30. docs/notes/repo/release-lifecycle.md
        ref = lock.nodes.nixpkgs.original.ref;
        yy = builtins.fromJSON (builtins.substring 6 2 ref);
        mm = builtins.substring 9 2 ref;
        eol =
          assert builtins.match "nixos-[0-9]{2}\\.(05|11)" ref != null;
          if mm == "05" then "20${toString yy}-12-31" else "20${toString (yy + 1)}-06-30";
        stamp = lock.nodes.nixpkgs.locked.lastModified; # seconds; the date the pinned channel moved
      in
      {
        release = ref;
        inherit eol;
        # Unix seconds to a civil date, with no IFD: Howard Hinnant's days-from-civil, inverted.
        lockDate =
          let
            z = stamp / 86400 + 719468;
            era = z / 146097;
            doe = z - era * 146097;
            yoe = (doe - doe / 1460 + doe / 36524 - doe / 146096) / 365;
            doy = doe - (365 * yoe + yoe / 4 - yoe / 100);
            mp = (5 * doy + 2) / 153;
            d = doy - (153 * mp + 2) / 5 + 1;
            m = if mp < 10 then mp + 3 else mp - 9;
            y = yoe + era * 400 + (if m <= 2 then 1 else 0);
            pad = n: if n < 10 then "0${toString n}" else toString n;
          in
          "${toString y}-${pad m}-${pad d}";
        inputs = builtins.length (builtins.attrNames lock.nodes.root.inputs);
        hooks = builtins.length (builtins.filter (h: h.enable) (builtins.attrValues hooks));
        date = self.lastModifiedDate or "19700101000000";
      };
  };

  # THE HOUSE FROM OUTSIDE, for the canary: the anchor and the port come from the host's own
  # config, the expected forwards from the router's mirror: docs/notes/network/exposure.md
  exposure-check =
    let
      cfg = host.config;
    in
    pkgs.callPackage ../tools/exposure-check/package.nix {
      host = "ssh.${cfg.my.net.domain}";
      sshPort = builtins.head cfg.services.openssh.ports;
      inherit (cfg.my.router) mirror;
    };

  # WHAT GITHUB PAGES SERVES: the site plus the stats under /stats and the source previews under
  # /_source, joined here and not inside docs-site, whose src stays fenced to docs/ so a modules/
  # commit does not rebuild it. The revision pins the previews' GitHub links to THIS commit; it is
  # null on a dirty tree or under --override-input, so CI writes it: docs/notes/repo/site-sources.md
  pages =
    let
      revision = pkgs.writeText "revision.json" (builtins.toJSON { rev = self.rev or null; });
    in
    pkgs.runCommand "pages" { nativeBuildInputs = [ pkgs.docs-site.nodejs ]; } ''
      cp -r ${pkgs.docs-site} $out
      chmod -R u+w $out
      cp -r ${self.packages.${system}.repo-stats} $out/stats
      cp -r ${pkgs.docs-sources} $out/_source
      chmod -R u+w $out/_source
      cp ${revision} $out/_source/revision.json
      # The two halves were built apart, so this is where they are proven to agree.
      node ${pkgs.docs-sources.src}/tools/docs-site/scripts/check-sources.ts $out
    '';

  # THE STATE COMING BACK, from the installer: `nix run .#restore-state`. Built from the host so it
  # restores exactly what the backup takes: docs/guides/disaster-recovery.md
  restore-state = host.config.my.backup.restoreState;

  # THE DISK LAYOUT, formatted from scratch and booted: `nix run .#disko-vm`. The REAL
  # disko config on a 24 GiB image, and the only check of it: docs/notes/boot-and-storage/disko.md
  disko-vm =
    (nixpkgs.lib.nixosSystem {
      specialArgs = { inherit inputs; };
      modules = commonModules ++ [
        hostDir
        (hostDir + "/vm-disko.nix")
      ];
    }).config.system.build.vmWithDisko;

  # THE BOOT TEST: it boots THIS host in QEMU and reads which units actually came up. A
  # PACKAGE and not a check on purpose, the gate reason is in docs/notes/repo/vm-boot.md
  vm-boot = import ./vm-boot.nix {
    inherit
      inputs
      pkgs
      commonModules
      hostDir
      ;
  };

  # THE LAPTOP'S INSTALL: `nix run .#t480s-install -- nixos@<address>`. It ERASES that machine's
  # disk; the paths it fills come from the host's config (rule 11): docs/guides/t480s-install.md
  t480s-install =
    let
      cfg = self.nixosConfigurations.t480s.config;
    in
    pkgs.callPackage ../hosts/t480s/install.nix {
      passwordFiles = nixpkgs.lib.mapAttrs (_: user: user.hashedPasswordFile) (
        nixpkgs.lib.filterAttrs (_: user: user.hashedPasswordFile != null) cfg.users.users
      );
      luksKeyFile = cfg.disko.devices.disk.kioxia.content.partitions.luks.content.passwordFile;
    };

  # THE LIMINE DRILL: the boot modules under OVMF Secure Boot on throwaway keys, plus a Windows
  # chainload. A package for the same reason as vm-boot: docs/notes/repo/vm-boot.md
  vm-limine = import ./vm-limine.nix { inherit inputs pkgs; };

  # THE LAPTOP'S POWER RULE: the profile and the effects through every plug, idle, percent and game.
  # A package for the same reason as vm-boot: docs/notes/hardware/power.md
  vm-power = import ./vm-power.nix { inherit inputs pkgs; };

  # THE LOCK: the lid, a suspend, the idle and a stopped idle daemon, in a real Hyprland session.
  # A package for the same reason as vm-boot: docs/notes/desktop/lockscreen.md#testing
  vm-lock = import ./vm-lock.nix { inherit inputs pkgs; };

  # THE SSH DOOR: who is asked for the code and who is not, by source, with real logins.
  # A package for the same reason as vm-boot: docs/notes/network/network.md
  vm-ssh = import ./vm-ssh.nix { inherit pkgs; };

  # THE JELLYFIN FENCE: what an intruder in Jellyfin reaches, and that the TV still works.
  # A package for the same reason as vm-boot: docs/notes/services/jellyfin.md#the-fence
  vm-jellyfin = import ./vm-jellyfin.nix { inherit pkgs; };
}
