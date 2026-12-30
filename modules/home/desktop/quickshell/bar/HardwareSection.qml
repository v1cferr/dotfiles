// The machine's four readings, CPU and GPU temperature, RAM and disk, on the NixOS Center's System
// page, and which of them are past their limit, which its main view shows as one line and nothing
// otherwise. A summary of the bar's own snapshot, no read of its own.
// docs/notes/desktop/nixos-center.md#hardware
import QtQuick
import QtQuick.Layouts
import "root:/"
import "root:/data"
import "root:/widgets"

RowLayout {
    id: hw
    required property var bar
    property bool active: false // the Center is on screen: only then are the limits watched
    property Item tips: null
    spacing: Theme.sp2

    function tempTone(t) {
        const r = hw.bar.tempFrac(t);
        return r >= 0.9 ? Theme.colCrit : (r >= 0.8 ? Theme.colAlert : (r >= 0.7 ? Theme.colWarn : Theme.colText));
    }
    readonly property var cpu: hw.bar.tempList.find(t => t.name === "CPU") || null
    readonly property var gpu: hw.bar.tempList.find(t => t.name === "GPU") || null
    readonly property var readings: {
        const b = hw.bar;
        const diskCrit = b.diskTotal > 0 && (b.diskPct >= 95 || b.diskFree < 5 * 1073741824);
        const diskWarn = b.diskTotal > 0 && (b.diskPct >= 90 || b.diskFree < 20 * 1073741824);
        return [
            {
                key: "cpu",
                label: "CPU",
                value: hw.cpu ? hw.cpu.temp + "°" : "n/a",
                caption: hw.cpu ? hw.cpu.chip : "no sensor",
                tone: hw.cpu ? hw.tempTone(hw.cpu) : Theme.colUnknown,
                panel: "temp"
            },
            {
                key: "gpu",
                label: "GPU",
                value: hw.gpu ? hw.gpu.temp + "°" : "n/a",
                caption: hw.gpu ? hw.gpu.chip : "no sensor",
                tone: hw.gpu ? hw.tempTone(hw.gpu) : Theme.colUnknown,
                panel: "temp"
            },
            {
                key: "ram",
                label: "RAM",
                value: b.memTotal > 0 ? b.memPct + "%" : "n/a",
                caption: b.memTotal > 0 ? b.fmtBytes(b.memUsed) + " used" : "no data",
                tone: b.memTotal <= 0 ? Theme.colUnknown : (b.memPct >= 90 ? Theme.colWarn : Theme.colText),
                panel: "usage"
            },
            {
                key: "disk",
                label: "Disk",
                value: b.diskTotal > 0 ? b.diskPct + "%" : "n/a",
                caption: b.diskTotal > 0 ? b.fmtBytes(b.diskFree) + " free" : "no data",
                tone: b.diskTotal <= 0 ? Theme.colUnknown : (diskCrit ? Theme.colCrit : (diskWarn ? Theme.colWarn : Theme.colText)),
                panel: "usage"
            }
        ];
    }

    // ── The limits: the CPU by the bar's 10 s average, since a burst of a second is not news ──
    HwMath {
        id: math
    }
    property var past: [] // the keys past their limit
    readonly property var alerts: hw.readings.filter(r => hw.past.indexOf(r.key) >= 0)
    readonly property bool alerting: hw.past.length > 0
    function weigh() {
        const b = hw.bar;
        const share = (t, temp) => t ? 100 * temp / b.tempLimit(t) : 0;
        const next = math.alerts(hw.past, {
            cpu: share(hw.cpu, b.cpuTemp),
            gpu: share(hw.gpu, hw.gpu ? hw.gpu.temp : 0),
            ram: b.memTotal > 0 ? b.memPct : 0,
            disk: b.diskTotal > 0 ? b.diskPct : 0,
            diskFree: b.diskFree
        });
        if (next.join() !== hw.past.join())
            hw.past = next;
    }
    onReadingsChanged: if (hw.active)
        hw.weigh()
    onActiveChanged: if (hw.active)
        hw.weigh()

    Repeater {
        // By COUNT, each reading its own entry: the snapshot behind them ticks every 2 s, and a
        // model of objects would rebuild all four each time.
        model: hw.readings.length
        delegate: Rectangle {
            id: cell
            required property int index
            readonly property var modelData: hw.readings[cell.index]
            function open() {
                hw.bar.togglePanel(cell.modelData.panel, null, null, hw.bar.popBar);
            }
            Layout.fillWidth: true
            Layout.preferredWidth: 0
            implicitHeight: Theme.barControl
            radius: Theme.radiusControl
            color: area.containsMouse ? Theme.colHoverFill : "transparent"
            Accessible.role: Accessible.Button
            Accessible.name: cell.modelData.label + " " + cell.modelData.value + ", " + cell.modelData.caption
            Row {
                anchors.centerIn: parent
                spacing: Theme.sp1
                Text {
                    text: cell.modelData.label
                    color: Theme.colSecondaryGlass
                    font.family: Theme.uiFont
                    font.pixelSize: Theme.fontBody
                }
                Text {
                    text: cell.modelData.value
                    color: cell.modelData.tone
                    font.family: Theme.uiFont
                    font.pixelSize: Theme.fontBody
                    font.weight: Theme.weightStrong
                    font.features: Theme.fontTabular
                }
            }
            MouseArea {
                id: area
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onContainsMouseChanged: if (hw.tips)
                    area.containsMouse ? hw.tips.show(cell, cell.modelData.label, cell.modelData.caption, "Click for the detail") : hw.tips.hide(cell)
                onClicked: cell.open()
            }
            KeyTarget {
                onActivated: cell.open()
            }
        }
    }
}
