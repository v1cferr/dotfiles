# ZEN: the browser plus a LAUNCH GUARD. A screen left locked past the grace closes it, and the next
# launch asks for Zen's OWN primary password. What it does NOT protect: docs/notes/apps/zen.md
{
  config,
  lib,
  pkgs,
  inputs,
  osConfig,
  ...
}:

let
  # Rule 19: everything this module reaches for, named once. deadnix fails the build on an
  # entry that stops being used, so the list cannot rot into a lie (rule 16).
  inherit (pkgs)
    coreutils
    findutils
    gawk
    gnugrep
    makeWrapper
    nssTools
    procps
    symlinkJoin
    wrapFirefox
    writeShellApplication
    zenity
    ;

  # Extension ID -> AMO slug. Policy installs the signed AMO build and AMO keeps it current; dropping
  # a line does NOT uninstall it (docs/notes/apps/zen.md). Spellcheck needs none: DICPATH serves it.
  extensions = {
    "uBlock0@raymondhill.net" = "ublock-origin";
    "{446900e4-71c2-419f-a6a7-df9c091e268b}" = "bitwarden-password-manager";
    "addon@darkreader.org" = "darkreader";
    "{036a55b4-5e72-4d05-a06c-cba2dfcc134a}" = "traduzir-paginas-web";
    "simple-translate@sienori" = "simple-translate";
    "Librezam@Librezam" = "librezam";
    "wappalyzer@crunchlabz.com" = "wappalyzer";
    # Vicinae's tab search (docs/notes/desktop/vicinae.md).
    "firefox@vicinae.com" = "vicinae";
  };

  # The policy pins session restore in the package itself: prefs.js and Settings cannot drop the
  # tabs on a cold start (an update, a logout, the guard below). It goes on the UNWRAPPED build and
  # is wrapped again, as the flake's own HM module does: Gecko reads the policies.json next to
  # /proc/self/exe, so `default.override { extraPolicies }` lands in a file nobody loads (measured).
  zen = import "${inputs.zen-browser}/wrap-zen.nix" wrapFirefox (
    inputs.zen-browser.packages.${pkgs.stdenv.hostPlatform.system}.beta-unwrapped.override
      {
        extraPolicies = {
          Homepage = {
            StartPage = "previous-session";
            Locked = true;
          };
          # Spellcheck in every SSOT language (docs/notes/desktop/spellcheck.md); the .dic files come from DICPATH.
          Preferences = {
            "spellchecker.dictionary" = {
              Value = lib.concatStringsSep "," osConfig.my.spellcheck.languages;
              Status = "default";
            };
          }
          // lib.optionalAttrs (!config.my.zen.av1) {
            "media.av1.enabled" = {
              Value = false;
              Status = "locked";
            };
          };
          # normal_installed: can be disabled in about:addons, not removed.
          ExtensionSettings = lib.mapAttrs (_: slug: {
            installation_mode = "normal_installed";
            install_url = "https://addons.mozilla.org/firefox/downloads/latest/${slug}/latest.xpi";
          }) extensions;
        };
      }
  ) { icon = "zen-browser"; };

  # State and NOT /run: a reboot cannot be the way around the prompt.
  armedFlag = "${config.xdg.stateHome}/zen-guard/armed";

  # The guard is ONE script with two verbs, so the profile lookup and the NSS check cannot drift
  # between the arming side and the prompting side (rule 11).
  guard = writeShellApplication {
    name = "zen-guard";
    runtimeInputs = [
      coreutils
      findutils
      gawk
      gnugrep
      nssTools
      procps
      zenity
    ];
    text = ''
      flag=${lib.escapeShellArg armedFlag}

      # profiles.ini marks the default with `Default=1`; the first Path= is the fallback.
      profile_dir() {
        rel=$(awk '
          /^\[/        { p = ""; d = 0 }
          /^Path=/     { p = substr($0, 6); if (first == "") first = p }
          /^Default=1/ { d = 1 }
          d && p != "" { print p; found = 1; exit }
          END          { if (!found && first != "") print first }
        ' "$HOME/.zen/profiles.ini" 2>/dev/null)
        [ -n "$rel" ] || return 1
        printf '%s\n' "$HOME/.zen/$rel"
      }

      # 0 ONLY when NSS really authenticated: a broken db or a missing certutil is a REFUSAL and
      # never a free pass. With no primary password NSS takes whatever it is handed, which is the probe.
      nss_accepts() {
        out=$(printf '%s\n' "$2" | certutil -K -d "sql:$1" -f /dev/stdin 2>&1 || true)
        case "$out" in
        *SEC_ERROR_BAD_PASSWORD*) return 1 ;;
        *"Checking token"*) return 0 ;;
        *) return 1 ;;
        esac
      }

      # Confirmed through /proc/<pid>/exe and not by the cmdline alone: `pgrep -f` also matches a
      # shell that merely MENTIONS the pattern, and this list is about to be killed.
      zen_pids() {
        for pid in $(pgrep -f -- --class=zen-beta || true); do
          case "$(readlink -f "/proc/$pid/exe" 2>/dev/null || true)" in
          */lib/zen-bin-*/zen) printf '%s\n' "$pid" ;;
          esac
        done
      }

      case "''${1:-}" in
      profile)
        # The lookup's only owner, so the theme's activation reads the same profile (rule 11).
        profile_dir
        ;;
      arm)
        profile=$(profile_dir) || {
          echo "<4>zen-guard: no Zen profile under ~/.zen, staying DISARMED"
          exit 0
        }
        # The refusal is LOUD and leaves Zen alone: a guard that cannot check is not a guard.
        # Session restore needs no check: the package's policy enforces it.
        if nss_accepts "$profile" "probe-$$-$RANDOM"; then
          echo "<4>zen-guard: this Zen profile has NO primary password, so the prompt would take any answer. DISARMED"
          exit 0
        fi
        mkdir -p "$(dirname "$flag")"
        : > "$flag"
        # SIGTERM is Firefox's clean quit (it writes sessionstore); KILL is only for a hang.
        zen_pids | xargs -r kill -TERM || true
        for _ in {1..40}; do
          if [ -z "$(zen_pids)" ]; then exit 0; fi
          sleep 0.25
        done
        zen_pids | xargs -r kill -KILL || true
        ;;
      check)
        [ -e "$flag" ] || exit 0
        profile=$(profile_dir) || {
          zenity --error --title "Zen" --text "Zen guard: no profile under ~/.zen." || true
          exit 1
        }
        prompt="Zen's primary password"
        for _ in 1 2 3; do
          # Cancel, Esc or a closed window all exit non-zero, and that keeps Zen closed.
          pass=$(zenity --password --title "$prompt" < /dev/null) || exit 1
          [ -n "$pass" ] || exit 1
          if nss_accepts "$profile" "$pass"; then
            rm -f "$flag"
            exit 0
          fi
          prompt="Wrong password: Zen's primary password"
        done
        exit 1
        ;;
      *)
        echo "usage: zen-guard arm|check|profile" >&2
        exit 2
        ;;
      esac
    '';
  };

  # The desktop entry's `Exec=zen-beta` is PATH-relative, so wrapping the binary covers the launcher,
  # xdg-open, $BROWSER and Dropbox's relink in one place.
  guarded = symlinkJoin {
    name = "zen-beta-guarded";
    paths = [ zen ];
    nativeBuildInputs = [ makeWrapper ];
    postBuild = ''
      wrapProgram $out/bin/zen-beta --run '${lib.getExe guard} check || exit 1'
    '';
  };
