# LIMINE: the bootloader, under Secure Boot with the EXISTING sbctl keys and an enrolled, hashed
# config. The trust chain: docs/notes/boot-and-storage/boot.md
{
  config,
  lib,
  pkgs,
  ...
}:

let
  cfg = config.my.boot;
  p = cfg.themePackage.preset;
  windows = config.my.boot.windows.efiPartUuid; # set by the host, null = no entry
  macos = config.my.boot.macos.efiPartUuid; # the same, for OpenCore on the macOS USB stick
in
{
  options.my.boot.windows.efiPartUuid = lib.mkOption {
    type = lib.types.nullOr lib.types.str;
    default = null;
    example = "8f36a7a5-a54c-4c78-9d3d-1202514df9be";
    description = "GPT PARTUUID of the ESP holding Windows Boot Manager. Set by the host; null = no entry.";
  };

  options.my.boot.macos.efiPartUuid = lib.mkOption {
    type = lib.types.nullOr lib.types.str;
    default = null;
    example = "31ced671-a398-457a-9995-716ef8fe2009";
    description = "GPT PARTUUID of the macOS USB stick's ESP (OpenCore, signed with our sbctl keys). Set by the host; null = no entry.";
  };

  config = {
    # 1 s, not the default 5: still long enough to tap a key and stop on the menu.
    boot.loader.timeout = 1;

    boot.loader.limine = {
      enable = true;
      package = pkgs.unstable.limine; # layer 2: the newest release (12.9 vs stable's 12.5)
      maxGenerations = 5; # rollback depth; 10 until 04/12/2026, fewer pins less of the store

      # Forces enrollConfig, validateChecksums, panicOnChecksumMismatch and the editor OFF. Key
      # generation and enrollment stay OFF: the keys in /var/lib/sbctl are the ones in the firmware.
      secureBoot.enable = true;

      style = {
        wallpapers = [ "${cfg.themePackage}/limine/wallpaper.png" ];
        wallpaperStyle = "centered";
        backdrop = p.bg; # the same color around the canvas if the firmware picks another mode
        interface = {
          resolution = "1920x1080";
          # NO custom branding on purpose: Limine's own line appends ", Secure Boot)" only when the
          # FIRMWARE reports it active (menu.c), the one runtime indicator this menu can honestly show.
          brandingColor = p.dim;
          helpColor = p.dim;
          helpColorBright = p.accent;
        };
        graphicalTerminal = {
          font.scale = "2x2"; # the built-in 8x16 font is unreadable at 1080p without it
          palette = lib.concatStringsSep ";" [
            p.track
            p.red
            p.green
            p.yellow
            p.blue
            p.magenta
            p.cyan
            p.subtext
          ];
          brightPalette = lib.concatStringsSep ";" [
            p.dim
            p.red
            p.green
            p.yellow
            p.accent
            p.magenta
            p.cyan
            p.text
          ];
          foreground = p.subtext;
          brightForeground = p.text;
          background = "ff${p.bg}"; # fully transparent: the cells must not paint over the logo
          brightBackground = p.track;
          margin = 0;
          marginGradient = 0;
        };
      };

      # CHAINLOAD, not efi_boot_entry: that one sets BootNext and reboots, so it depends on the NVRAM
      # entry and costs a POST. The firmware still verifies bootmgfw.efi against db (Microsoft CA).
      extraEntries =
        lib.optionalString (windows != null) ''
          /Windows 11
              comment: Windows Boot Manager on its own disk
              protocol: efi
              path: guid(${windows}):/EFI/Microsoft/Boot/bootmgfw.efi
        ''
        # OpenCore chainloaded the same way; with the stick unplugged Limine reports the missing
        # partition and returns to the menu. Lab: ~/Projects/Local/macos-kvm-lab.
        + lib.optionalString (macos != null) ''
          /macOS Tahoe
              comment: OpenCore on the macOS USB stick
              protocol: efi
              path: guid(${macos}):/EFI/BOOT/BOOTx64.efi
        '';
    };
  };
}
