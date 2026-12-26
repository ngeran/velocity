// =============================================================================
// VolumeBody.qml — the volume tray body: ONE fader
// =============================================================================
// Speaker glyph (click = mute) · the shared CardSlider bound to the default
// sink · its own % readout. Drag sets the volume as it goes and release
// commits it; a wheel notch over the row steps 5 %. The OSD is the feedback
// for every change here (the owner's rule): it is mapped while the pointer
// is over the slider, before any press, and every drag tick, wheel notch and
// mute click keeps it on and updates it.
// Outputs, the mic and per-app streams stay in
// Settings: OPEN IN SETTINGS > at the foot.
// Pure view — state lives in AudioService (native PipeWire). Interface
// follows NetworkCardBody: the card is injected as `tray`, settings deep
// links come back through settingsRequested(verb). Instantiated lazily by
// TrayCard on the body's first open; the card's height follows this body's
// implicitHeight, so the popup is as tall as the fader and its settings foot.
// =============================================================================

import QtQuick
import QtQuick.Layouts
import "../services" as Services
import "../config" as Config

ColumnLayout {
    id: body

    property var tray: null      // owning TrayCard (the shared body interface)
    signal settingsRequested(string verb)

    spacing: 0

    // ---- THE FADER -------------------------------------------------------------
    // One wheel target for the whole row. CardSlider's inner slider leaves
    // wheel events alone (wheelEnabled is false — probed offscreen), and a
    // WheelHandler takes the event before anything beneath it, so a notch
    // never steps twice. The same idiom as the bar's VolumeIcon.
    RowLayout {
        id: fader

        readonly property color wash: Qt.rgba(Config.BarConfig.colorText.r,
                                               Config.BarConfig.colorText.g,
                                               Config.BarConfig.colorText.b, 0.05)

        Layout.fillWidth: true
        visible: Services.AudioService.hasAudio
        spacing: Config.PopupMetrics.px(8)

        // The OSD is the owner's feedback for a volume change and must stay
        // on screen while the slider moves. A window that maps during a
        // press made the handle stop following the cursor, so the OSD is
        // mapped BEFORE any press: while the pointer is over this row a
        // timer re-shows it (each call restarts its hide timer) and a drag
        // then only updates it.
        HoverHandler {
            onHoveredChanged: {
                if (hovered) {
                    osdKeep.restart()
                    Services.OsdService.showVolume(
                        Services.AudioService.volume, Services.AudioService.muted)
                } else {
                    osdKeep.stop()
                }
            }
        }

        Timer {
            id: osdKeep
            // Hover-gated: started on enter, stopped on leave.
            interval: 500
            repeat: true
            running: false
            onTriggered: Services.OsdService.showVolume(
                Services.AudioService.volume, Services.AudioService.muted)
        }

        WheelHandler {
            onWheel: (event) => {
                if (event.angleDelta.y > 0)
                    Services.AudioService.volumeUp()
                else if (event.angleDelta.y < 0)
                    Services.AudioService.volumeDown()
                else
                    return
                // The owner's rule: every volume change here shows the OSD,
                // as the bar icon's wheel does.
                Services.OsdService.showVolume(
                    Services.AudioService.volume, Services.AudioService.muted)
            }
        }

        // The glyph is the mute toggle (the bar icon's own glyph rule).
        Rectangle {
            id: muteButton

            readonly property bool hovered: muteTap.containsMouse

            Layout.preferredWidth: Config.PopupMetrics.px(28)
            Layout.preferredHeight: Config.PopupMetrics.px(28)
            Layout.alignment: Qt.AlignVCenter
            radius: 0
            color: muteButton.hovered ? fader.wash : "transparent"

            Text {
                anchors.centerIn: parent
                text: Services.AudioService.muted ? "\u{F075F}"
                      : (Services.AudioService.volume > 50 ? "\u{F057E}" : "\u{F057F}")
                font.family: Config.BarConfig.fontNerd
                font.pixelSize: Config.BarConfig.fontSizeIcon
                color: Services.AudioService.muted ? Config.BarConfig.colorTextDim
                                                   : Config.BarConfig.colorText
            }

            MouseArea {
                id: muteTap
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onClicked: {
                    Services.AudioService.toggleMute()
                    Services.OsdService.showMute(Services.AudioService.muted)
                }
            }
        }

        // Drag writes as it goes; release re-writes the final value — the
        // source echo CardSlider's resync gate waits for, even if the last
        // dragged write were coalesced away.
        CardSlider {
            Layout.fillWidth: true
            value: Services.AudioService.volume
            dim: Services.AudioService.muted
            uiScale: Config.PopupMetrics.scale
            accentColor: Config.ThemeConfig.colors.primary
            dimColor: Config.BarConfig.colorTextDim
            textColor: Config.BarConfig.colorText
            grooveColor: Config.ThemeConfig.hairlineSoft
            onDragged: function(v) {
                Services.AudioService.setVolume(v)
                // The hover keep-alive mapped the OSD before the press; this
                // only updates it, so no window maps mid-drag.
                if (Services.OsdService.active)
                    Services.OsdService.showVolume(Math.round(v),
                        Services.AudioService.muted)
            }
            onCommitted: function(v) {
                Services.AudioService.setVolume(v)
                // Release shows the OSD for its full TTL after the drag.
                Services.OsdService.showVolume(Math.round(v),
                    Services.AudioService.muted)
            }
        }
    }

    // ---- NO DEVICE -------------------------------------------------------------
    Text {
        Layout.fillWidth: true
        visible: !Services.AudioService.hasAudio
        text: "No output device"
        font.family: Config.BarConfig.fontFamily
        font.pixelSize: Config.PopupMetrics.px(14)
        color: Config.BarConfig.colorTextDim
    }

    // ---- FOOT ------------------------------------------------------------------
    SettingsLink {
        visible: Services.AudioService.hasAudio
        verb: "openControlAudio"
        onActivated: function(v) { body.settingsRequested(v) }
    }
}
