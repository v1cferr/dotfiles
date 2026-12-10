# mkVendoredBump: the ONE skeleton every vendored bump follows; a package only answers two questions.
# The pkgs/<name>/{package.nix,source.json,bump.nix} contract: docs/notes/repo/version-bumps.md
{
  writeShellApplication,
  curl,
  jq,
}:

{
  pname, # names the bump and locates pkgs/<pname>/source.json
  latest, # shell that PRINTS upstream's latest version, as cheaply as upstream allows; $tmp is scratch
  resolve, # shell that, with $version set, PRINTS {"url": ..., "hash": ...} for that release
  runtimeInputs ? [ ],
  versionChars ? "0-9.-", # what a plausible version may hold; a tag like `0.2.109-mirror.3` widens it
}:

writeShellApplication {
  name = "${pname}-bump";
  runtimeInputs = [
    curl
    jq
  ]
  ++ runtimeInputs;

  # set -euo pipefail comes from writeShellApplication; inherit_errexit makes it reach into $(...).
  text = ''
    shopt -s inherit_errexit
    # --check prints {name,current,latest} as ONE JSON line and writes nothing: the report's probe.
    check=0
    if [ "''${1:-}" = --check ]; then check=1; shift; fi
    repo="''${1:?usage: ${pname}-bump [--check] <path-to-the-flake-repo>}"
    file="$repo/pkgs/${pname}/source.json"
    # Under --check a package that cannot even read its own file still answers, in its own line.
    if ! current=$(jq -er .version "$file" 2>/dev/null); then
      if [ "$check" = 1 ]; then
        jq -nc '{ name: "${pname}", current: "", latest: null, error: "no readable source.json" }'
        exit 0
      fi
      echo "${pname}-bump: cannot read the version of $file" >&2
      exit 1
    fi

    # A scratch dir for `latest`/`resolve`, cleaned on ANY exit so a package never has to. An
    # upstream that is UNREACHABLE (no VPN, no network) keeps the current version and exits 0: it
    # is not a broken bump, and it must not take the whole `upgrade` down with it.
    tmp=$(mktemp -d)
    on_exit() {
      rc=$?
      if [ "$rc" -ne 0 ] && [ -e "$tmp/unreachable" ]; then
        echo "${pname}-bump: upstream unreachable, kept $current." >&2
        rc=0
      fi
      rm -rf "$tmp"
      exit "$rc"
    }
    trap on_exit EXIT

    # Every curl of `latest`/`resolve` goes through here: a dead host fails in seconds instead of
    # the kernel's ~2 min SYN timeout, and only a connection failure counts as unreachable.
    curl() {
      local rc=0
      command curl --connect-timeout 5 --max-time 300 "$@" || rc=$?
      case "$rc" in 6 | 7 | 28) touch "$tmp/unreachable" ;; esac
      return "$rc"
    }

    # Two helpers for `resolve`: hash by downloading, or convert the hash upstream PUBLISHES.
    prefetch() { nix store prefetch-file --json --hash-type sha256 "$1" | jq -er .hash; }
    sri() { nix hash convert --hash-algo "$1" --from base16 --to sri "$2"; }

    latest() {
      ${latest}
    }
    resolve() {
      ${resolve}
    }

    if [ "$check" = 1 ]; then
      # Never fails the run: a bump that cannot answer says why in its own line.
      # errexit is switched back on INSIDE latest, so a half-failed one cannot print a wrong version.
      set +e
      version=$(
        set -e
        latest 2>"$tmp/err"
      )
      rc=$?
      set -e
      err=""
      if [ -e "$tmp/unreachable" ]; then
        err="upstream unreachable"
      elif [ "$rc" -ne 0 ]; then
        err="latest failed: $(head -c 200 "$tmp/err")"
      else
        case "$version" in
          *[!${versionChars}]* | "") err="implausible version: $version" ;;
        esac
      fi
      jq -nc --arg name "${pname}" --arg current "$current" --arg latest "$version" --arg err "$err" \
        'if $err == "" then { name: $name, current: $current, latest: $latest }
         else { name: $name, current: $current, latest: null, error: $err } end'
      exit 0
    fi

    version=$(latest)
    # An endpoint that starts answering HTML or an error page is what this catches.
    case "$version" in
      *[!${versionChars}]* | "")
        echo "${pname}-bump: upstream answered an implausible version: '$version'" >&2
        exit 1
        ;;
    esac

    if [ "$current" = "$version" ]; then
      echo "${pname}-bump: already on the latest ($current)."
      exit 0
    fi

    echo "${pname}-bump: $current -> $version"
    src=$(resolve)
    if ! jq -e '(.url | type == "string") and (.hash | test("^sha(256|512)-"))' \
      <<<"$src" >/dev/null; then
      echo "${pname}-bump: resolve gave no url plus SRI hash: $src" >&2
      exit 1
    fi

    # Through a temp file, so a failure mid-write never leaves a truncated source.json behind.
    jq --arg version "$version" '{ version: $version, url, hash }' <<<"$src" >"$file.tmp"
    mv "$file.tmp" "$file"

    echo "${pname}-bump: done. Suggested commit:"
    echo "  git -C \"$repo\" commit -am 'chore(${pname}): $current -> $version'"
  '';

  meta = {
    description = "Bumps pkgs/${pname}/source.json to upstream's latest release";
    mainProgram = "${pname}-bump";
  };
}
