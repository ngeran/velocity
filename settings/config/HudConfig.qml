// =============================================================================
// HudConfig.qml — instrument-cluster tokens for the HUD dashboard chrome
// =============================================================================
// The HUD follows the theme (owner decision, 2026-12-24): every colour here is
// a ThemeConfig token or a tint of one, so the chrome, the SYS INFO cards and
// the Core cluster move with the palette — cross-fade included — and sit
// under the OLED SAFE clamp by construction (text ≤ 0.70, textDim ≤ 0.25,
// hairlines ≤ 3 %). Nothing is pasted: the mock's fixed amber / cyan / slate
// literals are gone.
//
// Only the names a HUD surface reads are kept (S21 deleted the rest).
// Non-HUD tab interiors (THEMES, CONTROL, …) read ThemeConfig directly;
// ThemeConfig stays the user-theme SSOT.
//
// Derived translucencies go through ThemeConfig.tint() — it takes a token's
// `#rrggbb` string or a color object. Never `withAlpha` on a color object
// (bar law).
// =============================================================================

pragma Singleton

import QtQuick

QtObject {
    // --- Surfaces ---
    // The panel is the theme's ground.
    readonly property color panel:    ThemeConfig.colors.background

    // --- Edges: the theme's weight ladder (DESIGN.md) ---
    readonly property color borderHi: ThemeConfig.colors.border          // outer chrome

    // --- Accents: the theme's tier colours (warm / cool / destructive) ---
    readonly property color amber:    ThemeConfig.colors.warning
    readonly property color cyan:     ThemeConfig.colors.info
    readonly property color red:      ThemeConfig.colors.error

    // --- Text tiers: the theme's two text tokens, stepped by tints ---
    // textBody is a wash of `text` (the token itself sits above the text
    // clamp); textMid is `textDim`.
    readonly property color textBody:  ThemeConfig.tint(ThemeConfig.colors.text, 0.70)
    readonly property color textMid:   ThemeConfig.colors.textDim

    // --- Shape ---
    readonly property int radiusSm: 4

    // --- Typography (installed on this host) ---
    readonly property string fontData: "JetBrains Mono"  // telemetry digits
}
