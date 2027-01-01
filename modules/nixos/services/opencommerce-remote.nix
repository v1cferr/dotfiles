# OPENCOMMERCE REMOTE: the gateway's read-only profile for agents elsewhere, loopback only, its own user
# and clients; the MCP portal is what reaches it: docs/notes/services/opencommerce.md#the-remote-profile
{
  config,
  inputs,
  lib,
  ...
}:

let
  on = config.my.services.opencommerce-remote;
  history = config.my.services.opencommerce; # the local gateway owns the database
  src = inputs.opencommerce-gateway-remote;
  role = "ocg_remote"; # named by the project's own SQL
  user = "opencommerce-remote"; # named by the project's module
  monitor = "opencommerce-remote-monitor";
in
{
  imports = [ src.nixosModules.remote ];

  options.my.opencommerce.remote = {
    port = lib.mkOption {
      type = lib.types.port;
      readOnly = true;
      default = config.services.opencommerce-gateway-remote.port;
      description = "The remote profile's loopback port.";
    };
    monitorToken = lib.mkOption {
      type = lib.types.str;
      readOnly = true;
      default = "/var/lib/${monitor}/token";
      description = "The hourly check's own client token, made on this machine and root-only.";
    };
  };

  config = lib.mkIf on (
    lib.mkMerge [
      {
        services.opencommerce-gateway-remote = {
          enable = true;
          port = 8081;
          allowedDomains = [
            "kabum.com.br"
            "patoloco.com.br"
          ];
          stores = [
            "www.kabum.com.br"
            "patoloco.com.br"
          ];
        };

        # A client apart from the portal's, so revoking one leaves the other.
        systemd.services.${monitor} = {
          description = "Make the MCP portal check's own OpenCommerce client once";
          wantedBy = [ "multi-user.target" ];
          requiredBy = [ "mcp-portal-check.service" ];
          before = [ "mcp-portal-check.service" ];
          after = [ "systemd-tmpfiles-setup.service" ];
          path = [ config.system.path ]; # the project's `opencommerce-remote` command
          serviceConfig = {
            Type = "oneshot";
            StateDirectory = monitor;
            StateDirectoryMode = "0700";
            UMask = "0077";
          };
          script = ''
            token=${config.my.opencommerce.remote.monitorToken}
            [ ! -s "$token" ] || exit 0
            opencommerce-remote remove monitor 2>/dev/null || true
            rm -f "$token"
            opencommerce-remote add monitor -token-file "$token"
          '';
        };
      }

      # Offers and their history come from the local gateway's database, as a role that reads ONE table.
      (lib.mkIf history {
        services.opencommerce-gateway-remote.databaseUrl = "postgres:///opencommerce?host=/run/postgresql&user=${role}";
        services.postgresql = {
          identMap = "${role} ${user} ${role}";
          authentication = "local opencommerce ${role} peer map=${role}";
        };
        systemd.services.opencommerce-remote-role = {
          description = "The remote profile's database role: reads the offers, nothing else";
          requires = [ "postgresql.target" ];
          after = [
            "postgresql.target"
            "opencommerce-gateway.service"
          ];
          wantedBy = [ "opencommerce-gateway-remote.service" ];
          before = [ "opencommerce-gateway-remote.service" ];
          path = [ config.services.postgresql.finalPackage ];
          serviceConfig = {
            Type = "oneshot";
            RemainAfterExit = true;
            User = "postgres";
            Group = "postgres";
            # The table exists only after the gateway's first start on an empty database.
            Restart = "on-failure";
            RestartSec = 5;
          };
          script = "psql -d opencommerce -v ON_ERROR_STOP=1 -f ${src}/deploy/postgres/remote-reader.sql";
        };
      })
    ]
  );
}
