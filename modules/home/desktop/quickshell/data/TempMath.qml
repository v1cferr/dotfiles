// The CPU temperature as the bar says it: the average of the last samples, so neither the number nor
// its color flickers, and the level against the sensor's own ceiling. Pure functions, no Quickshell
// imports, so qmltestrunner can test them. docs/notes/desktop/bar.md#temperatures-on-the-laptop
import QtQml

QtObject {
    readonly property int window: 5 // samples: 10 s at the bar's 2 s snapshot

    // The history with one more reading; a missing sensor (0) empties it, never averages in.
    function push(hist, t) {
        const n = Number(t) || 0;
        return n > 0 ? hist.concat([n]).slice(-window) : [];
    }
    function average(hist) {
        return hist.length ? Math.round(hist.reduce((a, b) => a + b, 0) / hist.length) : 0;
    }
    // ok / warn / alert / crit at 70, 80 and 90% of the limit, the cuts of the NixOS Center's tempTone().
    function level(t, limit) {
        const r = t / (limit > 0 ? limit : 100);
        return r >= 0.9 ? "crit" : (r >= 0.8 ? "alert" : (r >= 0.7 ? "warn" : "ok"));
    }
}
