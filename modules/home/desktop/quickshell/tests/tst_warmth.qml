// WarmthMath: the night light's scale, even in mired between the warmest color and no filter.
import QtQuick
import QtTest
import "../data"

TestCase {
    name: "Warmth"

    WarmthMath {
        id: m
    }

    function test_the_ends() {
        compare(m.frac(2000), 0);
        compare(m.frac(6500), 1);
        compare(m.kelvin(0), 2000);
        compare(m.kelvin(1), 6500);
    }
    function test_out_of_range_is_clamped() {
        compare(m.frac(1000), 0);
        compare(m.frac(20000), 1);
        compare(m.kelvin(-1), 2000);
        compare(m.kelvin(2), 6500);
    }
    function test_there_and_back() {
        for (let k = 2000; k <= 6500; k += 50)
            compare(m.kelvin(m.frac(k)), k);
    }
    function test_the_evening_has_the_room() {
        verify(m.frac(3800) > 0.65);
    }
    // A wheel notch is 5%: it must leave every value it can start from, or the wheel sticks.
    function test_a_notch_always_moves() {
        for (let k = 2000; k < 6500; k += 50)
            verify(m.kelvin(m.frac(k) + 0.05) > k, k);
        for (let k = 2050; k <= 6500; k += 50)
            verify(m.kelvin(m.frac(k) - 0.05) < k, k);
    }
}
