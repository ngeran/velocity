// =============================================================================
// settings/components/LogsTab.qml — LOGS tab: live journal inside the app
// =============================================================================
// The settings-side home for the system journal (user ask, 2026-10-21: the
// header LOGS launcher used to cross-process-toggle the BAR's overlay; now it
// deep-links here — same data, one surface). Since P2.4 the bar overlay
// (SUPER+T) and this tab are two views over the ONE in-process HostBridge.log
// instance (synced from shared/LogService.qml) — open/close are tag-refcounted
// ("overlay" vs "tab"), so one view closing never kills the other's stream.
//
// Interior mirrors bar/components/LogsOverlay (severity chips + height-collapse
// filtering + debounced match scan + stick-to-bottom), restyled for the
// settings card: PopupMetrics scaling → plain px, no backdrop/Esc chrome, no
// footer clock (the dedupe doctrine — the bar owns time). The journalctl child
// runs while either view holds its tag; hiding the window or leaving the tab
// releases ours (LogService's active gating).
//
// EVENTS VIEW (2026-11-01, CORE tab dissolved): a JOURNAL | EVENTS toggle in
// the header swaps the interior — JOURNAL is the live tail, EVENTS is the
// former CORE › EVENTS pane (CoreEventsPane over KernelEventReader, gated by
// the window itself). The journal stream SUSPENDS while EVENTS is shown
// (streamWanted's mode term) — one "what happened" surface at a time.
//
// S17 (settings redesign): the severity chips are ControlSeg segments and
// the actions BarButtons; MATCHED reads LogService's counters for a
// severity-only filter (no scan per batch) and only a text search walks
// the rows, in flight AND on screen; the status dot is static; type
// tokens and \uXXXX glyphs.
// =============================================================================

import QtQuick
import QtQuick.Layouts
import QtQuick.Controls.Basic as Controls   // TextField only (LogsOverlay pattern)
import "../config" as Config
import "../services" as Services

