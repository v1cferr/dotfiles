// A SMALL TILE of the NixOS Center: an icon beside one word, always the function's name and never
// its state, which is the color (the accent while on, the warning while something wants a look) and
// the tip. A click is its one act, a switch or its page. docs/notes/desktop/nixos-center.md#the-tiles
import QtQuick
import QtQuick.Layouts
import "root:/"

Rectangle {
    id: tile
    property string icon: "" // a Material Symbols name
    property string label: ""
    property string name: "" // the tip's title and the accessible name
    property string stateText: ""
    property string action: ""
    property bool on: false
    property bool warn: false
    property bool toggles: true // false: the click opens the page
    property Item tips: null
    signal toggled
    signal opened

    readonly property color ink: tile.warn ? Theme.colWarn : (tile.on ? Theme.colAccent : Theme.colText)
    function act() {
        tile.toggles ? tile.toggled() : tile.opened();
    }

    Layout.fillWidth: true
    Layout.preferredWidth: 0 // equal columns, whatever the words hold
    implicitHeight: Theme.sp6 + Theme.sp3
    radius: Theme.radiusSurface
    color: area.pressed ? Theme.colPressFill : (area.containsMouse ? Theme.colHoverFill : Qt.alpha(tile.ink, tile.on || tile.warn ? 0.14 : 0.04))
    Behavior on color {
        ColorAnimation {
            duration: Theme.motionHover
        }
    }
    Accessible.role: Accessible.Button
    Accessible.name: tile.name + ", " + tile.stateText
    Accessible.checkable: tile.toggles
    Accessible.checked: tile.on || tile.warn

    Row {
        anchors.centerIn: parent
        spacing: Theme.sp2
        Text {
            anchors.verticalCenter: parent.verticalCenter
            text: tile.icon
            color: tile.ink
            font.family: Theme.iconFont
            font.pixelSize: Theme.iconSymbol
            font.variableAxes: Theme.iconAxes
        }
        Text {
            anchors.verticalCenter: parent.verticalCenter
            text: tile.label
            color: Theme.colText
            font.family: Theme.uiFont
            font.pixelSize: Theme.fontBody
        }
    }
    MouseArea {
        id: area
        anchors.fill: parent
        hoverEnabled: true
        cursorShape: Qt.PointingHandCursor
        onContainsMouseChanged: if (tile.tips)
            area.containsMouse ? tile.tips.show(tile, tile.name, tile.stateText, tile.action) : tile.tips.hide(tile)
        onClicked: tile.act()
    }
    KeyTarget {
        onActivated: tile.act()
    }
}
