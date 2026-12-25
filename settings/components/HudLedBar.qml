// =============================================================================
// HudLedBar.qml — discrete LED segment meter (the mock's 50-tick load bar)
// =============================================================================
// N segments in a row with fixed gaps; the first round(value/100·N) are LIT
// (accent), the rest dim. A 2px midpoint tick overlays the center (mock's
// 50% marker). All colors default from ThemeConfig tokens; consumers may pass
// a tier color (loadTier) as litColor.
//
// Restyled in place (draft §3.9): the glow rectangle that stood behind every
// lit segment is gone — a segment is flat ink, the caller's colour at full
// strength while lit, the dim track otherwise. Segments are square (radius
// 0: the Square Rule, and a rounded corner leaves lit sub-pixels on a
// QD-OLED). The band's geometry is not touched: still N segments, still
// `segmentGap` apart, still (width - (N - 1) * gap) / N wide, the tick still
// 2 px at the same x. `glowAlpha` is kept as an accepted no-op so callers
// written for the glow still load.
//
// PUBLIC API:
//   property real value         0..100
//   property int segments       segment count
//   property int midpointIndex  -1 = no marker
//   property color litColor     ink of the lit segments
//   property color dimColor     ink of the unlit segments
//   property int segmentGap     px between two segments
//   property real glowAlpha     accepted, no effect (No-Glow)
//   readonly property int litCount   segments lit at this value
//   readonly property real segW     one segment's width
// =============================================================================

import QtQuick
import "../config" as Config

Item {
    id: root

    property real value: 0                 // 0..100
    property int segments: 50
    property int midpointIndex: -1         // -1 = no marker
    // The theme's accent by default: a gauge takes its ink from the active
    // scheme (owner's rule, 2026-12-24); a caller passes a tier token only
    // to show a severity.
    property color litColor: Config.ThemeConfig.colors.accent
    property color dimColor: Config.ThemeConfig.tint(Config.ThemeConfig.colors.text, 0.20)
    property int segmentGap: 3
    // Accepted for source compatibility and deliberately unread: nothing in
    // this component glows (No-Glow). A caller may still pass it.
    property real glowAlpha: 0.25

    readonly property int litCount: value > 0
        ? Math.max(1, Math.min(segments, Math.round(value / 100 * segments)))
        : 0
    readonly property real segW: segments > 0
        ? (width - (segments - 1) * segmentGap) / segments : 0

    implicitHeight: 12

    Repeater {
        model: root.segments
        delegate: Item {
            x: index * (root.segW + root.segmentGap)
            y: 0
            width: root.segW
            height: root.height
            Rectangle {
                anchors.fill: parent
                radius: 0
                color: model.index < root.litCount ? root.litColor : root.dimColor
                Behavior on color { ColorAnimation { duration: Config.MotionConfig.flap } }
            }
        }
    }

    // midpoint marker (50% tick) — overlays the flow like the mock's divider;
    // a hairline-weight line (the quietest rung of the edge ladder)
    Rectangle {
        visible: root.midpointIndex >= 0
        x: root.midpointIndex * (root.segW + root.segmentGap) - 1
        y: -1
        width: 2
        height: root.height + 2
        color: Config.ThemeConfig.colors.outlineVariant
    }
}
