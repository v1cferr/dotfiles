# THE POWER DRILL: modules/nixos/hardware/power.nix as the t480s sets it, with a fake UPower to plug
# and unplug and ppd's own fake CPU driver. What it proves: docs/notes/hardware/power.md
{ pkgs }:

let
  inherit (pkgs)
    coreutils
    linkFarm
    python3
    writeTextDir
    writers
    ;

  # UPower reduced to the one property the module reads; the file survives the reboot, SIGHUP re-reads it.
  fakeUpower =
    writers.writePython3Bin "fake-upower"
      {
        libraries = [
          python3.pkgs.dbus-python
          python3.pkgs.pygobject3
        ];
      }
      ''
        import pathlib
        import signal

        import dbus
        import dbus.mainloop.glib
        import dbus.service
        from gi.repository import GLib

        NAME = "org.freedesktop.UPower"
        PROPS = "org.freedesktop.DBus.Properties"
        FILE = pathlib.Path("/var/lib/on-battery")


        class UPower(dbus.service.Object):
            @dbus.service.method(PROPS, in_signature="ss", out_signature="v")
            def Get(self, _iface, _prop):
                return dbus.Boolean(FILE.exists())

            @dbus.service.method(PROPS, in_signature="s", out_signature="a{sv}")
            def GetAll(self, _iface):
                return {"OnBattery": dbus.Boolean(FILE.exists())}

            @dbus.service.signal(PROPS, signature="sa{sv}as")
            def PropertiesChanged(self, _iface, _changed, _invalidated):
                pass


        def changed():
            state = {"OnBattery": dbus.Boolean(FILE.exists())}
            upower.PropertiesChanged(NAME, state, [])
            return True


        dbus.mainloop.glib.DBusGMainLoop(set_as_default=True)
        bus = dbus.SystemBus()
        upower = UPower(bus, "/org/freedesktop/UPower")
        name = dbus.service.BusName(NAME, bus)
        GLib.unix_signal_add(GLib.PRIORITY_DEFAULT, signal.SIGHUP, changed)
        GLib.MainLoop().run()
      '';
  busPolicy = writeTextDir "share/dbus-1/system.d/fake-upower.conf" ''
    <!DOCTYPE busconfig PUBLIC "-//freedesktop//DTD D-BUS Bus Configuration 1.0//EN"
      "http://www.freedesktop.org/standards/dbus/1.0/busconfig.dtd">
    <busconfig>
      <policy user="root"><allow own="org.freedesktop.UPower"/></policy>
      <policy context="default"><allow send_destination="org.freedesktop.UPower"/></policy>
    </busconfig>
  '';

  machine =
    { lib, ... }:
    {
      imports = [ ../modules/nixos/hardware/power.nix ];
      my.power = {
        ecoOnBattery = true;
        performanceOnAc = true;
      };

      # ppd's module turns the real UPower on; only one of the two may own the name.
      services.upower.enable = lib.mkForce false;
      services.dbus.packages = [ busPolicy ];
      systemd.services.fake-upower = {
        wantedBy = [ "multi-user.target" ];
        before = [ "getty.target" ];
        serviceConfig = {
          Type = "dbus";
          BusName = "org.freedesktop.UPower";
          ExecStart = lib.getExe fakeUpower;
        };
      };
      systemd.services.power-profiles-daemon.environment.POWER_PROFILE_DAEMON_FAKE_DRIVER = "1";

      security.polkit.enable = true; # every host has it; the bare test node does not
      # /run/deny stands in for a session polkit does not see as active yet.
      security.polkit.extraConfig = ''
        polkit.addRule(function(action, subject) {
          if (action.id.indexOf("org.freedesktop.UPower.PowerProfiles.") != 0) return;
          try { polkit.spawn(["${coreutils}/bin/test", "-e", "/run/deny"]); } catch (e) { return; }
          return polkit.Result.NO;
        });
      '';
      # A real ACTIVE session, which is what ppd's polkit rules ask for.
      users.users.alice = {
        isNormalUser = true;
        uid = 1000;
      };
      services.getty.autologinUser = "alice";
    };

  helpers = ''
    def user(cmd):
        return f"systemctl --user -M alice@ {cmd}"


    def settled(profile):
        """The profile arrives, and is still there once every queued apply has run."""
        machine.wait_until_succeeds(f"test $(powerprofilesctl get) = {profile}", timeout=30)
        machine.sleep(2)
        got = machine.succeed("powerprofilesctl get").strip()
        assert got == profile, f"expected {profile}, got {got}"


    def power(source):
        verb = "touch" if source == "battery" else "rm -f"
        machine.succeed(f"{verb} /var/lib/on-battery", "systemctl kill -s HUP fake-upower")


    def active(unit):
        return machine.execute(user(f"is-active {unit}"))[0] == 0


    def session():
        machine.wait_for_unit("multi-user.target")
        machine.wait_until_succeeds(user("is-active power-battery-watch"), timeout=60)


  '';
  drill =
    name: testScript:
    pkgs.testers.runNixOSTest {
      inherit name;
      nodes = { inherit machine; };
      testScript = helpers + testScript;
    };
