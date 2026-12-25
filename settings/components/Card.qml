// =============================================================================
// Card.qml — THE settings content group (C4 primitive, I7)
// =============================================================================
// One look for every card, the hairline group of draft §3.3 / §3.9 (restyled
// S7a): square, no fill, one 1 px `outlineVariant` edge. Under the OLED clamp
// every surface token is black, so a group reads as an outlined box on the
// page. Content drops into an inner ColumnLayout through the default
// `content` alias; only implicitHeight is exposed so a layout may still
// stretch the card.
//
// What the three old looks took with them:
//   • the surface tint — nothing is filled. A group that has to separate from
//     a busier page sets `color: Config.ThemeConfig.colors.surface` itself.
//   • the top gradient line and the four corner brackets (ornaments).
//   • the 10 / 12 px radii — the square rule (Q6).
//
// (DashboardCard stays separate on purpose: its slot is a clipped free-form
// Item for bento-grid `anchors.fill` content, not a ColumnLayout.)
//
// PUBLIC API:
//   default property alias content   the group's children (the inner column)
//   property string variant          "core" | "settings" | "hud" — accepted,
//                                    not rendered: 26 call sites still pass
//                                    it. S21 retires it with its callers.
//   property color accent            accepted, not rendered — every call site
//                                    passes it; nothing here is drawn in it.
//   property bool bordered           the one edge (default true); false where
//                                    the group's label line alone separates it
//   property int contentSpacing      gap between the column's children
//   readonly property int pad        the inner margin
// =============================================================================

import QtQuick
import QtQuick.Layouts
import "../config" as Config

Rectangle {
    id: root

    default property alias content: slot.data

    // Kept for the call sites; nothing in the group depends on either.
    property string variant: "settings"   // "core" | "settings" | "hud" — a no-op
    property color accent: Config.ThemeConfig.colors.accent

    property bool bordered: true
    property int contentSpacing: Config.Tokens.spacingMd

    readonly property int pad: Config.Tokens.spacingMd

    radius: 0
    color: "transparent"
    border.color: Config.ThemeConfig.colors.outlineVariant
    border.width: root.bordered ? 1 : 0
    implicitHeight: slot.implicitHeight + 2 * root.pad

    ColumnLayout {
        id: slot
        anchors.left: parent.left; anchors.right: parent.right
        anchors.top: parent.top; anchors.bottom: parent.bottom
        anchors.margins: root.pad
        spacing: root.contentSpacing
    }
}
