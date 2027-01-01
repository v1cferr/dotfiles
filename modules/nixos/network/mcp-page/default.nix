# MCP PAGE: every MCP server of this machine and who uses it, at mcps.<domain>, home and VPN only.
# Who uses what comes from each client's own config, never typed here: docs/notes/network/mcp-page.md
{
  config,
  lib,
  options,
  pkgs,
  ...
}:

let
  # Rule 19: everything this module reaches for, named once.
  inherit (pkgs)
    geist-font
    mcp-page
    runCommand
    writeText
    ;

  on = config.my.services.mcp-page;
  dir = "mcp-page"; # under /run, where Caddy reads the pages
  # Everything the page reads from my home configuration.
  fromHome = config: {
    inherit (config.my.theme) palette;
    claude = config.my.claude.mcpServers;
    agy = config.my.agy.mcpServers;
    opencode = config.programs.opencode.settings.mcp.servers or { };
  };
  home = fromHome config.home-manager.users.v1cferr;
  portal = config.my.mcpPortal;
  described = import ./catalog.nix { inherit config; };

  # A Claude plugin may bring a server; only the ones catalog.nix describes count.
  plugins =
    account:
    lib.filterAttrs (_: p: owner ? ${p.plugin}) (
      lib.mapAttrs
        (plugin: _: {
          inherit plugin;
          file = ../../../home/shell/claude + "/settings-${account}.json";
        })
        (
          lib.filterAttrs (_: enabled: enabled)
            (lib.importJSON (../../../home/shell/claude + "/settings-${account}.json")).enabledPlugins
        )
    );
  claude = account: label: {
    id = "claude-${account}";
    inherit label;
    file = ../../../home/shell/claude-code.nix;
    servers = home.claude.${account} // plugins account;
  };

  clients = [
    {
      id = "chatgpt";
      label = "ChatGPT";
      file = lib.head options.my.mcpPortal.servers.files; # the host that declares them
      remote = true;
      servers = lib.mapAttrs (_: s: { url = local s.port; }) portal.servers;
    }
    (claude "fai" "Claude FAI")
    (claude "cesar" "Claude Cesar")
    {
      id = "codex";
      label = "Codex";
      file = ../../../home/shell/codex/config.toml;
      servers = (lib.importTOML ../../../home/shell/codex/config.toml).mcp_servers;
    }
    {
      id = "opencode";
      label = "OpenCode";
      file = ../../../home/shell/opencode.nix;
      servers = home.opencode;
    }
    {
      id = "agy";
      label = "agy";
      file = ../../../home/shell/antigravity.nix;
      servers = home.agy;
    }
    {
      id = "hermes";
      label = "Hermes";
      file = ../../services/hermes/default.nix;
      servers = lib.optionalAttrs config.services.hermes-agent.enable config.services.hermes-agent.mcpServers;
    }
  ];

  inRepo = file: lib.removePrefix "${toString ../../../..}/" (toString file);
  local = port: "http://127.0.0.1:${toString port}/mcp";

  # Where a client's entry points: its address, its command's name or its plugin. Each client spells
  # it its own way, and the store path must not drag the program into the page's closure.
  given = s: names: lib.findFirst (v: v != null) null (map (n: s.${n} or null) names);
  endpoint =
    s:
    let
      command = given s [ "command" ];
      address = given s [
        "url"
        "serverUrl"
        "plugin"
      ];
    in
    if address != null then
      address
    else
      baseNameOf (builtins.unsafeDiscardStringContext (toString (lib.head (lib.toList command))));

  owner = lib.concatMapAttrs (id: d: lib.genAttrs d.endpoints (_: id)) described;
  unknown = lib.concatMap (
    c:
    map (s: "${c.label}'s ${s}") (
      lib.attrNames (lib.filterAttrs (_: s: !(owner ? ${endpoint s})) c.servers)
    )
  ) clients;

  exposed = lib.mapAttrs' (_: s: lib.nameValuePair owner.${local s.port} s) (
    lib.filterAttrs (_: s: owner ? ${local s.port}) portal.servers
  );
  undescribed = lib.concatLists (
    lib.mapAttrsToList (
      id: s: lib.subtractLists (lib.attrNames (described.${id}.tools or { })) s.allow
    ) exposed
  );

  # The program refuses a catalog with a sentence that has no Portuguese (pkgs/mcp-page/pt-br.json).
  catalog = runCommand "mcp-catalog.json" { } ''
    ${lib.getExe mcp-page} check ${data}
    cp ${data} $out
  '';
  data = writeText "mcp-catalog-data.json" (
    builtins.toJSON {
      portal = "${portal.subdomain}.${config.my.net.domain}";
      clients = map (c: {
        inherit (c) id label;
        remote = c.remote or false;
        file = inRepo c.file;
        # A server declared somewhere else than the rest of its client's: a plugin.
        files = lib.mapAttrs' (_: s: lib.nameValuePair owner.${endpoint s} (inRepo s.file)) (
          lib.filterAttrs (_: s: s ? file) c.servers
        );
        uses = lib.mapAttrs (_: s: owner.${endpoint s}) c.servers;
      }) clients;
      servers = lib.mapAttrs (
        id: d:
        let
          first = lib.head d.endpoints;
          out = exposed.${id} or null;
          contract = lib.importJSON out.contract;
        in
        {
          inherit (d) name what signIn;
          zone =
            if out != null then
              "out"
            else if lib.hasPrefix "https://" first || lib.hasInfix "@" first then
              "away"
            else
              "in";
          address = lib.concatMapStringsSep ", " (
            a: lib.removePrefix "https://" (lib.removePrefix "http://" a)
          ) d.endpoints;
          public = if out == null then null else "${out.subdomain}.${config.my.net.domain}";
          tools = lib.optionalAttrs (out != null) (
            lib.genAttrs out.allow (
              n: d.tools.${n} // { needs = lib.filter (a: !lib.hasInfix "[" a) contract.${n}.required; }
            )
          );
          hidden = if out == null then 0 else lib.length (lib.attrNames contract) - lib.length out.allow;
        }
      ) described;
    }
  );

  # The desktop's own colors and type, served from here: nothing is asked of another site (rule 13).
  assets = runCommand "mcp-page-assets" { } ''
    mkdir $out
    cp ${mcp-page}/share/mcp-page/style.css $out
    cp ${geist-font}/share/fonts/opentype/{Geist-Regular,Geist-Medium,GeistMono-Regular}.otf $out
    cp ${writeText "theme.css" ":root {\n${lib.concatStrings (lib.mapAttrsToList (n: v: "  --${n}: #${v};\n") home.palette)}}\n"} $out/theme.css
  '';
in
{
  config = lib.mkIf on {
    assertions = [
      {
        assertion = unknown == [ ];
        message = "my MCP page: ${lib.concatStringsSep ", " unknown} is in a client and not in mcp-page/catalog.nix.";
      }
      {
        assertion = undescribed == [ ];
        message = "my MCP page: the portal shows ${lib.concatStringsSep ", " undescribed}; say in mcp-page/catalog.nix what each does and whether it writes.";
      }
    ];

    my.ingress.mcps = {
      root = "/run/${dir}";
      expose = "lan";
      launcher.title = "MCP servers";
      launcher.glyph = "md-power_plug_outline";
      comment = "The page of my MCP servers. No login, and it maps them all, so it never leaves the house.";
    };

    users.users.${dir} = {
      isSystemUser = true;
      group = dir;
    };
    users.groups.${dir} = { };

    # Again after every check, whatever it found. Its result comes in as a credential, because the
    # check's own folder is private to it; `{}` stands in until the first one.
    systemd.services.mcp-portal-check = lib.mkIf config.my.services.tunnel {
      onSuccess = [ "mcp-page.service" ];
      onFailure = [ "mcp-page.service" ];
    };
    systemd.services.mcp-page = {
      description = "Write the page of my MCP servers";
      wantedBy = [ "multi-user.target" ];
      serviceConfig = {
        Type = "oneshot";
        ExecStart = "${lib.getExe mcp-page} ${catalog} ${assets} /run/${dir}";
        User = dir;
        Group = dir;
        RuntimeDirectory = dir;
        RuntimeDirectoryMode = "0755";
        RuntimeDirectoryPreserve = true;
        UMask = "0022";
        LoadCredential = "status:/var/lib/private/mcp-portal/status.json";
        SetCredential = "status:{}";
        CapabilityBoundingSet = "";
        NoNewPrivileges = true;
        PrivateDevices = true;
        PrivateNetwork = true;
        ProtectHome = true;
        ProtectKernelTunables = true;
        ProtectSystem = "strict";
        SystemCallFilter = [ "@system-service" ];
      };
    };
  };
}
