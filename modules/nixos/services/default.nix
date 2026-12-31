# System services: snapshots, hooks, media and AI (daemons/systemd).
{ ... }:

{
  imports = [
    ./toggles.nix # THE INTERFACE: it declares the my.services.* keys (the VALUES belong to the host)
    ./caddy.nix # the reverse proxy for *.<domain> (a DNS-01 wildcard cert) plus the fail2ban jail
    ./basic-memory.nix # the Basic Memory servers' SSOT (ports, projects); home is what runs them
    ./restic.nix # the daily restic backup to a local backup disk, plus the my.backup.* hooks
    ./btrbk.nix # hourly btrfs snapshots of @home (a local undo; it is NOT a backup)
    ./agent-rules.nix # the machine-wide rules every coding agent reads (my.agents.rules)
    ./claude-code.nix # Claude Code's hooks (managed-settings in /etc) for the Discord Rich Presence
    ./codex.nix # the Codex CLI's declared config as its system layer (/etc/codex/config.toml)
    ./orca.nix # Orca's managed policy (/etc/orca/managed-policy.json): telemetry off
    ./jellyfin # the Jellyfin media server (native, systemd, the library in /srv/media)
    ./immich.nix # Immich, a self-hosted Google Photos (native, systemd, the library in /srv/photos)
    ./qbittorrent.nix # the download client (a Web UI on 8080; it writes to /srv/media/torrents)
    ./hermes # Hermes Agent as its own user: ChatGPT, Anthropic, OpenRouter (ZDR), then llama-swap
    ./searxng.nix # a local metasearch engine, loopback only: Hermes' second search origin
    ./opencommerce.nix # OpenCommerce Gateway: my commerce MCP server, loopback only, for Hermes
    ./llama-swap.nix # local models on demand: llama.cpp (Vulkan) behind llama-swap, loopback only
    ./duo.nix # duo-streak-daemon's stack (a declarative compose; it self-activates with the secret)
    ./grad-radar.nix # GradRadar's stack at boot plus the call-for-applications monitor's timer
    ./credit-radar.nix # CreditRadar's stack at boot (LAN only; see the `credit` ingress entry)
    ./docker.nix # the engine's weekly prune (the POLICY only; what turns docker on are the stacks)
    ./sunshine.nix # remote screen streaming (Moonlight); KMS capture, access only through WireGuard
    ./ci-webhook.nix # the FAI GitLab pipeline hook for the glance band (self-activates with the secret)
    ./phone-sync.nix # Syncthing: the phone's DCIM pulled into ~/Pictures/M51 (receive-only)
    ./libvirt.nix # the libvirt/KVM daemon (virt-manager, the GUI, is in modules/home/apps)
    ./cockpit.nix # the web console to start/stop units from the browser (ops.<domain>, LAN only)
    ./beszel.nix # resource history per host and per container (stats.<domain>, LAN only)
    ./home-assistant.nix # the daily pull of the newest stable Home Assistant image (the stack is its own repo)
    ./hub-fai-sync.nix # the weekly read-only drift check of the hub's FAI project cards (over the FAI VPN)
  ];
}
