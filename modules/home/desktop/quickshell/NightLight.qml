pragma Singleton
// The NIGHT LIGHT as the shell knows it: the color on screen, the one the curve wants now, and
// whether a hand set it. `night-light` (hyprsunset.nix) owns the truth and says it here over the
// OSD's IPC; a slider asks that same script. docs/notes/desktop/nixos-center.md#the-levels
import Quickshell
import QtQuick
import "data"

Singleton {
    id: root
    property bool known: false // the script has spoken: until then there is nothing to show
    property int kelvin: 6500
    property int curve: 6500
    property bool held: false // set by hand, until the night ends
    readonly property bool neutral: root.kelvin >= math.neutral
    readonly property real level: math.frac(root.kelvin)
    readonly property real curveLevel: math.frac(root.curve)
    WarmthMath {
        id: math
    }

    function said(kelvin, curve, held) {
        root.curve = curve;
        root.known = true;
        if (root.wanted >= 0) // the hand is still on it, and ahead of this answer
            return;
        root.kelvin = kelvin;
        root.held = held;
    }
    // A slider's: the script is asked at most every 80 ms, with where the hand is by then.
    property int wanted: -1
    function set(frac) {
        root.wanted = math.kelvin(frac);
        root.kelvin = root.wanted; // the slider follows the hand, the script the slider
        root.held = true;
        if (!send.running)
            send.start();
    }
    function toggle() {
        Quickshell.execDetached(["night-light", "toggle"]);
    }
    function auto() {
        Quickshell.execDetached(["night-light", "auto"]);
    }
    Timer {
        id: send
        interval: 80
        onTriggered: {
            Quickshell.execDetached(["night-light", "set", "" + root.wanted]);
            root.wanted = -1;
        }
    }
    // A shell that just started asks once, when the IPC the answer comes through is up.
    Timer {
        interval: 1000
        running: true
        onTriggered: Quickshell.execDetached(["night-light", "sync"])
    }
}
