# LOCK SCREEN plus IDLE: the QML lock (Quickshell, quickshell/lock.qml), hyprlock as its fallback,
# and hypridle twice. The design, the lessons NOT to undo and the rollback: docs/notes/desktop/lockscreen.md
{
  config,
  lib,
  pkgs,
  osConfig,
  inputs,
  ...
}:

let
  # Rule 19: everything this module reaches for, named once. deadnix fails the build on an
  # entry that stops being used, so the list cannot rot into a lie (rule 16).
  inherit (pkgs)
    bash
    coreutils
    findutils
    gnugrep
    hypridle
    hyprlock
    jq
    notify
    procps
    qt6
    systemd
    writeShellApplication
    writeText
    ;
  hyprland = osConfig.programs.hyprland.package; # hyprctl from the RUNNING compositor
  hasFingerprint = osConfig.security.pam.services ? quickshell-fprint;
  qsPkg = inputs.quickshell.packages.${pkgs.stdenv.hostPlatform.system}.default;

  # Colors from my.theme (palette.nix), for the fallback hyprlock.
  p = config.my.theme.palette;

  # The art, as STATE and not config (rule 6). With Skwd-wall (the desk) it is the desktop's own
  # looping clip; elsewhere my stills, `wide/` for the main monitor and `tall/` for the standing one.
  wallDir = "${config.home.homeDirectory}/Pictures/lockscreen";
  skwd = config.my.wallpaper.skwd;
  live = skwd != null;
  # What "idle" starts: the Eco hold itself, or the mark it hangs from (modules/nixos/hardware/power.nix).
  idleUnit = if osConfig.my.power.balancedOnBattery then "power-idle" else "power-idle-eco";
  animated = config.my.wallpaper.animated;
  qtMedia = "${qt6.qtmultimedia}/lib/qt-6"; # the Video element and its FFmpeg (VA-API) backend

  # The Quickshell tree as a STORE snapshot: the lock never hot-reloads from the repo mid-lock, and
  # a change to it takes a rebuild. The live shell keeps the mutable link (quickshell.nix).
  qsTree = builtins.path {
    path = ../quickshell;
    name = "quickshell-tree";
  };

  # The lock on the SESSION's compositor, even when the manager's WAYLAND_DISPLAY went stale
  # (every idle lock failed that way on 18/10/2026), falling back to hyprlock when it cannot lock.
  lockLaunch = writeShellApplication {
    name = "lockscreen-launch";
    runtimeInputs = [
      hyprland
      hyprlock
      jq
      coreutils
      qsPkg
      # What the QML lock's own commands use: the pools, /proc, the Caps Lock LED, the weather cache.
      bash
      findutils
      gnugrep
      config.my.glance.feed
    ]
    ++ lib.optional live skwd; # skwd-helm: which clip the desktop plays on each monitor
    runtimeEnv = {
      LOCK_QML = "${qsTree}/lock.qml";
      LOCK_PAM_CONFIG = "quickshell-lock"; # modules/nixos/desktop/desktop.nix
      # A finger beside the password, where the host has a reader (modules/nixos/hardware/fingerprint-validity.nix).
      LOCK_FPRINT_PAM = lib.optionalString hasFingerprint "quickshell-fprint";
      LOCK_POOL_PRIMARY = if live then animated else config.my.lockscreen.pools.primary;
      LOCK_POOL_SECONDARY = if live then animated else config.my.lockscreen.pools.secondary;
      # The quotes are CONTENT in the repo (curated, sourced); what was shown is STATE.
      LOCK_QUOTES = builtins.path {
        path = ./quotes.json;
        name = "lockscreen-quotes.json";
      };
      LOCK_STATE = "${config.xdg.stateHome}/lockscreen";
      # The ASUS signature and logo: who I am from git's identity and the account, the logo as state.
      LOCK_NAME = config.programs.git.settings.user.name;
      LOCK_USER = config.home.username;
      LOCK_LOGO = config.my.lockscreen.logo;
    }
    // lib.optionalAttrs live {
      LOCK_POOL_MATCH_PRIMARY = "*/landscape/*";
      LOCK_POOL_MATCH_SECONDARY = "*/portrait/*";
      LOCK_OUTPUT_PRIMARY = osConfig.my.monitors.primary;
      LOCK_OUTPUT_SECONDARY = osConfig.my.monitors.secondary;
      QML_IMPORT_PATH = "${qtMedia}/qml"; # Qt 6.12.1, Quickshell's own (checked 17/12/2026)
      QT_PLUGIN_PATH = "${qtMedia}/plugins";
    };
    text = builtins.readFile ./scripts/lock-launch.sh;
  };

  # The idle lock, held back ONLY by fullscreen video and never past a cap; audio no longer
  # holds it. It WAITS instead of skipping, since hypridle fires each timeout ONCE. See the notes.
  idleGate = writeShellApplication {
    name = "lockscreen-idle-gate";
    runtimeInputs = [
      hyprland
      jq
      systemd # busctl and systemctl
      coreutils
      gnugrep
    ];
    runtimeEnv = {
      LOCKGATE_MAX_HOLD = toString (3 * 3600); # 3 h: a long film, never a looping video forever
      LOCKGATE_POLL = "30";
    };
    text = builtins.readFile ./scripts/idle-gate.sh;
  };

  # Binaries at absolute paths, so nothing depends on the PATH (rule 7).
  pidof = "${procps}/bin/pidof"; # the unit's ExecCondition: no second lock beside a TTY rescue
  systemctlBin = "${systemd}/bin/systemctl";
  lockNow = "${systemctlBin} --user start lockscreen.service";

  # Screen off and back on, Hyprland 0.57's Lua dispatcher (hyprctl dispatch takes Lua since 0.55).
  dpms = action: "${hyprland}/bin/hyprctl dispatch 'hl.dsp.dpms({ action = \"${action}\" })'";

  # The half of hypridle no toggle may stop: a Lock signal (the lid on AC) and a suspend both lock.
  # No listener in it, which hypridle only reports ("No rules configured").
  onRequestConf = writeText "lockscreen-on-request.conf" (
    lib.hm.generators.toHyprconf {
      attrs.general = {
        # It delegates to the unit below; `start` is idempotent, so never a second lock.
        lock_cmd = lockNow;
        before_sleep_cmd = lockNow;
        # 3 = hold the suspend until the compositor says it is LOCKED. The default lets go as soon as
        # the command is spawned, because it only recognizes a `hyprlock` by name.
        inhibit_sleep = 3;
        ignore_dbus_inhibit = true; # it has no idle to inhibit, so it does not claim the ScreenSaver name
      }
      // lib.optionalAttrs (config.my.lockscreen.screenOffAfter != null) {
        after_sleep_cmd = dpms "enable"; # a resume with the screen off from before the lid
      };
    }
  );

  # hyprlock colors: "rgba(rrggbbaa)" from a palette key and an alpha byte.
  c = key: a: "rgba(${p.${key}}${a})";
