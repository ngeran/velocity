// =============================================================================
// WifiListView.qml — NETWORK section: Network Monitor (Omarchy mockup port)
// =============================================================================
//   HEADER          glyph tile · SSID · ONLINE badge · band/security line ·
//                   QR button · wifi power toggle
//   TELEMETRY       8 datasheet rows — ping · loss · rx ↓ · tx ↑ ·
//                   downloaded · uploaded · ip · gateway
//   DNS PROVIDER    DHCP | Cloudflare | Google | Custom segmented control
//                   (nmcli con mod + con up; Custom = inline servers input)
//   SPEED TEST      last bar-run result (state file, read-only) · RUN IN BAR
//   KNOWN NETWORKS  the connected profile card
//   OTHER NETWORKS  scan rows — click to connect (secured ⇒ inline password;
//                   list FROZEN while typing — Repeater array-identity trap)
//   QR OVERLAY      white matrix card (qrencode) toggled from the header
//
// Backed by Services.HostBridge.network. All colours are live ThemeConfig
// tokens. List freeze/capacity logic preserved (see memory notes — do not
// "simplify" it back to a live binding).
//
// Settings redesign, S10b: the section labels are `SectionHeader`, the eight
// readouts are `InfoStatRow` datasheet rows, the two status badges are
// `HudChip`; boxes are square, type and durations read tokens, glyphs are
// escapes. Handlers, bindings and the list state are as they were.
// =============================================================================

import QtQuick
import QtQuick.Layouts
import "../config" as Config
import "../services" as Services
import "../lib/age.mjs" as Age

