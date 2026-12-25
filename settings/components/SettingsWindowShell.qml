// =============================================================================
// settings/components/SettingsWindowShell.qml
// Bento Grid Dashboard — Main Layout Orchestrator (Obsidian Vertical Edition)
// =============================================================================
//
// TAB ORDER (index-significant) — the nav registry, settings/lib/nav-registry.mjs:
//   0 SYS INFO | 1 TELEMETRY | 2 THEMES | 3 WALLPAPERS | 4 CONTROL | 5 LOGS | 6 SETTINGS
//   (The former CORE tab was dissolved: SYSTEM → the TELEMETRY tab, EVENTS →
//   the Logs tab's EVENTS view. openCore deep links remap in openCoreTab
//   below — the IPC contract is unchanged.)
//   The pages are slots in one Repeater over that registry, keyed by tab
//   key; pageItem(key) is the handle to a loaded page.
//   A folder's sub-pages are rows of the index (04.1 … 04.5, 06.1 … 06.6). A
//   sub-row click arrives as navBar.subSelected and runs through the folder's
//   own opening path: openControlTab(section) or openSettingsSection(section).
//
// PURPOSE:
//   Main container for all tabs. Delegates tab-0 (System Info — the
//   telemetry dashboard + power strip that replaced the bento OverviewTab)
//   to SystemInfoTab, other tabs to their
//   respective modules (ThemeModule, WallpaperModule, ControlTab, Settings).
//
// =============================================================================

import QtQuick
import QtQuick.Layouts
import Quickshell.Io

import "." as Components
import "../config" as Config
import "../services" as Services
import "../lib/nav-registry.mjs" as NavRegistry

