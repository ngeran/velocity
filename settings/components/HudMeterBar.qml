// =============================================================================
// HudMeterBar.qml — thin progress bar (VRAM / swap / sub-engines / pump)
// =============================================================================
// Well rectangle + fill. width is consumer-driven (Layout.fillWidth /
// anchors).
//
// Restyled in place (draft §3.9): the bleed that stood behind the fill is
// gone, and well and fill are square (radius 0: the Square Rule). Nothing
// renders outside the well any more. Inks are ThemeConfig tokens: the fill
// defaults to `accent`, the well to a wash of `text` (the clamp flattens
// the surface tokens to black, and a gauge well has to keep a step against
// the panel in every theme). `glowAlpha` is kept as an accepted no-op so
// callers written for the glow still load.
//
// PUBLIC API:
//   property real value          the bar's value, 0..maximum
//   property real maximum        the value that fills the bar
//   property color fill          ink of the fill
//   property real glowAlpha      accepted, no effect (No-Glow)
//   property int barHeight       the well's height
//   property color wellColor     ink of the well
//   readonly property real frac  value / maximum, clamped to 0..1
// =============================================================================

import QtQuick
import "../config" as Config

Rectangle {
    id: root

    property real value: 0          // 0..100
    property real maximum: 100
    // The theme's accent by default: a gauge takes its ink from the active
    // scheme (owner's rule, 2026-12-24); a caller passes a tier token only
    // to show a severity.
    property color fill: Config.ThemeConfig.colors.accent
    // Accepted for source compatibility and deliberately unread: nothing in
    // this component glows (No-Glow).
    property real glowAlpha: 0.35
    property int barHeight: 4
    property color wellColor: Config.ThemeConfig.tint(Config.ThemeConfig.colors.text, 0.12)

    implicitWidth: 120
    height: barHeight
    radius: 0
    color: wellColor

    readonly property real frac: maximum > 0
        ? Math.max(0, Math.min(1, value / maximum)) : 0

    Rectangle {
        width: parent.width * parent.frac
        height: parent.height
        radius: 0
        color: root.fill
        Behavior on width {
            NumberAnimation { duration: Config.MotionConfig.flap; easing.type: Config.MotionConfig.easeSnap }
        }
    }
}
