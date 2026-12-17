// A glass SURFACE: the palette's bg at one of Theme's three glass levels, a hairline edge and a 1 px
// sheen along the top. Every bar cluster, band card and panel is one: docs/notes/desktop/theme.md
import QtQuick
import "root:/"

Rectangle {
    id: glass
    property string level: "card" // "bar" | "card" | "pop" | "island" | "clear" | "read", the opacities in Theme
    // The two Liquid Glass materials; outside the liquid profile both are the bar's frost.
    readonly property bool liquid: glass.level === "clear" || glass.level === "read"
    // Under the liquid profile a panel ("pop") and the island keep their own, denser tint (menus and
    // dense text over windows) but take the shell's form: its radius and the rim light.
    readonly property bool shellForm: glass.liquid || (Theme.glassLiquid && (glass.level === "pop" || glass.level === "island"))

    radius: glass.shellForm ? Theme.radiusShell : Theme.radiusSurface
    // Top to foot: the same color in the perceptible profile, a faint bg-to-surface ease in clear-gradient.
    readonly property color shadeTop: glass.level === "clear" ? Theme.colSurfaceClear : (glass.level === "read" ? Theme.colSurfaceRead : (glass.level === "bar" ? Theme.colSurfaceBar : (glass.level === "pop" ? Theme.colSurfacePop : (glass.level === "island" ? Theme.colSurfaceIsland : Theme.colSurfaceCard))))
    readonly property color shadeFoot: glass.liquid ? glass.shadeTop : (glass.level === "bar" ? Theme.colSurfaceBarFoot : (glass.level === "pop" ? Theme.colSurfacePop : (glass.level === "island" ? Theme.colSurfaceIsland : Theme.colSurfaceCardFoot)))
    readonly property bool rim: glass.shellForm && Theme.glassLiquid // the rim light, on the shell's glass
    gradient: Gradient {
        GradientStop {
            position: 0
            color: glass.shadeTop
        }
        GradientStop {
            position: 1
            color: glass.shadeFoot
        }
    }
    border.width: Theme.hairline
    border.color: glass.rim ? Theme.colEdgeLiquid : Theme.colEdge

    // Light on the top edge, inset past the corners: the surface reads as a pane over the photo.
    Rectangle {
        x: glass.radius
        y: Theme.hairline
        width: Math.max(0, glass.width - 2 * glass.radius)
        height: Theme.hairline
        color: glass.rim ? Theme.colSheenLiquid : Theme.colSheen
    }
    // Liquid: light pooling under the top edge, the specular the compositor's glass adds at the rim.
    Rectangle {
        visible: glass.rim
        anchors.fill: parent
        radius: glass.radius
        gradient: Gradient {
            GradientStop {
                position: 0
                color: Theme.colSpecularLiquid
            }
            GradientStop {
                position: 0.35
                color: "transparent"
            }
        }
    }
}
