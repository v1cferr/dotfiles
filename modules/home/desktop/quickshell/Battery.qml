pragma Singleton
// The ONE owner of the battery: UPower's display device for the charge and what it is doing, the
// laptop battery itself for health, and sysfs for the cycle count (UPower does not carry it). No
// battery (the desk) means `present` is false and nothing that reads this shows.
// docs/notes/desktop/bar.md#battery
import Quickshell
import Quickshell.Io
import Quickshell.Services.UPower
import QtQuick
import "root:/data"

Singleton {
    id: root

    BatteryMath {
        id: math
    }

    readonly property var dev: UPower.displayDevice
    // The real battery behind the composite display device: health and its sysfs name live there.
    readonly property var cell: UPower.devices.values.find(d => d.isLaptopBattery) || null

    // Each read is coerced: at teardown the device goes first and a bare read is `undefined`.
    readonly property bool present: !!(root.dev && root.dev.isLaptopBattery && root.dev.isPresent)
    readonly property int pct: root.present ? math.pct(root.dev.percentage) : 0
    readonly property string state: root.present ? math.stateName(root.dev.state) : "unknown"
    readonly property bool onBattery: UPower.onBattery
    readonly property bool charging: root.state === "charging"
    readonly property string level: math.level(root.pct, root.charging || !root.onBattery)
    readonly property string icon: math.icon(root.pct, root.charging)
    readonly property real health: (root.cell && root.cell.healthSupported ? root.cell.healthPercentage : 0) || 0
    readonly property int cycles: parseInt(cycleFile.text()) || 0

    // What the hover and the Power page say, as one object for BatteryMath.lines() and readings().
    readonly property var info: ({
            pct: root.pct,
            state: root.state,
            onBattery: root.onBattery,
            toEmpty: root.present ? root.dev.timeToEmpty : 0,
            toFull: root.present ? root.dev.timeToFull : 0,
            watts: root.present ? root.dev.changeRate : 0,
            health: root.health,
            cycles: root.cycles,
            energy: root.present ? root.dev.energy : 0,
            energyFull: root.present ? root.dev.energyCapacity : 0
        })
    readonly property var lines: math.lines(root.info)
    // The Power page's columns (bar/BatterySection.qml).
    readonly property var readings: math.readings(root.info)

    FileView {
        id: cycleFile
        path: root.cell && root.cell.nativePath ? "/sys/class/power_supply/" + root.cell.nativePath + "/cycle_count" : ""
        printErrors: false // no battery, or one that does not report it: 0 cycles, said quietly
        blockLoading: true
    }
    // sysfs files do not notify: the count moves once a cycle, so a reread every 10 min is plenty.
    Timer {
        running: root.present
        interval: 600000
        repeat: true
        onTriggered: cycleFile.reload()
    }
}
