// A WIDE TILE of the NixOS Center: a connection or a mode, with its state written under its name.
// The disc is the switch, filled while on; the rest opens the page, which the chevron says. With no
// switch there is no disc, and with no page the whole tile is the switch.
// docs/notes/desktop/nixos-center.md#the-tiles
import QtQuick
import QtQuick.Layouts
import "root:/"

Rectangle {
    id: tile
    property string icon: "" // a Material Symbols name
    property string name: ""
    property string stateText: "" // one short line, always in sight
    property string detail: ""    // the tip's longer one
    property string turns: ""     // what the switch does now: the tip's last line
    property string opens: ""     // what the page holds: the same, on the rest of the tile
    property bool on: false
    property bool warn: false
    property bool available: true // false: the hardware or the service is not there
    property bool hasPage: true
    property bool toggles: true
    property Item tips: null
    signal toggled
    signal opened

    readonly property color tone: tile.warn ? Theme.colWarn : Theme.colAccent
    readonly property bool lit: tile.on || tile.warn
    function act() {
        tile.hasPage ? tile.opened() : tile.toggled();
    }

    Layout.fillWidth: true
    Layout.preferredWidth: 0 // equal columns, whatever the words hold
    implicitHeight: Theme.sp6 * 2 + Theme.sp1
    radius: Theme.radiusSurface
    opacity: tile.available ? 1 : Theme.opacityDisabled
    color: area.pressed ? Theme.colPressFill : (area.containsMouse ? Theme.colHoverFill : Qt.alpha(Theme.colText, 0.04))
    Behavior on color {
        ColorAnimation {
            duration: Theme.motionHover
        }
    }
    Accessible.role: Accessible.Button
    Accessible.name: tile.name + ", " + (tile.detail || tile.stateText)
    Accessible.checkable: !tile.hasPage
    Accessible.checked: tile.on

    MouseArea {
        id: area
        anchors.fill: parent
        hoverEnabled: true
        enabled: tile.available
        cursorShape: Qt.PointingHandCursor
        acceptedButtons: Qt.LeftButton | Qt.RightButton
        onContainsMouseChanged: if (tile.tips)
            area.containsMouse ? tile.tips.show(tile, tile.name, tile.detail, tile.hasPage ? tile.opens : tile.turns) : tile.tips.hide(tile)
        onClicked: tile.act()
    }

    // ── The switch: a target as tall as the tile, so the disc needs no aim ──
    Item {
        id: lead
        width: parent.height
        height: parent.height
        Rectangle {
            id: disc
            anchors.centerIn: parent
            width: Theme.barHeight
            height: width
            radius: width / 2
            color: !tile.toggles ? "transparent" : (tile.lit ? tile.tone : (discArea.containsMouse ? Theme.colPressFill : Theme.colCellHoverFill))
            Behavior on color {
                ColorAnimation {
                    duration: Theme.motionHover
                }
            }
            Text {
                anchors.centerIn: parent
                text: tile.icon
                color: tile.lit ? (tile.toggles ? Theme.colBgSolid : tile.tone) : Theme.colText
                font.family: Theme.iconFont
                font.pixelSize: Theme.iconSymbol
                font.variableAxes: Theme.iconAxes
            }
            Accessible.role: Accessible.Button
            Accessible.name: tile.name + " switch"
            Accessible.checkable: true
            Accessible.checked: tile.on
            Accessible.ignored: !discArea.enabled
            KeyTarget {
                activeFocusOnTab: discArea.enabled
                onActivated: tile.toggled()
            }
        }
        MouseArea {
            id: discArea
            anchors.fill: parent
            hoverEnabled: true
            enabled: tile.available && tile.toggles && tile.hasPage
            cursorShape: Qt.PointingHandCursor
            acceptedButtons: Qt.LeftButton | Qt.RightButton
            onContainsMouseChanged: if (tile.tips)
                discArea.containsMouse ? tile.tips.show(disc, tile.name, tile.detail, tile.turns) : tile.tips.hide(disc)
            onClicked: mouse => mouse.button === Qt.RightButton ? tile.opened() : tile.toggled()
        }
    }

    Column {
        anchors.left: lead.right
        anchors.right: chevron.left
        anchors.rightMargin: Theme.sp1
        anchors.verticalCenter: parent.verticalCenter
        Text {
            width: parent.width
            text: tile.name
            color: Theme.colText
            font.family: Theme.uiFont
            font.pixelSize: Theme.fontBody
            font.weight: Theme.weightStrong
            elide: Text.ElideRight
        }
        Text {
            width: parent.width
            text: tile.stateText
            color: tile.warn ? Theme.colWarn : Theme.colSecondaryGlass
            font.family: Theme.uiFont
            font.pixelSize: Theme.fontSmall
            elide: Text.ElideRight
        }
    }
    Text {
        id: chevron
        anchors.right: parent.right
        anchors.rightMargin: Theme.sp2
        anchors.verticalCenter: parent.verticalCenter
        width: tile.hasPage ? implicitWidth : 0
        visible: tile.hasPage
        text: "chevron_right"
        color: Theme.colSecondaryGlass
        font.family: Theme.iconFont
        font.pixelSize: Theme.iconBar
        font.variableAxes: Theme.iconAxes
    }
    KeyTarget {
        activeFocusOnTab: tile.available
        onActivated: tile.act()
    }
}
