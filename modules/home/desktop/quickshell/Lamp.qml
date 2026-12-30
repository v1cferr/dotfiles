pragma Singleton
// The LAMP behind the desk's panels, over DDC: its level, the one the curve wants now, and whether
// a hand set it. `backlight` (backlight.nix) owns the truth and says it here over the OSD's IPC. A
// host without that command never speaks, and the brightness stays Backlight.qml's.
// docs/notes/desktop/nixos-center.md#the-levels
import Quickshell
import QtQuick

Singleton {
    id: root
    property bool known: false
    property int level: 0 // 0..100, the monitor's own number
    property int curve: 0
    property bool held: false // set by hand, until the night ends
    readonly property int lowest: 5 // the script's floor too

    function said(level, curve, held) {
        root.curve = curve;
        root.known = true;
        if (settle.running) // the hand is still on it, and ahead of this answer
            return;
        root.level = level;
        root.held = held;
    }
    // A slider's. The panels are told only when the hand RESTS: each write is a command to the
    // monitor, about 160 ms for both, and not one to repeat along a drag.
    function set(frac) {
        root.level = Math.max(root.lowest, Math.min(100, Math.round(frac * 100)));
        root.held = true;
        settle.restart();
    }
    function auto() {
        settle.stop();
        Quickshell.execDetached(["backlight", "auto"]);
    }
    Timer {
        id: settle
        interval: 200
        onTriggered: Quickshell.execDetached(["backlight", "set", "" + root.level])
    }
    // A shell that just started asks once, when the IPC the answer comes through is up.
    Timer {
        interval: 1000
        running: true
        onTriggered: Quickshell.execDetached(["backlight", "sync"])
    }
}
