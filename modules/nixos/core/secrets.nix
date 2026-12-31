# SECRETS: Bitwarden is the source of truth, sops-nix is the vault, the repo holds none (rule 12).
# The index, the two recipients and who can read what: docs/notes/repo/secrets.md
{
  config,
  pkgs,
  lib,
  ...
}:

let
  # Rule 19: everything this module reaches for, named once. deadnix fails the build on an
  # entry that stops being used, so the list cannot rot into a lie (rule 16).
  inherit (pkgs)
    bitwarden-cli
    git
    jq
    pinentry-qt
    sops
    writeShellApplication
    ;

  # The public index: { "<name-in-sops>" = "<item-in-Bitwarden>"; ... }
  bwMap = builtins.fromJSON (builtins.readFile ../../../secrets/bitwarden-secrets.json);

  # The keys secrets.yaml ACTUALLY holds. sops encrypts the values and leaves the
  # keys in plain text, so this is readable at eval time, with no age key and no
  # --impure.
  sopsKeys =
    let
      lines = lib.splitString "\n" (builtins.readFile ../../../secrets/secrets.yaml);
      declared = builtins.filter (line: builtins.match "[A-Za-z0-9_]+:.*" line != null) lines;
    in
    # "sops" is sops' own metadata block, not a secret.
    lib.subtractLists [ "sops" ] (map (line: builtins.head (lib.splitString ":" line)) declared);

  # The index, minus whatever has not been synced yet. This is what takes the ORDER
  # out of it: a declared secret missing from secrets.yaml passes the BUILD and
  # breaks the ACTIVATION, so adding a line here and rebuilding before running
  # `sync-secrets` used to bring the whole switch down over one line of JSON. A new
  # entry now stays inert until it actually exists.
  syncedMap = lib.filterAttrs (key: _item: builtins.elem key sopsKeys) bwMap;

  sync-secrets = writeShellApplication {
    name = "sync-secrets";
    runtimeInputs = [
      bitwarden-cli
      jq
      sops
      git
    ];
    text = builtins.readFile ./sync-secrets.sh; # bash in its own file = shellcheck at build time
  };
