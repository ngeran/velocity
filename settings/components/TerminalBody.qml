// =============================================================================
// TerminalBody.qml — CONTROL's content pane (fixed composition, NO SCROLLING)
// =============================================================================
// The pane is a fixed composition (ui-refresh SKILL.md §1.7/§6.1): page head →
// NETWORK page tabs (WIFI | ENGINEER) → the section view, which fills the
// remaining height (viewport-fit pattern). Header strings are read-only
// bindings; state stays in the services.
//
// ONE VIEW ON SCREEN, EACH BUILT AT ITS FIRST SHOW (S10a). The six section
// views used to sit here always built, visibility-gated only: five hidden
// trees (and their Repeaters) stayed alive and relaid out behind the one on
// screen. Each is a Loader now. It turns on the first time its page is the
// one on screen and then STAYS loaded for the page's life — the policy the
// shell gives its LIGHT tabs (the registry marks CONTROL `heavy: false`):
// nothing is rebuilt on a section or tab switch, no transient state is lost
// (the engineer page's scroll, a half-typed wifi password, the plugin
// filter) and nothing re-forks — PluginsView's construction opens the plugin
// manager's section gate, which runs the trash listing once. Unloading is
// not free, so it is not done.
//
// A view keeps the `visible` binding it carried before, on the pane's own
// state (the Components below), so the gates that read its visibility —
// WifiListView's 10 s tick, PluginsView's section gate → the manager's 5 s
// refresh — see exactly what they saw: true on screen, false on every later
// hide. What a Loader changes is the first appearance: a view is born on
// screen, so no `visible` change fires for it. The on-show refresh that
// change used to carry is run from the Loader's onLoaded instead (_nudge).
// The view files are untouched: every public API and refresh function is
// the view's own.
// =============================================================================

import QtQuick
import QtQuick.Layouts
import "../config" as Config
import "../services" as Services

Rectangle {
    id: body
    property string activeSection: "network"
    property var dash: null   // the SettingsWindowShell root — cross-tab jump links (H3)
    property string netPage: "wifi"   // network section's inner page: wifi | engineer

    color: Config.SettingsConfig.ground   // the settings ground, Q21
    radius: 0
    clip: true

    // =========================================================================
    // WHICH VIEW IS BUILT
    // =========================================================================
    // The view on screen. NETWORK carries two pages (WIFI | ENGINEER); every
    // other section is one view under its own key.
    readonly property string currentView: activeSection === "network" ? netPage : activeSection

    // The keys of the views that have been on screen. A view loads the first
    // time it is current and is never released (see the header).
    property var _loaded: ({})
    function _retain(key) {
        if (!key || body._loaded[key] === true) return
        var next = Object.assign({}, body._loaded)
        next[key] = true
        body._loaded = next
    }
    onCurrentViewChanged: body._retain(body.currentView)
    Component.onCompleted: body._retain(body.currentView)

    // The refresh a view ran in its own onVisibleChanged at every show. It
    // still runs on every later show (the view keeps that binding); this
    // covers the first appearance, when no change signal fires.
    // WifiListView re-reads the bar's last speed-test line — a FileView
    // reload, no fork.
    function _nudge(key) {
        if (key !== "wifi") return
        var network = Services.HostBridge.network
        if (network) network.refreshLastTest()
    }

    // =========================================================================
    // THE SIX SECTION VIEWS — one Component each, keyed as `currentView` names
    // them. Only the Loader below ever builds one.
    // =========================================================================
    // `visible` is the binding each view carried before the Loaders, on the
    // same state the Loader reads (`currentView`) — the view's own property,
    // so what it gates inside itself is unchanged.
    Component {
        id: wifiView
        WifiListView { visible: body.currentView === "wifi" }
    }
    Component {
        id: engineerView
        NetworkEngineerView { visible: body.currentView === "engineer" }
    }
    Component {
        id: bluetoothView
        BtDeviceListView { visible: body.currentView === "bluetooth" }
    }
    Component {
        id: audioView
        SinkListView { visible: body.currentView === "audio" }
    }
    Component {
        id: displayView
        DisplayControlView {
            dash: body.dash
            visible: body.currentView === "display"
        }
    }
    Component {
        id: pluginsView
        PluginsView { visible: body.currentView === "plugins" }
    }
    readonly property var _views: [
        { key: "wifi",      view: wifiView },
        { key: "engineer",  view: engineerView },
        { key: "bluetooth", view: bluetoothView },
        { key: "audio",     view: audioView },
        { key: "display",   view: displayView },
        { key: "plugins",   view: pluginsView }
    ]

    // =========================================================================
    // THE PANE
    // =========================================================================
    ColumnLayout {
        anchors.fill: parent
        anchors.margins: Config.Tokens.spacingMd
        spacing: Config.Tokens.spacingSm

        // --- Section header card ---
        // NETWORK and DISPLAY render their own full mockup headers (breadcrumb ·
        // title · badges · actions) inside their views — a generic header here
        // would duplicate them and eat ~70px of pane height.
        SettingsHeaderCard {
            Layout.fillWidth: true
            visible: body.activeSection !== "network" && body.activeSection !== "display"
            eyebrow: "CONTROLS"
            title: body.activeSection === "bluetooth" ? "Bluetooth"
                 : body.activeSection === "audio"     ? "Audio"
                 : "Control"
        }

        // --- NETWORK page tabs (WIFI | ENGINEER) — network section only ---
        // One ControlSeg per page: the same square hairline segment as every
        // other multi-state switch on the card.
        RowLayout {
            visible: body.activeSection === "network"
            Layout.fillWidth: true
            spacing: Config.Tokens.spacingXs

            Repeater {
                model: [{ key: "wifi", label: "WIFI" }, { key: "engineer", label: "ENGINEER" }]

                delegate: ControlSeg {
                    readonly property string pageKey: modelData.key
                    text: modelData.label
                    active: body.netPage === pageKey
                    onChosen: body.netPage = pageKey
                    Layout.alignment: Qt.AlignVCenter
                }
            }
            Item { Layout.fillWidth: true }
        }

        // --- Section views: exactly one on screen; it fills the pane ---
        // A view fades in over the tab-fade duration when it becomes the one
        // on screen; the outgoing one hides at once, as it always did.
        Repeater {
            model: body._views

            delegate: Loader {
                id: viewLoader

                readonly property string viewKey: modelData.key
                readonly property bool current: body.currentView === viewKey

                Layout.fillWidth: true
                Layout.fillHeight: true
                visible: current
                opacity: current ? 1 : 0
                Behavior on opacity {
                    NumberAnimation {
                        duration: Config.MotionConfig.animDurationNormal
                        easing.type: Config.MotionConfig.ease
                    }
                }

                active: body._loaded[viewKey] === true
                sourceComponent: modelData.view

                onLoaded: body._nudge(viewLoader.viewKey)
            }
        }
    }
}
