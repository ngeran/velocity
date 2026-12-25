// =============================================================================
// StatusBadge.qml — semantic dot + label chip (Shibumi refresh)
// =============================================================================
// Tiny status indicator: colored dot + 10px uppercase label. Colors resolve
// through ThemeConfig semantic tokens — kind drives the mapping.
//
//   kind: "ok" (success) · "warn" (warning) · "err" (error)
//         "accent" (active) · "idle" (textDim)
//
// Kept as built in the Ryoku settings pass (draft §3.9, S7a); the only change
// is the `accent` kind, which now reads the theme's one selection accent
// (`Config.ThemeConfig.colors.accent`) instead of the ControlConfig alias.
//
// PUBLIC API:
//   property string label   the status word (typed in caps)
//   property string kind    "ok" | "warn" | "err" | "accent" | "idle"
// =============================================================================

import QtQuick
import "../config" as Config

Row {
    id: root

    property string label: ""
    property string kind: "accent"

    readonly property color kindColor: kind === "ok"     ? Config.ThemeConfig.colors.success
                              : kind === "warn"   ? Config.ThemeConfig.colors.warning
                              : kind === "err"    ? Config.ThemeConfig.colors.error
                              : kind === "idle"   ? Config.ThemeConfig.colors.textDim
                                                  : Config.ThemeConfig.colors.accent

    spacing: 6

    Rectangle {
        width: 6; height: 6; radius: 3
        color: root.kindColor
        anchors.verticalCenter: parent.verticalCenter
    }

    Text {
        text: root.label
        font.family: Config.ControlConfig.fontSans
        font.pixelSize: 10
        font.bold: true
        font.letterSpacing: 0.6
        color: root.kindColor
        anchors.verticalCenter: parent.verticalCenter
    }
}
