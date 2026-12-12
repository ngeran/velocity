// =============================================================================
// nikos.opencode — bar widget (plugin api 2)
// =============================================================================
// Rest: code-tags glyph (md-code-tags U+F0174). Active session: accent tint.
// Hover slides out a compact prompt/MCP summary (`25 SK · 1 MCP · 1.8K`).
// Left-click toggles the OPENCODE control center popup; middle-click refreshes.
// =============================================================================
import QtQuick
import QtQuick.Layouts
import qs.Ui
import "lib/opencode.mjs" as OC

Item {
    id: root

    property var ctx: null

    readonly property var svc: ctx ? ctx.service : null
    readonly property var status: svc ? svc.status : OC.normalizeStatus({})
    readonly property int busySessions: svc ? svc.busySessions : 0
    readonly property bool hasError: svc ? svc.errorText !== "" : false

    implicitWidth: pill.implicitWidth
    implicitHeight: pill.height

    BarPill {
        id: pill
        ctx: root.ctx
        // md-code-tags (U+F0174), verified in JetBrainsMono Nerd Font.
        icon: "\u{f0174}"
        label: OC.pillLabel(root.status)
        active: panel.opened
        restColor: {
            if (!root.ctx) return "#888"
            if (root.hasError) return root.ctx.theme.colors.error
            if (root.busySessions > 0) return root.ctx.theme.colors.accent
            return root.ctx.bar.colorText
        }
        onClicked: function(button) {
            if (button === Qt.LeftButton) panel.toggle()
            else if (button === Qt.MiddleButton && root.svc) root.svc.refresh()
        }
    }

    PluginPopup {
        id: panel
        ctx: root.ctx
        anchorItem: root
        title: "OPENCODE"
        icon: "\u{f0174}"
        contentWidth: 640
        // PluginPopup.opened flips for both open() and toggle() (onOpen only fires on open()).
        onOpenedChanged: {
            if (opened && root.svc) root.svc.refresh()
        }

        Loader {
            id: body
            Layout.fillWidth: true
            active: root.ctx !== null
            source: Qt.resolvedUrl("OpenCodePanel.qml")
            onLoaded: item.ctx = root.ctx
            onStatusChanged: if (status === Loader.Error)
                console.log("[nikos.opencode] panel failed to load")
        }
    }

    // Host IPC verbs (declared in manifest.json `ipc`).
    function toggle()  { panel.toggle() }
    function open()    { panel.open() }
    function close()   { panel.close() }
    function refresh() { return svc ? svc.refresh() : "no service" }
}
