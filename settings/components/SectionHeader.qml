// =============================================================================
// SectionHeader.qml — a section's one label line
// =============================================================================
// The datasheet section label (draft §3.3, restyled S7a): the title in caps
// in `textDim`, a DotRule leader in `outlineVariant`, then the optional
// right-aligned value and whatever the caller drops into the default slot
// (status badges, counts, buttons). The 3 px accent tick is gone; the label
// and its rule are the whole line.
//
// Squeeze order: the leader takes the slack and fades when fewer than two
// dots would fit. Past that the title and the value give way in proportion —
// the title elides at its end, the value at its end — so a row that is too
// narrow shrinks into its column instead of overflowing it. Slot content
// keeps its own size.
//
// PUBLIC API (unchanged):
//   property string title        the label (rendered in caps)
//   property string value        the right-aligned value; "" = none
//   property color valueColor    the value's ink
//   default children             the right-side slot, after the value
// =============================================================================

import QtQuick
import QtQuick.Layouts
import "../config" as Config

RowLayout {
    id: root

    property string title: "SECTION"
    // Optional live value after the title (right-aligned by the leader) —
    // absorbed PanelSectionHeader's role (I7), so one section label remains.
    property string value: ""
    property color valueColor: Config.ThemeConfig.colors.text

    width: parent ? parent.width : 400
    spacing: Config.Tokens.spacingSm

    // Label. fillWidth + a maximum of its own width: the one way a RowLayout
    // item both shrinks (elides) with the row and never grows into the slack
    // the leader owns. Without it the title is rigid, and a row too narrow
    // for it overflows its column and drags every sibling row out with it.
    Text {
        id: titleText
        text: root.title
        font.family: Config.SettingsConfig.fontFamily
        font.pixelSize: Config.SettingsConfig.fontSizeSmall
        font.bold: true
        font.letterSpacing: 1
        font.capitalization: Font.AllUppercase
        color: Config.ThemeConfig.colors.textDim
        elide: Text.ElideRight
        Layout.fillWidth: true
        Layout.minimumWidth: 0
        // Rounded up: a fractional implicitWidth would hand the Text a width
        // one pixel under its text, and it would elide.
        Layout.maximumWidth: Math.ceil(titleText.implicitWidth)
        Layout.alignment: Qt.AlignVCenter
    }

    // Leader: label end to the value (or the slot's first child). `visible`
    // must stay independent of the laid-out width — a layout never sizes an
    // invisible item, so the synced rule's own `width > 0` binding would lock
    // it hidden. Two dots need dot + pitch = 8 px; shorter: faded.
    DotRule {
        visible: true
        opacity: width >= 8 ? 1 : 0
        Layout.fillWidth: true
        Layout.minimumWidth: 0
        dotColor: Config.ThemeConfig.colors.outlineVariant
    }

    // Live value (right-aligned by the leader), when set. Shrinks with the
    // row like the title does; it elides at its end.
    Text {
        id: valueText
        visible: root.value !== ""
        text: root.value
        font.family: Config.ControlConfig.fontNerd
        font.pixelSize: Config.ControlConfig.fontSmall
        font.letterSpacing: 1
        font.features: { "tnum": 1 }
        color: root.valueColor
        elide: Text.ElideRight
        Layout.fillWidth: true
        Layout.minimumWidth: 0
        Layout.maximumWidth: Math.ceil(valueText.implicitWidth)
        Layout.alignment: Qt.AlignVCenter
    }

    // Right-side content slot (status pills, counts, buttons)
}
