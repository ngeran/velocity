// =============================================================================
// SettingsHeaderCard.qml — the page head (where a page has no hero)
// =============================================================================
// One 18 px bold title, a subtitle the caller binds to real state, and an
// optional right-aligned badge slot. Pure presentation — the caller owns all
// strings and state; nothing here touches services.
//
// No eyebrow (draft §3.3; DESIGN.md: never stack a second small label above a
// heading). The masthead's breadcrumb already says which page this is, so
// `eyebrow` is accepted — 7 call sites pass it — and not drawn.
//
//   SettingsHeaderCard {
//       title: "About & Health"
//       subtitle: root.lastRun === null ? "no data yet" : root.lastRun.ts
//       StatusBadge { label: "HEALTHY"; kind: "ok" }
//   }
//
// PUBLIC API (unchanged):
//   property string eyebrow     accepted, not drawn
//   property string title       the page title, in sentence case
//   property string subtitle    one line of real state; "" draws no line
//   default property badge      the right-aligned slot (StatusBadge, BarButton)
// =============================================================================

import QtQuick
import QtQuick.Layouts
import "../config" as Config

ColumnLayout {
    id: root

    property string eyebrow: ""
    property string title: ""
    property string subtitle: ""
    default property alias badge: badgeSlot.data

    spacing: Config.Tokens.spacingXs

    RowLayout {
        Layout.fillWidth: true
        spacing: Config.Tokens.spacingMd

        Text {
            text: root.title
            font.family: Config.SettingsConfig.fontFamily
            font.pixelSize: Config.SettingsConfig.fontSizeTitle
            font.bold: true
            color: Config.ThemeConfig.colors.text
            elide: Text.ElideRight
            Layout.fillWidth: true
            Layout.minimumWidth: 0
        }

        // Right-aligned badge slot (StatusBadge and friends)
        RowLayout {
            id: badgeSlot
            spacing: Config.Tokens.spacingSm
        }
    }

    Text {
        visible: root.subtitle !== ""
        text: root.subtitle
        font.family: Config.SettingsConfig.fontFamily
        font.pixelSize: Config.SettingsConfig.fontSizeBody
        color: Config.ThemeConfig.colors.textDim
        elide: Text.ElideRight
        Layout.fillWidth: true
        Layout.minimumWidth: 0
    }
}
