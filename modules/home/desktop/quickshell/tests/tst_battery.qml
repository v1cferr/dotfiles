// BatteryMath: the pill's icon and level, the time left, the hover lines, the Power page's readings.
import QtQuick
import QtTest
import "../data"

TestCase {
    name: "Battery"

    BatteryMath {
        id: m
    }

    function test_pct_takes_both_scales() {
        compare(m.pct(0.79), 79);
        compare(m.pct(79), 79);
        compare(m.pct(1), 100);
        compare(m.pct(-3), 0);
        compare(m.pct(undefined), 0);
    }
    function test_level_only_while_draining() {
        compare(m.level(79, false), "ok");
        compare(m.level(20, false), "warn");
        compare(m.level(10, false), "crit");
        compare(m.level(5, true), "ok");
    }
    function test_icon() {
        compare(m.icon(100, false), "battery_full");
        compare(m.icon(79, false), "battery_5_bar");
        compare(m.icon(18, false), "battery_1_bar");
        compare(m.icon(7, false), "battery_alert");
        compare(m.icon(79, true), "battery_charging_60");
        compare(m.icon(12, true), "battery_charging_20");
        compare(m.icon(97, true), "battery_charging_full");
    }
    function test_duration() {
        compare(m.duration(0), "");
        compare(m.duration(38 * 60), "38 min");
        compare(m.duration(112 * 60), "1h52");
        compare(m.duration(3600 * 2 + 5 * 60), "2h05");
    }
    function test_state_names() {
        compare(m.stateName(1), "charging");
        compare(m.stateName(5), "held");
        compare(m.stateName(42), "unknown");
    }
    function test_lines() {
        const l = m.lines({ pct: 79, state: "discharging", onBattery: true, toEmpty: 112 * 60, watts: 9.8, health: 81.6, cycles: 252 });
        compare(l[0], "On battery · 1h52 left");
        compare(l[1], "Drawing 9.8 W");
        compare(l[2], "Health 82% · 252 cycles");
        const held = m.lines({ pct: 80, state: "held", onBattery: false, watts: 0, health: 0 });
        compare(held.length, 1);
        compare(held[0], "Plugged in · held at 80%");
        compare(m.status({ state: "charging", toFull: 1800 }), "Charging · full in 30 min");
    }
    function test_readings() {
        const r = m.readings({ onBattery: true, watts: -23.21, energy: 24.57, energyFull: 46.49, health: 81.56, cycles: 252 });
        compare(r.map(x => x.label), ["RATE", "ENERGY", "HEALTH", "CYCLES"]);
        compare(r[0].value, "23.2 W");
        compare(r[0].caption, "drawing");
        compare(r[1].value, "24.6 Wh");
        compare(r[1].caption, "of 46.5 Wh");
        compare(r[2].value, "82%");
        compare(r[3].value, "252");
        compare(r.every(x => x.known), true);
        const none = m.readings({ onBattery: false, watts: 0 });
        compare(none[0].caption, "idle");
        compare(none.some(x => x.known), false);
        compare(none[3].value, "n/a");
        compare(m.readings({ onBattery: false, watts: 12.4 })[0].caption, "charging");
    }
}