in
{
  # The age key (/var/lib/sops-nix/key.txt) stays OUT of git: it is what you carry on a cutover.
  sops.defaultSopsFile = ../../../secrets/secrets.yaml;
  sops.age.keyFile = "/var/lib/sops-nix/key.txt";

  # The login password is the vault's first consumer: the hash never reaches git or the store.
  users.users.v1cferr.hashedPasswordFile = config.sops.secrets.v1cferr_password_hash.path;

  # Passwords come ONLY from here: with mutable users NixOS applies a hash at creation and never again.
  users.mutableUsers = false;

  # Root gets a password ONLY so the emergency shell opens (a locked root makes it exit and reboot).
  # Inert until `root_password_hash` exists in secrets.yaml; why: docs/notes/repo/secrets.md
  users.users.root.hashedPasswordFile = lib.mkIf (builtins.elem "root_password_hash" sopsKeys) config.sops.secrets.root_password_hash.path;

  # One sops.secrets.<name> per index entry, merged with the hand-declared ones.
  sops.secrets =
    (lib.mapAttrs (_key: _item: { }) syncedMap)
    // {
      v1cferr_password_hash.neededForUsers = true; # the password hash: it is needed early (the user)
      # OUT of Bitwarden: it is MULTILINE and `sops set` writes single-line JSON.
      rclone_gdrive_conf = {
        owner = "v1cferr";
        mode = "0400";
      };
      # It STAYS after the daily backup was retired on 24/09/2026: without it the frozen home
      # repo on the Seagate is encrypted garbage. User-readable because a FUSE mount is private
      # to whoever mounted it, and `sudo restic mount` yields a folder Dolphin cannot open.
      restic_password = {
        owner = "v1cferr";
        mode = "0400";
      };
    }
    # Conditional on the VAULT, not on the index: an owner and a mode only mean
    # something once the secret exists, and secrets.yaml is what decides that.
    // lib.optionalAttrs (builtins.elem "root_password_hash" sopsKeys) {
      root_password_hash.neededForUsers = true; # like the user's: read before the users exist
    }
    // lib.optionalAttrs (builtins.elem "ntfy_topic" sopsKeys) {
      ntfy_topic = {
        owner = "v1cferr";
        mode = "0400";
      };
    }
    // lib.optionalAttrs (builtins.elem "stitch_api_key" sopsKeys) {
      stitch_api_key = {
        owner = "v1cferr";
        mode = "0400";
      }; # user-readable: the `claude` launcher reads it to reach the Stitch MCP
    }
    // lib.optionalAttrs (builtins.elem "fai_gitlab_token" sopsKeys) {
      fai_gitlab_token = {
        owner = "v1cferr";
        mode = "0400";
      }; # user-readable: read_api only, for the glance band's CI page (glance-feed)
    }
    // lib.optionalAttrs (builtins.elem "gmail_app_password" sopsKeys) {
      gmail_app_password = {
        owner = "v1cferr";
        mode = "0400";
      }; # user-readable: `git send-email` runs as the user and reads it through a credential helper
    }
    // lib.optionalAttrs (builtins.elem "home_assistant_token" sopsKeys) {
      home_assistant_token = {
        owner = "v1cferr";
        mode = "0400";
      }; # user-readable: the home-automation repo's tooling calls the Home Assistant API as the user
    }
    // lib.optionalAttrs (builtins.elem "openrouter_api_key" sopsKeys) {
      openrouter_api_key = {
        owner = "v1cferr";
        mode = "0400";
      }; # user-readable: opencode reads it through `{file:}`, the claude wrapper for the OpenRouter MCP
    }
    // lib.optionalAttrs (builtins.elem "anthropic_api_key" sopsKeys) {
      anthropic_api_key = {
        owner = "v1cferr";
        mode = "0400";
      }; # user-readable: the context project reads it at run time; Hermes gets it through its env template
    }
    // lib.optionalAttrs (builtins.elem "context_mcp_token" sopsKeys) {
      context_mcp_token = {
        owner = "v1cferr";
        mode = "0400";
      }; # user-readable: the context-mcp-http user unit checks it; Hermes gets it through its env template
    }
    // lib.optionalAttrs (builtins.elem "google_search_api_key" sopsKeys) {
      google_search_api_key = { }; # root only: Hermes gets it through its env template
    }
    // lib.optionalAttrs (builtins.elem "hermes_webapp_password" sopsKeys) {
      hermes_webapp_password = { }; # root only: Hermes gets it through its env template
    }
    // lib.optionalAttrs (builtins.elem "openrouter_management_key" sopsKeys) {
      openrouter_management_key = {
        owner = "v1cferr";
        mode = "0400";
      }; # user-readable: scripts that manage OpenRouter (keys, credits, activity) read it at run time
    }
    // lib.optionalAttrs (builtins.elem "jira_api_token" sopsKeys) {
      jira_email = {
        owner = "v1cferr";
        mode = "0400";
      }; # user-readable: orca-settings hands it to Orca's own jira.connect, as the user
      jira_api_token = {
        owner = "v1cferr";
        mode = "0400";
      };
    }
    // lib.optionalAttrs (builtins.elem "curseforge_api_key" sopsKeys) {
      curseforge_api_key = {
        owner = "v1cferr";
        mode = "0400";
      }; # user-readable: wow-addons-bump runs as the user from `update`
    }
    // lib.optionalAttrs (builtins.elem "gitguardian_pat" sopsKeys) {
      gitguardian_pat = {
        owner = "v1cferr";
        mode = "0400";
      }; # user-readable: the claude wrapper's gitguardian-mcp launcher runs as the user
    }
    // lib.optionalAttrs (builtins.elem "vault_password" sopsKeys) {
      vault_password = {
        owner = "v1cferr";
        mode = "0400";
      }; # user-readable: the app vault's pam_exec check runs inside the user's Quickshell
    }
    // lib.optionalAttrs (builtins.elem "android_iac_local" sopsKeys) {
      android_iac_local = {
        owner = "v1cferr";
        mode = "0400";
      }; # user-readable: android-iac's overlay, the phone's apps; sealed by android-iac-seal, not Bitwarden
    };

  # The Vicinae GitHub extension's token, as a settings override the --user server merges at start
  # (modules/home/desktop/vicinae). Inert until the index and the vault both hold the key.
  sops.templates =
    lib.optionalAttrs (config.sops.secrets ? vicinae_github_token) {
      "vicinae-github.json" = {
        owner = "v1cferr";
        mode = "0400";
        # The same token for both: the GitHub extension and the local Repositories one.
        content = builtins.toJSON {
          providers = {
            "@knoopx/github".preferences.personalAccessToken = config.sops.placeholder.vicinae_github_token;
            "@v1cferr/repositories".preferences.githubToken = config.sops.placeholder.vicinae_github_token;
          };
        };
      };
    }
    # rbw's config, for Vicinae's Bitwarden extension: only the email is private, and the repo is
    # public. Linked from ~/.config/rbw by modules/home/desktop/vicinae/bitwarden.nix.
    // lib.optionalAttrs (config.sops.secrets ? rbw_email) {
      "rbw-config.json" = {
        owner = "v1cferr";
        mode = "0400";
        content = builtins.toJSON {
          email = config.sops.placeholder.rbw_email;
          lock_timeout = 3600; # an hour idle, then the agent forgets the keys
          pinentry = lib.getExe pinentry-qt;
        };
      };
    };

  environment.systemPackages = [ sync-secrets ];
}
