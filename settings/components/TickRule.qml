// =============================================================================
// TickRule.qml — the masthead's tick ruler (draft §3.2; Ryoku Masthead)
// =============================================================================
// One Canvas, 7 px tall: a 1 px tick every 8 px, every fifth tick full height,
// all standing on a 1 px baseline. It is the masthead's bottom hairline drawn
// as texture rather than a stroke (QD-OLED law — see DotRule), and the one
// decoration the redesign lifts from Ryoku.
//
// The ink comes from the consumer: pass a ≤3 %-luminance token (the masthead
// passes ThemeConfig.colors.outlineVariant). Accent belongs only to transient
// state, never to a resting rule.
//
//   TickRule {
//       anchors { left: parent.left; right: parent.right; bottom: parent.bottom }
//       ink: Config.ThemeConfig.colors.outlineVariant
//   }
//
// Static content: repaints only when the width or the ink changes. No
// animation, no timer.
//
// PUBLIC API:
//   property color ink   tick and baseline colour
// =============================================================================

import QtQuick
import "../config" as Config

Canvas {
    id: ruler

    property color ink: Config.ThemeConfig.colors.outlineVariant

    // Tick geometry in px: centre-to-centre pitch, the tall (every fifth)
    // tick, the short ticks. Both stand on the baseline, the rule's last row.
    readonly property real pitch: 8
    readonly property int tallHeight: 7
    readonly property int shortHeight: 4

    implicitHeight: tallHeight
    visible: width > 0 && height > 0

    onWidthChanged: requestPaint()
    onInkChanged: requestPaint()

    onPaint: {
        var ctx = getContext("2d")
        ctx.clearRect(0, 0, width, height)
        ctx.fillStyle = String(ink)
        var baseline = ruler.height - 1
        for (var i = 0; i * ruler.pitch <= width; i++) {
            var tall = (i % 5) === 0
            ctx.fillRect(i * ruler.pitch,
                         tall ? 0 : baseline - (ruler.shortHeight - 1),
                         1,
                         tall ? ruler.tallHeight : ruler.shortHeight)
        }
        ctx.fillRect(0, baseline, width, 1)
    }
}
