# The desktop: Hyprland, autologin, portals, keyring

`modules/nixos/desktop/desktop.nix`. A Wayland compositor; Xwayland covers X11 apps. The greeter
is the host's choice: on the desk greetd launches the Hyprland session and logs in by itself,
from `modules/nixos/desktop/greetd-autologin.nix` ([0023](../../decisions/0023-greetd-instead-of-lightdm.md)).

Careful: in a Wayland session the keyboard and the monitors do NOT come from the system's
xkb/xrandr. They are Hyprland config (`input.kb_layout` for ABNT2 and the `monitor=` lines for the
arrangement and the primary). The system's xkb here only covers the greeter and Xwayland apps.

`NIXOS_OZONE_WL = "1"` makes Electron/Chromium apps (Orca, chrome, Claude Desktop) run
natively on Wayland instead of Xwayland. Only apps built on nixpkgs' Electron wrapper read it:
Claude Desktop (a repacked .deb) gets `--ozone-platform=wayland` from its overlay in
`flake/overlays.nix`, or its menus become Xwayland windows that the window glass covers.

## Autologin, and why it is not laziness

Sunshine (remote access) captures a LIVE graphical session, so with nobody logged in there is no
compositor to stream. With autologin the session comes up at boot, `graphical-session.target`
activates, and Sunshine (`autoStart`) comes up with it, so you can connect from Moonlight without
anybody touching the machine.

The autologin is greetd's `initial_session`, which runs ONCE per greetd start: the boot, and a log
out. The power menu's log out runs the host's `session-logout`, which starts the system unit
`greetd-relogin`: it ends the session, waits for it to close and restarts greetd, so the autologin
brings a fresh session back LOCKED, and the lockscreen (with its cards on both monitors) is the only
thing that asks for the password. A polkit rule lets only this user start only that unit.

A CRASH does not restart greetd, on purpose, so a session that cannot start never loops: tuigreet,
a text greeter on tty1, asks for the login, and that session locks at start too. LightDM's
fallback was an X11 greeter that hung on the Arc on 11/12/2026 and froze the screen (0023).

`defaultSession` is a display-manager assertion and what GDM on the t480s offers first. greetd does
not read it: its command is in `greetd-autologin.nix`.

**The security trade**: the boot lands in an UNLOCKED session. The mitigation is hypridle locking
at 5 min (`modules/home/desktop/lockscreen/default.nix`) plus remote access only through WireGuard. If you want it
locked right at boot, an `exec-once` of hyprlock in the autostart does it.

## The portals

`programs.hyprland` already enables `xdg.portal` plus `portal-hyprland` (screencast). Three more are
added:

- **portal-gtk** serves `org.freedesktop.appearance` (color-scheme), which is how Electron and
  Chromium apps (Orca, chrome) go dark along with the system.
- **portal-wlr** implements the Screenshot interface. portal-hyprland 1.3.12 only DECLARES it and
  then answers "Unknown method", which is why flameshot v14 gave "Unable to capture screen". It is
  the same portal that was on Arch: wlroots' screencopy. See [`flameshot.md`](../apps/flameshot.md).
- **portal-kde** draws the open/save dialog (FileChooser), the same widget as Dolphin with the
  same Places. It used to be gtk's. On 12/12/2026 portal-gtk hung after 16 h up: it still took
  the request (it logged it), but no window ever opened, so "Send files" in ZapFast did nothing, and
  the same went for every app that asks the portal. Nothing in the journal said why, and restarting
  it fixed it. Moving FileChooser off gtk takes the part that hung out of that path, and the KDE
  frameworks were already on the system for Dolphin.

The routing is explicit: Screenshot goes to `wlr`, FileChooser to `kde`, and the rest follows the
default (hyprland for ScreenCast and GlobalShortcuts, gtk for appearance).

If a dialog stops opening again, test the portal on its own, with no app in the way:
`gdbus call --session --dest org.freedesktop.portal.Desktop --object-path
/org/freedesktop/portal/desktop --method org.freedesktop.portal.FileChooser.OpenFile "" test "{}"`.
If no window shows up, look at the backend's journal, then `systemctl --user restart` that backend
(`xdg-desktop-portal-kde` or `-gtk`).

## The keyring, and the autologin interaction

gnome-keyring provides `org.freedesktop.secrets`, where apps store secrets: git through libsecret,
NetworkManager, Chrome, Spotifast, Dropbox.

MIND THE AUTOLOGIN. greetd's `initial_session` does NOT type a password, so `pam_gnome_keyring`
NEVER receives an authtok, which means the auto-unlock does NOT come from PAM.

### Electron finds it through a legacy variable (22/11/2026)

