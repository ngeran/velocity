// =============================================================================
// NotificationsPane.qml — SETTINGS tab's NOTIFICATIONS pane (P4.9)
// =============================================================================
// DND toggle, clear-all (+undo) and the expired-notification history — every
// read goes through HostBridge.notifications (the bar process's one
// NotificationService; zero private state copies here). Clear is SOFT
// (clear-as-timestamp): RESTORE brings the hidden rows back, so the undo
// button shows only while something is actually hidden. The history list is
// the reaper's archive (read notifications that expired — capped, newest
// S18b (settings redesign): type on the tokens; text fields are square (Q6).
// =============================================================================

import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import "../config" as Config
import "../services" as Services

Item {
    id: root

    // The bar's NotificationService (HostBridge.notifications) — null until
    // the bar shell attaches barServices (null-safe throughout).
    readonly property var n: Services.HostBridge.notifications
    readonly property int _whenW: 86   // fixed time column (no elide jitter)

    function _when(ts) {
        var d = new Date(ts)
        var hhmm = (d.getHours() < 10 ? "0" : "") + d.getHours() + ":" +
                   (d.getMinutes() < 10 ? "0" : "") + d.getMinutes()
        var today = new Date()
        if (d.toDateString() === today.toDateString()) return hhmm
        return (d.getMonth() + 1) + "/" + d.getDate() + " " + hhmm
    }

    // P6.5 schedule commit. `enabledArg` comes from the toggle (whose checked
    // already flipped); the fields' editingFinished keeps the current value.
    function _commitSchedule(enabledArg) {
        if (root.n === null) return
        const on = enabledArg === undefined ? root.n.scheduleEnabled : enabledArg
        const s = /^\d\d:\d\d$/.test(startField.text) ? startField.text : root.n.scheduleStart
        const e = /^\d\d:\d\d$/.test(endField.text) ? endField.text : root.n.scheduleEnd
        root.n.setSchedule(on, s, e)
    }

    // Mirror the service into the fields once the bridge attaches (the pane
    // can complete before barServices lands) — and never while a field has
    // focus (freeze-while-editing). The initial call rides the pane's existing
    // Component.onCompleted (only one is legal per object).
    onNChanged: root._syncScheduleFields()
    function _syncScheduleFields() {
        if (root.n === null) return
        if (!startField.activeFocus) startField.text = root.n.scheduleStart
        if (!endField.activeFocus) endField.text = root.n.scheduleEnd
    }

    Component.onCompleted: {
        Services.SearchIndex.register({
            title: "Notifications", tab: "settings", section: "notifications",
            keywords: "dnd do not disturb clear history bell archive", item: null })
        root._syncScheduleFields()
    }
    Component.onDestruction: Services.SearchIndex.unregister(this)

    // The page's on/off switch: the synced CardToggle with this root's token
    // hooks (`primary` is the control-state ink; the quietest hairline is the
    // resting edge). Same contract: the caller owns `checked` and flips it
    // in `onToggled`.
    component Toggle: CardToggle {
        accentColor: Config.ThemeConfig.colors.primary
        textColor: Config.ThemeConfig.colors.text
        outlineColor: Config.ThemeConfig.colors.outlineVariant
    }

    ColumnLayout {
        anchors.fill: parent
        anchors.margins: Config.ControlConfig.space4
        spacing: Config.ControlConfig.space4

        SettingsHeaderCard {
            Layout.fillWidth: true
            eyebrow: "SETTINGS"; title: "Notifications"
            subtitle: root.n === null ? "bar services not attached"
                      : root.n.model.count + " active · " + root.n.unreadCount + " unread · history " + root.n.history.count + "/" + root.n.historyMax
        }

        Card {
            variant: "core"
            Layout.fillWidth: true
            accent: Config.ControlConfig.accent

            // ── DND ─────────────────────────────────────────────────────
            RowLayout {
                Layout.fillWidth: true
                spacing: Config.ControlConfig.space3

                ColumnLayout {
                    Layout.fillWidth: true
                    Layout.minimumWidth: 0
                    spacing: 1
                    Text {
                        text: "DO NOT DISTURB"
                        color: Config.ThemeConfig.colors.text
                        font.family: Config.ControlConfig.fontNerd
                        font.pixelSize: Config.ControlConfig.fontLabel; font.bold: true
                    }
                    Text {
                        text: root.n !== null && root.n.dnd
                              ? "popups suppressed — arrivals still land in the panel"
                              : "popups shown for every arrival"
                        color: Config.ThemeConfig.colors.textDim
                        font.family: Config.SettingsConfig.fontFamily; font.pixelSize: Config.SettingsConfig.fontSizeSmall
                        elide: Text.ElideRight
                        Layout.fillWidth: true; Layout.minimumWidth: 0
                    }
                }
                Toggle {
                    checked: root.n !== null && root.n.dnd
                    dimmed: root.n === null
                    onToggled: if (root.n) root.n.setDnd(!root.n.dnd)
                }
            }

            // ── schedule (P6.5): the daily window that drives DnD ──────────
            // Fields write through n.setSchedule (the service owns the file);
            // the sub-line reports the live window. start === end = whole day.
            RowLayout {
                Layout.fillWidth: true
                spacing: Config.ControlConfig.space2

                ColumnLayout {
                    spacing: 2
                    Text {
                        text: "SCHEDULE"
                        color: Config.ThemeConfig.colors.textDim
                        font.family: Config.ControlConfig.fontNerd; font.pixelSize: Config.ControlConfig.fontSmall
                        font.letterSpacing: 1.2; font.bold: true
                    }
                    Text {
                        text: {
                            if (root.n === null || !root.n.scheduleEnabled)
                                return "off — DnD is manual"
                            const w = root.n.scheduleStart + " → " + root.n.scheduleEnd
                            return root.n.dnd ? w + " · active" : w
                        }
                        color: Config.ThemeConfig.colors.textDim; opacity: 0.7
                        font.family: Config.SettingsConfig.fontFamily; font.pixelSize: Config.SettingsConfig.fontSizeSmall
                    }
                }
                Item { Layout.fillWidth: true }

                Text {
                    text: "FROM"
                    color: Config.ThemeConfig.colors.textDim
                    font.family: Config.ControlConfig.fontNerd; font.pixelSize: Config.ControlConfig.fontSmall
                    font.letterSpacing: 1
                }
                TextField {
                    id: startField
                    inputMask: "00:00"
                    maximumLength: 5
                    font.family: Config.ControlConfig.fontNerd; font.pixelSize: Config.ControlConfig.fontLabel
                    color: Config.ThemeConfig.colors.text
                    horizontalAlignment: TextInput.AlignHCenter
                    implicitWidth: 58; implicitHeight: 24
                    background: Rectangle {
                        color: Config.ThemeConfig.colors.surfaceVariant
                        radius: 0   // Square Rule (Q6)
                        border.width: 1
                        border.color: startField.activeFocus
                                      ? Config.ControlConfig.accent
                                      : Config.ThemeConfig.colors.outlineVariant
                    }
                    onEditingFinished: root._commitSchedule()
                }
                Text {
                    text: "TO"
                    color: Config.ThemeConfig.colors.textDim
                    font.family: Config.ControlConfig.fontNerd; font.pixelSize: Config.ControlConfig.fontSmall
                    font.letterSpacing: 1
                }
                TextField {
                    id: endField
                    inputMask: "00:00"
                    maximumLength: 5
                    font.family: Config.ControlConfig.fontNerd; font.pixelSize: Config.ControlConfig.fontLabel
                    color: Config.ThemeConfig.colors.text
                    horizontalAlignment: TextInput.AlignHCenter
                    implicitWidth: 58; implicitHeight: 24
                    background: Rectangle {
                        color: Config.ThemeConfig.colors.surfaceVariant
                        radius: 0   // Square Rule (Q6)
                        border.width: 1
                        border.color: endField.activeFocus
                                      ? Config.ControlConfig.accent
                                      : Config.ThemeConfig.colors.outlineVariant
                    }
                    onEditingFinished: root._commitSchedule()
                }
                Toggle {
                    checked: root.n !== null && root.n.scheduleEnabled
                    dimmed: root.n === null
                    onToggled: root._commitSchedule(checked)
                }
            }

            // ── actions ─────────────────────────────────────────────────
            RowLayout {
                Layout.fillWidth: true
                spacing: Config.ControlConfig.space2
                BarButton {
                    label: "CLEAR ALL"
                    tint: Config.ThemeConfig.colors.error
                    available: root.n !== null && root.n.model.count > 0
                    onActivated: if (root.n) root.n.clearAll()
                }
                BarButton {
                    // Clear is soft — this undo exists whenever rows are hidden.
                    label: "RESTORE " + (root.n !== null ? root.n.clearedCount : 0)
                    tint: Config.ThemeConfig.colors.accent
                    visible: root.n !== null && root.n.clearedCount > 0
                    onActivated: if (root.n) root.n.restoreCleared()
                }
                Item { Layout.fillWidth: true }
                Text {
                    text: "clear hides — the archive below keeps expired rows"
                    color: Config.ThemeConfig.colors.textDim; opacity: 0.7
                    font.family: Config.SettingsConfig.fontFamily; font.pixelSize: Config.SettingsConfig.fontSizeSmall
                }
            }
        }

        // ── history (the reaper's archive) ────────────────────────────────
        SectionHeader {
            Layout.fillWidth: true
            title: "History"
            value: root.n !== null ? root.n.history.count + " archived" : ""
        }
        Card {
            variant: "core"
            Layout.fillWidth: true
            Layout.fillHeight: true
            accent: Config.ControlConfig.accent

            // Plain-Item filler: layout-managed, so children may anchor freely.
            Item {
                Layout.fillWidth: true
                Layout.fillHeight: true

                // Empty state (honest-empty house style)
                Text {
                    anchors.centerIn: parent
                    visible: root.n === null || root.n.history.count === 0
                    text: root.n === null ? "bar services not attached"
                          : "no archived notifications — read rows land here when they expire"
                    color: Config.ThemeConfig.colors.textDim
                    font.family: Config.SettingsConfig.fontFamily; font.pixelSize: Config.SettingsConfig.fontSizeSmall
                }

                ListView {
                    id: histList
                    anchors.fill: parent
                    spacing: 2
                    clip: true
                    model: root.n !== null ? root.n.history : null
                    boundsBehavior: Flickable.StopAtBounds

                    delegate: ListRow {
                        glyph: root.n !== null ? root.n.appGlyph(appName, "") : ""
                        title: summary
                        detail: appName
                        dimmed: true
                        hoverable: false
                        textColor: Config.ThemeConfig.colors.text
                        detailColor: Config.ThemeConfig.colors.textDim
                        glyphColor: Config.ThemeConfig.colors.textDim
                        accentColor: Config.ControlConfig.accent

                        Text {
                            Layout.alignment: Qt.AlignVCenter
                            width: root._whenW
                            text: root._when(ts)
                            color: Config.ThemeConfig.colors.textDim
                            font.family: Config.ControlConfig.fontNerd; font.pixelSize: Config.ControlConfig.fontSmall
                            horizontalAlignment: Text.AlignRight
                        }
                    }
                }

                // Hand-rolled 3px indicator (house idiom — no Controls import).
                Rectangle {
                    visible: histList.contentHeight > histList.height + 1
                    anchors.right: parent.right
                    anchors.rightMargin: 2
                    width: 3
                    radius: 1.5
                    color: Config.ThemeConfig.colors.outlineVariant
                    opacity: 0.9
                    y: {
                        var track = histList.height - height - 4
                        var frac = histList.contentY / Math.max(1, histList.contentHeight - histList.height)
                        return 2 + Math.max(0, Math.min(track, frac * track))
                    }
                    height: Math.max(24, histList.height * (histList.height / Math.max(1, histList.contentHeight)) - 4)
                }
            }
        }

        Text {
            Layout.fillWidth: true
            text: "history is in-memory (capped at " + (root.n !== null ? root.n.historyMax : 50) + ") · expired = read rows the reaper archived"
            color: Config.ThemeConfig.colors.textDim; opacity: 0.7
            font.family: Config.SettingsConfig.fontFamily; font.pixelSize: Config.SettingsConfig.fontSizeSmall
        }
    }
}
