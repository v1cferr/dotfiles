# python-validity: the userspace driver for the Synaptics 06cb:009a reader (T480s), behind open-fprintd.
# Not in nixpkgs, and libfprint does not claim the sensor: docs/notes/hardware/fingerprint.md
{
  lib,
  fetchFromGitHub,
  fetchurl,
  innoextract,
  python3Packages,
  stdenvNoCC,
}:

let
  # The firmware extension the sensor needs once, from Lenovo's Windows driver. Fetched by hash
  # (the sha512 python-validity itself pins), so the daemon uploads it without a download at runtime.
  fwext = stdenvNoCC.mkDerivation {
    pname = "validity-fwext-lenovo-mis-qm";
    version = "nz3gf07w";
    src = fetchurl {
      url = "https://download.lenovo.com/pccbbs/mobiles/nz3gf07w.exe";
      hash = "sha512-pKTmBYseqKtyGVPSz9d1oee8WJhj0WDl67uQNEhY8UfWlRA2d6jfCy3gyVNF3xCL2pcZYkWwZ/RWMAOPt8gHzQ==";
    };
    nativeBuildInputs = [ innoextract ];
    dontUnpack = true;
    installPhase = ''
      innoextract --silent --output-dir extracted --include 6_07f_lenovo_mis_qm.xpfwext "$src"
      install -Dm444 "$(find extracted -name 6_07f_lenovo_mis_qm.xpfwext)" "$out/6_07f_lenovo_mis_qm.xpfwext"
    '';
    meta.license = lib.licenses.unfree;
  };
in
python3Packages.buildPythonApplication rec {
  pname = "python-validity";
  version = "0.15";
  pyproject = true;

  src = fetchFromGitHub {
    owner = "uunicorn";
    repo = "python-validity";
    rev = version;
    hash = "sha256-RflX7e6nd11pSg8mh3mjZiVGNUSdox/SKXHR4W+PhMs=";
  };

  build-system = [ python3Packages.setuptools ];
  dependencies = with python3Packages; [
    cryptography
    dbus-python
    pygobject3
    pyusb
    pyyaml
  ];

  postPatch = ''
    # The firmware comes from the store, not from a download into /var/run.
    substituteInPlace validitysensor/upload_fwext.py \
      --replace-fail "firmware_home = PYTHON_VALIDITY_DATA_DIR" "firmware_home = '${fwext}/'"
    # The daemon goes to bin/, where the Python wrapper reaches it, instead of a data file.
    substituteInPlace setup.py \
      --replace-fail "'bin/validity-led-dance'," "'bin/validity-led-dance', 'dbus_service/dbus-service'," \
      --replace-fail "('lib/python-validity/', ['dbus_service/dbus-service'])," ""
  '';

  postInstall = ''
    mv $out/bin/dbus-service $out/bin/python-validity-dbus-service
    # Without upstream's --debug: it logs the sensor's decrypted TLS traffic to the journal.
    install -Dm644 debian/python3-validity.service $out/lib/systemd/system/python3-validity.service
    substituteInPlace $out/lib/systemd/system/python3-validity.service \
      --replace-fail "/usr/lib/python-validity/dbus-service --debug" "$out/bin/python-validity-dbus-service"
  '';

  # No test suite upstream; importing the package is the check.
  pythonImportsCheck = [ "validitysensor" ];

  passthru = {
    inherit fwext;
    # No default nix-update: a bump means rereading two source patches against a sensor in hand.
    updateScript = null;
  };

  meta = {
    description = "Userspace driver for Synaptics/Validity fingerprint sensors (06cb:009a and kin)";
    homepage = "https://github.com/uunicorn/python-validity";
    license = lib.licenses.mit;
    platforms = lib.platforms.linux;
    mainProgram = "python-validity-dbus-service";
  };
}
