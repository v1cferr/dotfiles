# THE PANEL: which optional services and subdomains THIS machine turns on. Edit and rebuild.
# The keys come from modules/nixos/services/toggles.nix; the reach rules from modules/nixos/network/ingress.nix.
{ config, lib, ... }:

{
  my.services = {
    caddy = true; # the *.v1cferr.dev reverse proxy (inert until the secrets exist)
    tunnel = true; # the Cloudflare Tunnel (inert until `my.net.tunnel.id` and its credentials exist)
    ci-webhook = true; # the FAI GitLab pipeline hook for the glance band (inert until its secret exists)
    jellyfin = true; # the media server (/srv/media)
    hermes = true; # Hermes Agent, the everyday agent (its own uid; needs context_mcp_token)
    searxng = true; # local metasearch (Google, Bing, ...), Hermes' second search origin
    opencommerce = true; # OpenCommerce Gateway: prices with evidence and watches, as Hermes' MCP
    opencommerce-remote = true; # its read-only profile for agents elsewhere, behind mcp.v1cferr.dev
    mcp-page = true; # mcps.v1cferr.dev: every MCP server here and who uses it (home and VPN only)
    llama-swap = true; # local models on demand (llama.cpp, Vulkan), Hermes' last fallback
    duo = true; # duo-streak-daemon (the automatic Duolingo streak)
    grad-radar = false; # GradRadar: the call-for-applications monitor (V1C-72); off 09/12/2026, archived: graduate school at USP from Q3 2027
    credit-radar = false; # CreditRadar (V1C-76); off 13/12/2026, paused: no development since 08/11/2026
    sunshine = true; # screen streaming for Moonlight
    qbittorrent = false; # the torrent client (off 30/11/2026, unused)
    tor = false; # a local SOCKS5 at 127.0.0.1:9050, ON DEMAND (client only; raised by `mega-dl --tor`) (off 30/11/2026, unused)
    restic = true; # the daily backup to the local disk (my.backup.device, in hardware.nix)
    btrbk = true; # local @home snapshots (hourly); since 24/09/2026 the ONLY automatic copy
    dropbox = true; # ~/Dropbox syncing
    drive-mount = false; # ~/Drive = the Drive's root mounted (rclone mount), showing up in Dolphin (off 30/11/2026, unused)
    phone-sync = false; # ~/Pictures/M51 = the phone's DCIM via Syncthing (receive-only), shown in Dolphin (off 30/11/2026, unused)
    discord-rpc = true; # Claude Code's Rich Presence on Discord
    basic-memory = true; # the MCP memory server over ~/context (Claude Code, codex and agy share it)
    context-sync = true; # exports that land are imported on their own (needs basic-memory for my.memory.dir)
    libvirt = true; # libvirt/KVM plus virt-manager (a disposable Windows 11 guest)
    cockpit = false; # start/stop services from the browser at ops.v1cferr.dev (socket-activated) (off 30/11/2026, unused)
    beszel = false; # resource history at stats.v1cferr.dev (the agent waits for my.beszel.hubKey) (off 30/11/2026, unopened for a month)
    home-assistant = true; # the daily update of the Home Assistant container (github.com/v1cferr/home-automation)
    hub-fai-sync = true; # weekly read-only drift check of the hub's FAI project cards (brings the FAI VPN up if needed)
  };

  # EXPOSURE: `expose` is "lan" (home plus WireGuard), "public" (internet, subject to `auth`) or
  # "tunnel" (only through the Cloudflare Tunnel, behind Access; Caddy gets no vhost for it).
  # Omitting it CLOSES. "public" REALLY REACHES the internet: the router holds the public IP
  # directly on `pppoe-wan` and forwards 80/443, proven on 08/08/2026 through Cloudflare's edge
  # (docs/notes/network/network.md). The CGNAT scare of 07/08 proved FALSE, so `public` is a
  # decision about reach and not a formality.
  # The `basic-memory` tunnel (created 25/09/2026). Not a secret: it is the CNAME target.
  my.net.tunnel.id = "3376a3fe-8193-489d-9cb2-8132ff65d74b";
  # The Beszel hub's key (paired 31/10/2026). Not a secret: it is the public half.
  my.beszel.hubKey = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIARDFeWd3+wE9I66ofZNw+48A8B4QA4fdDA4QmZagW4b";
  # The M51's Syncthing Device ID (paired 07/10/2026). Not a secret: it is public key material.
  my.phoneSync.deviceId = "GEVX7TN-N65J2KA-ZZM3XF3-SVVMH6Y-5WQO6A6-ENGMBXI-MLFBX2V-H7XVAQV";

  # The MCP servers behind mcp.v1cferr.dev, each with its tunnel entry (docs/notes/network/mcp-portal.md).
  # Basic Memory has NO auth of its own, and only the GENERAL server goes: the fai one is asserted out.
  my.mcpPortal.servers.basic-memory-general = {
    subdomain = "memory";
    inherit (config.my.memory.servers.general) port;
    allow = [
      "bm_context"
      "bm_edit"
      "bm_find"
      "bm_list"
      "bm_project_list"
      "bm_read"
      "bm_recent"
      "bm_search"
      "bm_write"
    ];
    contract = ../../pkgs/mcp-portal/contracts/basic-memory-general.json;
    probe.tool = "bm_project_list";
    probe.forbid = [ "fai" ];
    comment = "Basic Memory (general), for the mcp.v1cferr.dev portal. Access (GitHub, only me) in front.";
  };
  # The READ-ONLY profile, never the local gateway: that one holds my watches and can change them.
  my.mcpPortal.servers.opencommerce = {
    subdomain = "commerce";
    inherit (config.my.opencommerce.remote) port;
    allow = [
      "compare_offers"
      "get_offer"
      "plan_basket"
      "price_history"
      "recommend_products"
      "search_products"
      "verify_offer"
    ];
    contract = ../../pkgs/mcp-portal/contracts/opencommerce.json;
    tokenFile = config.my.opencommerce.remote.monitorToken;
    # Words in no product address: the whole search runs, and no store is asked for a page.
    probe.tool = "search_products";
    probe.arguments.query = "zzqx wvvk";
    comment = "OpenCommerce (remote profile), for the mcp.v1cferr.dev portal. Access in front, a client token behind.";
  };

  my.ingress = {
    jellyfin = {
      upstream = 8096;
      expose = "public";
      launcher.title = "Jellyfin";
      launcher.glyph = "md-play_box_multiple_outline";
      comment = "It has its own login; exposed at the same level as on Arch. The upstream is on loopback (the native service listens on 0.0.0.0).";
    };

    duo = {
      upstream = 3010;
      proxyConfig = "flush_interval -1"; # SSE (/api/events) with no buffering
      expose = "lan";
      launcher.title = "Duolingo streak";
      launcher.glyph = "md-owl";
      comment = "duo-streak-daemon (V1C-71). It exposes details of the automation, so it never leaves the house.";
    };

    # Home Assistant Container (github.com/v1cferr/home-automation), on host networking for
    # discovery, so 8123 listens on every interface but the firewall keeps it closed: this vhost
    # is the only way in from another device. It trusts 127.0.0.1 as its proxy (.storage/http).
    home = {
      upstream = 8123;
      expose = "lan";
      launcher.title = "Home Assistant";
      launcher.glyph = "md-home_automation";
      comment = "Home Assistant. It drives physical devices (a shower among them), so it never leaves the house.";
    };
  }
  # The Webapp's port (9120), never the backend's (9119), which has no sign-in, only a local token.
  // lib.optionalAttrs config.services.hermes-agent.enable {
    hermes = {
      upstream = config.services.hermes-agent.settings.webapp.port;
      expose = "lan";
      launcher.title = "Hermes";
      launcher.glyph = "md-robot_outline";
      comment = "Hermes' Webapp and the phone's Conduit. Whoever signs in runs commands as `hermes`, so it never leaves the house.";
    };
  }
  # Only while the receiver exists, so the tunnel never maps a name to a closed port.
  // lib.optionalAttrs config.services.webhook.enable {
    ci = {
      upstream = config.services.webhook.port;
      expose = "tunnel";
      comment = "The FAI GitLab's Pipeline Hook (glance band). Access (service token `gitlab-webhook`) in front, X-Gitlab-Token behind.";
    };
  }
  # Cockpit runs units as root once "administrative access" is on, so it never leaves the house.
  // lib.optionalAttrs config.services.cockpit.enable {
    ops = {
      upstream = config.services.cockpit.port;
      expose = "lan";
      launcher.title = "Cockpit";
      launcher.glyph = "md-console_network_outline";
      comment = "Cockpit, start/stop of every service. Root-capable after sudo: `lan` only.";
    };
  }
  // lib.optionalAttrs config.services.beszel.hub.enable {
    stats = {
      upstream = config.services.beszel.hub.port;
      expose = "lan";
      launcher.title = "Beszel";
      launcher.glyph = "md-chart_areaspline";
      comment = "Beszel, resource history. It maps every container and unit on the host: `lan` only.";
    };
  }
  // lib.optionalAttrs config.services.qbittorrent.enable {
    torrent = {
      upstream = 8080;
      expose = "public";
      launcher.title = "qBittorrent";
      launcher.glyph = "md-download_network_outline";
      comment = "qBittorrent: its own login, the same criterion as jellyfin.";
    };
  }
  # Only while CreditRadar runs, so a paused radar is no 502 on the panel.
  // lib.optionalAttrs config.my.services.credit-radar {
    # Why `lan` and not `public`, and why `auth` would rot here:
    # docs/notes/services/credit-radar.md
    credit = {
      upstream = 3007;
      # FastAPI owns the WHOLE `/api` prefix, the interactive docs included, so one route
      # covers the entire backend. `/health` is the only backend path living outside it.
      routes = {
        "/api/*" = 8007;
        "/health" = 8007;
      };
      expose = "lan";
      launcher.title = "CreditRadar";
      launcher.glyph = "md-credit_card_outline";
      # The SAME criterion as `ai`, and for a heavier reason: CreditRadar has NO auth of its
      # own, and what it accumulates is a CPF, debts, credit scores and SCR exposure. It is
      # the most sensitive service on this panel, so `lan` is the ONLY protection and
      # `public` would publish a credit report. Do not change it without putting auth in
      # front, and note that `auth` alone would NOT help here: the module applies both the
      # 403 and the basic_auth to `@externo`, so under `lan` the gate answers first and the
      # hashes would be dead config (rule 16).
      comment = "CreditRadar (V1C-76), my credit position. NO auth of its own and it holds a CPF: `lan` is the only protection.";
    };
  }
  # Only while GradRadar runs, so an archived radar is no public 502.
  // lib.optionalAttrs config.my.services.grad-radar {
    pos = {
      upstream = 3006;
      routes = {
        "/api/*" = 8006;
      }; # FastAPI; the prefix is NOT stripped, so the same URL holds inside the container
      expose = "public";
      launcher.title = "GradRadar";
      launcher.glyph = "md-school_outline";
      # NO basic_auth: the login belongs to the app (F2). Until then the page shows only public
      # dates and no personal data. Anything per candidate needs the app's login FIRST.
      comment = "GradRadar (V1C-72), shared with JP and César. Open: auth will come in the app itself (F2).";
    };
  };

  # Orca Mobile dials the LAN address, which the VPN routes to as well: docs/notes/apps/orca.md
  my.orca = {
    mobileAddress = "192.168.1.10";
    runsAutomations = true; # the only host that does; the t480s is a window to this Orca
  };
}
