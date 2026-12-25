// =============================================================================
// HudChip.qml — the HUD's square micro-badge (status, value, slot option)
// =============================================================================
// A mono chip on a 1 px `outlineVariant` edge. The label is drawn in the
// caller's semantic ink: a theme token (`success`, `info`, `warning`, `error`)
// or a dim tint for an inert state — never a literal.
//
// `filled` marks the active state in the selection vocabulary of the design
// (draft §3.9; DESIGN.md State tint / State edge): `accent` at 12 % behind, a
// 1 px `accent` edge in place of the resting one (never thicker), the label
// in `text`. No solid fill, no radius, no glow.
//
// The pointer is opt-in: QML cannot ask whether a signal has handlers, and
// only a chip that acts should own a hover wash and the pointing-hand cursor.
// A chip that acts passes `clickable: true` and connects `picked()`; a chip
// that only displays (the default) owns no MouseArea — nothing on it promises
// a click.
//
//   HudChip { text: "CONNECTED 60HZ"; accent: Config.ThemeConfig.colors.info }
//   HudChip { text: "ENABLED"; accent: Config.ThemeConfig.colors.warning
//             filled: lcd.lcdEnabled; clickable: true
//             onPicked: lcd.setEnabled(!lcd.lcdEnabled) }
//
// PUBLIC API:
//   property string text      the label (typed in caps; rendered upper-case)
//   property color accent     the semantic ink; `warning` unless the caller
//                             names another token
//   property bool filled      the active state: wash, accent edge, text label
//   property bool clickable   true = the chip acts and reports `picked()`
//                             (default false: an inert badge)
//   default property leading  content before the label (a live dot, a swatch);
//                             empty takes no room
//   signal picked()           a click on a clickable chip
// =============================================================================

import QtQuick
import "../config" as Config

Rectangle {
    id: root

    default property alias leading: leadSlot.data

    property string text: ""
    property color accent: Config.ThemeConfig.colors.warning
    property bool filled: false
    property bool clickable: false

    signal picked()

    // Pointer state, read through the Loader (no item = not clickable).
    readonly property bool _hovered: pointer.item !== null && pointer.item.containsMouse
    readonly property bool _pressed: pointer.item !== null && pointer.item.pressed

    // Layout parents size children from implicitWidth — width alone reads as
    // 0 to a RowLayout and collapses the chip (overlap seen 2026-10-31).
    implicitWidth: chipRow.implicitWidth + 12
    implicitHeight: 16
    width: chipRow.implicitWidth + 12
    height: 16
    radius: 0
    color: root.filled ? Config.ThemeConfig.tint(root.accent, 0.12)
         : root._pressed ? Config.ThemeConfig.tint(Config.ThemeConfig.colors.text, 0.10)
         : root._hovered ? Config.ThemeConfig.tint(Config.ThemeConfig.colors.text, 0.06)
         : "transparent"
    border.color: root.filled ? root.accent : Config.ThemeConfig.colors.outlineVariant
    border.width: 1
    Behavior on color { ColorAnimation { duration: Config.MotionConfig.snap } }
    Behavior on border.color { ColorAnimation { duration: Config.MotionConfig.snap } }

    Row {
        id: chipRow
        anchors.centerIn: parent
        spacing: Config.Tokens.spacingXs

        // Leading slot; hidden while empty, so it adds no gap
        Row {
            id: leadSlot
            anchors.verticalCenter: parent.verticalCenter
            visible: implicitWidth > 0
        }

        Text {
            id: chipText
            anchors.verticalCenter: parent.verticalCenter
            text: root.text.toUpperCase()
            color: root.filled ? Config.ThemeConfig.colors.text : root.accent
            font.family: Config.ControlConfig.fontNerd
            font.pixelSize: Config.ControlConfig.fontSmall
            font.bold: true
            font.letterSpacing: 1
            font.features: { "tnum": 1 }
        }
    }

    // The pointer exists only on a clickable chip.
    Loader {
        id: pointer
        anchors.fill: parent
        active: root.clickable
        sourceComponent: MouseArea {
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: root.picked()   // no-op unless a consumer connected a handler
        }
    }
}
