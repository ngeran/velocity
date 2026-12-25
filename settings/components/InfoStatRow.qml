// =============================================================================
// InfoStatRow.qml — the datasheet row: key, leader, value, trailing
// =============================================================================
// One row for "This computer", the TELEMETRY readouts and the ENGINEER page
// (draft §3.5, restyled S7a):
//
//   LABEL ......................... -52 dBm [2]   [CONNECTED]
//   key      word face, 11 px bold caps, textDim, elides at its end
//   leader   DotRule in outlineVariant — takes the slack; fades when fewer
//            than two dots would fit
//   value    value face, 12 px bold, text, elides in the middle
//   trailing optional slot after the value (a StatusBadge, a chip, a button)
//
// `accentValue` colours the value with the selection accent (the theme's
// `accent`) for figures worth attention.
//
// PUBLIC API:
//   property string label         the key
//   property string value         the value (its default, an em dash, = no
//                                 reading)
//   property bool accentValue     value drawn in `accent`
//   property bool rule            the leader (default true). False = the old
//                                 look: the key takes the slack and the value
//                                 sits flush right.
//   default property alias trailing   the slot after the value; empty = no
//                                 room and no gap
// =============================================================================

import QtQuick
import QtQuick.Layouts
import "../config" as Config

RowLayout {
    id: root

    default property alias trailing: trailRow.data

    property string label: ""
    property string value: "—"
    property bool accentValue: false
    property bool rule: true

    spacing: Config.Tokens.spacingSm

    // Key. fillWidth + a maximum of its own width: the one way a RowLayout
    // item both shrinks (elides) with the row and never grows into the slack
    // the leader owns. (A plain item is rigid: a row too narrow for it
    // overflows its column and drags every sibling row out with it.) With the
    // leader off the cap lifts, and the key carries the value to the right
    // edge. The cap is rounded UP: implicitWidth is fractional, the layout
    // hands out whole pixels, and a width one pixel under the text elides it.
    Text {
        id: labelText
        text: root.label
        font.family: Config.SettingsConfig.fontFamily
        font.pixelSize: Config.SettingsConfig.fontSizeSmall
        font.bold: true
        font.letterSpacing: 1
        font.capitalization: Font.AllUppercase
        color: Config.ThemeConfig.colors.textDim
        elide: Text.ElideRight
        Layout.fillWidth: true
        Layout.minimumWidth: 0
        Layout.maximumWidth: root.rule ? Math.ceil(labelText.implicitWidth) : Infinity
    }

    // Leader. `visible` must stay independent of the laid-out width — a
    // layout never sizes an invisible item, so a `width > N` binding would
    // lock it hidden. Two dots need dot + pitch = 8 px; shorter: faded.
    DotRule {
        visible: root.rule
        opacity: width >= 8 ? 1 : 0
        Layout.fillWidth: true
        Layout.minimumWidth: 0
        dotColor: Config.ThemeConfig.colors.outlineVariant
    }

    // Value. Shrinks with the row like the key does, eliding in the middle.
    Text {
        id: valueText
        text: root.value
        font.family: Config.ControlConfig.fontNerd
        font.pixelSize: Config.SettingsConfig.fontSizeLabel
        font.bold: true
        font.features: { "tnum": 1 }
        color: root.accentValue ? Config.ThemeConfig.colors.accent
                                : Config.ThemeConfig.colors.text
        elide: Text.ElideMiddle
        Layout.fillWidth: true
        Layout.minimumWidth: 0
        Layout.maximumWidth: Math.ceil(valueText.implicitWidth)
    }

    // Trailing slot: hidden while empty, so it takes no gap
    RowLayout {
        id: trailRow
        visible: implicitWidth > 0
        spacing: Config.Tokens.spacingXs
        Layout.alignment: Qt.AlignVCenter
    }
}
