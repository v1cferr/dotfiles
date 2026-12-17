// ENERGY, always in sight: the measured CPU + GPU watts, their split, the profile and the last 30 min.
// Never "the PC's power": the board, RAM, disks, PSU and monitors have no sensor. docs/notes/desktop/dash.md
import QtQuick
import QtQuick.Layouts
import "root:/"
import "root:/widgets"
import "root:/data"

ColumnLayout {
    id: panel
    spacing: 8

    readonly property real scaleMax: Math.max(10, Math.ceil(Energy.peak / 10) * 10)
    // Under liquid the panel speaks in the accent, like the rest of the band; peach is the other profiles'.
    readonly property color hue: Theme.glassLiquid ? Theme.colAccent : Theme.colPeach
    // The 30 min mean, holes left out: the line the bars are read against.
    readonly property real avg: {
        let t = 0, k = 0;
        for (const v of Energy.history || [])
            if (!isNaN(v)) {
                t += v;
                k++;
            }
        return k > 0 ? t / k : NaN;
    }
    function w(v, d) {
        return isNaN(v) ? "–" : v.toFixed(d) + " W";
    }

    // One share of the measured total: its name, its watts and a bar of its part.
    component Share: RowLayout {
        id: sh
        property string label
        property real watts: NaN
        Layout.fillWidth: true
        spacing: 10
        Text {
            Layout.preferredWidth: 36
            text: sh.label
            color: Theme.colSecondaryGlass
            font.family: Theme.uiFont
            font.pixelSize: 13
            font.weight: Theme.weightStrong
        }
        Text {
            Layout.preferredWidth: 74
            horizontalAlignment: Text.AlignRight
            text: panel.w(sh.watts, 1)
            color: Theme.colText
            font.family: Theme.uiFont
            font.pixelSize: 14
        }
        Rectangle {
            Layout.fillWidth: true
            implicitHeight: 5
            radius: 2.5
            color: Theme.colTrackGlass
            Rectangle {
                width: parent.width * (Energy.ok && Energy.measured > 0 && !isNaN(sh.watts) ? Math.min(1, sh.watts / Energy.measured) : 0)
                height: parent.height
                radius: parent.radius
                color: panel.hue
            }
        }
    }

    Row {
        spacing: 6
        SymbolIcon {
            name: "bolt"
            size: 20
            color: Theme.glassLiquid ? Theme.colSecondaryGlass : Theme.colPeach
            anchors.verticalCenter: parent.verticalCenter
        }
        Text {
            text: "ENERGY"
            color: Theme.glassLiquid ? Theme.colSecondaryGlass : Theme.colPeach
            style: Theme.liquidTextStyle
            styleColor: Theme.colBarShade
            font.family: Theme.uiFont
            font.pixelSize: 13
            font.weight: Theme.weightStrong
            font.letterSpacing: 3
            anchors.verticalCenter: parent.verticalCenter
        }
    }
    RowLayout {
        Layout.fillWidth: true
        spacing: 22
        Row {
            Text {
                id: bigWatts
                Tip {
                    title: "CPU package + GPU board, measured"
                    lines: ["power-log, one sample a minute", "the rest of the PC (board, RAM, disks, PSU, monitors) has no sensor", Energy.doc.baseline ? "Eco at rest: " + Energy.baseline.toFixed(1) + " W (" + Energy.doc.baseline.condition + ")" : "no Eco rest baseline yet"]
                }
                text: Energy.ok ? Math.round(Energy.measured) : "–"
                color: Energy.stale ? Theme.colDim : Theme.colText
                style: Theme.liquidTextStyle
                styleColor: Theme.colBarShade
                font.family: Theme.uiFont
                font.pixelSize: 52
                font.weight: Theme.weightStrong
                font.letterSpacing: -2
            }
            Text {
                anchors.baseline: bigWatts.baseline
                text: " W"
                color: Theme.colSecondaryGlass
                font.family: Theme.uiFont
                font.pixelSize: 22
            }
        }
        ColumnLayout {
            Layout.fillWidth: true
            spacing: 6
            Share {
                label: "CPU"
                watts: Energy.cpu
            }
            Share {
                label: "GPU"
                watts: Energy.gpu
            }
            Text {
                text: (Energy.profile || "–") + "  ·  render idle " + (isNaN(Energy.renderIdle) ? "–" : Math.round(Energy.renderIdle) + "%")
                color: Theme.colHintGlass
                font.family: Theme.uiFont
                font.pixelSize: 12
            }
        }
    }
    Sparkline {
        Layout.fillWidth: true
        Layout.fillHeight: true
        Layout.minimumHeight: 36
        series: Energy.history
        scaleTop: panel.scaleMax
        stepS: 60
        unit: " W"
        fill: panel.hue
        restAlpha: Theme.glassLiquid ? 0.38 : 1 // the past in the accent's shadow, now in full
        placeholder: Energy.ok ? "collecting…" : "no power-log samples"
        // Read at a glance: the peak and its time, the mean and Eco at rest as lines, now at the end.
        markPeak: true
        markNow: true
        markSize: 15
        markFormat: v => Math.round(v) + " W"
        refLines: {
            const out = [];
            if (!isNaN(panel.avg))
                out.push({
                    v: panel.avg,
                    color: Theme.colText,
                    label: "avg " + Math.round(panel.avg) + " W"
                });
            if (!isNaN(Energy.baseline))
                out.push({
                    v: Energy.baseline,
                    color: Theme.colGreen,
                    label: "eco " + Math.round(Energy.baseline) + " W"
                });
            return out;
        }
        ticks: [
            {
                i: 0,
                label: "−30 min"
            },
            {
                i: 15,
                label: "−15 min"
            },
            {
                i: 29,
                label: "now"
            }
        ]
    }
    Text {
        Layout.fillWidth: true
        elide: Text.ElideRight
        text: "CPU + GPU measured, scale 0 to " + panel.scaleMax + " W" + (Energy.stale ? "  ·  STALE" : "")
        color: Energy.stale ? Theme.colWarn : Theme.colHintGlass
        font.family: Theme.uiFont
        font.pixelSize: 12
    }
}
