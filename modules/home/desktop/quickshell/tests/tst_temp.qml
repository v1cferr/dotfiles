// TempMath: the bar's CPU temperature, averaged so it holds still, and the level its color follows.
import QtQuick
import QtTest
import "../data"

TestCase {
    name: "Temp"

    TempMath {
        id: m
    }

    function test_push_keeps_the_window() {
        let h = [];
        for (const t of [80, 81, 82, 83, 84, 85])
            h = m.push(h, t);
        compare(h, [81, 82, 83, 84, 85]);
    }
    function test_push_ignores_a_missing_sensor() {
        compare(m.push([80], 0), []);
        compare(m.push([80], undefined), []);
    }
    function test_average() {
        compare(m.average([]), 0);
        compare(m.average([92, 80, 91, 97, 92]), 90);
        compare(m.average([61]), 61);
    }
    function test_level_against_the_ceiling() {
        compare(m.level(69, 100), "ok");
        compare(m.level(70, 100), "warn");
        compare(m.level(80, 100), "alert");
        compare(m.level(90, 100), "crit");
        compare(m.level(70, 80), "alert");
    }
    function test_level_without_a_reading_or_a_limit() {
        compare(m.level(0, 100), "ok");
        compare(m.level(85, 0), "alert");
        compare(m.level(85, undefined), "alert");
    }
}
