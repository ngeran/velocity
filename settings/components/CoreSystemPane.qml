// =============================================================================
// CoreSystemPane.qml — TELEMETRY: the instrument cluster (the page body)
// =============================================================================
// The cluster on the fixed composition (S14, draft §3.3 / §4): hairline
// groups on the page background, datasheet rows, a tile grid. Top to bottom
// (the band letters are the ones the 2026-11-03 mock used):
//   [B] LOAD        50-segment LED CPU meter with its 0/50/100 axis
//   [C] HERO        GPU (ring, tiles, sub-engines, VRAM) | CPU + MEMORY
//                   (two rings, the clock rail, the pools, effective / uptime,
//                   swap)
//   [D] LCD         embedded DeepCool Mystique controller (LcdControllerPanel)
//   [E] PRECISION   CPU TEMP · PER-CORE · STORAGE · ENGINE quarters
//   [F] FOOTER      LOCAL TELEMETRY / 1S SAMPLE · UPDATED Ns AGO
//
// The pane keeps its natural height; nothing stretches or squeezes it. The
// tab's page scrolls where the card is too short for it (Q10). Below 860 px
// of page width the hero stacks and the quarters fall into two rows.
//
// INK (owner's rule, 2026-12-24): every instrument — the LED bands, the
// capacity rings, the meters — reads the theme's accent at normal values. The
// tier functions keep the thresholds the cluster always had and escalate to
// `warning`, then `error`, only there. Text stays `text`; it takes a tier
// colour only at a severity (tierText). No HudConfig member is read here.
//
// Every instrument keeps a fixed slot; a missing sensor renders an em dash
// and never shifts its neighbours. The rings carry no caption of their own:
// HudDotRing floors its at 7 px below 183 px of ring, more than the fixed
// composition has, so each ring's label is this file's 11 px Caption and the
// caption's facts live in the datasheet rows beside it.
//
// PUBLIC API: none — the pane fills its parent; implicitHeight is its
// content's.
// =============================================================================

import QtQuick
import QtQuick.Layouts
import "." as Components
import "../config" as Config
import "../services" as Services

