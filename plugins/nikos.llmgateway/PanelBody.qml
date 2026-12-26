// =============================================================================
// nikos.llmgateway — popup body
// =============================================================================
// Three blocks, top to bottom: the unit picture (state, uptime, health), the actions
// (Start / Stop / Restart, each enabled only where it can succeed) and the dashboard
// link. Everything shown comes from LlmGatewayService; the one thing this file does
// on its own is open the dashboard URL in the browser — the admin token is asked for
// there, never here.
//
// THEME-AWARE: every colour flows through ctx.theme — token lookups via _c(),
// translucency via ctx.theme.withAlpha. Literal colours are pre-ctx fallbacks only.
// =============================================================================
import QtQuick
import QtQuick.Layouts
import "lib/glyphs.mjs" as G
import "lib/model.mjs" as Model
import "." as Gateway

ColumnLayout {
    id: body

    // ctx is the only thing the Loader injects; the body talks to the service directly.
    property var ctx: null
    readonly property var svc: Gateway.LlmGatewayService

    // ── scale & type (from the bar's ctx, with pre-ctx fallbacks) ────────────
    readonly property real scaleFactor: ctx && ctx.bar ? ctx.bar.contentScale : 1
    readonly property string fontBody: ctx && ctx.bar ? ctx.bar.fontFamily : "Space Grotesk"
    readonly property string fontNerd: ctx && ctx.bar ? ctx.bar.fontNerd : "JetBrainsMono Nerd Font"
    readonly property int sizeLabel: ctx && ctx.bar ? ctx.bar.fontSizeLabel : 11
    readonly property int sizeBody: Math.max(10, Math.round(sizeLabel * scaleFactor))
    readonly property int sizeSmall: Math.max(9, Math.round(sizeLabel * scaleFactor) - 1)
    readonly property int sizeCaption: Math.max(8, Math.round(sizeLabel * scaleFactor) - 2)

    function sp(n) { return Math.round(n * scaleFactor) }
    // Theme token by name; falls back only while ctx has not landed yet.
    function _c(token, fallback) {
        if (!ctx || !ctx.theme) return fallback
        if (ctx.theme.colors && ctx.theme.colors[token] !== undefined) return ctx.theme.colors[token]
        if (ctx.theme[token] !== undefined) return ctx.theme[token]
        return fallback
    }
    function _wa(base, alpha, fallback) {
        if (ctx && ctx.theme && ctx.theme.withAlpha) return ctx.theme.withAlpha(base, alpha)
        return fallback
    }

    // The hero's second line: systemd's own words for what the unit is doing.
    readonly property string detailLine: {
        if (svc.loadState === "not-found") return "systemd user unit not found"
        if (svc.activeState !== "" && svc.subState !== "") return svc.activeState + " / " + svc.subState
        return "waiting for the first poll"
    }

    // The health figure reads green only while the gateway answers.
    readonly property string healthColor: svc.isHealthy ? _c("success", "#22c55e")
                                       : svc.unitState === "active" ? _c("error", "#ff5370")
                                       : _c("text", "#dddddd")

    spacing: sp(10)

    // ── unit picture ─────────────────────────────────────────────────────────
    Rectangle {
        Layout.fillWidth: true
        implicitHeight: sp(56)
        radius: sp(10)
        color: body._c("fillRest", "#0d0d0d")
        border.width: 1
        border.color: body._c("hairline", "#1a1a1a")

        RowLayout {
            anchors.fill: parent
            anchors.margins: sp(10)
            spacing: sp(10)

            Text {
                textFormat: Text.PlainText
                text: G.glyph(Model.glyphFor(body.svc.unitState))
                visible: text !== ""
                color: body._c(Model.toneFor(body.svc.unitState), "#888888")
                font.family: body.fontNerd
                font.pixelSize: body.sp(22)
            }

            ColumnLayout {
                Layout.fillWidth: true
                spacing: 0

                Text {
                    Layout.fillWidth: true
                    textFormat: Text.PlainText
                    text: Model.stateLabel(body.svc.unitState)
                    color: body._c("text", "#dddddd")
                    font.family: body.fontBody
                    font.pixelSize: body.sizeBody
                    font.weight: Font.Bold
                    elide: Text.ElideRight
                }

                Text {
                    Layout.fillWidth: true
                    textFormat: Text.PlainText
                    text: body.detailLine
                    color: body._c("textDim", "#888888")
                    font.family: body.fontBody
                    font.pixelSize: body.sizeSmall
                    elide: Text.ElideRight
                }
            }
        }
    }

    // ── figures ──────────────────────────────────────────────────────────────
    RowLayout {
        Layout.fillWidth: true
        spacing: sp(10)

        ColumnLayout {
            Layout.fillWidth: true
            spacing: sp(2)

            FigureCaption { text: "UPTIME" }

            FigureValue {
                text: body.svc.startedAt > 0 ? Model.fmtUptime(body.svc.uptimeMs) : "N/A"
            }
        }

        ColumnLayout {
            Layout.fillWidth: true
            spacing: sp(2)

            FigureCaption { text: "HEALTH" }

            FigureValue {
                color: body.healthColor
                text: Model.healthText(body.svc.unitState, body.svc.isHealthy, body.svc.healthMs)
            }
        }
    }

    // ── actions ──────────────────────────────────────────────────────────────
    RowLayout {
        Layout.fillWidth: true
        spacing: sp(8)

        ActionButton {
            label: "START"
            glyph: G.glyph("play")
            enabled: Model.canStart(body.svc.unitState) && !body.svc.isBusy
            onClicked: body.svc.start()
        }

        ActionButton {
            label: "STOP"
            glyph: G.glyph("stop")
            enabled: Model.canStop(body.svc.unitState) && !body.svc.isBusy
            onClicked: body.svc.stop()
        }

        ActionButton {
            label: "RESTART"
            glyph: G.glyph("restart")
            enabled: Model.canRestart(body.svc.unitState) && !body.svc.isBusy
            onClicked: body.svc.restart()
        }
    }

    // Why Start is disabled when the unit does not exist yet.
    Text {
        Layout.fillWidth: true
        visible: body.svc.unitState === "not-found"
        textFormat: Text.PlainText
        text: "The llm-gateway user unit is not installed yet, so there is nothing to start."
        color: body._c("textDim", "#888888")
        font.family: body.fontBody
        font.pixelSize: body.sizeSmall
        wrapMode: Text.Wrap
    }

    // What systemctl said when the last action failed.
    Text {
        Layout.fillWidth: true
        visible: body.svc.lastError !== ""
        textFormat: Text.PlainText
        text: body.svc.lastError
        color: body._c("error", "#ff5370")
        font.family: body.fontBody
        font.pixelSize: body.sizeSmall
        elide: Text.ElideRight
    }

    // ── dashboard ────────────────────────────────────────────────────────────
    ActionButton {
        Layout.fillWidth: true
        label: "OPEN DASHBOARD"
        glyph: G.glyph("openInNew")
        primary: true
        onClicked: Qt.openUrlExternally(Model.dashboardUrl(body.svc.baseUrl))
    }

    // ── inline building blocks ───────────────────────────────────────────────

    component FigureCaption: Text {
        textFormat: Text.PlainText
        color: body._c("textDim", "#888888")
        font.family: body.fontBody
        font.pixelSize: body.sizeCaption
        font.letterSpacing: 1
    }

    component FigureValue: Text {
        textFormat: Text.PlainText
        color: body._c("text", "#dddddd")
        font.family: body.fontBody
        font.pixelSize: body.sizeBody
        font.weight: Font.DemiBold
        elide: Text.ElideRight
    }

    component ActionButton: Rectangle {
        id: actionButton

        property string label: ""
        property string glyph: ""
        // The one call to action on the body wears the accent; the rest stay hairline.
        property bool primary: false

        signal clicked()

        // A disabled action dims and hands the pointer back (Item.enabled).
        opacity: enabled ? 1 : 0.35
        implicitWidth: actionRow.implicitWidth + body.sp(16)
        implicitHeight: body.sp(26)
        radius: body.sp(6)
        color: primary
               ? (actionMouse.containsMouse && enabled
                  ? body._wa(body._c("accent", "#00dce5"), 0.26, "#1c3a40")
                  : body._wa(body._c("accent", "#00dce5"), 0.16, "#16282a"))
               : (actionMouse.containsMouse && enabled
                  ? body._c("fillHover", "#1c1c1c")
                  : body._c("fillRest", "#0d0d0d"))
        border.width: 1
        border.color: primary ? body._wa(body._c("accent", "#00dce5"), 0.5, "#2a5a60")
                              : body._c("hairline", "#1a1a1a")

        Row {
            id: actionRow
            anchors.centerIn: parent
            spacing: body.sp(6)

            Text {
                textFormat: Text.PlainText
                text: actionButton.glyph
                visible: actionButton.glyph !== ""
                color: body._c("text", "#dddddd")
                font.family: body.fontNerd
                font.pixelSize: body.sizeSmall
                anchors.verticalCenter: parent.verticalCenter
            }

            Text {
                textFormat: Text.PlainText
                text: actionButton.label
                color: body._c("text", "#dddddd")
                font.family: body.fontBody
                font.pixelSize: body.sizeSmall
                font.weight: Font.DemiBold
                anchors.verticalCenter: parent.verticalCenter
            }
        }

        MouseArea {
            id: actionMouse
            anchors.fill: parent
            hoverEnabled: true
            onClicked: actionButton.clicked()
        }
    }
}
