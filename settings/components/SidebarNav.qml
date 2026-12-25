// =============================================================================
// settings/components/SidebarNav.qml — the settings index (left column)
// =============================================================================
// ONE numbered tree in the Ryoku hub's engraved-minimal language (PLAN.md
// "Index", draft §3.1). A row is the numeral (value face) · the UPPERCASE
// name (word face, caps, 1 px tracking) · a DotRule leader · the tail. No
// icons, no halo, no edge or bar on the selected row: the current row is a
// tonal wash, its numeral in the theme accent and its name in `text`.
//
//   labeled  272 px when the card is >= 1100 px wide, 224 px below:
//            head (wordmark · REV) → search field → numbered rows. No foot.
//   compact  UIScale.compact (screen < 1440 logical): the 64 px rail with
//            numerals only; the magnifier is the search trigger.
//
// The card width is read from the parent — the shell root fills the card
// (SettingsWindowShell: width = hostRoot.cardWidth).
//
// S4 laid the top-level rows. S4b gave the trailing slot its live state — the
// registry's `tail` names it: 00 LIVE while shown · 01 the CPU load while the
// metrics engine is leased · 02 the active theme · 03 CYCLE or STATIC ·
// 04 / 06 the sub-page count, hidden while the folder is open · 05 nothing.
// A tail is blank when its source is not live — never a stale number — and
// nothing here polls: each binds to a source that updates itself.
//
// S10a — SUB-ROWS, ONE NUMBERED TREE (Q8). A folder's sub-rows open under it
// exactly while its tab is current: 30 px leaves on a 22 px indent, each the
// sub-page numeral (04.1, from the registry's `subs`) · the UPPERCASE label ·
// a DotRule leader, hung on a 1 px outlineVariant guide. The leaf of the
// current section carries the same wash and accent numeral as the current
// row. A leaf click emits subSelected(tabIndex, key): the shell routes it
// down the section's own opening path. Which folders open is one table
// (_subRowTabs below): CONTROL since S10a, SETTINGS since S18a. The compact
// rail has room for numerals only — it
// never opens a folder (compact screens switch sections through an in-page
// segment row). The search field is a click target that opens the shell's
// search palette: in index widths the palette takes the field's own place
// (S19b — it reads `searchFieldY` and the metrics below), on the compact
// rail it floats over the content.
//
// TAB KEYS AND ORDER ARE CONTRACT: the rows are the nav registry
// (settings/lib/nav-registry.mjs), built by SettingsWindowShell and handed in
// through `registry`. Keys/order/indices drive the index-significant tab
// plumbing in SettingsWindowShell (visitedTabs, the page Loaders,
// currentTabKey) — never reorder the registry. (The former CORE tab was
// dissolved into SYS INFO + LOGS + TELEMETRY; `openCore` deep links remap in
// SettingsWindowShell.openCoreTab.)
//
// PUBLIC API:
//   property var registry           nav registry entries (the row model)
//   readonly property var tabModel  the same entries — what the shell reads
//   property int currentIndex
//   property bool windowShown       true while the settings window is on screen
//   signal tabSelected(int index)                    a folder or page row was clicked
//   signal subSelected(int tabIndex, string subKey)  a folder's sub-row was clicked
//   signal searchRequested()
//   property bool searchActive       a query stands in the index's search
//                                    field: the hits replace the rows (S19b)
// =============================================================================

import QtQuick
import QtQuick.Layouts
import "../config" as Config
import "../services" as Services