ColumnLayout {
    id: root

    readonly property var m: Services.HostBridge.metrics

    readonly property int coreCount: Math.max(1, m.perCoreLoad.length)

    // ── geometry of the fixed composition ──────────────────────────────────
    // Two hero columns and four precision quarters in a row from this page
    // width; below it the hero stacks and the quarters fall into two rows.
    readonly property bool wide: width >= 860
    readonly property int bandHeight: 56          // the 50-segment band, as built
    readonly property int ringLarge: 128          // GPU
    readonly property int ringSmall: 112          // CPU and MEMORY
    readonly property int gaugeWidth: 96          // the meter column of a datasheet row
    readonly property int coreDot: 6              // per-core grid: one dot
    readonly property int coreRowGap: Config.Tokens.spacingXs
    readonly property int quarterRowGap: Config.Tokens.spacingMd   // the two stacked rows

    // ── gauge ink ───────────────────────────────────────────────────────────
    function loadTier(v) { return v >= 85 ? Config.ThemeConfig.colors.error : Config.ThemeConfig.colors.accent }
    function tempTier(t) { return t >= 90 ? Config.ThemeConfig.colors.error : t >= 75 ? Config.ThemeConfig.colors.warning : Config.ThemeConfig.colors.accent }
    function diskTier(p) { return p >= 85 ? Config.ThemeConfig.colors.error : Config.ThemeConfig.colors.accent }
    function swapTier(p) { return p > 50 ? Config.ThemeConfig.colors.warning : Config.ThemeConfig.colors.accent }
    // A tier colour on text: `text` while the tier is the accent, the
    // severity colour only when there is one. (The palette tokens are hex
    // strings in ThemeConfig.colors, a tier colour may arrive as either —
    // both go through Qt.color before they are compared.)
    function tierText(ink) {
        var a = Qt.color(Config.ThemeConfig.colors.accent)
        var c = Qt.color(ink)
        return c.r === a.r && c.g === a.g && c.b === a.b
               ? Config.ThemeConfig.colors.text : ink
    }
    // A reading vs. a missing one: `text` while the sensor answers, textDim
    // for the em dash and the idle words that stand in for it.
    function stateInk(reading) {
        return reading ? Config.ThemeConfig.colors.text : Config.ThemeConfig.colors.textDim
    }
    function driveLabel(mount) { return mount === "/" ? "SYSTEM" : (mount.split("/").pop() || mount) }
    // PCIe link rate: gen N is about 2.5 * 2^(N-1) GT/s per lane (gen 5 -> 32).
    function gtRate(gen) { return Math.round(2.5 * Math.pow(2, gen - 1) * 10) / 10 }

    // ── [F] "UPDATED Ns AGO" — resets whenever live telemetry ticks ────────
    readonly property string _sig: m.cpuUsage.toFixed(3)
    property int _agoSec: 0
    on_SigChanged: _agoSec = 0
    // T4.3: dashboard-gated too (SystemInfoTab's shown&&visible idiom) — the
    // age counter kept ticking behind the hidden window.
    Timer { interval: 1000; repeat: true; running: Config.SharedState.dashboardVisible && root.visible; onTriggered: root._agoSec++ }

    onVisibleChanged: if (visible) m.refreshUptime()

    spacing: Config.Tokens.spacingSm

    // =========================================================================
    // MICRO-TYPOGRAPHY (inline components)
    // =========================================================================
    // Caption: the word face, 11 px bold caps, textDim, 1 px tracking.
    component Caption: Text {
        color: Config.ThemeConfig.colors.textDim
        font.family: Config.SettingsConfig.fontFamily
        font.pixelSize: Config.SettingsConfig.fontSizeSmall
        font.bold: true
        font.letterSpacing: 1
        font.capitalization: Font.AllUppercase
        elide: Text.ElideRight
    }
    // Figure: the value face, bold, tabular numerals; 12 px unless a caller
    // names another size.
    component Figure: Text {
        color: Config.ThemeConfig.colors.text
        font.family: Config.ControlConfig.fontNerd
        font.pixelSize: Config.SettingsConfig.fontSizeLabel
        font.bold: true
        font.features: { "tnum": 1 }
        elide: Text.ElideRight
    }
    // Leader: the synced DotRule laid out. `visible` must stay independent of
    // the laid-out width — a layout never sizes an invisible item (DotRule's
    // own binding is `width > 0`). Two dots need 8 px; shorter: faded.
    component Leader: Components.DotRule {
        visible: true
        opacity: width >= 8 ? 1 : 0
        Layout.fillWidth: true
        Layout.minimumWidth: 0
        dotColor: Config.ThemeConfig.colors.outlineVariant
    }
    // Tile: a caption over a figure (the stat tile's first two lines).
    component Tile: ColumnLayout {
        id: tile
        property string caption: ""
        property string value: "\u2014"
        property color ink: Config.ThemeConfig.colors.text
        Layout.fillWidth: true
        spacing: Config.Tokens.spacingXs
        Caption { Layout.fillWidth: true; text: tile.caption }
        Figure { Layout.fillWidth: true; text: tile.value; color: tile.ink }
    }
    // MeterRow: a datasheet row whose trailing slot is a gauge, so every
    // meter in a column shares one right edge.
    component MeterRow: Components.InfoStatRow {
        id: meterRow
        property real level: 0
        property real ceiling: 100
        property color fill: Config.ThemeConfig.colors.accent
        rule: true
        Components.HudMeterBar {
            Layout.preferredWidth: root.gaugeWidth
            Layout.alignment: Qt.AlignVCenter
            barHeight: Config.Tokens.spacingXs
            value: meterRow.level
            maximum: meterRow.ceiling
            fill: meterRow.fill
        }
    }
    // Ring: a capacity ring over its label.
    component Ring: ColumnLayout {
        id: ring
        property real value: 0
        property string valueText: "0"
        property color ink: Config.ThemeConfig.colors.accent
        property int size: root.ringSmall
        property string caption: ""
        spacing: Config.Tokens.spacingXs
        Components.HudDotRing {
            Layout.preferredWidth: ring.size
            Layout.preferredHeight: ring.size
            Layout.alignment: Qt.AlignHCenter
            value: ring.value
            valueText: ring.valueText
            accent: ring.ink
        }
        Caption { Layout.alignment: Qt.AlignHCenter; text: ring.caption }
    }
    // Quarter: one cell of the precision row. Its content sits a spacingMd
    // off each neighbour, and a 1 px hairline (outlineVariant, the quietest
    // divider) runs along every edge it shares with one — out to the group's
    // own edge, so the rules meet it. The rules are the cell's own `data`,
    // never content: the default property carries the caller's rows.
    component Quarter: Item {
        id: quarter
        default property alias body: content.data
        property int index: 0
        readonly property bool firstInRow: root.wide ? index === 0 : (index % 2) === 0
        readonly property bool lastInRow:  root.wide ? index === 3 : (index % 2) === 1
        readonly property bool edgeRight:  root.wide ? index < 3 : (index % 2) === 0
        readonly property bool topRow:     root.wide || index < 2
        readonly property bool bottomRow:  root.wide || index >= 2
        readonly property bool edgeBelow:  !root.wide && index < 2
        // half of the gap between the two stacked rows
        readonly property int rowHalf: root.quarterRowGap / 2

        Layout.fillWidth: true
        Layout.preferredWidth: 1
        // every cell of the row is the row's full height, so unequal
        // quarters still share one top and one bottom for the rules
        Layout.fillHeight: true
        implicitWidth: content.implicitWidth
                      + (firstInRow ? 0 : Config.Tokens.spacingMd)
                      + (lastInRow ? 0 : Config.Tokens.spacingMd)
        implicitHeight: content.implicitHeight

        ColumnLayout {
            id: content
            anchors { left: parent.left; right: parent.right; top: parent.top }
            anchors.leftMargin: quarter.firstInRow ? 0 : Config.Tokens.spacingMd
            anchors.rightMargin: quarter.lastInRow ? 0 : Config.Tokens.spacingMd
            spacing: Config.Tokens.spacingSm
        }
        data: [
            Rectangle {
                visible: quarter.edgeRight
                anchors { right: parent.right; top: parent.top; bottom: parent.bottom }
                anchors.topMargin: quarter.topRow ? -Config.Tokens.spacingMd : -quarter.rowHalf
                anchors.bottomMargin: quarter.bottomRow ? -Config.Tokens.spacingMd : -quarter.rowHalf
                width: 1
                color: Config.ThemeConfig.colors.outlineVariant
            },
            Rectangle {
                visible: quarter.edgeBelow
                anchors { left: parent.left; right: parent.right; bottom: parent.bottom }
                anchors.leftMargin: quarter.firstInRow ? -Config.Tokens.spacingMd : 0
                anchors.rightMargin: quarter.lastInRow ? -Config.Tokens.spacingMd : 0
                anchors.bottomMargin: -quarter.rowHalf
                height: 1
                color: Config.ThemeConfig.colors.outlineVariant
            }
        ]
    }

    // =========================================================================
    // [B] LOAD — the 50-segment LED matrix: 50 segments 3 px apart, the
    //     midpoint tick at 25, 56 px tall. The band's geometry is its
    //     identity (Q15); only its width follows the group.
    // =========================================================================
    Components.Card {
        Layout.fillWidth: true
        contentSpacing: Config.Tokens.spacingXs

        Components.SectionHeader {
            Layout.fillWidth: true
            title: "CPU LOAD"
            Figure {
                text: root.m.cpuUsage.toFixed(1)
                font.pixelSize: Config.SettingsConfig.fontSizeTitle
                color: root.tierText(root.loadTier(root.m.cpuUsage))
                Layout.alignment: Qt.AlignBaseline
            }
            Figure {
                text: "%"
                font.pixelSize: Config.SettingsConfig.fontSizeSmall
                color: Config.ThemeConfig.colors.textDim
                Layout.alignment: Qt.AlignBaseline
            }
        }

        Components.HudLedBar {
            id: band
            Layout.fillWidth: true
            Layout.preferredHeight: root.bandHeight
            value: root.m.cpuUsage
            litColor: root.loadTier(root.m.cpuUsage)
            midpointIndex: 25
        }

        // the axis: 0 · 50 · 100, the 50 under the tick
        Item {
            Layout.fillWidth: true
            Layout.preferredHeight: axisLeft.implicitHeight
            Figure {
                id: axisLeft
                text: "0"
                font.pixelSize: Config.ControlConfig.fontSmall
                color: Config.ThemeConfig.colors.textDim
            }
            Figure {
                text: "50"
                font.pixelSize: Config.ControlConfig.fontSmall
                color: Config.ThemeConfig.colors.textDim
                anchors.verticalCenter: parent.verticalCenter
                anchors.horizontalCenter: parent.horizontalCenter
                anchors.horizontalCenterOffset: band.midpointIndex * (band.segW + band.segmentGap) - band.width / 2
            }
            Figure {
                text: "100"
                font.pixelSize: Config.ControlConfig.fontSmall
                color: Config.ThemeConfig.colors.textDim
                anchors.right: parent.right
            }
        }
    }

    // =========================================================================
    // [C] HERO — GPU | CPU + MEMORY. Two equal columns when the page is wide
    //     enough for both at their natural width; stacked below that.
    // =========================================================================
    GridLayout {
        Layout.fillWidth: true
        columns: root.wide ? 2 : 1
        columnSpacing: Config.Tokens.spacingSm
        rowSpacing: Config.Tokens.spacingSm

        // ── GPU ──────────────────────────────────────────────────────────
        Components.Card {
            Layout.fillWidth: true
            Layout.preferredWidth: 1
            Layout.fillHeight: true      // both columns are the taller one
            contentSpacing: Config.Tokens.spacingXs

            Components.SectionHeader {
                Layout.fillWidth: true
                title: "GPU"
                Components.HudChip {
                    text: root.m.gpuName !== "" ? root.m.gpuName.toUpperCase() : "NO GPU DETECTED"
                    accent: Config.ThemeConfig.colors.textDim
                }
            }

            // the ring hugs a two-column tile grid
            RowLayout {
                Layout.fillWidth: true
                Layout.topMargin: Config.Tokens.spacingXs   // a spacingSm off the header
                spacing: Config.Tokens.spacingMd
                Ring {
                    value: root.m.util
                    valueText: "" + Math.round(root.m.util)
                    ink: root.loadTier(root.m.util)
                    size: root.ringLarge
                    caption: "GPU UTIL"
                }
                GridLayout {
                    Layout.fillWidth: true
                    columns: 2
                    columnSpacing: Config.Tokens.spacingLg
                    rowSpacing: Config.Tokens.spacingXs
                    Tile { caption: "BUS"
                        value: root.m.gpuPcieGenMax > 0
                               ? "PCIE GEN" + root.m.gpuPcieGenMax
                                 + (root.m.gpuPcieWidth > 0 ? " \u00D7" + root.m.gpuPcieWidth : "")
                               : "\u2014"
                        ink: root.stateInk(root.m.gpuPcieGenMax > 0) }
                    Tile { caption: "RATE"
                        value: root.m.gpuPcieGenMax > 0 ? root.gtRate(root.m.gpuPcieGenMax) + " GT/S" : "\u2014"
                        ink: root.stateInk(root.m.gpuPcieGenMax > 0) }
                    Tile { caption: "TGP"
                        value: root.m.powerW > 0 ? root.m.powerW.toFixed(0) + " W" : "IDLE"
                        ink: root.stateInk(root.m.powerW > 0) }
                    Tile { caption: "LIMIT"
                        value: root.m.gpuPowerLimitW > 0 ? root.m.gpuPowerLimitW.toFixed(0) + " W" : "\u2014"
                        ink: root.stateInk(root.m.gpuPowerLimitW > 0) }
                    Tile { caption: "CORE TEMP"
                        value: root.m.temp > 0 ? root.m.temp.toFixed(0) + "\u00B0C" : "\u2014"
                        ink: root.m.temp > 0 ? root.tierText(root.tempTier(root.m.temp))
                                             : Config.ThemeConfig.colors.textDim }
                    Tile { caption: "FAN"
                        value: root.m.fanPct > 0 ? root.m.fanPct.toFixed(0) + "%" : "STOP 0DB"
                        ink: root.stateInk(root.m.fanPct > 0) }
                    Tile { caption: "CLOCK"
                        value: root.m.clockMHz > 0 ? Math.round(root.m.clockMHz) + " MHZ" : "\u2014"
                        ink: root.stateInk(root.m.clockMHz > 0) }
                }
            }

            // sub-engines (dmon) and VRAM: label · leader · value · gauge
            MeterRow { label: "SM \u00B7 CUDA";   value: root.m.gpuSmPct > 0 ? Math.round(root.m.gpuSmPct) + "%" : "IDLE"
                       level: root.m.gpuSmPct }
            MeterRow { label: "ENC \u00B7 AV1";   value: root.m.gpuEncPct > 0 ? Math.round(root.m.gpuEncPct) + "%" : "IDLE"
                       level: root.m.gpuEncPct }
            MeterRow { label: "DEC \u00B7 NVDEC"; value: root.m.gpuDecPct > 0 ? Math.round(root.m.gpuDecPct) + "%" : "IDLE"
                       level: root.m.gpuDecPct }
            MeterRow { label: "OFA \u00B7 FLOW"; value: root.m.gpuOfaPct > 0 ? Math.round(root.m.gpuOfaPct) + "%" : "IDLE"
                       level: root.m.gpuOfaPct }
            MeterRow { label: "VRAM"
                       value: root.m.vramUsedGB.toFixed(1) + " / " + root.m.vramTotalGB.toFixed(0) + " GB"
                       level: root.m.vramPct }

            Item { Layout.fillHeight: true }
        }

        // ── CPU + MEMORY ─────────────────────────────────────────────────
        Components.Card {
            Layout.fillWidth: true
            Layout.preferredWidth: 1
            Layout.fillHeight: true      // both columns are the taller one
            contentSpacing: Config.Tokens.spacingXs

            Components.SectionHeader {
                Layout.fillWidth: true
                title: "CPU \u00B7 MEMORY"
                Components.HudChip {
                    text: root.m.cpuModel !== "" ? root.m.cpuModel.toUpperCase() : "CPU"
                    accent: Config.ThemeConfig.colors.textDim
                }
            }

            // the ring pair with the clock rail to their right
            RowLayout {
                Layout.fillWidth: true
                Layout.topMargin: Config.Tokens.spacingXs   // a spacingSm off the header
                spacing: Config.Tokens.spacingMd
                Ring {
                    value: root.m.cpuUsage
                    valueText: "" + Math.round(root.m.cpuUsage)
                    ink: root.loadTier(root.m.cpuUsage)
                    caption: "CPU"
                }
                Ring {
                    value: root.m.ramPct
                    valueText: "" + Math.round(root.m.ramPct)
                    caption: "MEMORY"
                }
                ColumnLayout {
                    Layout.fillWidth: true
                    Layout.minimumWidth: 0
                    Layout.alignment: Qt.AlignVCenter
                    spacing: Config.Tokens.spacingXs
                    Components.InfoStatRow { Layout.fillWidth: true; rule: true
                        label: "RAM"; value: root.m.ramUsedGB.toFixed(1) + " / " + root.m.ramTotalGB.toFixed(1) + " GB" }
                    Components.InfoStatRow { Layout.fillWidth: true; rule: true
                        label: "MAX BOOST"; value: root.m.cpuMaxGhz.toFixed(2) + " GHZ" }
                    Components.InfoStatRow { Layout.fillWidth: true; rule: true
                        label: "THREADS"; value: "" + root.m.cpuThreads }
                    Components.InfoStatRow { Layout.fillWidth: true; rule: true
                        label: "GOVERNOR"; value: root.m.cpuGovernor !== "" ? root.m.cpuGovernor.toUpperCase() : "\u2014" }
                }
            }

            // memory pools, each against total RAM
            MeterRow { label: "ACTIVE ANON"; value: root.m.memActiveAnonGiB.toFixed(1) + " G"
                       level: root.m.memActiveAnonGiB; ceiling: root.m.ramTotalGB > 0 ? root.m.ramTotalGB : 1 }
            MeterRow { label: "PAGE CACHE"; value: root.m.memPageCacheGiB.toFixed(1) + " G"
                       level: root.m.memPageCacheGiB; ceiling: root.m.ramTotalGB > 0 ? root.m.ramTotalGB : 1 }
            MeterRow { label: "SLAB"; value: root.m.memSlabGiB.toFixed(1) + " G"
                       level: root.m.memSlabGiB; ceiling: root.m.ramTotalGB > 0 ? root.m.ramTotalGB : 1 }
            MeterRow { visible: root.m.zramUsedGB > 0.05; label: "ZRAM"
                       value: root.m.zramUsedGB.toFixed(1) + " G"
                              + (root.m.zramRatio > 0 ? " \u00B7 " + root.m.zramRatio.toFixed(1) + ":1" : "")
                       level: root.m.zramUsedGB; ceiling: root.m.ramTotalGB > 0 ? root.m.ramTotalGB : 1 }

            RowLayout {
                Layout.fillWidth: true
                Layout.topMargin: Config.Tokens.spacingXs   // a spacingSm off the pools
                spacing: Config.Tokens.spacingLg
                Components.InfoStatRow { Layout.fillWidth: true; Layout.preferredWidth: 1; rule: true
                    label: "EFFECTIVE"; value: root.m.cpuGhz.toFixed(2) + " GHZ" }
                Components.InfoStatRow { Layout.fillWidth: true; Layout.preferredWidth: 1; rule: true
                    label: "UPTIME"; value: root.m.uptime.toUpperCase() }
            }

            MeterRow { label: "SWAP"
                       value: root.m.swapUsedGB.toFixed(1) + "/" + root.m.swapTotalGB.toFixed(0) + " GB"
                       level: root.m.swapPct; fill: root.swapTier(root.m.swapPct) }

            Item { Layout.fillHeight: true }
        }
    }

    // =========================================================================
    // [D] LCD BAND — embedded Mystique controller (shared component; state
    //     lives in LcdConfigService so this and the standalone MYSTIQUE AIO
    //     pane always agree)
    // =========================================================================
    Components.LcdControllerPanel {
        Layout.fillWidth: true
        embedded: true
    }

    // =========================================================================
    // [E] PRECISION — CPU TEMP · PER-CORE · STORAGE · ENGINE
    // =========================================================================
    Components.Card {
        Layout.fillWidth: true
        contentSpacing: 0

        GridLayout {
            Layout.fillWidth: true
            columns: root.wide ? 4 : 2
            columnSpacing: 0
            rowSpacing: Config.Tokens.spacingMd

            // ── CPU TEMP: 14-seg 0–110°C scale, 90° marker ─────────────
            Quarter {
                index: 0
                Components.SectionHeader {
                    Layout.fillWidth: true
                    title: "CPU TEMP"
                    Figure {
                        text: root.m.cpuTemp > 0 ? root.m.cpuTemp.toFixed(0) : "\u2014"
                        font.pixelSize: Config.SettingsConfig.fontSizeTitle
                        color: root.m.cpuTemp > 0 ? root.tierText(root.tempTier(root.m.cpuTemp))
                                                  : Config.ThemeConfig.colors.textDim
                        Layout.alignment: Qt.AlignBaseline
                    }
                    Figure {
                        visible: root.m.cpuTemp > 0
                        text: "\u00B0C"
                        font.pixelSize: Config.SettingsConfig.fontSizeSmall
                        color: Config.ThemeConfig.colors.textDim
                        Layout.alignment: Qt.AlignBaseline
                    }
                }
                Components.HudLedBar {
                    id: tempBand
                    Layout.fillWidth: true
                    Layout.preferredHeight: 12
                    segments: 14
                    value: Math.min(110, root.m.cpuTemp) / 110 * 100
                    litColor: root.tempTier(root.m.cpuTemp)
                    midpointIndex: 11          // the 90 degree mark
                }
                Item {
                    Layout.fillWidth: true
                    Layout.preferredHeight: tempAxisLeft.implicitHeight
                    Figure {
                        id: tempAxisLeft
                        text: "0"
                        font.pixelSize: Config.ControlConfig.fontSmall
                        color: Config.ThemeConfig.colors.textDim
                    }
                    Figure {
                        text: "90"
                        font.pixelSize: Config.ControlConfig.fontSmall
                        color: Config.ThemeConfig.colors.text
                        anchors.verticalCenter: parent.verticalCenter
                        anchors.horizontalCenter: parent.horizontalCenter
                        anchors.horizontalCenterOffset: tempBand.midpointIndex * (tempBand.segW + tempBand.segmentGap) - tempBand.width / 2
                    }
                    Figure {
                        text: "110"
                        font.pixelSize: Config.ControlConfig.fontSmall
                        color: Config.ThemeConfig.colors.textDim
                        anchors.right: parent.right
                    }
                }
            }

            // ── PER-CORE: the 16×8 thread columns, lit from the bottom ──
            Quarter {
                index: 1
                Components.SectionHeader {
                    Layout.fillWidth: true
                    title: "PER-CORE LOAD"
                    value: root.coreCount + " THREADS"
                }
                // Column spacing stretches with the quarter's width; the
                // dots and the row spacing stay put.
                Item {
                    Layout.fillWidth: true
                    Layout.preferredHeight: 8 * root.coreDot + 7 * root.coreRowGap
                    Grid {
                        anchors.horizontalCenter: parent.horizontalCenter
                        anchors.verticalCenter: parent.verticalCenter
                        columns: 16
                        // the well's width, never the grid's own (that would
                        // feed the spacing back into the width)
                        columnSpacing: Math.max(3, Math.min(14, (parent.width - 16 * root.coreDot) / 15))
                        rowSpacing: root.coreRowGap
                        Repeater {
                            model: 128
                            Rectangle {
                                readonly property int col: index % 16
                                readonly property int row: Math.floor(index / 16)
                                readonly property real _load: root.m.perCoreLoad.length > col
                                                              ? root.m.perCoreLoad[col] : 0
                                readonly property int lit: Math.round(_load / 100 * 8)
                                width: root.coreDot; height: root.coreDot; radius: root.coreDot / 2
                                color: (7 - row) < lit && _load > 1
                                       ? root.loadTier(_load)
                                       : Config.ThemeConfig.tint(Config.ThemeConfig.colors.text, 0.20)
                            }
                        }
                    }
                }
            }

            // ── STORAGE: the top three filesystems ──────────────────────
            Quarter {
                index: 2
                Components.SectionHeader {
                    Layout.fillWidth: true
                    title: "STORAGE"
                }
                Repeater {
                    model: root.m.disks.length > 3 ? root.m.disks.slice(0, 3) : root.m.disks
                    delegate: MeterRow {
                        required property var modelData
                        Layout.fillWidth: true
                        label: root.driveLabel(modelData.mount)
                        value: Math.round(modelData.pct) + "%"
                        level: modelData.pct
                        fill: root.diskTier(modelData.pct)
                    }
                }
            }

            // ── ENGINE: board sensors + the dominant GPU process ───────
            Quarter {
                index: 3
                Components.SectionHeader {
                    Layout.fillWidth: true
                    title: "ENGINE"
                }
                Components.InfoStatRow { Layout.fillWidth: true; rule: true
                    label: "COOLANT"
                    value: root.m.coolantAvailable ? root.m.coolantTemp.toFixed(0) + "\u00B0C" : "\u2014" }
                Components.InfoStatRow { Layout.fillWidth: true; rule: true
                    label: "NVME"
                    value: root.m.nvmeTemp > 0 ? root.m.nvmeTemp.toFixed(0) + "\u00B0C" : "\u2014" }
                // the process readout: a hairline box, never a fill
                Rectangle {
                    visible: root.m.processes.length > 0
                    Layout.fillWidth: true
                    Layout.preferredHeight: 22
                    radius: 0
                    color: "transparent"
                    border.color: Config.ThemeConfig.colors.outlineVariant
                    border.width: 1
                    RowLayout {
                        anchors.fill: parent
                        anchors.leftMargin: Config.Tokens.spacingSm
                        anchors.rightMargin: Config.Tokens.spacingSm
                        spacing: Config.Tokens.spacingSm
                        Figure { text: "01"; font.pixelSize: Config.ControlConfig.fontSmall
                                 color: Config.ThemeConfig.colors.textDim }
                        Figure { text: root.m.processes.length > 0 ? root.m.processes[0].name : "\u2014"
                                 Layout.fillWidth: true; Layout.minimumWidth: 0 }
                        Figure { text: root.m.processes.length > 0 ? root.m.processes[0].memMiB.toFixed(0) + " MIB" : "\u2014"
                                 font.pixelSize: Config.ControlConfig.fontSmall }
                    }
                }
                Caption {
                    visible: root.m.processes.length === 0
                    text: "NO ACTIVE GPU PROCESSES"
                }
            }
        }
    }

    // =========================================================================
    // [F] FOOTER — provenance · freshness (the closing line)
    // =========================================================================
    RowLayout {
        Layout.fillWidth: true
        spacing: Config.Tokens.spacingSm
        Caption { text: "LOCAL TELEMETRY / 1S SAMPLE" }
        Leader { }
        Figure {
            text: "UPDATED " + root._agoSec + "S AGO"
            font.pixelSize: Config.ControlConfig.fontSmall
            color: root._agoSec > 5 ? Config.ThemeConfig.colors.warning : Config.ThemeConfig.colors.textDim
        }
    }
}
