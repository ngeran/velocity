// =============================================================================
// BtDeviceRow.qml — one bluetooth device row (tactical HUD)
// S11: type tokens, square corners, MotionConfig durations, glyphs escaped; behaviour unchanged.
// =============================================================================
// Reads `dev`: { mac, name, alias, icon, connected, paired, trusted,
// battery(-1=unknown), rssi(0-100, 0=unknown) } from
// HostBridge.bluetooth (its `devices`). `beacon` selects the card context:
//   • beacon === true  → unpaired scanned device (AVAIL_BEACONS card)
//   • beacon === false → paired device (PAIRED_NODES card)
// Behaviour:
//   • connected row → left accent bar + CONNECTED chip + Disconnect button
//   • busy (pairing/connecting) → Pairing.../Connecting... label + amber tint
//   • paired row, last connect failed → FAILED chip + Retry button
//   • paired/disconnected → PAIRED chip + Connect button
//   • unpaired beacon → NEW chip + Confirm button
//   • paired row + hover → [×] forget (HostBridge.bluetooth.remove)
//
// NOTE on click handling: the row MouseArea covers the whole row, so the
// action button / [×] sub-areas would be shadowed. `propagateComposedEvents`
// lets the row decline the click (mouse.accepted = false) so it falls through
// to the buttons beneath. All colours are live
// ThemeConfig tokens; none are hardcoded.
// =============================================================================

import QtQuick
import QtQuick.Layouts
import "../config" as Config
import "../services" as Services

