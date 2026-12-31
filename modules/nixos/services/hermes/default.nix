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
  inherit (pkgs)
    google-search-mcp
    mcp-searxng
    writeShellApplication
    yq-go
    ;

  cfg = config.services.hermes-agent;
  # One connmark bit, no other user on this host: rg connmark finds only this module.
  mark = "0x10000000";
  # Inert until both secrets are in the vault, like every other secret-backed service here.
  secretsReady = config.sops.secrets ? context_mcp_token && config.sops.secrets ? openrouter_api_key;
  on = config.my.services.hermes && secretsReady;
  # Google Search through Gemini grounding: OFF. On 13/12/2026 Google's free tier had it on no model
  # this key can use (Gemini 3+ "Not available", gemini-2.5-flash-lite closed to new users), so
  # every call only spent seconds on refusals. The MCP and the key stay; flip this to try again.
  googleSearch = false;
  google = googleSearch && config.sops.secrets ? google_search_api_key;
  # Claude through Anthropic's API, prepaid credits: the first fallback, once its key is in the vault.
  anthropic = config.sops.secrets ? anthropic_api_key;
  # The second search origin: the local SearXNG, when this host runs it.
  searx = config.my.services.searxng;
  # My commerce gateway, when this host runs it.
  commerce = config.my.services.opencommerce;
  llama = config.services.llama-swap;
  contextPort = config.my.memory.contextHttp.port;
  webappPort = 9120;
  # The Webapp's password sign-in, once its password is in the vault. Without it the Webapp only
  # offers one-use links, which cannot work here: see the Webapp block below.
  webappPassword = config.sops.secrets ? hermes_webapp_password;
  # Its session-signing key, made once on this machine (no vault entry: it signs only cookies
  # for this loopback page), so a gateway restart keeps me signed in.
  webappSecretDir = "/var/lib/hermes-webapp-secret";
  # Files cross to me here, outside the state dir: see the group note below.
  exportsDir = "/var/lib/hermes-exports";

  # Every chat runs as `hermes`, so its tools carry that uid's limits (no /home, the firewall
  # below) and not mine. The sudo rule lets exactly this, without a password.
  # The inner script starts in the service's workspace: sudo keeps the caller's cwd, which
  # `hermes` cannot enter, and the agent then refuses to open the model connection.
  hermesBin = lib.getExe' cfg.package "hermes";
  hermesAsUser = writeShellApplication {
    name = "hermes-as-user";
    text = ''
      cd ${cfg.stateDir}/workspace
      export HOME=${cfg.stateDir} HERMES_HOME=${cfg.stateDir}/.hermes
      exec ${hermesBin} "$@"
    '';
  };
  hermesChat = writeShellApplication {
    name = "hermes";
    text = ''exec /run/wrappers/bin/sudo -u ${cfg.user} ${lib.getExe hermesAsUser} "$@"'';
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
          # Gemini is RESERVED: only AI Ultra has a sanctioned OAuth outside agy (a pilot until
          # 09/01/2027) and OpenRouter has no ZDR route for it. With Ultra, add before OpenRouter:
          # { provider = "gemini"; model = "gemini-4-neon"; }
          fallback_providers =
            # 2. Claude, on the Anthropic API's credits. An API key and never the subscription's OAuth.
            lib.optional anthropic {
              provider = "anthropic";
              model = "claude-sonnet-5-6";
            }
            ++ [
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
          # Web search: the ChatGPT subscription's own server-side search, the one chatgpt.com
          # uses. It only exists while the model is openai-codex; on the fallbacks the call fails
          # and the rescue retries it on the keyless ring (Exa, Parallel, Firecrawl, Keenable),
          # which skips a vendor that rate-limits. Page reads have no subscription route: left
          # unset, extraction inherits openai-native and fails, so it starts the same ring at
          # Parallel (no key, so its keyless tier).
          web = {
            search_backend = "openai-native";
            extract_backend = "parallel";
            keyless_fallback = true;
            keyless_rescue = true;
          };
          agent = {
            # Pages come in through web_extract; driving a browser or the desktop is not its job.
            disabled_toolsets = [
              "browser"
              "computer_use"
            ];
            # Appended to Hermes' own system prompt, never in place of it.
            system_prompt = builtins.readFile ./research-prompt.md;
          };
          # The Webapp: the Desktop workspace in a browser, served by the gateway as the hermes uid,
          # on loopback. Its one-use links never work here: Hermes spends one only over a
          # connection owned by its own uid, and my browser runs as me (13/12/2026: "already used
          # or has expired" on a fresh link). So it signs in with a password instead, and the gate
          # that asks for it engages only when `public_url` names a non-loopback host. That is the
          # Caddy name when the host's ingress has a `hermes` entry (my phone's Conduit signs in
          # there), else `hermes.localhost`, which the browser resolves to 127.0.0.1 on its own.
          webapp = {
            enabled = true;
            host = "127.0.0.1";
            port = webappPort;
          }
          // lib.optionalAttrs webappPassword {
            public_url =
              if config.my.ingress ? hermes then
                "https://hermes.${config.my.net.domain}"
              else
                "http://hermes.localhost:${toString webappPort}";
          };
          # The account; its password comes in through the env template.
          dashboard = lib.optionalAttrs webappPassword {
            basic_auth.username = "v1cferr";
          };
          # Its own memories and skills wait for my approval too, like the context repo's inbox.
          memory.write_approval = true;
          # Every call to the gateway asks me first. The module's `mcpServers` has no `trust` option.
          mcp_servers = lib.optionalAttrs commerce { opencommerce.trust = "untrusted"; };
          skills = {
            write_approval = true;
            # Skills of mine, read-only from the store: deep-research.
            external_dirs = [ "${./skills}" ];
          };
        };
        # The context repo, read-only plus proposals; nothing else. Basic Memory is NOT given
        # to it: that server knows no sensitivity and no locality (the context repo's ADR 0012).
        mcpServers.context = {
          url = config.my.memory.contextHttp.url;
          headers.Authorization = "Bearer \${CONTEXT_MCP_TOKEN}"; # expanded by Hermes at load
          tools.include = [ "context_*" ];
        };
        # The local SearXNG: Google, Bing and the rest, a second origin next to the
        # ChatGPT search. Only the search tool: pages come in through web_extract.
        mcpServers.searxng = lib.mkIf searx {
          command = lib.getExe mcp-searxng;
          env.SEARXNG_URL = config.my.searxng.url;
          tools.include = [ "searxng_web_search" ];
        };
        # My commerce gateway: prices with evidence, history and watches. Nothing in it can buy.
        mcpServers.opencommerce = lib.mkIf commerce { url = config.my.opencommerce.mcpUrl; };
        # Google Search through Gemini's grounding, on the free API tier: a second source next to
        # the ChatGPT search. The child gets only what `env` names: Hermes strips the rest.
        mcpServers.google = lib.mkIf google {
          command = lib.getExe google-search-mcp;
          env.GOOGLE_SEARCH_API_KEY = "\${GOOGLE_SEARCH_API_KEY}";
          tools.include = [ "google_search" ];
        };
      };

      # The secrets as Hermes' .env: the OpenRouter key, the context server's token and, once in the
      # vault, the Anthropic and Google Search keys.
      sops.templates."hermes.env" = {
        owner = cfg.user;
        content = ''
          OPENROUTER_API_KEY=${config.sops.placeholder.openrouter_api_key}
          CONTEXT_MCP_TOKEN=${config.sops.placeholder.context_mcp_token}
        ''
        + lib.optionalString anthropic ''
          ANTHROPIC_API_KEY=${config.sops.placeholder.anthropic_api_key}
        ''
        # Not GEMINI_API_KEY: under that name Hermes would also offer Gemini as a model provider.
        + lib.optionalString google ''
          GOOGLE_SEARCH_API_KEY=${config.sops.placeholder.google_search_api_key}
        ''
        + lib.optionalString webappPassword ''
          HERMES_DASHBOARD_BASIC_AUTH_PASSWORD=${config.sops.placeholder.hermes_webapp_password}
        '';
      };

      # The module MERGES its settings into config.yaml and never removes a key, so a server dropped
      # here stayed enabled there (`google`, seen 31/12/2026). Emptying the map first leaves only ours.
      system.activationScripts.hermes-mcp-reset = lib.stringAfter [ "users" ] ''
        f=${cfg.stateDir}/.hermes/config.yaml
        if [ -s "$f" ] && kept="$(${lib.getExe yq-go} 'del(.mcp_servers)' "$f")"; then
          printf '%s\n' "$kept" > "$f"
        fi
      '';
      system.activationScripts.hermes-agent-setup.deps = [ "hermes-mcp-reset" ];

      # The module leaves ProtectHome off; nothing of Hermes lives in /home.
      systemd.services.hermes-agent.serviceConfig.ProtectHome = lib.mkForce true;
      systemd.services.hermes-backend.serviceConfig.ProtectHome = lib.mkForce true;
      # `hermes doctor` wants at least 70 s: the agent drains running turns before it exits.
      systemd.services.hermes-agent.serviceConfig.TimeoutStopSec = lib.mkForce 75;
      # The gateway reads parts of its config (the Webapp listener among them) only when it
      # starts, and the module does not restart it when the config changes: on 13/12/2026 a
      # rebuild turned the Webapp on and nothing listened on its port. A digest of what makes the
      # config, not the file itself, which the module merges at activation.
      systemd.services.hermes-agent.restartTriggers = [
        (builtins.hashString "sha256" (
          builtins.toJSON {
            inherit (cfg) settings mcpServers;
          }
        ))
      ];

      # Session dumps and exports cross to me through a directory of their own, in a group of
      # their own. NOT the `hermes` group: the module makes the Hermes home group-writable (2770),
      # and Hermes refuses to talk to its gateway when that group has another member, since that
      # member could swap the control socket (13/12/2026: "writable by another user"). So
      # `hermes` stays a private group, and I am not in it.
      users.groups.hermes-exports.members = [
        cfg.user
        "v1cferr"
      ];
      systemd.tmpfiles.rules = [ "d ${exportsDir} 2770 ${cfg.user} hermes-exports -" ];
      systemd.services.hermes-agent.serviceConfig.ReadWritePaths = [ exportsDir ];

      # The context repo takes every session from there (my `context-sync` user unit). A whole
      # dump each night: the repo reconciles it against the last one, so nothing is duplicated.
      systemd.services.hermes-sessions-export = lib.mkIf config.my.services.context-sync {
        description = "Hermes: dump every session for the context repository";
        serviceConfig = {
          Type = "oneshot";
          User = cfg.user;
          Group = "hermes-exports";
          UMask = "0007";
          ExecStart = "${lib.getExe hermesAsUser} sessions export ${exportsDir}/ --format jsonl";
          ProtectHome = true;
        };
      };
      systemd.timers.hermes-sessions-export = lib.mkIf config.my.services.context-sync {
        description = "Nightly dump of the Hermes sessions";
        wantedBy = [ "timers.target" ];
        timerConfig = {
          OnCalendar = "daily";
          Persistent = true;
        };
      };

      # The Webapp's session-signing key, made once; systemd reads it as root before the start.
      systemd.services.hermes-webapp-secret = lib.mkIf webappPassword {
        description = "Make the Hermes Webapp's session-signing key once";
        requiredBy = [ "hermes-agent.service" ];
        before = [ "hermes-agent.service" ];
        serviceConfig = {
          Type = "oneshot";
          StateDirectory = "hermes-webapp-secret";
          StateDirectoryMode = "0700";
          UMask = "0077";
        };
        script = ''
          [ -s ${webappSecretDir}/env ] \
            || echo "HERMES_DASHBOARD_BASIC_AUTH_SECRET=$(${lib.getExe pkgs.openssl} rand -hex 32)" > ${webappSecretDir}/env
        '';
      };
      systemd.services.hermes-agent.serviceConfig.EnvironmentFile = lib.mkIf webappPassword [
        "${webappSecretDir}/env"
      ];

      environment.systemPackages = [ hermesChat ];
      security.sudo.extraRules = [
        {
          users = [ "v1cferr" ];
          runAs = cfg.user;
          commands = [
            {
              command = "${lib.getExe hermesAsUser} *";
              options = [ "NOPASSWD" ];
            }
          ];
        }
      ];

      # On loopback the `hermes` uid reaches its OWN sockets, the context server, llama-swap,
      # SearXNG and the commerce gateway.
      # Basic Memory (both), Caddy, the FAI gateway, Orca's and OpenCode's servers and every other
      # local service stay out of reach. Traffic to this machine's LAN address also leaves through
      # `lo`, so the rule covers it too.
      #
      # Not a destination-port list: Hermes talks to itself on OS-assigned ports (the gateway's API,
      # its watchdog, the login callback), and the ephemeral range is where Orca and OpenCode listen
      # too, so opening it would hand Hermes agents that run commands as me. The match is on WHO
      # ANSWERS instead: a connection the hermes uid opens is marked, and its SYN-ACK passes only
      # from a hermes-owned listener or from the allowed ports. Any other answer is dropped, so
      # a blocked connect times out rather than being reset. Measured on 12/12/2026: with the port
      # list, `hermes chat` could not reach its own gateway (ConnectionRefused on 127.0.0.1:59227).
      networking.firewall.extraCommands = ''
        for cmd in iptables ip6tables; do
          # The previous design's jump, matched on the sender (a reload does not run the stop commands).
          $cmd -D OUTPUT -o lo -m owner --uid-owner ${cfg.user} -j hermes-local 2>/dev/null || true
          $cmd -N hermes-local 2>/dev/null || true
          $cmd -F hermes-local
          $cmd -A hermes-local -m owner --uid-owner ${cfg.user} -j RETURN
          $cmd -A hermes-local -p tcp -m multiport --sports ${
            lib.concatMapStringsSep "," toString (
              [
                contextPort
                llama.port
              ]
              ++ lib.optional searx config.services.searx.settings.server.port
              ++ lib.optional commerce config.my.opencommerce.port
            )
          } -j RETURN
          $cmd -A hermes-local -j DROP
          # Mark what hermes opens; police the answer.
          $cmd -C OUTPUT -o lo -p tcp -m owner --uid-owner ${cfg.user} -m conntrack --ctstate NEW \
              -j CONNMARK --set-xmark ${mark}/${mark} 2>/dev/null \
            || $cmd -I OUTPUT -o lo -p tcp -m owner --uid-owner ${cfg.user} -m conntrack --ctstate NEW \
              -j CONNMARK --set-xmark ${mark}/${mark}
          $cmd -C OUTPUT -o lo -p tcp --tcp-flags SYN,ACK SYN,ACK -m connmark --mark ${mark}/${mark} -j hermes-local 2>/dev/null \
            || $cmd -I OUTPUT -o lo -p tcp --tcp-flags SYN,ACK SYN,ACK -m connmark --mark ${mark}/${mark} -j hermes-local
        done
      '';
      networking.firewall.extraStopCommands = ''
        for cmd in iptables ip6tables; do
          $cmd -D OUTPUT -o lo -p tcp -m owner --uid-owner ${cfg.user} -m conntrack --ctstate NEW \
            -j CONNMARK --set-xmark ${mark}/${mark} 2>/dev/null || true
          $cmd -D OUTPUT -o lo -p tcp --tcp-flags SYN,ACK SYN,ACK -m connmark --mark ${mark}/${mark} -j hermes-local 2>/dev/null || true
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
