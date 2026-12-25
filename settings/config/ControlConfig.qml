// =============================================================================
// ControlConfig.qml — Terminal Command Dashboard design tokens
// =============================================================================
//
// "OBSIDIAN_CORE_OS" terminal aesthetic. The accent follows the active theme
// (bound to the sibling ThemeConfig singleton — same pattern SharedState
// uses), so the control panel recolors with the rest of the shell. Structural
// chrome (background/text/border) reads ThemeConfig directly; spacing reads
// Tokens. S21 deleted the members nothing read (the log colours and the
// scanlines among them).
//
// Sections drive the side-nav + content view selection.
// =============================================================================

pragma Singleton

import QtQuick

QtObject {
    // --- Terminal accent — the theme's one selection accent (`colors.accent`),
    //     so "selected / active" ink is the same everywhere in the shell.
    readonly property color accent:     ThemeConfig.colors.accent

    // --- Typography ---
    readonly property string fontMono: "JetBrains Mono"
    // Nerd Font family for icon glyphs (icon-only slots — not body text).
    readonly property string fontNerd: "JetBrainsMono Nerd Font"
    // Proportional stack for titles/labels (matches SettingsConfig.fontFamily).
    readonly property string fontSans: SettingsConfig.fontFamily
    readonly property int fontLabel: 11
    readonly property int fontSmall: 10

    // --- Radii + spacing ---
    readonly property int radiusSmall: 6
    // The Tokens ladder under the names the control views read: 4 · 8 · 12 · 16,
    // the same numbers, one source.
    readonly property int space1: Tokens.spacingXs
    readonly property int space2: Tokens.spacingSm
    readonly property int space3: Tokens.spacingMd
    readonly property int space4: Tokens.spacingLg

    // --- Sections (side-nav model) ---
    // Nerd Font glyphs verified to render elsewhere in this config.
    readonly property var sections: [
        { key: "network",   label: "NETWORK",   icon: "󰖩" },
        { key: "bluetooth", label: "BLUETOOTH", icon: "󰂯" },
        { key: "audio",     label: "AUDIO",     icon: "󰕾" },
        { key: "display",   label: "DISPLAY",   icon: "󰃜" },
        { key: "plugins",   label: "PLUGINS",    icon: "󰏗" }
    ]
}
