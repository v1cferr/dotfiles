# MCP PORTAL: my remote MCP servers, declared once. Each entry makes its tunnel ingress, its tool
# allowlist and its hourly check: docs/notes/network/mcp-portal.md
{
  config,
  lib,
  pkgs,
  ...
}:

let
  # Rule 19: everything this module reaches for, named once.
  inherit (pkgs) mcp-portal writeText;

  cfg = config.my.mcpPortal;
  inherit (config.my.net) domain;

  manifest = writeText "mcp-portal.json" (
    builtins.toJSON {
      portal = {
        inherit (cfg) id;
        hostname = "${cfg.subdomain}.${domain}";
      };
      servers = lib.mapAttrs (_: s: {
        inherit (s) port allow probe;
        hostname = "${s.subdomain}.${domain}";
        auth = s.tokenFile != null;
        contract = lib.importJSON s.contract;
      }) cfg.servers;
    }
  );
  tool = mcp-portal.override { inherit manifest; };
in
{
  options.my.mcpPortal = {
    id = lib.mkOption {
      type = lib.types.str;
      default = "mcp";
      description = "The portal's id on Cloudflare.";
    };
    subdomain = lib.mkOption {
      type = lib.types.str;
      default = "mcp";
      description = "The portal's name under `my.net.domain`, the one URL a client is given.";
    };
    servers = lib.mkOption {
      default = { };
      description = "The MCP servers behind the portal, by their id on Cloudflare. An entry opens nothing by itself: the DNS record and the Access application do.";
      type = lib.types.attrsOf (
        lib.types.submodule {
          options = {
            subdomain = lib.mkOption {
              type = lib.types.str;
              description = "The upstream's name under `my.net.domain`, reached only through the tunnel.";
            };
            port = lib.mkOption {
              type = lib.types.port;
              description = "The loopback port, serving Streamable HTTP at /mcp.";
            };
            allow = lib.mkOption {
              type = lib.types.nonEmptyListOf lib.types.str;
              description = "The tools the portal exposes. Every other one, and every prompt, stays hidden.";
            };
            contract = lib.mkOption {
              type = lib.types.path;
              description = "The catalog the clients were given: `mcp-portal snapshot <port>`.";
            };
            tokenFile = lib.mkOption {
              type = lib.types.nullOr lib.types.str;
              default = null;
              description = "For a server with client tokens of its own: the hourly check's, never the portal's.";
            };
            probe = lib.mkOption {
              description = "One read-only call the hourly check makes for real.";
              type = lib.types.submodule {
                options = {
                  tool = lib.mkOption {
                    type = lib.types.str;
                    description = "The tool to call.";
                  };
                  arguments = lib.mkOption {
                    type = lib.types.attrsOf lib.types.anything;
                    default = { };
                    description = "Its arguments.";
                  };
                  forbid = lib.mkOption {
                    type = lib.types.listOf lib.types.str;
                    default = [ ];
                    description = "Words the answer must never hold: another scope's names.";
                  };
                };
              };
            };
            comment = lib.mkOption {
              type = lib.types.str;
              default = "";
              description = "Why this server is remote at all.";
            };
          };
        }
      );
    };
  };

  config = lib.mkMerge [
    {
      assertions = [
        {
          # The FAI boundary, in the topology and not in a policy: no name ever maps to that port.
          assertion = lib.all (s: s.upstream != config.my.memory.servers.fai.port) (
            lib.attrValues config.my.ingress
          );
          message = "my.ingress: an entry points at the FAI Basic Memory server, which never leaves loopback.";
        }
      ]
      ++ lib.mapAttrsToList (
        id: s:
        let
          missing = lib.subtractLists (lib.attrNames (lib.importJSON s.contract)) (
            s.allow ++ [ s.probe.tool ]
          );
        in
        {
          assertion = missing == [ ];
          message = "my.mcpPortal.servers.${id}: ${lib.concatStringsSep ", " missing} is not in the contract, so the server does not offer it.";
        }
      ) cfg.servers;
    }

    (lib.mkIf (config.my.services.tunnel && cfg.servers != { }) {
      my.ingress = lib.mapAttrs' (
        _: s:
        lib.nameValuePair s.subdomain {
          upstream = s.port;
          expose = "tunnel";
          inherit (s) comment;
        }
      ) cfg.servers;

      environment.systemPackages = [ tool ];

      systemd.services.mcp-portal-check = {
        description = "Checks the MCP servers behind the portal, the edge and Cloudflare's side";
        wants = [ "network-online.target" ];
        after = [ "network-online.target" ];
        onFailure = [ "mcp-portal-alert.service" ];
        serviceConfig = {
          Type = "oneshot";
          ExecStart = "${lib.getExe tool} check";
          DynamicUser = true;
          StateDirectory = "mcp-portal";
          # Read-only on Cloudflare; without it the check covers the servers and the edge only.
          LoadCredential =
            lib.optional (
              config.sops.secrets ? cloudflare_mcp_read_token
            ) "cloudflare:${config.sops.secrets.cloudflare_mcp_read_token.path}"
            ++ lib.mapAttrsToList (id: s: "client-${id}:${s.tokenFile}") (
              lib.filterAttrs (_: s: s.tokenFile != null) cfg.servers
            );
          CapabilityBoundingSet = "";
          NoNewPrivileges = true;
          PrivateDevices = true;
          ProtectHome = true;
          ProtectKernelTunables = true;
          ProtectSystem = "strict";
          RestrictAddressFamilies = [
            "AF_INET"
            "AF_INET6"
            "AF_UNIX"
          ];
          SystemCallFilter = [ "@system-service" ];
          TimeoutStartSec = "5min";
        };
      };

      systemd.services.mcp-portal-alert = {
        description = "Alarm: an MCP server or the portal needs attention";
        serviceConfig = {
          Type = "oneshot";
          ExecStart = ''${lib.getExe config.my.alert} mcp-portal network-server "MCP portal: something broke" "See 'journalctl -u mcp-portal-check -n 20'. It repeats once a day until it is fixed."'';
        };
      };

      systemd.timers.mcp-portal-check = {
        description = "Hourly check of the MCP portal";
        wantedBy = [ "timers.target" ];
        timerConfig = {
          OnActiveSec = "10min"; # after a boot and after a switch that changed this timer
          OnUnitActiveSec = "1h";
        };
      };
    })
  ];
}
