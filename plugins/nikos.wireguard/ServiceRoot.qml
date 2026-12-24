// =============================================================================
// nikos.wireguard — headless service root (entryPoints.service)
// =============================================================================
// Mounts ONCE per bar process (nikos.storage pattern): pushes settings into
// both qmldir singletons, kicks their first poll, and holds the lease that
// keeps them polling (attachOwner/detachOwner — the singletons outlive this
// root), so the bar pill's shield/lock is honest whether or not the panel
// has ever been opened. Views never configure or fetch.
// =============================================================================
import QtQuick
import "." as WG

Item {
    id: svcRoot

    // ctx lands after mount (post-Component.onCompleted) — the host's
    // PluginRegistry.mount assigns it; declare it or the bindings throw.
    property var ctx: null

    readonly property var _settings: ctx ? ctx.settings.values : null

    on_SettingsChanged: {
        WG.WireGuardService.configure(_settings)
        WG.TailscaleService.configure(_settings)
    }

    Component.onCompleted: {
        WG.WireGuardService.configure(_settings)
        WG.TailscaleService.configure(_settings)
        // Leases AFTER configure (the first poll must see the settings) and
        // BEFORE the explicit refreshes (the pollers refuse to run without an
        // owner).
        WG.WireGuardService.attachOwner()
        WG.TailscaleService.attachOwner()
        WG.WireGuardService.refresh()
        WG.TailscaleService.refresh()
        console.log("[nikos.wireguard] service mounted — tunnel/tailscale state warming")
    }

    // Last owner out → both poll loops stop; without this a disabled plugin
    // keeps forking nmcli/tailscale for the life of the bar. Null-checked
    // because the engine may already have torn the singletons down when the
    // bar itself exits.
    Component.onDestruction: {
        var wireguard = WG.WireGuardService
        var tailscale = WG.TailscaleService
        if (wireguard) wireguard.detachOwner()
        if (tailscale) tailscale.detachOwner()
    }
}
