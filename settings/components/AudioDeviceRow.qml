// =============================================================================
// AudioDeviceRow.qml — Unified audio device/stream row (parametric)
// S11: type tokens, square corners, MotionConfig durations, glyphs escaped; behaviour unchanged.
// =============================================================================
// Replaces SinkRow + SourceRow + SinkInputRow (95% dup). Supports:
//   • deviceType: "sink" | "source" | "stream"
//   • Radio ●/○ default selection for sinks/sources (not streams)
//   • Click name → setDefault (sinks/sources only)
//   • Click bar → volume seek (positional)
//   • Click mute → toggle
//
// Interface:
//   property var device      // { id, name, desc, isDefault, volume, mute, app, sink }
//   property string deviceType  // "sink" | "source" | "stream"
// =============================================================================

import QtQuick
import QtQuick.Layouts
import "../config" as Config
import "../services" as Services

Item {
    id: row
    width: parent ? parent.width : 400
    height: 36

    property var device: ({})
    property string deviceType: "sink"

    readonly property bool isStream: deviceType === "stream"
    readonly property bool isDefault: !isStream && device.isDefault

    // ── Glyph map by type ───────────────────────────────────────────────────────
    readonly property string glyph: isStream ? "\u2022" : (deviceType === "source" ? "\u{F0770}" : "\u{F057E}")
    readonly property string muteGlyph: device.mute ? "\u{F075F}" : (isStream ? "\u{F057E}" : (deviceType === "source" ? "\u{F0770}" : "\u{F057E}"))

    // ── Background tint by state ──────────────────────────────────────────────
    Rectangle {
        anchors.fill: parent
        radius: 0
        color: ma.containsMouse ? Config.ThemeConfig.tint(Config.ThemeConfig.colors.surface, 0.6) : "transparent"
        Behavior on color { ColorAnimation { duration: Config.MotionConfig.flap } }
    }

    // ── Left accent bar (default sink/source only) — inset rounded tick ─────────
    Rectangle {
        visible: row.isDefault
        anchors.left: parent.left; anchors.leftMargin: 3
        anchors.top: parent.top; anchors.topMargin: 8
        anchors.bottom: parent.bottom; anchors.bottomMargin: 8
        width: 3
        radius: 0
        color: Config.ControlConfig.accent
    }

    // ── Content ─────────────────────────────────────────────────────────────────
    RowLayout {
        anchors.fill: parent
        anchors.leftMargin: 10; anchors.rightMargin: 6
        spacing: 8

        // (1) Glyph — accent when default, else dim.
        Text {
            Layout.preferredWidth: 20; Layout.alignment: Qt.AlignVCenter
            text: row.glyph
            font.family: Config.ControlConfig.fontNerd; font.pixelSize: Config.SettingsConfig.fontSizeBody
            horizontalAlignment: Text.AlignHCenter
            color: row.isDefault ? Config.ControlConfig.accent : Config.ThemeConfig.colors.textDim
        }

        // (2) Radio button for default selection (sinks/sources only)
        Text {
            visible: !row.isStream
            Layout.preferredWidth: 12; Layout.alignment: Qt.AlignVCenter
            text: row.isDefault ? "\u25CF" : "\u25CB"
            font.family: Config.ControlConfig.fontNerd; font.pixelSize: Config.ControlConfig.fontSmall
            color: row.isDefault ? Config.ControlConfig.accent : Config.ThemeConfig.colors.textDim
            horizontalAlignment: Text.AlignHCenter
            MouseArea {
                anchors.fill: parent
                cursorShape: Qt.PointingHandCursor
                onClicked: {
                    if (!row.isDefault) {
                        if (row.deviceType === "sink") Services.HostBridge.audio.setDefaultSink(row.device.id)
                        else if (row.deviceType === "source") Services.HostBridge.audio.setDefaultSource(row.device.id)
                    }
                }
            }
        }

        // (3) Name (click → set default for sinks/sources). Bold + accent on default.
        Text {
            Layout.fillWidth: true
            text: {
                if (row.isStream) return row.device.app + (row.device.sink ? "  \u2192 " + row.device.sink : "")
                return row.device.desc || row.device.name
            }
            font.family: Config.ControlConfig.fontNerd; font.pixelSize: Config.ControlConfig.fontLabel
            font.bold: row.isDefault
            color: row.isDefault ? Config.ControlConfig.accent : Config.ThemeConfig.colors.text
            elide: Text.ElideRight
            MouseArea {
                visible: !row.isStream
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onClicked: {
                    if (row.deviceType === "sink") Services.HostBridge.audio.setDefaultSink(row.device.id)
                    else if (row.deviceType === "source") Services.HostBridge.audio.setDefaultSource(row.device.id)
                }
            }
        }

        // (4) Volume bar — click to seek (positional). Fill dims when muted.
        Rectangle {
            id: lvl
            Layout.preferredWidth: 120; Layout.preferredHeight: 6
            Layout.alignment: Qt.AlignVCenter
            radius: 0
            color: Config.ThemeConfig.colors.border
            Rectangle {
                width: parent.width * Math.max(0, Math.min(1, row.device.volume / 100))
                height: parent.height
                radius: 0
                color: row.device.mute ? Config.ThemeConfig.colors.textDim : Config.ControlConfig.accent
                Behavior on color { ColorAnimation { duration: Config.MotionConfig.flap } }
            }
            MouseArea {
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onClicked: {
                    var pct = Math.round(Math.max(0, Math.min(1, mouseX / lvl.width)) * 100)
                    if (row.deviceType === "sink") Services.HostBridge.audio.setSinkVolume(row.device.id, pct + "%")
                    else if (row.deviceType === "source") Services.HostBridge.audio.setSourceVolume(row.device.id, pct + "%")
                    else Services.HostBridge.audio.setSinkInputVolume(row.device.id, pct + "%")
                }
            }
        }

        // (5) Volume % (right-aligned mono).
        Text {
            Layout.preferredWidth: 32; Layout.alignment: Qt.AlignVCenter
            text: row.device.volume + "%"
            font.family: Config.ControlConfig.fontNerd; font.pixelSize: Config.ControlConfig.fontSmall
            color: Config.ThemeConfig.colors.textDim
            horizontalAlignment: Text.AlignRight
        }

        // (6) Mute toggle — bordered pill; border + glyph go error-red when muted.
        Rectangle {
            Layout.preferredWidth: 30; Layout.preferredHeight: 24
            Layout.alignment: Qt.AlignVCenter
            radius: 0
            color: muteMa.containsMouse ? Config.ThemeConfig.tint(Config.ThemeConfig.colors.border, 0.6) : "transparent"
            border.color: row.device.mute ? Config.ThemeConfig.colors.error : Config.ThemeConfig.colors.outlineVariant
            border.width: 1
            Behavior on color { ColorAnimation { duration: Config.MotionConfig.flap } }
            Text {
                anchors.centerIn: parent
                text: row.muteGlyph
                font.family: Config.ControlConfig.fontNerd; font.pixelSize: Config.SettingsConfig.fontSizeLabel
                color: row.device.mute ? Config.ThemeConfig.colors.error : Config.ThemeConfig.colors.textDim
            }
            MouseArea {
                id: muteMa
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onClicked: {
                    if (row.deviceType === "sink") Services.HostBridge.audio.toggleSinkMute(row.device.id)
                    else if (row.deviceType === "source") Services.HostBridge.audio.toggleSourceMute(row.device.id)
                    else Services.HostBridge.audio.toggleSinkInputMute(row.device.id)
                }
            }
        }
    }

    // ── Row hover (drives background tint). Declines the click
    //    (mouse.accepted = false) so it falls through to the targets beneath.
    MouseArea {
        id: ma
        anchors.fill: parent
        hoverEnabled: true
        cursorShape: Qt.PointingHandCursor
        propagateComposedEvents: true
        onClicked: mouse.accepted = false
    }
}
