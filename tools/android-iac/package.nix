# android-iac: reads Android devices (a phone, a Wear OS watch) over ADB and diffs each against its
# host's declaration; the build is the lint, the types and the tests: docs/notes/hardware/android-iac.md
{
  lib,
  runCommand,
  writeText,
  makeWrapper,
  python3,
  android-tools,
  avahi,
  devices, # every hosts/<device> data set, by its `name`
  default, # the `name` used without --device: the phone, as before the inventory grew
}:

let
  # The hosts' data, as the JSON the tool reads (rule 11: hosts/<device>/default.nix owns it).
  specs = runCommand "android-iac-specs" { } (
    "mkdir $out\n"
    + lib.concatMapStrings (
      d: "cp ${writeText "${d.name}.json" (builtins.toJSON d)} $out/${d.name}.json\n"
    ) devices
  );
  spec = "${specs}/${default}.json";
  src = lib.fileset.toSource {
    root = ./.;
    fileset = lib.fileset.fileFilter (f: f.hasExt "py" || f.hasExt "txt") ./.;
  };
in
runCommand "android-iac"
  {
    nativeBuildInputs = [
      makeWrapper
      python3.pkgs.flake8
      python3.pkgs.mypy
    ];
    meta.mainProgram = "android-iac";
  }
  ''
    cp -r ${src} src && chmod -R +w src && cd src
    # E501 off as in hypr-bench (the repo wraps at 100, not 79).
    flake8 --extend-ignore E501 .
    MYPYPATH=.:tests mypy --strict --no-error-summary --cache-dir=/dev/null *.py tests/*.py
    ANDROID_IAC_SPEC=${spec} ANDROID_IAC_SPECS=${specs} PYTHONPATH=.:tests HOME=$TMPDIR ${python3}/bin/python3 -m unittest discover -s tests -q
    mkdir -p $out/lib/android-iac
    cp *.py $out/lib/android-iac/
    # The user's adb wins when present, so one adb server version talks to the phone.
    makeWrapper ${python3}/bin/python3 $out/bin/android-iac \
      --add-flags "-s $out/lib/android-iac/cli.py" \
      --set ANDROID_IAC_SPEC ${spec} \
      --set ANDROID_IAC_SPECS ${specs} \
      --set ANDROID_IAC_DEFAULT ${default} \
      --suffix PATH : ${
        lib.makeBinPath [
          android-tools
          avahi # avahi-browse finds the wireless debugging port: nixpkgs' adb is built without mDNS
        ]
      }
  ''
