// =============================================================================
// SystemInfoTab.qml — tab 0: the system dashboard
// =============================================================================
// Replaces the bento OverviewTab as the dashboard landing tab (the bar's
// old FastfetchOverlay interior, rehosted as an embedded settings view;
// the overlay plugin itself was removed — this tab is the system info).
//
// MOCKUP REWORK (2026-10-31, user call: "make the Control Settings look like
// the Stitch mockup, adapting the active theme colors"): the grid follows the
// mockup's 12-unit proportions — row 1 = Hardware 5 / Wallpaper 4 / Session 3,
// row 2 = Storage 4 / Network 4 / Health 4, then the full-width Software & OS
// shelf. Rows are plain anchored Items with width = unit * n (NOT a
// GridLayout: columnSpan silently collapsed to equal columns on this window,
// and layout-engine span distribution is exactly what the mockup doesn't
// need). Card chrome follows the hud language: radius 10, corner brackets
// (accent top-left, primary bottom-right), dot + caps header, right chip.
//
// FULL-CHROME PASS (same day, window raised to the mockup's ~1100×1000): the
// mockup's remaining furniture is in — command strip (NODE/PROFILE chips +
// live clock; the shell header already has the power actions + operator),
// footer ticker (DAEMON ONLINE / IPC · distro right), sensor
// footer (CPU temp · FAN · COOLANT hwmon feeds), LED segment meters, and
// fixed-height network rows so slack pools under them instead of stretching
// the LOCAL IP panel. The mockup's rebuild/rollback buttons stay out — the
// dashboard reads, omni-apply writes.
//
// Data comes through HostBridge (import-split law — this tree never imports
// "../bar/…"): bar MetricsService + NetworkService. MetricsService is
// lease-gated AND profile-lazy (boot runs refreshStatic only), so the tab
// pulls `refresh()` on every open: the kick is gated on SharedState.
// dashboardVisible (the WINDOW edge), not on `visible` — the tab is created
// at first open with visible=true and the bridge already attached, so
// neither onVisibleChanged nor onMChanged ever fires on the paths that
// matter (the blank-dashboard incident). A renewal Timer holds a 45s lease
// while the tab is on screen; polls stop within one lease period of leaving.
//
// SPLIT-OUT (2026-11-03): the TELEMETRY + LCD section (CoreSystemPane + the
// DeepCool LCD controller, dissolved-in 2026-11-01) is its own heavy tab
// again — TelemetryTab, sidebar index 1 — and took the coreVisible telemetry
// grant with it. openCore system/lcd deep links land there; "events" still
// remaps to the Logs tab. This tab keeps its own 45s metrics lease for the
// dashboard cards.
// =============================================================================

import QtQuick
import Quickshell
import Quickshell.Io
import QtQuick.Layouts
import "." as Components
import "../config" as Config
import "../services" as Services

// S9b (owner's decision Q20, 2026-12-25): the page keeps the structure it
// had — hardware and wallpaper, network and storage, session and theme,
// the software shelf, the ticker — under the new skin: hairline groups,
// token inks, the gauges and the capacity ring in the active scheme's
// accent, four stat tiles inside the hardware card, and the old command
// strip as one compact hero band.