Item {
    id: root

    // ---- view state (filtering is client-side, here — not in the service) ----
    property string sevFilter: "all"        // all | error | warn | info
    property string searchText: ""
    // Rows matching the active text search (written by recomputeMatches).
    property int searchMatches: 0
    // "journal" (live tail) | "events" (kernel timeline — former CORE ›
    // EVENTS). Written by the header toggle, the search index ("logs:events")
    // and the openCore "events" deep link.
    property string mode: "journal"

    // ---- MATCHED n / m: a severity-only filter never walks the rows (§5) ----
    // LogService keeps exact incremental severity counters (it drops the
    // counter before it trims a row, and parseEntry only ever yields error /
    // warn / info), so ALL / ERR / WARN / INFO read them through a binding —
    // zero scans, and a count that lands with the batch. Only a text search
    // counts rows, into searchMatches.
    readonly property bool searchActive: searchText.length > 0
    readonly property int matchCount: searchActive ? searchMatches
        : sevFilter === "error" ? Services.HostBridge.log.countErr
        : sevFilter === "warn"  ? Services.HostBridge.log.countWarn
        : sevFilter === "info"  ? Services.HostBridge.log.countInfo
        : Services.HostBridge.log.entries.count

    // ---- match gating: the search scan runs only in flight AND on screen ----
    // Same terms as streamWanted. A hidden tab, the EVENTS view or a window
    // that is not shown keeps its last count and recounts once when back.
    readonly property bool matchesWanted: visible && Config.SharedState.dashboardVisible
                                         && mode === "journal"
    onMatchesWantedChanged: if (matchesWanted) recomputeMatches()

    // ---- stream gating: tab visible AND window shown AND on the journal view ----
    readonly property bool streamWanted: visible && Config.SharedState.dashboardVisible
                                         && mode === "journal"
    onStreamWantedChanged: streamWanted ? Services.HostBridge.log.open("tab")
                                        : Services.HostBridge.log.close("tab")
    Component.onCompleted: {
        if (streamWanted) Services.HostBridge.log.open("tab")
        // (the logs-tab search entry is seeded once in SettingsWindowShell's
        // _seedSearchCatalog — with O1's lazy tabs the index must be whole
        // before this tab is ever visited.)
    }
    Component.onDestruction: if (Services.HostBridge.log) Services.HostBridge.log.close("tab")


    function sevColor(sev) {
        if (sev === "error") return Config.ThemeConfig.colors.error
        if (sev === "warn") return Config.ThemeConfig.colors.warning
        if (sev === "info") return Config.ThemeConfig.colors.info
        return Config.ThemeConfig.colors.textDim
    }

    ColumnLayout {
        anchors.fill: parent
        spacing: 10

        // ---- header row ----
        RowLayout {
            Layout.fillWidth: true
            spacing: 10
            Rectangle {
                width: 8; height: 8; radius: 4
                color: Services.HostBridge.log.unreadable ? Config.ThemeConfig.colors.error
                     : Services.HostBridge.log.following  ? Config.ThemeConfig.colors.success
                     : Config.ThemeConfig.colors.warning
                Layout.alignment: Qt.AlignVCenter
                // Static status dot (S17): colour alone carries STREAM ERROR / LIVE /
                // PAUSED — a steady state pulses nothing at rest.
            }
            Text {
                text: "\u{F05CB}"
                color: Config.ThemeConfig.colors.secondary
                font.family: Config.ControlConfig.fontNerd; font.pixelSize: Config.SettingsConfig.fontSizeTitle
                Layout.alignment: Qt.AlignVCenter
            }
            Text {
                text: "SYSTEM LOGS"
                color: Config.ThemeConfig.colors.text
                font.family: Config.SettingsConfig.fontFamily
                font.pixelSize: Config.SettingsConfig.fontSizeBody; font.bold: true; font.letterSpacing: 2
                Layout.alignment: Qt.AlignVCenter
            }
            Item { Layout.fillWidth: true }
            // view toggle — JOURNAL | EVENTS (EVENTS = the former CORE ›
            // EVENTS pane, dissolved in 2026-11-01)
            ControlSeg {
                text: "JOURNAL"
                active: root.mode === "journal"
                onChosen: root.mode = "journal"
                Layout.alignment: Qt.AlignVCenter
            }
            ControlSeg {
                text: "EVENTS"
                active: root.mode === "events"
                onChosen: root.mode = "events"
                Layout.alignment: Qt.AlignVCenter
            }
            Text {
                visible: root.mode === "journal"
                text: "JOURNAL \u00B7 " + (Services.HostBridge.log.hostName || "\u2014")
                color: Config.ThemeConfig.colors.textDim
                font.family: Config.ControlConfig.fontNerd; font.pixelSize: Config.ControlConfig.fontSmall; font.letterSpacing: 1
                Layout.alignment: Qt.AlignVCenter
            }
        }

        // ---- sub-header strip (journal view) ----
        Text {
            Layout.fillWidth: true
            visible: root.mode === "journal"
            text: "LIVE TAIL  //  journalctl -f -o json  //  CAP " + Services.HostBridge.log.maxEntries +
                  "  //  SYS + USER + KERNEL"
            color: Config.ThemeConfig.colors.textDim
            font.family: Config.ControlConfig.fontNerd; font.pixelSize: Config.ControlConfig.fontSmall; font.letterSpacing: 1
        }
        Rectangle { Layout.fillWidth: true; height: 1; color: Config.ThemeConfig.colors.border }

        // ---- severity segments + action buttons (journal view) ----
        RowLayout {
            Layout.fillWidth: true
            spacing: 6
            visible: root.mode === "journal"

            // Live counts ride the segment labels (ControlSeg's tabular
            // figures keep a segment's width steady as digits change); a
            // click on the active segment is ignored by ControlSeg.
            ControlSeg {
                text: "ALL " + (Services.HostBridge.log.entries.count || 0)
                active: root.sevFilter === "all"
                accent: root.sevColor("")
                Layout.alignment: Qt.AlignVCenter
                onChosen: root.setFilter("all")
            }
            ControlSeg {
                text: "ERR " + Services.HostBridge.log.countErr
                active: root.sevFilter === "error"
                accent: root.sevColor("error")
                Layout.alignment: Qt.AlignVCenter
                onChosen: root.setFilter("error")
            }
            ControlSeg {
                text: "WARN " + Services.HostBridge.log.countWarn
                active: root.sevFilter === "warn"
                accent: root.sevColor("warn")
                Layout.alignment: Qt.AlignVCenter
                onChosen: root.setFilter("warn")
            }
            ControlSeg {
                text: "INFO " + Services.HostBridge.log.countInfo
                active: root.sevFilter === "info"
                accent: root.sevColor("info")
                Layout.alignment: Qt.AlignVCenter
                onChosen: root.setFilter("info")
            }

            Item { Layout.fillWidth: true }

            BarButton {
                label: Services.HostBridge.log.following ? "PAUSE" : "RESUME"
                onActivated: Services.HostBridge.log.following ? Services.HostBridge.log.pause()
                                                           : Services.HostBridge.log.resume()
            }
            BarButton { label: "REFRESH"; onActivated: Services.HostBridge.log.refresh() }
            BarButton { label: "CLEAR";   onActivated: Services.HostBridge.log.clear() }
        }

        // ---- search field + matched count (journal view) ----
        RowLayout {
            Layout.fillWidth: true
            spacing: 10
            visible: root.mode === "journal"

            Rectangle {
                width: 280; height: 26
                color: "transparent"
                border.color: searchField.activeFocus ? Config.ThemeConfig.colors.secondary
                                                      : Config.ThemeConfig.colors.outlineVariant
                border.width: 1
                Controls.TextField {
                    id: searchField
                    anchors.fill: parent
                    anchors.margins: 4
                    background: null
                    placeholderText: "SEARCH \u2014 UNIT OR MESSAGE"
                    color: Config.ThemeConfig.colors.text
                    placeholderTextColor: Config.ThemeConfig.tint(Config.ThemeConfig.colors.textDim, 0.6)
                    selectionColor: Config.ThemeConfig.colors.secondary
                    selectedTextColor: Config.ThemeConfig.colors.background
                    font.family: Config.ControlConfig.fontNerd
                    font.pixelSize: Config.ControlConfig.fontSmall
                    selectByMouse: true
                    onTextChanged: searchDebounce.restart()
                }
            }
            Item { Layout.fillWidth: true }
            Text {
                text: "MATCHED " + root.matchCount + " / " + Services.HostBridge.log.entries.count
                color: Config.ThemeConfig.colors.textDim
                font.family: Config.ControlConfig.fontNerd; font.pixelSize: Config.ControlConfig.fontSmall; font.letterSpacing: 1
            }
        }
        Rectangle { Layout.fillWidth: true; height: 1; color: Config.ThemeConfig.colors.border; visible: root.mode === "journal" }

        // ---- log list (journal view) ----
        Item {
            Layout.fillWidth: true
            Layout.fillHeight: true
            visible: root.mode === "journal"

            ListView {
                id: list
                anchors.fill: parent
                clip: true
                spacing: 0
                boundsBehavior: Flickable.StopAtBounds
                model: Services.HostBridge.log.entries

                // Stick to the newest line only when already at the bottom.
                onCountChanged: {
                    if (atYEnd || contentHeight <= height + 4)
                        Qt.callLater(function() { list.positionViewAtEnd() })
                }

                delegate: Rectangle {
                    width: list.width
                    // FILTER = height-collapse (LogsOverlay PERF NOTES)
                    height: Services.HostBridge.log.rowMatches(model.severity, model.message, model.unit,
                                                           root.sevFilter, root.searchText.toLowerCase())
                            ? 22 : 0
                    visible: height > 0
                    color: "transparent"

                    Rectangle {
                        x: 12; width: 2; height: 14
                        anchors.verticalCenter: parent.verticalCenter
                        color: root.sevColor(model.severity)
                    }
                    Row {
                        x: 20
                        anchors.verticalCenter: parent.verticalCenter
                        spacing: 10
                        Text {
                            text: model.timeLabel
                            color: Config.ThemeConfig.colors.textDim
                            font.family: Config.ControlConfig.fontNerd; font.pixelSize: Config.ControlConfig.fontSmall
                        }
                        Text {
                            width: 190
                            text: model.unit + (model.pid ? "[" + model.pid + "]" : "")
                            color: root.sevColor(model.severity)
                            font.family: Config.ControlConfig.fontNerd; font.pixelSize: Config.ControlConfig.fontSmall; font.bold: true
                            elide: Text.ElideMiddle
                        }
                        Text {
                            width: list.width - 20 - 190 - 80
                            text: model.message
                            color: model.severity === "error" ? Config.ThemeConfig.colors.error
                                 : model.severity === "warn"  ? Config.ThemeConfig.colors.warning
                                 : Config.ThemeConfig.colors.text
                            font.family: Config.ControlConfig.fontNerd; font.pixelSize: Config.ControlConfig.fontSmall
                            elide: Text.ElideRight
                        }
                    }
                }

                // ---- named empty states (one visible at a time) ----
                ColumnLayout {
                    anchors.centerIn: parent
                    spacing: 6
                    z: 5
                    visible: Services.HostBridge.log.unreadable ||
                             Services.HostBridge.log.entries.count === 0 ||
                             root.matchCount === 0

                    Text {
                        Layout.alignment: Qt.AlignHCenter
                        text: Services.HostBridge.log.unreadable ? "\u{F0156}"
                             : Services.HostBridge.log.entries.count === 0 ? "\u{F051B}" : "\u{F0349}"
                        font.family: Config.ControlConfig.fontNerd; font.pixelSize: Config.SettingsConfig.fontSizeHeadline
                        color: Services.HostBridge.log.unreadable ? Config.ThemeConfig.colors.error
                             : Config.ThemeConfig.colors.textDim
                    }
                    Text {
                        Layout.alignment: Qt.AlignHCenter
                        text: Services.HostBridge.log.unreadable ? "JOURNALCTL UNREADABLE"
                             : Services.HostBridge.log.entries.count === 0 ? "WAITING FOR JOURNAL ENTRIES"
                             : "NO ENTRIES MATCH FILTER"
                        color: Services.HostBridge.log.unreadable ? Config.ThemeConfig.colors.error
                             : Config.ThemeConfig.colors.textDim
                        font.family: Config.SettingsConfig.fontFamily
                        font.pixelSize: Config.SettingsConfig.fontSizeSmall; font.bold: true; font.letterSpacing: 2
                    }
                    Text {
                        Layout.alignment: Qt.AlignHCenter
                        visible: Services.HostBridge.log.unreadable || root.matchCount === 0
                        text: Services.HostBridge.log.unreadable
                              ? "check journal access / group membership \u2014 REFRESH to retry"
                              : "adjust severity or search \u2014 CLEAR search resets the view"
                        color: Config.ThemeConfig.colors.textDim
                        font.family: Config.SettingsConfig.fontFamily
                        font.pixelSize: Config.SettingsConfig.fontSizeSmall; font.italic: true
                    }
                }
            }
        }

        // ---- EVENTS view (former CORE › EVENTS — CoreEventsPane) ----
        // Instantiated with the tab (KernelEventReader is a window-gated
        // singleton; zero extra plumbing) and shown only in events mode.
        Loader {
            visible: root.mode === "events"
            Layout.fillWidth: true
            Layout.fillHeight: true
            sourceComponent: CoreEventsPane { anchors.fill: parent }
        }

        // ---- footer status (journal view) ----
        RowLayout {
            Layout.fillWidth: true
            spacing: 12
            opacity: 0.7
            visible: root.mode === "journal"
            Text {
                text: Services.HostBridge.log.unreadable ? "STREAM ERROR"
                     : Services.HostBridge.log.following  ? "LIVE" : "PAUSED"
                color: Services.HostBridge.log.unreadable ? Config.ThemeConfig.colors.error
                     : Services.HostBridge.log.following  ? Config.ThemeConfig.colors.success
                     : Config.ThemeConfig.colors.warning
                font.family: Config.ControlConfig.fontNerd; font.pixelSize: Config.ControlConfig.fontSmall; font.letterSpacing: 1
            }
            Text {
                text: (Services.HostBridge.log.entries.count || 0) + " ENTRIES"
                color: Config.ThemeConfig.colors.textDim
                font.family: Config.ControlConfig.fontNerd; font.pixelSize: Config.ControlConfig.fontSmall; font.letterSpacing: 1
            }
            Text {
                text: Services.HostBridge.log.following ? "" : "RESUME RE-TAILS THE JOURNAL"
                color: Config.ThemeConfig.colors.textDim
                font.family: Config.ControlConfig.fontNerd; font.pixelSize: Config.ControlConfig.fontSmall; font.letterSpacing: 1
            }
            Item { Layout.fillWidth: true }
        }
    }

    // ---- support objects (the search debounce; LogsOverlay keeps its own) ----

    Timer {
        id: searchDebounce
        interval: 200
        onTriggered: {
            root.searchText = searchField.text
            root.recomputeMatches()
        }
    }

    // Only a text search needs the rows walked, and only while the tab is on
    // screen: batches that land under a search re-count after one quiet gap
    // (restart = one scan per burst). A severity-only filter never arms it.
    Timer {
        id: matchTimer
        interval: 250
        onTriggered: root.recomputeMatches()
    }
    Connections {
        target: Services.HostBridge.log.entries
        function onCountChanged() {
            if (root.matchesWanted && root.searchActive) matchTimer.restart()
        }
    }

    function setFilter(sev) {
        sevFilter = sev
        recomputeMatches()
        Qt.callLater(function() { list.positionViewAtBeginning() })
    }

    // Counts the active text search into searchMatches. With no search there
    // is nothing to walk — matchCount's binding reads the service counters.
    function recomputeMatches() {
        if (!matchesWanted || !searchActive) return
        var m = Services.HostBridge.log.entries
        var n = 0
        var q = searchText.toLowerCase()
        for (var i = 0; i < m.count; i++) {
            var r = m.get(i)
            if (Services.HostBridge.log.rowMatches(r.severity, r.message, r.unit, sevFilter, q))
                n++
        }
        searchMatches = n
    }
}
