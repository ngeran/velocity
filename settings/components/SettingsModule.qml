// =============================================================================
// SettingsModule.qml — SETTINGS page (06): one content pane, no rail of its own
// =============================================================================
// Same architecture as the CONTROL page (ControlTab.qml): one pane swaps a
// fixed sub-pane per key. Since S18a (Q8) the sections are switched in the
// numbered index, not in a rail of this page's own — see WHERE THE SECTIONS
// ARE SWITCHED at the end of this header. The
// dense DESKTOP pane scrolls internally via ScrollColumn — it can
// hold more rows than the smallest viewport (the 880 px card floor) can fit;
// unclipped they used to paint outside the settings window. Extracted from
// SettingsWindowShell's inline ~730-line
// Flickable block; every write path is byte-identical:
//   APPEARANCE — animation speed   (SettingsConfigService + saveSettings; the
//                corner-radius control left the UI in S18b, Q6)
//   DESKTOP    — Hyprland blur/shadows/gaps/borders/opacity (HyprSettingsService)
//   + RESET TO DEFAULTS (resetToDefaults) and the "✓ APPLIED" toast (justSaved)
// (The BAR pane hosts the bar tree's BarSettingsBody since P4.9 — the same
// body that used to sit in the Control Center's BAR page, file://-loaded
// across the import split (BarSettingsPane) — its one host now. NOTIFICATIONS / KEYBINDS / ABOUT panes
// joined in P4.9 too. The IDLE & LOCK pane was
// removed in P3.9 — hypridle is omni-nix-owned (D9), its config is a read-only
// HM symlink and the runtime template writer was already inert.)
//
// S18b (settings redesign): SettingRow gained a leader (the datasheet row
// idiom, InfoStatRow); the DESKTOP poll and the ABOUT probes run only while
// their pane is on screen and the window is up; the panes ride the type
// tokens and the Square Rule; the corner-radius control left APPEARANCE.
//
// WHERE THE SECTIONS ARE SWITCHED (Q8 — one numbered tree, as on CONTROL):
//   labeled index    the SETTINGS sub-rows (SidebarNav, 06.1 … 06.6). A click
//                    there emits subSelected and SettingsWindowShell runs it
//                    through openSettingsSection(section) — the path the search
//                    palette (_navigate) and the H3 jump links already take —
//                    which writes `active` from outside.
//   compact screens  the index is a 64 px numeral rail, so a segment row at
//                    the top of this page does the switch instead: one
//                    ControlSeg per SETTINGS_SECTIONS entry.
// =============================================================================

import QtQuick
import QtQuick.Layouts
import QtQuick.Controls
import "../config" as Config
import "../services" as Services
import "../lib/nav-registry.mjs" as NavRegistry

