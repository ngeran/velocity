// =============================================================================
// PowerTile.qml — one action tile of the power menu's 2x2 grid
// =============================================================================
// Flat and square (S7c): a centred glyph over a label on the pane fill
// (`colors.surface`), separated by one 1 px `border` edge that never
// changes. Hover recolours — a tonal wash of `text` (6 %, 10 % while
// pressed), the glyph in the action's `accent`, the label in `text` — and
// that is the whole motion: colour only, over MotionConfig.snap.
// Retired here: the 2 px accent bar along the bottom, the hover glyph scale
// (1.08) and the press scale (0.97). No glow, no brackets, no gradient line,
// nothing loops.
// `accent` gives each action a semantic ink (error/warning/secondary/
// primary); the caller passes a theme token.
//
// The tile is stateless: it emits activated() on a click and reports
// nothing. The 5 s confirm for the destructive actions lives in PowerMenu.
//
// PUBLIC API:
//   property string iconText   glyph (Nerd Font, written as \u escapes)
//   property string labelText  UPPERCASE action name
//   property color accent      the action's semantic ink, shown on hover
//   signal activated()         the tile was clicked
// =============================================================================

import QtQuick
import QtQuick.Layouts
import "../config" as Config

Rectangle {
    id: tile

    signal activated()

    property string iconText:  "\u23FB"
    property string labelText: "ACTION"
    property color  accent:    Config.ThemeConfig.colors.secondary

    // Square Rule: the tile is a rectangle.
    radius: 0
    // Pane fill at rest; hover and press are tonal washes of `text`.
    color: ma.pressed
           ? Config.ThemeConfig.tint(Config.ThemeConfig.colors.text, 0.10)
           : ma.containsMouse
             ? Config.ThemeConfig.tint(Config.ThemeConfig.colors.text, 0.06)
             : Config.ThemeConfig.colors.surface
    // One 1 px container edge. It is the same line in every state.
    border.color: Config.ThemeConfig.colors.border
    border.width: 1
    clip: true
    Behavior on color { ColorAnimation { duration: Config.MotionConfig.snap } }

    ColumnLayout {
        anchors.fill: parent; spacing: 10

        Item { Layout.fillHeight: true }

        Text {
            Layout.alignment: Qt.AlignHCenter
            text: tile.iconText
            font.family: Config.ControlConfig.fontNerd
            font.pixelSize: 42
            // Hover recolours the glyph; it never scales.
            color: ma.containsMouse ? tile.accent : Config.ThemeConfig.colors.textDim
            Behavior on color { ColorAnimation { duration: Config.MotionConfig.snap } }
        }

        Text {
            Layout.alignment: Qt.AlignHCenter
            text: tile.labelText
            font.family: Config.ControlConfig.fontMono
            font.pixelSize: 11; font.bold: true; font.letterSpacing: 2.5
            color: ma.containsMouse ? Config.ThemeConfig.colors.text : Config.ThemeConfig.colors.textDim
            Behavior on color { ColorAnimation { duration: Config.MotionConfig.snap } }
        }

        Item { Layout.fillHeight: true }
    }

    MouseArea {
        id: ma
        anchors.fill: parent
        hoverEnabled: true
        cursorShape: Qt.PointingHandCursor
        onClicked:  tile.activated()
    }
}
