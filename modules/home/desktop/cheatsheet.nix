# A keybind cheatsheet in Vicinae's dmenu (SUPER+H), GENERATED from keybinds.lua at runtime so it
# can never drift. The awk parser's rules and why not SUPER+/: docs/notes/desktop/desktop-plumbing.md
{
  config,
  lib,
  osConfig,
  pkgs,
  ...
}:

let
  # Rule 19: everything this module reaches for, named once. deadnix fails the build on an
  # entry that stops being used, so the list cannot rot into a lie (rule 16).
  inherit (pkgs)
    gawk
    libnotify
    writeShellApplication
    writeText
    ;

  vicinae = config.programs.vicinae.package;

  # gestures.lua registers nothing without a touchpad, so its rows show only where there is one.
  hasTouchpad = osConfig.my.touchpad.device != null;

  # The parser. Its rules, and the 2 details that broke earlier versions, are in the notes.
  parser = writeText "keybinds-cheatsheet.awk" ''
    function clean(c) { sub(/^-- ?/, "", c); gsub(/─/, "", c); sub(/^ +| +$/, "", c); return c }
    function short(t) {
      # it cuts only at the 1st ". ", never at ": ", or "Mouse: move…" would become "Mouse"
      if (match(t, /\. /)) t = substr(t, 1, RSTART - 1)
      sub(/[.:]$/, "", t)
      if (length(t) > 66) t = substr(t, 1, 63) "…"
      return t
    }
    function tailcomment(l,   p, best) {
      best = 0; p = index(l, " -- ")
      while (p > 0) { best = p; p = index(substr(l, best + 4), " -- "); if (p > 0) p += best + 3 }
      return best ? substr(l, best + 4) : ""
    }
    function pretty(k,   n, a, i, o, t) {
      n = split(k, a, / *\+ */); o = ""
      for (i = 1; i <= n; i++) {
        t = a[i]
        if      (t == "comma")       t = ","
        else if (t == "period")      t = "."
        else if (t == "mouse_left")  t = "wheel ←"
        else if (t == "mouse_right") t = "wheel →"
        else if (t == "mouse_up")    t = "wheel ↑"
        else if (t == "mouse_down")  t = "wheel ↓"
        else if (t == "mouse:272")   t = "left click"
        else if (t == "mouse:273")   t = "right click"
        else if (t == "mouse:274")   t = "middle click"
        else if (t == "left")  t = "←"; else if (t == "right") t = "→"
        else if (t == "up")    t = "↑"; else if (t == "down")  t = "↓"
        else if (t == "RETURN") t = "Enter"; else if (t == "ESCAPE" || t == "escape") t = "Esc"
        else if (t == "BACKSPACE") t = "Backspace"
        o = (o == "" ? t : o " + " t)
      }
      return o
    }
    function field(l, name,   v) {
      if (!match(l, name " = \"?[A-Za-z0-9]+")) return ""
      v = substr(l, RSTART, RLENGTH); sub(/^.* = "?/, "", v); return v
    }
    function arrow(d) {
      if (d == "horizontal") return "←→"
      if (d == "vertical")   return "↑↓"
      return pretty(d)
    }
    /^[[:space:]]*$/ { inblk = 0; next }
    /hl\.define_submap\(/ { if (match($0, /"[^"]+"/)) submap = substr($0, RSTART + 1, RLENGTH - 2); next }
    /^end\)/ { submap = ""; next }
    /^--/ { if (!inblk) { blk = clean($0); inblk = 1 } next }
    /^[[:space:]]*hl\.bind\(/ {
      inblk = 0
      if (blk != "") { group = blk; blk = "" }
      line = $0
      desc = tailcomment(line); sub(/ +$/, "", desc)
      k = line; sub(/^[^(]*\(/, "", k); sub(/,.*$/, "", k)
      gsub(/mainMod/, "\"SUPER\"", k); gsub(/ *\.\. */, "", k); gsub(/"/, "", k)
      if (k ~ /i$/) sub(/i$/, "1…8", k)
      gsub(/  +/, " ", k); sub(/^ +| +$/, "", k)
      if (desc == "") desc = short(group)
      if (submap != "") desc = "[submap " submap "] " desc
      printf "%-26s  %s\n", pretty(k), desc
    }
    /^hl\.gesture\(/ {
      inblk = 0; blk = ""
      k = field($0, "fingers") " fingers " arrow(field($0, "direction"))
      if (field($0, "mods") != "") k = field($0, "mods") " + " k
      printf "%-26s  %s\n", k, tailcomment($0)
    }
  '';

  cheatsheet = writeShellApplication {
    name = "keybinds-cheatsheet";
    runtimeInputs = [
      gawk
      libnotify
      vicinae
    ];
    text = ''
      src="$HOME/.config/hypr/lua/keybinds.lua"
      files=("$src")
      ${lib.optionalString hasTouchpad ''files+=("$HOME/.config/hypr/lua/gestures.lua")''}
      # It fails LOUDLY: an empty list would lie by saying there are no binds.
      fail() {
        notify-send -u critical -a Keybinds "keybinds-cheatsheet" "$1"
        echo "$1" >&2
        exit 1
      }
      [ -r "$src" ] || fail "could not read $src"
      rows="$(awk -f ${parser} "''${files[@]}")" || fail "the parser failed on ''${files[*]}"
      [ -n "$rows" ] || fail "the parser found no binds in $src"
      # dmenu exits non-zero on Esc too, so a dead server is checked first and named.
      vicinae ping >/dev/null 2>&1 || fail "the Vicinae server is not running (systemctl --user status vicinae)"
      # It only displays: the choice is discarded, since this is a reference, not an action runner.
      printf '%s\n' "$rows" |
        vicinae dmenu -n Keybinds -p "Filter shortcuts" -s "{count} binds" --no-quick-look >/dev/null ||
        true
    '';
  };
in
{
  home.packages = [ cheatsheet ];
}