Item {
    id: root

    onActiveChanged: {
        // Publish the sub-page: the index marks the current 06.x leaf and the
        // masthead names it.
        Config.SharedState.settingsSection = active
    }

    property string active: "appearance"

    // The sub-page's INITIAL value ("appearance") is set at construction — no
    // change signal fires — so publish it here too, or the index shows no
    // current leaf the first time the tab opens on the default section.
    Component.onCompleted: {
        Config.SharedState.settingsSection = root.active
        Services.HyprSettingsService.watching = root.desktopOnScreen
    }

    // S18b — the DESKTOP pane follows Hyprland instead of trusting the store,
    // so it polls only while that pane is ON SCREEN: the active section, this
    // page shown and the window up. The section alone is not enough — `active`
    // survives a tab switch and an IPC section switch while the window is
    // hidden, and the poll kept running unseen. The service's timer is
    // triggeredOnStart, so every rise here reads Hyprland once.
    // A tab switch hides the slot Loader and leaves this page's own `visible`
    // alone (true for the page's whole life), so "on screen" is a walk: every
    // ancestor's `visible`, each read a binding dependency (the
    // DisplayControlView convention).
    function renderedOnScreen() {
        for (var p = root; p !== null; p = p.parent)
            if (!p.visible) return false
        return true
    }

    readonly property bool desktopOnScreen:
        active === "desktop" && renderedOnScreen() && Config.SharedState.dashboardVisible
    onDesktopOnScreenChanged: Services.HyprSettingsService.watching = desktopOnScreen
    // Destruction emits no change signal and the service outlives this page,
    // so hand the watch back here instead of relying on the unload order.
    Component.onDestruction: Services.HyprSettingsService.watching = false

    // SettingsWindowShell root — handed to the panes that jump tabs (the BAR
    // pane's PLUGINS › → CONTROL › plugins; TerminalBody.dash convention).
    property var dash: null

    // Search navigation: after the pane switch, scroll the target row into
    // view (panes wrapped in ScrollColumn). Walks ancestors for the wrapper —
    // rows in unwrapped panes just no-op.
    function scrollToItem(item) {
        var p = item ? item.parent : null
        while (p) {
            if (p.revealItem !== undefined) { p.revealItem(item); return }
            p = p.parent
        }
    }

    // The SETTINGS sub-pages of the nav registry (one table:
    // settings/lib/nav-registry.mjs owns keys, labels and glyphs) — the model
    // of the compact in-page segment row below. The index draws its own rows
    // from the same table.
    readonly property var navItems: NavRegistry.SETTINGS_SECTIONS

    // ── COMPACT: the in-page section row (the 64 px numeral rail cannot show
    // sub-rows). Labeled widths do NOT get it: there the index carries the
    // sections (06.1 … 06.6). By numbers: the six segments are ≈ 470 px in
    // the 784 px of content the 880 px card floor leaves (880 − 64 − 2 × 16).
    RowLayout {
        id: sectionRow
        visible: Config.UIScale.compact
        anchors.top: parent.top
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.margins: Config.Tokens.spacingLg
        spacing: Config.Tokens.spacingXs

        Repeater {
            model: root.navItems

            delegate: ControlSeg {
                readonly property string sectionKey: modelData.key
                text: modelData.label
                active: root.active === sectionKey
                onChosen: root.active = sectionKey
                Layout.alignment: Qt.AlignVCenter
            }
        }
        Item { Layout.fillWidth: true }
    }

    // ── content: one fixed pane per section ─────────────────────────────
    // This frame is FLUSH (review 7): every pane below carries the page's
    // one 16 px padding itself (`anchors.margins: space4`), as the CONTROL
    // body sits inside a single spacingLg layer. A margin here doubled the
    // pane padding. Under the segment row on compact screens the pane starts
    // spacingSm below it.
    Item {
        anchors.left: parent.left
        anchors.top: sectionRow.visible ? sectionRow.bottom : parent.top
        anchors.right: parent.right
        anchors.bottom: parent.bottom
        anchors.margins: 0
        anchors.topMargin: sectionRow.visible ? Config.Tokens.spacingSm : 0

        // "✓ APPLIED" toast — pulses briefly after every save
        Rectangle {
            anchors.top: parent.top; anchors.topMargin: Config.ControlConfig.space2
            anchors.right: parent.right; anchors.rightMargin: Config.ControlConfig.space2
            width: appliedLabel.implicitWidth + 24; height: 26
            radius: 0   // Square Rule (Q6)
            color: Config.ControlConfig.accent
            visible: Services.SettingsConfigService.justSaved
            opacity: Services.SettingsConfigService.justSaved ? 1.0 : 0.0
            Behavior on opacity { NumberAnimation { duration: Config.MotionConfig.snap } }
            Text {
                id: appliedLabel; anchors.centerIn: parent
                text: "\u2713 APPLIED"
                color: Config.ThemeConfig.colors.background
                font.family: Config.SettingsConfig.fontFamily; font.pixelSize: Config.SettingsConfig.fontSizeSmall
                font.bold: true; font.letterSpacing: 1.0
            }
        }

        // ── Setting row: eyebrow + live value + option pills ────────────
        // `changed` + onResetRow drive the DESKTOP pane's undo marks: a dot
        // beside the value and a one-click RESET chip, only on a row this
        // window has moved away from what it found there first.
        // SELF-REGISTRATION: every row lands in SearchIndex at creation with
        // its pane key (`section`) and optional `keywords` — new rows show up
        // in search with no index to maintain. The HyprRow variants below
        // derive title/keywords from the catalog instead.
        component SettingRow: ColumnLayout {
            property string label: ""
            property string value: ""
            property bool changed: false
            property string section: ""
            property string keywords: ""
            signal resetRow()
            default property alias options: optionRow.data
            spacing: Config.ControlConfig.space1
            Layout.fillWidth: true   // span the pane; the label column is the shrinker
            Component.onCompleted: if (label !== "")
                Services.SearchIndex.register({ title: label, tab: "settings",
                    section: section, keywords: keywords, item: this })
            Component.onDestruction: Services.SearchIndex.unregister(this)
            RowLayout {
                Layout.fillWidth: true
                // ControlRow doctrine: the label and the leader are the ONLY
                // parties that shrink — the label elides (capped at its own
                // width, so any slack goes to the leader) before the value or
                // the reset chip lose their place.
                Text {
                    text: label
                    color: Config.ThemeConfig.colors.textDim
                    font.family: Config.SettingsConfig.fontFamily; font.pixelSize: Config.SettingsConfig.fontSizeSmall
                    font.bold: true; font.letterSpacing: 1.0
                    Layout.fillWidth: true
                    Layout.minimumWidth: 0
                    Layout.maximumWidth: Math.ceil(implicitWidth)
                    elide: Text.ElideRight
                }
                // S18b: the leader — the datasheet row idiom (InfoStatRow). It
                // takes the slack between the label and the value. `visible`
                // must stay true: DotRule's own binding is `width > 0`, and a
                // layout never sizes an invisible item (it would stay at 0 for
                // good). Two dots need 8 px; shorter: faded.
                DotRule {
                    visible: true
                    opacity: width >= 8 ? 1 : 0
                    Layout.fillWidth: true
                    Layout.minimumWidth: 0
                    dotColor: Config.ThemeConfig.colors.outlineVariant
                }
                Text { visible: changed; text: "\u25CF"; color: Config.ThemeConfig.colors.warning
                    font.pixelSize: Config.ControlConfig.fontSmall }
                Text { text: value; color: Config.ThemeConfig.colors.text
                    font.family: Config.SettingsConfig.fontFamily; font.pixelSize: Config.SettingsConfig.fontSizeLabel; font.bold: true
                    font.features: { "tnum": 1 } }
                Rectangle {
                    visible: changed
                    width: resetLbl.implicitWidth + 14; height: 20
                    radius: 0   // Square Rule (Q6)
                    color: resetArea.containsMouse ? Config.ThemeConfig.tint(Config.ThemeConfig.colors.error, 0.16) : "transparent"
                    border.color: Config.ThemeConfig.colors.error; border.width: 1
                    Text { id: resetLbl; anchors.centerIn: parent
                        text: "RESET"
                        color: Config.ThemeConfig.colors.error
                        font.family: Config.ControlConfig.fontNerd; font.pixelSize: Config.ControlConfig.fontSmall
                        font.bold: true; font.letterSpacing: 0.8 }
                    MouseArea { id: resetArea; anchors.fill: parent
                        hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                        onClicked: resetRow() }
                }
            }
            RowLayout {
                id: optionRow
                Layout.fillWidth: true
                spacing: Config.ControlConfig.space1
            }
        }

        // House-style option pill (ControlSeg idiom; picked() carries the write)
        component OptSeg: ControlSeg {
            property string pickedValue: ""
            signal picked()
            height: 26
            onChosen: picked()
        }

        // The page's on/off switch: the synced CardToggle with this root's
        // token hooks (`primary` is the control-state ink; the quietest
        // hairline is the resting edge). Same contract: the caller owns
        // `checked` and flips it in `onToggled`.
        component Toggle: CardToggle {
            accentColor: Config.ThemeConfig.colors.primary
            textColor: Config.ThemeConfig.colors.text
            outlineColor: Config.ThemeConfig.colors.outlineVariant
        }

        // ── DESKTOP (Hyprland) row helpers ─────────────────────────────
        // One row per catalog entry; choices become pills, bools become a
        // toggle. Values read live from Hyprland (one batched getoption),
        // writes apply instantly through hl.config eval — "…" means the
        // readback has not landed, never a fallback number.
        component HyprRow: SettingRow {
            id: hyprRow
            property var def: null
            function fmt(v) {
                if (v === undefined) return "…"
                if (v === true) return "ON"
                if (v === false) return "OFF"
                return String(v)
            }
            label: def.label
            value: fmt(Services.HyprSettingsService.effective(def.key))
            changed: Services.HyprSettingsService.isChanged(def.key)
            onResetRow: Services.HyprSettingsService.reset(def.key)
            section: "desktop"
            keywords: (def && def.keyword ? def.keyword + " " : "") + "hyprland"
            Component.onCompleted: if (def !== null)
                Services.SearchIndex.register({ title: def.label, tab: "settings",
                    section: "desktop", keywords: keywords, item: hyprRow })
            Component.onDestruction: Services.SearchIndex.unregister(hyprRow)

            Repeater {
                model: hyprRow.def ? (hyprRow.def.choices || []) : []
                delegate: OptSeg {
                    required property var modelData
                    text: hyprRow.fmt(modelData)
                    active: Services.HyprSettingsService.effective(hyprRow.def.key) === modelData
                    onPicked: Services.HyprSettingsService.set(hyprRow.def.key, modelData)
                }
            }
        }

        component HyprToggleRow: SettingRow {
            id: hyprToggleRow
            property var def: null
            label: def.label
            value: Services.HyprSettingsService.effective(def.key) === undefined
                   ? "…" : (Services.HyprSettingsService.effective(def.key) ? "ON" : "OFF")
            changed: Services.HyprSettingsService.isChanged(def.key)
            onResetRow: Services.HyprSettingsService.reset(def.key)
            section: "desktop"
            keywords: (def && def.keyword ? def.keyword + " " : "") + "hyprland"
            Component.onCompleted: if (def !== null)
                Services.SearchIndex.register({ title: def.label, tab: "settings",
                    section: "desktop", keywords: keywords, item: hyprToggleRow })
            Component.onDestruction: Services.SearchIndex.unregister(hyprToggleRow)
            Toggle {
                checked: Services.HyprSettingsService.effective(hyprToggleRow.def.key) === true
                enabled: Services.HyprSettingsService.effective(hyprToggleRow.def.key) !== undefined
                onToggled: Services.HyprSettingsService.set(
                    hyprToggleRow.def.key,
                    Services.HyprSettingsService.effective(hyprToggleRow.def.key) !== true)
            }
        }

        component GroupHeader: Text {
            property string title: ""
            text: title
            color: Config.ThemeConfig.colors.textDim; opacity: 0.8
            font.family: Config.SettingsConfig.fontFamily; font.pixelSize: Config.SettingsConfig.fontSizeSmall
            font.bold: true; font.letterSpacing: 1.5
        }

        // ── ScrollColumn: clipped, wheel-scrollable card content ───────────
        // The DESKTOP/IDLE panes hold more rows than the smallest viewport
        // (the 880 px card floor) can fit — unclipped, they used to PAINT OUTSIDE
        // the settings window. The indicator is a hand-rolled 3px bar (no
        // Controls import); revealItem() lets search navigation scroll the
        // target row into view.
        component ScrollColumn: Flickable {
            id: scrollCol
            default property alias content: contentCol.data
            clip: true
            contentWidth: width
            contentHeight: contentCol.implicitHeight
            boundsBehavior: Flickable.StopAtBounds

            ColumnLayout {
                id: contentCol
                // right gutter: the indicator lives there — flush-right values
                // otherwise end UNDER it and read as clipped.
                width: scrollCol.width - 14
                spacing: Config.ControlConfig.space3
            }

            Rectangle {
                visible: scrollCol.contentHeight > scrollCol.height + 1
                anchors.right: parent.right
                anchors.rightMargin: 2
                width: 3
                radius: 1.5
                color: Config.ThemeConfig.colors.outlineVariant
                opacity: 0.9
                y: {
                    var track = scrollCol.height - height - 4
                    var frac = scrollCol.contentY / Math.max(1, scrollCol.contentHeight - scrollCol.height)
                    return 2 + Math.max(0, Math.min(track, frac * track))
                }
                height: Math.max(24, scrollCol.height * (scrollCol.height / Math.max(1, scrollCol.contentHeight)) - 4)
            }

            function revealItem(item) {
                if (!item) return
                var y = item.mapToItem(contentCol, 0, 0).y
                contentY = Math.max(0, Math.min(contentHeight - height, y - height / 2 + item.height / 2))
            }
        }

        // ── APPEARANCE ─────────────────────────────────────────────────
        ColumnLayout {
            anchors.fill: parent
            anchors.margins: Config.ControlConfig.space4
            visible: root.active === "appearance"
            spacing: Config.ControlConfig.space4

            SettingsHeaderCard { Layout.fillWidth: true; eyebrow: "SETTINGS"; title: "Appearance"
                subtitle: "Animation cadence" }

            Card { variant: "core";
                Layout.fillWidth: true
                Layout.fillHeight: true
                accent: Config.ControlConfig.accent
                ColumnLayout {
                    Layout.fillWidth: true; spacing: Config.ControlConfig.space4
                    SettingRow {
                        label: "ANIMATION SPEED"
                        section: "appearance"
                        keywords: "motion cadence speed"
                        value: Services.SettingsConfigService.animationSpeed.toUpperCase()
                        OptSeg { text: "FAST"; pickedValue: "fast"
                            active: Services.SettingsConfigService.animationSpeed === "fast"
                            onPicked: { Services.SettingsConfigService.animationSpeed = "fast"; Services.SettingsConfigService.saveSettings() } }
                        OptSeg { text: "NORMAL"; pickedValue: "normal"
                            active: Services.SettingsConfigService.animationSpeed === "normal"
                            onPicked: { Services.SettingsConfigService.animationSpeed = "normal"; Services.SettingsConfigService.saveSettings() } }
                        OptSeg { text: "SLOW"; pickedValue: "slow"
                            active: Services.SettingsConfigService.animationSpeed === "slow"
                            onPicked: { Services.SettingsConfigService.animationSpeed = "slow"; Services.SettingsConfigService.saveSettings() } }
                    }
                    // The CORNER RADIUS row left the UI in S18b (Q6, Square
                    // Rule): every corner in this shell is square now, so a
                    // rounding picker would offer nothing. The stored key is
                    // untouched — SettingsConfigService.cornerRadius feeds
                    // SettingsConfig.radius*, which one corner still reads (the
                    // search palette, SettingsWindowShell) — and so is
                    // saveSettings(); the row's search entry went with it.
                    Item { Layout.fillHeight: true }
                    // Keyboard navigation note (kept from the old banner)
                    Text { Layout.fillWidth: true
                        text: "Tab to navigate · Space/Enter to activate · Escape to close"
                        color: Config.ThemeConfig.colors.textDim; opacity: 0.7
                        font.family: Config.SettingsConfig.fontFamily; font.pixelSize: Config.SettingsConfig.fontSizeSmall }
                    // Reset — one-click escape hatch (moved here from the IDLE
                    // & LOCK pane, which was removed in P3.9 — D9)
                    RowLayout {
                        Layout.fillWidth: true
                        Item { Layout.fillWidth: true }
                        Rectangle {
                            width: resetLbl.implicitWidth + 20; height: 26
                            radius: 0   // Square Rule (Q6)
                            color: resetMA.containsMouse ? Config.ThemeConfig.tint(Config.ThemeConfig.colors.error, 0.16)
                                   : "transparent"
                            border.color: Config.ThemeConfig.colors.error; border.width: 1
                            Behavior on color { ColorAnimation { duration: Config.MotionConfig.snap } }
                            Text { id: resetLbl; anchors.centerIn: parent
                                text: "RESET TO DEFAULTS"
                                color: Config.ThemeConfig.colors.error
                                font.family: Config.ControlConfig.fontNerd; font.pixelSize: Config.ControlConfig.fontSmall
                                font.bold: true; font.letterSpacing: 0.8 }
                            MouseArea { id: resetMA; anchors.fill: parent
                                hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                                onClicked: Services.SettingsConfigService.resetToDefaults() }
                        }
                    }
                }
            }
        }

        // ── DESKTOP (Hyprland) ─────────────────────────────────────────
        ColumnLayout {
            anchors.fill: parent
            anchors.margins: Config.ControlConfig.space4
            visible: root.active === "desktop"
            spacing: Config.ControlConfig.space4

            SettingsHeaderCard { Layout.fillWidth: true; eyebrow: "SETTINGS"; title: "Desktop"
                subtitle: "Hyprland blur, shadows, gaps, borders, rounding, opacity — applied live" }

            Card { variant: "core";
                Layout.fillWidth: true
                Layout.fillHeight: true
                accent: Config.ControlConfig.accent
                ScrollColumn {
                    Layout.fillWidth: true
                    Layout.fillHeight: true

                    GroupHeader { title: "EFFECTS" }
                    HyprToggleRow { def: Services.HyprSettingsService.def("blur") }
                    HyprRow { def: Services.HyprSettingsService.def("blurSize") }
                    HyprRow { def: Services.HyprSettingsService.def("blurPasses") }
                    HyprToggleRow { def: Services.HyprSettingsService.def("blurPopups") }
                    HyprToggleRow { def: Services.HyprSettingsService.def("shadows") }

                    GroupHeader { title: "WINDOWS" }
                    HyprRow { def: Services.HyprSettingsService.def("gapsIn") }
                    HyprRow { def: Services.HyprSettingsService.def("gapsOut") }
                    HyprRow { def: Services.HyprSettingsService.def("borderSize") }
                    HyprRow { def: Services.HyprSettingsService.def("rounding") }
                    HyprRow { def: Services.HyprSettingsService.def("activeOpacity") }
                    HyprRow { def: Services.HyprSettingsService.def("inactiveOpacity") }

                    // Error footer — apply refusals surface verbatim.
                    Text {
                        Layout.fillWidth: true
                        visible: Services.HyprSettingsService.lastError !== ""
                        text: Services.HyprSettingsService.lastError
                        color: Config.ThemeConfig.colors.error; wrapMode: Text.Wrap
                        font.family: Config.SettingsConfig.fontFamily; font.pixelSize: Config.SettingsConfig.fontSizeSmall
                    }

                    // Changed footer — count + the one destructive escape hatch.
                    RowLayout {
                        Layout.fillWidth: true
                        visible: Services.HyprSettingsService.loaded
                        Text {
                            visible: Services.HyprSettingsService.changedCount > 0
                            text: Services.HyprSettingsService.changedCount + " CHANGED"
                            color: Config.ThemeConfig.colors.warning
                            font.family: Config.ControlConfig.fontNerd; font.pixelSize: Config.ControlConfig.fontSmall
                            font.bold: true; font.letterSpacing: 0.8
                        }
                        Item { Layout.fillWidth: true }
                        ConfirmDialog {
                            visible: Services.HyprSettingsService.changedCount > 0
                            label: "RESET ALL"
                            confirmLabel: "CONFIRM?"
                            onConfirmed: Services.HyprSettingsService.resetAll()
                        }
                    }

                    Text { Layout.fillWidth: true
                        text: "Applied live to Hyprland · kept in ~/.config/hypr/velocity-settings.lua · your own config answers again on reset"
                        color: Config.ThemeConfig.colors.textDim; opacity: 0.7
                        font.family: Config.SettingsConfig.fontFamily; font.pixelSize: Config.SettingsConfig.fontSizeSmall }
                }
            }
        }

        // ── BAR — hosts the bar tree's BarSettingsBody (P4.9) ─────────
        BarSettingsPane {
            anchors.fill: parent
            visible: root.active === "bar"
            dash: root.dash
        }

        // ── NOTIFICATIONS — HostBridge.notifications (P4.9) ──────────
        NotificationsPane {
            anchors.fill: parent
            visible: root.active === "notifications"
        }

        // ── KEYBINDS — read-only single-source view (P4.9) ────────────
        KeybindsPane {
            anchors.fill: parent
            visible: root.active === "keybinds"
            // Re-read on every entry — the render lands after omni-apply.
            onVisibleChanged: if (visible) refresh()
        }

        // ── ABOUT / HEALTH — last check-runtime + probes (P4.9) ───────
        AboutPane {
            anchors.fill: parent
            visible: root.active === "about"
        }

    }
}