Item {
    id: root

    // The card's clock, from the shell (draft §3.2: one clock per card — this
    // tab's own 1 s Timer went with the masthead, S5). Required on purpose:
    // a host that forgets it must fail to construct, not freeze on a stale
    // time.
    required property date now

    // The wallpaper card's OPEN click deep-links to the Wallpaper tab —
    // SettingsWindowShell owns the tab switcher (openWallpapersTab()).
    signal wallpaperRequested()

    // ── bar services (null until the bar shell attaches; bindings re-run) ──
    readonly property var m: Services.HostBridge.metrics
    readonly property var net: Services.HostBridge.network

    // ── palette (every accent token; recolours with the live theme) ────────
    // Theme tokens, S9b: the page reads no fixed HUD palette any more. The
    // gauges and the capacity ring take the active scheme's accent (owner's
    // rule, Q19); warning and error are the only other instrument inks.
    readonly property color cText:      Config.ThemeConfig.colors.text
    readonly property color cDim:       Config.ThemeConfig.colors.textDim
    readonly property color cBorder:    Config.ThemeConfig.colors.border
    readonly property color cOutline:   Config.ThemeConfig.colors.outlineVariant
    readonly property color cSurface:   Config.ThemeConfig.colors.surface
    readonly property color cSecondary: Config.ThemeConfig.colors.accent   // gauges and the RAM ring: the active scheme's accent (Q19)
    readonly property color cPrimary:   Config.ThemeConfig.colors.primary
    readonly property color cSuccess:   Config.ThemeConfig.colors.accent   // healthy = the accent; severity is a tier token
    readonly property color cWarn:      Config.ThemeConfig.colors.warning
    readonly property color cErr:       Config.ThemeConfig.colors.error
    readonly property color cAccent2:   Config.ThemeConfig.colors.accent
    readonly property string fontM:     Config.ControlConfig.fontNerd   // the value face

    // active-theme card data (ThemeConfig stays the user-theme SSOT; read-only here)
    readonly property var themeMeta:   Config.ThemeConfig.metadata
    readonly property var themeColors: Config.ThemeConfig.colors

    function diskColor(pct) { if (pct >= 90) return cErr; if (pct >= 75) return cWarn; return cSecondary }
    function tempColor(c)   { if (!c) return cSuccess; if (c >= 80) return cErr; if (c >= 60) return cWarn; return cSuccess }

    // =========================================================================
    // LIVE STATE (S9b) — derived from the services, kept by nobody else
    // =========================================================================
    // The engine's own word for "I am sampling now" is its lease: no lease, no
    // reading — a tile shows the blank, never a figure the engine stopped
    // refreshing. `present` is the GPU prober's "answered at least once".
    readonly property bool metricsLive: root.m !== null && root.m.leased === true
    readonly property bool gpuLive: root.metricsLive && root.m.present === true

    // A history ring is drawn only while it is sampled (the rings append
    // under the engine's lease). "Live" = its newest sample is fresh against
    // the card's clock (the /proc rings tick at 1 s, the GPU ring at 2 s).
    readonly property int ringFreshMs: 5000
    readonly property var noSeries: []
    // The question is a boolean, so a clock tick re-asks it and nothing else:
    // a series is rebuilt only when the service hands over a new ring.
    function ringLive(ring) {
        if (!ring || ring.length === 0) return false
        var last = ring[ring.length - 1].time
        var at = root.now.getTime()
        return last > 0 && !isNaN(at) && (at - last) <= ringFreshMs
    }
    function ringValues(ring) {
        var values = []
        for (var i = 0; i < ring.length; i++) values.push(ring[i].value)
        return values
    }
    function ringTime(ring) {
        return (ring && ring.length > 0) ? ring[ring.length - 1].time : 0
    }
    readonly property bool cpuRingLive: root.ringLive(root.m ? root.m.cpuHistory : null)
    readonly property bool memoryRingLive: root.ringLive(root.m ? root.m.memoryHistory : null)
    readonly property bool gpuRingLive: root.ringLive(root.m ? root.m.gpuHistory : null)
    readonly property var cpuSeries: root.cpuRingLive ? root.ringValues(root.m.cpuHistory) : root.noSeries
    readonly property var memorySeries: root.memoryRingLive ? root.ringValues(root.m.memoryHistory) : root.noSeries
    readonly property var gpuSeries: root.gpuRingLive ? root.ringValues(root.m.gpuHistory) : root.noSeries
    readonly property real cpuSampleTime: root.cpuRingLive ? root.ringTime(root.m.cpuHistory) : 0
    readonly property real memorySampleTime: root.memoryRingLive ? root.ringTime(root.m.memoryHistory) : 0
    readonly property real gpuSampleTime: root.gpuRingLive ? root.ringTime(root.m.gpuHistory) : 0
    readonly property int historyCapacity: root.m ? root.m.historyMaxSamples : 130

    // ── in-flight states — the only things on this page that may pulse ───────
    // A pulse says "something is happening now"; a steady state is said in words.
    readonly property bool profileBusy: root.m !== null && root.m.loading === true
    readonly property bool networkBusy: root.net !== null && (root.net.scanning === true
        || !!root.net.connectingTo || root.net.speedPhase === "download"
        || root.net.speedPhase === "upload")

    // ── the hero band ────────────────────────────────────────────────────────
    // Dropped pieces ("" and the em dash) never appear; what is left is joined
    // with the middle dot.
    function joinFacts(parts, blank) {
        var out = []
        for (var i = 0; i < parts.length; i++) {
            if (parts[i] !== "" && parts[i] !== "\u2014") out.push(parts[i])
        }
        if (out.length === 0) return (blank === undefined) ? "\u2014" : blank
        return out.join(" \u00b7 ")
    }
    // the login at the host (the old NODE and PROFILE chips)
    readonly property string heroHost: {
        var m = root.m
        if (!m) return ""
        return (m.hostname && m.hostname !== "unknown") ? m.hostname : (m.hostName || "")
    }
    readonly property string heroName: {
        var user = root.m ? (root.m.userName || "") : ""
        return (user || "\u2014") + "@" + (root.heroHost || "\u2014")
    }
    readonly property string heroLine: {
        var m = root.m
        var parts = [(root.userName + " \u00b7 " + root.roleText).toUpperCase()]
        if (m) {
            parts.push((m.osName + " " + (m.osVersion || "")).trim())
            if (m.hostName && m.hostName !== root.heroHost) parts.push(m.hostName.toUpperCase())
            if (root.metricsLive && m.uptimeSeconds > 0) parts.push("UPTIME " + m.uptimeStr)
        }
        if (root.nixGen !== "") parts.push("GEN " + root.nixGen)
        return root.joinFacts(parts, "")
    }

    // the tiles: a figure only while its source is live, else the blank
    readonly property string cpuValue: root.metricsLive ? String(Math.round(root.m.cpuUsage)) : "\u2014"
    readonly property string ramValue: root.metricsLive ? String(Math.round(root.m.ramPct)) : "\u2014"
    readonly property string gpuValue: root.gpuLive ? String(Math.round(root.m.gpuUsagePct)) : "\u2014"
    readonly property string gpuTempValue: (root.gpuLive && root.m.gpuTempC > 0)
        ? String(root.m.gpuTempC) : "\u2014"
    readonly property string cpuProof: !root.metricsLive ? "" : root.joinFacts(
        [root.m.cpuTemp > 0 ? Math.round(root.m.cpuTemp) + " \u00b0C" : "",
         root.m.cpuGhz > 0 ? root.m.cpuGhz.toFixed(2) + " GHZ" : ""], "")
    readonly property string ramProof: (root.metricsLive && root.m.ramTotalGB > 0)
        ? root.m.ramUsedGB.toFixed(2) + " / " + root.m.ramTotalGB.toFixed(2) + " GiB" : ""
    readonly property string gpuProof: !root.gpuLive ? "" : root.joinFacts(
        [root.m.gpuPowerW > 0 ? root.m.gpuPowerW.toFixed(1) + " W" : ""], "")
    readonly property string gpuTempProof: !root.gpuLive ? "" : root.joinFacts(
        [root.m.gpuFanPct > 0 ? "FAN " + Math.round(root.m.gpuFanPct) + " %" : ""], "")

    function loadColor(p)   { if (p >= 85) return cErr; if (p >= 60) return cWarn; return cSuccess }
    function fmtNum(n) { return (n || 0).toString().replace(/\B(?=(\d{3})+(?!\d))/g, ",") }
    function fmtRate(kb) {
        var v = kb || 0
        return v >= 1024 ? (v / 1024).toFixed(1) + " MB/s" : Math.round(v) + " KB/s"
    }
    // STORAGE rows: the lsblk survey (metrics.disks) — the same rows the
    // storage plugin's panel shows, used + available from statfs, so the
    // numbers match the bar. (The fastfetch rows, profileDisks, carry a raw
    // partition size and no free space.) A row without a size is not a
    // volume; the card draws at most five and counts the rest.
    readonly property var storageRows: (root.m && root.m.disks ? root.m.disks : [])
        .filter(d => d.totalGB > 0)
    readonly property var storageShown: root.storageRows.slice(0, 5)

    // ── Nix generation (mockup: "Gen #142 (Active)" chip in SESSION) ────────
    // One readlink at tab construction — it only moves on a rebuild, so a
    // per-session snapshot is plenty.
    property string nixGen: ""
    Services.BoundedProcess {
        id: genProbe
        command: ["sh", "-c", "readlink /nix/var/nix/profiles/system"]
        onDone: function(out) {
            var g = (out.trim() || "").match(/-(\d+)-link/)
            if (g) root.nixGen = g[1]
        }
    }

    // ── command-strip clock (mockup header: "Saturday 09:08:42") ────────────
    // The shell's clock (S5): the card's one gated 1 s Timer lives on
    // SettingsWindowShell and feeds the masthead and this strip.
    readonly property date hudNow: root.now

    // ── scroll position (the masthead's read marker rides it, S5) ──────────
    // 0..1 through the page's scrollable span; a page that fits reports 0.
    // Stored, and moved only by the page's offset: content that grows (metrics
    // arriving) changes the span, not where the page is read, so it must never
    // reach the masthead as a scroll.
    property real scrollProgress: 0

    function _readProgress() {
        var span = flick.contentHeight - flick.height
        if (span <= 1)
            return 0
        return Math.max(0, Math.min(1, flick.contentY / span))
    }

    // ── identity (moved from the masthead, S5) ──────────────────────────────
    // The operator's name and role: `name=…` / `role=…` lines of
    // ~/.config/ngeran/identity/identity.txt, read through a FileView — the
    // masthead used to spawn `sh -c cat` for them on every cold load. The
    // defaults stand while the file is absent (it is on this machine). The
    // command strip's OWNER chip shows them until the page's hero takes
    // them over.
    property string userName: "NIKOS"
    property string roleText: "NETWORK ENGINEER"
    readonly property string identityPath: ("" + Quickshell.env("HOME"))
        + "/.config/ngeran/identity/identity.txt"

    FileView {
        id: identityFile
        path: root.identityPath
        watchChanges: true
        printErrors: false
        onLoadedChanged: if (loaded) root._ingestIdentity(text())
        onFileChanged: reload()
    }

    function _ingestIdentity(raw) {
        // The file is the whole truth: a key it no longer carries falls back.
        root.userName = "NIKOS"
        root.roleText = "NETWORK ENGINEER"
        var lines = String(raw || "").split("\n")
        for (var i = 0; i < lines.length; i++) {
            var eq = lines[i].indexOf("=")
            if (eq <= 0)
                continue
            var key = lines[i].slice(0, eq).trim()
            var value = lines[i].slice(eq + 1).trim()
            if (value === "")
                continue
            if (key === "name")
                root.userName = value
            else if (key === "role")
                root.roleText = value
        }
    }

    // ── row height ──────────────────────────────────────────────────────────
    // The two card rows split the height the window gives the tab (mockup
    // rows are equal). Clamped so a shrunken window scrolls instead of
    // crushing the cards.
    readonly property int softwareStripH: 126
    readonly property real rowH: Math.max(180, (flick.height - softwareStripH - 2 * Config.ControlConfig.space3) / 2)


    // =========================================================================
    // HUD KIT — card chrome shared by every tile (mockup hud-card language)
    // =========================================================================

    // Status chip (mockup badges: REAL-TIME, NOMINAL, GEN #...). The shared
    // HudChip draws it (S7a merged the duplicate look); the page keeps its own
    // property names over `text` / `accent`. These are badges, not buttons:
    // nothing here is clickable.
    component HudChip: Components.HudChip {
        id: chip
        property string label: ""
        property color chipColor: root.cSecondary
        property bool pulse: false

        text: chip.label
        accent: chip.chipColor
        clickable: false

        // LIVE dot: pulses only while it is shown and the page is on screen.
        Rectangle {
            visible: chip.pulse
            width: 5; height: 5; radius: 2.5
            color: chip.chipColor
            anchors.verticalCenter: parent.verticalCenter
            SequentialAnimation on opacity {
                running: chip.pulse && root.shown && root.visible; loops: Animation.Infinite
                NumberAnimation { from: 1; to: 0.3; duration: 900; easing.type: Easing.InOutSine }
                NumberAnimation { from: 0.3; to: 1; duration: 900; easing.type: Easing.InOutSine }
            }
        }
    }

    // Card header: accent dot + caps title + optional chip, over a hairline.
    component HudHeader: ColumnLayout {
        id: hdr
        property string title: ""
        property color dotColor: root.cSecondary
        property bool pulse: false
        property string chipLabel: ""
        property color chipColor: root.cSecondary
        property bool chipPulse: false
        Layout.fillWidth: true
        spacing: Config.ControlConfig.space2
        RowLayout {
            Layout.fillWidth: true
            spacing: Config.ControlConfig.space2
            Text {
                text: parent.parent.title
                color: root.cText
                font.family: root.fontM; font.pixelSize: 11; font.bold: true; font.letterSpacing: 2
            }
            Item { Layout.fillWidth: true }
            HudChip {
                visible: parent.parent.chipLabel !== ""
                label: parent.parent.chipLabel
                chipColor: parent.parent.chipColor
                pulse: parent.parent.chipPulse
                Layout.alignment: Qt.AlignVCenter
            }
        }
        Rectangle { Layout.fillWidth: true; height: 1; color: root.cBorder }
    }

    // Inset spec panel (the mockup's obsidian-850 boxes).
    component InsetPanel: Rectangle {
        color: root.cSurface                      // HUD well
        border.color: root.cOutline; border.width: 1
        radius: 0
    }

    // =========================================================================
    // METRICS KICK — pull the profile on every window-open, lease while shown
    // =========================================================================
    // `visible` alone never fires here (tab created visible with the bridge
    // attached) — the reliable edges are the WINDOW shown state and the
    // tab's own re-entry from another tab.
    readonly property bool shown: Config.SharedState.dashboardVisible
    Component.onCompleted: {
        genProbe.run()
        if (shown) root._kickMetrics()
    }
    onShownChanged:    if (shown) root._kickMetrics()
    onVisibleChanged:  if (visible && shown) root._kickMetrics()
    onMChanged:        if (shown && visible) root._kickMetrics()
    function _kickMetrics() {
        if (!m) return
        m.extendLease(45)
        m.refresh()
        m.refreshUptime()
    }
    Timer {
        interval: 20000
        running: root.shown && root.visible && root.m !== null
        repeat: true
        onTriggered: if (root.m) root.m.extendLease(45)
    }

    // =========================================================================
    // CONTENT
    // =========================================================================
    ColumnLayout {
        anchors.fill: parent
        anchors.margins: Config.ControlConfig.space4
        spacing: Config.ControlConfig.space3

        // ── HERO BAND ── owner's decision Q20 (2026-12-25): the page keeps
        // every group where it was; only the command strip becomes one
        // compact band. Left: the login at the host, then the operator, the
        // OS, the uptime and the generation. Right: the day, the card's one
        // clock and the notification bell. Nothing of the old chips is lost:
        // NODE is the name, PROFILE is the host in the line, OWNER is the
        // first fact of it. ────────────────────────────────────────────────
        Item {
            Layout.fillWidth: true
            Layout.preferredHeight: 30
            Row {
                anchors { left: parent.left; verticalCenter: parent.verticalCenter }
                spacing: Config.ControlConfig.space3
                Text {
                    text: root.heroName
                    color: root.cText
                    font.family: Config.SettingsConfig.fontFamily
                    font.pixelSize: Config.SettingsConfig.fontSizeTitle
                    font.bold: true
                    anchors.verticalCenter: parent.verticalCenter
                }
                Text {
                    text: root.heroLine
                    color: root.cDim
                    font.family: root.fontM; font.pixelSize: 10; font.letterSpacing: 1
                    anchors.verticalCenter: parent.verticalCenter
                }
            }
            Row {
                anchors { right: parent.right; verticalCenter: parent.verticalCenter }
                spacing: Config.ControlConfig.space2
                Text {
                    text: Qt.formatDateTime(root.hudNow, "dddd").toUpperCase()
                    color: root.cDim
                    font.family: root.fontM; font.pixelSize: 10; font.letterSpacing: 1
                    anchors.verticalCenter: parent.verticalCenter
                }
                Rectangle { width: 1; height: 14; color: root.cBorder; anchors.verticalCenter: parent.verticalCenter }
                Text {
                    text: Qt.formatDateTime(root.hudNow, "HH:mm:ss")
                    color: root.cText
                    font.family: root.fontM; font.pixelSize: 13; font.bold: true
                    anchors.verticalCenter: parent.verticalCenter
                }
                Rectangle { width: 1; height: 14; color: root.cBorder; anchors.verticalCenter: parent.verticalCenter }
                Rectangle {
                    // Bell (mockup header): opens the bar's notification
                    // center through the HostBridge ncToggle hook. Drawn as a
                    // Canvas — plain JetBrains Mono has no bell glyph.
                    id: bellBtn
                    width: 24; height: 24; radius: 0
                    visible: Services.HostBridge.ncToggle !== null
                    color: bellMa.containsMouse
                           ? Qt.rgba(root.cPrimary.r, root.cPrimary.g, root.cPrimary.b, 0.15)
                           : Qt.rgba(root.cSurface.r, root.cSurface.g, root.cSurface.b, 0.5)
                    border.color: bellMa.containsMouse ? Qt.rgba(root.cPrimary.r, root.cPrimary.g, root.cPrimary.b, 0.6) : root.cOutline
                    border.width: 1
                    Behavior on border.color { ColorAnimation { duration: Config.MotionConfig.snap } }
                    Canvas {
                        anchors.centerIn: parent
                        width: 12; height: 13
                        property color strokeColor: bellMa.containsMouse ? root.cPrimary : root.cDim
                        onStrokeColorChanged: requestPaint()
                        onPaint: {
                            var ctx = getContext("2d")
                            ctx.reset()
                            ctx.strokeStyle = strokeColor.toString()
                            ctx.lineWidth = 1.4
                            ctx.lineJoin = "round"
                            ctx.lineCap = "round"
                            ctx.beginPath()
                            ctx.moveTo(2, 9)
                            ctx.lineTo(2, 7.5)
                            ctx.arc(6, 7.5, 4, Math.PI, 0)
                            ctx.lineTo(10, 9)
                            ctx.lineTo(11, 10.5)
                            ctx.lineTo(1, 10.5)
                            ctx.closePath()
                            ctx.stroke()
                            ctx.beginPath()
                            ctx.arc(6, 12, 1.1, 0, Math.PI)
                            ctx.stroke()
                        }
                    }
                    MouseArea {
                        id: bellMa
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: if (Services.HostBridge.ncToggle) Services.HostBridge.ncToggle()
                    }
                }
            }
        }

        // ---- card rows (scrollable on the 480px-floor viewport) ----
        Flickable {
            id: flick
            Layout.fillWidth: true
            Layout.fillHeight: true
            clip: true
            boundsBehavior: Flickable.StopAtBounds
            onContentYChanged: root.scrollProgress = root._readProgress()
            contentWidth: width
            contentHeight: rowsCol.height
            flickableDirection: Flickable.VerticalFlick

            ColumnLayout {
                id: rowsCol
                width: flick.width
                spacing: Config.ControlConfig.space3

                // ═════════════════════════════════════════════════════════
                // ROW 1 — HARDWARE (8) · WALLPAPER (4)
                // ═════════════════════════════════════════════════════════
                Item {
                    Layout.fillWidth: true
                    Layout.preferredHeight: root.rowH - 30
                    readonly property real unit: (width - 1 * Config.ControlConfig.space3) / 12

                    // ── HARDWARE TELEMETRY ────────────────────────────────
                    Rectangle {
                        id: hwCard
                        anchors { left: parent.left; top: parent.top; bottom: parent.bottom }
                        width: parent.unit * 8
                        color: Config.ThemeConfig.colors.surface
                        border.color: root.cBorder; border.width: 1
                        radius: 0
                        clip: true


                        ColumnLayout {
                            anchors.fill: parent; anchors.margins: 14
                            spacing: Config.ControlConfig.space2

                            HudHeader {
                                title: "HARDWARE TELEMETRY"
                                chipLabel: "REAL-TIME"
                                chipColor: root.cSecondary
                                chipPulse: root.profileBusy
                            }

                            RowLayout {
                                Layout.fillWidth: true
                                Layout.fillHeight: true
                                spacing: Config.ControlConfig.space3

                                // CPU / GPU / BOARD spec panels
                                ColumnLayout {
                                    Layout.fillWidth: true
                                    Layout.fillHeight: true
                                    Layout.minimumWidth: 0
                                    spacing: Config.ControlConfig.space2

                                    // ── CPU ──────────────────────────────
                                    InsetPanel {
                                        Layout.fillWidth: true
                                        Layout.preferredHeight: 88
                                        ColumnLayout {
                                            anchors.fill: parent; anchors.margins: 10
                                            spacing: 3
                                            RowLayout {
                                                Layout.fillWidth: true
                                                Text { text: "CPU"; color: root.cDim; font.family: root.fontM; font.pixelSize: 9; font.letterSpacing: 1 }
                                                Item { Layout.fillWidth: true }
                                                Text {
                                                    text: (root.m && root.m.cpuTemp > 0 ? Math.round(root.m.cpuTemp) + "°C · " : "")
                                                          + Math.round(root.m ? root.m.cpuUsage : 0) + "% LOAD"
                                                    color: root.loadColor(root.m ? root.m.cpuUsage : 0)
                                                    font.family: root.fontM; font.pixelSize: 9; font.bold: true
                                                }
                                            }
                                            Text {
                                                text: root.m ? root.m.cpuModel : "—"
                                                color: root.cText
                                                font.family: root.fontM; font.pixelSize: 13; font.bold: true
                                                elide: Text.ElideRight
                                                Layout.fillWidth: true; Layout.minimumWidth: 0
                                            }
                                            Text {
                                                text: ((root.m ? root.m.cpuThreads : 0) || 0) + " THREADS"
                                                      + ((root.m && root.m.cpuMaxGhz > 0) ? " · " + root.m.cpuMaxGhz.toFixed(2) + " GHZ MAX" : "")
                                                color: Qt.rgba(root.cSecondary.r, root.cSecondary.g, root.cSecondary.b, 0.85)
                                                font.family: root.fontM; font.pixelSize: 9
                                                elide: Text.ElideRight
                                                Layout.fillWidth: true; Layout.minimumWidth: 0
                                            }
                                            Components.HudLedBar {
                                                Layout.fillWidth: true
                                                Layout.preferredHeight: 7
                                                segments: 30; segmentGap: 2
                                                glowAlpha: 0.25
                                                value: root.m ? root.m.cpuUsage : 0
                                                litColor: root.loadColor(root.m ? root.m.cpuUsage : 0)
                                            }
                                        }
                                    }

                                    // GPU and BOARD share a row: the row under
                                    // them holds the stat tiles
                                    RowLayout {
                                        Layout.fillWidth: true
                                        Layout.fillHeight: true
                                        spacing: Config.ControlConfig.space2

                                        // ── GPU ──────────────────────────────
                                        InsetPanel {
                                            Layout.fillWidth: true
                                            Layout.fillHeight: true
                                            ColumnLayout {
                                                anchors.fill: parent; anchors.margins: 10
                                                spacing: 3
                                                RowLayout {
                                                    Layout.fillWidth: true
                                                    Text { text: "GPU"; color: root.cDim; font.family: root.fontM; font.pixelSize: 9; font.letterSpacing: 1 }
                                                    Item { Layout.fillWidth: true }
                                                    Text {
                                                        text: ((root.m && root.m.gpuType) ? root.m.gpuType.toUpperCase() : "—")
                                                        color: root.cWarn
                                                        font.family: root.fontM; font.pixelSize: 9; font.bold: true
                                                    }
                                                }
                                                Text {
                                                    text: root.m ? root.m.gpuName : "—"
                                                    color: root.cText
                                                    font.family: root.fontM; font.pixelSize: 13; font.bold: true
                                                    elide: Text.ElideRight
                                                    Layout.fillWidth: true; Layout.minimumWidth: 0
                                                }
                                                Text {
                                                    text: ((root.m && root.m.gpuDriver) ? "DRIVER " + root.m.gpuDriver : "—")
                                                          + ((root.m && root.m.gpuTempC) ? " · " + root.m.gpuTempC + "°C" : "")
                                                    color: Qt.rgba(root.cPrimary.r, root.cPrimary.g, root.cPrimary.b, 0.85)
                                                    font.family: root.fontM; font.pixelSize: 9
                                                    elide: Text.ElideRight
                                                    Layout.fillWidth: true; Layout.minimumWidth: 0
                                                }
                                            }
                                        }

                                        // ── BOARD ────────────────────────────
                                        InsetPanel {
                                            Layout.fillWidth: true
                                            Layout.fillHeight: true
                                            ColumnLayout {
                                                anchors.fill: parent; anchors.margins: 10
                                                spacing: 3
                                                RowLayout {
                                                    Layout.fillWidth: true
                                                    Text { text: "BOARD & UEFI"; color: root.cDim; font.family: root.fontM; font.pixelSize: 9; font.letterSpacing: 1 }
                                                    Item { Layout.fillWidth: true }
                                                    Text {
                                                        text: (root.m && root.m.boardVendor && root.m.boardVendor !== "—") ? root.m.boardVendor.toUpperCase() : "—"
                                                        color: root.cText
                                                        font.family: root.fontM; font.pixelSize: 9; font.bold: true
                                                    }
                                                }
                                                Text {
                                                    text: root.m ? root.m.boardName : "—"
                                                    color: root.cText
                                                    font.family: root.fontM; font.pixelSize: 13; font.bold: true
                                                    elide: Text.ElideRight
                                                    Layout.fillWidth: true; Layout.minimumWidth: 0
                                                }
                                                HudChip {
                                                    visible: root.m && root.m.chipset && root.m.chipset !== "—"
                                                    label: "CHIPSET " + (root.m ? root.m.chipset : "")
                                                    chipColor: root.cSecondary
                                                }
                                            }
                                        }
                                    }
                                }

                                // RAM radial + capacity footer
                                ColumnLayout {
                                    Layout.alignment: Qt.AlignVCenter
                                    spacing: 6

                                    // the cluster's dot ring (HudDotRing):
                                    // 40 dots, Doto numeral core
                                    Components.HudDotRing {
                                        width: 140; height: 140
                                        Layout.alignment: Qt.AlignHCenter
                                        value: root.m ? root.m.memPct : 0
                                        valueText: String(Math.round(root.m ? root.m.memPct : 0))
                                        caption: "RAM · " + (root.m ? root.m.memUsedGiB : 0).toFixed(0) + "G"
                                        accent: root.cSecondary
                                    }
                                    ColumnLayout {
                                        Layout.alignment: Qt.AlignHCenter
                                        spacing: 1
                                        Text {
                                            Layout.alignment: Qt.AlignHCenter
                                            text: (root.m ? root.m.memUsedGiB : 0).toFixed(2) + " GiB USED"
                                            color: root.cSecondary
                                            font.family: root.fontM; font.pixelSize: 10; font.bold: true
                                        }
                                        Text {
                                            Layout.alignment: Qt.AlignHCenter
                                            text: (root.m && root.m.memTotalGiB > 0) ? root.m.memTotalGiB.toFixed(2) + " GiB TOTAL" : "—"
                                            color: root.cDim
                                            font.family: root.fontM; font.pixelSize: 8
                                        }
                                    }
                                }
                            }

                            // ── THE STAT TILES (S9b) — the four live figures of
                            // this card, one row; a blank, never a stale number ──
                            RowLayout {
                                Layout.fillWidth: true
                                spacing: Config.ControlConfig.space2

                            Components.StatTile {
                                Layout.fillWidth: true
                                caption: "CPU"
                                value: root.cpuValue
                                unit: "%"
                                series: root.cpuSeries
                                capacity: root.historyCapacity
                                maximum: 100
                                sampleTime: root.cpuSampleTime
                                now: root.now
                                proof: root.cpuProof
                            }

                            Components.StatTile {
                                Layout.fillWidth: true
                                caption: "RAM"
                                value: root.ramValue
                                unit: "%"
                                series: root.memorySeries
                                capacity: root.historyCapacity
                                maximum: 100
                                sampleTime: root.memorySampleTime
                                now: root.now
                                proof: root.ramProof
                            }

                            Components.StatTile {
                                Layout.fillWidth: true
                                caption: "GPU"
                                value: root.gpuValue
                                unit: "%"
                                series: root.gpuSeries
                                capacity: root.historyCapacity
                                maximum: 100
                                sampleTime: root.gpuSampleTime
                                now: root.now
                                proof: root.gpuProof
                            }

                            Components.StatTile {
                                Layout.fillWidth: true
                                caption: "GPU TEMP"
                                value: root.gpuTempValue
                                unit: "\u00b0C"
                                series: root.noSeries
                                capacity: root.historyCapacity
                                maximum: 100
                                sampleTime: root.gpuSampleTime
                                now: root.now
                                proof: root.gpuTempProof
                            }
                            }
                        }
                    }

                    // ── ACTIVE WALLPAPER ─────────────────────────────────────
                    Components.ActiveWallpaperCard {
                        id: wallpaperCard
                        anchors {
                            left: hwCard.right; leftMargin: Config.ControlConfig.space3
                            top: parent.top; bottom: parent.bottom
                        }
                        width: parent.unit * 4
                        onChangeRequested: root.wallpaperRequested()
                    }

                }

                // ═════════════════════════════════════════════════════════
                // ROW 2 — STORAGE / HEALTH (5) · NETWORK (4) · SESSION / THEME (3)
                // ═════════════════════════════════════════════════════════
                Item {
                    Layout.fillWidth: true
                    Layout.preferredHeight: root.rowH + 30
                    readonly property real unit: (width - 2 * Config.ControlConfig.space3) / 12

                    // ── STORAGE ──────────────────────────────────────────────
                    Rectangle {
                        id: stCard
                        anchors { left: parent.left; top: parent.top }
                        height: (parent.height - Config.ControlConfig.space3) / 2
                        width: parent.unit * 5
                        color: Config.ThemeConfig.colors.surface
                        border.color: root.cBorder; border.width: 1
                        radius: 0
                        clip: true


                        ColumnLayout {
                            anchors.fill: parent; anchors.margins: 12
                            spacing: Config.ControlConfig.space2

                            HudHeader {
                                title: "STORAGE"
                                chipLabel: root.storageRows.length + " VOLUMES"
                                chipColor: root.cPrimary
                            }

                            // Disk rows — plain anchored stack (the unit-row
                            // pattern; a Repeater inside a fillHeight
                            // ColumnLayout pooled its stretch into one dead
                            // gap here at the taller card height).
                            Item {
                                id: stBody
                                Layout.fillWidth: true
                                Layout.fillHeight: true
                                readonly property int n: root.storageShown.length
                                readonly property real rowH2: n > 0 ? Math.max(26, (height - (n - 1) * 6) / n) : 0
                                Repeater {
                                    model: root.storageShown
                                    Item {
                                        width: stBody.width
                                        height: stBody.rowH2
                                        y: index * (stBody.rowH2 + 6)
                                        Column {
                                            anchors { left: parent.left; right: parent.right; verticalCenter: parent.verticalCenter }
                                            spacing: 2
                                            RowLayout {
                                                width: parent.width
                                                spacing: 6
                                                Text {
                                                    text: "/dev/" + modelData.device
                                                    color: root.cText; font.family: root.fontM; font.pixelSize: 10; font.bold: true
                                                }
                                                Text {
                                                    text: modelData.mount === "/" ? "(/)" : "(" + modelData.mount + ")"
                                                    color: root.cDim; font.family: root.fontM; font.pixelSize: 8
                                                }
                                                Text {
                                                    text: modelData.usedGB.toFixed(1) + " GiB / " + modelData.totalGB.toFixed(1) + " GiB"
                                                    color: root.cDim; font.family: root.fontM; font.pixelSize: 9
                                                    elide: Text.ElideRight
                                                    Layout.fillWidth: true; Layout.minimumWidth: 0
                                                    horizontalAlignment: Text.AlignRight
                                                }
                                            }
                                            Components.HudLedBar {
                                                width: parent.width
                                                height: 7
                                                segments: 44; segmentGap: 2
                                                value: Math.min(modelData.pct, 100)
                                                litColor: root.diskColor(modelData.pct)
                                            }
                                            RowLayout {
                                                width: parent.width
                                                Text {
                                                    text: "FS: " + (modelData.fstype ? modelData.fstype.toUpperCase() : "—")
                                                    color: root.cDim; font.family: root.fontM; font.pixelSize: 8
                                                }
                                                Item { Layout.fillWidth: true }
                                                Text {
                                                    text: Math.round(modelData.pct) + "% USED"
                                                    color: root.diskColor(modelData.pct); font.family: root.fontM; font.pixelSize: 8; font.bold: true
                                                }
                                            }
                                        }
                                    }
                                }
                            }
                        }
                    }

                    // ── NETWORK ──────────────────────────────────────────────
                    Rectangle {
                        id: netCard
                        anchors {
                            left: stCard.right; leftMargin: Config.ControlConfig.space3
                            top: parent.top; bottom: parent.bottom
                        }
                        width: parent.unit * 4
                        color: Config.ThemeConfig.colors.surface
                        border.color: root.cBorder; border.width: 1
                        radius: 0
                        clip: true


                        ColumnLayout {
                            anchors.fill: parent; anchors.margins: 14
                            spacing: Config.ControlConfig.space2

                            HudHeader {
                                title: "NETWORK"
                                chipLabel: {
                                    if (!root.net) return "OFFLINE"
                                    var st = root.net.connectionStatus
                                    return (st && st.connected) ? ((st.type === "wifi" ? "WLAN" : "ETH") + " LINK") : "OFFLINE"
                                }
                                chipColor: (root.net && root.net.connectionStatus && root.net.connectionStatus.connected) ? root.cSuccess : root.cErr
                                chipPulse: root.networkBusy
                            }

                            ColumnLayout {
                                Layout.fillWidth: true
                                Layout.fillHeight: true
                                spacing: Config.ControlConfig.space2

                                // LOCAL IP
                                InsetPanel {
                                    Layout.fillWidth: true
                                    Layout.preferredHeight: 56
                                    RowLayout {
                                        anchors.fill: parent; anchors.margins: 10
                                        ColumnLayout {
                                            spacing: 1
                                            Text { text: "LOCAL IP" + ((root.net && root.net.iface) ? " (" + root.net.iface.toUpperCase() + ")" : ""); color: root.cDim; font.family: root.fontM; font.pixelSize: 8; font.letterSpacing: 1 }
                                            Text {
                                                // connectionStatus.ip is maintained on
                                                // attach + every change by the service's
                                                // link probe (route src / nmcli);
                                                // .ipAddress is the popup-diagnostics
                                                // string (only filled while the network
                                                // popup probes).
                                                text: (root.net && (root.net.connectionStatus.ip || root.net.ipAddress)) || "—"
                                                color: root.cSecondary; font.family: root.fontM; font.pixelSize: 13; font.bold: true
                                            }
                                        }
                                        Item { Layout.fillWidth: true }
                                    }
                                }

                                // SSID + signal
                                InsetPanel {
                                    Layout.fillWidth: true
                                    Layout.preferredHeight: 56
                                    RowLayout {
                                        anchors.fill: parent; anchors.margins: 10
                                        spacing: Config.ControlConfig.space2
                                        ColumnLayout {
                                            Layout.fillWidth: true
                                            Layout.minimumWidth: 0
                                            spacing: 1
                                            Text {
                                                text: (root.net && root.net.connectionType === "wifi") ? "SSID ACCESS POINT" : "LINK"
                                                color: root.cDim; font.family: root.fontM; font.pixelSize: 8; font.letterSpacing: 1
                                            }
                                            Text {
                                                text: (root.net && root.net.ssid) || "—"
                                                color: root.cText; font.family: root.fontM; font.pixelSize: 11; font.bold: true
                                                elide: Text.ElideRight
                                                Layout.fillWidth: true; Layout.minimumWidth: 0
                                            }
                                        }
                                        HudChip {
                                            visible: (root.net ? root.net.signalStrength : 0) > 0
                                            label: (root.net ? root.net.signalStrength : 0) + "%"
                                            chipColor: root.cPrimary
                                        }
                                    }
                                }

                                // GEO / gateway
                                InsetPanel {
                                    Layout.fillWidth: true
                                    Layout.preferredHeight: 56
                                    RowLayout {
                                        anchors.fill: parent; anchors.margins: 10
                                        spacing: Config.ControlConfig.space2
                                        ColumnLayout {
                                            Layout.fillWidth: true
                                            Layout.minimumWidth: 0
                                            spacing: 1
                                            Text { text: "GEO / GATEWAY"; color: root.cDim; font.family: root.fontM; font.pixelSize: 8; font.letterSpacing: 1 }
                                            Text {
                                                text: (root.m && root.m.geoCity)
                                                      ? root.m.geoCity + (root.m.geoCountry ? ", " + root.m.geoCountry : "")
                                                      : "—"
                                                color: root.cText; font.family: root.fontM; font.pixelSize: 11; font.bold: true
                                                elide: Text.ElideRight
                                                Layout.fillWidth: true; Layout.minimumWidth: 0
                                            }
                                        }
                                        Text {
                                            text: ((root.net && root.net.lossPct >= 0) ? root.net.lossPct.toFixed(0) + "% LOSS" : "")
                                            color: root.cSuccess; font.family: root.fontM; font.pixelSize: 9; font.bold: true
                                        }
                                    }
                                }

                                // Slack pools here — the three spec rows keep
                                // mockup height and the footer pins to the
                                // card bottom instead of the rows stretching.
                                Item { Layout.fillHeight: true }
                            }

                            // Live throughput footer (dashboard lease keeps the
                            // traffic sampler running while the window is open)
                            Rectangle { Layout.fillWidth: true; height: 1; color: root.cBorder }
                            RowLayout {
                                Layout.fillWidth: true
                                spacing: Config.ControlConfig.space4
                                ColumnLayout {
                                    spacing: 0
                                    Text { text: "↓ RX DOWN"; color: root.cDim; font.family: root.fontM; font.pixelSize: 8 }
                                    Text {
                                        text: root.net ? root.fmtRate(root.net.trafficRxKB) : "—"
                                        color: root.cPrimary; font.family: root.fontM; font.pixelSize: 10; font.bold: true
                                    }
                                }
                                ColumnLayout {
                                    spacing: 0
                                    Text { text: "↑ TX UP"; color: root.cDim; font.family: root.fontM; font.pixelSize: 8 }
                                    Text {
                                        text: root.net ? root.fmtRate(root.net.trafficTxKB) : "—"
                                        color: root.cSecondary; font.family: root.fontM; font.pixelSize: 10; font.bold: true
                                    }
                                }
                                Item { Layout.fillWidth: true }
                                Text {
                                    text: (root.net && root.net.rxTotalMB > 0)
                                          ? "Σ " + Math.round(root.net.rxTotalMB) + " / " + Math.round(root.net.txTotalMB) + " MB"
                                          : ""
                                    color: root.cDim; font.family: root.fontM; font.pixelSize: 8
                                }
                            }
                        }
                    }

                    // ── HEALTH ───────────────────────────────────────────────
                    Rectangle {
                        id: healthCard
                        anchors {
                            left: parent.left; top: stCard.bottom; topMargin: Config.ControlConfig.space3
                            bottom: parent.bottom
                        }
                        width: parent.unit * 5
                        color: Config.ThemeConfig.colors.surface
                        border.color: root.cBorder; border.width: 1
                        radius: 0
                        clip: true


                        ColumnLayout {
                            anchors.fill: parent; anchors.margins: 14
                            spacing: Config.ControlConfig.space2

                            HudHeader {
                                title: "HEALTH"
                                chipLabel: {
                                    var t = root.m ? root.m.gpuTempC : 0
                                    return (!t || t < 60) ? "NOMINAL" : (t < 80 ? "WARM" : "HOT")
                                }
                                chipColor: root.tempColor(root.m ? root.m.gpuTempC : 0)
                            }

                            // GPU TEMPERATURE
                                ColumnLayout {
                                    Layout.fillWidth: true
                                    Layout.fillHeight: true
                                    spacing: 2
                                Item { Layout.fillHeight: true }   // vertical centering within the band
                                RowLayout {
                                    Layout.fillWidth: true
                                    Text { text: "GPU TEMPERATURE"; color: root.cDim; font.family: root.fontM; font.pixelSize: 9; font.letterSpacing: 1 }
                                    Item { Layout.fillWidth: true }
                                    Text {
                                        text: (root.m && root.m.gpuTempC) ? root.m.gpuTempC + "°C / 85°C" : "—"
                                        color: root.tempColor(root.m ? root.m.gpuTempC : 0)
                                        font.family: root.fontM; font.pixelSize: 10; font.bold: true
                                    }
                                }
                                Components.HudLedBar {
                                    Layout.fillWidth: true
                                    Layout.preferredHeight: 7
                                    segments: 44; segmentGap: 2
                                    glowAlpha: 0.25
                                    value: Math.min((root.m ? root.m.gpuTempC : 0) / 85 * 100, 100)
                                    litColor: root.tempColor(root.m ? root.m.gpuTempC : 0)
                                }
                                Item { Layout.fillHeight: true }
                            }

                            // GPU BOARD POWER
                                ColumnLayout {
                                    Layout.fillWidth: true
                                    Layout.fillHeight: true
                                    spacing: 2
                                RowLayout {
                                    Layout.fillWidth: true
                                    Text { text: "GPU BOARD POWER"; color: root.cDim; font.family: root.fontM; font.pixelSize: 9; font.letterSpacing: 1 }
                                    Item { Layout.fillWidth: true }
                                    Text {
                                        text: (root.m && root.m.gpuPowerW > 0) ? root.m.gpuPowerW.toFixed(1) + " W / 450 W" : "—"
                                        color: root.cSecondary
                                        font.family: root.fontM; font.pixelSize: 10; font.bold: true
                                    }
                                }
                                Components.HudLedBar {
                                    Layout.fillWidth: true
                                    Layout.preferredHeight: 7
                                    segments: 44; segmentGap: 2
                                    glowAlpha: 0.25
                                    value: Math.min((root.m ? root.m.gpuPowerW : 0) / 450 * 100, 100)
                                    litColor: root.cSecondary
                                }
                            }

                            // GPU UTILIZATION
                                ColumnLayout {
                                    Layout.fillWidth: true
                                    Layout.fillHeight: true
                                    spacing: 2
                                Item { Layout.fillHeight: true }
                                RowLayout {
                                    Layout.fillWidth: true
                                    Text { text: "GPU UTILIZATION"; color: root.cDim; font.family: root.fontM; font.pixelSize: 9; font.letterSpacing: 1 }
                                    Item { Layout.fillWidth: true }
                                    Text {
                                        text: (root.m ? root.m.gpuUsagePct : 0) + "%"
                                        color: root.cAccent2
                                        font.family: root.fontM; font.pixelSize: 10; font.bold: true
                                    }
                                }
                                Components.HudLedBar {
                                    Layout.fillWidth: true
                                    Layout.preferredHeight: 7
                                    segments: 44; segmentGap: 2
                                    glowAlpha: 0.25
                                    value: Math.min((root.m ? root.m.gpuUsagePct : 0), 100)
                                    litColor: root.cAccent2
                                }
                                Item { Layout.fillHeight: true }
                            }

                            // Sensor footer (mockup fan/AIO row — cpu temp and
                            // fan duty are the hwmon feeds we actually have)
                            Rectangle { Layout.fillWidth: true; height: 1; color: root.cBorder }
                            RowLayout {
                                Layout.fillWidth: true
                                Text {
                                    text: "CPU " + ((root.m && root.m.cpuTemp > 0) ? Math.round(root.m.cpuTemp) + "°C" : "—")
                                          + " · FAN " + Math.round(root.m ? root.m.gpuFanPct : 0) + "%"
                                    color: root.cDim; font.family: root.fontM; font.pixelSize: 8
                                }
                                Item { Layout.fillWidth: true }
                                Text {
                                    visible: root.m && root.m.coolantTemp > 0
                                    text: "COOLANT " + Math.round(root.m ? root.m.coolantTemp : 0) + "°C"
                                    color: root.cSuccess; font.family: root.fontM; font.pixelSize: 8; font.bold: true
                                }
                            }
                        }
                    }

                    // ── SESSION — stacked over ACTIVE THEME ───────────────
                    Rectangle {
                        id: sessCard
                        anchors { right: parent.right; top: parent.top }
                        height: (parent.height - Config.ControlConfig.space3) / 2
                        width: parent.unit * 3
                        color: Config.ThemeConfig.colors.surface
                        border.color: root.cBorder; border.width: 1
                        radius: 0
                        clip: true


                        ColumnLayout {
                            anchors.fill: parent; anchors.margins: 14
                            spacing: Config.ControlConfig.space2

                            HudHeader {
                                title: "SESSION"
                                chipLabel: "HYPRLAND"
                                chipColor: root.cPrimary
                            }

                            // Hero uptime counter (mockup: unboxed centrepiece)
                            Item {
                                Layout.fillWidth: true
                                Layout.fillHeight: true
                                ColumnLayout {
                                    anchors.centerIn: parent
                                    spacing: 2
                                    Text {
                                        Layout.alignment: Qt.AlignHCenter
                                        text: "SYSTEM UPTIME"
                                        color: root.cDim
                                        font.family: root.fontM; font.pixelSize: 8; font.letterSpacing: 2; font.bold: true
                                    }
                                    Text {
                                        Layout.alignment: Qt.AlignHCenter
                                        text: root.m ? root.m.uptimeStr : "—"
                                        color: root.cText
                                        font.family: root.fontM; font.bold: true

                                        font.pixelSize: 26
                                    }
                                }
                            }

                            // Age + installation tiles
                            RowLayout {
                                Layout.fillWidth: true
                                spacing: Config.ControlConfig.space2
                                InsetPanel {
                                    Layout.fillWidth: true
                                    Layout.preferredHeight: 44
                                    ColumnLayout {
                                        anchors.centerIn: parent; spacing: 1
                                        Text { text: "OS AGE"; color: root.cDim; font.family: root.fontM; font.pixelSize: 8; font.letterSpacing: 1; Layout.alignment: Qt.AlignHCenter }
                                        Text { text: ((root.m ? root.m.osAgeDays : 0) || 0) + "d"; color: root.cText; font.family: root.fontM; font.pixelSize: 18; font.bold: true; Layout.alignment: Qt.AlignHCenter }
                                    }
                                }
                                InsetPanel {
                                    Layout.fillWidth: true
                                    Layout.preferredHeight: 44
                                    ColumnLayout {
                                        anchors.centerIn: parent; spacing: 1
                                        Text { text: "INSTALLED"; color: root.cDim; font.family: root.fontM; font.pixelSize: 8; font.letterSpacing: 1; Layout.alignment: Qt.AlignHCenter }
                                        Text { text: (root.m && root.m.installDate) || "—"; color: root.cText; font.family: root.fontM; font.pixelSize: 12; font.bold: true; Layout.alignment: Qt.AlignHCenter }
                                    }
                                }
                            }

                            // Nix generation footer
                            Rectangle { Layout.fillWidth: true; height: 1; color: root.cBorder }
                            RowLayout {
                                Layout.fillWidth: true
                                Text { text: "NIX GENERATION"; color: root.cDim; font.family: root.fontM; font.pixelSize: 8; font.letterSpacing: 1 }
                                Item { Layout.fillWidth: true }
                                HudChip {
                                    visible: root.nixGen !== ""
                                    label: "GEN #" + root.nixGen + " (ACTIVE)"
                                    chipColor: root.cSecondary
                                }
                            }
                        }
                    }

                    // ── ACTIVE THEME — stacked under SESSION ──────────────
                    Rectangle {
                        anchors {
                            right: parent.right; top: sessCard.bottom; topMargin: Config.ControlConfig.space3
                            bottom: parent.bottom
                        }
                        width: parent.unit * 3
                        color: Config.ThemeConfig.colors.surface
                        border.color: root.cBorder; border.width: 1
                        radius: 0
                        clip: true

                        ColumnLayout {
                            anchors.fill: parent; anchors.margins: 12
                            spacing: 4

                            HudHeader {
                                title: "ACTIVE THEME"
                                chipLabel: (root.themeMeta.source || "preset").toUpperCase()
                                chipColor: root.cSecondary
                            }

                            Text {
                                text: root.themeMeta.name || "—"
                                color: root.cText
                                font.family: root.fontM; font.pixelSize: 14; font.bold: true
                                elide: Text.ElideRight
                                Layout.fillWidth: true; Layout.minimumWidth: 0
                            }

                            Item { Layout.fillHeight: true }

                            // live palette — 2×4 swatch grid straight from the SSOT
                            Grid {
                                columns: 4
                                columnSpacing: 6; rowSpacing: 6
                                Layout.fillWidth: true
                                Repeater {
                                    model: [
                                        { k: "PRI",  c: root.themeColors.primary },
                                        { k: "SEC",  c: root.themeColors.secondary },
                                        { k: "ACC",  c: root.themeColors.accent },
                                        { k: "OK",   c: root.themeColors.success },
                                        { k: "WARN", c: root.themeColors.warning },
                                        { k: "ERR",  c: root.themeColors.error },
                                        { k: "TXT",  c: root.themeColors.text },
                                        { k: "BG",   c: root.themeColors.background }
                                    ]
                                    delegate: Column {
                                        spacing: 2
                                        Rectangle {
                                            width: 44; height: 20
                                            color: modelData.c
                                            border.color: root.cOutline; border.width: 1
                                        }
                                        Text {
                                            text: modelData.k
                                            color: root.cDim; font.family: root.fontM
                                            font.pixelSize: 7; font.letterSpacing: 1; font.bold: true
                                        }
                                    }
                                }
                            }

                            Item { Layout.fillHeight: true }

                            Rectangle { Layout.fillWidth: true; height: 1; color: root.cBorder }
                            RowLayout {
                                Layout.fillWidth: true
                                HudChip {
                                    label: root.themeMeta.matugenEnabled ? "MATUGEN ON" : "MATUGEN OFF"
                                    chipColor: root.themeMeta.matugenEnabled ? root.cSuccess : root.cDim
                                }
                                Item { Layout.fillWidth: true }
                                HudChip {
                                    visible: root.themeMeta.oledClamp !== false
                                    label: "OLED CLAMP"
                                    chipColor: root.cPrimary
                                }
                            }
                        }
                    }
                }

                // ═════════════════════════════════════════════════════════
                // SHELF — SOFTWARE & OS (full width)
                // ═════════════════════════════════════════════════════════
                Rectangle {
                    Layout.fillWidth: true
                    Layout.preferredHeight: root.softwareStripH
                    color: Config.ThemeConfig.colors.surface
                    border.color: root.cBorder; border.width: 1
                    radius: 0
                    clip: true


                    ColumnLayout {
                        anchors.fill: parent; anchors.margins: 10
                        spacing: Config.ControlConfig.space2

                        HudHeader {
                            title: "SOFTWARE & OS"
                            chipLabel: (root.m && root.m.osCodename) ? root.m.osCodename.toUpperCase() : ""
                            chipColor: root.cPrimary
                        }

                        RowLayout {
                            Layout.fillWidth: true
                            Layout.fillHeight: true
                            spacing: Config.ControlConfig.space2

                            InsetPanel {
                                Layout.fillWidth: true
                                Layout.fillHeight: true
                                Layout.minimumWidth: 0
                                ColumnLayout {
                                    anchors.fill: parent; anchors.margins: 8
                                    spacing: 1
                                    Text { text: "OPERATING SYSTEM"; color: root.cDim; font.family: root.fontM; font.pixelSize: 8; font.letterSpacing: 1 }
                                    Text {
                                        text: ((root.m && root.m.osName) || "—") + ((root.m && root.m.osVersion) ? " " + root.m.osVersion : "")
                                        color: root.cPrimary; font.family: root.fontM; font.pixelSize: 13; font.bold: true
                                        elide: Text.ElideRight; Layout.fillWidth: true; Layout.minimumWidth: 0
                                    }
                                    Text {
                                        text: (root.m && root.m.arch) ? "ARCH: " + root.m.arch : ""
                                        color: root.cDim; font.family: root.fontM; font.pixelSize: 9
                                        elide: Text.ElideRight; Layout.fillWidth: true; Layout.minimumWidth: 0
                                    }
                                }
                            }
                            InsetPanel {
                                Layout.fillWidth: true
                                Layout.fillHeight: true
                                Layout.minimumWidth: 0
                                ColumnLayout {
                                    anchors.fill: parent; anchors.margins: 8
                                    spacing: 1
                                    Text { text: "KERNEL"; color: root.cDim; font.family: root.fontM; font.pixelSize: 8; font.letterSpacing: 1 }
                                    Text {
                                        text: ((root.m && root.m.kernelName) || "—") + " " + ((root.m && root.m.kernelRelease) || "")
                                        color: root.cText; font.family: root.fontM; font.pixelSize: 13; font.bold: true
                                        elide: Text.ElideRight; Layout.fillWidth: true; Layout.minimumWidth: 0
                                    }
                                    Text { text: (root.m && root.m.arch) ? "TYPE: " + root.m.arch : ""; color: root.cDim; font.family: root.fontM; font.pixelSize: 9 }
                                }
                            }
                            InsetPanel {
                                Layout.fillWidth: true
                                Layout.fillHeight: true
                                Layout.minimumWidth: 0
                                ColumnLayout {
                                    anchors.fill: parent; anchors.margins: 8
                                    spacing: 1
                                    Text { text: "MANAGED PACKAGES"; color: root.cDim; font.family: root.fontM; font.pixelSize: 8; font.letterSpacing: 1 }
                                    Text {
                                        text: root.fmtNum(root.m ? root.m.pkgAll : 0) + " Total"
                                        color: root.cSuccess; font.family: root.fontM; font.pixelSize: 13; font.bold: true
                                    }
                                    Text {
                                        text: ((root.m ? root.m.pkgSystem : 0) || 0) + " sys · " + ((root.m ? root.m.pkgUser : 0) || 0) + " user"
                                        color: root.cDim; font.family: root.fontM; font.pixelSize: 9
                                    }
                                }
                            }
                            InsetPanel {
                                Layout.fillWidth: true
                                Layout.fillHeight: true
                                Layout.minimumWidth: 0
                                ColumnLayout {
                                    anchors.fill: parent; anchors.margins: 8
                                    spacing: 1
                                    Text { text: "SHELL & COMPOSITOR"; color: root.cDim; font.family: root.fontM; font.pixelSize: 8; font.letterSpacing: 1 }
                                    Text {
                                        text: (root.m && root.m.shellName) || "—"
                                        color: root.cAccent2; font.family: root.fontM; font.pixelSize: 13; font.bold: true
                                    }
                                    Text { text: "Quickshell"; color: root.cDim; font.family: root.fontM; font.pixelSize: 9 }
                                }
                            }
                        }

                    }
                }

            }
        }

        // ── TICKER (mockup footer strip: daemon state left, distro right) ───
        Item {
            Layout.fillWidth: true
            Layout.preferredHeight: 18
            Row {
                anchors { left: parent.left; verticalCenter: parent.verticalCenter }
                spacing: 8
                Rectangle {
                    width: 6; height: 6; radius: 3; color: root.cSuccess
                    anchors.verticalCenter: parent.verticalCenter
                }
                Text {
                    text: "DAEMON ONLINE"
                    color: root.cPrimary; font.family: root.fontM; font.pixelSize: 9; font.bold: true; font.letterSpacing: 1
                    anchors.verticalCenter: parent.verticalCenter
                }
                Text { text: "|"; color: root.cBorder; font.family: root.fontM; font.pixelSize: 9; anchors.verticalCenter: parent.verticalCenter }
                Text {
                    text: "IPC: HYPRLAND SOCKET2"
                    color: root.cDim; font.family: root.fontM; font.pixelSize: 8; font.letterSpacing: 1
                    anchors.verticalCenter: parent.verticalCenter
                }
            }
            Text {
                anchors { right: parent.right; verticalCenter: parent.verticalCenter }
                text: (root.m && root.m.osName)
                      ? ((root.m.osName + (root.m.osVersion ? " " + root.m.osVersion : "")).toUpperCase()
                         + ((root.m && root.m.arch) ? "  ·  " + root.m.arch.toUpperCase() : ""))
                      : ""
                color: root.cDim; font.family: root.fontM; font.pixelSize: 8; font.letterSpacing: 1
            }
        }
    }
}