Rectangle {
    id: sidebarRoot

    // =========================================================================
    // PUBLIC API
    // =========================================================================
    property int currentIndex: 0
    signal tabSelected(int index)
    signal subSelected(int tabIndex, string subKey)
    signal searchRequested()

    // The nav registry, built by SettingsWindowShell (one table — see the
    // header). The shell sets it; an empty rail renders until it does.
    property var registry: []
    // Row model for the Repeater below and for the shell's index-significant
    // reads (currentTabKey) — the registry entries as they are: same keys,
    // order and labels the old literal here carried.
    readonly property var tabModel: sidebarRoot.registry

    // FOLDERS THAT OPEN — flipped when a page retires its own rail. Keyed by
    // tab key; the value names the SharedState property that page writes for
    // its current sub-page (the leaf that gets the wash and the accent
    // numeral). CONTROL since S10a, SETTINGS since S18a. A folder that is not
    // listed keeps its own rail and shows only its sub-page count.
    readonly property var _subRowTabs: ({
        control: "controlSection",
        settings: "settingsSection"
    })

    // The sub-page a folder marks current ("" = none): the state its page
    // publishes, read under the name the table gives.
    function _selectedSubKey(tabKey) {
        var prop = sidebarRoot._subRowTabs[tabKey]
        return typeof prop === "string" ? String(Config.SharedState[prop] || "") : ""
    }

    // True while the settings window is on screen (the shell's windowShown).
    // A tail claims "live" only while its page is shown.
    property bool windowShown: false

    // True while a query stands in the index's search field (the shell's
    // palette, in place). The numbered rows step aside for the hits and are
    // back when the query goes — a hidden row takes no hover and no click.
    property bool searchActive: false

    readonly property bool compact: Config.UIScale.compact
    readonly property var metrics: Services.HostBridge.metrics

    // Fresh-sample evidence for the "cpu" tail (01): cpuUsage holds the last
    // sample of an earlier live period until the engine's next tick
    // (perCoreLoad is a new array on every tick). The tail waits for that
    // tick and forgets it when the lease drops, so a number from before the
    // lease never shows. One listener serves the whole index; the engine
    // ticks only while leased, so it is silent at rest.
    property bool sampleSeen: false
    // The engine by identity: a bridge re-attach hands over an object whose
    // first tick has not happened yet.
    readonly property var engine: sidebarRoot.metrics
    onEngineChanged: sidebarRoot.sampleSeen = false

    Connections {
        target: sidebarRoot.metrics
        function onPerCoreLoadChanged() { sidebarRoot.sampleSeen = true }
        function onLeasedChanged() {
            if (!target.leased) sidebarRoot.sampleSeen = false
        }
    }
    // The pointer resting on the search field — its "focused" state while
    // the palette is shut (in index widths the palette covers the field).
    readonly property bool searchLit: searchArea.containsMouse

    // =========================================================================
    // GEOMETRY (Q7 — logical px; spacing reads Config.Tokens)
    // =========================================================================
    // The shell root is the card, so the parent's width is the card width.
    readonly property real cardWidth: parent ? parent.width : 0
    readonly property int wideWidth: 272      // card >= 1100 px
    readonly property int narrowWidth: 224    // card below that
    readonly property int railWidth: 64       // UIScale.compact

    // One inset for the head, the search field and the numeral column. The
    // wash bleeds one spacingSm left of it; sub-rows indent 22 px per depth.
    readonly property int inset: Config.Tokens.spacingMd
    readonly property int trailingInset: Config.Tokens.spacingMd
    readonly property int washX: Config.Tokens.spacingMd - Config.Tokens.spacingSm
    readonly property int headHeight: 40
    readonly property int searchHeight: 36
    // The search field's y in this column: the top margin plus the head with
    // its gap. The shell's search palette opens exactly there (S19b).
    readonly property int searchFieldY: Config.Tokens.spacingLg + headHeight + Config.Tokens.spacingSm
    readonly property int rowHeight: 34
    // Sub-rows (draft §3.1): 30 px leaves, one 22 px indent per depth, hung
    // on a 1 px guide 16 px in — under the folder's numeral column.
    readonly property int subRowHeight: 30
    readonly property int subIndent: 22
    readonly property int guideX: Config.Tokens.spacingLg
    // The leader runs from the name end + 10 px to the trailing slot − 8 px
    // and gives its space to long names.
    readonly property int leaderGap: 10
    readonly property int leaderEndGap: 8

    width: compact ? railWidth : (cardWidth >= 1100 ? wideWidth : narrowWidth)
    // Transparent — the shell's HUD card (pure black) shows beneath; painting
    // this column opaque would square off the window's left corners.
    color: "transparent"
    radius: 0

    // Index / content divider — the quietest hairline of the edge ladder.
    Rectangle {
        anchors { top: parent.top; bottom: parent.bottom; right: parent.right }
        width: 1
        color: Config.ThemeConfig.colors.outlineVariant
    }

    // =========================================================================
    // LAYOUT — head → search field → numbered rows (no foot)
    // =========================================================================
    ColumnLayout {
        anchors.fill: parent
        anchors.topMargin: Config.Tokens.spacingLg
        anchors.bottomMargin: Config.Tokens.spacingLg
        spacing: 0

        // --- HEAD — wordmark · REV ------------------------------------------
        Item {
            Layout.fillWidth: true
            Layout.preferredHeight: sidebarRoot.headHeight
            Layout.bottomMargin: Config.Tokens.spacingSm
            visible: !sidebarRoot.compact

            Column {
                anchors {
                    left: parent.left
                    leftMargin: sidebarRoot.inset
                    verticalCenter: parent.verticalCenter
                }
                spacing: Config.Tokens.spacingXs

                Text {
                    text: "NIXOS CONTROL"
                    color: Config.ThemeConfig.colors.text
                    font.family: Config.SettingsConfig.fontFamily
                    font.pixelSize: Config.SettingsConfig.fontSizeLabel
                    font.bold: true
                    font.letterSpacing: 1
                }

                // Real state only: the line hides until the metrics are
                // attached (the bar is not: this tree lives in its process).
                Text {
                    readonly property string osVersion: sidebarRoot.metrics
                                                       && sidebarRoot.metrics.osVersion
                                                      ? sidebarRoot.metrics.osVersion : ""
                    visible: osVersion !== ""
                    text: "REV " + osVersion
                    color: Config.ThemeConfig.colors.textDim
                    font.family: Config.ControlConfig.fontNerd
                    font.pixelSize: Config.ControlConfig.fontSmall
                    font.features: { "tnum": 1 }
                }
            }
        }

        // --- SEARCH FIELD — directly under the head -------------------------
        Item {
            Layout.fillWidth: true
            Layout.preferredHeight: sidebarRoot.compact ? 40 : sidebarRoot.searchHeight
            Layout.bottomMargin: Config.Tokens.spacingMd

            // labeled: square, one 1 px edge, no fill
            Rectangle {
                x: sidebarRoot.inset
                y: 0
                width: parent.width - 2 * sidebarRoot.inset
                height: sidebarRoot.searchHeight
                visible: !sidebarRoot.compact
                radius: 0
                // A Rectangle's default fill is white: the field is its edge only.
                color: "transparent"
                border.width: 1
                border.color: sidebarRoot.searchLit
                              ? Config.ThemeConfig.colors.accent
                              : Config.ThemeConfig.colors.outline
                Behavior on border.color { ColorAnimation { duration: Config.MotionConfig.snap } }

                Text {
                    anchors {
                        left: parent.left
                        leftMargin: Config.Tokens.spacingMd
                        verticalCenter: parent.verticalCenter
                    }
                    text: "SEARCH SETTINGS"
                    color: sidebarRoot.searchLit ? Config.ThemeConfig.colors.text
                                                 : Config.ThemeConfig.colors.textDim
                    font.family: Config.SettingsConfig.fontFamily
                    font.pixelSize: Config.SettingsConfig.fontSizeSmall
                    font.letterSpacing: 1
                    Behavior on color { ColorAnimation { duration: Config.MotionConfig.snap } }
                }

                // Key hint for the in-index search: `/` opens it (S19b).
                Text {
                    anchors {
                        right: parent.right
                        rightMargin: Config.Tokens.spacingMd
                        verticalCenter: parent.verticalCenter
                    }
                    text: "/"
                    color: Config.ThemeConfig.colors.textDim
                    font.family: Config.ControlConfig.fontNerd
                    font.pixelSize: Config.ControlConfig.fontSmall
                }
            }

            // compact: the legacy 40 × 40 trigger, square
            Rectangle {
                anchors.centerIn: parent
                visible: sidebarRoot.compact
                width: 40; height: 40
                radius: 0
                color: sidebarRoot.searchLit
                           ? Config.ThemeConfig.tint(Config.ThemeConfig.colors.text, 0.06)
                           : "transparent"
                border.width: 1
                border.color: sidebarRoot.searchLit
                              ? Config.ThemeConfig.colors.accent
                              : Config.ThemeConfig.colors.outline
                Behavior on color { ColorAnimation { duration: Config.MotionConfig.snap } }
                Behavior on border.color { ColorAnimation { duration: Config.MotionConfig.snap } }

                Text {
                    anchors.centerIn: parent
                    // Astral PUA code point: "\u{…}", never a 4-digit "\uXXXX".
                    text: "\u{F0349}"   // nf-md-magnify
                    color: sidebarRoot.searchLit ? Config.ThemeConfig.colors.accent
                                                 : Config.ThemeConfig.colors.textDim
                    font.family: Config.ControlConfig.fontNerd
                    font.pixelSize: 16
                    Behavior on color { ColorAnimation { duration: Config.MotionConfig.snap } }
                }
            }

            // One click target for both modes: the palette opens in place at
            // index widths and floats when compact.
            MouseArea {
                id: searchArea
                x: sidebarRoot.compact ? (parent.width - width) / 2 : 0
                y: sidebarRoot.compact ? (parent.height - height) / 2 : 0
                width: sidebarRoot.compact ? 40 : parent.width
                height: sidebarRoot.compact ? 40 : parent.height
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onClicked: sidebarRoot.searchRequested()
            }
        }

        // --- NUMBERED ROWS — numeral · name · leader · tail ----------------
        Repeater {
            model: sidebarRoot.tabModel

            delegate: Item {
                id: navRow

                // The search's hits take the rows' place while a query
                // stands (S19b); a hidden row takes no hover and no click.
                visible: !sidebarRoot.searchActive

                readonly property int tabIndex: index
                readonly property bool isActive: sidebarRoot.currentIndex === navRow.tabIndex
                // Sub-pages of this entry — only the two folders carry any.
                readonly property int subCount: modelData.subs ? modelData.subs.length : 0
                // Which live state the tail shows — the registry's `tail`.
                readonly property string tailKind: modelData.tail || ""
                // This entry's sub-rows are live (CONTROL since S10a).
                readonly property bool hasSubRows: typeof sidebarRoot._subRowTabs[modelData.key] === "string"
                // The folder is open exactly while its tab is current — a click
                // on the folder row selects the tab, it never toggles the box —
                // and never on the compact rail.
                readonly property bool isOpen: navRow.isActive && navRow.hasSubRows
                                               && navRow.subCount > 0 && !sidebarRoot.compact
                // The sub-page marked current while the folder is open ("" =
                // none, or the folder is shut).
                readonly property string selectedSubKey: navRow.isActive
                                                         ? sidebarRoot._selectedSubKey(modelData.key) : ""

                // The tail is live state in the value face: blank when its
                // source is not live, never a stale number, no polling. Only
                // the matching case is evaluated, so a row binds to its own
                // source and nothing else.
                readonly property string tailText: {
                    var m = sidebarRoot.metrics
                    switch (navRow.tailKind) {
                    case "live":
                        // The page is live while it is shown AND the metrics
                        // engine is leased for it (SYS INFO kicks a 45 s lease).
                        return navRow.isActive && sidebarRoot.windowShown
                               && m && m.leased ? "LIVE" : ""
                    case "cpu":
                        // `leased` rising means the engine WILL tick; the
                        // value shows only once it HAS (sampleSeen on the
                        // index).
                        return m && m.leased && sidebarRoot.sampleSeen
                               ? Math.round(m.cpuUsage) + "%" : ""
                    case "theme":
                        var meta = Config.ThemeConfig.metadata
                        return meta && meta.name ? meta.name : ""
                    case "wallpaper":
                        // The cycle timer runs on exactly this condition.
                        return Services.WallpaperService.cyclingEnabled
                               && Services.WallpaperService.wallpaperList.length > 0
                               ? "CYCLE" : "STATIC"
                    case "count":
                        return navRow.subCount > 0 && !navRow.isActive
                               ? String(navRow.subCount) : ""
                    default:
                        return ""
                    }
                }
                // Room the tail may take: what is left of the row past the
                // name and the leader's two gaps. A long tail (a theme name)
                // takes the leader's space and elides only then; the leader
                // hides once it would be a stub.
                readonly property real tailLimit: Math.max(0, sidebarRoot.width - sidebarRoot.trailingInset
                                                           - (rowName.x + rowName.width
                                                              + sidebarRoot.leaderGap + sidebarRoot.leaderEndGap))

                Layout.fillWidth: true
                // The folder row plus its open box: rows below move by exactly
                // the box height while it eases open or shut.
                Layout.preferredHeight: sidebarRoot.rowHeight + folder.height

                // ── THE ROW: numeral · name · leader · tail ──────────────────
                Item {
                    id: rowFace
                    anchors { top: parent.top; left: parent.left; right: parent.right }
                    height: sidebarRoot.rowHeight

                    // Selection wash: the only mark of the current row.
                    Rectangle {
                        x: sidebarRoot.washX
                        y: 0
                        width: parent.width - x
                        height: parent.height
                        color: Config.ThemeConfig.tint(Config.ThemeConfig.colors.text, 0.06)
                        opacity: navRow.isActive ? 1 : 0
                        Behavior on opacity {
                            NumberAnimation {
                                duration: Config.MotionConfig.move
                                easing.type: Config.MotionConfig.ease
                            }
                        }
                    }

                    // Hover / press wash over the snap duration.
                    Rectangle {
                        x: sidebarRoot.washX
                        y: 0
                        width: parent.width - x
                        height: parent.height
                        color: Config.ThemeConfig.tint(Config.ThemeConfig.colors.text,
                                                       rowHover.pressed ? 0.10 : 0.06)
                        opacity: rowHover.containsMouse || rowHover.pressed ? 1 : 0
                        Behavior on opacity {
                            NumberAnimation {
                                duration: Config.MotionConfig.snap
                                easing.type: Config.MotionConfig.easeSnap
                            }
                        }
                    }

                    Text {
                        id: rowNumeral
                        x: sidebarRoot.compact ? (parent.width - width) / 2 : sidebarRoot.inset
                        y: (parent.height - height) / 2
                        text: modelData.numeral
                        color: navRow.isActive ? Config.ThemeConfig.colors.accent
                             : rowHover.containsMouse ? Config.ThemeConfig.colors.text
                                                       : Config.ThemeConfig.colors.textDim
                        font.family: Config.ControlConfig.fontNerd
                        font.pixelSize: Config.ControlConfig.fontLabel
                        font.features: { "tnum": 1 }
                        Behavior on color { ColorAnimation { duration: Config.MotionConfig.snap } }
                    }

                    Text {
                        id: rowName
                        visible: !sidebarRoot.compact
                        x: rowNumeral.x + rowNumeral.width + Config.Tokens.spacingMd
                        anchors.baseline: rowNumeral.baseline
                        text: modelData.label
                        color: navRow.isActive || rowHover.containsMouse
                               ? Config.ThemeConfig.colors.text
                               : Config.ThemeConfig.tint(Config.ThemeConfig.colors.text, 0.70)
                        font.family: Config.SettingsConfig.fontFamily
                        font.pixelSize: Config.SettingsConfig.fontSizeLabel
                        font.bold: true
                        font.letterSpacing: 1
                        Behavior on color { ColorAnimation { duration: Config.MotionConfig.snap } }
                    }

                    // Leader: hides before it would crowd the name or the tail.
                    DotRule {
                        visible: !sidebarRoot.compact && width > 6
                        anchors.verticalCenter: rowName.verticalCenter
                        x: rowName.x + rowName.width + sidebarRoot.leaderGap
                        width: rowTail.x - sidebarRoot.leaderEndGap - x
                        dotColor: rowHover.containsMouse ? Config.ThemeConfig.colors.outline
                                                         : Config.ThemeConfig.colors.outlineVariant
                        Behavior on dotColor { ColorAnimation { duration: Config.MotionConfig.snap } }
                    }

                    // Tail: the row's live state (tailText). A long theme name
                    // elides inside its limit; it never crowds the name.
                    Text {
                        id: rowTail
                        visible: !sidebarRoot.compact && navRow.tailText !== ""
                        x: parent.width - sidebarRoot.trailingInset - width
                        anchors.baseline: rowName.baseline
                        width: Math.min(implicitWidth, navRow.tailLimit)
                        elide: Text.ElideRight
                        text: navRow.tailText
                        color: Config.ThemeConfig.colors.textDim
                        font.family: Config.ControlConfig.fontNerd
                        font.pixelSize: Config.ControlConfig.fontSmall
                        font.features: { "tnum": 1 }
                    }

                    MouseArea {
                        id: rowHover
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: sidebarRoot.tabSelected(navRow.tabIndex)
                    }
                }

                // ── THE OPEN FOLDER: its sub-rows hang on a 1 px guide ───────
                Item {
                    id: folder
                    anchors { top: rowFace.bottom; left: parent.left; right: parent.right }
                    // Eased over MotionConfig.move; clip reveals the leaves from
                    // the top of the box as it grows — no stagger (draft §3.1).
                    height: navRow.isOpen ? subRows.height : 0
                    clip: true
                    visible: height > 0
                    Behavior on height {
                        NumberAnimation {
                            duration: Config.MotionConfig.move
                            easing.type: Config.MotionConfig.ease
                        }
                    }

                    // The guide, from under the folder row to the middle of
                    // the last leaf: outlineVariant, the leaders' ink. It is
                    // only ever shown while the folder is open, and it is
                    // never accent.
                    Rectangle {
                        x: sidebarRoot.guideX
                        y: 0
                        width: 1
                        height: navRow.subCount > 0
                                 ? (navRow.subCount - 1) * sidebarRoot.subRowHeight
                                   + sidebarRoot.subRowHeight / 2
                                 : 0
                        color: Config.ThemeConfig.colors.outlineVariant
                    }

                    Column {
                        id: subRows
                        width: parent.width

                        Repeater {
                            // Built as the folder opens, released once the box
                            // has finished closing, so no leaf vanishes mid-ease.
                            // (Reads `visible`, not `height`: the box's height
                            // notifies on every eased frame, `visible` twice.)
                            model: navRow.isOpen || folder.visible ? modelData.subs : []

                            delegate: Item {
                                id: subRow

                                // `modelData` and `index` here are the SUB-PAGE's;
                                // the folder's own entry stays reachable as navRow.
                                readonly property string subKey: modelData.key
                                readonly property bool isSelected: navRow.selectedSubKey === subRow.subKey
                                readonly property bool lit: subHover.containsMouse

                                width: subRows.width
                                height: sidebarRoot.subRowHeight

                                // Selection wash on the current section's leaf.
                                Rectangle {
                                    x: sidebarRoot.washX
                                    y: 0
                                    width: parent.width - x
                                    height: parent.height
                                    color: Config.ThemeConfig.tint(Config.ThemeConfig.colors.text, 0.06)
                                    opacity: subRow.isSelected ? 1 : 0
                                    Behavior on opacity {
                                        NumberAnimation {
                                            duration: Config.MotionConfig.move
                                            easing.type: Config.MotionConfig.ease
                                        }
                                    }
                                }

                                // Hover / press wash, as on the folder rows.
                                Rectangle {
                                    x: sidebarRoot.washX
                                    y: 0
                                    width: parent.width - x
                                    height: parent.height
                                    color: Config.ThemeConfig.tint(Config.ThemeConfig.colors.text,
                                                                   subHover.pressed ? 0.10 : 0.06)
                                    opacity: subRow.lit || subHover.pressed ? 1 : 0
                                    Behavior on opacity {
                                        NumberAnimation {
                                            duration: Config.MotionConfig.snap
                                            easing.type: Config.MotionConfig.easeSnap
                                        }
                                    }
                                }

                                // Numeral in the value face; the folder rows' ink rule.
                                Text {
                                    id: subNumeral
                                    x: sidebarRoot.inset + sidebarRoot.subIndent
                                    y: (parent.height - height) / 2
                                    text: modelData.numeral
                                    color: subRow.isSelected ? Config.ThemeConfig.colors.accent
                                         : subRow.lit ? Config.ThemeConfig.colors.text
                                                      : Config.ThemeConfig.colors.textDim
                                    font.family: Config.ControlConfig.fontNerd
                                    font.pixelSize: Config.ControlConfig.fontLabel
                                    font.features: { "tnum": 1 }
                                    Behavior on color { ColorAnimation { duration: Config.MotionConfig.snap } }
                                }

                                Text {
                                    id: subName
                                    x: subNumeral.x + subNumeral.width + Config.Tokens.spacingMd
                                    anchors.baseline: subNumeral.baseline
                                    width: Math.min(implicitWidth, parent.width - sidebarRoot.trailingInset - x)
                                    elide: Text.ElideRight
                                    text: modelData.label
                                    color: subRow.isSelected || subRow.lit
                                           ? Config.ThemeConfig.colors.text
                                           : Config.ThemeConfig.tint(Config.ThemeConfig.colors.text, 0.70)
                                    font.family: Config.SettingsConfig.fontFamily
                                    font.pixelSize: Config.SettingsConfig.fontSizeLabel
                                    font.bold: true
                                    font.letterSpacing: 1
                                    Behavior on color { ColorAnimation { duration: Config.MotionConfig.snap } }
                                }

                                // Leader to the trailing edge; a leaf has no tail.
                                DotRule {
                                    visible: width > 6
                                    anchors.verticalCenter: subName.verticalCenter
                                    x: subName.x + subName.width + sidebarRoot.leaderGap
                                    width: parent.width - sidebarRoot.trailingInset - sidebarRoot.leaderEndGap - x
                                    dotColor: subRow.lit ? Config.ThemeConfig.colors.outline
                                                         : Config.ThemeConfig.colors.outlineVariant
                                    Behavior on dotColor { ColorAnimation { duration: Config.MotionConfig.snap } }
                                }

                                MouseArea {
                                    id: subHover
                                    anchors.fill: parent
                                    hoverEnabled: true
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: sidebarRoot.subSelected(navRow.tabIndex, subRow.subKey)
                                }
                            }
                        }
                    }
                }
            }
        }

        // --- FOOT — none (Q12): takes the spare height so the rows stay
        // stacked under the search field instead of spreading down the column.
        Item {
            Layout.fillWidth: true
            Layout.fillHeight: true
        }
    }
}
