// A Material Symbol by its ligature name ("memory"), outlined, centered by its INK like dash/GlyphText,
// so it sits on a label's line. The icon rules: docs/notes/hardware/fonts.md
import QtQuick
import "root:/"

Text {
    id: icon

    property string name: ""
    property int size: Theme.iconSymbol

    text: icon.name
    font.family: Theme.iconFont
    font.pixelSize: icon.size
    font.variableAxes: Theme.iconAxes
    width: Math.ceil(ink.advanceWidth)
    // On liquid glass it carries the text's 1 px shade, like the label beside it.
    style: Theme.liquidTextStyle
    styleColor: Theme.colBarShade
    transform: Translate {
        y: Math.round(icon.height / 2 - icon.baselineOffset - ink.tightBoundingRect.y - ink.tightBoundingRect.height / 2)
    }

    TextMetrics {
        id: ink
        font: icon.font
        text: icon.text
    }
}
