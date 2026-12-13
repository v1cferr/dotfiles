# SEARXNG: a local metasearch engine, loopback only, Hermes' second search origin next to ChatGPT's.
# Why it and not Google grounding, and what reaches each engine: docs/notes/apps/hermes.md
{
  config,
  lib,
  pkgs,
  ...
}:

let
  # Rule 19: everything this module reaches for, named once.
  inherit (pkgs) openssl;

  on = config.my.services.searxng;
  port = 8888;
  # The key SearXNG refuses to start without. It signs nothing that leaves this machine (no image
  # proxy, no public instance), so a random one made here on first start beats a vault entry.
  secretDir = "/var/lib/searx-secret";
in
{
  options.my.searxng.url = lib.mkOption {
    type = lib.types.str;
    readOnly = true;
    default = "http://127.0.0.1:${toString port}";
    description = "Where the local SearXNG answers; Hermes' MCP and firewall read it.";
  };

  config = lib.mkIf on {
    services.searx = {
      enable = true;
      environmentFile = "${secretDir}/env";
      settings = {
        use_default_settings = true; # the default engines, adjusted below
        server = {
          bind_address = "127.0.0.1"; # no Caddy entry, nothing on the LAN
          inherit port;
          secret_key = "$SEARX_SECRET_KEY";
          limiter = false; # one local client; the limiter would need Valkey for nothing
          public_instance = false;
          image_proxy = false;
        };
        # Measured 13/12/2026 against this build: Google (the "google cse" engine) and Bing return
        # real results; Brave's links come back as "http:///go/v1/..." (useless as citations);
        # DuckDuckGo, Qwant, Yahoo and the "google" engine refuse with CAPTCHA or access denied.
        engines = [
          {
            name = "bing";
            disabled = false;
          }
          {
            name = "brave";
            disabled = true;
          }
        ];
        # JSON is what the MCP reads; HTML stays for a look from the browser.
        search.formats = [
          "html"
          "json"
        ];
      };
    };

    systemd.services.searx-secret = {
      description = "Make SearXNG's secret key once";
      requiredBy = [
        "searx-init.service"
        "searx.service"
      ];
      before = [
        "searx-init.service"
        "searx.service"
      ];
      serviceConfig = {
        Type = "oneshot";
        StateDirectory = "searx-secret";
        StateDirectoryMode = "0700";
        UMask = "0077";
      };
      script = ''
        [ -s ${secretDir}/env ] || echo "SEARX_SECRET_KEY=$(${lib.getExe openssl} rand -hex 32)" > ${secretDir}/env
      '';
    };
  };
}
