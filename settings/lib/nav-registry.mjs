// nav-registry.mjs — the settings dashboard's one navigation table.
// Pure (no QML, no I/O) so the tab facts are pinned by a plain node test.
//
// The tab list used to live as literals in three places that had to agree by
// hand: SidebarNav's tabModel (keys, labels, icons), Header's two title maps
// and SettingsWindowShell's search-catalog seed — plus a second copy of the
// SETTINGS sub-pages in SettingsModule. Keys, order and indices are a
// CONTRACT (the shell's page slots and the SettingsWindow.activeTab probe are
// index-significant), so every per-tab fact is derived here, in order.
//
// SettingsWindowShell builds the registry once and hands it to the components
// that read it:
//
//   import "../lib/nav-registry.mjs" as NavRegistry
//   property var navRegistry: NavRegistry.buildNavRegistry({
//       controlSections: Config.ControlConfig.sections })
//
// entry = { key, numeral, label, icon, title, searchKey, keywords,
//           crumb, subtitle, heavy, inset, tail, subs }
//   key        tab key — the contract ("dashboard" | "telemetry" | …)
//   numeral    "00"… — derived from position, never hand-numbered
//   label      sidebar row label (ASCII caps)
//   icon       row glyph, written as \uXXXX escapes (the transport law)
//   title      search-catalog title; searchKey its SearchIndex dedupe id;
//              keywords its extra search terms
//   crumb      Header left word; subtitle the Header right word
//   heavy      unloads when another tab is chosen (light tabs stay sticky)
//   inset      page margin inside the content area, px
//   tail       the live state the index row's trailing slot shows
//              (SidebarNav resolves it; the table only names it):
//                "live"      LIVE while the page is shown
//                "cpu"       the CPU load while the metrics engine is leased
//                "theme"     the active theme's name
//                "wallpaper" CYCLE or STATIC
//                "count"     the sub-page count, hidden while the folder is
//                            open (derived from `subs`)
//                ""          nothing
//   subs       numbered sub-pages { key, numeral, label, icon }

// ---------------------------------------------------------------------------
// Tab facts — contract order. Numerals and sub-pages are derived below.
// ---------------------------------------------------------------------------
const TABS = [
    {
        key: "dashboard", label: "SYS INFO", icon: "\u229E",
        title: "System Info", searchKey: "tab:dashboard",
        keywords: "system info hardware telemetry host uptime power",
        crumb: "SYSTEM", subtitle: "SYSTEM DASHBOARD",
        heavy: true, inset: 0,
        tail: "live"
    },
    {
        key: "telemetry", label: "TELEMETRY", icon: "\u25C8",
        title: "Telemetry + LCD", searchKey: "telemetry:cluster",
        keywords: "core engine telemetry lcd deepcool mystique aio tft cluster gpu cpu sensors instrument",
        crumb: "TELEMETRY", subtitle: "INSTRUMENT CLUSTER",
        heavy: true, inset: 0,
        tail: "cpu"
    },
    {
        key: "themes", label: "THEMES", icon: "\u25D1",
        title: "Theme Switcher", searchKey: "tab:themes",
        keywords: "theme color palette",
        crumb: "APPEARANCE", subtitle: "THEME ENGINE",
        heavy: false, inset: 24,
        tail: "theme"
    },
    {
        key: "wallpapers", label: "WALLPAPERS", icon: "\u2B1A",
        title: "Wallpapers", searchKey: "tab:wallpapers",
        keywords: "wallpaper library cycling",
        crumb: "APPEARANCE", subtitle: "WALLPAPERS",
        heavy: true, inset: 0,
        tail: "wallpaper"
    },
    {
        key: "control", label: "CONTROL", icon: "\u22EE",
        title: "Control", searchKey: "tab:control",
        keywords: "control console",
        crumb: "CONTROL", subtitle: "CONSOLE",
        heavy: false, inset: 0,
        tail: "count"
    },
    {
        key: "logs", label: "LOGS", icon: "\u2261",
        title: "System Logs", searchKey: "logs-tab",
        keywords: "",
        crumb: "JOURNAL", subtitle: "SYSTEM LOGS",
        heavy: true, inset: 24,
        tail: ""
    },
    {
        key: "settings", label: "SETTINGS", icon: "\u2699",
        title: "Settings", searchKey: "tab:settings",
        keywords: "preferences options",
        crumb: "SETTINGS", subtitle: "PREFERENCES",
        heavy: false, inset: 0,
        tail: "count"
    }
]

// ---------------------------------------------------------------------------
// SETTINGS sub-pages (06.1 … 06.6) — owned here. Read by the index's sub-rows
// (SidebarNav) and by SettingsModule's compact ControlSeg row; the page's own
// rail is gone since S18a. Shape { key, label, icon } like ControlConfig.sections.
// ---------------------------------------------------------------------------
export const SETTINGS_SECTIONS = [
    { key: "appearance",    label: "APPEARANCE",    icon: "\uDB80\uDC2F" },
    { key: "desktop",       label: "DESKTOP",       icon: "\uDB80\uDF79" },
    { key: "bar",           label: "BAR",           icon: "\uDB81\uDC93" },
    { key: "notifications", label: "NOTIFICATIONS", icon: "\uDB80\uDC9A" },
    { key: "keybinds",      label: "KEYBINDS",      icon: "\uDB80\uDF0C" },
    { key: "about",         label: "ABOUT",         icon: "\uDB80\uDC9B" }
]

// ---------------------------------------------------------------------------
// Builders and lookups
// ---------------------------------------------------------------------------

// The one table: TABS with numerals and numbered sub-pages filled in.
// `controlSections` is ControlConfig.sections ({ key, label, icon }) — the
// CONTROL sub-pages (04.1 …) stay that singleton's; SETTINGS's come from
// SETTINGS_SECTIONS. Every other tab has no sub-pages.
export function buildNavRegistry({ controlSections } = {}) {
    const subsByTab = { control: controlSections, settings: SETTINGS_SECTIONS }
    return TABS.map((tab, i) => {
        const numeral = String(i).padStart(2, "0")
        return Object.assign({}, tab, {
            numeral,
            tail: tab.tail || "",
            subs: (subsByTab[tab.key] || []).map((sub, j) => ({
                key: sub.key,
                numeral: numeral + "." + (j + 1),
                label: sub.label,
                icon: sub.icon
            }))
        })
    })
}

// The registry entry for a tab key, or null when the key is not a tab.
export function entryOf(registry, key) {
    for (let i = 0; i < registry.length; i++) {
        if (registry[i].key === key) return registry[i]
    }
    return null
}
