// =============================================================================
// nikos.llmgateway — service root (entryPoints.service, plugin api 2)
// =============================================================================
// ONE instance per bar process, and the only part of the plugin that sees ctx.
// The singleton LlmGatewayService owns the probes and needs no ctx, so this root
// hands it the plugin settings — at mount and on every change — and ties its
// polling to its own lifetime. Views reach the service through `import "." as
// Gateway`.
// =============================================================================
import QtQuick
import "." as Gateway

Item {
    id: svcRoot

    // ctx lands after mount (post-Component.onCompleted) — the host's
    // PluginRegistry.mount assigns it; declare it or the bindings below throw.
    property var ctx: null
    readonly property var _settings: ctx ? ctx.settings.values : null

    // ── lifecycle & settings ─────────────────────────────────────────────────
    on_SettingsChanged: Gateway.LlmGatewayService.configure(_settings)

    Component.onCompleted: {
        Gateway.LlmGatewayService.attachOwner()
        Gateway.LlmGatewayService.configure(_settings)
        console.log("[nikos.llmgateway] service mounted — unit state warming")
    }

    // The singleton outlives this root. Without the detach a disabled plugin
    // keeps spawning systemctl (measured: a 7 s cadence survived `disable`).
    // Null-checked because the engine may already have torn the singleton down
    // when the bar itself exits.
    Component.onDestruction: {
        var service = Gateway.LlmGatewayService
        if (service) service.detachOwner()
    }
}
