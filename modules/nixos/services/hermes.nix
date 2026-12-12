# HERMES: the everyday personal agent, as its own OS user, with a provider chain and the context repo
# behind a token. Why a separate uid, the chain, and the firewall: docs/notes/apps/hermes.md
{
  config,
  inputs,
  lib,
  pkgs,
  ...
}:

let
  # Rule 19: everything this module reaches for, named once.
  inherit (pkgs) writeShellApplication;

  cfg = config.services.hermes-agent;
  # Inert until both secrets are in the vault, like every other secret-backed service here.
  secretsReady = config.sops.secrets ? context_mcp_token && config.sops.secrets ? openrouter_api_key;
  on = config.my.services.hermes && secretsReady;
  llama = config.services.llama-swap;
  contextPort = config.my.memory.contextHttp.port;

  # Every chat runs as `hermes`, so its tools carry that uid's limits (no /home, the firewall
  # below) and not mine. The sudo rule lets exactly this, without a password.
  hermesBin = lib.getExe' cfg.package "hermes";
  hermesChat = writeShellApplication {
    name = "hermes";
    text = ''
      exec /run/wrappers/bin/sudo -u ${cfg.user} \
        env HOME=${cfg.stateDir} HERMES_HOME=${cfg.stateDir}/.hermes \
        ${hermesBin} "$@"
    '';
  };
in
{
  imports = [ inputs.hermes-agent.nixosModules.default ];

  config = lib.mkMerge [
    {
      warnings =
        lib.optional (config.my.services.hermes && !secretsReady)
          "hermes: inert until the sops secrets context_mcp_token and openrouter_api_key exist (sync-secrets).";
    }
    (lib.mkIf on {
      services.hermes-agent = {
        enable = true;
        # Hermes Desktop and the TUI attach here; loopback only.
        backend = {
          mode = "serve";
          host = "127.0.0.1";
        };
        environmentFiles = [ config.sops.templates."hermes.env".path ];
        settings = {
          # 1. The ChatGPT subscription. The login is mine to do once: `hermes auth add openai-codex`.
          model = {
            provider = "openai-codex";
            default = "gpt-6.1-sol";
          };
          # Tried in order on 429, 5xx, an auth failure or a missing model; each new message starts
          # again from the primary.
          fallback_providers = [
            # 2. Gemini, RESERVED. Only AI Ultra has a sanctioned OAuth outside agy (a pilot until
            # 09/01/2027) and OpenRouter has no ZDR route for Gemini. With Ultra, uncomment:
            # { provider = "gemini"; model = "gemini-4-neon"; }
            #
            # 3. OpenRouter, zero data retention: the account switch is the floor, and
            # `provider_routing` below refuses providers that keep data.
            {
              provider = "openrouter";
              model = "moonshotai/kimi-k3.1-pro";
            }
            # 4. Local: llama-swap loads the model on this request and drops it 2 minutes later.
            {
              provider = "custom";
              model = "qwen3.5-9b";
              base_url = "http://127.0.0.1:${toString llama.port}/v1";
            }
          ];
          provider_routing.data_collection = "deny";
          # Its own memories and skills wait for my approval too, like the context repo's inbox.
          memory.write_approval = true;
          skills.write_approval = true;
        };
        # The context repo, read-only plus proposals; nothing else. Basic Memory is NOT given
        # to it: that server knows no sensitivity and no locality (the context repo's ADR 0012).
        mcpServers.context = {
          url = config.my.memory.contextHttp.url;
          headers.Authorization = "Bearer \${CONTEXT_MCP_TOKEN}"; # expanded by Hermes at load
          tools.include = [ "context_*" ];
        };
      };

      # The secrets as Hermes' .env: the OpenRouter key and the context server's token.
      sops.templates."hermes.env" = {
        owner = cfg.user;
        content = ''
          OPENROUTER_API_KEY=${config.sops.placeholder.openrouter_api_key}
          CONTEXT_MCP_TOKEN=${config.sops.placeholder.context_mcp_token}
        '';
      };

      # The module leaves ProtectHome off; nothing of Hermes lives in /home.
      systemd.services.hermes-agent.serviceConfig.ProtectHome = lib.mkForce true;
      systemd.services.hermes-backend.serviceConfig.ProtectHome = lib.mkForce true;

      # Session dumps and exports cross to me through one group directory.
      systemd.tmpfiles.rules = [ "d ${cfg.stateDir}/exports 2770 ${cfg.user} ${cfg.group} -" ];
      users.users.v1cferr.extraGroups = [ cfg.group ];

      environment.systemPackages = [ hermesChat ];
      security.sudo.extraRules = [
        {
          users = [ "v1cferr" ];
          runAs = cfg.user;
          commands = [
            {
              command = "${pkgs.coreutils}/bin/env HOME=${cfg.stateDir} HERMES_HOME=${cfg.stateDir}/.hermes ${hermesBin} *";
              options = [ "NOPASSWD" ];
            }
          ];
        }
      ];

      # On loopback the `hermes` uid reaches three ports: the context server, llama-swap and its own
      # backend. Basic Memory (both), Caddy, the FAI gateway and every other local service refuse it.
      # Traffic to this machine's LAN address also leaves through `lo`, so the rule covers it too.
      networking.firewall.extraCommands = ''
        for cmd in iptables ip6tables; do
          $cmd -N hermes-local 2>/dev/null || true
          $cmd -F hermes-local
          $cmd -A hermes-local -p tcp -m multiport --dports ${
            lib.concatMapStringsSep "," toString [
              contextPort
              llama.port
              cfg.backend.port
            ]
          } -j RETURN
          $cmd -A hermes-local -p tcp -j REJECT --reject-with tcp-reset
          $cmd -C OUTPUT -o lo -m owner --uid-owner ${cfg.user} -j hermes-local 2>/dev/null \
            || $cmd -I OUTPUT -o lo -m owner --uid-owner ${cfg.user} -j hermes-local
        done
      '';
      networking.firewall.extraStopCommands = ''
        for cmd in iptables ip6tables; do
          $cmd -D OUTPUT -o lo -m owner --uid-owner ${cfg.user} -j hermes-local 2>/dev/null || true
        done
      '';

      my.backup.paths = [ cfg.stateDir ]; # sessions, memories, the OAuth tokens

      assertions = [
        {
          assertion = config.my.services.llama-swap;
          message = "hermes: its last fallback is llama-swap; turn my.services.llama-swap on.";
        }
      ];
    })
  ];
}
