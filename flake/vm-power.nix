# THE POWER DRILL: modules/nixos/hardware/power.nix as the t480s sets it (and set it before), with a fake UPower to plug
# and unplug and ppd's own fake CPU driver. What it proves: docs/notes/hardware/power.md
{ inputs, pkgs }:

let
  inherit (pkgs)
    coreutils
    linkFarm
    python3
    writeTextDir
    writers
    ;

  # UPower reduced to the two properties the module reads; the files survive the reboot, SIGHUP
  # re-reads them, and like the real one it signals only what changed.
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
        BATTERY = pathlib.Path("/var/lib/on-battery")
        CHARGE = pathlib.Path("/var/lib/charge")


        def source():
            return {"OnBattery": dbus.Boolean(BATTERY.exists())}


        def charge():
            pct = float(CHARGE.read_text()) if CHARGE.exists() else 80.0
            return {"Percentage": dbus.Double(pct)}


        class Fake(dbus.service.Object):
            def __init__(self, bus, path, iface, read):
                super().__init__(bus, path)
                self.iface, self.read, self.last = iface, read, read()

            @dbus.service.method(PROPS, in_signature="ss", out_signature="v")
            def Get(self, _iface, prop):
                return self.read()[prop]

            @dbus.service.method(PROPS, in_signature="s", out_signature="a{sv}")
            def GetAll(self, _iface):
                return self.read()

            @dbus.service.signal(PROPS, signature="sa{sv}as")
            def PropertiesChanged(self, _iface, _changed, _invalidated):
                pass

            def refresh(self):
                now = self.read()
                if now != self.last:
                    self.last = now
                    self.PropertiesChanged(self.iface, now, [])


        def changed():
            for fake in fakes:
                fake.refresh()
            return True


        dbus.mainloop.glib.DBusGMainLoop(set_as_default=True)
        bus = dbus.SystemBus()
        ROOT = "/org/freedesktop/UPower"
        DISPLAY = ROOT + "/devices/DisplayDevice"
        fakes = [
            Fake(bus, ROOT, NAME, source),
            Fake(bus, DISPLAY, NAME + ".Device", charge),
        ]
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
        acProfile = lib.mkDefault "performance";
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

  # The t480s's rule since balancedOnBattery; the drills without it keep the one it refines.
  balanced = {
    my.power.balancedOnBattery = true;
  };
  # And since 24/12/2026 its AC side is Balanced too.
  acBalanced = {
    my.power.acProfile = "balanced";
  };

  # A second person's session on its own VT, as GDM's user switch leaves it.
  secondUser = {
    users.users.bob = {
      isNormalUser = true;
      uid = 1001;
    };
    systemd.services.bob-session = {
      serviceConfig = {
        User = "bob";
        PAMName = "login";
        TTYPath = "/dev/tty7";
        StandardInput = "tty-force";
        ExecStart = "${coreutils}/bin/sleep infinity";
      };
    };
  };

  # Alice's Hyprland with the repo's own appearance.lua and effects.lua, and the unit that drives them.
  desktop =
    { config, lib, ... }:
    {
      imports = [ inputs.home-manager.nixosModules.home-manager ];
      programs.hyprland = {
        enable = true;
        package = pkgs.unstable.hyprland;
      };
      virtualisation = {
        cores = 2;
        memorySize = 2048;
        qemu.options = [ "-vga none -device virtio-gpu-pci" ];
      };
      programs.bash.loginShellInit = ''
        [ "$(tty)" != /dev/tty1 ] || exec Hyprland >/tmp/hyprland.log 2>&1
      '';
      home-manager.users.alice = {
        imports = [ ../modules/home/desktop/battery-effects.nix ];
        options.my.hypr.hyprglass.enable = lib.mkEnableOption "the plugin, absent here";
        config = {
          my.hypr.plainOnBattery = true;
          home.stateVersion = config.system.stateVersion;
          home.file = {
            ".config/theme/quickshell-colors.json".text = builtins.toJSON {
              bg = "#1a1b26";
              glass = "perceptible";
            };
            ".config/theme/hypr-colors.lua".text = ''
              return { blue = "7aa2f7", magenta = "bb9af7", border = "414868", shadow = "0f0f0f" }
            '';
            ".config/hypr/lua".source = ../modules/home/desktop/hypr/lua;
            ".config/hypr/hyprland.lua".text = ''
              dofile(os.getenv("HOME") .. "/.config/hypr/lua/appearance.lua")
              hl.on("hyprland.start", function()
                hl.exec_cmd("systemctl --user import-environment HYPRLAND_INSTANCE_SIGNATURE WAYLAND_DISPLAY && systemctl --user start drill-session.target")
              end)
            '';
          };
          systemd.user.targets.drill-session.Unit.BindsTo = [ "graphical-session.target" ];
        };
      };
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


    def charge(pct):
        machine.succeed(f"echo {pct} >/var/lib/charge", "systemctl kill -s HUP fake-upower")


    def active(unit):
        return machine.execute(user(f"is-active {unit}"))[0] == 0


    def held(appid):
        return machine.execute(f"powerprofilesctl list-holds | grep -w {appid}")[0] == 0


    def session():
        machine.wait_for_unit("multi-user.target")
        machine.wait_until_succeeds(user("is-active power-battery-watch"), timeout=60)


  '';
  drill = name: drillWith name [ ];
  drillWith =
    name: extra: testScript:
    pkgs.testers.runNixOSTest {
      inherit name;
      nodes.machine.imports = [ machine ] ++ extra;
      testScript = helpers + testScript;
    };
in
# One machine per subject, so they run side by side.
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
  balanced = drillWith "vm-power-balanced" [ balanced ] ''
    session()
    with subtest("on AC: performance, idle or not"):
        settled("performance")
        machine.succeed(user("start power-idle"))
        settled("performance")
        assert active("power-idle") and not active("power-idle-eco")

    with subtest("unplugged while already idle: Eco, and Balanced on resume"):
        power("battery")
        settled("power-saver")
        assert held("idle") and not held("battery")
        machine.succeed(user("stop power-idle"))
        settled("balanced")
        assert not active("power-idle-eco")

    with subtest("in use on battery, then idle, then plugged while idle, then back"):
        machine.succeed(user("start power-idle"))
        settled("power-saver")
        power("ac")
        settled("performance")
        machine.succeed(user("stop power-idle"))
        settled("performance")
        power("battery")
        settled("balanced")

    with subtest("the Eco hold is refused to a session in use"):
        machine.fail(user("start power-idle-eco"))
        settled("balanced")

    with subtest("Eco at 25%, held through 29%, released at 30%"):
        charge(26)
        settled("balanced")
        charge(25)
        settled("power-saver")
        assert held("battery")
        charge(29)
        settled("power-saver")
        charge(30)
        settled("balanced")
        charge(26)
        settled("balanced")

    with subtest("low: coming back from idle stays on Eco, and 30% while idle keeps the idle hold"):
        charge(20)
        settled("power-saver")
        machine.succeed(user("start power-idle"))
        settled("power-saver")
        machine.succeed(user("stop power-idle"))
        settled("power-saver")
        machine.succeed(user("start power-idle"))
        charge(31)
        settled("power-saver")
        assert held("idle") and not held("battery")
        machine.succeed(user("stop power-idle"))
        settled("balanced")

    with subtest("low: a plug ends it, and an unplug at 27% starts from Balanced"):
        charge(24)
        settled("power-saver")
        power("ac")
        settled("performance")
        charge(27)
        settled("performance")
        power("battery")
        settled("balanced")

    with subtest("a pick on battery stands through idle and the percents, until a crossing"):
        machine.succeed("powerprofilesctl set performance")
        charge(28)
        settled("performance")
        machine.succeed(user("start power-idle"))
        settled("power-saver")
        machine.succeed(user("stop power-idle"))
        settled("performance")
        charge(25)
        settled("power-saver")
        machine.succeed("powerprofilesctl set balanced")
        charge(24)
        settled("balanced")
        charge(35)
        settled("balanced")

    with subtest("a pick on AC stands through the percents, until the next plug"):
        power("ac")
        settled("performance")
        machine.succeed("powerprofilesctl set power-saver")
        charge(20)
        settled("power-saver")
        charge(40)
        settled("power-saver")
        power("battery")
        settled("balanced")

    with subtest("a game: over Balanced, over low and over idle, each back to its own hold"):
        machine.succeed(user("start game-performance"))
        settled("performance")
        machine.succeed(user("stop game-performance"))
        settled("balanced")
        machine.succeed(user("start game-performance"))
        settled("performance")
        charge(22)
        settled("performance")
        assert held("game-window")
        machine.succeed(user("stop game-performance"))
        settled("power-saver")
        assert held("battery")
        machine.succeed(user("start game-performance"))
        settled("performance")
        charge(50)
        machine.succeed(user("start power-idle"))
        settled("performance")
        machine.succeed(user("stop game-performance"))
        settled("power-saver")
        assert held("idle")
        machine.succeed(user("stop power-idle"))
        settled("balanced")

    with subtest("a plug and an unplug under a game never drop its hold"):
        machine.succeed(user("start game-performance"))
        settled("performance")
        power("ac")
        settled("performance")
        assert held("game-window")
        power("battery")
        settled("performance")
        assert held("game-window")
        machine.succeed(user("stop game-performance"))
        settled("balanced")

    with subtest("a ppd restart: in use, idle, low, and on AC"):
        machine.succeed("systemctl restart power-profiles-daemon")
        settled("balanced")
        machine.succeed(user("start power-idle"))
        settled("power-saver")
        machine.succeed("systemctl restart power-profiles-daemon")
        settled("power-saver")
        machine.wait_until_succeeds("powerprofilesctl list-holds | grep -w idle", timeout=30)
        machine.succeed(user("stop power-idle"))
        settled("balanced")
        charge(20)
        settled("power-saver")
        machine.succeed("systemctl restart power-profiles-daemon")
        machine.wait_until_succeeds("powerprofilesctl list-holds | grep -w battery", timeout=30)
        settled("power-saver")
        power("ac")
        settled("performance")
        machine.succeed("systemctl restart power-profiles-daemon")
        settled("performance")

    with subtest("refused at first, applied once polkit allows it"):
        machine.succeed("touch /run/deny")
        power("battery")
        machine.sleep(2)
        machine.succeed("rm /run/deny")
        settled("power-saver")
  '';
  ac-balanced = drillWith "vm-power-ac-balanced" [ balanced acBalanced ] ''
    session()
    with subtest("on AC: Balanced, idle or not"):
        settled("balanced")
        machine.succeed(user("start power-idle"))
        settled("balanced")
        assert active("power-idle") and not active("power-idle-eco")

    with subtest("unplugged while idle: Eco, and the plug ends it"):
        power("battery")
        settled("power-saver")
        assert held("idle")
        power("ac")
        settled("balanced")
        assert not held("idle")
        machine.succeed(user("stop power-idle"))

    with subtest("low on battery: Eco, and the plug ends it"):
        power("battery")
        settled("balanced")
        charge(20)
        settled("power-saver")
        power("ac")
        settled("balanced")
        assert not held("battery")
        charge(80)

    with subtest("a game on AC raises performance, and its end is Balanced"):
        machine.succeed(user("start game-performance"))
        settled("performance")
        assert held("game-window")
        machine.succeed(user("stop game-performance"))
        settled("balanced")

    with subtest("a game across a plug keeps its hold"):
        power("battery")
        settled("balanced")
        machine.succeed(user("start game-performance"))
        power("ac")
        settled("performance")
        assert held("game-window")
        machine.succeed(user("stop game-performance"))
        settled("balanced")

    with subtest("a pick of performance on AC stands, until the next plug"):
        machine.succeed("powerprofilesctl set performance")
        charge(70)
        settled("performance")
        power("battery")
        settled("balanced")
        power("ac")
        settled("balanced")

    with subtest("a ppd restart on AC"):
        machine.succeed("systemctl restart power-profiles-daemon")
        settled("balanced")

    with subtest("a reboot forgets a pick of performance"):
        machine.succeed("powerprofilesctl set performance", "sync")
        machine.shutdown()
        machine.start()
        session()
        settled("balanced")
  '';
  balanced-boot = drillWith "vm-power-balanced-boot" [ balanced ] ''
    def reboot():
        machine.succeed("sync")
        machine.shutdown()
        machine.start()
        session()


    session()
    with subtest("a reboot on battery is Balanced, whatever was picked before it"):
        power("battery")
        settled("balanced")
        machine.succeed("powerprofilesctl set performance")
        reboot()
        settled("balanced")

    with subtest("a reboot between the thresholds is still low"):
        charge(25)
        settled("power-saver")
        charge(27)
        reboot()
        settled("power-saver")
        assert held("battery")

    with subtest("a reboot on AC is performance, and forgets the low battery"):
        power("ac")
        settled("performance")
        machine.succeed("powerprofilesctl set balanced")
        reboot()
        settled("performance")
        power("battery")
        settled("balanced")
  '';
  users = drillWith "vm-power-users" [ balanced secondUser ] ''
    session()
    with subtest("a second person logs in over an idle session: Balanced for them"):
        power("battery")
        settled("balanced")
        machine.succeed(user("start power-idle"))
        settled("power-saver")
        machine.succeed("systemctl start bob-session", "chvt 7")
        machine.wait_until_succeeds("systemctl --user -M bob@ is-active power-battery-watch", timeout=60)
        settled("balanced")

    with subtest("their session follows the plug and the low battery"):
        power("ac")
        settled("performance")
        power("battery")
        settled("balanced")
        charge(25)
        settled("power-saver")

    with subtest("they log out: the first session takes the low battery over at the next percent"):
        machine.succeed("chvt 1", "systemctl stop bob-session")
        # Not through `systemctl -M bob@`: asking opens a session for bob, and keeps the unit alive.
        machine.wait_until_fails("pgrep -u bob -f power-battery-watch", timeout=60)
        machine.sleep(20)  # past the retries the first watcher spent while it was in the background
        charge(24)
        settled("power-saver")
        machine.succeed(user("stop power-idle"))
        settled("power-saver")
  '';
  effects = drillWith "vm-power-effects" [ balanced desktop ] ''
    def ctl(cmd):
        return machine.succeed(
            f"su alice -c 'XDG_RUNTIME_DIR=/run/user/1000 hyprctl -i 0 {cmd}'"
        )


    def effects(on):
        want = "true" if on else "false"
        glass = "perceptible" if on else "solid"
        shell = "/home/alice/.config/theme/quickshell-colors.json"
        machine.wait_until_succeeds(f"grep -w {glass} {shell}", timeout=30)
        machine.sleep(2)
        for key in ("blur:enabled", "shadow:enabled"):
            got = ctl(f"getoption decoration:{key}")
            assert want in got, f"{key}: expected {want}, got {got}"
        # The rest is the file's own, on or off.
        assert "int: 2" in ctl("getoption decoration:blur:passes")
        assert "true" in ctl("getoption animations:enabled")
        machine.succeed(f"grep -w {glass} {shell}", f"grep 1a1b26 {shell}")


    session()
    machine.wait_until_succeeds(user("is-active battery-effects"), timeout=120)
    with subtest("on AC, as configured"):
        effects(True)
        assert "no errors" in ctl("configerrors") or not ctl("configerrors").strip()
    with subtest("unplugged: off, and still off after a reload"):
        power("battery")
        effects(False)
        ctl("reload")
        effects(False)
    with subtest("plugged: back, and still there after a reload"):
        power("ac")
        effects(True)
        ctl("reload")
        effects(True)
    with subtest("a login on battery"):
        power("battery")
        effects(False)
        machine.succeed("sync")
        machine.shutdown()
        machine.start()
        session()
        machine.wait_until_succeeds(user("is-active battery-effects"), timeout=120)
        effects(False)
  '';
}