in
{
  imports = [ ./zen/theme.nix ];

  options.my.zen = {
    guard = lib.mkOption {
      type = lib.types.package;
      default = guard;
      readOnly = true;
      description = "The guard script; `zen-guard profile` prints the default profile's directory.";
    };
    package = lib.mkOption {
      type = lib.types.package;
      default = guarded;
      readOnly = true;
      description = "The session's browser, already behind the guard. Consumers read THIS (rule 11).";
    };
    av1 = lib.mkOption {
      type = lib.types.bool;
      default = true;
      description = "Whether sites may send AV1 video. Off where the GPU cannot decode it, or the CPU does (docs/notes/apps/zen.md).";
    };
    grace = lib.mkOption {
      type = lib.types.str;
      default = "3min";
      description = "How long the screen stays locked before the guard closes Zen (a systemd time span).";
    };
  };

  config = {
    home.packages = [ config.my.zen.package ];

    # It arms FIRST and closes after: a Zen that is down but unguarded is an open door.
    systemd.user.services.zen-guard = {
      Unit.Description = "Arms the Zen launch guard and closes the browser";
      Service = {
        Type = "oneshot";
        ExecStart = "${lib.getExe guard} arm";
      };
      # NO Install: the timer below is the only trigger.
    };

    # The coupling lives HERE and not in lockscreen.nix: the lock does not need to know about a
    # browser, and `Wants` is weak, so a broken guard can never hold the screen unlocked.
    systemd.user.timers.zen-guard = {
      Unit = {
        Description = "Closes Zen once the screen has stayed locked";
        # BindsTo and NOT PartOf: the lock EXITS on unlock, and PartOf only propagates an explicit
        # stop, so the countdown would survive the unlock and kill Zen in my hands (measured).
        BindsTo = [ "lockscreen.service" ];
        After = [ "lockscreen.service" ];
      };
      Timer = {
        OnActiveSec = config.my.zen.grace;
        AccuracySec = "10s";
      };
      Install.WantedBy = [ "lockscreen.service" ];
    };
  };
}
