# THE LOCK DRILL: the lockscreen module in a real Hyprland session, with a lid to close and a suspend
# that only writes down whether the lock was up. What it proves: docs/notes/desktop/lockscreen.md#testing
{ inputs, pkgs }:

let
  inherit (pkgs)
    coreutils
    hyprlock
    python3
    writeShellScript
    writers
    ;
  hyprland = pkgs.unstable.hyprland;

  # A lid switch logind takes for a real one: `echo 1 >/run/lid` shuts it, `echo 0` opens it.
  lid = writers.writePython3Bin "fake-lid" { libraries = [ python3.pkgs.evdev ]; } ''
    import os

    from evdev import UInput, ecodes

    os.mkfifo("/run/lid")
    device = UInput({ecodes.EV_SW: [ecodes.SW_LID]}, name="Lid Switch")
    while True:
        with open("/run/lid") as asked:
            device.write(ecodes.EV_SW, ecodes.SW_LID, int(asked.read()))
        device.syn()
  '';

  # What the machine would have slept with: logind's own path up to here, then no sleep at all.
  fakeSuspend = writeShellScript "fake-suspend" ''
    export XDG_RUNTIME_DIR=/run/user/1000
    ${hyprland}/bin/hyprctl -i 0 locked >>/run/slept
  '';
