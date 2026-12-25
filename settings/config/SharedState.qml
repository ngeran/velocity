// =============================================================================
// settings/config/SharedState.qml
// Unified Global State Orchestrator (zero-regression restoration)
// =============================================================================

pragma Singleton
import QtQuick

QtObject {
    id: stateEngine

    // =========================================================================
    // THEME STATE TRACKING FIELDS
    // =========================================================================
    // --- THEME STATE — bound live to the canonical ThemeConfig singleton ---
    // Same-module singleton (settings/config/qmldir), so no import is needed.
    // These are reactive bindings: any ThemeService mutation of ThemeConfig
    // propagates here instantly, and on to ThemeInfoCard. updateTheme() below
    // is deprecated (kept as a no-op so its caller does not error).
    property string themeName:           ThemeConfig.metadata.name
    property string themeAuthor:         getThemeAuthor()
    property bool   themeIsOLED:         ThemeConfig.metadata.oledClamp
    property color  themePrimaryColor:   ThemeConfig.colors.primary
    property color  themeSecondaryColor: ThemeConfig.colors.secondary
    property color  themeTextColor:      ThemeConfig.colors.text

    // =========================================================================
    // WALLPAPER STATE & METRICS PIPELINE
    // =========================================================================
    // Live mirror: WallpaperService.applyWallpaper() pushes through
    // updateWallpaper() below. Cycling state is NOT mirrored — readers bind
    // Services.WallpaperService.cyclingEnabled directly (the old
    // wallpaperCyclingEnabled mirror had no writer, so the card's CYCLE chip
    // could never show; the other four "restored" fields had no readers at
    // all after WallpaperInfoCard.qml was deleted — §1 audit, removed).
    property string wallpaperPath:       ""
    property string wallpaperName:       "None"

    // =========================================================================
    // SYSTEM RESOURCE TRACKING
    // =========================================================================
    property string cpuUsage:            "0%"
    property string memUsage:            "0%"
    property string gpuUsage:            "0%"
    property string diskUsage:           "0%"

    // =========================================================================
    // DASHBOARD VISIBILITY — gate for background-service poll timers
    // =========================================================================
    // Set by shell.qml onShownChanged. Control services bind their poll
    // Timer.running to this so they stop forking when the dashboard is closed.
    // CoreEngine/Gpu/Thermal stay always-on (they feed the deepcool-py LCD).
    property bool   dashboardVisible:        false
    // Active Control-dashboard section ("network" | "bluetooth" | "audio" | …).
    // Written by ControlTab.onActiveSectionChanged; NetworkControlService
    // gates its wifi-scan timers on this so the expensive scans only run while
    // the Network section is actually on screen.
    property string controlSection:          ""

    // Active SETTINGS sub-page ("appearance" | "desktop" | "bar" | …). Written
    // by SettingsModule.onActiveChanged; the index (SidebarNav) reads it to
    // mark the current 06.x leaf and the masthead names it. Nothing gates a
    // poll on it.
    property string settingsSection:         ""

    // =========================================================================
    // MUTATION HANDLERS
    // =========================================================================

    // Theme properties are now reactive bindings into ThemeConfig (the
    // single source of truth). The deprecated updateTheme() no-op function
    // was removed in Phase 0 cleanup — no call sites existed.

    function updateWallpaper(path) {
        console.log("[SharedState] updateWallpaper called with path:", path)
        stateEngine.wallpaperPath = path !== undefined ? path : ""
        stateEngine.wallpaperName = basename(stateEngine.wallpaperPath)
        console.log("[SharedState] wallpaperPath set to:", stateEngine.wallpaperPath)
    }

    function updateResources(cpu, mem, gpu, disk) {
        stateEngine.cpuUsage  = cpu  !== undefined ? cpu  : "0%"
        stateEngine.memUsage  = mem  !== undefined ? mem  : "0%"
        stateEngine.gpuUsage  = gpu  !== undefined ? gpu  : "0%"
        stateEngine.diskUsage = disk !== undefined ? disk : "0%"
    }

    function basename(path) {
        if (!path || path === "") return "None"
        let parts = path.split('/')
        return parts[parts.length - 1]
    }

    function getThemeAuthor() {
        // Derive theme author from the source metadata
        var source = ThemeConfig.metadata.source || "unknown"
        switch (source) {
            case "preset":
                return "QuickShell Preset"
            case "matugen":
                return "Matugen (wallpaper)"
            case "stylix":
                return "Stylix (seed)"
            case "manual":
                return "Custom (manual)"
            case "custom":
                return "Saved palette"
            default:
                return source.charAt(0).toUpperCase() + source.slice(1)
        }
    }
}
