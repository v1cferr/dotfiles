// The battery's state into what the bar and the Center say: the fill icon, the attention level, the
// time left, the hover lines and the Power page's readings. Pure functions, no Quickshell imports, so qmltestrunner can test them.
// docs/notes/desktop/bar.md#battery
import QtQml

QtObject {
    readonly property int warnAt: 20 // at or under: the pill takes the attention color
    readonly property int critAt: 10 // at or under: the critical color

    // UPower's state names, by their enum value (UPowerDeviceState).
    readonly property var states: ["unknown", "charging", "discharging", "empty", "full", "held", "discharging"]

    // UPower's percentage into 0..100. Quickshell gives 0..1; a raw UPower value is already 0..100.
    function pct(p) {
        const n = Number(p) || 0;
        return Math.max(0, Math.min(100, Math.round(n <= 1 ? n * 100 : n)));
    }

    function stateName(state) {
        return states[state] || "unknown";
    }

    // ok / warn / crit. Only while it drains: a low battery on the charger is already being answered.
    function level(p, charging) {
        if (charging)
            return "ok";
        return p <= critAt ? "crit" : (p <= warnAt ? "warn" : "ok");
    }

    // A Material Symbol: the bolt while charging, the alert when critical, else the fill in 7 bars.
    function icon(p, charging) {
        if (charging) {
            if (p >= 95)
                return "battery_charging_full";
            const steps = [90, 80, 60, 50, 30, 20];
            for (const s of steps)
                if (p >= s)
                    return "battery_charging_" + s;
            return "battery_charging_20";
        }
        if (p <= critAt)
            return "battery_alert";
        if (p >= 95)
            return "battery_full";
        return "battery_" + Math.min(6, Math.floor(p / 100 * 7)) + "_bar";
    }

    // Seconds into "1h52" or "38 min"; "" when UPower does not know yet (0).
    function duration(s) {
        const n = Math.round(Number(s) || 0);
        if (n <= 0)
            return "";
        const m = Math.round(n / 60);
        if (m < 60)
            return m + " min";
        const h = Math.floor(m / 60);
        const r = m % 60;
        return h + "h" + (r < 10 ? "0" : "") + r;
    }

    // The hover's first line: what it is doing and for how long.
    // b: { pct, state (name), onBattery, toEmpty, toFull, watts, health, cycles }
    function status(b) {
        if (b.state === "charging") {
            const t = duration(b.toFull);
            return "Charging" + (t ? " · full in " + t : "");
        }
        if (b.state === "full")
            return "Plugged in · full";
        if (!b.onBattery)
            return "Plugged in · held at " + b.pct + "%";
        const t = duration(b.toEmpty);
        return "On battery" + (t ? " · " + t + " left" : "");
    }
    function lines(b) {
        const out = [status(b)];
        const w = Math.abs(Number(b.watts) || 0);
        if (w >= 0.1)
            out.push((b.onBattery ? "Drawing " : "Charging at ") + w.toFixed(1) + " W");
        const h = Number(b.health) || 0;
        const c = Number(b.cycles) || 0;
        if (h > 0)
            out.push("Health " + Math.round(h) + "%" + (c > 0 ? " · " + c + " cycles" : ""));
        return out;
    }

    // The Power page's four columns, each { label, value, caption, known }. `known` false: the
    // column has no number to show (UPower has not measured it, or the battery does not report it).
    // b: as lines(), plus energy and energyFull (Wh)
    function readings(b) {
        const w = Math.abs(Number(b.watts) || 0);
        const e = Number(b.energy) || 0;
        const full = Number(b.energyFull) || 0;
        const h = Number(b.health) || 0;
        const c = Number(b.cycles) || 0;
        return [
            {
                label: "RATE",
                value: w >= 0.1 ? w.toFixed(1) + " W" : "n/a",
                caption: w < 0.1 ? "idle" : (b.onBattery ? "drawing" : "charging"),
                known: w >= 0.1
            },
            {
                label: "ENERGY",
                value: e > 0 ? e.toFixed(1) + " Wh" : "n/a",
                caption: full > 0 ? "of " + full.toFixed(1) + " Wh" : "no capacity",
                known: e > 0
            },
            {
                label: "HEALTH",
                value: h > 0 ? Math.round(h) + "%" : "n/a",
                caption: h > 0 ? "of the design" : "not reported",
                known: h > 0
            },
            {
                label: "CYCLES",
                value: c > 0 ? "" + c : "n/a",
                caption: c > 0 ? "charge cycles" : "not reported",
                known: c > 0
            }
        ];
    }
}
