# mcp-page: my MCP servers and who uses each, as plain HTML with no script; the build is the lint,
# the types and the tests: docs/notes/network/mcp-page.md
{
  lib,
  runCommand,
  makeWrapper,
  python3,
}:

let
  src = lib.fileset.toSource {
    root = ./.;
    fileset = lib.fileset.unions [
      ./mcp_page.py
      ./test_mcp_page.py
      ./style.css
      ./pt-br.json
    ];
  };
in
runCommand "mcp-page"
  {
    nativeBuildInputs = [
      makeWrapper
      python3.pkgs.flake8
      python3.pkgs.mypy
    ];
    meta.mainProgram = "mcp-page";
  }
  ''
    cp -r ${src} src && chmod -R +w src && cd src
    # E501 off as in pins-check (the repo wraps at 100, not 79).
    flake8 --extend-ignore E501 .
    mypy --strict --no-error-summary --cache-dir=/dev/null mcp_page.py
    ${python3}/bin/python3 -m unittest -q
    install -Dm644 -t $out/lib/mcp-page mcp_page.py pt-br.json
    install -Dm644 style.css $out/share/mcp-page/style.css
    makeWrapper ${python3}/bin/python3 $out/bin/mcp-page --add-flags "-s $out/lib/mcp-page/mcp_page.py"
  ''
