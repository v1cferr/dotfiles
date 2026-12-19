// A pane of REAL glass over a backdrop the window draws itself (the lock's print): the region
// under the pane, blurred, bent at the rim under the liquid profile, a tint that keeps text AA,
// a light rim and a soft shadow. It samples an Item, not the compositor: same window only.
import QtQuick
import QtQuick.Effects
import Quickshell
import Quickshell.Widgets
import "root:/"

Item {
    id: glass

    required property Item backdrop
    // Under the liquid profile the shell's radius, so the lock's cards match the band's on the LG.
    property real radius: Theme.glassLiquid ? Theme.radiusShell : 28
    property real blur: 1.0 // MultiEffect's 0..1, against blurMax below
    property int blurMax: 64
    property real saturation: 0.35 // vibrancy: the print's color carried through the frost
    property real brightness: -0.08
    property color tint: Theme.colBgSolid
    property real tintAlpha: 0.38 // raise it until the content reads; the caller measures
    // Under the liquid profile the lens of the shell's glass (HyprGlass's liquid-ui, ported in
    // shaders/glass-lens.frag): the rim bends, the centre stays flat for the text. Until the
    // compiled shader loads, the plain frost below stands in, so the pane is never empty.
    property bool lens: Theme.glassLiquid
    readonly property bool lensLive: glass.lens && lensFx.status === ShaderEffect.Compiled
    default property alias content: inner.data
    property real contentOpacity: 1 // what a caller fades (a card while its data loads), never the glass
    property bool contentHalo: false // a dark halo on the content, for a glass too thin to hold AA by its tint
    // Where the pane sits on the backdrop. A binding cannot see an ancestor move (a Column laying
    // its children out), so it is re-read after layout and on every change of size.
    property rect region: Qt.rect(0, 0, 0, 0)
    function place() {
        if (!glass.backdrop)
            return;
        const p = glass.mapToItem(glass.backdrop, 0, 0);
        glass.region = Qt.rect(p.x, p.y, glass.width, glass.height);
    }
    onWidthChanged: Qt.callLater(glass.place)
    onHeightChanged: Qt.callLater(glass.place)
    onXChanged: Qt.callLater(glass.place)
    onYChanged: Qt.callLater(glass.place)
    Component.onCompleted: Qt.callLater(glass.place)
    Timer {
        interval: 250 // after the first layout pass of every ancestor
        running: true
        onTriggered: glass.place()
    }

    RectangularShadow {
        anchors.fill: parent
        offset.y: 14
        blur: 36
        radius: glass.radius
        color: Qt.rgba(0, 0, 0, 0.35)
    }

    ClippingRectangle {
        anchors.fill: parent
        radius: glass.radius
        color: "transparent"

        ShaderEffectSource {
            id: under
            anchors.fill: parent
            sourceItem: glass.backdrop
            // The backdrop's pixels exactly under the pane, in its own coordinates (glass.region).
            sourceRect: glass.region
            live: true
            visible: false
        }
        MultiEffect {
            id: frost
            anchors.fill: parent
            source: under
            blurEnabled: true
            blur: glass.blur
            blurMax: glass.blurMax
            // the lens does its own tone mapping: it takes the blur alone
            saturation: glass.lensLive ? 0 : glass.saturation
            brightness: glass.lensLive ? 0 : glass.brightness
        }
        ShaderEffectSource {
            id: frosted
            anchors.fill: parent
            sourceItem: frost
            hideSource: glass.lensLive
            live: true
            visible: false
        }
        ShaderEffect {
            id: lensFx
            anchors.fill: parent
            visible: glass.lensLive
            fragmentShader: glass.lens ? "file://" + Quickshell.env("HOME") + "/.config/theme/shaders/glass-lens.frag.qsb" : ""
            property var source: frosted
            property vector2d size: Qt.vector2d(width, height)
            property real radius: glass.radius
            property real refraction: 0.3
            property real spread: 0.2
            property real edge: 0.06
            property real fresnel: 0.3
            property real specular: 0.3
            property vector4d tint: Qt.vector4d(glass.tint.r, glass.tint.g, glass.tint.b, glass.tintAlpha)
        }
        Rectangle {
            anchors.fill: parent
            visible: !glass.lensLive // the lens mixes the tint in itself
            color: glass.tint
            opacity: glass.tintAlpha
        }
        // Light falls from above: a sheen that fades by a third of the way down.
        Rectangle {
            anchors.fill: parent
            gradient: Gradient {
                GradientStop {
                    position: 0
                    color: Theme.glassLiquid ? Theme.colSpecularLiquid : Qt.rgba(1, 1, 1, 0.10)
                }
                GradientStop {
                    position: 0.35
                    color: Qt.rgba(1, 1, 1, 0)
                }
            }
        }
    }

    // The rim: a hairline, brighter where the light hits (top) than at the foot.
    Rectangle {
        anchors.fill: parent
        radius: glass.radius
        color: "transparent"
        border.width: 1
        border.color: Theme.glassLiquid ? Theme.colEdgeLiquid : Qt.rgba(1, 1, 1, 0.16)
    }

    Item {
        id: inner
        anchors.fill: parent
        opacity: glass.contentOpacity
        layer.enabled: glass.contentHalo
        layer.effect: MultiEffect {
            shadowEnabled: true
            shadowColor: "#000000"
            shadowOpacity: 0.55
            shadowBlur: 0.5
            shadowHorizontalOffset: 0
            shadowVerticalOffset: 1
            blurMax: 24
        }
    }
}
