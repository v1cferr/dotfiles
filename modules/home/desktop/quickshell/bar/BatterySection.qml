// The NixOS Center's BATTERY, at the head of the Power page on a machine that has one: the charge
// as a meter with what it is doing, then the rate, the energy, the health and the cycles. It only
// reads Battery.qml; on the desk `Battery.present` is false and none of it shows.
// docs/notes/desktop/nixos-center.md#battery
import QtQuick
import QtQuick.Layouts
import "root:/"
import "root:/widgets"

ColumnLayout {
    id: bat
    visible: Battery.present
    spacing: Theme.sp2

    // The same colors as the bar's pill: neutral while steady, the attention ones only while it drains.
    readonly property color tone: Battery.level === "crit" ? Theme.colCrit : (Battery.level === "warn" ? Theme.colWarn : Theme.colText)

    RowLayout {
        Layout.fillWidth: true
        spacing: Theme.sp2
        Text {
            text: Battery.icon
            color: bat.tone
            font.family: Theme.iconFont
            font.pixelSize: Theme.iconSymbol
            font.variableAxes: Theme.iconAxes
        }
        MeterRow {
            label: "BATTERY"
            value: Battery.pct + "%"
            hint: Battery.lines.length > 0 ? Battery.lines[0] : ""
            frac: Battery.pct / 100
            barColor: Battery.level === "ok" ? Theme.colAccent : bat.tone
            Accessible.role: Accessible.ProgressBar
            Accessible.name: "Battery " + Battery.pct + "%, " + (Battery.lines.length > 0 ? Battery.lines[0] : "")
        }
    }

    RowLayout {
        Layout.fillWidth: true
        spacing: Theme.sp2
        Repeater {
            // By COUNT, as the Power page's own readings: the values move every few seconds while
            // it drains, and a model of objects would rebuild the four columns each time.
            model: Battery.readings.length
            delegate: ColumnLayout {
                id: col
                required property int index
                readonly property var modelData: Battery.readings[col.index]
                Layout.fillWidth: true
                Layout.preferredWidth: 0
                Layout.margins: Theme.sp2
                spacing: 0
                Accessible.role: Accessible.StaticText
                Accessible.name: col.modelData.label + " " + col.modelData.value + ", " + col.modelData.caption
                Text {
                    text: col.modelData.label
                    color: Theme.colSecondaryGlass
                    font.family: Theme.uiFont
                    font.pixelSize: Theme.fontMicro
                    font.letterSpacing: 1
                }
                Text {
                    Layout.fillWidth: true
                    text: col.modelData.value
                    color: col.modelData.known ? Theme.colText : Theme.colUnknown
                    font.family: Theme.uiFont
                    font.pixelSize: Theme.fontBody
                    font.weight: Theme.weightStrong
                    elide: Text.ElideRight
                }
                Text {
                    Layout.fillWidth: true
                    text: col.modelData.caption
                    color: Theme.colSecondaryGlass
                    font.family: Theme.uiFont
                    font.pixelSize: Theme.fontMicro
                    elide: Text.ElideRight
                }
            }
        }
    }

    Hairline {}
}
