# The desk builds for the laptop: `serve` on the desk, `use` on the t480s, over the WireGuard path.
# Why the desk, why trusted, and the way out when it is off: docs/notes/repo/remote-builds.md
{ config, lib, ... }:

let
  cfg = config.my.remoteBuilder;
  alias = "desk-builder"; # one name for ssh_config, known_hosts and nix.buildMachines
in
{
  options.my.remoteBuilder = {
    serve = {
      enable = lib.mkEnableOption "serving this machine's Nix daemon to the listed builder clients";
      clients = lib.mkOption {
        type = lib.types.attrsOf (
          lib.types.submodule {
            options = {
              key = lib.mkOption {
                type = lib.types.str;
                description = "The client's SSH host public key: its root dials in with it.";
              };
              addresses = lib.mkOption {
                type = lib.types.listOf lib.types.str;
                description = "The only sources (address or CIDR) the builder account accepts it from.";
              };
            };
          }
        );
        default = { };
        description = "Who may build here, each pinned to its source addresses.";
      };
    };

    use = {
      enable = lib.mkEnableOption "building on the desk; only the trivial derivations stay local";
      address = lib.mkOption {
        type = lib.types.str;
        description = "The desk's address, as this machine reaches it.";
      };
      port = lib.mkOption {
        type = lib.types.port;
        default = 2222;
        description = "The desk's sshd port.";
      };
      hostKey = lib.mkOption {
        type = lib.types.str;
        description = "The desk's SSH host public key, pinned so the build path cannot be spoofed.";
      };
      maxJobs = lib.mkOption {
        type = lib.types.ints.positive;
        default = 3; # the desk's own ceiling (hosts/ex-b560m-v5/hardware.nix), so ITS swap holds
        description = "Builds run on the desk at once.";
      };
    };
  };

  config = lib.mkMerge [
    (lib.mkIf cfg.serve.enable {
      # `nix-ssh` runs `nix-daemon --stdio` and nothing else. Trusted, because the client's own
      # local outputs arrive unsigned; the source pin below is what keeps that account narrow.
      nix.sshServe = {
        enable = true;
        protocol = "ssh-ng";
        write = true;
        trusted = true;
        keys = lib.mapAttrsToList (_: c: c.key) cfg.serve.clients;
      };
      services.openssh.settings.AllowUsers = lib.concatMap (c: map (a: "nix-ssh@${a}") c.addresses) (
        lib.attrValues cfg.serve.clients
      );
    })

    (lib.mkIf cfg.use.enable {
      nix.distributedBuilds = true;
      nix.buildMachines = [
        {
          hostName = alias;
          sshUser = "nix-ssh";
          sshKey = "/etc/ssh/ssh_host_ed25519_key"; # root's own key is the host's: nothing to carry
          protocol = "ssh-ng";
          system = "x86_64-linux";
          inherit (cfg.use) maxJobs;
          speedFactor = 10;
          supportedFeatures = [
            "nixos-test"
            "benchmark"
            "big-parallel"
            "kvm"
          ];
        }
      ];
      nix.settings = {
        # One local slot, for the preferLocalBuild derivations (configs, units, the toplevel): a
        # round trip each to the desk over 5G cost ~2 min per switch (21/12/2026).
        max-jobs = 1;
        builders-use-substitutes = true; # the desk fetches dependencies itself, not over this link
      };
      programs.ssh.extraConfig = ''
        Host ${alias}
          HostName ${cfg.use.address}
          Port ${toString cfg.use.port}
      '';
      programs.ssh.knownHosts.${alias} = {
        hostNames = [ "[${cfg.use.address}]:${toString cfg.use.port}" ];
        publicKey = cfg.use.hostKey;
      };
    })
  ];
}
