// A finger BESIDE the password: its own PAM service (pam_fprintd alone, quickshell-fprint), so the
// field never waits for the reader nor the reader for the field. Used by the lock and the vault card.
// docs/notes/hardware/fingerprint.md
import Quickshell.Services.Pam
import QtQuick

Item {
    id: finger

    property string service: "" // empty: this host has no reader, and nothing runs
    property bool wanted: false // the caller's "a finger may unlock now"
    // pam_fprintd gives 3 tries in 30 s. autoRetry re-arms after that (the lock: a suspend kills the
    // attempt in flight); without it, start() is the caller's to call again (the vault card's Enter).
    property bool autoRetry: false
    readonly property bool active: pam.active
    readonly property bool available: finger.service !== ""
    signal matched

    function start() {
        if (finger.wanted && finger.available && !pam.active)
            pam.start();
    }

    onWantedChanged: {
        if (finger.wanted)
            finger.start();
        else if (pam.active)
            pam.abort();
    }

    PamContext {
        id: pam
        config: finger.service || "login"
        configDirectory: "/etc/pam.d"
        onCompleted: result => {
            if (result === PamResult.Success && finger.wanted)
                finger.matched();
            else if (finger.autoRetry && finger.wanted)
                retry.start();
        }
    }

    // A pause between attempts: after a resume the reader is back only seconds later.
    Timer {
        id: retry
        interval: 3000
        onTriggered: finger.start()
    }
}
