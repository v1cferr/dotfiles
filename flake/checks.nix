# THE QUALITY GATE: the pre-commit hooks, the repo audit and the packages build, defined ONCE for
# three consumers (flake check, the hook, the CI). Why each hook: docs/notes/repo/flake.md
{
  self,
  inputs,
  system,
}:

let
  inherit (inputs) nixpkgs;
in
# It used to be two parallel definitions of the same rule, which is rule 14's silent drift.
{
  pre-commit = inputs.git-hooks.lib.${system}.run {
    src = ../.;
    hooks = {
      # `nixfmt` and NOT `nixfmt-rfc-style`: that distinction EXPIRED on 18/08/2026. Both hooks
      # now resolve to the same nixfmt-1.4.0 and entry; only the old alias warns on eval.
      nixfmt.enable = true;
      # statix reads the repo's policy from .config/, where every tool config lives (decision 0009).
      statix = {
        enable = true;
        settings.config = ".config/statix.toml";
      };
      deadnix.enable = true;
      # It covers hosts/cudy-wr3000/owfetch.sh, which runs in ash on OpenWrt with no derivation
      # around it: otherwise the one .sh running on SOMEONE ELSE'S machine would go unchecked.
      shellcheck.enable = true;
      # The ENTRY is overridden to read .config/markdownlint.jsonc, the same file the editor reads:
      # the hook's own `settings.configuration` would be a 2nd owner of the ruleset (rule 14).
      markdownlint = {
        enable = true;
        entry = "${
          nixpkgs.legacyPackages.${system}.markdownlint-cli
        }/bin/markdownlint --config .config/markdownlint.jsonc";
      };
      # It fails on a `secrets/*.yaml` that is NOT encrypted, the one accident rule 12 cannot
      # survive. `files` is NARROWED: the hook's default `^secrets` fails on the plain INDEX.
      pre-commit-hook-ensure-sops = {
        enable = true;
        files = "^secrets/.*\\.yaml$";
        # sops' own config lives beside the vault now: plain recipients, never a secret.
        excludes = [ "^secrets/\\.sops\\.yaml$" ];
      };
      # The workflow gets what the .nix tree already had: actionlint for the YAML and the
      # expressions, zizmor for the security audit. Both are scoped to .github/workflows.
      actionlint.enable = true;
      zizmor.enable = true;
      # A credential in the STAGED diff, the class that leaked the rpcd_token on 08/08. The
      # history half runs in the canary: docs/notes/repo/github-settings.md
      gitleaks =
        let
          inherit (nixpkgs.legacyPackages.${system}) gitleaks;
        in
        {
          enable = true;
          name = "gitleaks";
          package = gitleaks;
          entry = "${gitleaks}/bin/gitleaks git --pre-commit --staged --no-banner --redact --config .config/gitleaks.toml --gitleaks-ignore-path .config";
          language = "system";
          pass_filenames = false;
        };
      # The 8 Hyprland `.lua`, type-checked by the LSP itself, reading THE SAME .config/luarc.json
      # the editor reads: that file is plain JSON, so `fromJSON` can (markdownlint's cannot).
      lua-ls = {
        enable = true;
        settings.configuration = builtins.fromJSON (builtins.readFile ../.config/luarc.json);
      };
      # The 27 `.qml`: PARSE only. The rest of qmllint does not understand Quickshell's
      # types and produced 2267 findings, almost all false: docs/notes/desktop/quickshell.md
      qml-syntax = {
        enable = true;
        name = "qml-syntax";
        entry = "${self.packages.${system}.qml-syntax}/bin/qml-syntax";
        language = "system";
        files = "\\.qml$";
      };
      # The 14 `.json`/`.jsonc`/`.toml`. Nix parses two of them (`luarc.json` and the
      # secrets index) and fails at eval; the rest are read by a TOOL, which answers a
      # broken file by falling back to its defaults and saying nothing.
      data-syntax = {
        enable = true;
        name = "data-syntax";
        entry = "${self.packages.${system}.data-syntax}/bin/data-syntax";
        language = "system";
        files = "\\.(json|jsonc|toml)$";
      };
      # The loose .py that remain (rule 24). `check` with no --fix, since a linter that rewrites
      # Python is not a formatter; no cache, which a handful of files never earn back.
      ruff = {
        enable = true;
        entry = "${
          nixpkgs.legacyPackages.${system}.ruff
        }/bin/ruff check --no-cache --config .config/ruff.toml";
      };
      # EXTERNAL links, `.md` only. It needs NETWORK, so it can NEVER be part of the gate
      # (the build sandbox has none) and sits at the `manual` stage, run weekly by the CI.
      # Excluded: loopback (a local service's UI), the FAI's sup.fai.ufscar.br hosts (VPN only), and
      # the two gov sites that time out or serve a broken TLS chain to any checker (calendar note),
      # and gemini.google.com, an app behind a login that resets lychee's HTTP/2 (curl gets a 200,
      # three of three canary tries failed on 06/12/2026).
      lychee = {
        enable = true;
        stages = [ "manual" ];
        files = "\\.md$";
        settings.flags = "--max-concurrency 6 --no-progress --scheme https --scheme http --exclude-loopback --exclude sup.fai.ufscar.br --exclude planalto.gov.br --exclude saocarlos.sp.gov.br --exclude gemini.google.com";
      };
      # Rule 17's commit GRAMMAR, at the commit-msg stage. It is the only hook here that the
      # gate cannot run: `pre-commit run --all-files` has no message to look at.
      convco.enable = true;
      # Rule 17's three BANS, in the TREE: no em dash, no emoji, and a quoted literal is the
      # exception. pass_filenames = false because it audits the tree, like the three below.
      prose-style = {
        enable = true;
        name = "prose-style";
        entry = "${self.packages.${system}.prose-style}/bin/prose-style";
        language = "system";
        pass_filenames = false;
      };
      # The SAME script over the MESSAGE, where it also refuses a Co-Authored-By trailer.
      # pre-commit appends the message file, which is the argument the mode needs.
      prose-style-commit-msg = {
        enable = true;
        name = "prose-style (commit message)";
        entry = "${self.packages.${system}.prose-style}/bin/prose-style --commit-msg";
        language = "system";
        stages = [ "commit-msg" ];
      };
      # The three repo checkers run HERE too, not only in the gate: the whole reason
      # git-hooks.nix is an input is catching it before the commit instead of after the
      # push. pass_filenames = false because all three audit the TREE, not a file list.
      # The SITE's own validation, which is what keeps every page reachable (rule 20). At
      # the COMMIT since the Fumadocs migration: it stopped being a 7.12s build of the whole
      # site and became a read of docs/ plus one file, so the cheap unit is the right one.
      docs-site = {
        enable = true;
        name = "docs-site";
        entry = "${self.packages.${system}.docs-site-check}/bin/docs-site-check";
        language = "system";
        pass_filenames = false;
      };
      # The JS half of the lint, over the site's own TypeScript. The BINARY comes from
      # nixpkgs like every other linter here, so the lock pins it (rule 13); the rules live
      # in `tools/docs-site/.oxlintrc.json`, which is the file the editor reads too.
      oxlint = {
        enable = true;
        name = "oxlint";
        entry = "${nixpkgs.legacyPackages.${system}.oxlint}/bin/oxlint";
        language = "system";
        files = "^tools/docs-site/.*\\.(ts|tsx|mjs)$";
      };
      docs-links = {
        enable = true;
        name = "docs-links";
        entry = "${self.packages.${system}.docs-links}/bin/docs-links";
        language = "system";
        pass_filenames = false;
      };
      dead-config = {
        enable = true;
        name = "dead-config";
        entry = "${self.packages.${system}.dead-config}/bin/dead-config";
        language = "system";
        pass_filenames = false;
      };
      router-ssot = {
        enable = true;
        name = "router-ssot";
        entry = "${self.packages.${system}.router-ssot}/bin/router-ssot";
        language = "system";
        pass_filenames = false;
      };
      rules-index = {
        enable = true;
        name = "rules-index";
        entry = "${self.packages.${system}.rules-index}/bin/rules-index";
        language = "system";
        pass_filenames = false;
      };
    };
  };

  # Rule 16 says dead config leaves and a stale note is a bug, rule 2 made the pointer the ONLY
  # path from a module to its reasoning, and rule 11 says a value has ONE owner even when the
  # second copy lives on a device Nix cannot reach. All three were memory alone until here.
  repo-audit =
    nixpkgs.legacyPackages.${system}.runCommand "check-repo-audit"
      {
        nativeBuildInputs = [
          self.packages.${system}.docs-links
          self.packages.${system}.dead-config
          self.packages.${system}.router-ssot
          self.packages.${system}.rules-index
          nixpkgs.legacyPackages.${system}.git
        ];
      }
      ''
        cp -r ${../.} src && chmod -R +w src && cd src
        # The flake source has no .git, and both checkers walk `git ls-files` on purpose
        # (they should see what the repo SHIPS). A throwaway repo gives them that list.
        git init -q && git add -A
        docs-links
        dead-config
        router-ssot
        rules-index
        touch $out
      '';

  # The holiday registry: its schema rules, the computus and the 2026 audit against the acts.
  holiday-registry =
    nixpkgs.legacyPackages.${system}.runCommand "check-holiday-registry"
      { nativeBuildInputs = [ nixpkgs.legacyPackages.${system}.python3 ]; }
      ''
        cp -r ${../modules/home/desktop/calendar} cal && chmod -R +w cal && cd cal
        python3 -I scripts/registry.py validate registry
        python3 -I -m unittest discover -s scripts
        touch $out
      '';

  # The lock screen's shell logic against fixtures: the launcher (the session's compositor, the
  # fallback to hyprlock) and the idle gate. docs/notes/desktop/lockscreen.md#testing
  lockscreen =
    let
      pkgs = nixpkgs.legacyPackages.${system};
    in
    pkgs.runCommand "check-lockscreen"
      {
        nativeBuildInputs = [
          pkgs.bash
          pkgs.coreutils
          pkgs.jq
          pkgs.socat # a live Wayland socket, faked
        ];
      }
      ''
        bash -euo pipefail ${../modules/home/desktop/lockscreen/scripts}/test.sh
        touch $out
      '';

  # The t480s's "VPN is off" reminder on stubs: each case is the tunnel's states and what the
  # connectivity check answers, in order. Then the bubble it leaves, closed when the tunnel is up.
  # docs/notes/network/laptop-tunnel.md#the-reminder
  vpn-reminder =
    let
      pkgs = nixpkgs.legacyPackages.${system};
      # Takes the next line of a file, and logs that it was asked.
      stub =
        name: file:
        pkgs.writeShellScriptBin name ''
          echo ${name} >> log
          head -n 1 ${file}
          sed -i 1d ${file}
        '';
      reminder = pkgs.callPackage ../hosts/t480s/vpn-reminder.nix {
        unit = "stub";
        systemd = stub "systemctl" "states";
        curl = stub "curl" "answers";
        coreutils = pkgs.writeShellScriptBin "sleep" ''echo "sleep $1" >> log'';
        alert = pkgs.writeShellScriptBin "alert" ''echo "alert $*" >> log'';
      };
      # A server named :1.7 that gives ids from the file `next`; `gone` makes every close fail.
      bubble = pkgs.callPackage ../modules/nixos/core/alert-bubble.nix {
        libnotify = pkgs.writeShellScriptBin "notify-send" ''
          echo "send $*" >> log
          case " $* " in *" -p "*) cat next ;; esac
        '';
        systemd = pkgs.writeShellScriptBin "busctl" ''
          case "$*" in
            *GetNameOwner*) echo 's ":1.7"' ;;
            *) echo "close $4 ''${*: -1}" >> log; [ ! -e gone ] ;;
          esac
        '';
      };
    in
    pkgs.runCommand "check-vpn-reminder" { } ''
      # name, the tunnel's states, the HTTP codes, the expected log without the systemctl lines
      expect() {
        : > log
        printf '%s\n' $2 > states
        printf '%s\n' $3 > answers
        ${reminder}/bin/wg-off-reminder
        got=$(grep -v systemctl log | sed 's/^alert --single wg-off-reminder .*vpn on.*/alert/' | paste -sd,)
        [ "$got" = "$4" ] || { echo "FAIL $1: expected '$4', got '$got'"; exit 1; }
        echo "ok   $1"
      }
      expect "VPN on: no request, no reminder" "active" "204" "sleep 300"
      expect "VPN retrying by itself: the same" "activating" "204" "sleep 300"
      expect "VPN off, 204: reminds, then every 30 min" "inactive inactive inactive inactive active" "204 204" \
        "sleep 300,curl,alert,sleep 1800,curl,alert,sleep 1800"
      expect "behind a portal (302, 200): silent until the login" \
        "inactive inactive inactive inactive active" "302 200 204" \
        "sleep 300,curl,sleep 300,curl,sleep 300,curl,alert,sleep 1800"
      expect "no network (000): silent" "inactive active" "000" "sleep 300,curl,sleep 300"
      expect "VPN back during the request: silent" "inactive active active" "204" "sleep 300,curl,sleep 300"

      export XDG_RUNTIME_DIR=$PWD/run
      mkdir run
      # name, the expected log since the last one
      did() {
        got=$(sed 's/^send .*-a \([^ ]*\) .*/send \1/' log | paste -sd,)
        [ "$got" = "$2" ] || { echo "FAIL $1: expected '$2', got '$got'"; exit 1; }
        echo "ok   $1"
        : > log
      }
      show() { ${bubble}/bin/alert-bubble "$1" "$2" icon title body; }
      close() { ${bubble}/bin/alert-bubble close wg-off-reminder; }
      : > log
      close
      did "tunnel up, nothing on screen: nothing" ""
      echo 5 > next; show single wg-off-reminder
      did "the first reminder" "send wg-off-reminder"
      echo 8 > next; show single wg-off-reminder
      did "the repeat takes the first one's place" "close :1.7 5,send wg-off-reminder"
      show show backup
      did "another caller only shows, and marks nothing" "send backup"
      close
      did "tunnel up: closes the last one, on the server that showed it" "close :1.7 8"
      close
      did "tunnel up again: nothing" ""
      show single wg-off-reminder; : > log; touch gone; close
      did "that server is gone: no error" "close :1.7 8"
      [ -z "$(ls run)" ] || { echo "FAIL a mark was left behind"; exit 1; }
      touch $out
    '';

  # The MCP catalog the portal's clients were given, against the packaged server: a bump that renames
  # a tool fails here, before the switch. docs/notes/network/mcp-portal.md#the-contract
  mcp-contract =
    let
      inherit (self.nixosConfigurations.ex-b560m-v5) pkgs;
    in
    pkgs.runCommand "check-mcp-contract"
      {
        nativeBuildInputs = [
          pkgs.basic-memory
          pkgs.diffutils
          pkgs.mcp-portal
        ];
      }
      ''
        export HOME=$TMPDIR BASIC_MEMORY_CONFIG_DIR=$TMPDIR/bm BASIC_MEMORY_AUTO_UPDATE=false
        export FASTMCP_SHOW_SERVER_BANNER=false # the banner asks PyPI for a newer version
        export BASIC_MEMORY_PROJECT_ROOT=$TMPDIR/k BASIC_MEMORY_DEFAULT_PROJECT=personal
        export BASIC_MEMORY_PROJECTS='{"personal":{"path":"'$TMPDIR'/k/personal"}}'
        mkdir -p k/personal
        bm mcp --transport streamable-http --host 127.0.0.1 --port 8765 > server.log 2>&1 &
        for _ in $(seq 60); do
          mcp-portal snapshot 8765 > live.json 2> probe.log && break
          sleep 1
        done
        [ -s live.json ] || { cat server.log probe.log; exit 1; }
        diff -u ${../pkgs/mcp-portal/contracts/basic-memory-general.json} live.json || {
          echo "the catalog changed: docs/notes/network/mcp-portal.md#the-contract"
          exit 1
        }
        touch $out
      '';

  # The same for OpenCommerce's remote profile, as the host runs it. A database, empty, because two of
  # its tools exist only with one.
  mcp-contract-opencommerce =
    let
      inherit (self.nixosConfigurations.ex-b560m-v5) config pkgs;
      gateway = config.services.opencommerce-gateway-remote.package;
    in
    pkgs.runCommand "check-mcp-contract-opencommerce"
      {
        nativeBuildInputs = [
          config.services.postgresql.package
          gateway
          pkgs.diffutils
          pkgs.mcp-portal
        ];
      }
      ''
        initdb -D pg -U check --locale=C > initdb.log
        pg_ctl -D pg -w -o "-k $TMPDIR -c listen_addresses=" -l pg.log start
        export OCG_REMOTE_CLIENTS_FILE=$TMPDIR/clients OCG_EGRESS_ALLOWED_DOMAINS=store.example
        export OCG_DATABASE_URL="postgres:///postgres?host=$TMPDIR&user=check"
        gateway remote add check -token-file token
        gateway remote > server.log 2>&1 &
        for _ in $(seq 60); do
          mcp-portal snapshot 8081 token > live.json 2> probe.log && break
          sleep 1
        done
        [ -s live.json ] || { cat server.log probe.log pg.log; exit 1; }
        diff -u ${../pkgs/mcp-portal/contracts/opencommerce.json} live.json || {
          echo "the catalog changed: docs/notes/network/mcp-portal.md#the-contract"
          exit 1
        }
        touch $out
      '';

  # Quickshell's pure logic (the lock's quotes and ink, the energy and system math), run headless by
  # Qt's own test runner: the files under test import only QtQml. docs/notes/desktop/lockscreen.md#testing
  quickshell-logic =
    let
      pkgs = nixpkgs.legacyPackages.${system};
    in
    pkgs.runCommand "check-quickshell-logic"
      {
        nativeBuildInputs = [ pkgs.qt6.qtdeclarative ];
        QML_IMPORT_PATH = "${pkgs.qt6.qtdeclarative}/lib/qt-6/qml"; # QtTest and QtQml, outside a Qt wrapper
        FONTCONFIG_FILE = pkgs.makeFontsConf { fontDirectories = [ ]; }; # no fonts needed, only quiet
        QT_QPA_PLATFORM = "offscreen";
        LC_ALL = "C.UTF-8";
      }
      ''
        export XDG_CACHE_HOME=$TMPDIR
        cp -r ${../modules/home/desktop/quickshell} qs && chmod -R +w qs
        qmltestrunner -input qs/tests
        touch $out
      '';

  # It BUILDS what the repo packages, which `nix flake check` does NOT: it only EVALUATES a host.
  # What is fragile here is packaging, and that breaks at build. The pointer urls are out: the notes.
  packages = nixpkgs.legacyPackages.${system}.linkFarm "checks-repo-packages" (
    nixpkgs.lib.mapAttrsToList (name: path: { inherit name path; }) (
      removeAttrs self.packages.${system} [
        "curseforge" # a POINTER url: its hash rots on every release of theirs, the why is above
        "vm-boot" # a whole system closure plus a QEMU run: same reason toplevel stays out
        "vm-lock" # a VM with a desktop: the same reason as vm-boot
        "vm-limine" # two QEMU boots under OVMF: the same reason as vm-boot
        "vm-power" # six VMs: the same reason as vm-boot
        "vm-ssh" # two QEMU boots: the same reason as vm-boot
        "vm-jellyfin" # two QEMU boots: the same reason as vm-boot
        "disko-vm" # building it means building a 24 GiB image, and it is interactive anyway
      ]
    )
  );
}
