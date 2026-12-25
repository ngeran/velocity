// =============================================================================
// LcdControllerPanel.qml — DeepCool Mystique AIO LCD controller (TELEMETRY)
// =============================================================================
// The AIO control surface, embedded in the TELEMETRY cluster (the TELEMETRY +
// LCD tab hosts it directly — there is no standalone page). All state lives
// in LcdConfigService, so the panel survives tab swaps with its config intact
// (no local copies).
//
// Since S14 (2026-12-24) the panel is one hairline group of the fixed
// composition (the synced Card), laid out like a product sheet: the device
// figure on the left, and on the right its name and display switch, its link,
// then the controls — display mode, screen rotation, the pump state, and the
// four slot rows. Below 880 px the figure stacks above them. Controls are the
// documented primitives — CardToggle, ControlSeg, InfoStatRow, HudChip — on
// ThemeConfig tokens only; the HUD palette and the local segment / slot row
// that read it are gone.
//
// Honest-data substitutions (kept from the mock):
//   · CONNECTED 60Hz chip ↔ metrics.lcdPresent (pgrep probe) — OFFLINE dim chip
//   · LCD preview renders LIVE from the slot config (metricValue helpers)
//   · Pump tach is not measurable over this link → the FIXED 100% row. It is a
//     hairline chip with the text state: a bar holding a static full accent
//     fill while the display is on is a static bright fill (QD-OLED doctrine).
//   · The dashed halo that pulsed on hardware state alone is removed (draft
//     §5: it looped while the window was hidden). The rim-dot Canvas stays and
//     repaints only when its one ink changes — the display switch, or a theme
//     swap (the old Canvas kept stale colours through one).
//   · Display modes ship the three the daemon knows: cpu | gpu | gpu_focus
//
// The preview's smallest text is the value face at 10 px (the type floor);
// the main dial is Doto at 40 px, and its unit glyph is the value face — Doto
// never goes under Tokens.minDisplayPx.
//
// PUBLIC API:
//   property bool embedded   accepted, not rendered — the panel is one group
//                            at either size; kept for its one caller
// =============================================================================

import QtQuick
import QtQuick.Layouts
import "." as Components
import "../config" as Config
import "../services" as Services

