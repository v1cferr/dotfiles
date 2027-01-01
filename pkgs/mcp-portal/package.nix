# mcp-portal: the declared MCP servers against what runs and what Cloudflare holds; the build is
# the lint, the types and the tests: docs/notes/network/mcp-portal.md
{
  lib,
  runCommand,
  makeWrapper,
  python3,
  manifest ? null, # null for the gate, which only takes a snapshot
}:

let
  src = lib.fileset.toSource {
    root = ./.;
    fileset = lib.fileset.fileFilter (f: f.hasExt "py") ./.;
  };
in
runCommand "mcp-portal"
  {
    nativeBuildInputs = [
      makeWrapper
      python3.pkgs.flake8
      python3.pkgs.mypy
    ];
    meta.mainProgram = "mcp-portal";
  }
  ''
    cp -r ${src} src && chmod -R +w src && cd src
    # E501 off as in pins-check (the repo wraps at 100, not 79).
    flake8 --extend-ignore E501 .
    mypy --strict --no-error-summary --cache-dir=/dev/null mcp_session.py mcp_portal.py
    ${python3}/bin/python3 -m unittest -q
    install -Dm644 -t $out/lib/mcp-portal mcp_session.py mcp_portal.py
    makeWrapper ${python3}/bin/python3 $out/bin/mcp-portal \
      --add-flags "-s $out/lib/mcp-portal/mcp_portal.py" ${
        lib.optionalString (manifest != null) "--set MCP_PORTAL_MANIFEST ${manifest}"
      }
  ''
