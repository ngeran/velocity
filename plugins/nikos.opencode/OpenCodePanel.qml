// =============================================================================
// nikos.opencode — tabbed control center panel (plugin api 2)
// =============================================================================
// Four focused views:
//   0. USAGE  — sessions, steps, token totals, cache hit %, 7d activity, models
//   1. Z.AI   — Z.ai coding-plan quota windows, peak multiplier & key install
//   2. MCP    — per-server call counts + live hot-reload switches (opencode.jsonc)
//   3. SKILLS — <available_skills> token budget, usage counts, instant switches
// =============================================================================
import QtQuick
import QtQuick.Layouts
import qs.Ui
import "lib/opencode.mjs" as OC

ColumnLayout {
    id: panel

    property var ctx: null
    property bool popupOpen: false
    readonly property var svc: ctx ? ctx.service : null
    readonly property var status: svc ? svc.status : OC.normalizeStatus({})
    readonly property var summary: status.summary
    readonly property var usage: status.usage
    readonly property bool loading: svc ? svc.loading : false
    readonly property string pendingKey: svc ? svc.pendingKey : ""
    readonly property string errorText: svc ? svc.errorText : ""
    readonly property int days: svc ? svc.days : 7
    readonly property var colors: ctx && ctx.theme ? ctx.theme.colors : ({})
    readonly property var bar: ctx ? ctx.bar : null
    readonly property var zaiPart: ctx && typeof ctx.part === "function" ? ctx.part("zai-usage") : null

    property int activeTab: 0
    property string skillFilter: "all"
    property double nowSec: Math.floor(new Date().getTime() / 1000)
    // Latch once the Z.AI tab is opened so switching tabs keeps the host part
    // warm instead of tearing it down and recreating it.
    property bool _zaiLoaded: false

    readonly property var filteredSkills: OC.filterSkills(status.skills, skillFilter)
    readonly property var dailyBars: OC.dailyBars(usage.daily)

    onPopupOpenChanged: {
        if (popupOpen) panel.nowSec = Math.floor(new Date().getTime() / 1000)
    }
    onActiveTabChanged: {
        if (activeTab === 1 && zaiPart !== null) _zaiLoaded = true
    }
    onZaiPartChanged: {
        if (activeTab === 1 && zaiPart !== null) _zaiLoaded = true
    }

    spacing: 10

    function col(name, fallback) {
        return colors && colors[name] ? colors[name] : fallback
    }
    function alpha(color, a) {
        return ctx && ctx.theme ? ctx.theme.withAlpha(color, a) : color
    }
    function px(n) {
        return bar ? Math.round(bar.uiScale * n) : n
    }
    function fontFamily() {
        return bar ? bar.fontFamily : "monospace"
    }

    Timer {
        interval: 30000
        repeat: true
        running: panel.popupOpen
        onTriggered: panel.nowSec = Math.floor(new Date().getTime() / 1000)
    }

    component Label: Text {
        font.family: panel.fontFamily()
        font.pixelSize: panel.px(10)
        color: panel.col("textDim", "#888")
    }

    component ChipButton: Rectangle {
        id: chip
        property string text: ""
        property bool selected: false
        signal clicked()

        implicitWidth: chipTxt.implicitWidth + 18
        implicitHeight: 24
        radius: 5
        color: chip.selected
            ? panel.alpha(panel.col("accent", "#00dce5"), 0.18)
            : (chipMouse.containsMouse ? panel.alpha(panel.col("text", "#ddd"), 0.08) : "transparent")
        border.width: 1
        border.color: chip.selected
            ? panel.col("accent", "#00dce5")
            : panel.alpha(panel.col("text", "#ddd"), 0.16)

        Text {
            id: chipTxt
            anchors.centerIn: parent
            text: chip.text
            font.family: panel.fontFamily()
            font.pixelSize: panel.px(9)
            font.bold: chip.selected
            font.letterSpacing: 1.2
            color: chip.selected ? panel.col("accent", "#00dce5") : panel.col("textDim", "#999")
        }

        MouseArea {
            id: chipMouse
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: chip.clicked()
        }
    }

    component Badge: Rectangle {
        id: bdg
        property string text: ""
        property color tone: panel.col("textDim", "#888")

        implicitWidth: bdgTxt.implicitWidth + 10
        implicitHeight: 16
        radius: 3
        color: panel.alpha(bdg.tone, 0.14)
        border.width: 1
        border.color: panel.alpha(bdg.tone, 0.35)

        Text {
            id: bdgTxt
            anchors.centerIn: parent
            text: bdg.text
            font.family: panel.fontFamily()
            font.pixelSize: panel.px(8)
            font.bold: true
            font.letterSpacing: 0.8
            color: bdg.tone
        }
    }

    component StatCard: Rectangle {
        id: card
        property string title: ""
        property string value: ""
        property string subtitle: ""
        property color valueColor: panel.col("text", "#eee")
        property int barValue: -1

        Layout.fillWidth: true
        implicitHeight: 62
        radius: 6
        color: panel.alpha(panel.col("surfaceVariant", "#222"), 0.45)
        border.width: 1
        border.color: panel.alpha(panel.col("text", "#ddd"), 0.12)

        ColumnLayout {
            anchors.fill: parent
            anchors.margins: 8
            spacing: 3

            Label {
                text: card.title
                font.pixelSize: panel.px(8)
                font.letterSpacing: 1.4
            }
            Text {
                text: card.value
                font.family: panel.fontFamily()
                font.pixelSize: panel.px(14)
                font.bold: true
                color: card.valueColor
            }
            SegmentTrack {
                visible: card.barValue >= 0
                Layout.fillWidth: true
                Layout.preferredHeight: 4
                value: card.barValue
                segments: 10
                accent: card.valueColor
                dimAlpha: 0.25
            }
            Label {
                visible: card.subtitle !== ""
                text: card.subtitle
                elide: Text.ElideRight
                Layout.fillWidth: true
                font.pixelSize: panel.px(8)
            }
        }
    }

    // ── top status summary ───────────────────────────────────────────────────
    RowLayout {
        Layout.fillWidth: true
        spacing: 8

        Rectangle {
            width: 7
            height: 7
            radius: 4
            color: panel.status.busySessions > 0
                ? panel.col("accent", "#00dce5")
                : panel.col("success", "#77dd99")
        }

        Label {
            text: panel.status.busySessions > 0
                ? ("ACTIVE (" + panel.status.busySessions + ")")
                : "READY"
            color: panel.status.busySessions > 0
                ? panel.col("accent", "#00dce5")
                : panel.col("success", "#77dd99")
            font.bold: true
            font.letterSpacing: 1.8
        }

        Label {
            text: "·  PROMPT ~" + OC.formatTokens(panel.summary.skillPromptTokens) + " TOK"
            color: panel.col("text", "#ddd")
        }

        Item { Layout.fillWidth: true }

        Label {
            text: panel.loading ? "SYNCING…"
                : OC.relativeTime(panel.status.ts, panel.nowSec).toUpperCase()
        }

        ChipButton {
            text: "REFRESH"
            selected: false
            onClicked: if (panel.svc) panel.svc.refresh()
        }
    }

    // ── error banner ─────────────────────────────────────────────────────────
    Rectangle {
        Layout.fillWidth: true
        Layout.preferredHeight: errLabel.implicitHeight + 14
        visible: panel.errorText !== ""
        radius: 6
        color: "transparent"
        border.width: 1
        border.color: panel.alpha(panel.col("error", "#ff4d4d"), 0.55)

        Text {
            id: errLabel
            anchors.fill: parent
            anchors.margins: 7
            text: panel.errorText
            wrapMode: Text.WrapAnywhere
            font.family: panel.fontFamily()
            font.pixelSize: panel.px(9)
            color: panel.col("error", "#ff4d4d")
        }
    }

    // ── tab bar ──────────────────────────────────────────────────────────────
    RowLayout {
        Layout.fillWidth: true
        spacing: 6

        ChipButton {
            text: "USAGE"
            selected: panel.activeTab === 0
            onClicked: panel.activeTab = 0
        }
        ChipButton {
            visible: panel.zaiPart !== null
            text: "Z.AI"
            selected: panel.activeTab === 1
            onClicked: panel.activeTab = 1
        }
        ChipButton {
            text: "MCP (" + panel.summary.mcpEnabled + "/" + panel.summary.mcpTotal + ")"
            selected: panel.activeTab === 2
            onClicked: panel.activeTab = 2
        }
        ChipButton {
            text: "SKILLS (" + panel.summary.skillsActive + "/" + panel.summary.skillsTotal + ")"
            selected: panel.activeTab === 3
            onClicked: panel.activeTab = 3
        }

        Item { Layout.fillWidth: true }

        Label {
            visible: panel.pendingKey !== ""
            text: "SAVING…"
            color: panel.col("accent", "#00dce5")
            font.bold: true
        }
    }

    Rectangle {
        Layout.fillWidth: true
        height: 1
        color: panel.alpha(panel.col("text", "#ddd"), 0.14)
    }

    // =========================================================================
    // TAB 0: USAGE
    // =========================================================================
    ColumnLayout {
        Layout.fillWidth: true
        visible: panel.activeTab === 0
        spacing: 10

        RowLayout {
            Layout.fillWidth: true
            spacing: 6

            Label { text: "WINDOW"; font.letterSpacing: 1.5 }
            Item { width: 4 }
            ChipButton { text: "TODAY"; selected: panel.days === 1;  onClicked: if (panel.svc) panel.svc.setDays(1) }
            ChipButton { text: "7D";    selected: panel.days === 7;  onClicked: if (panel.svc) panel.svc.setDays(7) }
            ChipButton { text: "30D";   selected: panel.days === 30; onClicked: if (panel.svc) panel.svc.setDays(30) }
            ChipButton { text: "ALL";   selected: panel.days === 0;  onClicked: if (panel.svc) panel.svc.setDays(0) }

            Item { Layout.fillWidth: true }

            Label {
                text: panel.usage.cost > 0
                    ? ("COST " + OC.formatCost(panel.usage.cost))
                    : (panel.usage.activeDays + " ACTIVE DAY" + (panel.usage.activeDays === 1 ? "" : "S"))
            }
        }

        // KPI row
        RowLayout {
            Layout.fillWidth: true
            spacing: 8

            StatCard {
                title: "SESSIONS"
                value: String(panel.usage.sessions)
                subtitle: panel.usage.subagents + " subagents"
            }
            StatCard {
                title: "STEPS"
                value: String(panel.usage.steps)
                subtitle: panel.usage.prompts + " prompts"
            }
            StatCard {
                title: "TOKENS"
                value: OC.formatTokens(panel.usage.tokens.total)
                subtitle: OC.formatTokens(panel.usage.tokens.input) + " in · " + OC.formatTokens(panel.usage.tokens.output) + " out"
                valueColor: panel.col("accent", "#00dce5")
            }
            StatCard {
                title: "CACHE HIT"
                value: OC.formatPercent(panel.usage.cacheHitPct)
                subtitle: OC.formatTokens(panel.usage.tokens.cacheRead) + " read"
                valueColor: panel.col("success", "#77dd99")
                barValue: Math.round(panel.usage.cacheHitPct)
            }
        }

        // 7-day activity bars
        ColumnLayout {
            Layout.fillWidth: true
            spacing: 4
            visible: panel.dailyBars.length > 0

            Label { text: "7-DAY ACTIVITY (STEPS)"; font.letterSpacing: 1.5 }

            Rectangle {
                Layout.fillWidth: true
                Layout.preferredHeight: 68
                radius: 6
                color: panel.alpha(panel.col("surfaceVariant", "#222"), 0.35)
                border.width: 1
                border.color: panel.alpha(panel.col("text", "#ddd"), 0.10)

                RowLayout {
                    anchors.fill: parent
                    anchors.margins: 8
                    spacing: 6

                    Repeater {
                        model: panel.dailyBars
                        delegate: ColumnLayout {
                            required property var modelData
                            Layout.fillWidth: true
                            Layout.fillHeight: true
                            spacing: 2

                            Label {
                                Layout.alignment: Qt.AlignHCenter
                                text: modelData.steps > 0 ? String(modelData.steps) : ""
                                font.pixelSize: panel.px(8)
                                color: panel.col("textDim", "#888")
                            }

                            Item {
                                Layout.fillWidth: true
                                Layout.fillHeight: true

                                Rectangle {
                                    anchors.bottom: parent.bottom
                                    anchors.horizontalCenter: parent.horizontalCenter
                                    width: Math.min(28, parent.width - 6)
                                    height: Math.max(2, Math.round(parent.height * (modelData.pct / 100)))
                                    radius: 2
                                    color: modelData.steps > 0
                                        ? panel.col("accent", "#00dce5")
                                        : panel.alpha(panel.col("textDim", "#666"), 0.25)
                                }
                            }

                            Label {
                                Layout.alignment: Qt.AlignHCenter
                                text: modelData.dayLabel + " " + modelData.shortDate.slice(3)
                                font.pixelSize: panel.px(8)
                            }
                        }
                    }
                }
            }
        }

        // Per-model breakdown
        ColumnLayout {
            Layout.fillWidth: true
            spacing: 5

            RowLayout {
                Layout.fillWidth: true
                spacing: 8
                Label { text: "MODEL"; Layout.fillWidth: true; font.letterSpacing: 1.4 }
                Label { text: "SHARE"; Layout.preferredWidth: 84; font.letterSpacing: 1.4 }
                Label { text: "STEPS"; Layout.preferredWidth: 52; horizontalAlignment: Text.AlignRight; font.letterSpacing: 1.4 }
                Label { text: "IN / OUT"; Layout.preferredWidth: 108; horizontalAlignment: Text.AlignRight; font.letterSpacing: 1.4 }
                Label { text: "CACHE"; Layout.preferredWidth: 56; horizontalAlignment: Text.AlignRight; font.letterSpacing: 1.4 }
            }

            Label {
                visible: panel.usage.models.length === 0
                text: "No assistant steps recorded in this window."
                Layout.topMargin: 4
            }

            Repeater {
                model: panel.usage.models.slice(0, 6)
                delegate: RowLayout {
                    required property var modelData
                    Layout.fillWidth: true
                    spacing: 8

                    Column {
                        Layout.fillWidth: true
                        spacing: 1
                        Text {
                            width: parent.width
                            text: modelData.id
                            elide: Text.ElideRight
                            font.family: panel.fontFamily()
                            font.pixelSize: panel.px(10)
                            font.bold: true
                            color: panel.col("text", "#eee")
                        }
                        Text {
                            width: parent.width
                            text: modelData.provider
                            elide: Text.ElideRight
                            font.family: panel.fontFamily()
                            font.pixelSize: panel.px(8)
                            color: panel.col("textDim", "#888")
                        }
                    }

                    SegmentTrack {
                        Layout.preferredWidth: 84
                        Layout.preferredHeight: 6
                        value: OC.modelSharePct(modelData, panel.usage.steps)
                        segments: 10
                        accent: panel.col("accent", "#00dce5")
                        dimAlpha: 0.22
                    }

                    Text {
                        Layout.preferredWidth: 52
                        horizontalAlignment: Text.AlignRight
                        text: String(modelData.steps)
                        font.family: panel.fontFamily()
                        font.pixelSize: panel.px(10)
                        color: panel.col("text", "#ddd")
                    }

                    Text {
                        Layout.preferredWidth: 108
                        horizontalAlignment: Text.AlignRight
                        text: OC.formatTokens(modelData.input) + " / " + OC.formatTokens(modelData.output)
                        font.family: panel.fontFamily()
                        font.pixelSize: panel.px(9)
                        color: panel.col("textDim", "#aaa")
                    }

                    Text {
                        Layout.preferredWidth: 56
                        horizontalAlignment: Text.AlignRight
                        text: OC.formatTokens(modelData.cacheRead)
                        font.family: panel.fontFamily()
                        font.pixelSize: panel.px(9)
                        color: panel.col("success", "#77dd99")
                    }
                }
            }
        }
    }

    // =========================================================================
    // TAB 1: Z.AI QUOTA (host-authored part via ctx.part("zai-usage"))
    // =========================================================================
    ColumnLayout {
        Layout.fillWidth: true
        visible: panel.activeTab === 1
        spacing: 8

        Loader {
            id: zaiLoader
            Layout.fillWidth: true
            active: panel._zaiLoaded && panel.zaiPart !== null
            sourceComponent: panel.zaiPart
            onLoaded: {
                if (item && "active" in item) {
                    item.active = Qt.binding(function() {
                        return panel.popupOpen && panel.activeTab === 1
                    })
                }
            }
            onStatusChanged: if (status === Loader.Error && panel.ctx)
                panel.ctx.log("zai-usage host part failed to load")
        }

        Label {
            visible: zaiLoader.status === Loader.Error
            Layout.fillWidth: true
            text: "Z.ai quota panel failed to load."
            color: panel.col("error", "#ff4d4d")
        }
    }

    // =========================================================================
    // TAB 2: MCP SERVERS
    // =========================================================================
    ColumnLayout {
        Layout.fillWidth: true
        visible: panel.activeTab === 2
        spacing: 8

        Label {
            Layout.fillWidth: true
            wrapMode: Text.WordWrap
            text: "Toggles write to ~/.config/opencode/opencode.jsonc and hot-reload in OpenCode. Matching Nix defaults clears the local override."
            font.pixelSize: panel.px(9)
        }

        Label {
            visible: panel.status.mcp.length === 0
            text: "No MCP servers configured."
        }

        Repeater {
            model: panel.status.mcp
            delegate: Rectangle {
                required property var modelData
                Layout.fillWidth: true
                implicitHeight: mcpRow.implicitHeight + 16
                radius: 6
                color: panel.alpha(panel.col("surfaceVariant", "#222"), 0.42)
                border.width: 1
                border.color: modelData.enabled
                    ? panel.alpha(panel.col("accent", "#00dce5"), 0.35)
                    : panel.alpha(panel.col("text", "#ddd"), 0.12)

                RowLayout {
                    id: mcpRow
                    anchors.fill: parent
                    anchors.margins: 8
                    spacing: 10

                    Column {
                        Layout.fillWidth: true
                        spacing: 3

                        Row {
                            spacing: 6
                            Text {
                                text: modelData.name
                                font.family: panel.fontFamily()
                                font.pixelSize: panel.px(11)
                                font.bold: true
                                color: modelData.enabled ? panel.col("text", "#eee") : panel.col("textDim", "#888")
                            }
                            Badge {
                                anchors.verticalCenter: parent.verticalCenter
                                text: modelData.overridden ? "OVERRIDE" : "NIX DEFAULT"
                                tone: modelData.overridden
                                    ? panel.col("warning", "#ffcc66")
                                    : panel.col("textDim", "#888")
                            }
                        }

                        Text {
                            width: parent.width
                            text: modelData.command
                            elide: Text.ElideRight
                            font.family: panel.fontFamily()
                            font.pixelSize: panel.px(8)
                            color: panel.col("textDim", "#888")
                        }
                    }

                    Column {
                        Layout.preferredWidth: 96
                        spacing: 2
                        Text {
                            width: parent.width
                            horizontalAlignment: Text.AlignRight
                            text: modelData.calls + "× calls"
                            font.family: panel.fontFamily()
                            font.pixelSize: panel.px(9)
                            color: modelData.calls > 0 ? panel.col("text", "#ddd") : panel.col("textDim", "#777")
                        }
                        Text {
                            width: parent.width
                            horizontalAlignment: Text.AlignRight
                            text: OC.relativeTime(modelData.lastUsed, panel.nowSec)
                            font.family: panel.fontFamily()
                            font.pixelSize: panel.px(8)
                            color: panel.col("textDim", "#888")
                        }
                    }

                    Switch {
                        ctx: panel.ctx
                        checked: modelData.enabled
                        interactive: panel.pendingKey === ""
                        onToggled: {
                            if (panel.svc) panel.svc.toggleMcp(modelData.name, !modelData.enabled)
                        }
                    }
                }
            }
        }
    }

    // =========================================================================
    // TAB 3: SKILLS
    // =========================================================================
    ColumnLayout {
        Layout.fillWidth: true
        visible: panel.activeTab === 3
        spacing: 8

        RowLayout {
            Layout.fillWidth: true
            spacing: 6

            ChipButton { text: "ALL";    selected: panel.skillFilter === "all";    onClicked: panel.skillFilter = "all" }
            ChipButton { text: "ACTIVE"; selected: panel.skillFilter === "active"; onClicked: panel.skillFilter = "active" }
            ChipButton { text: "UNUSED"; selected: panel.skillFilter === "unused"; onClicked: panel.skillFilter = "unused" }
            ChipButton { text: "OFF";    selected: panel.skillFilter === "off";    onClicked: panel.skillFilter = "off" }

            Item { Layout.fillWidth: true }

            Label {
                text: panel.summary.skillsActive + " auto · " + panel.summary.skillsManual + " manual · " + panel.summary.skillsDenied + " denied"
                font.pixelSize: panel.px(9)
            }
        }

        Flickable {
            id: skillScroll
            Layout.fillWidth: true
            Layout.preferredHeight: Math.min(340, Math.max(96, skillsCol.implicitHeight))
            contentWidth: width
            contentHeight: skillsCol.implicitHeight
            clip: true
            boundsBehavior: Flickable.StopAtBounds

            Column {
                id: skillsCol
                width: skillScroll.width
                spacing: 6

                Label {
                    visible: panel.filteredSkills.length === 0
                    text: "No skills match this filter."
                }

                Repeater {
                    model: panel.filteredSkills
                    delegate: Rectangle {
                        required property var modelData
                        width: skillsCol.width
                        implicitHeight: skillRow.implicitHeight + 12
                        radius: 5
                        color: panel.alpha(panel.col("surfaceVariant", "#222"), modelData.denied ? 0.22 : 0.40)
                        border.width: 1
                        border.color: modelData.autoInjected
                            ? panel.alpha(panel.col("text", "#ddd"), 0.14)
                            : panel.alpha(panel.col("text", "#ddd"), 0.08)

                        RowLayout {
                            id: skillRow
                            anchors.fill: parent
                            anchors.margins: 6
                            spacing: 8

                            Column {
                                Layout.fillWidth: true
                                spacing: 2

                                Row {
                                    spacing: 5
                                    Text {
                                        text: modelData.id
                                        font.family: panel.fontFamily()
                                        font.pixelSize: panel.px(10)
                                        font.bold: true
                                        color: modelData.denied
                                            ? panel.col("textDim", "#777")
                                            : panel.col("text", "#eee")
                                    }
                                    Badge {
                                        anchors.verticalCenter: parent.verticalCenter
                                        text: modelData.source.toUpperCase()
                                        tone: modelData.source === "nix"
                                            ? panel.col("accent", "#00dce5")
                                            : panel.col("textDim", "#888")
                                    }
                                    Badge {
                                        visible: modelData.manualOnly && !modelData.denied
                                        anchors.verticalCenter: parent.verticalCenter
                                        text: "MANUAL"
                                        tone: panel.col("success", "#77dd99")
                                    }
                                    Badge {
                                        visible: modelData.denied
                                        anchors.verticalCenter: parent.verticalCenter
                                        text: "DENIED"
                                        tone: panel.col("warning", "#ffcc66")
                                    }
                                }

                                Text {
                                    width: parent.width
                                    text: modelData.description
                                    elide: Text.ElideRight
                                    font.family: panel.fontFamily()
                                    font.pixelSize: panel.px(8)
                                    color: panel.col("textDim", "#888")
                                }
                            }

                            Column {
                                Layout.preferredWidth: 88
                                spacing: 1
                                Text {
                                    width: parent.width
                                    horizontalAlignment: Text.AlignRight
                                    text: modelData.tokens > 0 ? ("~" + modelData.tokens + " tok") : "0 tok"
                                    font.family: panel.fontFamily()
                                    font.pixelSize: panel.px(9)
                                    color: modelData.tokens > 0
                                        ? panel.col("accent", "#00dce5")
                                        : panel.col("success", "#77dd99")
                                }
                                Text {
                                    width: parent.width
                                    horizontalAlignment: Text.AlignRight
                                    text: modelData.calls + "× · " + OC.relativeTime(modelData.lastUsed, panel.nowSec)
                                    font.family: panel.fontFamily()
                                    font.pixelSize: panel.px(8)
                                    color: panel.col("textDim", "#888")
                                }
                            }

                            Switch {
                                ctx: panel.ctx
                                checked: !modelData.denied
                                interactive: panel.pendingKey === ""
                                onToggled: {
                                    if (panel.svc) panel.svc.toggleSkill(modelData.id, modelData.denied)
                                }
                            }
                        }
                    }
                }
            }
        }
    }
}
