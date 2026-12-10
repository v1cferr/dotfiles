# outdated: every declared package, its layer, the version installed and the newest one that layer
# should have; the build is the lint, the types and the tests: docs/notes/repo/outdated.md
{
  lib,
  runCommand,
  makeWrapper,
  python3,
  git,
  nix,
  gh,
}:

let
  src = lib.fileset.toSource {
    root = ./.;
    fileset = lib.fileset.unions [
      (lib.fileset.fileFilter (f: f.hasExt "py") ./.)
      ./tests/fixtures
    ];
  };
in
runCommand "outdated"
  {
    nativeBuildInputs = [
      makeWrapper
      python3.pkgs.flake8
      python3.pkgs.mypy
    ];
    meta.mainProgram = "outdated";
  }
  ''
    cp -r ${src} src && chmod -R +w src && cd src
    # E501 off as in hypr-bench (the repo wraps at 100, not 79).
    flake8 --extend-ignore E501 .
    MYPYPATH=.:tests mypy --strict --no-error-summary --cache-dir=/dev/null *.py tests/*.py
    PYTHONPATH=.:tests HOME=$TMPDIR ${python3}/bin/python3 -m unittest discover -s tests -q
    mkdir -p $out/lib/outdated
    cp *.py $out/lib/outdated/
    makeWrapper ${python3}/bin/python3 $out/bin/outdated \
      --add-flags "-s $out/lib/outdated/cli.py" \
      --prefix PATH : ${
        lib.makeBinPath [
          git
          nix
          gh
        ]
      }
  ''
