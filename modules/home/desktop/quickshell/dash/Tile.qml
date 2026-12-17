// One vital at glance size: the label names it, the value carries it, the bar shapes it and the hint
// is the context. MeterRow is the popover's version, sized for a hover and too small at 2 m.
import QtQuick
import QtQuick.Layouts
import "root:/"
import "root:/widgets"

Item {
    id: tile
    // The detail behind the glance, shown on hover: a title and a few short lines (Tip.qml).
    property string tipTitle: ""
    property var tipLines: []
    property string label: ""
    property string icon: "" // a Material Symbol beside the label (SymbolIcon)
    property string value: ""
    property string hint: ""
    property real frac: 0
    property color barColor: Theme.colAccent
    // A NUMBER with a unit; `value` stays for what is preformatted (NET). It no longer rolls:
    // telemetry text holds still and the bar carries the change. docs/notes/desktop/dash.md
    property real number: NaN
    property string unit: ""
    // Past its limit the value breathes until it is back, so a hot tile is seen from the corner of an eye.
    property bool alert: false
    // Under liquid, color means state only: the value is text, the bar the accent, and alertColor
    // (attention by default, a sensor may pass critical) takes both past the limit.
    property color alertColor: Theme.colWarn
    readonly property color ink: Theme.glassLiquid ? (tile.alert ? tile.alertColor : Theme.colText) : tile.barColor
    readonly property color fillColor: Theme.glassLiquid ? (tile.alert ? tile.alertColor : Theme.colAccent) : tile.barColor
    // An optional history drawn beside the value (the CPU's last 2 minutes).
    property var series: null
    property real seriesTop: 100
    // The history read without the pointer: its peak and mean, and where now sits against the mean.
    readonly property var seriesStats: {
        const v = (tile.series || []).filter(x => x !== null && x !== undefined && !isNaN(x));
        if (v.length < 2)
            return null;
        const avg = v.reduce((a, b) => a + b, 0) / v.length;
        const now = v[v.length - 1];
        return {
            peak: Math.max.apply(null, v),
            avg: avg,
            arrow: now > avg + 5 ? "↗" : (now < avg - 5 ? "↘" : "→")
        };
    }
    // The value's size: NET's preformatted reading is the widest, and gets a step down to stay whole.
    property int valueSize: 36

    // Equal columns: a zero preferred width leaves fillWidth to split the row evenly.
    Layout.fillWidth: true
    Layout.preferredWidth: 0
    implicitHeight: col.implicitHeight

    Tip {
        title: tile.tipTitle
        lines: tile.tipLines
    }

    ColumnLayout {
        id: col
        anchors.left: parent.left
        anchors.right: parent.right
        spacing: 4

        Row {
            spacing: 6
            SymbolIcon {
                visible: tile.icon !== ""
                name: tile.icon
                size: 20
                color: Theme.colSecondaryGlass
                anchors.verticalCenter: parent.verticalCenter
            }
            Text {
                text: tile.label
                color: Theme.colSecondaryGlass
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
            spacing: 10
            Text {
                Layout.fillWidth: !tile.series
                text: isNaN(tile.number) ? tile.value : Math.round(tile.number) + tile.unit
                color: tile.ink
                style: Theme.liquidTextStyle
                styleColor: Theme.colBarShade
                SequentialAnimation on opacity {
                    running: tile.alert
                    loops: Animation.Infinite
                    alwaysRunToEnd: true
                    NumberAnimation {
                        to: 0.4
                        duration: 600
                        easing.type: Easing.InOutSine
                    }
                    NumberAnimation {
                        to: 1
                        duration: 600
                        easing.type: Easing.InOutSine
                    }
                }
                font.family: Theme.uiFont
                font.pixelSize: tile.valueSize
                font.weight: Theme.weightStrong
                font.letterSpacing: -1
                elide: Text.ElideRight
            }
            ColumnLayout {
                visible: !!tile.series
                Layout.fillWidth: true
                Layout.alignment: Qt.AlignBottom
                Layout.bottomMargin: 6
                spacing: 2
                Text {
                    Layout.fillWidth: true
                    horizontalAlignment: Text.AlignRight
                    text: tile.seriesStats ? tile.seriesStats.arrow + "  peak " + Math.round(tile.seriesStats.peak) + tile.unit : ""
                    color: Theme.colHintGlass
                    style: Theme.liquidTextStyle
                    styleColor: Theme.colBarShade
                    font.family: Theme.uiFont
                    font.pixelSize: 13
                    font.features: Theme.fontTabular
                }
                Sparkline {
                    Layout.fillWidth: true
                    Layout.preferredHeight: 22
                    series: tile.series || []
                    scaleTop: tile.seriesTop
                    fill: tile.fillColor
                    restAlpha: Theme.glassLiquid ? 0.5 : 1
                    placeholder: ""
                }
            }
        }
        Rectangle {
            Layout.fillWidth: true
            Layout.topMargin: 2
            implicitHeight: 6
            radius: 3
            color: Theme.colTrackGlass
            Rectangle {
                width: parent.width * Math.max(0, Math.min(1, tile.frac))
                height: parent.height
                radius: parent.radius
                color: tile.fillColor
                Behavior on width {
                    NumberAnimation {
                        duration: Theme.motionSlow
                        easing.type: Easing.OutCubic
                    }
                }
            }
        }
        Text {
            Layout.fillWidth: true
            Layout.topMargin: 2
            text: tile.hint
            color: Theme.colHintGlass
            style: Theme.liquidTextStyle
            styleColor: Theme.colBarShade
            font.family: Theme.uiFont
            font.pixelSize: 14
            elide: Text.ElideRight
        }
    }
}
