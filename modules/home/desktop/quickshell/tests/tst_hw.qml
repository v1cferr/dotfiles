// HwMath: what the NixOS Center's hardware line says, and that it holds still at the edge.
import QtQuick
import QtTest
import "../data"

TestCase {
    name: "Hw"

    HwMath {
        id: m
    }
    function reading(over) {
        return Object.assign({
            cpu: 50,
            gpu: 50,
            ram: 60,
            disk: 54,
            diskFree: 400 * m.gib
        }, over);
    }

    function test_quiet_under_every_limit() {
        compare(m.alerts([], reading({})), []);
        compare(m.alerts([], reading({
            cpu: 79,
            gpu: 79,
            ram: 89,
            disk: 89
        })), []);
    }
    function test_speaks_at_the_limit_and_past_it() {
        compare(m.alerts([], reading({
            cpu: 80
        })), ["cpu"]);
        compare(m.alerts([], reading({
            gpu: 93,
            ram: 90
        })), ["gpu", "ram"]);
        compare(m.alerts([], reading({
            disk: 90
        })), ["disk"]);
    }
    function test_holds_inside_the_margin() {
        compare(m.alerts(["ram"], reading({
            ram: 88
        })), ["ram"]);
        compare(m.alerts([], reading({
            ram: 88
        })), []);
        compare(m.alerts(["ram"], reading({
            ram: 87
        })), []);
    }
    function test_disk_by_the_space_left() {
        compare(m.alerts([], reading({
            diskFree: 19 * m.gib
        })), ["disk"]);
        compare(m.alerts([], reading({
            diskFree: 21 * m.gib
        })), []);
        compare(m.alerts(["disk"], reading({
            diskFree: 21 * m.gib
        })), ["disk"]);
        compare(m.alerts(["disk"], reading({
            diskFree: 24 * m.gib
        })), []);
    }
    function test_a_missing_reading_is_never_an_alert() {
        compare(m.alerts(["cpu", "gpu", "ram", "disk"], {
            cpu: 0,
            gpu: 0,
            ram: 0,
            disk: 0,
            diskFree: 0
        }), []);
        compare(m.alerts([], {}), []);
    }
}
