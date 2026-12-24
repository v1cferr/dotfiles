# AUDIO: PipeWire plus WirePlumber (in place of PulseAudio/JACK, Bluetooth included), with rtkit
# for real-time priority. No note yet; a speaker's own EQ is a device module (edifier-g1500-max.nix).
{ ... }:

{
  security.rtkit.enable = true;
  services.pulseaudio.enable = false; # PipeWire takes PulseAudio's place
  services.pipewire = {
    enable = true;
    alsa.enable = true;
    alsa.support32Bit = true; # 32-bit apps (games/Wine) play sound
    pulse.enable = true; # compatibility: apps that speak PulseAudio (most of them)
    wireplumber.enable = true;

    # Any output that shows up (BT headset, USB DAC, the G1500 turning on) becomes the default sink,
    # as if picked in pavucontrol (SUPER+S). HDMI is left out: it reappears whenever the monitor wakes.
    # The first seconds after WirePlumber starts are skipped, so boot restores the last choice instead.
    wireplumber.extraScripts."custom/hotplug-default.lua" = ''
      local ready = false
      Core.timeout_add (5000, function () ready = true; return false end)

      SimpleEventHook {
        name = "custom/hotplug-default",
        interests = {
          EventInterest {
            Constraint { "event.type", "=", "node-added" },
            Constraint { "media.class", "=", "Audio/Sink" },
            Constraint { "device.api", "c", "alsa", "bluez5" },
          },
        },
        execute = function (event)
          local name = event:get_properties ()["node.name"]
          if not ready or name == nil or name:find ("hdmi") then
            return
          end
          local om = event:get_source ():call ("get-object-manager", "metadata")
          local metadata = om:lookup { Constraint { "metadata.name", "=", "default" } }
          if metadata then
            metadata:set (0, "default.configured.audio.sink", "Spa:String:JSON",
                Json.Object { ["name"] = name }:to_string ())
          end
        end
      }:register ()
    '';
    wireplumber.extraConfig."90-hotplug-default" = {
      "wireplumber.components" = [
        {
          name = "custom/hotplug-default.lua";
          type = "script/lua";
          provides = "custom.hotplug-default";
        }
      ];
      "wireplumber.profiles".main."custom.hotplug-default" = "required";
    };
  };

  # No text-to-speech daemon (graphical-desktop turns it on); drop this line if Discord /tts or a screen reader is ever needed.
  services.speechd.enable = false;
}
