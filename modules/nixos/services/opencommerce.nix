# OPENCOMMERCE GATEWAY: my commerce MCP server (prices with evidence, watches), loopback only, for Hermes.
# Native and not its compose, the store allowlist, and what is still off: docs/notes/services/opencommerce.md
{
  config,
  lib,
  pkgs,
  ...
}:

let
  # Rule 19: everything this module reaches for, named once.
  inherit (pkgs) opencommerce-gateway postgresql_17 util-linux;

  on = config.my.services.opencommerce;
  port = 8085;
  # The user, the role and the database share one name: peer auth over the socket, so no password.
  name = "opencommerce";
  # The stores `verify_offer` and the watches may read, subdomains included. Each one was read
  # through the gateway first: it obeys robots.txt, so a store that refuses agents is no use here.
  stores = [ "kabum.com.br" ];
in
{
  options.my.opencommerce = {
    port = lib.mkOption {
      type = lib.types.port;
      readOnly = true;
      default = port;
      description = "The gateway's loopback port; Hermes' firewall reads it.";
    };
    mcpUrl = lib.mkOption {
      type = lib.types.str;
      readOnly = true;
      default = "http://127.0.0.1:${toString port}/mcp";
      description = "The gateway's MCP endpoint (Streamable HTTP).";
    };
  };

  config = lib.mkIf on {
    services.postgresql = {
      enable = true;
      package = postgresql_17; # the major the gateway's own compose pins; a new one is a migration
      # Sockets only: duo-db (Docker) holds 127.0.0.1:5432, and nothing here needs TCP.
      settings.listen_addresses = lib.mkForce "";
      ensureDatabases = [ name ];
      ensureUsers = [
        {
          inherit name;
          ensureDBOwnership = true;
        }
      ];
    };

    # A glibc bump leaves the cluster on the old collation version, and then no database can be
    # created. Not `immich`: its indexes need its own extensions. Why: the note, "The shared cluster".
    systemd.services.postgresql-collation = {
      description = "Reindex PostgreSQL databases left on an older collation version";
      requires = [ "postgresql.service" ];
      after = [ "postgresql.service" ];
      requiredBy = [ "postgresql-setup.service" ];
      before = [ "postgresql-setup.service" ];
      path = [ config.services.postgresql.finalPackage ];
      serviceConfig = {
        User = "postgres";
        Group = "postgres";
        Type = "oneshot";
        RemainAfterExit = true;
      };
      script = ''
        for db in postgres template1 ${name}; do
          stale="$(psql -d postgres -tAc "SELECT 1 FROM pg_database WHERE datname = '$db'
            AND datcollversion IS DISTINCT FROM pg_database_collation_actual_version(oid)")"
          if [ -n "$stale" ]; then
            psql -d "$db" -v ON_ERROR_STOP=1 -c "REINDEX DATABASE \"$db\""
            psql -d "$db" -v ON_ERROR_STOP=1 -c "ALTER DATABASE \"$db\" REFRESH COLLATION VERSION"
          fi
        done
      '';
    };

    users.users.${name} = {
      isSystemUser = true;
      group = name;
    };
    users.groups.${name} = { };

    systemd.services.opencommerce-gateway = {
      description = "OpenCommerce Gateway (MCP and REST on loopback)";
      wantedBy = [ "multi-user.target" ];
      after = [
        "postgresql.target"
        "network-online.target"
      ];
      requires = [ "postgresql.target" ];
      wants = [ "network-online.target" ];
      environment = {
        OCG_HTTP_ADDR = "127.0.0.1:${toString port}";
        OCG_DATABASE_URL = "postgres:///${name}?host=/run/postgresql&user=${name}";
        OCG_EGRESS_ALLOWED_DOMAINS = lib.concatStringsSep "," stores;
      };
      serviceConfig = {
        ExecStart = lib.getExe opencommerce-gateway;
        User = name;
        Group = name;
        Restart = "on-failure";
        RestartSec = 5;
        MemoryMax = "512M";
        CapabilityBoundingSet = "";
        LockPersonality = true;
        MemoryDenyWriteExecute = true;
        NoNewPrivileges = true;
        PrivateDevices = true;
        PrivateTmp = true;
        ProtectClock = true;
        ProtectControlGroups = true;
        ProtectHome = true;
        ProtectHostname = true;
        ProtectKernelLogs = true;
        ProtectKernelModules = true;
        ProtectKernelTunables = true;
        ProtectProc = "invisible";
        ProtectSystem = "strict";
        RestrictAddressFamilies = [
          "AF_INET"
          "AF_INET6"
          "AF_UNIX"
        ];
        RestrictNamespaces = true;
        RestrictRealtime = true;
        RestrictSUIDSGID = true;
        SystemCallArchitectures = "native";
        SystemCallFilter = [
          "@system-service"
          "~@privileged"
        ];
        UMask = "0077";
      };
    };

    # A logical dump before each snapshot, never the hot data directory.
    my.backup.prepare = ''
      ${lib.getExe' util-linux "runuser"} -u postgres -- ${lib.getExe' postgresql_17 "pg_dump"} -Fc ${name} \
        > ${config.my.backup.dumpDir}/postgres/${name}.dump.tmp
      mv ${config.my.backup.dumpDir}/postgres/${name}.dump.tmp ${config.my.backup.dumpDir}/postgres/${name}.dump
    '';
  };
}