Item {
    id: root

    // =========================================================================
    // PUBLIC PROPERTIES
    // =========================================================================

    property int currentTab: 0
    // The nav table — one source for the sidebar rows, the Header's title
    // pair and the search catalog. Keys and order are the contract;
    // CONTROL's sub-pages come from ControlConfig.sections.
    readonly property var navRegistry: NavRegistry.buildNavRegistry({
        controlSections: Config.ControlConfig.sections
    })
    // Key of the visible tab ("dashboard" | "themes" | …) — read-only probe
    // for IPC/tests (SettingsWindow.activeTab); navRegistry order is the truth.
    readonly property string currentTabKey: {
        var model = navBar.tabModel
        return (root.currentTab >= 0 && root.currentTab < model.length)
            ? String(model[root.currentTab].key) : ""
    }

    // O1 lazy tabs (as split by T4.5): LIGHT tabs turn on at their FIRST
    // visit and stay sticky for the session (instant switch-back; drafts,
    // scroll, selection survive). HEAVY tabs (sysinfo/telemetry/wallpaper/
    // logs) load on first visit too but UNLOAD when another tab is chosen —
    // after the opacity fade: the _tabFadeGrace window keeps the leaving tab
    // alive through its exit animation (deactivating immediately cut the
    // fade dead — the B11 lesson at the loader block). Tab 0 is the landing
    // tab, so it starts visited. Deep links land here too: every open path
    // assigns currentTab, and the handler below marks it. The array is
    // derived from the registry — one slot per tab, the landing tab visited
    // — so there is no literal count to keep in step with the nav table.
    property var visitedTabs: root.navRegistry.map(function (tab, i) {
        return i === 0
    })
    property bool _tabFadeGrace: false
    Timer {
        id: tabFadeGraceTimer
        interval: Config.MotionConfig.animDurationNormal + 80
        onTriggered: root._tabFadeGrace = false
    }
    onCurrentTabChanged: {
        root._tabFadeGrace = true
        tabFadeGraceTimer.restart()
        if (currentTab < 0 || currentTab >= visitedTabs.length) return
        if (visitedTabs[currentTab]) return
        var v = visitedTabs.slice()
        v[currentTab] = true
        visitedTabs = v
    }

    // Window-visibility funnel (injected from shell.qml). CRITICAL: this file,
    // like every service, imports "../config", while shell.qml imports "config"
    // — different import URIs, which Quickshell treats as separate singleton
    // instances. shell.qml's own `SharedState.dashboardVisible = shown` write
    // therefore never reached the services' poll-timer gates and all
    // dashboard-gated polling silently never ran. Writing the value from HERE
    // (property injection, Omarchy's fix for the same relative-import trap)
    // puts it on the instance the services actually read.
    property bool windowShown: false
    // The palette belongs to a shown card. A hide with a query standing
    // (hotkey, backdrop click, workspace switch) closes it, so the card never
    // comes back with a stale query and its tree replaced (review 10).
    onWindowShownChanged: {
        Config.SharedState.dashboardVisible = windowShown
        if (!windowShown && searchPalette && searchPalette.open)
            searchPalette.closePalette()
    }

    Component.onCompleted: {
        Services.SearchIndex.activated.connect(root._navigate)
        root._seedSearchCatalog()
        root._bootWallpaperIpc()
    }

    // O1: the WALLPAPERS tab is lazy, but WallpaperService must still come up
    // at startup — its IpcHandler ("wallpaper-service": the QA/scripting
    // surface, getCount/getList/apply/…) registers only when the singleton
    // first instantiates, and the eager WallpaperModule used to be what
    // brought it up. A member READ forces the instantiation (a bare
    // `property var x: Services.WallpaperService` did NOT — verified live,
    // getCount stayed "Target not found"); the tab's Loader reuses the same
    // instance afterwards. (It MUST be touched from this "../services" import
    // scope: shell.qml's "services" URI is a different singleton instance,
    // and its handler would lose the duplicate-target registration.)
    function _bootWallpaperIpc() {
        var ipcTouch = Services.WallpaperService.wallpaperList
    }

    // ── SEARCH — palette navigation funnel ────────────────────────────────
    // Rows self-register in SearchIndex (see the service); picking a result
    // lands here: switch to the entry's tab + sub-section, then flash the
    // row once the tab-slide settles. (Fixed panes don't scroll — showing
    // the pane IS showing the row, §6.1.)
    //
    // Search IPC bridge — the handlers LIVE in shell.qml (check-ipc extracts
    // declared IPC only from the shell roots; see ipc-surface.txt) but must
    // run against THIS file's SearchIndex instance: "../services" vs
    // shell.qml's "services" is two singletons (the SharedState trap above).
    // shell.qml calls these through.

    // Seed the keyed catalog entries once, here — NOT in the tab components.
    // With O1's lazy tabs a fresh open has no tab instances, so entries that
    // used to register from ControlTab/LogsTab bodies
    // would be missing until each tab's first visit; the palette (and the
    // `search` IPC probes, which assert a minimum index size) need the whole
    // catalog up front. Keyed register() dedupe keeps this idempotent against
    // any future re-registration. Row-level entries (with `item` refs —
    // SettingsModule rows) still register per instance when their tab loads.
    function _seedSearchCatalog() {
        var S = Services.SearchIndex
        var reg = root.navRegistry
        // Tab-level entry points, one per registry tab (title, dedupe key and
        // keywords live in the table). SearchIndex ranks by title, so
        // registration order does not move a hit. Dashboard/themes/wallpapers
        // had NO search presence before (their rows never self-registered) —
        // with the lazy tabs they are the only way a query lands on them.
        for (var i = 0; i < reg.length; i++) {
            var tab = reg[i]
            S.register({ key: tab.searchKey, title: tab.title, tab: tab.key,
                section: "", keywords: tab.keywords, item: null,
                numeral: tab.numeral })
        }
        // Section-level entries (was: registered inside the tab bodies): the
        // numbered sub-pages of CONTROL and SETTINGS, from the registry. A
        // pane that registers its own section entry takes the seed's place
        // and its numeral (SearchIndex.register); APPEARANCE and DESKTOP
        // have no pane-level entry, so their seeds are the only way in.
        var folders = ["control", "settings"]
        for (var f = 0; f < folders.length; f++) {
            var secs = NavRegistry.entryOf(reg, folders[f]).subs
            for (var j = 0; j < secs.length; j++)
                S.register({ key: folders[f] + ":" + secs[j].key,
                    title: secs[j].label, tab: folders[f],
                    section: secs[j].key, keywords: folders[f] + " section",
                    numeral: secs[j].numeral, item: null })
        }
        // Former CORE section: the kernel event timeline is a Logs view (it
        // is a view inside LOGS, not a numbered sub-page — openCoreTab/
        // "events" sets it).
        S.register({ key: "logs:events", title: "Kernel Events", tab: "logs",
            section: "events",
            keywords: "kernel xid nvrm boot switch events oops timeline", item: null })
    }

    function searchIpcQuery(q) {
        var hits = Services.SearchIndex.search(q)
        var out = []
        for (var i = 0; i < hits.length; i++)
            out.push({ title: hits[i].title, tab: hits[i].tab, section: hits[i].section })
        return JSON.stringify(out)
    }

    function searchIpcOpen(q) {
        // A palette nobody can see is not open (review 11): the host tree
        // stays loaded for the bar's idle grace after a hide, so a call that
        // lands while the card is down would leave a stale query and a
        // replaced tree for the next show. Show the card first
        // (`SettingsWindow toggle`). `searchIpcActivateFirst` needs no such
        // guard: it closes the palette in the same breath — navigating is
        // its whole purpose.
        if (!root.windowShown)
            return

        searchPalette.openPalette()
        paletteInput.text = q
        // An IPC call is not a keystroke: run the scan now, not 150 ms
        // later, so a scripted look never catches an empty list.
        searchDebounce.stop()
        searchPalette.refresh()
    }

    // End-to-end search probe: run the query and activate the first hit —
    // exercises navigation + scroll + flash without a mouse.
    function searchIpcActivateFirst(q) {
        var hits = Services.SearchIndex.search(q)
        if (hits.length === 0) return "no hits"
        searchPalette.openPalette()
        paletteInput.text = q
        // An IPC call is not a keystroke: run the scan now, not 150 ms later.
        searchDebounce.stop()
        searchPalette.refresh()
        searchPalette.activateIndex(0)
        return "activated: " + hits[0].title
    }

    function searchIpcList() {
        return "entries=" + Services.SearchIndex.entries.length + " " +
               JSON.stringify(Services.SearchIndex.entries.map(function(e) {
                   return { title: e.title, tab: e.tab, section: e.section }
               }))
    }

    function _navigate(entry) {
        var tab = String(entry.tab || "")
        if (tab === "settings") {
            root.openSettingsTab()
            // pageItem: the O1 lazy tab may have been created by the
            // openSettingsTab() above (synchronous) — still, guard.
            var page = root.pageItem("settings")
            if (page) {
                if (entry.section !== undefined && entry.section !== "")
                    page.active = entry.section
                page.scrollToItem(entry.item)   // scrolled panes: bring the row into view
            }
        } else if (tab === "control") {
            root.openControlTab(entry.section || "network")
        } else if (tab === "logs") {
            root.openLogsTab()
            // "events" = the kernel-event view (former CORE › EVENTS).
            var logs = root.pageItem("logs")
            if (entry.section === "events" && logs)
                logs.mode = "events"
        } else if (tab === "themes") {
            root.openThemeTab()
        } else if (tab === "wallpapers") {
            root.openWallpapersTab()
        } else if (tab === "dashboard") {
            root.openDashboardTab()
        } else if (tab === "telemetry") {
            root.openTelemetryTab()
        }
        if (entry.item) {
            flashTimer.target = entry.item
            flashTimer.restart()
        }
    }

    function _flashItem(item) {
        if (!item) return
        var p = item.mapToItem(root, 0, 0)
        rowFlash.x = p.x - 5
        rowFlash.y = p.y - 5
        rowFlash.width = item.width + 10
        rowFlash.height = item.height + 10
        rowFlash.visible = true
        flashAnim.restart()
    }

    // =========================================================================
    // PUBLIC FUNCTIONS
    // =========================================================================

    // The loaded page for a tab key — pageItem("control") is the ControlTab
    // instance while its slot is loaded, null before the first visit and
    // after a HEAVY tab unloaded (LIGHT tabs stay loaded). The keyed handle
    // that replaced the per-tab Loader ids.
    function pageItem(key) {
        for (var i = 0; i < pageSlots.count; i++) {
            var slot = pageSlots.itemAt(i)
            if (slot && slot.tabKey === key) return slot.item
        }
        return null
    }

    // Land on the dashboard tab (index 0 — the System Info view). Generic
    // opens (toggle/show/openSettings) call this so the app ALWAYS starts at
    // the dashboard — the window no longer reopens on the tab you left.
    // Deep links (openControlTab/openCoreTab/…) keep their targeting.
    function openDashboardTab() {
        for (var i = 0; i < navBar.tabModel.length; i++) {
            if (navBar.tabModel[i].key === "dashboard") { root.currentTab = i; break }
        }
    }

    // Land on the TELEMETRY tab (index 1 — the instrument cluster + LCD
    // controller; the openCore system/lcd deep-link home since the
    // 2026-11-03 split). Key lookup, same idiom as the other open*Tab fns.
    function openTelemetryTab() {
        for (var i = 0; i < navBar.tabModel.length; i++) {
            if (navBar.tabModel[i].key === "telemetry") { root.currentTab = i; break }
        }
    }

    // Open the Control tab and switch to a specific sub-section
    function openControlTab(section) {
        // Find Control by KEY, not hardcoded index — survives future reorders.
        var idx = -1
        for (var i = 0; i < navBar.tabModel.length; i++) {
            if (navBar.tabModel[i].key === "control") { idx = i; break }
        }
        if (idx >= 0) root.currentTab = idx
        // The currentTab assignment above marks the tab visited, which
        // synchronously loads the lazy page; guard anyway (unfound key).
        var page = root.pageItem("control")
        if (page) page.activeSection = section
    }

    // Former CORE deep link — remap shim. The CORE tab itself is gone, but
    // the openCore IPC contract (bar/shell.qml → SettingsHostWindow → here)
    // is unchanged; its sections land on their new homes:
    //   "events"            → the Logs tab, EVENTS view
    //   "system"|"lcd"|""   → the TELEMETRY tab (the cluster was the
    //                         dashboard's bottom section until the 2026-11-03
    //                         split; "lcd" remains the legacy MYSTIQUE AIO
    //                         remap — the AIO controller lives in the cluster)
    function openCoreTab(section) {
        if (section === "events") {
            root.openLogsTab()
            var logs = root.pageItem("logs")
            if (logs) logs.mode = "events"
            return
        }
        root.openTelemetryTab()
    }

    function openSettingsTab() {
        for (var i = 0; i < navBar.tabModel.length; i++) {
            if (navBar.tabModel[i].key === "settings") { root.currentTab = i; break }
        }
    }

    // Open the Settings tab pinned to a sub-page: an index sub-row (06.x,
    // since S18a) or an H3 jump link. Same lazy-tab idiom
    // as openControlTab: openSettingsTab marks the tab visited, which loads
    // the settings page synchronously — the guard covers the unfound key.
    function openSettingsSection(section) {
        openSettingsTab()
        var page = root.pageItem("settings")
        if (page) page.active = section
    }

    function openThemeTab() {
        for (var i = 0; i < navBar.tabModel.length; i++) {
            if (navBar.tabModel[i].key === "themes") { root.currentTab = i; break }
        }
    }

    function openWallpapersTab() {
        for (var i = 0; i < navBar.tabModel.length; i++) {
            if (navBar.tabModel[i].key === "wallpapers") { root.currentTab = i; break }
        }
    }

    // In-app journal tab. Deep link from the header LOGS launcher (which used
    // to cross-process-toggle the bar's overlay) and the search index; the
    // stream itself gates on LogsTab.streamWanted (tab visible + window shown).
    function openLogsTab() {
        for (var i = 0; i < navBar.tabModel.length; i++) {
            if (navBar.tabModel[i].key === "logs") { root.currentTab = i; break }
        }
    }

    // =========================================================================
    // BACKGROUND
    // =========================================================================

    Rectangle {
        anchors.fill: parent
        // The ground: pure black under every theme (owner's rule, Q21 —
        // SettingsConfig.ground), not the theme's background. Header + sidebar
        // paint transparent so
        // the rounding reads at all four corners; clip stays off (Rectangle
        // clip is rectangular and would square the corners right back off).
        color: Config.SettingsConfig.ground
        radius: 12
        // Without an edge the top rounding reads as "cut off under the bar".
        border.color: Config.HudConfig.borderHi
        border.width: 1
        // No-op MouseArea: stops clicks on empty card areas from falling through
        // to the shell.qml dim backdrop (which would close the window).
        MouseArea { anchors.fill: parent }
    }

    // =========================================================================
    // SIDEBAR NAVIGATION (was a horizontal TopNavBar across the top; the
    // control-console mockup calls for a 64px vertical sidebar instead)
    // =========================================================================

    Components.SidebarNav {
        id: navBar
        anchors {
            top: parent.top
            left: parent.left
            bottom: parent.bottom
        }
        currentIndex: root.currentTab
        registry: root.navRegistry
        windowShown: root.windowShown
        onTabSelected: function(index) {
            root.currentTab = index
        }
        // A sub-row click (04.3 AUDIO) selects the folder's tab AND opens that
        // section. It takes the folder's existing opening path — the one the
        // search palette (_navigate) and the openControl* deep links take —
        // so the lazy page, visitedTabs and the section nudge all run once.
        onSubSelected: function(tabIndex, subKey) {
            var entry = root.navRegistry[tabIndex]
            if (!entry) return
            if (entry.key === "control") root.openControlTab(subKey)
            else if (entry.key === "settings") root.openSettingsSection(subKey)
        }
        onSearchRequested: searchPalette.openPalette()
        // While a query stands, the palette's hits take the rows' place —
        // in place only (the compact palette floats over the content).
        searchActive: root.paletteInIndex && searchPalette.open && paletteInput.text !== ""
    }

    // =========================================================================
    // MASTHEAD — page numeral, facts row, power strip, tick rule. Spans every
    // tab. One shell clock feeds it and the SYS INFO command strip.
    // =========================================================================

    // The card's one clock (draft §3.2): a 1 s tick, gated on the window
    // being shown, so it costs nothing while the card is hidden.
    property date now: new Date()
    Timer {
        id: shellClock
        interval: 1000
        running: root.windowShown
        repeat: true
        triggeredOnStart: true
        onTriggered: root.now = new Date()
    }

    // The sub-page the masthead names after the tab ("04.3", "06.2"). Each
    // folder page publishes it on SharedState: CONTROL's controlSection since
    // S10a, SETTINGS' settingsSection since S18a.
    readonly property string currentSubKey:
        root.currentTabKey === "control"  ? (Config.SharedState.controlSection || "")
      : root.currentTabKey === "settings" ? (Config.SharedState.settingsSection || "")
      : ""

    // The page in the current slot, and where it is scrolled to (0..1). A
    // page that scrolls publishes `scrollProgress` (SYS INFO does); a page
    // without it reports none (-1) and the masthead shows no read marker.
    // The binding tracks the slot's item, so it stays live when a lazy page
    // finishes loading after the switch.
    readonly property var currentSlot: root.currentTab >= 0
        ? pageSlots.itemAt(root.currentTab)
        : null
    readonly property var currentPage: root.currentSlot ? root.currentSlot.item : null
    readonly property real pageProgress: (root.currentPage
        && typeof root.currentPage.scrollProgress === "number")
        ? root.currentPage.scrollProgress
        : -1

    Components.Header {
        id: dashboardHeader
        anchors {
            top: parent.top
            left: navBar.right
            right: parent.right
        }
        height: dashboardHeader.implicitHeight
        registry: root.navRegistry
        contextKey: root.currentTabKey
        subKey: root.currentSubKey
        now: root.now
        pageProgress: root.pageProgress
        onLogsActivated: root.openLogsTab()
    }

    // =========================================================================
    // MAIN CONTENT AREA — below the shared header, right of the sidebar
    // =========================================================================

    Item {
        id: contentArea
        anchors {
            top: dashboardHeader.bottom
            left: navBar.right
            right: parent.right
            bottom: parent.bottom
        }

        // =====================================================================
        // PAGES — one Component per tab, picked by key
        // =====================================================================
        // Tab key → page component. The slot Repeater below hands each
        // registry row the component named by its key, so a tab's page, its
        // heavy/inset facts and its search entry all hang off one table row.
        readonly property var pageComponents: ({
            dashboard:  dashboardPage,
            telemetry:  telemetryPage,
            themes:     themesPage,
            wallpapers: wallpapersPage,
            control:    controlPage,
            logs:       logsPage,
            settings:   settingsPage
        })

        // TAB 0: SYSTEM INFO (telemetry dashboard + power strip; replaced the
        // bento OverviewTab — deleted with its 7 cards, see git history)
        Component {
            id: dashboardPage
            Components.SystemInfoTab {
                anchors.fill: parent
                now: root.now
                onWallpaperRequested: root.openWallpapersTab()
            }
        }

        // TAB 1: TELEMETRY + LCD (split out of the dashboard scroll on
        // 2026-11-03 — CoreSystemPane + the DeepCool LCD controller; owns the
        // coreVisible telemetry grant and its own 45s metrics lease while
        // shown, so leaving the tab stops the dmon stream)
        Component {
            id: telemetryPage
            Components.TelemetryTab { anchors.fill: parent }
        }

        // TAB 2: THEME SELECTION
        Component {
            id: themesPage
            Components.ThemeModule { anchors.fill: parent }
        }

        // TAB 3: WALLPAPER MANAGEMENT
        Component {
            id: wallpapersPage
            Components.WallpaperModule { anchors.fill: parent }
        }

        // TAB 4: CONTROL MODULE
        Component {
            id: controlPage
            Components.ControlTab {
                anchors.fill: parent
                dash: root   // H3: cross-tab jump links (Display → Idle & Lock)
            }
        }

        // TAB 5: LOGS (in-app journal + kernel-event view — LogService gates
        // the stream on visibility + window-shown, so an idle tab costs
        // nothing; the EVENTS view additionally suspends the journal stream)
        Component {
            id: logsPage
            Components.LogsTab { anchors.fill: parent }
        }

        // TAB 6: SETTINGS (one pane of fixed sub-panes — SettingsModule; its
        // sections are index sub-rows since S18a, it carries no rail. Extracted
        // from the former inline scrolling block. Settings are managed by
        // SettingsConfigService and persisted on every change.)
        Component {
            id: settingsPage
            Components.SettingsModule {
                anchors.fill: parent
                // Shell root for cross-tab jumps (BAR pane's PLUGINS ›).
                dash: root
            }
        }

        // =====================================================================
        // PAGE SLOTS — one Loader per registry row, keyed by tab key
        // =====================================================================
        // The single place that knows the lazy-tab policy and the tab fade.
        // It replaced seven copy-pasted Loaders whose index literals
        // (visitedTabs[N], currentTab === N, x) had to match the tab table
        // by hand. pageItem(key), on the root, is the handle in.
        //
        // O1 lazy-tab pattern: every tab loads at its FIRST visit. LIGHT
        // tabs stay loaded for the session (instant switch-back; drafts,
        // scroll, selection survive). HEAVY tabs (`heavy` in the registry:
        // sysinfo/telemetry/wallpaper/logs) UNLOAD when another tab is
        // chosen — after the opacity fade: the _tabFadeGrace window keeps
        // the leaving tab alive through its exit animation (deactivating
        // immediately cut the fade dead). Tab 0 is the landing tab, so its
        // slot is active from the start.
        //
        // B11: `visible` follows the opacity animation instead of
        // currentTab, so the OUTGOING tab stays visible while it fades out
        // (the old `visible: currentTab === N` cut the exit animation dead).
        Repeater {
            id: pageSlots
            model: root.navRegistry

            delegate: Loader {
                id: pageSlot

                required property var modelData
                required property int index
                // The row's tab key — pageItem(key) finds this slot by it.
                readonly property string tabKey: modelData.key

                anchors.fill: parent
                anchors.margins: modelData.inset

                active: root.visitedTabs[index]
                        && (!modelData.heavy
                            || root.currentTab === index
                            || root._tabFadeGrace)

                visible: opacity > 0.01
                opacity: root.currentTab === index ? 1.0 : 0.0
                // Page slide, by direction, kept as it was on the old
                // per-tab Loaders: a page right of the current one moves
                // left, one left of it moves right, the current one rests.
                // No visible effect today — `anchors.fill` above owns x, as
                // it did before. A real slide is the motion work's.
                x: root.currentTab === index ? 0
                                            : (root.currentTab < index ? 20 : -20)

                Behavior on opacity {
                    NumberAnimation {
                        duration: Config.MotionConfig.animDurationNormal
                        easing.type: Easing.OutCubic
                    }
                }

                Behavior on x {
                    NumberAnimation {
                        duration: Config.MotionConfig.animDurationNormal
                        easing.type: Easing.OutCubic
                    }
                }

                sourceComponent: contentArea.pageComponents[pageSlot.tabKey]
            }
        }

        // (The former CORE ENGINE tab lived here — dissolved 2026-11-01; its
        // SYSTEM pane became the TELEMETRY tab above on 2026-11-03, its
        // EVENTS pane is the Logs tab's EVENTS view. openCore deep links remap
        // in openCoreTab; the telemetry grant lives in TelemetryTab.)
    }

    // =========================================================================
    // SEARCH PALETTE — opened from the index's search field, `/` or Ctrl+K.
    // At index widths the palette IS the field under the head (square, one
    // 1 px edge, accent while it holds the focus): once a query stands, its
    // results cover the numbered tree in the tree's own row idiom, and the
    // tree is back when the palette closes. On the compact rail it floats
    // over the content, square (S19b). Esc / click-away closes, arrows +
    // Enter run it keyboard-first. Results come from SearchIndex (rows
    // self-registered), scanned 150 ms after the last keystroke — one scan
    // per burst (S19a).
    // =========================================================================

    // True while the index is drawn (the compact rail has no field to take).
    readonly property bool paletteInIndex: !Config.UIScale.compact

    // Shortcuts (S19b). They reach this root only when no text field took
    // the key — a field consumes what is typed into it first.
    Keys.onPressed: function(event) {
        if (event.modifiers & Qt.ControlModifier) {
            if (event.key === Qt.Key_K) {
                root.openSearch()
                event.accepted = true
            } else if (event.key === Qt.Key_Tab || event.key === Qt.Key_Backtab) {
                root.cycleTab(root.tabCycleDir(event))
                event.accepted = true
            }
        } else if (event.key === Qt.Key_Slash && event.text === "/") {
            root.openSearch()
            event.accepted = true
        }
    }

    // `/` and Ctrl+K open the palette; an open palette is left as it is.
    function openSearch() {
        if (!searchPalette.open) searchPalette.openPalette()
    }

    // Layered Escape (S19b): the palette is a layer over the card, so the
    // first Esc closes it and only the next reaches the host's handler.
    // True when a layer was closed.
    function dismissLayer() {
        if (!searchPalette.open) return false
        searchPalette.closePalette()
        return true
    }

    // Ctrl+Tab / Ctrl+Shift+Tab: the neighbouring tab in index order — the
    // same path a row click takes. A tab cycle is navigation: an open
    // palette closes with it.
    function cycleTab(dir) {
        var n = navRegistry.length
        if (n < 1) return
        if (searchPalette.open) searchPalette.closePalette()
        currentTab = (currentTab + dir + n) % n
    }

    // The cycle's direction from the key: backward is Key_Backtab on a
    // real keyboard (the platform maps Shift+Tab to it) — and Shift on Tab
    // where the mapper does not.
    function tabCycleDir(event) {
        return event.key === Qt.Key_Backtab || (event.modifiers & Qt.ShiftModifier) ? -1 : 1
    }

    // click-away layer (under the palette, over everything else)
    MouseArea {
        anchors.fill: parent
        z: 39
        enabled: searchPalette.open
        visible: searchPalette.open
        onClicked: searchPalette.closePalette()
    }

    Rectangle {
        id: searchPalette
        property bool open: false
        property var results: []
        property int activeIndex: 0
        // A query with no hit and no scan pending — the zero-result hint.
        readonly property bool noMatch: open && paletteInput.text !== ""
                                        && results.length === 0 && !searchDebounce.running
        // Rows shown under the input: the hits (eight at most), or one line
        // for a miss.
        readonly property int placeRows: results.length > 0 ? Math.min(results.length, 8)
                                                            : (noMatch ? 1 : 0)

        function openPalette() {
            open = true
            results = []
            activeIndex = 0
            paletteInput.text = ""
            paletteInput.forceActiveFocus()
        }
        function closePalette() {
            open = false
            searchDebounce.stop()
            // Focus back on the shell root, so the shortcuts run there again
            // and the next Esc reaches the host's handler.
            root.forceActiveFocus()
        }
        function refresh() {
            results = Services.SearchIndex.search(paletteInput.text)
            activeIndex = 0
        }
        // A key that reads the results runs a pending scan first.
        function flushScan() {
            if (searchDebounce.running) {
                searchDebounce.stop()
                refresh()
            }
        }
        function activateIndex(i) {
            if (i < 0 || i >= results.length) return
            var e = results[i]
            closePalette()
            Services.SearchIndex.activate(e)
        }

        // One scan per keystroke burst (S19a): a text change restarts this
        // one-shot, so the index is read 150 ms after the last key. Enter
        // and the arrows flush a pending scan; closing the palette drops it.
        Timer {
            id: searchDebounce
            interval: 150
            repeat: false
            onTriggered: searchPalette.refresh()
        }

        z: 40
        // In place: exactly the index's search field (SidebarNav draws it at
        // this x / y). The 1 px index divider at the column's right edge
        // stays visible. Compact: floating, centred under the header.
        x: root.paletteInIndex ? 0 : (parent.width - width) / 2
        y: root.paletteInIndex ? navBar.searchFieldY : 56   // 56: just under the 48px shared header
        width: root.paletteInIndex ? navBar.width - 1 : 440
        // In place the block is the field plus — once a query stands — the
        // gap under the field and the rows that take the tree's place.
        height: open ? (root.paletteInIndex
                            ? navBar.searchHeight
                              + (placeRows > 0 ? Config.Tokens.spacingMd + placeRows * navBar.rowHeight : 0)
                            : 47 + placeRows * 34)
                     : 0
        visible: open
        color: Config.SettingsConfig.ground
        border.color: paletteInput.activeFocus ? Config.ThemeConfig.colors.accent
                                               : Config.ThemeConfig.colors.border
        // In place the field frame is drawn inside the block (the block is
        // the plain ground); floating, the frame is the palette's own edge.
        border.width: root.paletteInIndex ? 0 : 1
        radius: 0   // Square Rule (Q6)
        Behavior on height { NumberAnimation { duration: 80 } }

        // Input-solid: a click on the block's own blank space is not
        // click-away. Declared first, so it stays under the rows and input.
        // It takes hover too: the index's own click target (a hand cursor)
        // sits under the block and must not show through it (review 10).
        MouseArea {
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.ArrowCursor
        }

        ColumnLayout {
            id: paletteBody
            anchors.top: parent.top
            anchors.left: parent.left
            anchors.right: parent.right
            spacing: 0

            // ---- input row: the index field in place (36 px, its frame
            // drawn here); the floating palette's 46 px row with the
            // magnifier on the compact rail ----
            Item {
                Layout.fillWidth: true
                Layout.preferredHeight: root.paletteInIndex ? navBar.searchHeight : 46

                // The index's search field, as SidebarNav draws it: square,
                // one 1 px edge, no fill. The accent edge is its focus.
                Rectangle {
                    visible: root.paletteInIndex
                    x: navBar.inset
                    y: 0
                    width: parent.width - 2 * x
                    height: parent.height
                    radius: 0
                    // A Rectangle's default fill is white: the field is its
                    // edge only.
                    color: "transparent"
                    border.width: 1
                    border.color: paletteInput.activeFocus ? Config.ThemeConfig.colors.accent
                                                           : Config.ThemeConfig.colors.border
                }

                Text {
                    visible: !root.paletteInIndex
                    anchors.left: parent.left
                    anchors.leftMargin: 14
                    anchors.verticalCenter: parent.verticalCenter
                    text: "󰍉"
                    font.family: Config.ControlConfig.fontNerd
                    font.pixelSize: 14
                    color: Config.ThemeConfig.colors.textDim
                }
                TextInput {
                    id: paletteInput
                    anchors.left: parent.left
                    anchors.leftMargin: root.paletteInIndex
                                     ? navBar.inset + Config.Tokens.spacingMd : 40
                    anchors.right: parent.right
                    // In place the `/` hint sits between the text and the edge.
                    anchors.rightMargin: root.paletteInIndex
                                      ? navBar.inset + Config.Tokens.spacingMd + 14 : 14
                    anchors.verticalCenter: parent.verticalCenter
                    color: Config.ThemeConfig.colors.text
                    font.family: Config.SettingsConfig.fontFamily
                    font.pixelSize: 14
                    selectByMouse: true
                    clip: true
                    onTextChanged: searchDebounce.restart()
                    Keys.onEscapePressed: searchPalette.closePalette()
                    Keys.onDownPressed: {
                        searchPalette.flushScan()
                        searchPalette.activeIndex =
                            Math.min(searchPalette.activeIndex + 1, searchPalette.results.length - 1)
                    }
                    Keys.onUpPressed: {
                        searchPalette.flushScan()
                        searchPalette.activeIndex =
                            Math.max(searchPalette.activeIndex - 1, 0)
                    }
                    Keys.onReturnPressed: {
                        searchPalette.flushScan()
                        searchPalette.activateIndex(searchPalette.activeIndex)
                    }

                    // In place the field's own label (the tree's small caps)
                    // stands in while it is empty; the floating palette keeps
                    // its plain hint.
                    Text {
                        anchors.left: parent.left
                        anchors.verticalCenter: parent.verticalCenter
                        visible: paletteInput.text === ""
                        text: root.paletteInIndex ? "SEARCH SETTINGS" : "search settings…"
                        color: Config.ThemeConfig.colors.textDim
                        font.family: Config.SettingsConfig.fontFamily
                        font.pixelSize: root.paletteInIndex ? Config.SettingsConfig.fontSizeSmall : 14
                        font.letterSpacing: root.paletteInIndex ? 1 : 0
                        opacity: root.paletteInIndex ? 1 : 0.55
                    }

                    // Ctrl+Tab / Ctrl+Shift+Tab cycle the tabs from inside
                    // the palette too: a Tab would otherwise leave the input.
                    Keys.onPressed: function(event) {
                        if ((event.modifiers & Qt.ControlModifier)
                                && (event.key === Qt.Key_Tab || event.key === Qt.Key_Backtab)) {
                            root.cycleTab(root.tabCycleDir(event))
                            event.accepted = true
                        }
                    }
                }

                // The key hint, as the index field draws it.
                Text {
                    visible: root.paletteInIndex
                    anchors.right: parent.right
                    anchors.rightMargin: navBar.inset + Config.Tokens.spacingMd
                    anchors.verticalCenter: parent.verticalCenter
                    text: "/"
                    color: Config.ThemeConfig.colors.textDim
                    font.family: Config.ControlConfig.fontNerd
                    font.pixelSize: Config.ControlConfig.fontSmall
                }
            }

            // In place: the search field's own gap under it (the index's
            // bottomMargin), so the hits start where the numbered rows do.
            Item {
                Layout.fillWidth: true
                Layout.preferredHeight: Config.Tokens.spacingMd
                visible: root.paletteInIndex && searchPalette.placeRows > 0
            }

            // Floating only: in place the block is the plain ground.
            Rectangle {
                Layout.fillWidth: true
                Layout.preferredHeight: 1
                color: Config.ThemeConfig.colors.border
                visible: !root.paletteInIndex && searchPalette.results.length > 0
            }

            // ---- results. In place they take the numbered tree's place in
            // its own row idiom: the UPPERCASE name in the word face, the
            // place as the tail in the value face, and a tonal wash — not a
            // box — for the active row. Floating, the same rows with an
            // accent wash. ----
            Repeater {
                model: searchPalette.open ? searchPalette.results.slice(0, 8) : []

                delegate: Rectangle {
                    id: resultRow
                    required property var modelData
                    required property int index
                    readonly property bool isActive: index === searchPalette.activeIndex

                    Layout.fillWidth: true
                    Layout.preferredHeight: 34
                    color: root.paletteInIndex || !resultRow.isActive
                           ? "transparent"
                           : Config.ThemeConfig.tint(Config.ThemeConfig.colors.accent, 0.10)

                    // In place: the current row is a wash, as in the tree.
                    Rectangle {
                        visible: root.paletteInIndex
                        x: navBar.washX
                        y: 0
                        width: parent.width - x
                        height: parent.height
                        color: Config.ThemeConfig.tint(Config.ThemeConfig.colors.text,
                                                       resultArea.pressed ? 0.10 : 0.06)
                        opacity: resultRow.isActive || resultArea.containsMouse ? 1 : 0
                        Behavior on opacity {
                            NumberAnimation {
                                duration: Config.MotionConfig.snap
                                easing.type: Config.MotionConfig.easeSnap
                            }
                        }
                    }

                    RowLayout {
                        anchors.fill: parent
                        anchors.leftMargin: root.paletteInIndex ? navBar.inset : 14
                        anchors.rightMargin: root.paletteInIndex ? navBar.trailingInset : 14
                        spacing: 8

                        Text {
                            Layout.fillWidth: true
                            Layout.minimumWidth: 0
                            text: String(resultRow.modelData.title).toUpperCase()
                            color: root.paletteInIndex && !resultRow.isActive && !resultArea.containsMouse
                                   ? Config.ThemeConfig.tint(Config.ThemeConfig.colors.text, 0.70)
                                   : Config.ThemeConfig.colors.text
                            font.family: Config.SettingsConfig.fontFamily
                            font.pixelSize: Config.SettingsConfig.fontSizeLabel
                            font.bold: true
                            font.letterSpacing: root.paletteInIndex ? 1 : 0
                            elide: Text.ElideRight
                        }
                        // The tail names the place: its numeral, else its
                        // section, else its tab.
                        Text {
                            text: {
                                var e = resultRow.modelData
                                if (e.numeral) return String(e.numeral)
                                return String(e.section ? e.section : e.tab).toUpperCase()
                            }
                            color: Config.ThemeConfig.colors.textDim
                            font.family: Config.ControlConfig.fontNerd
                            font.pixelSize: Config.ControlConfig.fontSmall
                            font.features: { "tnum": 1 }
                        }
                    }

                    MouseArea {
                        id: resultArea
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onPositionChanged: searchPalette.activeIndex = index
                        onClicked: searchPalette.activateIndex(index)
                    }
                }
            }

            // ---- no hit: one row says so ----
            Item {
                Layout.fillWidth: true
                Layout.preferredHeight: 34
                visible: searchPalette.noMatch

                Text {
                    anchors.left: parent.left
                    anchors.leftMargin: root.paletteInIndex ? navBar.inset : 14
                    anchors.verticalCenter: parent.verticalCenter
                    text: "NO MATCH"
                    color: Config.ThemeConfig.colors.textDim
                    font.family: Config.SettingsConfig.fontFamily
                    font.pixelSize: Config.SettingsConfig.fontSizeLabel
                    font.bold: true
                    font.letterSpacing: 1
                }
            }
        }
    }

    // ---- row highlight flash (search navigation lands here) ----
    Timer {
        id: flashTimer
        interval: Config.MotionConfig.animDurationNormal + 170   // tab slide settles
        property var target: null
        onTriggered: root._flashItem(target)
    }
    Rectangle {
        id: rowFlash
        z: 50
        visible: false
        opacity: 0
        color: Config.ThemeConfig.tint(Config.ThemeConfig.colors.accent, 0.10)
        border.color: Config.ThemeConfig.colors.accent
        border.width: 1   // a 1 px flash, square (S19b)
        radius: 0
        SequentialAnimation {
            id: flashAnim
            NumberAnimation { target: rowFlash; property: "opacity"; to: 1; duration: 90 }
            PauseAnimation { duration: 620 }
            NumberAnimation { target: rowFlash; property: "opacity"; to: 0; duration: 260 }
            onStopped: rowFlash.visible = false
        }
    }
}