in
pkgs.testers.runNixOSTest {
  name = "vm-lock";
  nodes.machine =
    { lib, ... }:
    {
      imports = [ inputs.home-manager.nixosModules.home-manager ];

      # What the module reads from its host; the real hold has its own drill, vm-power.
      options.my.power.balancedOnBattery = lib.mkEnableOption "the t480s's rule" // {
        default = true;
      };

      config = {
        programs.hyprland = {
          enable = true;
          package = hyprland;
        };
        virtualisation = {
          cores = 2;
          memorySize = 2048;
          qemu.options = [ "-vga none -device virtio-gpu-pci" ];
        };

        # The t480s's lid on AC, which is what a VM with no battery is on.
        services.logind.settings.Login = {
          HandleLidSwitch = "suspend";
          HandleLidSwitchExternalPower = "lock";
          HoldoffTimeoutSec = 0; # logind ignores the lid for 30 s after a boot
        };
        systemd.services.fake-lid = {
          wantedBy = [ "multi-user.target" ];
          serviceConfig.ExecStart = lib.getExe lid;
        };
        boot.kernelModules = [ "uinput" ];
        systemd.services.systemd-suspend.serviceConfig.ExecStart = [
          ""
          fakeSuspend
        ];

        security.pam.services.hyprlock = { };
        users.users.alice = {
          isNormalUser = true;
          uid = 1000;
        };
        services.getty.autologinUser = "alice";
        programs.bash.loginShellInit = ''
          [ "$(tty)" != /dev/tty1 ] || exec Hyprland >/tmp/hyprland.log 2>&1
        '';
        # The Idle tile was left OFF before this boot.
        systemd.tmpfiles.rules = [
          "d /home/alice/.local 0755 alice users"
          "d /home/alice/.local/state 0755 alice users"
          "f /home/alice/.local/state/hypridle-off 0644 alice users"
        ];

        home-manager.extraSpecialArgs = { inherit inputs; };
        home-manager.users.alice =
          { config, lib, ... }:
          {
            imports = [ ../modules/home/desktop/lockscreen ];
            options.my = {
              theme = lib.mkOption { type = lib.types.anything; };
              wallpaper = lib.mkOption { type = lib.types.anything; };
              glance = lib.mkOption { type = lib.types.anything; };
            };
            config = {
              home.stateVersion = "26.05";
              programs.git.settings.user.name = "Alice"; # the lock's signature reads it
              my = {
                theme = {
                  rounding = 12;
                  palette = lib.genAttrs [
                    "bg"
                    "text"
                    "surface"
                    "border"
                    "accent"
                    "red"
                    "yellow"
                  ] (_: "7aa2f7");
                };
                wallpaper = {
                  skwd = null;
                  animated = "";
                };
                glance.feed = coreutils;
                lockscreen = {
                  atLogin = false;
                  screenOffAfter = 330;
                };
              };
              # The real listeners, at seconds instead of minutes.
              xdg.configFile."hypr/hypridle.conf".text = lib.mkForce (
                lib.replaceStrings [ "timeout=300" "timeout=330" ] [ "timeout=4" "timeout=8" ] (
                  lib.hm.generators.toHyprconf { attrs = config.services.hypridle.settings; }
                )
              );
              # The fallback stands in for the QML lock, as slow as that one was on 26/12/2026.
              systemd.user.services.lockscreen.Service.ExecStart = lib.mkForce (
                toString (
                  writeShellScript "slow-lock" ''
                    ${coreutils}/bin/sleep 1.2
                    exec ${lib.getExe hyprlock}
                  ''
                )
              );
              systemd.user.services.power-idle = {
                Unit.PartOf = [ "hypridle.service" ];
                Service.ExecStart = "${coreutils}/bin/sleep infinity";
              };
              xdg.configFile."hypr/hyprland.lua".text = ''
                hl.on("hyprland.start", function()
                  hl.exec_cmd("systemctl --user import-environment HYPRLAND_INSTANCE_SIGNATURE WAYLAND_DISPLAY && systemctl --user start drill-session.target")
                end)
              '';
              systemd.user.targets.drill-session.Unit.BindsTo = [ "graphical-session.target" ];
            };
          };
      };
    };

  testScript = ''
    MARK = "/home/alice/.local/state/hypridle-off"


    def alice(cmd):
        # Not `systemctl -M alice@`: that opens a second session, and logind would signal both.
        env = "XDG_RUNTIME_DIR=/run/user/1000 DBUS_SESSION_BUS_ADDRESS=unix:path=/run/user/1000/bus"
        return f"runuser -u alice -- env {env} {cmd}"


    def user(cmd):
        return alice(f"systemctl --user {cmd}")


    def active(unit):
        return machine.execute(user(f"is-active {unit}"))[0] == 0


    LOCKED = alice("hyprctl -i 0 locked") + " | grep -qw true"


    def locked():
        return machine.execute(LOCKED)[0] == 0


    def expect_lock():
        machine.wait_until_succeeds(LOCKED, timeout=15)
        assert active("lockscreen")
        count = machine.succeed("pgrep -xc hyprlock").strip()
        assert count == "1", f"{count} locks at once"
        return machine.succeed(user("show lockscreen -p MainPID --value")).strip()


    def unlock():
        machine.succeed("pkill -USR1 -x hyprlock")
        machine.wait_until_fails(LOCKED, timeout=10)
        machine.wait_until_fails(user("is-active lockscreen"), timeout=10)


    def suspend():
        """Through logind; returns what `hyprctl locked` said as the machine went down."""
        machine.succeed("rm -f /run/slept", "systemctl suspend")
        machine.wait_until_succeeds("test -s /run/slept", timeout=15)
        return machine.succeed("cat /run/slept").strip()


    def screen_on():
        return "dpmsStatus: 1" in machine.succeed(alice("hyprctl -i 0 monitors"))


    machine.wait_for_unit("multi-user.target")
    machine.wait_until_succeeds(user("is-active graphical-session.target"), timeout=90)
    machine.sleep(6)  # past both idle timeouts

    with subtest("the tile left off: no idle daemon, no lock at login, no lock on idle"):
        assert not active("hypridle")
        assert not locked() and not active("lockscreen")

    with subtest("tile off: the lid on AC locks, and a second request is not a second lock"):
        machine.succeed("echo 1 >/run/lid")
        first = expect_lock()
        machine.succeed("echo 0 >/run/lid", "loginctl lock-sessions")
        machine.sleep(2)
        assert expect_lock() == first
        unlock()

    with subtest("tile off: a suspend waits for the lock, and the wake turns the screen on"):
        said = suspend()
        assert said == "true", f"slept with locked={said}"
        expect_lock()
        machine.succeed(alice("hyprctl -i 0 dispatch 'hl.dsp.dpms({ action = \"disable\" })'"))
        assert not screen_on()
        assert suspend() == "true"  # already locked: nothing to wait for, no second lock
        expect_lock()
        machine.wait_until_succeeds(alice("hyprctl -i 0 monitors") + " | grep 'dpmsStatus: 1'", timeout=10)

    with subtest("the listener restarted while locked keeps the lock, and the next suspend still waits"):
        machine.succeed(user("restart lockscreen-on-request"))
        expect_lock()
        unlock()
        assert not active("hypridle")
        said = suspend()
        assert said == "true", f"slept with locked={said}"
        unlock()

    with subtest("tile on: idle locks, holds and turns the screen off, and input undoes the last two"):
        machine.succeed(f"rm {MARK}", user("start hypridle"))
        expect_lock()
        assert active("power-idle")
        machine.wait_until_fails(alice("hyprctl -i 0 monitors") + " | grep 'dpmsStatus: 1'", timeout=15)
        machine.send_key("shift")
        machine.wait_until_succeeds(alice("hyprctl -i 0 monitors") + " | grep 'dpmsStatus: 1'", timeout=10)
        machine.wait_until_fails(user("is-active power-idle"), timeout=10)

    with subtest("Sunshine's guard: no idle lock during a stream, an explicit one still works"):
        machine.succeed(user("stop hypridle"))
        unlock()
        machine.sleep(6)
        assert not locked() and not active("lockscreen") and not active("power-idle")
        machine.succeed("loginctl lock-sessions")
        expect_lock()
  '';
}
