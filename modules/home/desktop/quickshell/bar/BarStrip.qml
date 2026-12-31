// One monitor's bar WINDOW: the glass strip, the logo on its center and a region on each side. The
// data and the panel coordinator stay in Bar.qml (the `host`). The rules: docs/notes/desktop/bar.md
import Quickshell
import Quickshell.Wayland
import QtQuick
import "root:/"
import "root:/widgets"

PanelWindow {
    id: bar
    required property var modelData
    required property var host // the Bar's Scope: the data, the panel coordinator, the IPC
    screen: modelData
    WlrLayershell.namespace: "qs-bar" // the glass blur rule matches it (appearance.lua)

    // ONE glass strip, edge to edge; its items sit bare on it, the logo on its exact center.
    anchors {
        top: true
        left: true
        right: true
    }
    implicitHeight: Theme.barHeight
    // Hidden, it stays MAPPED and only empties (`barContent` and the mask): unmapping gave its reserved
    // strip back, which resized every tiled window, and WoW lost its GPU device on it (31/12/2026).
    // Still a binding: a window visible with none crashes a hot reload (bar/IslandDrop.qml).
    visible: !!bar.host
    // On a band screen the BAR reserves the whole top share and the band draws inside it,
    // so the order the two layers map in can never stack the bar under the band. Freed, only the bar.
    exclusiveZone: bar.compact && bar.screen && !bar.host.bandFree ? Theme.bandReserve(bar.screen.height) : Theme.barHeight

    // COMPACT: a screen too narrow for the full set (the standing LG) keeps the workspaces and
    // its context on the left and the operational alerts on the right; the band has the rest.
    readonly property bool compact: bar.width < Theme.compactWidth
    color: "transparent"

    // ── The geometry: every region from the screen's width and fixed tokens, never from content ──
    // The logo sits on the screen's EXACT center: its x comes from the width alone.
    readonly property int centerX: Math.floor(bar.width / 2)
    readonly property int slotX: bar.centerX - Theme.barCenterWidth / 2
    // Where the sides stop: at the island's reach where it lives (the main monitor's full bar),
    // at the logo's slot elsewhere. Reserved whether it shows or not, so an event moves nothing.
    readonly property bool islandHere: !bar.compact && Island.live && !!bar.screen && !!Theme.screenPrimary && bar.screen.name === Theme.screenPrimary.name
    readonly property int centerHalf: bar.islandHere ? Theme.islandHalf : Theme.barCenterWidth / 2
    readonly property int centerLeft: bar.centerX - bar.centerHalf
    readonly property int centerRight: bar.centerX + bar.centerHalf
    // An item's content, not its highlight, sits on the windows' column; under liquid the capsule's
    // outer edge does.
    readonly property int edge: Theme.glassLiquid ? Theme.barEdge + Theme.barCapPad : Math.max(0, Theme.barEdge - Theme.barPad)
    readonly property int leftRoom: bar.centerLeft - bar.edge - Theme.sp4
    readonly property int rightRoom: bar.width - bar.centerRight - bar.edge - Theme.sp4
    // The clock's center, for a panel of its own opened without a pointer (IPC); the logo's otherwise.
    readonly property int clockCenterX: bar.compact ? bar.centerX : bar.width - bar.edge - right.clockW / 2

    // While the island is out from this strip's logo, its own window takes the pointer over the
    // stretch of bar it covers, whichever of the two windows the compositor stacks on top.
    readonly property bool islandOut: Island.wide && !!bar.screen && bar.screen.name === Island.where
    mask: Region {
        item: bar.host.hidden ? nothing : barContent
        Region {
            item: islandHole
            intersection: Intersection.Subtract
        }
    }

    Component.onCompleted: bar.host.registerBar(bar)
    Component.onDestruction: bar.host.unregisterBar(bar)

    // A full-width Item used as the coordinate reference for the popovers (mapToItem
    // into a real Item is reliable; mapToItem(null) is not).
    Item {
        id: islandHole
        x: bar.centerX - Theme.islandOpenHalf
        width: 2 * Theme.islandOpenHalf
        height: bar.islandOut ? Theme.barHeight : 0
    }
    Item {
        id: nothing
    }
    Item {
        id: barContent
        anchors.fill: parent
        opacity: bar.host.hidden ? 0 : 1

        // ── The surface: one frosted strip, a sheen on its top row, a hairline at its foot. The
        // clear bar (Theme.barClear) draws none of it: its items sit on the wallpaper. ──
        Rectangle {
            visible: !Theme.barClear
            anchors.fill: parent
            color: Theme.colSurfaceBar
        }
        Rectangle {
            visible: !Theme.barClear
            anchors.left: parent.left
            anchors.right: parent.right
            height: Theme.hairline
            color: Theme.colSheen
        }
        Rectangle {
            visible: !Theme.barClear
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.bottom: parent.bottom
            height: Theme.hairline
            color: Theme.colEdge
        }

        // ── Liquid: one capsule of glass behind each group (BarLeft/BarRight `groups`), the wallpaper
        // between them. HyprGlass's contour mask puts its refraction only where a capsule is. ──
        Repeater {
            model: Theme.glassLiquid ? leftRegion.groups.map(g => ({
                        r: leftRegion,
                        items: g
                    })).concat(right.groups.map(g => ({
                        r: right,
                        items: g
                    }))) : []
            delegate: GlassSurface {
                id: cap
                required property var modelData
                // The group's span: its visible items, left edge to right edge, in the region.
                readonly property var box: {
                    let a = Infinity, b = -Infinity;
                    for (const it of cap.modelData.items)
                        if (it && it.visible && it.width > 0) {
                            a = Math.min(a, it.x);
                            b = Math.max(b, it.x + it.width);
                        }
                    return a < b ? {
                        x: a,
                        w: b - a
                    } : null;
                }
                level: "clear"
                visible: cap.box !== null && cap.modelData.r.visible
                x: cap.modelData.r.x + (cap.box ? cap.box.x : 0) - Theme.barCapPad
                width: (cap.box ? cap.box.w : 0) + 2 * Theme.barCapPad
                height: Theme.barCell + 2 * Theme.barCapPad
                y: Math.round((Theme.barHeight - cap.height) / 2)
                radius: cap.height / 2
            }
        }

        BarLeft {
            id: leftRegion
            anchors.left: parent.left
            anchors.leftMargin: bar.edge
            height: parent.height
            host: bar.host
            bar: bar
            barContent: barContent
            room: bar.leftRoom
        }
        BarRight {
            id: right
            anchors.right: parent.right
            anchors.rightMargin: bar.edge
            height: parent.height
            host: bar.host
            bar: bar
            barContent: barContent
            room: bar.rightRoom
        }
        // Over the sides and under the logo, so the logo and its own click stay on top. Every
        // strip has one: it rests only where the island lives, and anywhere it is the head of the
        // NixOS Center while that is open from this strip's logo.
        IslandSlot {
            x: bar.centerX - Theme.islandHalf
            resting: bar.islandHere
            host: bar.host
            barContent: barContent
            barWindow: bar
        }
        LogoSlot {
            x: bar.slotX
            resting: bar.islandHere
            host: bar.host
            barContent: barContent
            barWindow: bar
        }
    }
}
