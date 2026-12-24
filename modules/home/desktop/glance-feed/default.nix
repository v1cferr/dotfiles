# GLANCE-FEED: the desktop's network data (weather, INMET, CI, Claude usage) fetched only when it can have changed,
# into one SQLite cache the bar, the glance band and the lock screen READ. docs/notes/desktop/glance-feed.md
{
  config,
  lib,
  pkgs,
  ...
}:

let
  # Rule 19: everything this module reaches for, named once.
  inherit (pkgs)
    coreutils
    curl
    findutils
    gawk
    gnugrep
    jq
    notify
    openssh
    sqlite
    systemd
    util-linux
    writeShellApplication
    ;

  feed = writeShellApplication {
    name = "glance-feed";
    runtimeInputs = [
      config.programs.gh.package # the CI source authenticates with gh's own login
      sqlite
      curl
      jq
      coreutils
      gnugrep
      gawk
      findutils # the disk source counts the btrbk snapshots
      openssh # the network source asks the router over the LAN
      systemd # journalctl: the attacks on the exposed ports
      notify # the threats source's pushes to the phone (pkgs/notify, ntfy)
      util-linux # flock: one Claude token renewal at a time
    ];
    # The place and the source of truth are my.weather's (weather.nix), never repeated here.
    runtimeEnv = {
      GLANCE_PLACE = config.my.weather.place;
      GLANCE_LAT = config.my.weather.latitude;
      GLANCE_LON = config.my.weather.longitude;
      GLANCE_MODEL = config.my.weather.model;
      GLANCE_IBGE = config.my.weather.ibge;
      GLANCE_SCHEMA = "${./schema.sql}"; # interpolated: a bare path is a string with no store reference, and GC deletes it
      # The CI source: the FAI GitLab (VPN only) and the pipeline hook's copy (ci-webhook.nix).
      GLANCE_GITLAB_URL = "https://git.sup.fai.ufscar.br";
      GLANCE_GITLAB_TOKEN_FILE = "/run/secrets/fai_gitlab_token";
      GLANCE_WEBHOOK_DIR = "/var/lib/ci-webhook/gitlab";
      # The network source: names and what counts as KNOWN come from the router's mirror (one owner).
      GLANCE_ROUTER_UCI = "${../../../../hosts/cudy-wr3000/uci}";
      # The threats source: the router's syslog as router-log.nix keeps it (readable by wheel).
      GLANCE_ROUTER_LOG = "/var/log/router/router.log";
      # The claude_usage source: the FAI account's OAuth token, where claude-code.nix keeps it.
      GLANCE_CLAUDE_CREDENTIALS = "${config.my.claude.configDirs.fai}/.credentials.json";
      # The disk source: every path and threshold is my.disk's (disk-hygiene / disk-insight).
      GLANCE_DISK_ROOT = config.my.disk.filesystem;
      GLANCE_DISK_GAMES = config.my.games.root;
      GLANCE_DISK_TREND = config.my.disk.trendFile;
      GLANCE_DISK_WATCH = lib.concatStringsSep "\n" config.my.disk.watchPaths;
      GLANCE_DISK_GROWTH = "${../../services/scripts/disk-growth.awk}";
    };
    text = builtins.readFile ./scripts/feed.sh;
  };

  # `weather-place "City, UF"`: the weather of where I am, without a rebuild. docs/notes/desktop/weather.md
  weatherPlace = writeShellApplication {
    name = "weather-place";
    text = ''exec ${feed}/bin/glance-feed place "$@"'';
  };
in
{
  # Other modules read the cache through this (the lock screen's weather label), never a path.
  options.my.glance.feed = lib.mkOption {
    type = lib.types.package;
    readOnly = true;
    default = feed;
    description = "The glance-feed package; `glance-feed read <name>` prints a cached document.";
  };

  config.home.packages = [
    feed # `glance-feed read <name>` is how the UI reads
    weatherPlace
  ];

  config.systemd.user.services.glance-feed = {
    Unit.Description = "Refreshes the glance cache (weather, INMET, CI) when a source can have changed";
    Service = {
      Type = "oneshot";
      ExecStart = "${feed}/bin/glance-feed";
      Nice = 10;
    };
  };
  # Every minute it only ASKS each source whether it is due; almost every run touches no network.
  config.systemd.user.timers.glance-feed = {
    Unit.Description = "Runs glance-feed every minute; each source keeps its own cadence";
    Timer = {
      OnStartupSec = "15s"; # the first fill right after login; the UI paints from the cache meanwhile
      OnUnitActiveSec = "1min";
      AccuracySec = "10s";
    };
    Install.WantedBy = [ "timers.target" ];
  };
}
