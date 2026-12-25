// =============================================================================
// CoreEventsPane.qml — system event timeline (Core tab; Shibumi viewport-fit)
// =============================================================================
// The "what happened, and what changed before it" pane. Reads the log the
// bar's KernelEventRecorder collector maintains (via KernelEventReader): GPU Xids, NVRM
// errors, filesystem errors, boots, and nixos-rebuild switches.
//
// Fixed composition (§6.1 — no scrolling): spec tiles → event timeline card
// (rows visibility-clamped with honest counts) → stats footer. Crit rows
// glow error-red; switches/boots stay calm.
//
// S17 (settings redesign): square corners, type tokens and \uXXXX glyphs.
// The spec strip, the timeline and the footer keep their logic.
// =============================================================================

import QtQuick
import QtQuick.Layouts
import "../config" as Config
import "../services" as Services

ColumnLayout {
    id: root
    spacing: Config.ControlConfig.space3

    function sevColor(sev, type) {
        if (sev === "crit") return Config.ThemeConfig.colors.error
        if (type === "nix-switch") return Config.ThemeConfig.colors.primary
        return Config.ControlConfig.accent
    }

    function typeBadge(type) {
        var map = {
            "gpu-xid": "XID", "gpu-nvrm": "NVRM", "fs-error": "FS",
            "nix-switch": "SWITCH", "boot": "BOOT"
        }
        return map[type] || type.toUpperCase()
    }

    function shortTime(iso) {
        // "2026-08-22T12:56:55.623Z" → "08-22 12:56" (local)
        var d = new Date(iso)
        if (isNaN(d.getTime())) return ""
        function p(n) { return (n < 10 ? "0" : "") + n }
        return p(d.getMonth() + 1) + "-" + p(d.getDate()) + " " +
               p(d.getHours()) + ":" + p(d.getMinutes())
    }

    // ── 1. SPEC STRIP — the three glanceable answers ────────────────────
    RowLayout {
        Layout.fillWidth: true
        spacing: Config.ControlConfig.space2

        Repeater {
            model: [
                { label: "LAST GPU XID", value: Services.KernelEventReader.lastXidText,
                  sub: Services.KernelEventReader.lastXidWhen || "no Xid on record",
                  accent: Services.KernelEventReader.critCount > 0
                          ? Config.ThemeConfig.colors.error
                          : Config.ControlConfig.accent },
                { label: "CRITICAL EVENTS", value: "" + Services.KernelEventReader.critCount,
                  sub: "in tracked history",
                  accent: Services.KernelEventReader.critCount > 0
                          ? Config.ThemeConfig.colors.warning
                          : Config.ControlConfig.accent },
                { label: "LAST SWITCH", value: Services.KernelEventReader.lastSwitchText
                          .replace(/^.*nixos-btw-/, ""),
                  sub: "generation (nixpkgs)",
                  accent: Config.ThemeConfig.colors.primary }
            ]
            delegate: Rectangle {
                Layout.fillWidth: true; Layout.preferredHeight: 56
                radius: 0
                color: Config.ThemeConfig.tint(Config.ThemeConfig.colors.surface, 0.5)
                border.color: Config.ThemeConfig.colors.outlineVariant; border.width: 1
                ColumnLayout { anchors.fill: parent; anchors.margins: 8; spacing: 3
                    Text { text: modelData.label; color: modelData.accent
                           font.family: Config.SettingsConfig.fontFamily; font.pixelSize: Config.SettingsConfig.fontSizeSmall
                           font.bold: true; font.letterSpacing: 1.0 }
                    Text { text: modelData.value; color: Config.ThemeConfig.colors.text
                           font.family: Config.ControlConfig.fontNerd; font.pixelSize: Config.ControlConfig.fontLabel
                           elide: Text.ElideRight
                           Layout.fillWidth: true }
                    Text { text: modelData.sub; color: Config.ThemeConfig.colors.textDim
                           font.family: Config.SettingsConfig.fontFamily; font.pixelSize: Config.SettingsConfig.fontSizeSmall }
                }
            }
        }
    }

    // ── 2. EVENT TIMELINE (visibility-clamped — no scrolling) ───────────
    Rectangle {
        id: timelineCard
        Layout.fillWidth: true
        Layout.fillHeight: true
        radius: 0
        color: Config.ThemeConfig.tint(Config.ThemeConfig.colors.surface, 0.5)
        border.color: Config.ThemeConfig.colors.outlineVariant; border.width: 1

        // Rows are 32px; hide beyond capacity (NEVER slice the model — the
        // §6.1 CRITICAL rule; delegates persist, counts stay honest).
        readonly property int capacity: Math.max(3, Math.floor(timelineViewport.height / 32))
        readonly property int visibleCount: Math.min(Services.KernelEventReader.events.count, capacity)

        ColumnLayout {
            anchors.fill: parent; anchors.margins: 8; spacing: Config.ControlConfig.space2

            RowLayout {
                Layout.fillWidth: true
                Text { text: "EVENT TIMELINE"; color: Config.ThemeConfig.colors.textDim
                    font.family: Config.SettingsConfig.fontFamily; font.pixelSize: Config.SettingsConfig.fontSizeSmall
                    font.bold: true; font.letterSpacing: 1.0 }
                Item { Layout.fillWidth: true }
                Text { text: "NEWEST FIRST"; color: Config.ThemeConfig.colors.textDim
                    font.family: Config.SettingsConfig.fontFamily; font.pixelSize: Config.SettingsConfig.fontSizeSmall; font.letterSpacing: 0.8 }
            }

            Item {
                id: timelineViewport
                Layout.fillWidth: true
                Layout.fillHeight: true
                clip: true

                Column {
                    anchors.left: parent.left
                    anchors.right: parent.right
                    Repeater {
                        model: Services.KernelEventReader.events
                        delegate: Rectangle {
                            width: parent.width
                            visible: index < timelineCard.capacity
                            height: 32
                            radius: 0
                            color: mouse.containsMouse
                                   ? Config.ThemeConfig.tint(Config.ControlConfig.accent, 0.08)
                                   : "transparent"

                            RowLayout {
                                anchors.fill: parent; anchors.leftMargin: 8; anchors.rightMargin: 8
                                spacing: 10

                                Text { text: root.shortTime(model.ts)
                                       color: Config.ThemeConfig.colors.textDim
                                       font.family: Config.ControlConfig.fontNerd; font.pixelSize: Config.ControlConfig.fontSmall }

                                Rectangle { Layout.preferredWidth: badgeText.implicitWidth + 10
                                            Layout.preferredHeight: 16
                                            radius: 0
                                            color: "transparent"
                                            border.width: 1
                                            border.color: root.sevColor(model.sev, model.type)
                                    Text { id: badgeText; anchors.centerIn: parent
                                           text: root.typeBadge(model.type)
                                           color: root.sevColor(model.sev, model.type)
                                           font.family: Config.ControlConfig.fontNerd
                                           font.pixelSize: Config.ControlConfig.fontSmall; font.bold: true } }

                                Text { Layout.fillWidth: true
                                       text: model.data
                                       color: model.sev === "crit"
                                              ? Config.ThemeConfig.colors.text
                                              : Config.ThemeConfig.colors.textDim
                                       font.family: Config.ControlConfig.fontNerd; font.pixelSize: Config.ControlConfig.fontSmall
                                       elide: Text.ElideMiddle }
                            }
                            MouseArea { id: mouse; anchors.fill: parent; hoverEnabled: true }
                        }
                    }
                }

                Text {
                    anchors.centerIn: parent
                    visible: !Services.KernelEventReader.loaded
                    text: "reading event log\u2026"
                    color: Config.ThemeConfig.colors.textDim
                    font.family: Config.ControlConfig.fontNerd; font.pixelSize: Config.ControlConfig.fontSmall
                }

                Text {
                    anchors.centerIn: parent
                    visible: Services.KernelEventReader.loaded && Services.KernelEventReader.events.count === 0
                    text: "no events on record"
                    color: Config.ThemeConfig.colors.textDim
                    font.family: Config.ControlConfig.fontNerd; font.pixelSize: Config.ControlConfig.fontSmall
                }
            }

            Text {
                Layout.fillWidth: true
                visible: timelineCard.visibleCount < Services.KernelEventReader.events.count
                text: "+ " + (Services.KernelEventReader.events.count - timelineCard.visibleCount) + " earlier hidden"
                color: Config.ThemeConfig.colors.textDim
                font.family: Config.SettingsConfig.fontFamily; font.pixelSize: Config.SettingsConfig.fontSizeSmall
                elide: Text.ElideRight
            }
        }
    }

    // ── 3. STATS FOOTER ─────────────────────────────────────────────────
    RowLayout {
        Layout.fillWidth: true; spacing: Config.ControlConfig.space3

        Text { text: "TRACKED " + (Services.KernelEventReader.events.count)
               color: Config.ThemeConfig.colors.textDim
               font.family: Config.ControlConfig.fontNerd; font.pixelSize: Config.ControlConfig.fontSmall; font.bold: true }
        Text { text: "BOOTS " + Services.KernelEventReader.bootCount
               color: Config.ThemeConfig.colors.textDim
               font.family: Config.ControlConfig.fontNerd; font.pixelSize: Config.ControlConfig.fontSmall; font.bold: true }
        Text { text: "SWITCHES " + Services.KernelEventReader.switchCount
               color: Config.ThemeConfig.colors.textDim
               font.family: Config.ControlConfig.fontNerd; font.pixelSize: Config.ControlConfig.fontSmall; font.bold: true }
        Item { Layout.fillWidth: true }
        Text { text: "collector: bar/KernelEventRecorder \u00B7 log: events.jsonl"
               color: Config.ThemeConfig.colors.textDim; opacity: 0.7
               font.family: Config.SettingsConfig.fontFamily; font.pixelSize: Config.SettingsConfig.fontSizeSmall }
    }
}
