// =============================================================================
// ControlTab.qml — the CONTROL page (04): one content pane, no rail of its own
// =============================================================================
//
// Owns `activeSection` (network | bluetooth | audio | display | plugins) and
// publishes it to Config.SharedState.controlSection, so services can
// section-gate their polls (NetworkService's wifi scans only run on the
// network section). Section content swaps inside TerminalBody.
//
// WHERE THE SECTIONS ARE SWITCHED (Q8 — one numbered tree; the page no
// longer carries a section rail of its own):
//   labeled index    the CONTROL sub-rows (SidebarNav, 04.1 … 04.5). A click
//                    there emits subSelected and SettingsWindowShell runs it
//                    through openControlTab(section) — the path the search
//                    palette and the openControl* deep links already take —
//                    which writes activeSection from outside.
//   compact screens  the index is a 64 px numeral rail, so a segment row at
//                    the top of this page does the switch instead: one
//                    ControlSeg per ControlConfig.sections entry.
//
// A section change nudges that section's service once (onActiveSectionChanged
// below); the views themselves live in TerminalBody, each loaded at its first
// show. The page manages its own padding — the registry's page inset is 0.
// =============================================================================

import QtQuick
import QtQuick.Layouts
import "../config" as Config
import "../services" as Services

Item {
    id: root
    property string activeSection: "network"
    property var dash: null   // the SettingsWindowShell root — cross-tab jump links (H3)

    onActiveSectionChanged: {
        // Publish the active section so services can section-gate their polls
        // (NetworkControlService's wifi scans only run on the network section).
        Config.SharedState.controlSection = activeSection
        // Nudge the active section's service to refresh (no-ops until phases 3-5).
        if (activeSection === "network")   Services.HostBridge.network.refreshStatus()
        else if (activeSection === "audio") {}   // audio state arrives as PipeWire events
        else if (activeSection === "display") Services.MonitorService.refresh()
    }

    // The section INITIAL value ("network") is set at construction — no change
    // signal fires — so publish it here too, or the section-gated wifi polls
    // never start when the Control tab opens straight to the default section.
    // (The control:* search entries are seeded once in SettingsWindowShell's
    // _seedSearchCatalog — with O1's lazy tabs the index must be whole before
    // this tab is ever visited.)
    Component.onCompleted: {
        Config.SharedState.controlSection = root.activeSection
    }

    Rectangle {
        id: baseBg
        anchors.fill: parent
        color: Config.ThemeConfig.colors.background
    }

    ColumnLayout {
        anchors.fill: parent
        anchors.margins: Config.Tokens.spacingLg
        spacing: Config.Tokens.spacingSm

        // --- COMPACT: the in-page section row (the rail cannot show sub-rows)
        // Labeled widths do NOT get it: there the index carries the sections.
        RowLayout {
            id: sectionRow
            visible: Config.UIScale.compact
            Layout.fillWidth: true
            spacing: Config.Tokens.spacingXs

            Repeater {
                model: Config.ControlConfig.sections

                delegate: ControlSeg {
                    readonly property string sectionKey: modelData.key
                    text: modelData.label
                    active: root.activeSection === sectionKey
                    onChosen: root.activeSection = sectionKey
                    Layout.alignment: Qt.AlignVCenter
                }
            }
            Item { Layout.fillWidth: true }
        }

        TerminalBody {
            Layout.fillWidth: true
            Layout.fillHeight: true
            activeSection: root.activeSection
            dash: root.dash
        }
    }
}