in
# Two machines, so the halves run side by side.
linkFarm "vm-power" {
  plug = drill "vm-power-plug" ''
    session()
    with subtest("first boot, on AC: performance, with nobody setting it"):
        settled("performance")

    with subtest("idle on AC stays on performance"):
        machine.succeed(user("start power-idle-eco"))
        settled("performance")
        assert not active("power-idle-eco")

    with subtest("unplugged while idle, then plugged back"):
        power("battery")
        settled("power-saver")
        power("ac")
        settled("performance")

    with subtest("idle on battery, plugged while idle"):
        power("battery")
        settled("power-saver")
        machine.succeed(user("start power-idle-eco"))
        settled("power-saver")
        assert active("power-idle-eco")
        power("ac")
        settled("performance")
        assert not active("power-idle-eco")

    with subtest("a game on battery ends back on Eco"):
        power("battery")
        settled("power-saver")
        machine.succeed(user("start game-performance"))
        settled("performance")
        machine.succeed(user("stop game-performance"))
        settled("power-saver")

    with subtest("plugging in never drops a game's hold"):
        machine.succeed(user("start game-performance"))
        settled("performance")
        power("ac")
        settled("performance")
        machine.succeed("powerprofilesctl list-holds | grep game-window")
        machine.succeed(user("stop game-performance"))
        settled("performance")

    with subtest("a ppd restart on battery gets its hold back"):
        power("battery")
        settled("power-saver")
        machine.succeed("systemctl restart power-profiles-daemon")
        settled("power-saver")
        machine.succeed("powerprofilesctl list-holds | grep battery")

    with subtest("a pick made on battery does not follow onto AC"):
        machine.sleep(2)  # past the watcher's own confirmation of the last hold
        machine.succeed("powerprofilesctl set balanced")
        settled("balanced")
        power("ac")
        settled("performance")

    with subtest("refused at first, applied once polkit allows it"):
        machine.succeed("touch /run/deny")
        power("battery")
        machine.sleep(2)
        machine.succeed("rm /run/deny")
        settled("power-saver")
  '';
  boot = drill "vm-power-boot" ''
    session()
    with subtest("a reboot on battery holds Eco, and AC after it is performance"):
        power("battery")
        settled("power-saver")
        machine.shutdown()
        machine.start()
        session()
        settled("power-saver")
        machine.succeed("powerprofilesctl list-holds | grep battery")
        power("ac")
        settled("performance")

    with subtest("a reboot on AC after another pick is performance again"):
        machine.succeed("powerprofilesctl set balanced", "sync")
        machine.shutdown()
        machine.start()
        session()
        settled("performance")
  '';
}
