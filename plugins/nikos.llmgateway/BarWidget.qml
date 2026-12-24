// =============================================================================
// nikos.llmgateway — gateway state pill with a controls popup (bar-widget)
// =============================================================================
// The pill's glyph and colour follow the `llm-gateway` user unit. Clicking it opens a
// popup with the unit state, uptime and health latency, Start / Stop / Restart, and a
// link to the dashboard. LlmGatewayService owns every probe — this file only draws
// and routes.
//
// Every verb in manifest.ipc is answered here: toggle / open / close / refresh /
// status / start / stop / restart.
// =============================================================================
import QtQuick
import QtQuick.Layouts
import qs.Ui
import "lib/glyphs.mjs" as G
import "lib/model.mjs" as Model
import "." as Gateway

Item {
    id: root

    // ctx lands after mount — the host's PluginRegistry.mount assigns it; declare it or
    // the bindings below throw.
    property var ctx: null

    // ── IPC verbs ────────────────────────────────────────────────────────────
    function toggle() { panel.toggle() }
    function open() { panel.open() }
    function close() { panel.close() }
    function refresh() { Gateway.LlmGatewayService.refresh(); return "ok" }
    function status() { return Gateway.LlmGatewayService.statusJson() }
    function start() { Gateway.LlmGatewayService.start() }
    function stop() { Gateway.LlmGatewayService.stop() }
    function restart() { Gateway.LlmGatewayService.restart() }

    implicitWidth: pill.implicitWidth
    implicitHeight: pill.height

    // ── popup ⇄ polling ──────────────────────────────────────────────────────
    // While the popup is open the service polls once a second so its figures stay live.
    Connections {
        target: panel
        function onOpenedChanged() { Gateway.LlmGatewayService.pollFast = panel.opened }
    }
    // A remount while the popup was open (reload, rescan) destroys that Connections
    // before `opened` can fall back to false — the singleton would keep polling at 1 Hz.
    // Every mount starts closed, so re-state the truth here.
    Component.onCompleted: Gateway.LlmGatewayService.pollFast = panel.opened

    // ── the pill ─────────────────────────────────────────────────────────────
    BarPill {
        id: pill
        ctx: root.ctx
        icon: G.glyph(Model.glyphFor(Gateway.LlmGatewayService.unitState))
        label: Model.stateLabel(Gateway.LlmGatewayService.unitState)
               + (Gateway.LlmGatewayService.startedAt > 0 ? " " + Model.fmtUptime(Gateway.LlmGatewayService.uptimeMs) : "")
        active: panel.opened
        restColor: root.ctx && root.ctx.theme
                   ? root.ctx.theme.colors[Model.toneFor(Gateway.LlmGatewayService.unitState)] : "#888888"
        onClicked: function(button) {
            if (button === Qt.LeftButton) panel.toggle()
        }
    }

    // ── the popup ────────────────────────────────────────────────────────────
    PluginPopup {
        id: panel
        ctx: root.ctx
        anchorItem: root
        title: "LLM Gateway"
        icon: G.glyph("serverNetwork")
        contentWidth: 340

        Loader {
            id: panelBodyLoader
            Layout.fillWidth: true
            active: root.ctx !== null
            source: Qt.resolvedUrl("PanelBody.qml")
            onLoaded: { item.ctx = root.ctx }
            onStatusChanged: if (status === Loader.Error) console.log("[nikos.llmgateway] panel body failed to load")
        }
    }
}
