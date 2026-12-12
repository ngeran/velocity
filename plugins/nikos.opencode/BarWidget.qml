// =============================================================================
// nikos.opencode — bar widget (plugin api 2)
// =============================================================================
// Rest: solid robot glyph (nf-md-robot U+F06A9, matching the other bar icons).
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
    readonly property bool hasError: svc ? svc.errorText !== "" : false

    implicitWidth: pill.implicitWidth
    implicitHeight: pill.height

    BarPill {
        id: pill
        ctx: root.ctx
        // nf-md-robot (U+F06A9, same glyph as AiBotIcon / Z.ai notifications).
        icon: "\u{f06a9}"
        label: OC.pillLabel(root.status)
        active: panel.opened
        restColor: {
            if (!root.ctx) return "#888"
            if (root.hasError) return root.ctx.theme.colors.error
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
        icon: "\u{f06a9}"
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
            onLoaded: {
                item.ctx = root.ctx
                item.popupOpen = Qt.binding(function() { return panel.opened })
            }
            onStatusChanged: if (status === Loader.Error)
                console.log("[nikos.opencode] panel failed to load")
        }
    }

    // Host IPC verbs (declared in manifest.json `ipc`). Optional `tab` arg
    // ("usage" | "zai" | "mcp" | "skills") jumps straight to that tab.
    function _tabIndex(tab) {
        if (!tab) return -1
        var map = ({ usage: 0, zai: 1, "z.ai": 1, mcp: 2, skills: 3 })
        var idx = map[String(tab).toLowerCase()]
        return idx === undefined ? -1 : idx
    }
    function toggle(tab) {
        var idx = _tabIndex(tab)
        if (idx >= 0 && body.item) {
            if (panel.opened && body.item.activeTab !== idx) {
                body.item.activeTab = idx
                return
            }
            body.item.activeTab = idx
        }
        panel.toggle()
    }
    function open(tab) {
        var idx = _tabIndex(tab)
        if (idx >= 0 && body.item) body.item.activeTab = idx
        panel.open()
    }
    function close()     { panel.close() }
    function refresh()   { return svc ? svc.refresh() : "no service" }
}
