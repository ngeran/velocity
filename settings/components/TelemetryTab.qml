// =============================================================================
// TelemetryTab.qml — tab 1: TELEMETRY + LCD (the instrument cluster)
// =============================================================================
// Split out of SystemInfoTab on 2026-11-03 (user call: "the SYS INFO pane has
// the Dashboard and the Telemetry + LCD — split them"): the former CORE ›
// SYSTEM cluster had been dissolved into the bottom of the dashboard scroll;
// it is now a first-class heavy tab again. What moved 1:1:
//   • the CoreSystemPane cluster — since S14 (2026-12-24) a column of hairline
//     groups: the 50-segment load band, GPU | CPU + MEMORY, the LCD band, the
//     precision quarters, the footer
//   • the coreVisible telemetry grant (below — still the ONLY switch for
//     MetricsService's dmonLoop, history rings and per-core rows)
// The dashboard keeps its cards and its own 45s metrics lease; this tab holds
// its own lease while shown (the two kicks are additive — Lease.acquire
// extends whichever end is later), so either tab feeds independently.
//
// COMPOSITION (Q10, S14): fixed and scroll-free at the normal card size. The
// pane keeps its natural height — nothing here stretches or squeezes it. The
// page is a Flickable that only scrolls where the card is too short for that
// height: at the 880x560 floor the hero stacks and the precision quarters
// fall into two rows (scroll, don't squeeze; draft §3.3). The backdrop grid
// is gone (draft §5).
//
// GRANT LIFECYCLE: onLoaded flips coreVisible on; the loader binding flips it
// off on window-hide AND when the tab item itself is no longer visible (S14:
// `active` also requires `root.visible` — the slot fades to invisible when
// another tab is chosen), and Component.onDestruction covers the destroy path
// (the host idle-unload) — a plain Loader-destruction emits no activeChanged,
// which is exactly how the old embedded copy could have leaked the grant past
// a tab switch.
//
// Deep links: openCore system|lcd land HERE (SettingsWindowShell.openCoreTab);
// openCore events still remaps to the Logs tab's EVENTS view. The search
// palette entry moved with it ("telemetry:cluster" → tab "telemetry").
//
// PUBLIC API:
//   property real scrollProgress   0..1 through the page's scrollable span; 0
//                                   while the page fits (the masthead's read
//                                   marker rides it, like SYS INFO's)
// =============================================================================

import QtQuick
import QtQuick.Layouts
import "." as Components
import "../config" as Config
import "../services" as Services

Item {
    id: root

    // ── window edge + bar bridge (null until the bar shell attaches) ──────
    readonly property bool shown: Config.SharedState.dashboardVisible
    readonly property var m: Services.HostBridge.metrics

    // ── scroll position (the masthead's read marker rides it) ──────────────
    // Stored, and moved only by the page's offset: content that changes
    // height (metrics arriving, the loader unloading) changes the span, not
    // where the page is read, so it must never reach the masthead as a scroll.
    property real scrollProgress: 0

    function _readProgress() {
        var span = page.contentHeight - page.height
        if (span <= 1)
            return 0
        return Math.max(0, Math.min(1, page.contentY / span))
    }

    // =========================================================================
    // METRICS KICK — lease while shown (same edges as SystemInfoTab: the
    // reliable signals are the WINDOW shown state and tab re-entry, never
    // `visible` alone — the blank-dashboard incident).
    // =========================================================================
    Component.onCompleted: if (shown) root._kickMetrics()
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

    // The cluster is wanted while the window is shown, the bar bridge is up
    // AND the tab item itself is visible. Read through a function, not a bare
    // binding: while an item is still being created its own `visible` reads
    // as undefined, and a binding built on it would try to assign undefined
    // to the Loader's bool.
    function _clusterWanted() {
        return root.shown && root.m !== null && root.visible
    }

    // =========================================================================
    // CONTENT — the cluster, at its natural height, on the page inset (draft
    // §3.3: 24 px left, 8 px right; the tab manages its own padding, its
    // registry inset is 0). Scrollable only where it overflows.
    // =========================================================================
    Flickable {
        id: page
        anchors {
            fill: parent
            leftMargin: Config.Tokens.spacingXl
            rightMargin: Config.Tokens.spacingSm
            topMargin: Config.Tokens.spacingMd
            bottomMargin: Config.Tokens.spacingSm
        }
        clip: true
        contentWidth: width
        contentHeight: pageCol.height
        flickableDirection: Flickable.VerticalFlick
        boundsBehavior: Flickable.StopAtBounds
        onContentYChanged: root.scrollProgress = root._readProgress()

        ColumnLayout {
            id: pageCol
            width: page.width
            spacing: Config.Tokens.spacingSm

            // The grant is the load-bearing part: coreVisible is the
            // ONLY switch for MetricsService's dmonLoop (nvidia-smi
            // dmon), history rings and per-core rows — the 45s lease
            // either tab keeps does NOT flip it. Gating on the metrics
            // identity makes the grant self-heal a bridge re-attach
            // (new object → reload → re-grant); Component.onDestruction
            // on the tab root releases it on every unload path. The
            // `root.visible` term unloads the cluster — and releases the
            // grant — as soon as the tab item stops being visible, not
            // only once the whole window hides (S14).
            Loader {
                id: clusterLoader
                Layout.fillWidth: true
                active: root._clusterWanted()
                sourceComponent: Components.CoreSystemPane { }
                onLoaded: if (root.m) root.m.coreVisible = true
                onActiveChanged: if (!active && root.m) root.m.coreVisible = false
            }
        }
    }

    Component.onDestruction: if (root.m) root.m.coreVisible = false
}
