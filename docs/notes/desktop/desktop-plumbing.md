# Desktop plumbing: the polkit agent, XDG associations, the cheatsheet, the clipboard

Small modules whose reasoning is longer than their config.

## The polkit agent

`modules/home/desktop/polkit-agent.nix`. What shows the password dialog when a GRAPHICAL app needs
authorization: mounting another user's disk, writing to a block device, controlling a systemd unit
from the GUI.

**The gap this closes (01/08/2026)**: `polkitd` was running, but there was NO agent at all. The
daemon alone only decides "allowed / not allowed" through the rules; what asks the human for the
password is the agent. Without it, every action requiring `auth_admin` failed SILENTLY: the app
asked for authorization, nobody answered, and the user only saw "permission denied" with no prompt.
Discovered trying to elevate `woeusbgui`, but the hole was general.

**Why hyprpolkitagent**: it is the Hyprland ecosystem's (Qt6/QML), it matches the Qt/Kvantum desktop
here, and upstream already ships a ready systemd unit. It is rewritten in Nix so there is ONE OWNER
(rule 14) instead of depending on the package's file.

**A known trap, `graphical-session.target`**: in many Hyprland+NixOS setups that target stays
INACTIVE and everything depending on it silently does not come up (home-manager#8547). Here it is
active, the same mechanism that raises this repo's `autostart-*` units, so the default `WantedBy`
works. If the autostarts ever stop coming up, this agent stops with them, and the symptom will be
"the password prompt disappeared", which does not look like a target problem.

Three details: `ConditionEnvironment = WAYLAND_DISPLAY` makes it a clean no-op outside a Wayland
session instead of restarting against a display that does not exist; the binary lives in `libexec/`
and not `bin/`, so `getExe` does not find it; and `Slice = session.slice` makes it die with the
session instead of becoming an orphan.

To check: `systemctl --user status hyprpolkitagent`.

## XDG associations

`modules/home/desktop/xdg.nix`. Nothing is INSTALLED here (the Zen package comes from the flake, in
`modules/nixos/`). It only ASSOCIATES: which `.desktop` opens what.

`xdg.mimeApps` writes `~/.config/mimeapps.list` (managed, read-only), and that is what
`xdg-settings get default-web-browser` and the GTK/Electron apps consult. Zen's `.desktop` is
`zen-beta.desktop`. Check with `xdg-mime query default x-scheme-handler/https`.

`home.sessionVariables.BROWSER` closes the case of the terminal apps (git, gh, the `xdg-open` CLI)
that ignore mimeapps and read the env var instead.

**Text and code go to Zed** (VS Code until 06/12/2026). Without those lines a double click fell into Okular (the reader back then), which
claims `text/plain` and markdown in its `.desktop`, or into NOTHING, since json/csv/yaml/toml/py/js had no
handler at all. One oddity worth keeping: `.ts` is `text/vnd.trolltech.linguist`, because
shared-mime-info matches Qt Linguist and not TypeScript.

### `applications.menu`: without it, KDE apps open NOTHING on a double click

KF6 apps (Dolphin, Ark) resolve "who opens this file" through
`KApplicationTrader`, which reads the ksycoca index. And `kbuildsycoca` only discovers the
`.desktop` files by walking the XDG menu (`applications.menu`), so without that file it indexes
ZERO applications and the double click fails in silence, even with a perfectly fine
`mimeapps.list`. The journal says "applications.menu not found in …".

Plasma would bring its own (`plasma-applications.menu`), but here the session is Hyprland, so it
has to be declared. A flat menu (`<All/>`) because the only consumer is the ksycoca index, not a
launcher with categories: Vicinae reads the `.desktop` files directly. If Plasma ever comes in, it
uses the `XDG_MENU_PREFIX=plasma-` prefix and ignores this file, so there is no conflict.

## The keybind cheatsheet

`modules/home/desktop/cheatsheet.nix`. A filterable list of ALL the Hyprland binds, on SUPER+H,
shown in `vicinae dmenu` (rofi until 13/10/2026).

**GENERATED from `keybinds.lua` at RUNTIME, never written by hand**: a duplicated list would become
a lie on the first new bind. The file it reads is `~/.config/hypr/lua/keybinds.lua`, which is a
`mkOutOfStoreSymlink` into the repo, so the cheatsheet even follows a hot-reload edit with no
rebuild.

**Why SUPER+H and not SUPER+/**: Moonlight does NOT send the ABNT2 "/ ?" key (bug #1789, the same
reason as the ScrollLock remap in `keybinds.lua`), so SUPER+/ would die over remote access. H is
free and gets through on any path.

### The awk parser's rules

All dictated by `keybinds.lua`'s real format:

- the GROUP is the first line of the comment block right ABOVE the bind;
- the DESCRIPTION is the comment at the END of the bind's line, falling back to the group's text;
- binds inside `hl.define_submap` get a submap prefix, otherwise `1`/`2`/`Esc` would show up loose
  and meaningless in the list.

On a host with a touchpad it also reads `gestures.lua`, where each `hl.gesture({ ... })` must stay on
ONE line with its comment at the end: fingers, direction and mods come from the table's fields.

Two details that broke earlier versions and are therefore explicit:

1. the comment is found by the LAST `" -- "` on the line, not by a "no hyphen" regex, because
   legitimate descriptions contain a hyphen ("no-op", "qs-restart") and were disappearing;
2. the keys are translated TOKEN BY TOKEN (`comma` to `,`), not with a blind gsub, otherwise the
   "left" inside "mouse_left" would be substituted too.

`short()` cuts only at the first `". "` and never at `": "`, since groups like "Mouse: move /
resize the window" would become the useless "Mouse".

The script fails LOUDLY, with a critical notification, in three cases: the symlink is gone, the
parser printed nothing, or the Vicinae server is down. An empty cheatsheet would lie by saying
"there are no binds", and `dmenu` exits non-zero on Esc too, so a dead server is checked first with
`vicinae ping` instead of being guessed from the exit code. It only DISPLAYS: the choice is
discarded, since it is a reference and not an action runner. The columns line up because Vicinae's
font is `my.fonts.ui`, which is monospace.

## The clipboard

The clipboard HISTORY is Vicinae's since 13/10/2026 (SUPER+SHIFT+V), which replaced cliphist and
its rofi picker: [vicinae.md](vicinae.md). What stays here is what Vicinae does not do: putting the
clipboard on another machine. `wl-clip-persist` also stays, because Vicinae records the history but
does not take over the selection when the app that copied it closes.

### clipboard-push: the clipboard onto a remote host

`modules/home/desktop/clipboard-push.nix`. `clipboard-push [host|local]` (SUPER+ALT+V; with no argument the destination is `workstation`) sends
what is in the clipboard over scp and leaves the ABSOLUTE REMOTE PATH in the clipboard. With `local`
it skips the network and drops the file in `~/.cache/clipboard-push` instead, which is the half the
kitten below uses when the window is not an ssh. It exists for one
workflow: Claude Code running on the FAI workstation over ssh reads THAT machine's filesystem and
cannot see this one's clipboard, so an image only reaches it as a path.

**An image wins, a copied file is the fallback.** `wl-paste --list-types` decides: the first
`image/*` becomes `clip-<timestamp>.<ext>`, and failing that a `file://` URI (what Dolphin leaves
in the clipboard) goes up under its own basename. The URI is percent-decoded, because a name with a
space arrives as `a%20b.png` and would land as a file nobody can find.

**The remote half goes in through ssh's STDIN**, the same trick as `wake-workstation`
([fai-workstation.md](../network/fai-workstation.md)), for the same reason: the workstation is
somebody else's Ubuntu and nothing may be installed on it. That one connection does three things:
it creates `~/.cache/clipboard-push`, deletes what is older than a week, and prints `$HOME`
RESOLVED, which is what scp and the TUI both need, since a `~` pasted into a prompt is not expanded
by whatever reads it. The prune shares the pass on purpose: a drop that only grows, on a machine
that is not mine, is the kind of mess nobody comes back to clean.

**`wl-copy` gets the path with NO trailing newline**, and that is the detail the flow lives on: a
newline pasted into a TUI SUBMITS the prompt instead of typing into it.

The VS Code Remote-SSH flow (the focused window's host as the destination, Ctrl+Shift+V sent to
it, and a `non_consuming` Ctrl+V bind with `--image-only`) left with VS Code on 06/12/2026; it is
in the history of `clipboard-push.nix` and `keybinds.lua`. A bridge for Zed's `ssh://`
projects was not built; SUPER+ALT+V and the kitten below still cover the image-to-path need.

It costs one handshake and not two, because the `workstation` block in `modules/home/shell/ssh.nix` sets
`ControlMaster auto`: the scp reuses the master the ssh above opened. And the image is not lost when
the path takes its place in the clipboard, since Vicinae's history still holds it, one SUPER+SHIFT+V
away.

### ctrl+shift+v decides, and the kitten is how

`modules/home/shell/kitty/smart-paste.py`, bound to `ctrl+shift+v` in `modules/home/shell/kitty.nix`. Two keys for
one intention was the wrong shape: push with SUPER+ALT+V, then paste, and remember which window was
an ssh and which was not. The terminal already knows, so the kitten asks it.

**The divergence is narrow ON PURPOSE.** Only an IMAGE in the clipboard takes the new path, and
everything else falls through to kitty's own paste, with the bracketed paste, the `paste_actions`
filters and the large-paste confirmation that come with it. The most used key on this machine is the
wrong place to reimplement pasting. SUPER+ALT+V is still what pushes a copied FILE, which the kitten
ignores deliberately.

**The destination comes from the window's FOREGROUND PROCESS** (`window.child.foreground_processes`,
the same data `kitty @ ls` prints). An `ssh` there means the destination is its host, parsed by
skipping the flags that swallow the next argument, where the test is the LAST letter: that is what
tells `-p 22`, a value follows, from `-p22`, attached. Anything else means `local`. What this cannot
see: an ssh started INSIDE the session (a second hop, tmux) and the `cesar` alias, whose
`RemoteCommand` is exactly why scp needs the `cesar-cmd` twin ([ssh.md](../network/ssh.md)).

**It never blocks kitty**, and this is the part that is easy to get wrong: `handle_result` runs IN
the kitty process, so a blocking scp would freeze the whole terminal for as long as the transfer
lasts, and for 14 s with the VPN down (`ConnectTimeout 7`, two attempts). The child is spawned
instead, and `boss.monitor_pid` does the paste when it dies. `no_ui=True` on the handler is what
keeps an overlay window from flashing: with it kitty skips `main()` and calls the handler in
process. `main()` still has to EXIST, since the loader reads it unconditionally.

**The paste targets the window the key was pressed in**, never the active one. After a transfer of a
couple of seconds those are not necessarily the same window, and a path pasted into whatever was
switched to in the meantime is worse than no paste at all.

**ctrl+alt+v stays bound to the plain paste**, because a kitten that breaks takes ctrl+shift+v down
with it, and rule 15's point about an automation with no fallback holds for a keystroke too.

MEASURED on 14/09/2026, driving a throwaway kitty over its own remote control: text pasted
unchanged; an image in a window running `ssh workstation` arrived on the workstation and pasted as
`/home/v1cferr/.cache/clipboard-push/clip-<stamp>.png`; the same image in a local shell landed in
`~/.cache` and pasted the local path. A Wayland trap showed up in the harness and not in the
feature: an UNFOCUSED window gets no selection offer, so `get_clipboard_string()` there is empty and
even kitty's own `paste_from_clipboard` pastes nothing.

**The launcher** on SUPER+Q is Vicinae: [vicinae.md](vicinae.md).
