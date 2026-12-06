# MANGOHUD: the overlay's config only; the INJECTION comes from `MANGOHUD=1` (umu-games, Hydra).
# What stays EMPTY on the Arc's xe driver: docs/notes/apps/apps-and-mime.md
{ config, ... }:

{
  programs.mangohud = {
    enable = true;

    settings = {
      # FPS plus frametime.
      fps = true; # frames per second
      frametime = true; # frame time (ms)
      frame_timing = true; # a frametime graph
      histogram = true; # a frametime histogram

      # CPU.
      cpu_stats = true; # total usage (%)
      cpu_temp = true; # temperature
      cpu_power = true; # draw in W (RAPL, it works on the i5-11400)
      cpu_mhz = true; # the current clock
      core_load = true; # usage per core
      cpu_load_change = true; # it colors the number according to the load

      # GPU. power/fan/mem_temp can stay EMPTY on xe; left on for a future kernel.
      gpu_stats = true; # usage (%)
      gpu_temp = true; # the core's temperature
      gpu_mem_temp = true; # the VRAM's temperature (the sensor exists; on xe it can stay empty)
      gpu_core_clock = true; # the core's clock
      gpu_mem_clock = true; # the VRAM's clock
      gpu_power = true; # draw in W (xe does not expose it today, so it can stay empty)
      gpu_fan = true; # the fan's RPM (Arc support uncertain, so it can stay empty)
      vram = true; # VRAM used
      gpu_name = true; # the card's name
      gpu_load_change = true; # it colors according to the load

      # Memory and disk I/O.
      ram = true; # RAM used (the system's total)
      procmem = true; # RAM used by the game's process alone
      swap = true; # swap usage
      io_read = true; # disk reads (MiB/s)
      io_write = true; # disk writes (MiB/s)

      # App and driver info.
      vulkan_driver = true; # the Vulkan driver in use
      engine_version = true; # the engine (DXVK/VKD3D/…)
      wine = true; # the Wine/Proton version
      resolution = true; # the render resolution
      throttling_status = true; # it warns if there is thermal/power throttling
      time = true; # a clock in the overlay (useful for screenshots/recordings)

      # Appearance and position.
      position = "top-left"; # the overlay's corner
      font_size = 20; # the font size
      background_alpha = 0.4; # the background's transparency
      round_corners = 8; # rounded corners
      table_columns = 3; # the table's columns

      # The show/hide toggle.
      toggle_hud = "Shift_R+F12";

      # Frametime logging: no output_folder means the toggle shows its red dot and writes nothing.
      output_folder = "${config.home.homeDirectory}/.local/state/mangohud"; # where the CSVs land
      log_interval = 0; # every frame, so 1%/0.1% lows and spikes are real
      toggle_logging = "Shift_L+F2"; # start/stop a recording
    };
  };

  # MangoHud does not create a missing output folder.
  systemd.user.tmpfiles.rules = [ "d %h/.local/state/mangohud 0755 - - -" ];
}