Electron picks its secret backend (`safeStorage`, Chromium's os_crypt) from the desktop it
detects, and `XDG_CURRENT_DESKTOP=Hyprland` matches no case. It falls back to `basic_text` and the
app shows "An OS keyring couldn't be identified" or "your sign-in won't be saved", with the
keyring up and unlocked the whole time.

Before 22/11/2026 the cure was one flag per app (`--password-store=gnome-libsecret`), which every
new Electron app had to rediscover. Now the SESSION carries `GNOME_DESKTOP_SESSION_ID`, declared
in `modules/nixos/desktop/desktop.nix`: when `XDG_CURRENT_DESKTOP` matches nothing, Chromium's
`GetDesktopEnvironment` still reads that old variable and lands on GNOME, which means
`gnome_libsecret`. The value is the one GNOME itself exported for years. Measured with a bare
Electron 43 printing `safeStorage.getSelectedStorageBackend()`: `basic_text` without it,
`gnome_libsecret` with it. Re-measured on 26/11/2026 with Electron 45.3.4, the newest in
nixpkgs-unstable: still `basic_text` without it. Chromium's newer async os_crypt maps an unknown
desktop to the Secret Service, but Electron's `safeStorage` does not use it yet. Re-measure on
Electron bumps before dropping the variable.

Why this variable and not `XDG_CURRENT_DESKTOP=Hyprland:GNOME`, which measured the same: the
portals and the `OnlyShowIn=GNOME` autostart entries also read `XDG_CURRENT_DESKTOP`, and this
one has only two other readers here. Qt only reads it when `XDG_CURRENT_DESKTOP` is empty.

The other reader is xdg-utils' `xdg-open`, which takes its GNOME branch and opens files through
`gio`. Without `gio` on the PATH every file open failed with exit 3 (PDFs from ZapFast, 26/11/2026),
so `desktop.nix` ships `glib` for it.

It is a session variable, so it reaches a NEW login, not the running one.

### The unlock: a TPM-sealed password (04/10/2026)

`modules/home/desktop/keyring.nix`. The "Login" keyring has a REAL password, and a copy of it is
sealed in the TPM with `systemd-creds --user` (`host+tpm2`, PCR7, the Secure Boot policy). The
three bus names the daemon owns (`org.freedesktop.secrets`, `org.gnome.keyring`,
`org.freedesktop.impl.portal.Secret`) get a service file in `$XDG_DATA_HOME/dbus-1/services`,
which wins over the system copies and points at `gnome-keyring-tpm.service`. That unit decrypts
the blob and starts the daemon with `--unlock`, so whichever app touches the keyring FIRST gets it
already open, and there is no race against an autostarted app.

- **The blob** is STATE (rule 6) at `~/.local/state/keyring/login.cred`. It only opens on this
  TPM, for this user, in this Secure Boot state.
- **Sealing**: change the password in Seahorse, then run `keyring-tpm-seal` and type the same one.
- **When PCR7 changes** (new Secure Boot keys, a dbx update), the decrypt fails and the unit starts
  the daemon LOCKED, logging a warning. The usual prompt asks once; reseal and it is silent again.
  The secrets are never lost, only the convenience.
- **What it buys**: the NVMe has no LUKS, so an empty password left every secret in plain text on
  the disk and in any copy of it. Now the file is encrypted and the key is in the TPM.
- **What it does not buy**: anyone with the running, logged-in session can read the secrets, the
  same as before. The protection is at rest.

Verified in an isolated D-Bus session first: the right password opens it, a wrong or empty one
leaves the daemon running and locked.

### Rejected

- **An empty password** (the setup until 04/10/2026). No prompt, but the keyring is stored in
  plain text on a disk without LUKS. It also drifted once: the password came back without anyone
  noticing, and VS Code started asking.
- **hyprlock unlocking it** (`security.pam.services.hyprlock.enableGnomeKeyring`). Known broken on
  NixOS: the [Discourse thread](https://discourse.nixos.org/t/automatically-unlock-gnome-keyring-with-hyprlock/54166)
  ends with people typing the password twice.
- **A greeter with a password login**: it breaks Sunshine at boot, see the autologin section.
- **LUKS with a TPM unlock** would protect the whole disk, and an empty keyring password would then
  be harmless. It needs a reinstall or a conversion, a project of its own.
- **26.11's `services.oo7` module** in place of the hand-written unit (compared on 04/12/2026). It
  turns on `pam.services.login.oo7`, which the autologin plus TPM unlock exists to avoid; it adds
  `wantedBy = default.target` as a second starter next to D-Bus activation (rule 15); it brings
  `oo7-portal`; and it takes the release's 0.7.1 over unstable's 0.7.3. Matching today's behavior
  would take three overrides plus the `ImportCredential`, so the unit stays. NixOS 26.11 still only
  collects `lib/systemd/user`, and oo7 ships its unit in `share/`, which is why it is copied.

A login typed into tuigreet goes through greetd's PAM (the `login` stack), which gets the password
but has no keyring module either; the TPM seal unlocks it the same way. `seahorse` is the "Passwords and Keys"
GUI, to manage or change the keyring's password.

## The lockscreen's PAM

`security.pam.services.quickshell-lock = { }` exists so the QML lock can authenticate the user's
password, and `security.pam.services.hyprlock = { }` so its fallback can. WITHOUT them the lock does
not unlock and it LOCKS YOU OUT. The package and config belong to the
user (`modules/home/desktop/lockscreen/default.nix`); here it is only the PAM service, which is system level. The
empty attrset means it inherits the default login stack.