// Root is an Item SHELL: the layout fills it, and the QR overlay is a
// SIBLING — a full-view overlay can neither use anchors inside a ColumnLayout
// nor occupy a layout slot of its own.
Item {
    id: viewRoot

    // Speed-test results are written by the bar (H1) — refresh on show.
    onVisibleChanged: if (visible) view.svc.refreshLastTest()

    // The view's own `visible` flag is its section gate (TerminalBody binds
    // it). It stays true while another TAB is current: the shell hides the
    // slot Loader and leaves the page's flag alone, and CONTROL is a light
    // tab that stays loaded. `rendered` asks the whole ancestor chain, so a
    // slow tick stops on a tab switch as well as on a section switch. (Every
    // `visible` read in the walk is a binding dependency.)
    readonly property bool rendered: viewRoot.ancestorsShown()
    function ancestorsShown() {
        for (var p = viewRoot; p !== null; p = p.parent)
            if (!p.visible) return false
        return true
    }

    ColumnLayout {
        id: view
        anchors.fill: parent
        spacing: Config.ControlConfig.space2

    readonly property var connectionState: Services.HostBridge.network.connectionStatus
    readonly property var svc: Services.HostBridge.network
    readonly property bool linkUp: view.connectionState.connected === true
    // "↓ 234.1 · ↑ 41.2 Mbps · 2h ago" — last bar-run speed test (H1 file).
    readonly property string lastTestLine: {
        const t = view.svc.lastTest
        if (!t) return "no test yet — runs on the bar"
        return "↓ " + Number(t.downMbps).toFixed(1) + " · ↑ " + Number(t.upMbps).toFixed(1)
               + " Mbps · " + Age.ageLabel(t.ts)
    }

    function fmtRate(kbps) {
        return kbps < 1024 ? kbps.toFixed(0) + " KB/s" : (kbps / 1024).toFixed(1) + " MB/s"
    }
    function fmtTotal(mb) { return mb >= 1024 ? (mb / 1024).toFixed(2) + " GB" : mb.toFixed(1) + " MB" }

    // Nerd-font wifi-strength glyphs (4 bars → 1 bar → offline)
    function sigIcon(s) {
        return !view.linkUp && s === 0 ? "\u{F092D}"
             : s >= 70 ? "\u{F0928}" : s >= 40 ? "\u{F0925}" : s >= 20 ? "\u{F0922}" : "\u{F091F}"
    }

    // Status line under the SSID — band • security • link speed.
    readonly property string statusLine: {
        if (!view.linkUp) return view.connectionState.wifiEnabled ? "not connected" : "wifi radio off"
        var parts = []
        if (view.connectionState.band !== "") parts.push(view.connectionState.band.replace(" ", "").toUpperCase())
        if (view.connectionState.security !== "") parts.push(view.connectionState.security.toUpperCase())
        if (view.connectionState.linkSpeed !== "") parts.push(view.connectionState.linkSpeed.toUpperCase())
        return parts.length ? parts.join("  \u2022  ") : "connected"
    }

    // ── list state ──────────────────────────────────────────────────────────
    property bool anyRowEditing: false
    property string editingSsid: ""    // which OTHER row shows the password field

    readonly property var otherNets: {
        var all = Services.HostBridge.network.wifiNetworks
        var out = []
        for (var i = 0; i < all.length; i++)
            if (!all[i].inUse && all[i].ssid !== "") out.push(all[i])
        out.sort(function(a, b) { return b.signal - a.signal })
        return out
    }

    // HELD FROZEN while a row edits its password (array identity resets the
    // Repeater and kills the half-typed password — see file header).
    property var frozenNets: []
    onOtherNetsChanged: if (!anyRowEditing) frozenNets = otherNets
    onAnyRowEditingChanged: if (!anyRowEditing && frozenNets !== otherNets) frozenNets = otherNets
    Component.onCompleted: frozenNets = otherNets

    property bool showQr: false
    onShowQrChanged: if (showQr) Services.HostBridge.network.generateQr()

    // ── shared bits ──────────────────────────────────────────────────────────

    // The page's on/off switch: the synced CardToggle with this root's token
    // hooks (`primary` is the control-state ink; the quietest hairline is the
    // resting edge). Same contract: the caller owns `checked` and flips it
    // in `onToggled`.
    component Toggle: CardToggle {
        accentColor: Config.ThemeConfig.colors.primary
        textColor: Config.ThemeConfig.colors.text
        outlineColor: Config.ThemeConfig.colors.outlineVariant
    }

    component Hairline: Rectangle {
        Layout.fillWidth: true; height: 1
        color: Config.ThemeConfig.colors.outlineVariant
    }

    // ═════════════════════════════════════════════════════════════════════════
    // 1. HEADER — glyph tile · SSID · badge · status line · QR · power toggle
    // ═════════════════════════════════════════════════════════════════════════
    RowLayout {
        Layout.fillWidth: true
        spacing: 10

        // Glyph tile
        Rectangle {
            Layout.preferredWidth: 44; Layout.preferredHeight: 44
            radius: 0
            color: Config.ThemeConfig.tint(Config.ThemeConfig.colors.surface, 0.7)
            border.color: Config.ThemeConfig.colors.outlineVariant; border.width: 1
            Text {
                anchors.centerIn: parent
                text: view.connectionState.wifiEnabled ? view.sigIcon(view.connectionState.signal) : "\u{F092D}"
                font.family: Config.ControlConfig.fontNerd; font.pixelSize: Config.SettingsConfig.fontSizeTitle
                color: view.linkUp ? Config.ThemeConfig.colors.success : Config.ThemeConfig.colors.textDim
            }
        }

        ColumnLayout {
            spacing: 2
            Layout.fillWidth: true

            RowLayout {
                spacing: 8
                Text {
                    text: view.connectionState.ssid !== "" ? view.connectionState.ssid : (view.connectionState.iface !== "" ? view.connectionState.iface : "No connection")
                    font.family: Config.ControlConfig.fontNerd; font.pixelSize: Config.SettingsConfig.fontSizeBody
                    font.bold: true; color: Config.ThemeConfig.colors.text
                    elide: Text.ElideRight
                    Layout.maximumWidth: 260
                }
                // ONLINE badge — the synced chip in its active (filled) state
                HudChip {
                    visible: view.linkUp
                    text: "ONLINE"
                    accent: Config.ThemeConfig.colors.success
                    filled: true
                }
            }

            Text {
                text: view.statusLine
                font.family: Config.ControlConfig.fontNerd; font.pixelSize: Config.ControlConfig.fontSmall
                font.letterSpacing: 1.6
                color: Config.ThemeConfig.colors.textDim
            }
        }

        Item { Layout.fillWidth: true }

        // QR button — toggles the share-code overlay
        Rectangle {
            Layout.preferredWidth: 34; Layout.preferredHeight: 34
            radius: 0
            color: qrMa.containsMouse || view.showQr
                   ? Config.ThemeConfig.tint(Config.ControlConfig.accent, 0.16)
                   : Config.ThemeConfig.tint(Config.ThemeConfig.colors.surface, 0.7)
            border.color: qrMa.containsMouse || view.showQr
                          ? Config.ControlConfig.accent
                          : Config.ThemeConfig.colors.outlineVariant
            border.width: 1
            Behavior on color { ColorAnimation { duration: Config.MotionConfig.snap } }
            Text {
                anchors.centerIn: parent
                text: "\u{F0004}"
                font.family: Config.ControlConfig.fontNerd; font.pixelSize: Config.SettingsConfig.fontSizeBody
                color: view.showQr ? Config.ControlConfig.accent : Config.ThemeConfig.colors.text
            }
            MouseArea {
                id: qrMa; anchors.fill: parent; hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onClicked: view.showQr = !view.showQr
            }
        }

        // Wi-Fi power toggle
        Toggle {
            checked: view.connectionState.wifiEnabled
            Layout.alignment: Qt.AlignVCenter
            onToggled: Services.HostBridge.network.toggleWifi()
        }
    }

    Hairline {}

    // ═════════════════════════════════════════════════════════════════════════
    // 2. TELEMETRY — the eight readouts as datasheet rows (label · leader ·
    // value), two columns of four, in the old reading order. A GridLayout:
    // a plain Grid is a POSITIONER (Layout.fillWidth is invisible to it).
    // ═════════════════════════════════════════════════════════════════════════
    GridLayout {
        Layout.fillWidth: true
        columns: 2
        columnSpacing: Config.Tokens.spacingMd
        rowSpacing: Config.Tokens.spacingXs

        InfoStatRow { Layout.fillWidth: true; label: "PING"
            value: view.svc.latencyMs >= 0 ? Math.round(view.svc.latencyMs) + " ms" : "\u2014" }
        InfoStatRow { Layout.fillWidth: true; label: "PACKET LOSS"
            value: view.svc.latencyMs >= 0 ? view.svc.lossPct.toFixed(0) + "%" : "\u2014" }
        // The arrow follows the value, as the old cell's unit did (the
        // row's default slot is the space after the value).
        InfoStatRow { Layout.fillWidth: true; label: "RECEIVING"; accentValue: true
            value: view.fmtRate(view.svc.trafficRxKB)
            Text { text: "\u2193"
                font.family: Config.ControlConfig.fontNerd; font.pixelSize: Config.ControlConfig.fontLabel
                color: Config.ThemeConfig.colors.accent } }
        InfoStatRow { Layout.fillWidth: true; label: "SENDING"; accentValue: true
            value: view.fmtRate(view.svc.trafficTxKB)
            Text { text: "\u2191"
                font.family: Config.ControlConfig.fontNerd; font.pixelSize: Config.ControlConfig.fontLabel
                color: Config.ThemeConfig.colors.accent } }
        InfoStatRow { Layout.fillWidth: true; label: "DOWNLOADED"
            value: view.fmtTotal(view.svc.rxTotalMB) }
        InfoStatRow { Layout.fillWidth: true; label: "UPLOADED"
            value: view.fmtTotal(view.svc.txTotalMB) }
        InfoStatRow { Layout.fillWidth: true; label: "IP ADDRESS"
            value: view.connectionState.ip !== "" ? view.connectionState.ip : "\u2014" }
        InfoStatRow { Layout.fillWidth: true; label: "GATEWAY"
            value: view.connectionState.gateway !== "" ? view.connectionState.gateway : "\u2014" }
    }

    Hairline {}

    // ═════════════════════════════════════════════════════════════════════════
    // 3. DNS PROVIDER — DHCP | Cloudflare | Google | Custom
    // ═════════════════════════════════════════════════════════════════════════
    ColumnLayout {
        Layout.fillWidth: true
        spacing: 6

        // The result line sits in the header's right-hand slot, after the leader.
        SectionHeader {
            Layout.fillWidth: true
            title: "DNS PROVIDER"
            Text {
                visible: view.svc.dnsResult !== ""
                text: view.svc.dnsResult
                font.family: Config.ControlConfig.fontNerd; font.pixelSize: Config.ControlConfig.fontSmall
                color: Config.ThemeConfig.colors.textDim
                elide: Text.ElideRight
                Layout.maximumWidth: 360
            }
        }

        RowLayout {
            Layout.fillWidth: true
            spacing: 8

            Repeater {
                model: [
                    { key: "dhcp",      label: "DHCP" },
                    { key: "cloudflare", label: "Cloudflare" },
                    { key: "google",    label: "Google" },
                    { key: "custom",    label: "Custom" }
                ]

                delegate: Rectangle {
                    // Inline-literal model → implicit modelData (the required-
                    // property form breaks with JS-array models — memory note).
                    readonly property var seg: modelData
                    readonly property bool isOn: view.svc.dnsMode === seg.key
                    Layout.fillWidth: true
                    Layout.preferredHeight: 28
                    radius: 0
                    color: isOn ? Config.ThemeConfig.tint(Config.ThemeConfig.colors.surface, 0.9)
                              : segMa.containsMouse
                                ? Config.ThemeConfig.tint(Config.ThemeConfig.colors.surface, 0.5)
                                : "transparent"
                    border.color: isOn ? Config.ControlConfig.accent
                                     : Config.ThemeConfig.colors.outlineVariant
                    border.width: 1
                    Behavior on color { ColorAnimation { duration: Config.MotionConfig.snap } }
                    Behavior on border.color { ColorAnimation { duration: Config.MotionConfig.snap } }

                    Text {
                        anchors.centerIn: parent
                        text: parent.seg.label
                        font.family: Config.SettingsConfig.fontFamily; font.pixelSize: Config.SettingsConfig.fontSizeSmall
                        font.bold: parent.isOn
                        color: parent.isOn ? Config.ThemeConfig.colors.text
                                         : Config.ThemeConfig.colors.textDim
                    }

                    MouseArea {
                        id: segMa
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: {
                            if (parent.seg.key === "custom") {
                                view.svc.dnsMode = "custom"
                            } else if (!parent.isOn) {
                                view.svc.applyDns(parent.seg.key, "")
                            }
                        }
                    }
                }
            }
        }

        // Custom servers input — visible in custom mode
        RowLayout {
            Layout.fillWidth: true
            spacing: 8
            visible: view.svc.dnsMode === "custom"

            Rectangle {
                Layout.fillWidth: true
                Layout.preferredHeight: 26
                radius: 0
                color: Config.ThemeConfig.tint(Config.ThemeConfig.colors.surface, 0.7)
                border.color: customInput.activeFocus ? Config.ControlConfig.accent
                                                      : Config.ThemeConfig.colors.outlineVariant
                border.width: 1
                TextInput {
                    id: customInput
                    anchors.fill: parent; anchors.leftMargin: 10; anchors.rightMargin: 10
                    verticalAlignment: TextInput.AlignVCenter
                    color: Config.ThemeConfig.colors.text
                    font.family: Config.ControlConfig.fontNerd; font.pixelSize: Config.ControlConfig.fontSmall
                    text: view.svc.customDns
                    selectByMouse: true
                    onEditingFinished: view.svc.customDns = text
                    Text {
                        anchors.fill: parent; visible: parent.text === ""
                        text: "e.g. 9.9.9.9 149.112.112.112"
                        font.family: Config.ControlConfig.fontNerd; font.pixelSize: Config.ControlConfig.fontSmall
                        verticalAlignment: Text.AlignVCenter
                        color: Config.ThemeConfig.colors.textDim
                    }
                }
            }

            Rectangle {
                Layout.preferredWidth: 70; Layout.preferredHeight: 26
                radius: 0
                color: applyMa.containsMouse
                       ? Config.ThemeConfig.tint(Config.ControlConfig.accent, 0.2)
                       : Config.ThemeConfig.tint(Config.ControlConfig.accent, 0.1)
                border.color: Config.ControlConfig.accent; border.width: 1
                Text {
                    anchors.centerIn: parent
                    text: "APPLY"
                    font.family: Config.SettingsConfig.fontFamily; font.pixelSize: Config.SettingsConfig.fontSizeSmall
                    font.bold: true; color: Config.ControlConfig.accent
                }
                MouseArea {
                    id: applyMa; anchors.fill: parent; hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: view.svc.applyDns("custom", view.svc.customDns)
                }
            }
        }
    }

    // ═════════════════════════════════════════════════════════════════════════
    // 4. SPEED TEST — the bar owns the test (H1): last result read-only from
    //    $XDG_STATE_HOME/velocity/speedtest.json · RUN IN BAR forwards one IPC
    // ═════════════════════════════════════════════════════════════════════════
    SectionHeader {
        Layout.fillWidth: true
        title: "SPEED TEST"
        value: view.lastTestLine
        valueColor: view.svc.lastTest !== null
                     ? Config.ThemeConfig.colors.success : Config.ThemeConfig.colors.textDim

        // The action sits in the header's right-hand slot.
        Rectangle {
            Layout.preferredWidth: 108; Layout.preferredHeight: 26
            radius: 0
            color: runMa.containsMouse
                   ? Config.ThemeConfig.tint(Config.ThemeConfig.colors.surface, 0.8)
                   : Config.ThemeConfig.tint(Config.ThemeConfig.colors.surface, 0.5)
            border.color: Config.ThemeConfig.colors.outlineVariant; border.width: 1
            Row {
                anchors.centerIn: parent
                spacing: 5
                Text {
                    text: "RUN IN BAR"
                    font.family: Config.SettingsConfig.fontFamily; font.pixelSize: Config.SettingsConfig.fontSizeSmall
                    font.bold: true; color: Config.ThemeConfig.colors.text
                    anchors.verticalCenter: parent.verticalCenter
                }
                Text {
                    text: "\u203A"
                    font.family: Config.ControlConfig.fontNerd; font.pixelSize: Config.ControlConfig.fontLabel
                    color: Config.ThemeConfig.colors.textDim
                    anchors.verticalCenter: parent.verticalCenter
                }
            }
            MouseArea {
                id: runMa; anchors.fill: parent; hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onClicked: view.svc.runSpeedTestInBar()
            }
        }
    }
    // The bar writes the result tmp+mv and FileView doesn't fire on rename —
    // re-read on show plus a slow tick while on screen (CoreEngine /proc idiom).
    Timer {
        // T4.3: dashboard-gated too (CoreSystemPane idiom) — the slow tick
        // ran on behind the hidden window. S10b: `rendered` also stops it
        // while another tab is current (CONTROL stays loaded).
        interval: 10000; repeat: true
        running: Config.SharedState.dashboardVisible && viewRoot.rendered
        onTriggered: view.svc.refreshLastTest()
    }

    // ═════════════════════════════════════════════════════════════════════════
    // 5. KNOWN NETWORKS — the connected profile
    // ═════════════════════════════════════════════════════════════════════════
    SectionHeader { Layout.fillWidth: true; title: "KNOWN NETWORKS"; visible: view.linkUp }

    Rectangle {
        Layout.fillWidth: true
        Layout.preferredHeight: 44
        radius: 0
        visible: view.linkUp
        color: Config.ThemeConfig.tint(Config.ThemeConfig.colors.surface, 0.6)
        border.color: Config.ThemeConfig.colors.outlineVariant; border.width: 1

        RowLayout {
            anchors.fill: parent
            anchors.leftMargin: 12; anchors.rightMargin: 12
            spacing: 10

            Text {
                text: view.sigIcon(view.connectionState.signal)
                font.family: Config.ControlConfig.fontNerd; font.pixelSize: Config.SettingsConfig.fontSizeBody
                color: Config.ThemeConfig.colors.success
            }
            // Plain Column POSITIONER — the nested-ColumnLayout-in-RowLayout
            // indented its children ~60px for no reason the layout docs
            // explain; a positioner pins them to the column's left edge.
            Column {
                spacing: 1
                Text {
                    text: view.connectionState.ssid
                    font.family: Config.ControlConfig.fontNerd; font.pixelSize: Config.ControlConfig.fontLabel
                    font.bold: true; color: Config.ThemeConfig.colors.text
                    elide: Text.ElideRight; width: Math.min(implicitWidth, 320)
                }
                Text {
                    text: "Connected"
                    font.family: Config.SettingsConfig.fontFamily; font.pixelSize: Config.SettingsConfig.fontSizeSmall
                    color: Config.ThemeConfig.colors.textDim
                }
            }
            Item { Layout.fillWidth: true }
            Text {
                text: "\u{F033E}"
                font.family: Config.ControlConfig.fontNerd; font.pixelSize: Config.SettingsConfig.fontSizeLabel
                color: Config.ThemeConfig.colors.textDim
            }
        }
    }

    // ═════════════════════════════════════════════════════════════════════════
    // 6. OTHER NETWORKS — click to switch (secured ⇒ inline password)
    // ═════════════════════════════════════════════════════════════════════════
    SectionHeader { Layout.fillWidth: true; title: "OTHER NETWORKS" }

    ColumnLayout {
        id: listViewport
        Layout.fillWidth: true
        Layout.fillHeight: true
        clip: true
        spacing: 2

        Repeater {
            model: view.frozenNets

            delegate: ColumnLayout {
                id: netRow
                required property var modelData
                readonly property bool editing: view.editingSsid === modelData.ssid
                readonly property bool connecting: view.svc.connectingTo === modelData.ssid
                Layout.fillWidth: true
                spacing: 0

                Rectangle {
                    Layout.fillWidth: true
                    Layout.preferredHeight: 30
                    radius: 0
                    color: rowMa.containsMouse || netRow.editing
                           ? Config.ThemeConfig.tint(Config.ThemeConfig.colors.surface, 0.6)
                           : "transparent"

                    RowLayout {
                        anchors.fill: parent
                        anchors.leftMargin: 10; anchors.rightMargin: 10
                        spacing: 10

                        Text {
                            text: view.sigIcon(netRow.modelData.signal)
                            font.family: Config.ControlConfig.fontNerd; font.pixelSize: Config.SettingsConfig.fontSizeLabel
                            color: netRow.modelData.signal >= 60
                                   ? Config.ThemeConfig.colors.text : Config.ThemeConfig.colors.textDim
                            Layout.alignment: Qt.AlignVCenter
                        }
                        Text {
                            text: netRow.modelData.ssid
                            font.family: Config.ControlConfig.fontNerd; font.pixelSize: Config.ControlConfig.fontSmall
                            color: Config.ThemeConfig.colors.text
                            elide: Text.ElideRight
                            Layout.fillWidth: true
                            Layout.maximumWidth: 300
                        }
                        Item { Layout.fillWidth: true }
                        Text {
                            text: (netRow.modelData.band || "").replace(" ", "")
                            font.family: Config.ControlConfig.fontNerd; font.pixelSize: Config.ControlConfig.fontSmall
                            color: Config.ThemeConfig.colors.textDim
                            Layout.alignment: Qt.AlignVCenter
                        }
                        Text {
                            visible: netRow.modelData.security !== ""
                            text: "\u{F033E}"
                            font.family: Config.ControlConfig.fontNerd; font.pixelSize: Config.ControlConfig.fontLabel
                            color: Config.ThemeConfig.colors.textDim
                            Layout.alignment: Qt.AlignVCenter
                        }
                        Text {
                            visible: netRow.connecting
                            text: "\u2026"
                            font.family: Config.ControlConfig.fontNerd; font.pixelSize: Config.ControlConfig.fontSmall
                            color: Config.ControlConfig.accent
                            Layout.alignment: Qt.AlignVCenter
                        }
                    }

                    MouseArea {
                        id: rowMa
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: {
                            if (netRow.modelData.security === "") {
                                view.svc.connectWifi(netRow.modelData.ssid, "")
                            } else {
                                view.editingSsid = netRow.editing ? "" : netRow.modelData.ssid
                            }
                        }
                    }
                }

                // Inline password row (secured networks) — freezes the list.
                Rectangle {
                    Layout.fillWidth: true
                    Layout.preferredHeight: netRow.editing ? 32 : 0
                    visible: netRow.editing
                    radius: 0
                    color: Config.ThemeConfig.tint(Config.ThemeConfig.colors.surface, 0.4)
                    border.color: Config.ThemeConfig.colors.outlineVariant; border.width: 1

                    RowLayout {
                        anchors.fill: parent
                        anchors.leftMargin: 10; anchors.rightMargin: 8
                        spacing: 8
                        visible: netRow.editing

                        Text {
                            text: "\u{F033E}"
                            font.family: Config.ControlConfig.fontNerd; font.pixelSize: Config.ControlConfig.fontLabel
                            color: Config.ThemeConfig.colors.textDim
                        }
                        Rectangle {
                            Layout.fillWidth: true
                            Layout.preferredHeight: 22
                            radius: 0
                            color: Config.ThemeConfig.tint(Config.ThemeConfig.colors.surface, 0.9)
                            border.color: pwInput.activeFocus ? Config.ControlConfig.accent
                                                              : Config.ThemeConfig.colors.outlineVariant
                            border.width: 1
                            TextInput {
                                id: pwInput
                                anchors.fill: parent; anchors.leftMargin: 8; anchors.rightMargin: 8
                                verticalAlignment: TextInput.AlignVCenter
                                echoMode: TextInput.Password
                                color: Config.ThemeConfig.colors.text
                                font.family: Config.ControlConfig.fontNerd; font.pixelSize: Config.ControlConfig.fontSmall
                                selectByMouse: true
                                onAccepted: view.svc.connectWifi(netRow.modelData.ssid, text)
                            }
                        }
                        Text {
                            text: "CONNECT"
                            font.family: Config.SettingsConfig.fontFamily; font.pixelSize: Config.SettingsConfig.fontSizeSmall
                            font.bold: true; color: Config.ControlConfig.accent
                            MouseArea {
                                anchors.fill: parent; anchors.margins: -6
                                cursorShape: Qt.PointingHandCursor
                                onClicked: view.svc.connectWifi(netRow.modelData.ssid, pwInput.text)
                            }
                        }
                        Text {
                            text: "\u2715"
                            font.family: Config.ControlConfig.fontNerd; font.pixelSize: Config.ControlConfig.fontSmall
                            color: Config.ThemeConfig.colors.textDim
                            MouseArea {
                                anchors.fill: parent; anchors.margins: -6
                                cursorShape: Qt.PointingHandCursor
                                onClicked: view.editingSsid = ""
                            }
                        }
                    }
                }

                // Per-row connect error surfaced once, under the list.
            }
        }

        Text {
            Layout.fillWidth: true
            visible: view.svc.lastConnectError !== ""
            text: view.svc.lastConnectError
            font.family: Config.ControlConfig.fontNerd; font.pixelSize: Config.ControlConfig.fontSmall
            color: Config.ThemeConfig.colors.error
            elide: Text.ElideRight
            Layout.leftMargin: 10
        }

        Text {
            Layout.leftMargin: 10
            visible: view.frozenNets.length === 0 && !view.svc.scanning
            text: view.linkUp ? "// no other networks in range" : "// connect to see networks"
            font.family: Config.SettingsConfig.fontFamily; font.pixelSize: Config.SettingsConfig.fontSizeSmall
            color: Config.ThemeConfig.colors.textDim
        }
    }

    }   // ColumnLayout (view)

    // ═════════════════════════════════════════════════════════════════════════
    // QR OVERLAY — share code for the connected network. Sibling of the
    // layout (NOT a layout child): anchors.fill is legal here.
    // ═════════════════════════════════════════════════════════════════════════
    Rectangle {
        anchors.fill: parent
        visible: view.showQr
        z: 20
        // settings ThemeConfig has no withAlpha — plain rgba from tokens.
        color: Qt.rgba(Config.ThemeConfig.colors.background.r,
                       Config.ThemeConfig.colors.background.g,
                       Config.ThemeConfig.colors.background.b, 0.88)

        MouseArea { anchors.fill: parent; onClicked: view.showQr = false }

        ColumnLayout {
            anchors.centerIn: parent
            spacing: 10

            Text {
                text: view.svc.qrSsid !== "" ? view.svc.qrSsid : "\u2014"
                font.family: Config.ControlConfig.fontNerd; font.pixelSize: Config.SettingsConfig.fontSizeBody
                font.bold: true; color: Config.ThemeConfig.colors.text
                Layout.alignment: Qt.AlignHCenter
            }

            // The white matrix card: a QR code needs its own contrast, so the
            // two colours here are the code's, not theme inks.
            Rectangle {
                Layout.alignment: Qt.AlignHCenter
                width: qrDraw.matrix.length > 0 ? qrDraw.matrix[0].length * qrDraw.modulePx + qrDraw.quiet * 2 * qrDraw.modulePx : 120
                height: qrDraw.matrix.length > 0 ? qrDraw.matrix.length * qrDraw.modulePx + qrDraw.quiet * 2 * qrDraw.modulePx : 60
                color: "#ffffff"
                radius: 0

                Grid {
                    id: qrDraw
                    property var matrix: view.svc.qrMatrix
                    property int modulePx: 4
                    property int quiet: 3
                    anchors.centerIn: parent
                    columns: matrix.length > 0 ? matrix[0].length : 0
                    visible: matrix.length > 0

                    Repeater {
                        model: qrDraw.matrix.length > 0 ? qrDraw.matrix[0].length * qrDraw.matrix.length : 0

                        Rectangle {
                            readonly property int row: Math.floor(index / (qrDraw.matrix.length > 0 ? qrDraw.matrix[0].length : 1))
                            readonly property int col: index % (qrDraw.matrix.length > 0 ? qrDraw.matrix[0].length : 1)
                            readonly property bool dark: {
                                if (qrDraw.matrix.length === 0 || row >= qrDraw.matrix.length) return false
                                var line = qrDraw.matrix[row] || ""
                                return col < line.length && line.charAt(col) === "1"
                            }
                            width: qrDraw.modulePx; height: qrDraw.modulePx
                            color: dark ? "#1a1a1a" : "#ffffff"
                        }
                    }
                }

                Text {
                    anchors.centerIn: parent
                    visible: view.svc.qrMatrix.length === 0
                    text: view.svc.qrError !== "" ? view.svc.qrError : "generating\u2026"
                    font.family: Config.SettingsConfig.fontFamily; font.pixelSize: Config.SettingsConfig.fontSizeSmall
                    color: "#1a1a1a"
                    width: parent.width - 16
                    wrapMode: Text.Wrap
                    horizontalAlignment: Text.AlignHCenter
                }
            }

            Row {
                Layout.alignment: Qt.AlignHCenter
                spacing: 8
                // Security chip — the synced chip in its active (filled) state
                HudChip {
                    text: view.svc.qrSecurity !== "" ? view.svc.qrSecurity : "OPEN"
                    accent: Config.ThemeConfig.colors.primary
                    filled: true
                }
                Text {
                    text: view.svc.qrPassword !== "" ? "P:" + view.svc.qrPassword : ""
                    font.family: Config.ControlConfig.fontNerd; font.pixelSize: Config.ControlConfig.fontSmall
                    color: Config.ThemeConfig.colors.textDim
                    anchors.verticalCenter: parent.verticalCenter
                }
            }

            Text {
                text: "click anywhere to close"
                font.family: Config.SettingsConfig.fontFamily; font.pixelSize: Config.SettingsConfig.fontSizeSmall
                color: Config.ThemeConfig.colors.textDim
                Layout.alignment: Qt.AlignHCenter
            }
        }
    }
}