in
{
  options.my.lockscreen.logo = lib.mkOption {
    type = lib.types.str;
    default = "${config.home.homeDirectory}/.dropbox-hm/Dropbox/Obsidian/v1cferr/40-49_Life/46_Personal_Brand/46.01-Logo/As Profile Pic/SVG/1018x1018.svg";
    description = "My logo's SVG, as STATE: the lock's signature draws it at lock time, never copied into git. Missing means no logo, never no lock.";
  };
  options.my.lockscreen.pools = {
    primary = lib.mkOption {
      type = lib.types.str;
      default = "${wallDir}/wide";
      description = "The main panel's stills when Skwd-wall is off: directories, colon-separated.";
    };
    secondary = lib.mkOption {
      type = lib.types.str;
      default = "${wallDir}/tall";
      description = "The other panel's stills when Skwd-wall is off: directories, colon-separated.";
    };
  };
  options.my.lockscreen.atLogin = lib.mkOption {
    type = lib.types.bool;
    default = true;
    description = "Lock as the session starts. The desk's autologin needs it; a host whose greeter already asked for the password turns it off.";
  };
  options.my.lockscreen.screenOffAfter = lib.mkOption {
    type = lib.types.nullOr lib.types.ints.positive;
    default = null;
    description = "Seconds of idle after which a LOCKED session turns its screens off; null keeps them on (the desk: Sunshine captures them).";
  };

  config = {
    # The opt-out mark that hypr/lua/autostart.lua reads: a missing mark still locks.
    xdg.configFile."lockscreen/no-lock-at-login" = lib.mkIf (!config.my.lockscreen.atLogin) {
      text = "";
    };

    # `session-lock`: THE lock command, whatever asks for it (SUPER+L, the power menu, Vicinae).
    # The unit first, then the LockedHint: `loginctl lock-session` alone only EMITS the signal.
    home.packages = [
      (writeShellApplication {
        name = "session-lock";
        runtimeInputs = [ systemd ];
        text = "systemctl --user start lockscreen.service; loginctl lock-session";
      })
    ];

    # hyprlock: ONLY the fallback, plain on purpose (no labels, no images, nothing to fail): the
    # palette, the time and the field on every output, so it unlocks even with a monitor gone.
    programs.hyprlock = {
      enable = true;
      settings = {
        general.hide_cursor = true;
        # The reader too, over fprintd's D-Bus (open-fprintd answers it), where the host has one.
        auth."fingerprint:enabled" = hasFingerprint;
        animations.enabled = false;
        background = [
          {
            monitor = "";
            color = c "bg" "ff";
          }
        ];
        label = [
          {
            monitor = "";
            text = "$TIME";
            color = c "text" "ff";
            font_size = 96;
            font_family = "Geist Light";
            position = "0, 140";
            halign = "center";
            valign = "center";
          }
        ];
        input-field = {
          monitor = "";
          size = "420, 60";
          outline_thickness = 1;
          rounding = config.my.theme.rounding;
          inner_color = c "surface" "ff";
          outer_color = c "border" "ff";
          check_color = c "accent" "ff";
          fail_color = c "red" "ff";
          capslock_color = c "yellow" "ff";
          font_color = c "text" "ff";
          font_family = "Geist";
          placeholder_text = "senha";
          fail_text = "$PAMFAIL";
          fade_on_empty = false;
          position = "0, -60";
          halign = "center";
          valign = "center";
        };
      };
    };

    # The lock as its OWN UNIT, because locking is a SECURITY function and cannot be hostage to an
    # idle daemon anything can stop. The 6h outage and the remote lockout: the notes.
    systemd.user.services.lockscreen = {
      Unit = {
        Description = "Lock screen (Quickshell, hyprlock as the fallback)";
        # With no graphical session there is nothing to lock, and the lock dies with it.
        PartOf = [ "graphical-session.target" ];
        After = [ "graphical-session.target" ];
        # A lock that fails is a screen left OPEN: say so on the phone, since nobody is at the desk.
        OnFailure = [ "lockscreen-lock-failed.service" ];
      };
      Service = {
        Type = "simple"; # it runs while the screen is locked and exits on unlock
        # A hyprlock started by hand from a TTY (the rescue) owns the screen: never a second lock.
        # ExecCondition and not ExecStartPre: failing here SKIPS silently instead of marking failed.
        ExecCondition = "${bash}/bin/bash -c '! ${pidof} hyprlock'";
        # The app vault (hypr/lua/vault.lua) hides every sensitive app first; "-" so a miss never
        # keeps the screen from locking.
        ExecStartPre = "-${hyprland}/bin/hyprctl eval 'vault.lock_all()'";
        ExecStart = lib.getExe lockLaunch;
      };
      # NO Install/wantedBy ON PURPOSE: what locks is the click, the idle or the boot's own line.
    };

    # The alarm for a failed lock: urgent on the phone (ntfy), with where to look.
    systemd.user.services.lockscreen-lock-failed = {
      Unit.Description = "Pushes an alarm when the lock screen fails to start or crashes";
      Service = {
        Type = "oneshot";
        ExecStart = "${lib.getExe notify} -p urgent -T lock \"Lock screen FAILED on %H\" \"lockscreen.service failed; the screen may be UNLOCKED. journalctl --user -u lockscreen\"";
      };
    };

    # The idle lock deferred by fullscreen video. A unit of its own because it has to OUTLIVE the
    # `on-timeout` that fired it, sometimes by a whole movie, and rule 15 wants one declared owner.
    systemd.user.services.lockscreen-idle-lock = {
      Unit = {
        Description = "Locks on idle, holding it back while fullscreen video plays";
        # A PENDING lock belongs to the daemon that scheduled it: the Sunshine guard stops hypridle
        # so the stream does not lock, and this has to die with it.
        PartOf = [ "hypridle.service" ];
        After = [ "hypridle.service" ];
      };
      Service = {
        Type = "simple"; # it stays alive while a video plays and exits right after locking
        ExecStart = lib.getExe idleGate;
      };
      # NO Install: hypridle's listener is the only trigger, the same as the lock above.
    };

    # Always up, whatever the Idle tile or the Sunshine guard did to hypridle.service.
    systemd.user.services.lockscreen-on-request = {
      Unit = {
        Description = "Locks on logind's Lock signal and before a suspend";
        ConditionEnvironment = "WAYLAND_DISPLAY";
        PartOf = [ "graphical-session.target" ];
        After = [ "graphical-session.target" ];
      };
      Service = {
        ExecStart = "${lib.getExe hypridle} -c ${onRequestConf}";
        Restart = "always";
        RestartSec = 5;
      };
      Install.WantedBy = [ "graphical-session.target" ];
    };

    # The bar's Idle tile turns hypridle off with this mark, so neither a rebuild nor a boot brings
    # it back behind my back. %S is ~/.local/state.
    systemd.user.services.hypridle.Unit.ConditionPathExists = "!%S/hypridle-off";

    # INACTIVITY only: after 5 min it locks (not under fullscreen video) and holds Eco. dpms-off only
    # where the host asks (screenOffAfter): on the desk it broke moon/Sunshine (see the notes).
    services.hypridle = {
      enable = true;
      settings = {
        general = {
          # Kept true: the gate below is the SINGLE decision point, so no app can hold an inhibit
          # forever and disable locking in silence.
          ignore_dbus_inhibit = true;
          inhibit_sleep = 0; # the suspend is lockscreen-on-request's
        };
        listener = [
          # 5 min: lock THROUGH the gate.
          {
            timeout = 300;
            on-timeout = "${systemctlBin} --user start lockscreen-idle-lock.service";
            # Back at the keyboard cancels a lock that was still waiting for the video to end.
            on-resume = "${systemctlBin} --user stop lockscreen-idle-lock.service";
          }
          # 5 min away: the automatic Eco hold (modules/nixos/hardware/power.nix), skipped under a game.
          {
            timeout = 300;
            on-timeout = "${systemctlBin} --user start ${idleUnit}.service";
            on-resume = "${systemctlBin} --user stop ${idleUnit}.service";
          }
        ]
        # Screen off only when LOCKED: a fullscreen video that held the lock back keeps its screen.
        ++ lib.optional (config.my.lockscreen.screenOffAfter != null) {
          timeout = config.my.lockscreen.screenOffAfter;
          on-timeout = "${systemctlBin} --user is-active --quiet lockscreen.service && ${dpms "disable"}";
          on-resume = dpms "enable";
        };
      };
    };
  };
}
