# CLOUDFLARE TUNNEL: outbound-only cloudflared, its ingress GENERATED from `expose = "tunnel"`.
# Why locally managed, why no Caddy, and the Cloudflare-side state: docs/notes/network/tunnel.md
{ config, lib, ... }:

let
  id = config.my.net.tunnel.id;
  secret = "cloudflared_tunnel_credentials";

  entries = lib.filterAttrs (_: s: s.expose == "tunnel") config.my.ingress;

  # The same auto-gate as Caddy: inert until the id is set AND sync-secrets has brought the file.
  enabled =
    config.my.services.tunnel
    && id != null
    && builtins.hasAttr secret config.sops.secrets
    && entries != { };
in
{
  options.my.net.tunnel.id = lib.mkOption {
    type = lib.types.nullOr lib.types.str;
    default = null;
    description = "The tunnel's UUID. Not a secret (it is the CNAME target), and null keeps the module inert.";
  };

  config = lib.mkIf enabled {
    services.cloudflared = {
      enable = true;
      tunnels.${id} = {
        credentialsFile = config.sops.secrets.cloudflared_tunnel_credentials.path; # LoadCredential: root-only is fine
        # One hostname, one loopback port, nothing else: an unmapped name gets a 404.
        ingress = lib.mapAttrs' (
          name: s:
          let
            origin = "127.0.0.1:${toString s.upstream}";
          in
          lib.nameValuePair "${name}.${config.my.net.domain}" {
            service = "http://${origin}";
            # The MCP SDK's DNS-rebinding guard answers a public Host with 421: the note has it.
            originRequest.httpHostHeader = origin;
          }
        ) entries;
        default = "http_status:404";
      };
    };
  };
}