Item {
    id: row
    width: parent ? parent.width : 400
    height: 40

    // ── INTERFACE (instantiated by the list view) ──────────────────────────────
    property var dev: ({ mac: "", name: "", alias: "", icon: "",
                         connected: false, paired: false, trusted: false,
                         battery: -1, rssi: 0 })
    property bool beacon: false   // true = AVAIL_BEACONS, false = PAIRED_NODES

    // ── Busy state — driven by the service's serialized action queue ──────────
    readonly property bool pairing:    Services.HostBridge.bluetooth.pairingTo    === dev.mac
    readonly property bool connecting: Services.HostBridge.bluetooth.connectingTo === dev.mac
    readonly property bool busy:       pairing || connecting

    // Last connect to this mac failed (service flags non-zero exit / abort —
    // e.g. page timeout on a standby speaker). Cleared on retry (Connect →
    // Retry press) or once the device actually connects.
    readonly property bool connectFailed: Services.HostBridge.bluetooth.connectFailedTo === dev.mac

    // ── Icon glyph map (dev.icon → Nerd Font). Order matters: "headphone" and
    //    "microphone" must be tested before "phone" (both contain "phone"). ────
    readonly property string iconGlyph: {
        var i = (dev.icon || "").toLowerCase()
        if (i.indexOf("mouse")      !== -1) return "\u{F037D}"
        if (i.indexOf("keyboard")   !== -1) return "\u{F030C}"
        if (i.indexOf("headset")    !== -1) return "\u{F02CB}"
        if (i.indexOf("headphone")  !== -1) return "\u{F07CC}"
        if (i.indexOf("audio-card") !== -1) return "\u{F04C5}"
        if (i.indexOf("speaker")    !== -1) return "\u{F04C3}"
        if (i.indexOf("microphone") !== -1) return "\u{F0130}"
        if (i.indexOf("phone")      !== -1) return "\u{F011E}"
        if (i.indexOf("camera")     !== -1) return "\u{F011C}"
        if (i.indexOf("gaming")     !== -1) return "\u{F02B4}"
        if (i.indexOf("computer")   !== -1) return "\u{F08B9}"
        return "\u{F00AF}"   // generic bluetooth glyph (fallback)
    }

    // ── Signal metrics — lit-bar count + colour, derived from rssi (0-100) ────
    // beacon: ceil(rssi/25); paired: prefer rssi thresholds, fall back to battery.
    readonly property int litBeaconBars: dev.rssi > 0 ? Math.ceil(dev.rssi / 25) : 0
    readonly property int litPairedBars: {
        if (dev.rssi > 0)
            return dev.rssi >= 75 ? 4 : dev.rssi >= 50 ? 3 : dev.rssi >= 25 ? 2 : 1
        if (dev.battery >= 75) return 4
        if (dev.battery >= 50) return 3
        if (dev.battery >= 25) return 2
        if (dev.battery > 0)   return 1
        return 0
    }
    readonly property color barColor: (dev.connected || dev.rssi >= 50)
                                       ? Config.ControlConfig.accent
                                       : Config.ThemeConfig.colors.warning

    // ── State chip — text/colour shared via row props so the chip stays the
    //    single consumer of one source of truth. NEW is the "uncoloured" state
    //    (transparent bg + border colours.border; text still textDim). ─────────
    readonly property string stateText: dev.connected ? "CONNECTED"
                                     : row.busy   ? (row.pairing ? "PAIRING" : "CONNECTING")
                                     : row.connectFailed && dev.paired ? "FAILED"
                                     : dev.paired ? "PAIRED"
                                     : "NEW"
    readonly property color stateColor: dev.connected ? Config.ThemeConfig.colors.success
                                      : row.busy   ? Config.ThemeConfig.colors.warning
                                      : row.connectFailed && dev.paired ? Config.ThemeConfig.colors.error
                                      : dev.paired ? Config.ControlConfig.accent
                                      : Config.ThemeConfig.colors.textDim
    readonly property bool stateColored: dev.connected || row.busy || dev.paired

    // ── Action button label/border (Disconnect / Connect / Confirm) ───────────────
    readonly property string actionText: dev.connected ? "Disconnect"
                                         : dev.paired  ? (row.connectFailed ? "Retry" : "Connect")
                                         : "Confirm"
    readonly property color actionBorderColor: dev.connected ? Config.ThemeConfig.colors.error
                                                : Config.ControlConfig.accent

    // ── Background tint by state (sage for connected — no accent flood) ───────
    Rectangle {
        anchors.fill: parent
        radius: 0
        color: dev.connected ? Config.ThemeConfig.tint(Config.ThemeConfig.colors.success, 0.06)
               : row.busy   ? Config.ThemeConfig.tint(Config.ThemeConfig.colors.warning, 0.10)
               : ma.containsMouse ? Config.ThemeConfig.tint(Config.ThemeConfig.colors.surface, 0.6)
               : "transparent"
        Behavior on color { ColorAnimation { duration: Config.MotionConfig.flap } }
    }

    // ── Content ─────────────────────────────────────────────────────────────────
    RowLayout {
        anchors.fill: parent
        anchors.leftMargin: 10; anchors.rightMargin: 6
        spacing: 8

        // (1) Icon chip — sage when connected (the active marker), neutral
        //     when idle. Nerd Font glyph from dev.icon.
        Rectangle {
            Layout.preferredWidth: 26; Layout.preferredHeight: 26
            Layout.alignment: Qt.AlignVCenter
            radius: 0
            color: dev.connected ? Config.ThemeConfig.tint(Config.ThemeConfig.colors.success, 0.16)
                                 : Config.ThemeConfig.tint(Config.ThemeConfig.colors.surfaceContainer, 0.5)
            Text {
                anchors.centerIn: parent
                text: row.iconGlyph
                font.family: Config.ControlConfig.fontNerd; font.pixelSize: Config.SettingsConfig.fontSizeBody
                color: dev.connected ? Config.ThemeConfig.colors.success
                                      : Config.ThemeConfig.colors.textDim
            }
        }

        // (2) Name (bold when connected — sage icon chip already marks it)
        //     + caption/MAC beneath.
        ColumnLayout {
            Layout.fillWidth: true
            spacing: 0
            Text {
                Layout.fillWidth: true
                text: dev.name || dev.alias || dev.mac
                font.family: Config.ControlConfig.fontNerd; font.pixelSize: Config.ControlConfig.fontLabel
                font.bold: dev.connected
                color: row.busy ? Config.ThemeConfig.colors.warning
                                : Config.ThemeConfig.colors.text
                elide: Text.ElideRight
            }
            // Connected caption (visible only when connected)
            Text {
                Layout.fillWidth: true
                visible: dev.connected && dev.battery >= 0
                text: "Connected \u00B7 " + dev.battery + "%"
                font.family: Config.SettingsConfig.fontFamily; font.pixelSize: Config.SettingsConfig.fontSizeSmall
                color: Config.ThemeConfig.colors.textDim
                elide: Text.ElideRight
            }
            // MAC address (visible when not connected or no battery)
            Text {
                Layout.fillWidth: true
                visible: (dev.mac || "").length > 0 && (!dev.connected || dev.battery < 0)
                text: dev.mac
                font.family: Config.ControlConfig.fontNerd; font.pixelSize: Config.ControlConfig.fontSmall
                color: Config.ThemeConfig.colors.textDim
                elide: Text.ElideRight
            }
        }

        // (3) Signal meter — two render modes sharing the 66-wide slot:
        //     • beacon: 4 compact horizontal segments + "−NN dBm" label
        //     • paired: 4 rising vertical bars + "BAT NN%" label
        //     (clip:true guards the right edge if the label runs long.)
        Item {
            Layout.preferredWidth: 66; Layout.preferredHeight: row.height
            Layout.alignment: Qt.AlignVCenter
            clip: true

            // ── beacon mode: horizontal segments + dBm text ──
            RowLayout {
                id: beaconMeter
                anchors.left: parent.left; anchors.verticalCenter: parent.verticalCenter
                visible: row.beacon
                spacing: 3
                Row {
                    spacing: 1
                    Repeater {
                        model: 4
                        Rectangle {
                            width: 3; height: 3; radius: 1
                            color: index < row.litBeaconBars ? Config.ControlConfig.accent
                                                             : Config.ThemeConfig.colors.border
                            Behavior on color { ColorAnimation { duration: Config.MotionConfig.flap } }
                        }
                    }
                }
                Text {
                    visible: dev.rssi > 0
                    // dBm = round(rssi/2) − 100; rssi 0-100 → -100..-50, so always
                    // negative — show the real minus sign (U+2212) for readability.
                    text: "\u2212" + Math.abs(Math.round(dev.rssi / 2) - 100) + " dBm"
                    font.family: Config.ControlConfig.fontNerd; font.pixelSize: Config.ControlConfig.fontSmall
                    color: Config.ThemeConfig.colors.textDim
                    elide: Text.ElideRight
                }
            }

            // ── paired mode: rising vertical bars + BAT% text ──
            RowLayout {
                id: pairedMeter
                anchors.left: parent.left; anchors.verticalCenter: parent.verticalCenter
                visible: !row.beacon
                spacing: 3
                RowLayout {
                    spacing: 2
                    Repeater {
                        model: 4
                        Rectangle {
                            Layout.preferredWidth: 3
                            Layout.preferredHeight: 4 + index * 2      // 4,6,8,10 — rising bars
                            Layout.alignment: Qt.AlignBottom           // shared baseline
                            radius: 0
                            color: index < row.litPairedBars ? row.barColor
                                                            : Config.ThemeConfig.colors.border
                            Behavior on color { ColorAnimation { duration: Config.MotionConfig.flap } }
                        }
                    }
                }
                Text {
                    visible: dev.battery >= 0
                    text: "BAT " + dev.battery + "%"
                    font.family: Config.ControlConfig.fontNerd; font.pixelSize: Config.ControlConfig.fontSmall
                    color: dev.battery < 20 ? Config.ThemeConfig.colors.error
                                            : Config.ThemeConfig.colors.textDim
                    elide: Text.ElideRight
                }
            }
        }

        // (4) State chip — content-sized (min(70, label+14)), left-aligned in
        //     the 70-wide slot so the ACTION column lines up across rows.
        Item {
            Layout.preferredWidth: 70; Layout.preferredHeight: 18
            Layout.alignment: Qt.AlignVCenter
            Rectangle {
                anchors.left: parent.left; anchors.verticalCenter: parent.verticalCenter
                width: Math.min(70, stateLabel.implicitWidth + 14); height: 18
                radius: 0
                color: row.stateColored ? Config.ThemeConfig.tint(row.stateColor, 0.10)
                                        : "transparent"
                border.color: row.stateColored ? row.stateColor
                                               : Config.ThemeConfig.colors.outlineVariant
                border.width: 1
                Text {
                    id: stateLabel
                    anchors.centerIn: parent; width: parent.width - 8
                    text: row.stateText
                    font.family: Config.ControlConfig.fontNerd; font.pixelSize: Config.ControlConfig.fontSmall; font.bold: true
                    color: row.stateColor
                    elide: Text.ElideRight; horizontalAlignment: Text.AlignHCenter
                }
            }
        }

        // (5) Action button — content-sized (label+18), left-aligned in the
        //     80-wide slot. Hidden while busy; the busy label takes over.
        Item {
            Layout.preferredWidth: 80; Layout.preferredHeight: 26
            Layout.alignment: Qt.AlignVCenter
            Rectangle {
                visible: !row.busy
                anchors.left: parent.left; anchors.verticalCenter: parent.verticalCenter
                width: actionLabel.implicitWidth + 18; height: 24
                radius: 0
                color: actionMA.containsMouse ? Config.ThemeConfig.tint(row.actionBorderColor, 0.16) : "transparent"
                border.color: row.actionBorderColor; border.width: 1
                Behavior on color { ColorAnimation { duration: Config.MotionConfig.flap } }
                Text {
                    id: actionLabel
                    anchors.centerIn: parent
                    text: row.actionText
                    font.family: Config.ControlConfig.fontNerd; font.pixelSize: Config.ControlConfig.fontSmall; font.bold: true
                    color: row.actionBorderColor
                }
                MouseArea {
                    id: actionMA
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: function(mouse) {
                        mouse.accepted = true
                        if (dev.connected)   Services.HostBridge.bluetooth.disconnect(dev.mac)
                        else if (dev.paired) Services.HostBridge.bluetooth.connect(dev.mac)
                        else                 Services.HostBridge.bluetooth.pair(dev.mac)   // pair → trust → connect
                    }
                }
            }
            // Busy state label — replaces the action button while pairing/connecting.
            Text {
                visible: row.busy
                anchors.left: parent.left; anchors.leftMargin: 2
                anchors.verticalCenter: parent.verticalCenter
                text: row.pairing ? "Pairing..." : "Connecting..."
                font.family: Config.SettingsConfig.fontFamily; font.pixelSize: Config.SettingsConfig.fontSizeSmall; font.bold: true
                color: Config.ThemeConfig.colors.warning
            }
        }

        // (6) [×] forget — base 16px slot ALWAYS RESERVED so nothing shifts on
        //     hover; the glyph fades in for paired devices. Expands to 52px
        //     only when armed ("SURE?" two-step confirm — forgetting is the
        //     one irreversible action here; disconnects stay one-click).
        Item {
            id: forgetBtn
            Layout.preferredWidth: forgetArmed ? 52 : 16
            Layout.preferredHeight: 16
            Layout.alignment: Qt.AlignVCenter

            property bool forgetArmed: false
            Behavior on Layout.preferredWidth { NumberAnimation { duration: Config.MotionConfig.flap; easing.type: Easing.OutCubic } }

            Timer { id: disarmTimer; interval: 3000; onTriggered: forgetBtn.forgetArmed = false }

            Text {
                anchors.centerIn: parent
                visible: dev.paired && ma.containsMouse && !row.busy
                text: forgetBtn.forgetArmed ? "SURE?" : "\u00D7"
                font.family: Config.ControlConfig.fontNerd; font.pixelSize: forgetBtn.forgetArmed ? Config.ControlConfig.fontSmall : Config.SettingsConfig.fontSizeBody
                font.bold: true
                color: forgetBtn.forgetArmed ? Config.ThemeConfig.colors.error : Config.ThemeConfig.colors.textDim
            }
            MouseArea {
                anchors.fill: parent
                visible: dev.paired && ma.containsMouse && !row.busy
                cursorShape: Qt.PointingHandCursor
                onClicked: function(mouse) {
                    mouse.accepted = true
                    if (!forgetBtn.forgetArmed) {
                        forgetBtn.forgetArmed = true
                        disarmTimer.restart()
                    } else {
                        Services.HostBridge.bluetooth.remove(dev.mac)
                    }
                }
            }
        }
    }

    // ── Row hover (drives background tint + [×] visibility). Declines the click
    //    (mouse.accepted = false) so it falls through to the buttons beneath.
    MouseArea {
        id: ma
        anchors.fill: parent
        hoverEnabled: true
        cursorShape: Qt.PointingHandCursor
        propagateComposedEvents: true
        onClicked: function(mouse) { mouse.accepted = false }
    }
}
