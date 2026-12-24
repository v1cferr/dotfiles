# pins-check: is every pinned URL still at its origin, and is no bump failing night after night; the
# build is the lint, the types and the tests: docs/notes/repo/pins-check.md
{
  lib,
  runCommand,
  makeWrapper,
  python3,
  gh,
}:

let
  src = lib.fileset.toSource {
    root = ./.;
    fileset = lib.fileset.fileFilter (f: f.hasExt "py") ./.;
  };
in
runCommand "pins-check"
  {
    nativeBuildInputs = [
      makeWrapper
      python3.pkgs.flake8
      python3.pkgs.mypy
    ];
    meta.mainProgram = "pins-check";
  }
  ''
    cp -r ${src} src && chmod -R +w src && cd src
    # E501 off as in outdated (the repo wraps at 100, not 79).
    flake8 --extend-ignore E501 .
    mypy --strict --no-error-summary --cache-dir=/dev/null *.py
    ${python3}/bin/python3 -m unittest -q
    install -Dm644 pins_check.py $out/lib/pins-check/pins_check.py
    makeWrapper ${python3}/bin/python3 $out/bin/pins-check \
      --add-flags "-I $out/lib/pins-check/pins_check.py" \
      --prefix PATH : ${lib.makeBinPath [ gh ]}
  ''
