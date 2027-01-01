{
  description = "My declarative systems: NixOS (ex-b560m-v5, t480s) + home-manager, unified";

  inputs = {
    # SYSTEM BASE: the STABLE channel (a release, like Debian/Ubuntu, ~6 months).
    # It is where most packages come from: predictable, no surprises.
    nixpkgs.url = "github:NixOS/nixpkgs/nixos-26.11";

    # BLEEDING EDGE on demand: the unstable channel (rolling, like Arch). It is NOT
    # the base, it only feeds the `unstable.*` overlay for hand-picked packages.
    nixpkgs-unstable.url = "github:NixOS/nixpkgs/nixos-unstable";

    home-manager = {
      # The release branch MATCHES the stable nixpkgs (it avoids option mismatches).
      url = "github:nix-community/home-manager/release-26.11";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    # Declarative partitioning, kept for future bare-metal hosts.
    disko = {
      url = "github:nix-community/disko";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    # Per-model hardware quirks, for the laptop: the T480s profile brings the Intel graphics stack,
    # TRIM, the TrackPoint and the fix for its power-limit throttling.
    nixos-hardware = {
      url = "github:NixOS/nixos-hardware";
      inputs.nixpkgs.follows = "nixpkgs"; # dedup: its nixpkgs only feeds its own tests
    };

    # Encrypted secrets versioned in the repo (passwords, tokens...). The age master
    # key lives OUTSIDE git and is the only thing to carry over on a cutover.
    sops-nix = {
      url = "github:Mic92/sops-nix";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    # Zen: not in nixpkgs. It follows the UNSTABLE base, because upstream tracks the newest libs (it
    # once needed ffmpeg_9 while the release stopped at 7), at no cost. The follows: docs/notes/repo/flake.md
    zen-browser = {
      url = "github:0xc000022070/zen-browser-flake";
      inputs.nixpkgs.follows = "nixpkgs-unstable";
      inputs.home-manager.follows = "home-manager"; # dedup: keeps home-manager_2 out of the lock
    };

    # Skwd-wall: live wallpapers, not in nixpkgs. Upstream's prebuilt, hash-pinned binaries; its libs
    # follow UNSTABLE like the GPU stack. Why prebuilt and no upstream module: docs/notes/desktop/wallpaper.md
    skwd-wall = {
      url = "github:liixini/skwd-wall/nix";
      inputs.nixpkgs.follows = "nixpkgs-unstable";
    };

    # duo-streak-daemon: the app lives in ITS OWN repo; here it is only DEPLOY, pinned in the lock.
    # flake = false, since it is a plain code repo exposing no Nix outputs.
    duo-streak-daemon = {
      # PRIVATE, so git+ssh: it reuses the SSH key (no token in sops). `update` runs as the USER, who
      # has the key, and the root rebuild reuses the already-pinned store path.
      url = "git+ssh://git@github.com/v1cferr/duo-streak-daemon.git";
      flake = false;
    };

    # SignalSift: my content intelligence daemon, its own public repo; here it is only DEPLOY. No follows:
    # its package and Vulkan engines must be the benchmarked ones from ITS lock. docs/notes/services/signalsift.md
    signal-sift.url = "github:v1cferr/signal-sift";

    # zap-bridge: the WhatsApp group bridge for my Orca bot, its own public repo; here it is only DEPLOY.
    # A static pure-Go binary, so following this base costs nothing. docs/notes/services/zap-bridge.md
    zap-bridge = {
      url = "github:v1cferr/zap-bridge";
      inputs.nixpkgs.follows = "nixpkgs"; # dedup
    };

    # Faxina: system cleaner, not in nixpkgs. The official repo's main, which has the NixOS support.
    faxina = {
      url = "github:bezkyn/Faxina";
      inputs.nixpkgs.follows = "nixpkgs"; # dedup
    };

    # Quickshell: a shell/bar in QML, not in nixpkgs. The QML lives in the repo and hot-reloads;
    # see docs/notes/desktop/quickshell.md
    quickshell = {
      url = "git+https://git.outfoxxed.me/quickshell/quickshell";
      inputs.nixpkgs.follows = "nixpkgs"; # dedup
    };

    # Stylix: it APPLIES the palette to every app it knows; palette.nix keeps the hexes, because the
    # stock base16 Tokyo Night is not folke's. Why: docs/decisions/0012-stylix-applies-the-palette.md
    stylix = {
      url = "github:nix-community/stylix/release-26.11";
      inputs.nixpkgs.follows = "nixpkgs"; # dedup
    };

    # Claude Desktop: not in nixpkgs. This flake repackages the OFFICIAL .deb (the nixpkgs pattern
    # for a vendored binary). The 2 alternatives that were passed over: docs/notes/repo/flake.md
    claude-desktop = {
      url = "github:aaddrick/claude-desktop-debian";
      inputs.nixpkgs.follows = "nixpkgs"; # dedup: only affects the lock (the overlay uses the pkgs FROM HERE)
    };

    # The agent tooling that moves daily (Orca, the ACP adapters), as an overlay on the UNSTABLE
    # instance only. Its own cache is not trusted here: docs/notes/apps/orca.md
    llm-agents = {
      url = "github:numtide/llm-agents.nix";
      inputs.nixpkgs.follows = "nixpkgs-unstable"; # dedup: upstream supports following unstable only
    };

    # Hermes Agent: the everyday personal agent, as its own OS user (modules/nixos/services/hermes).
    # Its own nixpkgs, pinned to the rev ITS flake.lock carries: its uv2nix and pnpm builds break on
    # any other (measured on 12/12/2026, a patchelf patch that does not apply to ours). Without this
    # input, Nix merges its `nixpkgs` into ours, same URL, and the build fails. Bump both together:
    # the rev is `.nodes.nixpkgs.locked.rev` in hermes-agent's flake.lock. docs/notes/apps/hermes.md
    hermes-nixpkgs.url = "github:NixOS/nixpkgs/02c087f3fe673c9e317f206a627cb6b910336dbe";
    hermes-agent = {
      url = "github:NousResearch/hermes-agent/5562a1fda114d316c6583f0de0c1fb17a3dcf2f8";
      inputs.nixpkgs.follows = "hermes-nixpkgs";
    };

    # OpenCommerce Gateway: my commerce MCP server, its own public repo; here it is only DEPLOY. Pinned
    # by rev, since its vendorHash moves with it: docs/notes/services/opencommerce.md
    opencommerce-gateway = {
      url = "github:v1cferr/opencommerce-gateway/6af59c7e71d9964d5796b9550afb8576cf895e47";
      flake = false;
    };

    # The same project's read-only server for agents elsewhere. A pin of its OWN, so a bump here never
    # migrates Hermes' database: docs/notes/services/opencommerce.md#the-remote-profile
    opencommerce-gateway-remote = {
      url = "github:v1cferr/opencommerce-gateway/3951181f13c43f1f7c2689397b6abd3df983ee70";
      inputs.nixpkgs.follows = "nixpkgs-unstable"; # its go.mod tracks the newest Go
    };

    # My Orca plugin Git Sync, published in its own repo; modules/home/apps/orca installs it from
    # here. flake = false: plain plugin files. Pinned to a release tag: a new one is a new approval.
    orca-git-sync = {
      url = "github:v1cferr/orca-git-sync/v1.0.0";
      flake = false;
    };

    # Community Orca plugins, pinned to the commit of Stably's mirror that was AUDITED (the code the
    # catalog installs). A new commit is a new audit and a new approval (docs/notes/apps/orca.md).
    orca-pitwall = {
      url = "git+https://github.com/stablyai/orca-community-mirror?rev=7149f643e0e4d92ce5af1e80b06ed332f30cdf69";
      flake = false;
    };
    orca-agent-progress = {
      url = "git+https://github.com/stablyai/orca-community-mirror?rev=c63ea60e5aa8f4d99c7014d488915e407b279ed1";
      flake = false;
    };
    orca-ballast = {
      url = "git+https://github.com/stablyai/orca-community-mirror?rev=83e0ee87e9f35b01514feb9ee4499a4d03bc4aea";
      flake = false;
    };
    orca-git-log = {
      url = "git+https://github.com/stablyai/orca-community-mirror?rev=ca9c02c2aadd597a77f2598aa9613d0ae33765d1";
      flake = false;
    };
    orca-claude-memory = {
      url = "git+https://github.com/stablyai/orca-community-mirror?rev=dc00b2a146d6c1bb9aa1cd78b81e6a6237fae5f8";
      flake = false;
    };

    # Claude Code SKILLS from someone else's repo, delivered as MANAGED skills by
    # modules/nixos/services/claude-code.nix. flake = false: it is markdown, exposing no Nix outputs.
    mattpocock-skills = {
      url = "github:mattpocock/skills";
      flake = false;
    };

    # Vicinae's official extensions (TypeScript sources), built by modules/home/desktop/vicinae.
    # flake = false: its flake would pull a second nixpkgs; HM's mkExtension builds them instead.
    vicinae-extensions = {
      url = "github:vicinaehq/extensions";
      flake = false;
    };

    # nix-flatpak: it declares Flatpak apps, used for the one app that ships nowhere else (Sober). The
    # tag pins the MODULE, not the apps: docs/decisions/0027-flatpak-for-sober.md
    nix-flatpak.url = "github:gmodena/nix-flatpak/v0.8.0";

    # system24: Discord's text look, and midnight, the base it imports. flake = false: plain CSS, which
    # modules/home/apps/discord.nix joins into one theme. docs/notes/apps/discord.md
    system24 = {
      url = "github:refact0r/system24";
      flake = false;
    };
    midnight-discord = {
      url = "github:refact0r/midnight-discord";
      flake = false;
    };
    # Hides Discord's Nitro ads. The tarball, because Codeberg's git endpoint timed out on 30/12/2026.
    disblock-origin = {
      url = "https://codeberg.org/AllPurposeMat/Disblock-Origin/archive/master.tar.gz";
      flake = false;
    };

    # git-hooks.nix: it makes the lint catch things BEFORE the commit, not after the push. The HOOKS
    # are in `checks` below and the installer shellHook is in devShells.
    git-hooks = {
      url = "github:cachix/git-hooks.nix";
      inputs.nixpkgs.follows = "nixpkgs"; # dedup: statix/deadnix/nixfmt come from the SAME base
    };

    # Chrome DEV/BETA: nixpkgs only packages stable, and this nix-community flake keeps -dev fresh.
    browser-previews = {
      url = "github:nix-community/browser-previews";
      inputs.nixpkgs.follows = "nixpkgs"; # dedup (its own derivation, no dep on unstable)
    };

    # uv2nix and its two halves: they turn a `uv.lock` into a Nix package set, which is how
    # basic-memory gets built. Why not nixpkgs: docs/notes/apps/basic-memory.md
    pyproject-nix = {
      url = "github:pyproject-nix/pyproject.nix";
      inputs.nixpkgs.follows = "nixpkgs"; # dedup
    };
    uv2nix = {
      url = "github:pyproject-nix/uv2nix";
      inputs.pyproject-nix.follows = "pyproject-nix";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    pyproject-build-systems = {
      url = "github:pyproject-nix/build-system-pkgs";
      inputs.pyproject-nix.follows = "pyproject-nix";
      inputs.uv2nix.follows = "uv2nix";
      inputs.nixpkgs.follows = "nixpkgs";
    };
  };

  # The OUTPUTS are wiring only: each one is implemented in ./flake/, and this is where they meet.
  outputs =
    { self, nixpkgs, ... }@inputs:
    let
      system = "x86_64-linux";

      # The overlays every host gets, in order, and how a host is assembled from them.
      overlays = import ./flake/overlays.nix { inherit inputs system; };
      hosts = import ./flake/hosts.nix { inherit inputs system overlays; };
    in
    {
      nixosConfigurations = {
        # The desk: an NVMe Kingston KC3000 on an ASUS EX-B560M-V5, btrfs through disko.
        #   sudo nixos-rebuild switch --flake .#ex-b560m-v5
        ex-b560m-v5 = hosts.mkHost ./hosts/ex-b560m-v5;
        # The shared laptop: a ThinkPad T480s, the same btrfs layout inside LUKS.
        t480s = hosts.mkHost ./hosts/t480s;
      };

      packages.${system} = import ./flake/packages.nix {
        inherit self inputs system;
        inherit (hosts) commonModules;
      };

      # `nix fmt`, so the standard is verifiable OUTSIDE the editor. `nixfmt-tree` and not bare nixfmt,
      # which breaks with no argument AND walks into ./result: docs/notes/repo/flake.md
      formatter.${system} = nixpkgs.legacyPackages.${system}.nixfmt-tree;

      checks.${system} = import ./flake/checks.nix { inherit self inputs system; };

      devShells.${system}.default = import ./flake/dev-shell.nix { inherit self inputs system; };
    };
}