Components.Card {
    id: root

    property bool embedded: false
    readonly property var lcd: Services.LcdConfigService
    readonly property var m: Services.HostBridge.metrics
    readonly property bool daemonUp: !!m && m.lcdPresent

    // ── geometry ─────────────────────────────────────────────────────────────
    // The figure beside its controls from this width; below it the figure
    // stacks above them (the page scrolls).
    readonly property bool wide: width >= 880
    readonly property int deviceSize: 216
    readonly property int screenSize: 180
    readonly property int rimInset: 10         // the dot rim sits between the screen and the bezel
    readonly property int stripTop: 36         // brand strip, from the screen's top edge
    readonly property int tripleBottom: 22     // the GPU / LOAD / RAM triple, from its bottom edge
    readonly property int dialPx: 40           // the Doto main dial (Tokens.minDisplayPx floor)

    function assignSlot(slot, key) {
        if (slot === "main") lcd.setMainTempSource(key)
        else if (slot === "gpu") lcd.setGpuTempSource(key)
        else if (slot === "usage") lcd.setUsageSource(key)
        else if (slot === "ram") lcd.setRamSource(key)
    }

    contentSpacing: Config.Tokens.spacingSm

    // ── micro-typography (the cluster's: CoreSystemPane has the same three) ─
    component Caption: Text {
        color: Config.ThemeConfig.colors.textDim
        font.family: Config.SettingsConfig.fontFamily
        font.pixelSize: Config.SettingsConfig.fontSizeSmall
        font.bold: true
        font.letterSpacing: 1
        font.capitalization: Font.AllUppercase
        elide: Text.ElideRight
    }
    component Figure: Text {
        color: Config.ThemeConfig.colors.text
        font.family: Config.ControlConfig.fontNerd
        font.pixelSize: Config.SettingsConfig.fontSizeLabel
        font.bold: true
        font.features: { "tnum": 1 }
        elide: Text.ElideRight
    }
    // The synced DotRule laid out; `visible` must stay independent of the
    // laid-out width (a layout never sizes an invisible item).
    component Leader: Components.DotRule {
        visible: true
        opacity: width >= 8 ? 1 : 0
        Layout.fillWidth: true
        Layout.minimumWidth: 0
        dotColor: Config.ThemeConfig.colors.outlineVariant
    }
    // The ONE card switch, on the token hooks (primary = a control state).
    component Toggle: Components.CardToggle {
        accentColor: Config.ThemeConfig.colors.primary
        textColor: Config.ThemeConfig.colors.text
        outlineColor: Config.ThemeConfig.colors.outlineVariant
    }

    // =========================================================================
    // BODY — the device figure | its name, link and controls
    // =========================================================================
    GridLayout {
        Layout.fillWidth: true
        columns: root.wide ? 3 : 1
        columnSpacing: Config.Tokens.spacingMd
        rowSpacing: Config.Tokens.spacingMd

        // ── the figure ───────────────────────────────────────────────────
        ColumnLayout {
            Layout.preferredWidth: root.deviceSize
            Layout.minimumWidth: root.deviceSize
            Layout.maximumWidth: root.deviceSize
            Layout.fillHeight: true
            Layout.alignment: root.wide ? Qt.AlignLeft : Qt.AlignHCenter
            spacing: Config.Tokens.spacingXs

            Item {
                id: device
                Layout.alignment: Qt.AlignHCenter
                Layout.preferredWidth: root.deviceSize
                Layout.preferredHeight: root.deviceSize

                // the bezel
                Rectangle {
                    anchors.fill: parent
                    radius: width / 2
                    color: "transparent"
                    border.color: Config.ThemeConfig.colors.outlineVariant
                    border.width: 4
                }

                // dot rim — the cluster's gauge language (HudDotRing): 40
                // dots on the bezel, the accent while the display runs, the
                // dim LED track otherwise. Static: repaints on its one ink.
                Canvas {
                    id: rimDots
                    anchors.fill: parent
                    property color ink: root.lcd.lcdEnabled ? Config.ThemeConfig.colors.accent
                                                            : Config.ThemeConfig.tint(Config.ThemeConfig.colors.text, 0.20)
                    onInkChanged: requestPaint()
                    onWidthChanged: requestPaint()
                    onPaint: {
                        var ctx = getContext("2d")
                        ctx.reset()
                        var N = 40
                        var r = width / 2 - root.rimInset
                        for (var i = 0; i < N; i++) {
                            var ang = -Math.PI / 2 + 2 * Math.PI * i / N
                            ctx.beginPath()
                            ctx.arc(width / 2 + r * Math.cos(ang),
                                    height / 2 + r * Math.sin(ang), 2.3, 0, 2 * Math.PI)
                            ctx.fillStyle = rimDots.ink
                            ctx.fill()
                        }
                    }
                    Component.onCompleted: requestPaint()
                }

                // the screen itself — rotation mirrors the device config
                Rectangle {
                    id: screen
                    anchors.centerIn: parent
                    width: root.screenSize
                    height: root.screenSize
                    radius: width / 2
                    color: Config.ThemeConfig.colors.background
                    border.color: Config.ThemeConfig.colors.outline
                    border.width: 1
                    rotation: root.lcd.rotation
                    clip: true

                    // anchored layers, not a ColumnLayout: the main
                    // readout must sit exactly mid-circle no matter how
                    // tall the strips run
                    Row {
                        anchors { top: parent.top; topMargin: root.stripTop
                                  horizontalCenter: parent.horizontalCenter }
                        spacing: Config.Tokens.spacingMd
                        Figure {
                            text: "DEEPCOOL"
                            font.pixelSize: Config.ControlConfig.fontSmall
                            font.letterSpacing: 1
                            color: Config.ThemeConfig.colors.textDim
                        }
                        Figure {
                            text: root.lcd.lcdEnabled ? "PUMP 100%" : "OFF"
                            font.pixelSize: Config.ControlConfig.fontSmall
                            font.letterSpacing: 1
                            color: root.lcd.lcdEnabled ? Config.ThemeConfig.colors.text
                                                        : Config.ThemeConfig.colors.textDim
                        }
                    }

                    // the main dial — dead center of the circle. The unit
                    // glyph splits off the digits so the number itself
                    // centers exactly over MAIN (a trailing degree sign in
                    // the string would shift the digit group left of center).
                    Column {
                        id: mainReadout
                        anchors { centerIn: parent; verticalCenterOffset: -Config.Tokens.spacingXs }
                        spacing: Config.Tokens.spacingXs
                        readonly property string full: root.lcd.metricValue(root.lcd.mainTempSource)
                        // only a real unit glyph splits off; a plain reading
                        // (or the em dash) stays whole
                        readonly property string unit: {
                            var u = full.charAt(full.length - 1)
                            return (u === "\u00B0" || u === "%") ? u : ""
                        }
                        readonly property string digits: unit !== "" ? full.substring(0, full.length - 1) : full
                        Row {
                            anchors.horizontalCenter: parent.horizontalCenter
                            spacing: Config.Tokens.spacingXs
                            Text {
                                id: dial
                                text: mainReadout.digits
                                color: Config.ThemeConfig.colors.text
                                font.family: Config.Tokens.fontDisplay
                                font.bold: true
                                font.pixelSize: root.dialPx
                            }
                            Text {
                                text: mainReadout.unit
                                anchors.baseline: dial.baseline
                                color: Config.ThemeConfig.colors.textDim
                                font.family: Config.ControlConfig.fontNerd
                                font.bold: true
                                font.pixelSize: Config.SettingsConfig.fontSizeLabel
                                font.features: { "tnum": 1 }
                            }
                        }
                        Figure {
                            anchors.horizontalCenter: parent.horizontalCenter
                            text: "MAIN"
                            font.pixelSize: Config.ControlConfig.fontSmall
                            font.letterSpacing: 1
                            color: Config.ThemeConfig.colors.textDim
                        }
                    }

                    // bottom triple: gpu · usage · ram slots
                    Column {
                        anchors { bottom: parent.bottom; bottomMargin: root.tripleBottom
                                  horizontalCenter: parent.horizontalCenter }
                        spacing: Config.Tokens.spacingXs
                        Rectangle {
                            anchors.horizontalCenter: parent.horizontalCenter
                            width: 116; height: 1
                            color: Config.ThemeConfig.colors.outlineVariant
                        }
                        Row {
                            anchors.horizontalCenter: parent.horizontalCenter
                            spacing: Config.Tokens.spacingLg
                            Repeater {
                                model: [
                                    { cap: "GPU", src: root.lcd.gpuTempSource },
                                    { cap: "LOAD", src: root.lcd.usageSource },
                                    { cap: "RAM", src: root.lcd.ramSource }
                                ]
                                delegate: Column {
                                    property var cell: modelData
                                    spacing: 0
                                    Figure {
                                        anchors.horizontalCenter: parent.horizontalCenter
                                        text: cell.cap
                                        font.pixelSize: Config.ControlConfig.fontSmall
                                        font.letterSpacing: 1
                                        color: Config.ThemeConfig.colors.textDim
                                    }
                                    Figure {
                                        anchors.horizontalCenter: parent.horizontalCenter
                                        text: root.lcd.metricValue(cell.src)
                                        font.pixelSize: Config.ControlConfig.fontSmall
                                    }
                                }
                            }
                        }
                    }
                }
            }

            Components.SectionHeader {
                Layout.fillWidth: true
                title: "LCD PREVIEW"
                value: root.daemonUp && root.lcd.lcdEnabled ? "LIVE 60FPS" : ""
            }
        }

        // the rule between the figure and everything said about it
        Rectangle {
            visible: root.wide
            Layout.preferredWidth: 1
            Layout.fillHeight: true
            color: Config.ThemeConfig.colors.outlineVariant
        }

        // ── name · link · controls ───────────────────────────────────────
        ColumnLayout {
            Layout.fillWidth: true
            Layout.minimumWidth: 0
            Layout.fillHeight: true
            spacing: Config.Tokens.spacingXs

            // the controller's name and the display switch
            RowLayout {
                Layout.fillWidth: true
                spacing: Config.Tokens.spacingSm
                Text {
                    text: "DEEPCOOL MYSTIQUE // AIO LCD CONTROLLER"
                    color: Config.ThemeConfig.colors.text
                    font.family: Config.SettingsConfig.fontFamily
                    font.pixelSize: Config.SettingsConfig.fontSizeLabel
                    font.bold: true
                    font.letterSpacing: 1
                    elide: Text.ElideRight
                    Layout.minimumWidth: 0
                    // Rounded up: a fractional implicitWidth (letterSpacing)
                    // would hand the Text a width one pixel under its text,
                    // and it would elide.
                    Layout.maximumWidth: Math.ceil(implicitWidth)
                    Layout.fillWidth: true
                }
                Leader { }
                Caption { text: "AIO DISPLAY" }
                Toggle {
                    checked: root.lcd.lcdEnabled
                    onToggled: root.lcd.setEnabled(!root.lcd.lcdEnabled)
                }
                Figure {
                    text: root.lcd.lcdEnabled ? "ENABLED" : "DISABLED"
                    font.pixelSize: Config.ControlConfig.fontSmall
                    color: root.lcd.lcdEnabled ? Config.ThemeConfig.colors.text : Config.ThemeConfig.colors.textDim
                }
                Row {
                    spacing: Config.Tokens.spacingXs
                    Components.ControlSeg { text: "\u00B0C"; active: root.lcd.unit === "C"; onChosen: root.lcd.setUnit("C") }
                    Components.ControlSeg { text: "\u00B0F"; active: root.lcd.unit === "F"; onChosen: root.lcd.setUnit("F") }
                }
            }

            // the link, the panel, the config file and the daemon's state
            RowLayout {
                Layout.fillWidth: true
                spacing: Config.Tokens.spacingXs
                Components.HudChip {
                    text: root.daemonUp ? "CONNECTED 60HZ" : "OFFLINE"
                    accent: root.daemonUp ? Config.ThemeConfig.colors.success : Config.ThemeConfig.colors.textDim
                }
                Components.HudChip {
                    text: "2.8\" TFT 640\u00D7480"
                    accent: Config.ThemeConfig.colors.textDim
                }
                Caption { text: "PATH" }
                Figure {
                    text: root.lcd.cfgPath
                    font.pixelSize: Config.ControlConfig.fontSmall
                    color: Config.ThemeConfig.tint(Config.ThemeConfig.colors.text, 0.70)
                    elide: Text.ElideMiddle
                    Layout.fillWidth: true
                    Layout.minimumWidth: 0
                }
                Caption { text: "DAEMON" }
                Figure {
                    text: root.daemonUp ? "SYNCED" : "NOT RUNNING"
                    font.pixelSize: Config.ControlConfig.fontSmall
                    color: root.daemonUp ? Config.ThemeConfig.colors.success : Config.ThemeConfig.colors.textDim
                }
            }

            // the name block ends; the controls begin
            Rectangle { Layout.fillWidth: true; Layout.preferredHeight: 1; color: Config.ThemeConfig.colors.outlineVariant }

            // LCD DISPLAY MODE | SCREEN ROTATION | AIO PUMP
            RowLayout {
                Layout.fillWidth: true
                spacing: Config.Tokens.spacingLg
                ColumnLayout {
                    Layout.fillWidth: true
                    Layout.minimumWidth: 0
                    spacing: Config.Tokens.spacingXs
                    Components.SectionHeader {
                        Layout.fillWidth: true
                        title: "LCD DISPLAY MODE"
                        // a note, while the column is wide enough to keep it
                        // beside the label; the stacked layout drops it
                        Caption { visible: root.wide; text: "QUICKSHELL PROFILE" }
                    }
                    Row {
                        spacing: Config.Tokens.spacingXs
                        Components.ControlSeg { text: "CPU";    active: root.lcd.mode === "cpu";       onChosen: root.lcd.setMode("cpu") }
                        Components.ControlSeg { text: "GPU";    active: root.lcd.mode === "gpu";       onChosen: root.lcd.setMode("gpu") }
                        Components.ControlSeg { text: "GFOCUS"; active: root.lcd.mode === "gpu_focus"; onChosen: root.lcd.setMode("gpu_focus") }
                    }
                }
                ColumnLayout {
                    Layout.preferredWidth: 200
                    spacing: Config.Tokens.spacingXs
                    Components.SectionHeader { Layout.fillWidth: true; title: "SCREEN ROTATION" }
                    Row {
                        spacing: Config.Tokens.spacingXs
                        Repeater {
                            model: [0, 90, 180, 270]
                            delegate: Components.ControlSeg {
                                property int deg: modelData
                                text: deg + "\u00B0"
                                active: root.lcd.rotation === deg
                                onChosen: root.lcd.setRotation(deg)
                            }
                        }
                    }
                }
                ColumnLayout {
                    Layout.preferredWidth: 120
                    spacing: Config.Tokens.spacingXs
                    Components.SectionHeader { Layout.fillWidth: true; title: "AIO PUMP" }
                    // the pump state: a hairline and a text, never a fill
                    Components.HudChip {
                        text: root.lcd.lcdEnabled ? "FIXED 100%" : "OFF"
                        accent: root.lcd.lcdEnabled ? Config.ThemeConfig.colors.text : Config.ThemeConfig.colors.textDim
                    }
                }
            }

            // TELEMETRY SLOT ASSIGNMENT: label · leader · live value · sources
            ColumnLayout {
                Layout.fillWidth: true
                spacing: Config.Tokens.spacingXs
                Components.SectionHeader {
                    Layout.fillWidth: true
                    title: "TELEMETRY SLOT ASSIGNMENT"
                    Caption { text: "LIVE BINDINGS" }
                }
                Components.InfoStatRow {
                    Layout.fillWidth: true; rule: true
                    label: "MAIN DIAL"
                    value: root.lcd.metricValue(root.lcd.mainTempSource)
                    Row {
                        spacing: Config.Tokens.spacingXs
                        Components.ControlSeg { text: "CPU";   active: root.lcd.mainTempSource === "cpu_temp";     onChosen: root.assignSlot("main", "cpu_temp") }
                        Components.ControlSeg { text: "GPU";   active: root.lcd.mainTempSource === "gpu_temp";     onChosen: root.assignSlot("main", "gpu_temp") }
                        Components.ControlSeg { text: "COOL";  active: root.lcd.mainTempSource === "coolant_temp"; onChosen: root.assignSlot("main", "coolant_temp") }
                        Components.ControlSeg { text: "NVME";  active: root.lcd.mainTempSource === "nvme_temp";    onChosen: root.assignSlot("main", "nvme_temp") }
                    }
                }
                Components.InfoStatRow {
                    Layout.fillWidth: true; rule: true
                    label: "SUB 1 \u00B7 GPU"
                    value: root.lcd.metricValue(root.lcd.gpuTempSource)
                    Row {
                        spacing: Config.Tokens.spacingXs
                        Components.ControlSeg { text: "GPU";   active: root.lcd.gpuTempSource === "gpu_temp";     onChosen: root.assignSlot("gpu", "gpu_temp") }
                        Components.ControlSeg { text: "CPU";   active: root.lcd.gpuTempSource === "cpu_temp";     onChosen: root.assignSlot("gpu", "cpu_temp") }
                        Components.ControlSeg { text: "NVME";  active: root.lcd.gpuTempSource === "nvme_temp";    onChosen: root.assignSlot("gpu", "nvme_temp") }
                    }
                }
                Components.InfoStatRow {
                    Layout.fillWidth: true; rule: true
                    label: "SUB 2 \u00B7 USAGE"
                    value: root.lcd.metricValue(root.lcd.usageSource)
                    Row {
                        spacing: Config.Tokens.spacingXs
                        Components.ControlSeg { text: "CPU";   active: root.lcd.usageSource === "cpu_usage";     onChosen: root.assignSlot("usage", "cpu_usage") }
                        Components.ControlSeg { text: "GPU";   active: root.lcd.usageSource === "gpu_usage";     onChosen: root.assignSlot("usage", "gpu_usage") }
                    }
                }
                Components.InfoStatRow {
                    Layout.fillWidth: true; rule: true
                    label: "SUB 3 \u00B7 MEM"
                    value: root.lcd.metricValue(root.lcd.ramSource)
                    Row {
                        spacing: Config.Tokens.spacingXs
                        Components.ControlSeg { text: "RAM";   active: root.lcd.ramSource === "ram_pct";      onChosen: root.assignSlot("ram", "ram_pct") }
                        Components.ControlSeg { text: "SWAP";  active: root.lcd.ramSource === "swap_pct";     onChosen: root.assignSlot("ram", "swap_pct") }
                        Components.ControlSeg { text: "DISK";  active: root.lcd.ramSource === "disk_pct";     onChosen: root.assignSlot("ram", "disk_pct") }
                    }
                }
            }

            Item { Layout.fillHeight: true }
        }
    }

    // =========================================================================
    // FOOTER — the daemon line
    // =========================================================================
    Rectangle { Layout.fillWidth: true; Layout.preferredHeight: 1; color: Config.ThemeConfig.colors.outlineVariant }
    RowLayout {
        Layout.fillWidth: true
        spacing: Config.Tokens.spacingSm
        Text {
            text: root.daemonUp
                  ? "QUICKSHELL DAEMON ACTIVE \u00B7 CHANGES AUTO-APPLIED IN REALTIME"
                  : "DAEMON NOT RUNNING \u00B7 CONFIG PERSISTS \u2014 PICKED UP ON NEXT deepcool-py START"
            color: Config.ThemeConfig.colors.textDim
            font.family: Config.SettingsConfig.fontFamily
            font.pixelSize: Config.SettingsConfig.fontSizeSmall
            elide: Text.ElideRight
            Layout.fillWidth: true
            Layout.minimumWidth: 0
        }
        Text {
            text: "DRIVER: HID-DEEPCOOL-MYSTIQUE"
            color: Config.ThemeConfig.colors.textDim
            font.family: Config.SettingsConfig.fontFamily
            font.pixelSize: Config.SettingsConfig.fontSizeSmall
        }
    }
}
